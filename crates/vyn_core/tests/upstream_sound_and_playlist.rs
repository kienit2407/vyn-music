//! Upstream parity integration tests for per-track/per-output audio sound profiles
//! and portable metadata-only playlist export/import (CSV, JSON, M3U8, Apple XML).

use std::fs;
use std::path::PathBuf;

use vyn_core::model::{Link, Track};
use vyn_core::playlist_io::{
    MAX_PLAYLIST_IO_BYTES, MAX_PLAYLIST_TRACKS, PlaylistIoError, PortablePlaylist, PortableTrack,
    export_csv, export_json, export_m3u8, formula_like, import_apple_xml, import_csv, import_json,
    import_m3u8,
};
use vyn_core::sound_profile::{
    CrossfeedPreset, LEGACY_SONG_SOUND_FILE, NormalizationConfig, OutputRouteKey, RoomPreset,
    SOUND_PROFILES_FILE, SoundProfile, SoundProfileStore, SoundStoreError, StereoProfile,
    VibePreset, lowest_semitones,
};

struct TempDir(PathBuf);

impl TempDir {
    fn new(prefix: &str) -> Self {
        let dir = std::env::temp_dir().join(format!("vyn-core-{prefix}-{}", uuid::Uuid::new_v4()));
        fs::create_dir_all(&dir).unwrap();
        Self(dir)
    }

    fn path(&self) -> &std::path::Path {
        &self.0
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

#[test]
fn sound_profile_bounds_vibes_and_stereo_frames_are_deterministic() {
    let mut base = SoundProfile::default();
    base.eq_on = true;
    base.eq_gains[0] = 6.0;
    base.night_mode = true;

    for (vibe, rate, keep, reverb, room) in [
        (VibePreset::Normal, 1.0, true, 0, RoomPreset::Room),
        (VibePreset::Slowed, 0.85, false, 55, RoomPreset::Hall),
        (VibePreset::Daycore, 0.75, false, 65, RoomPreset::BigHall),
        (VibePreset::Nightcore, 1.25, false, 0, RoomPreset::Room),
        (VibePreset::SpedUp, 1.15, true, 10, RoomPreset::Room),
    ] {
        let applied = vibe.apply(base.clone());
        assert_eq!(
            (
                applied.speed,
                applied.keep_pitch,
                applied.transpose,
                applied.reverb,
                applied.room
            ),
            (rate, keep, 0, reverb, room)
        );
        // Vibe never overwrites EQ or night mode.
        assert!(applied.eq_on);
        assert_eq!(applied.eq_gains[0], 6.0);
        assert!(applied.night_mode);
        assert_eq!(applied.effective_tempo(false), (rate, keep, 0));
        // Jam forces normal playback tempo.
        assert_eq!(applied.effective_tempo(true), (1.0, keep, 0));
    }

    // Extreme / NaN / Inf / -0.0 values are strictly bounded.
    let dirty = SoundProfile {
        eq_on: true,
        eq_gains: [
            f32::NAN,
            f32::INFINITY,
            f32::NEG_INFINITY,
            99.0,
            -99.0,
            -0.0,
            0.0,
            1.0,
            -1.0,
            12.0,
        ],
        eq_no_clip: true,
        tempo_on: true,
        speed: f32::NAN,
        keep_pitch: true,
        transpose: -99,
        reverb: 255,
        room: RoomPreset::Hall,
        stereo: StereoProfile {
            crossfeed: CrossfeedPreset::Medium,
            mono: false,
            balance: 127,
        },
        night_mode: false,
        normalization: NormalizationConfig {
            enabled: true,
            target_lufs: f32::NAN,
            ceiling_db: 5.0,
        },
    };
    let clean = dirty.bounded();
    assert_eq!(clean.eq_gains[0], 0.0);
    assert_eq!(clean.eq_gains[1], 0.0);
    assert_eq!(clean.eq_gains[2], 0.0);
    assert_eq!(clean.eq_gains[3], 12.0);
    assert_eq!(clean.eq_gains[4], -12.0);
    assert_eq!(clean.eq_gains[5].to_bits(), 0.0_f32.to_bits());
    assert_eq!(clean.speed, 1.0);
    assert_eq!(clean.transpose, -12);
    assert_eq!(clean.reverb, 100);
    assert_eq!(clean.stereo.balance, 100);
    assert_eq!(clean.normalization.target_lufs, -14.0);
    assert_eq!(clean.normalization.ceiling_db, 0.0);

    // At 2.0x with keep_pitch, lowest transpose is 0 (parity with audio::tempo).
    assert_eq!(lowest_semitones(2.0, true), 0);
    assert_eq!(lowest_semitones(1.5, true), -5);
    assert_eq!(lowest_semitones(2.0, false), -12);

    // Synthetic stereo frame verification: mono fold (including f32::MAX), hard pan, -0.0 & NaN safety.
    let mono_center = StereoProfile {
        crossfeed: CrossfeedPreset::Off,
        mono: true,
        balance: 0,
    };
    assert_eq!(mono_center.apply_frame([1.0, 0.0]), [0.5, 0.5]);
    assert!(mono_center.apply_frame([f32::MAX, f32::MAX])[0].is_finite());

    let hard_left = StereoProfile {
        crossfeed: CrossfeedPreset::Off,
        mono: false,
        balance: -100,
    };
    let out_left = hard_left.apply_frame([0.5, 0.5]);
    assert!((out_left[0] - 0.5 * std::f32::consts::SQRT_2).abs() < 1e-5);
    assert!(out_left[1].abs() < 1e-5);
    assert_eq!(hard_left.apply_frame([f32::NAN, 0.5]), [0.0, 0.0]);

    let hard_right = StereoProfile {
        crossfeed: CrossfeedPreset::Off,
        mono: false,
        balance: 100,
    };
    let out_right = hard_right.apply_frame([-1.0, 1.0]);
    assert_eq!(out_right[0].to_bits(), 0.0_f32.to_bits());
}

#[test]
fn sound_store_switches_routes_mid_track_preserves_legacy_and_survives_adversarial_keys() {
    let dir = TempDir::new("sound-store");
    let speaker = OutputRouteKey::Speaker;
    // Adversarial Bluetooth names: >= 65 chars with space at index 63, colons, control chars.
    let long_bt = OutputRouteKey::Bluetooth(format!("{} Pro", "a".repeat(63)));
    let colon_bt = OutputRouteKey::Bluetooth(":   :".into());
    let track_a = "aaa12345678";
    let track_b = "bbb12345678";

    // Route storage keys must be strictly idempotent across round-trip reload.
    for route in [&speaker, &long_bt, &colon_bt] {
        let key = route.storage_key();
        let reparsed = OutputRouteKey::from_storage_key(&key).unwrap();
        assert_eq!(reparsed.storage_key(), key);
    }

    // 1. Legacy 1.0.x mobile-song-sound.json (3 EQ fields only) preserves usual speed/reverb.
    fs::write(
        dir.path().join(LEGACY_SONG_SOUND_FILE),
        r#"{"aaa12345678":{"on":true,"gains":[3,0,0,0,0,0,0,0,0,0],"no_clip":true}}"#,
    )
    .unwrap();
    let mut store = SoundProfileStore::load_from_dir(dir.path()).unwrap();
    assert!(store.has_track(track_a));

    // Forgetting an absent track does not write sound-profiles.json or shadow legacy file.
    let usual = VibePreset::Slowed.apply(SoundProfile::default());
    assert_eq!(
        store.forget_track(dir.path(), track_b, &usual).unwrap(),
        usual
    );
    assert!(!dir.path().join(SOUND_PROFILES_FILE).exists());

    // 2. Per-output route profiles stay isolated and survive reload even with long BT names.
    let mut speaker_prof = SoundProfile::default();
    speaker_prof.eq_on = true;
    speaker_prof.eq_gains[9] = -4.0;
    speaker_prof.night_mode = true;
    store
        .remember_output(dir.path(), &speaker, &speaker_prof)
        .unwrap();

    let mut bt_prof = SoundProfile::default();
    bt_prof.eq_on = true;
    bt_prof.eq_gains[0] = 4.5;
    bt_prof.stereo.crossfeed = CrossfeedPreset::Light;
    store
        .remember_output(dir.path(), &long_bt, &bt_prof)
        .unwrap();

    // 3. Mid-track route switching updates baseline and re-applies per-track override cleanly.
    let on_speaker = store.enter_track_on_route(&speaker, track_a, &SoundProfile::default(), false);
    assert_eq!(on_speaker.eq_gains[0], 3.0);
    assert!(on_speaker.night_mode);

    let on_bt = store.switch_route(&long_bt, &SoundProfile::default());
    assert_eq!(on_bt.eq_gains[0], 3.0); // track_a EQ override still applied on BT
    assert_eq!(on_bt.stereo.crossfeed, CrossfeedPreset::Light); // BT route crossfeed active
    assert!(!on_bt.night_mode); // speaker night_mode no longer leaks onto BT!

    // Leaving track restores Bluetooth route baseline, NOT stale Speaker baseline.
    let after_leave = store.leave_track(&on_bt);
    assert_eq!(after_leave, bt_prof);

    // 4. Saving a profile for a NON-CURRENT track must NOT corrupt current track baseline/override.
    let active_a = store.enter_track(track_a, &usual, false);
    assert_eq!(active_a.eq_gains[0], 3.0);
    let mut custom_b = SoundProfile::default();
    custom_b.eq_on = true;
    custom_b.eq_gains[2] = 9.0;
    store
        .remember_track(dir.path(), track_b, &custom_b)
        .unwrap();
    // Leaving track_a still restores `usual` (NOT custom_b)!
    assert_eq!(store.leave_track(&active_a), usual);

    // 5. Reload from 1.1.0 sound-profiles.json preserves long BT route and both tracks.
    let mut reloaded = SoundProfileStore::load_from_dir(dir.path()).unwrap();
    assert_eq!(reloaded.output_count(), 2);
    assert_eq!(reloaded.track_count(), 2);
    assert_eq!(
        reloaded.output_profile(&long_bt).unwrap().stereo.crossfeed,
        CrossfeedPreset::Light
    );

    // Future schema version or unknown root JSON is rejected (never silently wiped).
    assert_eq!(
        SoundProfileStore::from_json_bytes(br#"{"version":99,"per_track":{},"per_output":{}}"#)
            .unwrap_err(),
        SoundStoreError::UnsupportedVersion(99)
    );
    assert_eq!(
        SoundProfileStore::from_json_bytes(br#"{"unrelated":true}"#).unwrap_err(),
        SoundStoreError::MalformedData
    );

    // Failed write never mutates in-memory store; invalid track ID is rejected.
    let missing_dir = dir.path().join("does-not-exist");
    assert!(
        reloaded
            .remember_track(&missing_dir, "ccc12345678", &bt_prof)
            .is_err()
    );
    assert!(!reloaded.has_track("ccc12345678"));
    assert_eq!(
        reloaded.remember_track(dir.path(), "../evil", &bt_prof),
        Err(SoundStoreError::InvalidTrackId)
    );

    // Forget restores usual profile cleanly.
    let active = reloaded.enter_track(track_a, &usual, false);
    let restored = reloaded.forget_track(dir.path(), track_a, &active).unwrap();
    assert_eq!(restored, usual);
    assert!(!reloaded.has_track(track_a));
}

#[test]
fn portable_csv_json_and_m3u8_round_trip_unicode_quotes_and_formulas_safely() {
    let domain_tracks = vec![
        Track {
            id: "dQw4w9WgXcQ".into(),
            title: "東京, \"live\"\nEncore".into(),
            artists: vec![
                Link {
                    name: "Björk".into(),
                    id: None,
                },
                Link {
                    name: "Sơn Tùng".into(),
                    id: None,
                },
            ],
            album: Some(Link {
                name: "Đêm Mùa Đông".into(),
                id: None,
            }),
            duration: Some(215),
            ..Track::default()
        },
        Track {
            id: "-x_12345678".into(),
            title: "=HYPERLINK(\"http://evil.invalid\")".into(),
            artists: vec![Link {
                name: "+1".into(),
                id: None,
            }],
            album: Some(Link {
                name: "@me".into(),
                id: None,
            }),
            duration: None,
            ..Track::default()
        },
        Track {
            id: "device-audio-0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
                .into(),
            title: "'Till I Collapse".into(),
            artists: vec![Link {
                name: "Local Fixture".into(),
                id: None,
            }],
            album: None,
            duration: Some(180),
            ..Track::default()
        },
    ];
    let portable: Vec<PortableTrack> = domain_tracks
        .iter()
        .map(PortableTrack::from_track)
        .collect();
    let playlist = PortablePlaylist {
        name: "Việt & Synth Mix".into(),
        id: Some("PL1234567890".into()),
        description: Some("Metadata-only fixture".into()),
        tracks: portable.clone(),
    };

    // CSV: BOM, formula escaping (including Unicode whitespace), Unicode/newline/quote round-trip.
    let csv = export_csv(&portable).unwrap();
    assert!(csv.starts_with('\u{feff}'));
    assert!(csv.contains("\"'=HYPERLINK(\"\"http://evil.invalid\"\")\""));
    assert!(csv.contains("\"'+1\""));
    assert!(csv.contains("\"'@me\""));
    assert!(formula_like(" =SUM(A1)"));
    assert!(formula_like("\u{00A0}=SUM(A1)"));
    assert!(!formula_like("'Till I Collapse"));
    let csv_import = import_csv(csv.as_bytes()).unwrap();
    assert_eq!(csv_import.skipped_uris, 0);
    assert_eq!(csv_import.skipped_entries, 0);
    assert_eq!(csv_import.playlist.tracks, portable);

    // JSON: round-trip matches schema and handles UTF-8 BOM.
    let json = export_json(&playlist).unwrap();
    assert!(json.contains("\"trackCount\": 3"));
    assert!(!json.contains("file://"));
    let bom_json = format!("\u{feff}{json}");
    let json_import = import_json(bom_json.as_bytes()).unwrap();
    assert_eq!(json_import.skipped_uris, 0);
    assert_eq!(json_import.playlist, playlist);

    // M3U8: single-line safe headers, canonical YTM URL + urn:vyn:track, float duration parsing.
    let m3u8 = export_m3u8(&playlist).unwrap();
    assert!(m3u8.starts_with("#EXTM3U\n#PLAYLIST:Việt & Synth Mix\n"));
    assert!(m3u8.contains("https://music.youtube.com/watch?v=dQw4w9WgXcQ"));
    let m3u8_import = import_m3u8(m3u8.as_bytes()).unwrap();
    assert_eq!(m3u8_import.skipped_uris, 0);
    assert_eq!(m3u8_import.playlist.name, "Việt & Synth Mix");
    assert_eq!(m3u8_import.playlist.tracks.len(), 3);
    assert_eq!(
        m3u8_import.playlist.tracks[2].to_track().id,
        domain_tracks[2].id
    );

    let float_m3u = b"#EXTM3U\n#EXTINF:183.6,Artist - Float Song\nhttps://youtu.be/aaa12345678\n";
    let float_res = import_m3u8(float_m3u).unwrap();
    assert_eq!(float_res.playlist.tracks[0].duration_seconds, Some(184));
}

#[test]
fn playlist_importers_block_leaks_xxe_comments_cdata_and_dos_floods() {
    // 1. M3U8 with local paths, credentials, secret query/fragment/percent-encoded params, bad port.
    let hostile_m3u = "\
#EXTM3U
#PLAYLIST:Hostile Fixture
#EXTINF:120,Alice - Local Song
/Users/alice/Music/private_song.mp3
#EXTINF:90,Bob - Cred Leak
https://user:secretpass@music.youtube.com/watch?v=dQw4w9WgXcQ
#EXTINF:180,Carol - Token Leak
https://music.youtube.com/watch?v=dQw4w9WgXcQ&%74oken=supersecret123
#EXTINF:100,Eve - Fragment Secret
https://music.youtube.com/watch?v=dQw4w9WgXcQ#access_token=abc
#EXTINF:110,Frank - Bad Port
https://music.youtube.com:notaport/watch?v=dQw4w9WgXcQ
file:///C:/Users/bob/secret.flac
http://127.0.0.1:8080/internal.mp3
#EXTINF:200,Dave - Clean Track
HTTPS://youtu.be/aaa12345678
";
    let report = import_m3u8(hostile_m3u.as_bytes()).unwrap();
    assert_eq!(report.skipped_uris, 7);
    assert_eq!(report.skipped_entries, 2);
    assert_eq!(report.playlist.tracks.len(), 6);
    for t in &report.playlist.tracks[..5] {
        assert_eq!(t.url, None);
        assert_eq!(t.video_id, None);
    }
    assert_eq!(
        report.playlist.tracks[5].url.as_deref(),
        Some("https://music.youtube.com/watch?v=aaa12345678")
    );

    // 2. Dirty PortableTrack cannot leak private path or credentials on export either.
    let dirty_track = PortableTrack {
        title: "Clean Title".into(),
        artists: vec!["Artist".into()],
        album: None,
        duration_seconds: Some(60),
        video_id: Some("/Users/me/secret.mp3".into()),
        url: Some("https://me:pass@example.com/a?api_key=123".into()),
    };
    let exported_json = export_json(&PortablePlaylist {
        name: "Safe".into(),
        id: Some("../bad-id".into()),
        description: None,
        tracks: vec![dirty_track.clone()],
    })
    .unwrap();
    assert!(!exported_json.contains("/Users/"));
    assert!(!exported_json.contains("api_key"));
    assert!(!exported_json.contains("pass@"));
    assert!(!exported_json.contains("../bad-id"));

    let exported_csv = export_csv(&[dirty_track]).unwrap();
    assert!(!exported_csv.contains("/Users/"));
    assert!(!exported_csv.contains("api_key"));

    // 3. Apple XML with DOCTYPE PUBLIC, comments containing tags, CDATA, self-closing tags,
    //    whitespace `<true />`, and `<Playlists><array><dict><key>Playlist Items</key>...`.
    let apple_xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple Computer//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<!-- <dict><key>Name</key><string>Ghost Comment Track</string><key>Artist</key><string>Bad</string></dict> -->
<dict>
  <key>Tracks</key>
  <dict>
    <key>101</key>
    <dict>
      <key>Track ID</key><integer>101</integer>
      <key>Compilation</key><true />
      <key>Album</key><string/>
      <key>Name</key><string><![CDATA[Rain & </string> Coffee]]></string>
      <key>Artist</key><string>Lo-Fi &#x266A;&#0; Lab</string>
      <key>Total Time</key><integer>195400</integer>
      <key>Location</key><string>file://localhost/Users/private/Music/rain.m4a</string>
    </dict>
  </dict>
  <key>Playlists</key>
  <array>
    <dict>
      <key>Name</key><string>Focus Apple List</string>
      <key>Playlist Items</key>
      <array>
        <dict><key>Track ID</key><integer>101</integer></dict>
      </array>
    </dict>
  </array>
</dict>
</plist>"#;
    let xml_report = import_apple_xml(apple_xml.as_bytes()).unwrap();
    assert_eq!(xml_report.skipped_uris, 1);
    assert_eq!(xml_report.skipped_entries, 0);
    assert_eq!(xml_report.playlist.name, "Focus Apple List");
    assert_eq!(xml_report.playlist.tracks.len(), 1);
    let t = &xml_report.playlist.tracks[0];
    assert_eq!(t.title, "Rain & </string> Coffee");
    assert_eq!(t.artists, vec!["Lo-Fi ♪ Lab"]); // NUL &#0; stripped!
    assert_eq!(t.album, None); // <string/> consumed Album without shifting Name!
    assert_eq!(t.duration_seconds, Some(195));
    assert_eq!(t.url, None);

    // 4. XXE / DTD internal subset rejected.
    let xxe = b"<!DOCTYPE plist [<!ENTITY xxe SYSTEM \"file:///etc/passwd\">]><plist></plist>";
    assert_eq!(
        import_apple_xml(xxe),
        Err(PlaylistIoError::UnsafeXmlConstruct)
    );
    let dtd_subset = b"<!DOCTYPE plist [<!ELEMENT foo ANY>]><plist></plist>";
    assert_eq!(
        import_apple_xml(dtd_subset),
        Err(PlaylistIoError::UnsafeXmlConstruct)
    );

    // 5. Adversarial DoS regression tests:
    //    (a) Large `&`-flood in Apple XML must finish in O(N) time without hanging.
    let mut amp_xml = String::from(
        "<plist><dict><key>Tracks</key><dict><key>1</key><dict><key>Track ID</key><integer>1</integer><key>Name</key><string>",
    );
    amp_xml.push_str(&"&".repeat(200_000));
    amp_xml.push_str("</string></dict></dict></dict></plist>");
    let amp_report = import_apple_xml(amp_xml.as_bytes()).unwrap();
    assert_eq!(amp_report.playlist.tracks[0].title.len(), 200_000);

    //    (b) Huge newline/comma CSV floods stay bounded in O(1) memory.
    let mut nl_csv = String::from("title\n");
    nl_csv.push_str(&"\n".repeat(200_000));
    nl_csv.push_str("Surviving Track\n");
    let nl_report = import_csv(nl_csv.as_bytes()).unwrap();
    assert_eq!(nl_report.playlist.tracks.len(), 1);

    let mut comma_csv = String::from("title");
    comma_csv.push_str(&",".repeat(100_000));
    comma_csv.push_str("\nFirstCol");
    comma_csv.push_str(&",".repeat(100_000));
    let comma_report = import_csv(comma_csv.as_bytes()).unwrap();
    assert_eq!(comma_report.playlist.tracks.len(), 1);
    assert_eq!(comma_report.playlist.tracks[0].title, "FirstCol");

    //    (c) JSON > MAX_PLAYLIST_TRACKS aborts immediately during streaming deserialization.
    let mut huge_json = String::from(r#"{"tracks":["#);
    for i in 0..=MAX_PLAYLIST_TRACKS {
        if i > 0 {
            huge_json.push(',');
        }
        huge_json.push_str(r#"{"title":"t"}"#);
    }
    huge_json.push_str("]}");
    assert_eq!(
        import_json(huge_json.as_bytes()),
        Err(PlaylistIoError::TooManyTracks)
    );
    // Unrelated JSON object missing `tracks` is rejected.
    assert!(matches!(
        import_json(b"{}"),
        Err(PlaylistIoError::MalformedInput(_))
    ));

    // Size cap and track count cap are strictly enforced.
    let oversized = vec![b'a'; MAX_PLAYLIST_IO_BYTES + 1];
    assert_eq!(import_csv(&oversized), Err(PlaylistIoError::InputTooLarge));
    assert_eq!(import_json(&oversized), Err(PlaylistIoError::InputTooLarge));
    assert_eq!(import_m3u8(&oversized), Err(PlaylistIoError::InputTooLarge));
    assert_eq!(
        import_apple_xml(&oversized),
        Err(PlaylistIoError::InputTooLarge)
    );

    let too_many = vec![PortableTrack::default(); MAX_PLAYLIST_TRACKS + 1];
    assert_eq!(export_csv(&too_many), Err(PlaylistIoError::TooManyTracks));

    // 6. Multi-byte UTF-8 inputs crossing byte 8 (URI) and byte 9 (XML tag) must never panic.
    let utf8_m3u = "#EXTM3U\n#EXTINF:60,Artist - Bài Hát\naaa_đêm_nhạc\naaaaaaaé\n";
    let utf8_m3u_res = import_m3u8(utf8_m3u.as_bytes()).unwrap();
    assert_eq!(utf8_m3u_res.skipped_uris, 2);
    assert_eq!(utf8_m3u_res.playlist.tracks.len(), 1);
    assert_eq!(utf8_m3u_res.playlist.tracks[0].url, None);

    let utf8_xml = "<plist><dict><a🎉🎉/><đêm_nhạc/></dict></plist>";
    let utf8_xml_res = import_apple_xml(utf8_xml.as_bytes()).unwrap();
    assert!(utf8_xml_res.playlist.tracks.is_empty());
}
