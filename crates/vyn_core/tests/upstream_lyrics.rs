//! Phase 3 upstream parity regression tests for timed lyrics:
//! - LRC & Enhanced LRC (`<mm:ss.xx>` word/syllable) parsing, BOM, multi-timestamp sorting, `[offset]`
//! - Literal `<` preservation, leading untimed text, trailing-only tags, bracketed `[Chorus]` lyrics
//! - O(log n) active line & word cursor interpolation for 120 Hz Karaoke
//! - Provider priority order, `usable()` filtering, legacy musixmatch keys, BCP-47 `language_base`
//! - Multi-timestamp OOM bomb protection, O(N) `<` scan bound, UTF-8 multibyte (VI/JA/KO/RTL)

use vyn_core::lyrics::{
    LyricsError, LyricsLine, LyricsPreferences, LyricsProvider, LyricsSet, LyricsSource,
    MAX_LYRICS_BYTES, MAX_LYRICS_LINES, SyncKind, language_base, normalize_offset_key, parse_lrc,
    parse_plain,
};

fn usable_source(provider: LyricsProvider, sync: SyncKind, text: &str) -> LyricsSource {
    LyricsSource {
        provider,
        sync,
        language: Some("en".into()),
        lines: vec![LyricsLine {
            start_ms: 1_000,
            end_ms: Some(5_000),
            text: text.into(),
            words: vec![],
            romanization: None,
            translations: Default::default(),
            instrumental: false,
        }],
    }
}

#[test]
fn lrc_parses_bom_multitimestamp_offset_colon_centiseconds_and_bracketed_text() {
    let raw = "\u{feff}[la:ja-JP]\r\n[offset:200]\r\n[00:10:00][00:30.50]Refrain line\r\n[00:20.250][Chorus] Tiếng Việt 日本語 مرحبا\r\n[00:25.00]♪\r\n";
    let src = parse_lrc(raw).unwrap();
    assert_eq!(src.provider, LyricsProvider::LocalSynced);
    assert_eq!(src.sync, SyncKind::Line);
    assert_eq!(src.language.as_deref(), Some("ja"));
    assert_eq!(src.lines.len(), 4);

    assert_eq!(src.lines[0].start_ms, 9_800);
    assert_eq!(src.lines[0].text, "Refrain line");
    assert_eq!(src.lines[1].start_ms, 20_050);
    // Non-timestamp `[Chorus]` after a line timestamp MUST be preserved verbatim!
    assert_eq!(src.lines[1].text, "[Chorus] Tiếng Việt 日本語 مرحبا");
    assert_eq!(src.lines[2].start_ms, 24_800);
    assert!(src.lines[2].instrumental);
    assert_eq!(src.lines[3].start_ms, 30_300);

    // Negative offset shifts timestamps later.
    let neg = parse_lrc("[offset:-300]\n[00:01.00]Hello\n").unwrap();
    assert_eq!(neg.lines[0].start_ms, 1_300);

    assert_eq!(src.cursor_at(5_000), None);
    let mid = src.cursor_at(14_925).unwrap();
    assert_eq!(mid.line_index, 0);
    assert_eq!(mid.word_index, None);
    assert!((mid.progress - 0.5).abs() < 0.01, "got {}", mid.progress);

    // Last line with no end_ms resolves progress = 1.0 cleanly.
    let last = src.cursor_at(45_000).unwrap();
    assert_eq!(last.line_index, 3);
    assert_eq!(last.progress, 1.0);
}

#[test]
fn enhanced_lrc_handles_literal_angle_brackets_leading_text_trailing_tags_and_monotonic_words() {
    // Leading untimed text + literal "<3" + trailing end tag.
    let raw = "[00:05.00]Intro <00:06.00>I <3 <00:07.00>you<00:08.00>\n\
               [00:09.00]<00:09.00>\n\
               [00:10.00]<00:12.00>OutOfOrder <00:11.00>clamped\n";
    let src = parse_lrc(raw).unwrap();
    assert_eq!(src.sync, SyncKind::Word);

    // Line 0: leading "Intro ", "I <3 ", "you" preserved completely.
    assert_eq!(src.lines[0].text, "Intro I <3 you");
    assert_eq!(src.lines[0].words.len(), 3);
    assert_eq!(src.lines[0].words[0].text, "Intro ");
    assert_eq!(src.lines[0].words[0].start_ms, 5_000);
    assert_eq!(src.lines[0].words[0].end_ms, Some(6_000));
    assert_eq!(src.lines[0].words[1].text, "I <3 ");
    assert_eq!(src.lines[0].words[1].start_ms, 6_000);
    assert_eq!(src.lines[0].words[1].end_ms, Some(7_000));
    assert_eq!(src.lines[0].words[2].text, "you");
    assert_eq!(src.lines[0].words[2].end_ms, Some(8_000));

    // Line 1: empty enhanced tag `<00:09.00>` stripped and marked instrumental.
    assert_eq!(src.lines[1].text, "");
    assert!(src.lines[1].instrumental);
    assert!(src.lines[1].words.is_empty());

    // Line 2: out-of-order tag clamped monotonically so binary search stays valid.
    assert!(src.lines[2].words[1].start_ms >= src.lines[2].words[0].start_ms);
    let cur = src.cursor_at(6_500).unwrap();
    assert_eq!(cur.line_index, 0);
    assert_eq!(cur.word_index, Some(1));
    assert!((cur.progress - 0.5).abs() < 0.01);

    // Multi-timestamp line with inline word tags strips tags cleanly without wrong word clocks.
    let multi = parse_lrc("[00:10.00][00:30.00]<00:10.00>Hi <00:11.00>there\n").unwrap();
    assert_eq!(multi.lines.len(), 2);
    assert_eq!(multi.lines[0].text, "Hi there");
    assert!(multi.lines[0].words.is_empty());
    assert!(multi.lines[1].words.is_empty());
}

#[test]
fn provider_priority_usable_filter_legacy_keys_and_bcp47_rules_match_upstream() {
    let mut prefs = LyricsPreferences::default();
    prefs.target_language = "vi-VN".into();
    prefs.skip_translation_languages = vec!["iw-IL".into(), "tl-PH".into()];

    // BCP-47 rules: 2-3 letters, rejects "und"/"unknown", maps iw->he & tl->fil.
    assert_eq!(language_base("vi-VN").as_deref(), Some("vi"));
    assert_eq!(language_base("iw-IL").as_deref(), Some("he"));
    assert_eq!(language_base("tl").as_deref(), Some("fil"));
    assert_eq!(language_base("und"), None);
    assert_eq!(language_base("unknown"), None);
    assert!(prefs.skips_translation(Some("vi")));
    assert!(prefs.skips_translation(Some("he-IL")));
    assert!(prefs.skips_translation(Some("fil-PH")));
    assert!(!prefs.skips_translation(Some("ko-KR")));

    // Legacy musixmatch-richsync pin and offset key compatibility + PortatoRich SyncKind::Word.
    assert_eq!(
        LyricsProvider::from_pin_key("musixmatch-richsync"),
        Some(LyricsProvider::MusixmatchSaved)
    );
    assert_eq!(
        normalize_offset_key("abc|musixmatch-richsync"),
        "abc|musixmatch-saved"
    );
    assert_eq!(LyricsProvider::PortatoRich.sync_kind(), SyncKind::Word);

    // Provider selection skips empty/instrumental-only sources!
    let empty_rich = LyricsSource {
        provider: LyricsProvider::BLyricsRich,
        sync: SyncKind::Syllable,
        language: Some("en".into()),
        lines: vec![],
    };
    let usable_lrclib = usable_source(LyricsProvider::LrclibSynced, SyncKind::Line, "Valid lyric");
    let set = LyricsSet {
        sources: vec![empty_rich, usable_lrclib],
    };
    assert_eq!(
        prefs.choose("track-1", &set).unwrap().provider,
        LyricsProvider::LrclibSynced
    );

    // Legacy offset key lookup for MusixmatchSaved.
    prefs
        .song_offsets_ms
        .insert("track-1|musixmatch-richsync".into(), 250);
    assert_eq!(
        prefs.song_offset_ms("track-1", LyricsProvider::MusixmatchSaved),
        250
    );
}

#[test]
fn plain_import_dos_oom_bomb_and_quadratic_angle_bracket_bounds_are_enforced() {
    let plain = parse_plain("Line 1\n\x07Line 2\n\n", Some("vi-VN")).unwrap();
    assert_eq!(plain.provider, LyricsProvider::LocalPlain);
    assert_eq!(plain.sync, SyncKind::Unsynced);
    assert_eq!(plain.lines.len(), 2);
    assert_eq!(plain.lines[1].text, "Line 2");

    // Exactly MAX_LYRICS_LINES non-empty lines + trailing blank line MUST succeed.
    let mut exact = String::new();
    for i in 0..MAX_LYRICS_LINES {
        exact.push_str(&format!("{i}\n"));
    }
    exact.push_str("\n   \n");
    assert_eq!(
        parse_plain(&exact, None).unwrap().lines.len(),
        MAX_LYRICS_LINES
    );

    // Multi-timestamp expansion OOM bomb rejected cleanly with TooLarge.
    let mut bomb = String::new();
    for i in 0..600 {
        bomb.push_str(&format!("[{:02}:{:02}.00]", i / 60, i % 60));
    }
    bomb.push_str(&"x".repeat(10_000)); // 600 * 10_000 = 6 MB > 4 MiB expanded cap
    assert_eq!(parse_lrc(&bomb), Err(LyricsError::TooLarge));

    // Quadratic '<' DoS input completes instantly in O(N) time and preserves literal '<'.
    let mut many_lt = String::from("[00:01.00]");
    many_lt.push_str(&"<".repeat(50_000));
    many_lt.push('>');
    let parsed_lt = parse_lrc(&many_lt).unwrap();
    assert_eq!(parsed_lt.lines[0].text.len(), 50_001);

    assert_eq!(parse_lrc("no timestamps here"), Err(LyricsError::Empty));
    assert_eq!(parse_plain("   \n\n  ", None), Err(LyricsError::Empty));
    let huge = "a".repeat(MAX_LYRICS_BYTES + 1);
    assert_eq!(parse_lrc(&huge), Err(LyricsError::TooLarge));
    assert_eq!(parse_plain(&huge, None), Err(LyricsError::TooLarge));
}
