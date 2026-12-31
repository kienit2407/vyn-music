//! Timed lyrics domain, LRC / Enhanced-LRC word-timing parser, provider priority,
//! per-track offset & non-translation rules, and O(log n) active karaoke cursor lookup.
//!
//! Pure safe Rust (`#![forbid(unsafe_code)]`), zero network calls, zero third-party proxy URLs.

use std::collections::{BTreeMap, HashMap};

/// Upper bound on imported user lyrics text (1 MiB).
pub const MAX_LYRICS_BYTES: usize = 1024 * 1024;

/// Upper bound on total expanded text bytes across multi-timestamp LRC lines (4 MiB).
pub const MAX_EXPANDED_LYRICS_BYTES: usize = 4 * MAX_LYRICS_BYTES;

/// Upper bound on parsed lyrics lines to prevent pathological expansion from multi-tag lines.
pub const MAX_LYRICS_LINES: usize = 10_000;

/// Maximum length of a `<mm:ss.xxx>` inline timestamp token (keeps scanning strictly O(N)).
const MAX_INLINE_TAG_BYTES: usize = 24;

/// Maximum per-track or global timing offset (+/- 60 seconds).
pub const MAX_OFFSET_MS: i64 = 60_000;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LyricsError {
    TooLarge,
    TooManyLines,
    Empty,
}

/// Canonical lyrics provider order matching Vyn's stored keys (no remote URLs or tokens).
#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug, serde::Serialize, serde::Deserialize)]
pub enum LyricsProvider {
    BLyricsRich,
    UnisonRich,
    BinimumRich,
    UnisonWord,
    PortatoRich,
    NeteaseWord,
    BLyricsSynced,
    UnisonSynced,
    BinimumSynced,
    LrclibSynced,
    LegatoSynced,
    NeteaseSynced,
    OriginalRetimed,
    UnisonPlain,
    LrclibPlain,
    NeteasePlain,
    YoutubePlain,
    #[serde(alias = "MusixmatchRich", alias = "MusixmatchSynced")]
    MusixmatchSaved,
    LocalSynced,
    LocalPlain,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug, serde::Serialize, serde::Deserialize)]
pub enum SyncKind {
    Syllable,
    Word,
    Line,
    Unsynced,
}

impl LyricsProvider {
    pub const ALL: [Self; 17] = [
        Self::BLyricsRich,
        Self::UnisonRich,
        Self::BinimumRich,
        Self::UnisonWord,
        Self::PortatoRich,
        Self::NeteaseWord,
        Self::BLyricsSynced,
        Self::UnisonSynced,
        Self::BinimumSynced,
        Self::LrclibSynced,
        Self::LegatoSynced,
        Self::NeteaseSynced,
        Self::OriginalRetimed,
        Self::UnisonPlain,
        Self::LrclibPlain,
        Self::NeteasePlain,
        Self::YoutubePlain,
    ];

    pub fn key(self) -> &'static str {
        match self {
            Self::BLyricsRich => "bLyrics-richsynced",
            Self::UnisonRich => "unison-richsynced",
            Self::BinimumRich => "binimum-richsynced",
            Self::UnisonWord => "unison-wordsynced",
            Self::PortatoRich => "portato-richsynced",
            Self::NeteaseWord => "netease-wordsynced",
            Self::BLyricsSynced => "bLyrics-synced",
            Self::UnisonSynced => "unison-synced",
            Self::BinimumSynced => "binimum-synced",
            Self::LrclibSynced => "lrclib-synced",
            Self::LegatoSynced => "legato-synced",
            Self::NeteaseSynced => "netease-synced",
            Self::OriginalRetimed => "original-retimed",
            Self::UnisonPlain => "unison-plain",
            Self::LrclibPlain => "lrclib-plain",
            Self::NeteasePlain => "netease-plain",
            Self::YoutubePlain => "yt-lyrics",
            Self::MusixmatchSaved => "musixmatch-saved",
            Self::LocalSynced => "local-synced",
            Self::LocalPlain => "local-plain",
        }
    }

    pub fn from_key(key: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|p| p.key() == key)
    }

    pub fn from_pin_key(key: &str) -> Option<Self> {
        Self::from_key(key).or_else(|| match key {
            "local-synced" => Some(Self::LocalSynced),
            "local-plain" => Some(Self::LocalPlain),
            "musixmatch-saved"
            | "musixmatch-richsync"
            | "musixmatch-richsynced"
            | "musixmatch-synced" => Some(Self::MusixmatchSaved),
            _ => None,
        })
    }

    pub fn sync_kind(self) -> SyncKind {
        match self {
            Self::BLyricsRich | Self::UnisonRich | Self::BinimumRich => SyncKind::Syllable,
            Self::UnisonWord | Self::PortatoRich | Self::NeteaseWord => SyncKind::Word,
            Self::BLyricsSynced
            | Self::UnisonSynced
            | Self::BinimumSynced
            | Self::LrclibSynced
            | Self::LegatoSynced
            | Self::NeteaseSynced
            | Self::OriginalRetimed
            | Self::MusixmatchSaved
            | Self::LocalSynced => SyncKind::Line,
            Self::UnisonPlain
            | Self::LrclibPlain
            | Self::NeteasePlain
            | Self::YoutubePlain
            | Self::LocalPlain => SyncKind::Unsynced,
        }
    }

    pub fn is_netease(self) -> bool {
        matches!(
            self,
            Self::NeteaseWord | Self::NeteaseSynced | Self::NeteasePlain
        )
    }
}

/// Word or syllable timed span inside a `LyricsLine`.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct LyricsWord {
    pub text: String,
    pub start_ms: u64,
    pub end_ms: Option<u64>,
}

/// One timed or plain line of lyrics.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct LyricsLine {
    pub start_ms: u64,
    pub end_ms: Option<u64>,
    pub text: String,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub words: Vec<LyricsWord>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub romanization: Option<String>,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub translations: BTreeMap<String, String>,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub instrumental: bool,
}

/// A parsed lyrics source from one provider or user-imported local file.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct LyricsSource {
    pub provider: LyricsProvider,
    pub sync: SyncKind,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub language: Option<String>,
    pub lines: Vec<LyricsLine>,
}

/// Available lyrics sources for a single track.
#[derive(Clone, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct LyricsSet {
    pub sources: Vec<LyricsSource>,
}

impl LyricsSet {
    pub fn get(&self, provider: LyricsProvider) -> Option<&LyricsSource> {
        self.sources.iter().find(|s| s.provider == provider)
    }

    /// Upstream `#1582`: chooses the best usable source according to `prefs`,
    /// applying `qq_music_accent_penalty` so ASCII-only QQ Music lyric copies
    /// that lost diacritics are demoted behind properly accented sources.
    pub fn select<'a>(&'a self, track_id: &str, prefs: &LyricsPreferences) -> Option<&'a LyricsSource> {
        if let Some(&pin) = prefs.pins.get(track_id)
            && let Some(src) = self.get(pin).filter(|s| s.usable())
        {
            return Some(src);
        }
        for local in [LyricsProvider::LocalSynced, LyricsProvider::LocalPlain] {
            if let Some(src) = self.get(local).filter(|s| s.usable()) {
                return Some(src);
            }
        }
        let mut best_penalized: Option<&'a LyricsSource> = None;
        for &(provider, enabled) in &prefs.order {
            if !enabled {
                continue;
            }
            if let Some(src) = self.get(provider).filter(|s| s.usable()) {
                let sample_text: String = src
                    .lines
                    .iter()
                    .take(16)
                    .map(|l| l.text.as_str())
                    .collect::<Vec<_>>()
                    .join(" ");
                let penalty = qq_music_accent_penalty(provider.key(), &sample_text);
                if penalty == 0 {
                    return Some(src);
                }
                if best_penalized.is_none() {
                    best_penalized = Some(src);
                }
            }
        }
        if let Some(fallback) = best_penalized {
            return Some(fallback);
        }
        self.get(LyricsProvider::MusixmatchSaved)
            .filter(|s| s.usable())
    }

    /// Upstream `#1531` + `#1582`: selects the best lyrics source and strips
    /// romanization lines when `should_romanize(...)` returns `false` for the
    /// track's language.
    pub fn select_resolved(&self, track_id: &str, prefs: &LyricsPreferences) -> Option<LyricsSource> {
        let mut chosen = self.select(track_id, prefs)?.clone();
        if !should_romanize(chosen.language.as_deref(), &prefs.no_romanize_languages) {
            for line in &mut chosen.lines {
                line.romanization = None;
            }
        }
        Some(chosen)
    }
}

/// Active karaoke cursor computed at an effective timestamp (O(log n), allocation-free).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ActiveCursor {
    pub line_index: usize,
    pub word_index: Option<usize>,
    /// Normalized fill progress in `[0.0, 1.0]` for the active word/syllable (or line).
    pub progress: f32,
}

impl LyricsSource {
    /// Whether this source has at least one displayable non-instrumental line.
    pub fn usable(&self) -> bool {
        self.lines
            .iter()
            .any(|l| !l.instrumental && !l.text.trim().is_empty())
    }

    /// Locate the active line and optional active word/syllable at `clock_ms`.
    /// Returns `None` for unsynced sources, empty sources, or positions before the first line.
    pub fn cursor_at(&self, clock_ms: u64) -> Option<ActiveCursor> {
        if self.sync == SyncKind::Unsynced || self.lines.is_empty() {
            return None;
        }
        let next_idx = self.lines.partition_point(|line| line.start_ms <= clock_ms);
        if next_idx == 0 {
            return None;
        }
        let line_index = next_idx - 1;
        let line = &self.lines[line_index];
        let line_end = line
            .end_ms
            .or_else(|| self.lines.get(line_index + 1).map(|n| n.start_ms));

        if !line.words.is_empty() {
            let w_next = line.words.partition_point(|w| w.start_ms <= clock_ms);
            if w_next > 0 {
                let word_index = w_next - 1;
                let word = &line.words[word_index];
                let w_end = word
                    .end_ms
                    .or_else(|| line.words.get(word_index + 1).map(|n| n.start_ms))
                    .or(line_end);
                let progress = span_progress(clock_ms, word.start_ms, w_end);
                return Some(ActiveCursor {
                    line_index,
                    word_index: Some(word_index),
                    progress,
                });
            }
        }

        let progress = span_progress(clock_ms, line.start_ms, line_end);
        Some(ActiveCursor {
            line_index,
            word_index: None,
            progress,
        })
    }
}

fn span_progress(clock_ms: u64, start_ms: u64, end_ms: Option<u64>) -> f32 {
    let Some(end) = end_ms else {
        return 1.0;
    };
    let span = end.saturating_sub(start_ms);
    if span == 0 {
        return 1.0;
    }
    let elapsed = clock_ms.saturating_sub(start_ms).min(span);
    (elapsed as f32 / span as f32).clamp(0.0, 1.0)
}

/// Normalize a BCP-47 language tag per Vyn's rules:
/// 2–3 ASCII letters, rejects `"und"`, maps legacy `"iw" -> "he"` and `"tl" -> "fil"`.
pub fn language_base(tag: &str) -> Option<String> {
    let trimmed = tag.trim();
    if trimmed.is_empty() {
        return None;
    }
    let base = trimmed
        .split(['-', '_'])
        .next()
        .unwrap_or("")
        .trim()
        .to_ascii_lowercase();
    if !(2..=3).contains(&base.len())
        || !base.bytes().all(|b| b.is_ascii_alphabetic())
        || base == "und"
    {
        return None;
    }
    let normalized = match base.as_str() {
        "iw" => "he".to_owned(),
        "tl" => "fil".to_owned(),
        _ => base,
    };
    Some(normalized)
}

/// Normalize legacy `"track_id|musixmatch-richsync"` / `"track_id|musixmatch-synced"` offset keys.
pub fn normalize_offset_key(raw: &str) -> String {
    if let Some((track_id, prov)) = raw.split_once('|')
        && matches!(
            prov,
            "musixmatch-richsync" | "musixmatch-richsynced" | "musixmatch-synced"
        )
    {
        return format!("{track_id}|{}", LyricsProvider::MusixmatchSaved.key());
    }
    raw.to_owned()
}

/// Listener lyrics preferences (provider order, per-track pins, offsets, non-translation rules).
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct LyricsPreferences {
    pub order: Vec<(LyricsProvider, bool)>,
    pub target_language: String,
    pub skip_translation_languages: Vec<String>,
    /// Upstream `#1531`: normalized languages whose original script should not be romanized.
    #[serde(default)]
    pub no_romanize_languages: Vec<String>,
    /// Positive offset shows lyrics later (subtracted from playback clock).
    pub global_offset_ms: i64,
    pub word_trim_ms: i64,
    pub line_trim_ms: i64,
    /// `"track_id|provider_key"` -> offset in milliseconds.
    pub song_offsets_ms: HashMap<String, i64>,
    /// `track_id` -> explicitly pinned provider.
    pub pins: HashMap<String, LyricsProvider>,
}

impl Default for LyricsPreferences {
    fn default() -> Self {
        Self {
            order: LyricsProvider::ALL
                .into_iter()
                .map(|p| (p, !p.is_netease()))
                .collect(),
            target_language: "en".into(),
            skip_translation_languages: Vec::new(),
            no_romanize_languages: Vec::new(),
            global_offset_ms: 0,
            word_trim_ms: 0,
            line_trim_ms: 0,
            song_offsets_ms: HashMap::new(),
            pins: HashMap::new(),
        }
    }
}

impl LyricsPreferences {
    /// Parse Vyn's `lyric_providers` string (`"key,d_key"`), merging any missing providers
    /// next to their default neighbours.
    pub fn parse_provider_order(raw: &str) -> Vec<(LyricsProvider, bool)> {
        let mut order: Vec<(LyricsProvider, bool)> = raw
            .split(',')
            .filter_map(|k| {
                let (k, on) = match k.trim().strip_prefix("d_") {
                    Some(k) => (k, false),
                    None => (k.trim(), true),
                };
                LyricsProvider::from_key(k).map(|p| (p, on))
            })
            .collect();
        let mut seen = std::collections::HashSet::new();
        order.retain(|(p, _)| seen.insert(*p));

        for (di, p) in LyricsProvider::ALL.iter().enumerate() {
            if order.iter().any(|(q, _)| q == p) {
                continue;
            }
            let at = if *p == LyricsProvider::OriginalRetimed {
                order
                    .iter()
                    .position(|(q, _)| q.sync_kind() == SyncKind::Unsynced)
                    .unwrap_or(order.len())
            } else {
                LyricsProvider::ALL[..di]
                    .iter()
                    .rev()
                    .find_map(|prev| order.iter().position(|(q, _)| q == prev).map(|i| i + 1))
                    .or_else(|| {
                        LyricsProvider::ALL[di + 1..]
                            .iter()
                            .find_map(|next| order.iter().position(|(q, _)| q == next))
                    })
                    .unwrap_or(order.len())
            };
            order.insert(at, (*p, !p.is_netease()));
        }
        order
    }

    pub fn serialize_provider_order(&self) -> String {
        self.order
            .iter()
            .map(|(p, on)| {
                if *on {
                    p.key().to_owned()
                } else {
                    format!("d_{}", p.key())
                }
            })
            .collect::<Vec<_>>()
            .join(",")
    }

    pub fn set_song_offset_ms(&mut self, track_id: &str, provider: LyricsProvider, offset_ms: i64) {
        let clamped = offset_ms.clamp(-MAX_OFFSET_MS, MAX_OFFSET_MS);
        let key = format!("{track_id}|{}", provider.key());
        if clamped == 0 {
            self.song_offsets_ms.remove(&key);
        } else {
            self.song_offsets_ms.insert(key, clamped);
        }
    }

    pub fn song_offset_ms(&self, track_id: &str, provider: LyricsProvider) -> i64 {
        let key = format!("{track_id}|{}", provider.key());
        let direct = self.song_offsets_ms.get(&key).copied();
        let legacy = if direct.is_none() && provider == LyricsProvider::MusixmatchSaved {
            [
                "musixmatch-richsync",
                "musixmatch-richsynced",
                "musixmatch-synced",
            ]
            .iter()
            .find_map(|k| {
                self.song_offsets_ms
                    .get(&format!("{track_id}|{k}"))
                    .copied()
            })
        } else {
            None
        };
        direct
            .or(legacy)
            .unwrap_or(0)
            .clamp(-MAX_OFFSET_MS, MAX_OFFSET_MS)
    }

    /// Compute effective lyrics clock for `position_ms` after global, per-track, and trim offsets.
    /// Positive offsets delay lyrics display (subtracted from playback position, saturating at 0).
    pub fn effective_clock_ms(
        &self,
        position_ms: u64,
        track_id: &str,
        provider: LyricsProvider,
        sync: SyncKind,
    ) -> u64 {
        let trim = match sync {
            SyncKind::Syllable | SyncKind::Word => self.word_trim_ms,
            SyncKind::Line => self.line_trim_ms,
            SyncKind::Unsynced => 0,
        };
        let total_offset = self
            .global_offset_ms
            .clamp(-MAX_OFFSET_MS, MAX_OFFSET_MS)
            .saturating_add(self.song_offset_ms(track_id, provider))
            .saturating_add(trim.clamp(-MAX_OFFSET_MS, MAX_OFFSET_MS));
        if total_offset >= 0 {
            position_ms.saturating_sub(total_offset as u64)
        } else {
            position_ms.saturating_add(total_offset.unsigned_abs())
        }
    }

    /// Choose the best usable lyrics source for `track_id`:
    /// 1) Explicit pin (if present and usable)
    /// 2) User-imported local lyrics (`LocalSynced` then `LocalPlain`, if usable)
    /// 3) First enabled usable source in `self.order` (demoting ASCII-only QQ Music copies per `#1582`)
    /// 4) Saved Musixmatch fallback (only if usable and no enabled source matched)
    pub fn choose<'a>(&self, track_id: &str, set: &'a LyricsSet) -> Option<&'a LyricsSource> {
        set.select(track_id, self)
    }

    /// Whether translation should be skipped for lyrics in `source_language`:
    /// true when `source_language` matches `target_language` or any listed skip language.
    pub fn skips_translation(&self, source_language: Option<&str>) -> bool {
        let Some(src_base) = source_language.and_then(language_base) else {
            return false;
        };
        if language_base(&self.target_language).as_deref() == Some(src_base.as_str()) {
            return true;
        }
        self.skip_translation_languages
            .iter()
            .filter_map(|l| language_base(l))
            .any(|skip| skip == src_base)
    }
}

/// Parse a user-provided `.lrc` or Enhanced LRC (`<mm:ss.xx>`) document into a `LyricsSource`.
/// Enforces byte, expanded-byte, and line budgets to prevent OOM / CPU DoS.
pub fn parse_lrc(raw: &str) -> Result<LyricsSource, LyricsError> {
    if raw.len() > MAX_LYRICS_BYTES {
        return Err(LyricsError::TooLarge);
    }
    let text = raw.strip_prefix('\u{feff}').unwrap_or(raw);
    let mut file_offset_ms: i64 = 0;
    let mut language: Option<String> = None;
    // (raw_ts_ms, line_idx, allow_word_tags, body)
    let mut raw_entries: Vec<(u64, usize, bool, String)> = Vec::new();
    let mut expanded_bytes: usize = 0;

    for (line_idx, raw_line) in text.lines().enumerate() {
        let trimmed = raw_line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let mut rest = trimmed;
        let mut timestamps: Vec<u64> = Vec::new();

        while let Some(after_open) = rest.strip_prefix('[') {
            let Some(close_pos) = after_open.find(']') else {
                break;
            };
            let tag = &after_open[..close_pos];
            if let Some(ts) = parse_timestamp_ms(tag) {
                timestamps.push(ts);
                rest = &after_open[close_pos + 1..];
            } else {
                // Only treat `[...]` as a metadata tag when no line timestamps precede it;
                // once timestamps were parsed, `[Chorus]` / `[All]` is literal lyric text.
                if timestamps.is_empty() {
                    if let Some((k, v)) = tag.split_once(':') {
                        let key = k.trim().to_ascii_lowercase();
                        let val = v.trim();
                        if key == "offset"
                            && let Ok(ms) = val.parse::<i64>()
                        {
                            file_offset_ms = ms.clamp(-MAX_OFFSET_MS, MAX_OFFSET_MS);
                        } else if (key == "la" || key == "lang") && language.is_none() {
                            language = language_base(val);
                        }
                    }
                    rest = &after_open[close_pos + 1..];
                }
                break;
            }
        }

        if timestamps.is_empty() {
            continue;
        }
        if raw_entries.len().saturating_add(timestamps.len()) > MAX_LYRICS_LINES {
            return Err(LyricsError::TooManyLines);
        }
        let body = sanitize_text(rest);
        let added_bytes = body.len().saturating_mul(timestamps.len());
        expanded_bytes = expanded_bytes.saturating_add(added_bytes);
        if expanded_bytes > MAX_EXPANDED_LYRICS_BYTES {
            return Err(LyricsError::TooLarge);
        }
        // Only attach absolute inline word tags when the line has a single line timestamp.
        let allow_word_tags = timestamps.len() == 1;
        for ts in timestamps {
            raw_entries.push((ts, line_idx, allow_word_tags, body.clone()));
        }
    }

    if raw_entries.is_empty() {
        return Err(LyricsError::Empty);
    }

    let mut lines: Vec<LyricsLine> = Vec::with_capacity(raw_entries.len());
    let mut has_word_sync = false;

    raw_entries.sort_by_key(|(ts, idx, _, _)| (*ts, *idx));

    for (raw_ts, _, allow_word_tags, body) in raw_entries {
        let start_ms = apply_lrc_offset(raw_ts, file_offset_ms);
        let (clean_text, words) =
            parse_enhanced_words(&body, start_ms, file_offset_ms, allow_word_tags);
        if !words.is_empty() {
            has_word_sync = true;
        }
        let instrumental = clean_text.is_empty() || clean_text == "♪" || clean_text == "♫";
        lines.push(LyricsLine {
            start_ms,
            end_ms: None,
            text: clean_text,
            words,
            romanization: None,
            translations: BTreeMap::new(),
            instrumental,
        });
    }

    for i in 0..lines.len() {
        let next_start = lines.get(i + 1).map(|n| n.start_ms);
        if let Some(next_ms) = next_start
            && next_ms >= lines[i].start_ms
        {
            lines[i].end_ms = Some(next_ms);
            if let Some(last_word) = lines[i].words.last_mut()
                && last_word.end_ms.is_none()
                && next_ms >= last_word.start_ms
            {
                last_word.end_ms = Some(next_ms);
            }
        }
    }

    Ok(LyricsSource {
        provider: LyricsProvider::LocalSynced,
        sync: if has_word_sync {
            SyncKind::Word
        } else {
            SyncKind::Line
        },
        language,
        lines,
    })
}

/// Import plain unsynced lyrics text with size/line bounds and control-char sanitization.
pub fn parse_plain(raw: &str, language: Option<&str>) -> Result<LyricsSource, LyricsError> {
    if raw.len() > MAX_LYRICS_BYTES {
        return Err(LyricsError::TooLarge);
    }
    let text = raw.strip_prefix('\u{feff}').unwrap_or(raw);
    let mut lines = Vec::new();
    for raw_line in text.lines() {
        let clean = sanitize_text(raw_line);
        if clean.is_empty() {
            continue;
        }
        if lines.len() >= MAX_LYRICS_LINES {
            return Err(LyricsError::TooManyLines);
        }
        lines.push(LyricsLine {
            start_ms: 0,
            end_ms: None,
            text: clean,
            words: Vec::new(),
            romanization: None,
            translations: BTreeMap::new(),
            instrumental: false,
        });
    }
    if lines.is_empty() {
        return Err(LyricsError::Empty);
    }
    Ok(LyricsSource {
        provider: LyricsProvider::LocalPlain,
        sync: SyncKind::Unsynced,
        language: language.and_then(language_base),
        lines,
    })
}

/// Parses `[mm:ss]`, `[mm:ss.xx]`, `[mm:ss:ff]`, and upstream `#1584`
/// hour-precision timestamps `[HH:MM:SS.xx]` / `[H:MM:SS.xxx]`.
fn parse_timestamp_ms(tag: &str) -> Option<u64> {
    let trimmed = tag.trim();
    if trimmed.is_empty() {
        return None;
    }

    // When a decimal separator (`.` or `,`) is present, parse `H:MM:SS.frac` or `MM:SS.frac`.
    if let Some((time_part, frac_str)) = trimmed.split_once(['.', ',']) {
        if frac_str.is_empty()
            || frac_str.len() > 3
            || !frac_str.bytes().all(|b| b.is_ascii_digit())
        {
            return None;
        }
        let raw_f: u64 = frac_str.parse().ok()?;
        let frac_ms = match frac_str.len() {
            1 => raw_f * 100,
            2 => raw_f * 10,
            3 => raw_f,
            _ => return None,
        };
        let parts: Vec<&str> = time_part.split(':').collect();
        return match parts.as_slice() {
            [min_str, sec_str] => {
                if min_str.is_empty()
                    || !min_str.bytes().all(|b| b.is_ascii_digit())
                    || sec_str.is_empty()
                    || sec_str.len() > 2
                    || !sec_str.bytes().all(|b| b.is_ascii_digit())
                {
                    return None;
                }
                let mins: u64 = min_str.parse().ok()?;
                let secs: u64 = sec_str.parse().ok()?;
                if secs >= 60 {
                    return None;
                }
                mins.checked_mul(60_000)?
                    .checked_add(secs * 1000)?
                    .checked_add(frac_ms)
            }
            [hour_str, min_str, sec_str] => {
                if hour_str.is_empty()
                    || hour_str.len() > 3
                    || !hour_str.bytes().all(|b| b.is_ascii_digit())
                    || min_str.is_empty()
                    || min_str.len() > 2
                    || !min_str.bytes().all(|b| b.is_ascii_digit())
                    || sec_str.is_empty()
                    || sec_str.len() > 2
                    || !sec_str.bytes().all(|b| b.is_ascii_digit())
                {
                    return None;
                }
                let hours: u64 = hour_str.parse().ok()?;
                let mins: u64 = min_str.parse().ok()?;
                let secs: u64 = sec_str.parse().ok()?;
                if mins >= 60 || secs >= 60 {
                    return None;
                }
                hours
                    .checked_mul(3_600_000)?
                    .checked_add(mins * 60_000)?
                    .checked_add(secs * 1000)?
                    .checked_add(frac_ms)
            }
            _ => None,
        };
    }

    // Legacy `mm:ss` or `mm:ss:ff` (colon-separated centiseconds).
    let (min_str, sec_part) = trimmed.split_once(':')?;
    if min_str.is_empty() || !min_str.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let mins: u64 = min_str.parse().ok()?;
    let (sec_str, frac_ms) = match sec_part.split_once(':') {
        Some((s, f)) => {
            if f.is_empty() || f.len() > 3 || !f.bytes().all(|b| b.is_ascii_digit()) {
                return None;
            }
            let raw_f: u64 = f.parse().ok()?;
            let ms = match f.len() {
                1 => raw_f * 100,
                2 => raw_f * 10,
                3 => raw_f,
                _ => return None,
            };
            (s, ms)
        }
        None => (sec_part, 0),
    };
    if sec_str.is_empty() || sec_str.len() > 2 || !sec_str.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let secs: u64 = sec_str.parse().ok()?;
    if secs >= 60 {
        return None;
    }
    mins.checked_mul(60_000)?
        .checked_add(secs * 1000)?
        .checked_add(frac_ms)
}

fn apply_lrc_offset(ts_ms: u64, offset_ms: i64) -> u64 {
    if offset_ms >= 0 {
        ts_ms.saturating_sub(offset_ms as u64)
    } else {
        ts_ms.saturating_add(offset_ms.unsigned_abs())
    }
}

fn sanitize_text(s: &str) -> String {
    s.chars()
        .filter(|&c| !c.is_control() || c == ' ')
        .collect::<String>()
        .trim()
        .to_owned()
}

/// Strictly O(N) check for a bounded `<mm:ss.xxx>` tag starting right after `<`.
fn find_bounded_tag_end(after_open: &str) -> Option<usize> {
    let limit = after_open.len().min(MAX_INLINE_TAG_BYTES);
    for (idx, &b) in after_open.as_bytes()[..limit].iter().enumerate() {
        if b == b'>' {
            return Some(idx);
        }
        if b == b'<' {
            return None;
        }
    }
    None
}

/// Parse Enhanced LRC inline `<mm:ss.xx>` word tags in strictly O(N) time.
/// Preserves literal `<` characters inside word text, attaches leading untimed text to
/// `line_start_ms`, enforces non-decreasing `word.start_ms` for binary search, and strips
/// trailing-only tags even if no words follow.
fn parse_enhanced_words(
    body: &str,
    line_start_ms: u64,
    file_offset_ms: i64,
    keep_words: bool,
) -> (String, Vec<LyricsWord>) {
    if !body.contains('<') {
        return (body.to_owned(), Vec::new());
    }
    let mut words: Vec<LyricsWord> = Vec::new();
    let mut plain = String::new();
    let mut pending_text = String::new();
    let mut rest = body;
    let mut current_start: Option<u64> = None;
    let mut last_word_ts: u64 = 0;
    let mut saw_valid_tag = false;

    while let Some(open) = rest.find('<') {
        let before = &rest[..open];
        let after_open = &rest[open + 1..];
        let parsed_tag = find_bounded_tag_end(after_open)
            .and_then(|close| parse_timestamp_ms(&after_open[..close]).map(|ts| (close, ts)));

        if let Some((close, raw_ts)) = parsed_tag {
            saw_valid_tag = true;
            pending_text.push_str(before);
            let ts_raw = apply_lrc_offset(raw_ts, file_offset_ms);
            let ts = ts_raw.max(last_word_ts);

            if !pending_text.is_empty() {
                plain.push_str(&pending_text);
                if keep_words {
                    let word_start = current_start.unwrap_or(line_start_ms).max(last_word_ts);
                    let word_end = ts.max(word_start);
                    words.push(LyricsWord {
                        text: std::mem::take(&mut pending_text),
                        start_ms: word_start,
                        end_ms: Some(word_end),
                    });
                } else {
                    pending_text.clear();
                }
            } else if keep_words
                && let Some(last) = words.last_mut()
                && last.end_ms.is_none()
            {
                last.end_ms = Some(ts.max(last.start_ms));
            }
            current_start = Some(ts);
            last_word_ts = ts;
            rest = &after_open[close + 1..];
        } else {
            // Literal '<' (e.g. "<3" or "a < b"): keep inside pending_text without dropping prefix.
            pending_text.push_str(&rest[..=open]);
            rest = after_open;
        }
    }

    pending_text.push_str(rest);
    if !pending_text.is_empty() {
        plain.push_str(&pending_text);
        if keep_words && saw_valid_tag {
            let word_start = current_start.unwrap_or(line_start_ms).max(last_word_ts);
            words.push(LyricsWord {
                text: pending_text,
                start_ms: word_start,
                end_ms: None,
            });
        }
    }

    if !saw_valid_tag {
        (body.to_owned(), Vec::new())
    } else if keep_words {
        (plain.trim().to_owned(), words)
    } else {
        (plain.trim().to_owned(), Vec::new())
    }
}

/// Upstream `#1531`: returns `false` when a track's normalized language base is
/// in the user's `no_romanize_languages` list so original script is preserved.
pub fn should_romanize(language_code: Option<&str>, no_romanize_languages: &[String]) -> bool {
    let Some(base) = language_code.and_then(language_base) else {
        return true;
    };
    !no_romanize_languages
        .iter()
        .filter_map(|lang| language_base(lang))
        .any(|excluded| excluded == base)
}

/// Upstream `#1582`: demotes QQ Music lyric copies that have lost accented/non-ASCII
/// diacritics so properly accented lyrics rank higher.
pub fn qq_music_accent_penalty(provider_key: &str, text: &str) -> i32 {
    if !provider_key.eq_ignore_ascii_case("qqmusic")
        && !provider_key.eq_ignore_ascii_case("qq_music")
    {
        return 0;
    }
    let has_non_ascii = text.chars().any(|c| !c.is_ascii());
    if has_non_ascii { 0 } else { -1 }
}

/// Returns `true` when `ch` is a Unicode combining/extending mark that must stay
/// attached to its preceding base character (Vietnamese combining diacritics,
/// Telugu/Indic vowel signs & virama, variation selectors, and ZWJ).
#[inline]
fn is_extending_cluster_char(ch: char) -> bool {
    let cp = ch as u32;
    matches!(
        cp,
        0x0300..=0x036F   // Combining Diacritical Marks (Vietnamese NFD, Latin)
        | 0x1AB0..=0x1AFF // Combining Diacritical Marks Extended
        | 0x1DC0..=0x1DFF // Combining Diacritical Marks Supplement
        | 0x20D0..=0x20FF // Combining Diacritical Marks for Symbols
        | 0xFE20..=0xFE2F // Combining Half Marks
        | 0xFE00..=0xFE0F // Variation Selectors
        | 0x200C..=0x200D // ZWNJ / ZWJ
        | 0x0900..=0x0903 | 0x093A..=0x094F | 0x0951..=0x0957 | 0x0962..=0x0963 // Devanagari marks
        | 0x0C00..=0x0C04 | 0x0C3E..=0x0C56 | 0x0C62..=0x0C63 // Telugu vowel signs & virama
    )
}

/// Upstream `#1624`: splits `text` into grapheme clusters so combining marks
/// (Vietnamese NFD accents, Telugu matras/virama conjuncts, ZWJ sequences) are
/// never torn apart during karaoke sweep or line wrapping.
pub fn split_grapheme_clusters(text: &str) -> Vec<&str> {
    if text.is_empty() {
        return Vec::new();
    }
    let mut clusters = Vec::new();
    let mut start = 0usize;
    let mut prev_was_joiner = false;

    for (idx, ch) in text.char_indices() {
        if idx == 0 {
            prev_was_joiner = ch == '\u{200D}' || ch == '\u{0C4D}' || ch == '\u{094D}';
            continue;
        }
        let extends = is_extending_cluster_char(ch) || prev_was_joiner;
        if !extends {
            clusters.push(&text[start..idx]);
            start = idx;
        }
        prev_was_joiner = ch == '\u{200D}' || ch == '\u{0C4D}' || ch == '\u{094D}';
    }
    clusters.push(&text[start..]);
    clusters
}

/// Splits `text` at a grapheme-cluster boundary corresponding to `progress` in `[0.0, 1.0]`
/// (`#1624`), guaranteeing valid UTF-8 and intact diacritics/Indic ligatures.
pub fn highlight_prefix_by_progress(text: &str, progress: f32) -> (&str, &str) {
    if text.is_empty() {
        return ("", "");
    }
    let clamped = progress.clamp(0.0, 1.0);
    if clamped <= 0.0 {
        return ("", text);
    }
    if clamped >= 1.0 {
        return (text, "");
    }
    let clusters = split_grapheme_clusters(text);
    let take_count = ((clusters.len() as f32) * clamped).round() as usize;
    let take_count = take_count.min(clusters.len());
    let byte_offset: usize = clusters[..take_count].iter().map(|c| c.len()).sum();
    text.split_at(byte_offset)
}

#[cfg(test)]
mod upstream_lyrics_delta_tests {
    use super::*;

    #[test]
    fn no_romanize_preserves_original_script_and_qq_accent_penalty_demotes_ascii_only() {
        let excluded = vec!["vi-VN".to_owned(), "ja".to_owned()];
        assert!(!should_romanize(Some("vi"), &excluded));
        assert!(!should_romanize(Some("ja-JP"), &excluded));
        assert!(should_romanize(Some("ko-KR"), &excluded));
        assert!(should_romanize(None, &excluded));

        assert_eq!(qq_music_accent_penalty("qqmusic", "Mua dem pho co Ha Noi"), -1);
        assert_eq!(qq_music_accent_penalty("qqmusic", "Mưa đêm phố cổ Hà Nội"), 0);
        assert_eq!(qq_music_accent_penalty("lrclib", "Plain ASCII English"), 0);
    }

    #[test]
    fn parses_hour_lrc_timestamps_and_preserves_word_timed_lines_1584() {
        let raw = "[1:02:03.45]<1:02:03.45>Hour <1:02:04.500>mark <01:02:05.75>lyric\n\
                   [01:02:07.00]Next hour line\n";
        let parsed = parse_lrc(raw).expect("hour timestamp LRC should parse");
        assert_eq!(parsed.sync, SyncKind::Word);
        assert_eq!(parsed.lines.len(), 2);
        assert_eq!(parsed.lines[0].start_ms, 3_723_450);
        assert_eq!(parsed.lines[0].text, "Hour mark lyric");
        assert_eq!(parsed.lines[0].words.len(), 3);
        assert_eq!(parsed.lines[0].words[0].start_ms, 3_723_450);
        assert_eq!(parsed.lines[0].words[1].start_ms, 3_724_500);
        assert_eq!(parsed.lines[0].words[2].start_ms, 3_725_750);
        assert_eq!(parsed.lines[1].start_ms, 3_727_000);
    }

    #[test]
    fn preserves_vietnamese_and_telugu_grapheme_clusters_1624() {
        // NFD Vietnamese "ế" = 'e' + U+0302 + U+0301
        let vi_nfd = "Ti\u{0065}\u{0302}\u{0301}ng";
        let clusters = split_grapheme_clusters(vi_nfd);
        assert_eq!(clusters, vec!["T", "i", "e\u{0302}\u{0301}", "n", "g"]);
        let (left, right) = highlight_prefix_by_progress(vi_nfd, 0.6);
        assert_eq!(left, "Tie\u{0302}\u{0301}");
        assert_eq!(right, "ng");

        // Telugu conjunct "తెలుగు" (te-lu-gu with vowel signs)
        let telugu = "తెలుగు";
        let t_clusters = split_grapheme_clusters(telugu);
        assert_eq!(t_clusters, vec!["తె", "లు", "గు"]);
    }

    #[test]
    fn lyrics_set_select_resolved_respects_no_romanize_1531() {
        let mut prefs = LyricsPreferences::default();
        prefs.no_romanize_languages = vec!["vi-VN".to_owned()];

        let set = LyricsSet {
            sources: vec![LyricsSource {
                provider: LyricsProvider::LrclibSynced,
                sync: SyncKind::Line,
                language: Some("vi".to_owned()),
                lines: vec![LyricsLine {
                    start_ms: 1_000,
                    end_ms: Some(4_000),
                    text: "Mưa đêm phố cổ".to_owned(),
                    words: vec![],
                    romanization: Some("Mua dem pho co".to_owned()),
                    translations: BTreeMap::new(),
                    instrumental: false,
                }],
            }],
        };

        let resolved = set.select_resolved("t1", &prefs).expect("resolved lyrics");
        assert_eq!(resolved.lines[0].romanization, None);

        // Switching language to Korean keeps romanization.
        let mut ko_set = set.clone();
        ko_set.sources[0].language = Some("ko-KR".to_owned());
        let ko_resolved = ko_set.select_resolved("t1", &prefs).expect("ko resolved");
        assert_eq!(
            ko_resolved.lines[0].romanization.as_deref(),
            Some("Mua dem pho co")
        );
    }
}
