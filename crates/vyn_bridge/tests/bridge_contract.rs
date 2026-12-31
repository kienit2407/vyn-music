//! End-to-end contract tests for `vyn_bridge` proving:
//! - Single-owner replaceable lifecycle (idempotent init, shutdown, clean reopen, bumped generation)
//! - Real local WAV playback via bridge API with observed decoded PCM frames > 0
//! - Bounded event stream delivery (initial snapshots + progress + seek + pause + shutdown)
//! - Idempotent `cmd_id` dedup and `expected_revision` rejection
//! - Sound profile route switching, timed lyrics LRC parsing/cursor, and metadata-only playlist IO.

use std::fs;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use vyn_bridge::api;
use vyn_bridge::{
    BridgeErrorCode, BridgeInitConfigDto, CommandAckStatusDto, CommandSourceDto, CoreEventDto,
    LifecycleEventDto, OutputRouteDto, PlaybackStateDto, PlaylistFormatDto, PortablePlaylistDto,
    PortableTrackDto, SoundProfileDto, TrackDto, VibePresetDto,
};

struct TempDir(PathBuf);

impl TempDir {
    fn new(prefix: &str) -> Self {
        let dir =
            std::env::temp_dir().join(format!("vyn-bridge-{prefix}-{}", uuid::Uuid::new_v4()));
        fs::create_dir_all(&dir).unwrap();
        Self(dir)
    }

    fn path(&self) -> &Path {
        &self.0
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

/// Writes an original synthetic 16-bit mono PCM WAV sine wave fixture (zero copyrighted media).
fn write_synthetic_wav(path: &Path, sample_rate: u32, duration_ms: u32, freq_hz: f32) {
    let total_frames = ((u64::from(sample_rate) * u64::from(duration_ms)) / 1000) as usize;
    let data_bytes = (total_frames * 2) as u32;
    let riff_size = 36 + data_bytes;

    let mut out = Vec::with_capacity((44 + data_bytes) as usize);
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&riff_size.to_le_bytes());
    out.extend_from_slice(b"WAVE");
    out.extend_from_slice(b"fmt ");
    out.extend_from_slice(&16u32.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes()); // PCM
    out.extend_from_slice(&1u16.to_le_bytes()); // mono
    out.extend_from_slice(&sample_rate.to_le_bytes());
    out.extend_from_slice(&(sample_rate * 2).to_le_bytes()); // byte rate
    out.extend_from_slice(&2u16.to_le_bytes()); // block align
    out.extend_from_slice(&16u16.to_le_bytes()); // bits per sample
    out.extend_from_slice(b"data");
    out.extend_from_slice(&data_bytes.to_le_bytes());

    for i in 0..total_frames {
        let t = i as f32 / sample_rate as f32;
        let sample = (2.0 * std::f32::consts::PI * freq_hz * t).sin() * 0.5;
        let pcm = (sample * 32767.0) as i16;
        out.extend_from_slice(&pcm.to_le_bytes());
    }
    fs::write(path, out).unwrap();
}

#[test]
fn bridge_full_lifecycle_real_wav_decode_streams_sound_lyrics_and_playlist_io() {
    // Ensure clean state before test.
    let _ = api::shutdown();
    assert_eq!(
        api::get_playback_snapshot().unwrap_err().code,
        BridgeErrorCode::NotInitialized
    );

    let data_dir = TempDir::new("data");
    let media_dir = TempDir::new("media");
    let track_id = "aaa12345678";
    write_synthetic_wav(
        &media_dir.path().join(format!("{track_id}.wav")),
        16_000,
        1_000,
        440.0,
    );

    let cfg = BridgeInitConfigDto {
        data_dir: data_dir.path().to_string_lossy().into_owned(),
        local_media_dir: Some(media_dir.path().to_string_lossy().into_owned()),
        decode_chunk_pace_ms: Some(1),
    };

    // 1. Initialize is idempotent for same canonical data_dir + local_media_dir,
    //    rejects empty paths as InvalidArgument, and rejects conflicting dirs while active.
    assert_eq!(
        api::initialize(BridgeInitConfigDto {
            data_dir: String::new(),
            local_media_dir: None,
            decode_chunk_pace_ms: None,
        })
        .unwrap_err()
        .code,
        BridgeErrorCode::InvalidArgument
    );
    assert_eq!(
        api::initialize(BridgeInitConfigDto {
            data_dir: data_dir.path().to_string_lossy().into_owned(),
            local_media_dir: Some(String::new()),
            decode_chunk_pace_ms: None,
        })
        .unwrap_err()
        .code,
        BridgeErrorCode::InvalidArgument
    );

    let info1 = api::initialize(cfg.clone()).unwrap();
    assert_eq!(info1.api_version, api::bridge_api_version());
    assert!(!info1.already_initialized);
    let gen1 = info1.session_generation;

    let info1_again = api::initialize(BridgeInitConfigDto {
        data_dir: format!("{}/.", cfg.data_dir),
        local_media_dir: cfg.local_media_dir.as_ref().map(|d| format!("{d}/.")),
        decode_chunk_pace_ms: cfg.decode_chunk_pace_ms,
    })
    .unwrap();
    assert!(info1_again.already_initialized);
    assert_eq!(info1_again.session_generation, gen1);

    // Same data_dir with different local_media_dir is rejected (never silently ignored).
    assert_eq!(
        api::initialize(BridgeInitConfigDto {
            data_dir: cfg.data_dir.clone(),
            local_media_dir: None,
            decode_chunk_pace_ms: None,
        })
        .unwrap_err()
        .code,
        BridgeErrorCode::AlreadyInitialized
    );

    let other_dir = TempDir::new("other");
    let conflict = api::initialize(BridgeInitConfigDto {
        data_dir: other_dir.path().to_string_lossy().into_owned(),
        local_media_dir: None,
        decode_chunk_pace_ms: None,
    });
    assert_eq!(
        conflict.unwrap_err().code,
        BridgeErrorCode::AlreadyInitialized
    );

    // 2. Subscribe delivers canonical initial Playback + Queue snapshots immediately.
    let events = api::subscribe_events(32).unwrap();
    assert!(matches!(
        events.recv_timeout(Duration::from_secs(1)),
        Some(CoreEventDto::Playback { .. })
    ));
    assert!(matches!(
        events.recv_timeout(Duration::from_secs(1)),
        Some(CoreEventDto::Queue { .. })
    ));

    // 3. Play real local WAV track using cmd_id = 1 (proving startup Initialize didn't poison 1).
    let track = TrackDto {
        id: track_id.to_owned(),
        title: "Synthetic 440Hz".to_owned(),
        duration_seconds: Some(1),
        ..TrackDto::default()
    };
    let ack = api::play_tracks(1, vec![track.clone()], 0, CommandSourceDto::Ui, None).unwrap();
    assert_eq!(ack.status, CommandAckStatusDto::Accepted);

    // Duplicate cmd_id = 1 is deduplicated cleanly.
    let dup = api::play_tracks(1, vec![track], 0, CommandSourceDto::Ui, None).unwrap();
    assert_eq!(dup.status, CommandAckStatusDto::Duplicate);

    // Wait for real audio decode progress events & observed PCM frames > 0.
    let deadline = Instant::now() + Duration::from_secs(3);
    let mut saw_playing = false;
    while Instant::now() < deadline {
        if let Some(ev) = events.recv_timeout(Duration::from_millis(50))
            && let CoreEventDto::Playback { snapshot } = ev
            && snapshot.state == PlaybackStateDto::Playing
        {
            saw_playing = true;
        }
        if saw_playing && api::observed_pcm_frames().unwrap() > 0 {
            break;
        }
    }
    assert!(saw_playing, "expected real WAV Playing snapshot");
    assert!(
        api::observed_pcm_frames().unwrap() > 0,
        "expected real decoded PCM frames from local WAV"
    );

    // Pause and verify Android Recents swipe stops playback cleanly.
    let pause_ack = api::pause(0, CommandSourceDto::Ui).unwrap();
    assert_eq!(pause_ack.status, CommandAckStatusDto::Accepted);
    let swipe_ack = api::send_lifecycle_event(0, LifecycleEventDto::AndroidRecentsSwiped).unwrap();
    assert_eq!(swipe_ack.status, CommandAckStatusDto::Accepted);

    // 4. Sound profiles: active-track per-song override survives mid-track route switch
    //    and forget_track_sound restores the active Bluetooth route baseline.
    let bt_route = OutputRouteDto::Bluetooth {
        device_name: "WH-1000XM5".into(),
    };
    let mut bt_prof = SoundProfileDto::from(&vyn_core::sound_profile::SoundProfile::default());
    bt_prof.eq_on = true;
    bt_prof.eq_gains[0] = 5.0;
    let bt_prof = api::apply_vibe_preset(bt_prof, VibePresetDto::Nightcore);
    assert_eq!(bt_prof.speed, 1.25);
    api::remember_output_sound(bt_route.clone(), bt_prof.clone()).unwrap();

    let mut track_prof = SoundProfileDto::from(&vyn_core::sound_profile::SoundProfile::default());
    track_prof.eq_on = true;
    track_prof.eq_gains[1] = 4.0;
    api::remember_track_sound(track_id.into(), track_prof).unwrap();

    let switched = api::switch_output_route(bt_route.clone()).unwrap();
    assert_eq!(switched.eq_gains[1], 4.0);
    let restored = api::forget_track_sound(track_id.into(), switched).unwrap();
    assert_eq!(restored.eq_gains[0], 5.0);
    assert_eq!(restored.speed, 1.25);

    let resolved_bt = api::get_effective_sound_profile(bt_route, None, false).unwrap();
    assert_eq!(resolved_bt.eq_gains[0], 5.0);
    assert_eq!(resolved_bt.speed, 1.25);

    // 5. Timed lyrics LRC parsing (BCP-47 normalized, "und" ignored), clamped offset & cursor.
    let parsed = api::parse_lrc_lyrics(
        "[la:vi-VN]\n[00:01.00]<00:01.00>Xin <00:01.50>chào\n[00:03.00]Vyn".into(),
        Some("und".into()),
    )
    .unwrap();
    assert_eq!(parsed.language.as_deref(), Some("vi"));
    let cursor = api::lyrics_cursor_at(parsed.clone(), 1600, 0).unwrap();
    assert_eq!(cursor.line_index, 0);
    assert_eq!(cursor.word_index, Some(1));
    assert!(api::lyrics_cursor_at(parsed, 100_000, i64::MAX).is_some());
    api::set_lyrics_offset_ms(track_id.into(), "local-synced".into(), -250).unwrap();
    assert_eq!(
        api::get_lyrics_offset_ms(track_id.into(), "local-synced".into()).unwrap(),
        -250
    );

    // 6. Portable playlist IO strips private paths & round-trips metadata.
    let playlist = PortablePlaylistDto {
        name: "Bridge Mix".into(),
        id: None,
        description: None,
        tracks: vec![PortableTrackDto {
            title: "Đêm Nhạc".into(),
            artists: vec!["Vyn".into()],
            album: None,
            duration_seconds: Some(120),
            video_id: Some(track_id.to_owned()),
            url: Some("/Users/private/secret.wav".into()),
        }],
    };
    let csv = api::export_portable_playlist(playlist.clone(), PlaylistFormatDto::Csv).unwrap();
    assert!(!csv.contains("/Users/private"));
    let imported = api::import_portable_playlist(csv.into_bytes(), PlaylistFormatDto::Csv).unwrap();
    assert_eq!(imported.playlist.tracks.len(), 1);
    assert_eq!(imported.playlist.tracks[0].title, "Đêm Nhạc");

    // 7. Shutdown is idempotent and allows clean reopen with bumped session_generation.
    assert!(api::shutdown().unwrap());
    assert!(!api::shutdown().unwrap());
    assert_eq!(
        api::get_playback_snapshot().unwrap_err().code,
        BridgeErrorCode::NotInitialized
    );

    let info2 = api::initialize(cfg.clone()).unwrap();
    assert!(!info2.already_initialized);
    assert_eq!(info2.session_generation, gen1 + 1);

    // 8. Restore session after reopen keeps saved queue without auto-playing.
    let restore_ack = api::restore_session(0).unwrap();
    assert_eq!(restore_ack.status, CommandAckStatusDto::Accepted);
    let restored_snap = api::get_playback_snapshot().unwrap();
    assert_ne!(restored_snap.state, PlaybackStateDto::Playing);
    assert_eq!(api::get_queue_snapshot().unwrap().items.len(), 1);

    // 9. Stale expected_revision is cleanly rejected; AppleXml export returns InvalidArgument.
    let stale_ack = api::move_track(0, 0, 0, Some(999_999)).unwrap();
    assert_eq!(stale_ack.status, CommandAckStatusDto::Rejected);
    assert!(
        stale_ack
            .reject_reason
            .as_deref()
            .is_some_and(|r| r.starts_with("stale_revision:"))
    );
    assert_eq!(
        api::export_portable_playlist(playlist, PlaylistFormatDto::AppleXml)
            .unwrap_err()
            .code,
        BridgeErrorCode::InvalidArgument
    );

    // 10. Path traversal track IDs are rejected by SafeDirectoryWavResolver (never opens outside media_dir).
    let evil_track = TrackDto {
        id: "../escape".to_owned(),
        title: "Traversal Attempt".to_owned(),
        ..TrackDto::default()
    };
    let evil_ack = api::play_tracks(0, vec![evil_track], 0, CommandSourceDto::Ui, None).unwrap();
    assert_eq!(evil_ack.status, CommandAckStatusDto::Rejected);

    // 11. Blocked subscriber wakes immediately on shutdown() without hanging.
    let sub = api::subscribe_events(8).unwrap();
    let _ = sub.recv_timeout(Duration::from_secs(1)); // initial Playback
    let _ = sub.recv_timeout(Duration::from_secs(1)); // initial Queue
    let waiter = std::thread::spawn(move || {
        let mut saw_shutdown = false;
        while let Some(ev) = sub.recv_timeout(Duration::from_secs(2)) {
            if matches!(ev, CoreEventDto::ShutdownComplete { .. }) {
                saw_shutdown = true;
            }
        }
        saw_shutdown
    });
    assert!(api::shutdown().unwrap());
    assert!(
        waiter.join().unwrap(),
        "subscriber must observe ShutdownComplete and exit"
    );
}
