//! Headless single-owner playback, lifecycle, backpressure, and persistence contract tests.
//! Zero GUI imports, zero network calls, deterministic injected clock/audio/store.

use std::fs;
use std::path::PathBuf;
use std::sync::{
    Arc, Mutex,
    atomic::{AtomicU64, Ordering},
};

use vyn_core::model::Track;
use vyn_core::playback::{
    AppLifecycleEvent, AudioCallback, AudioOutput, AudioStartInfo, Clock, Command, CommandAck,
    CommandEnvelope, CommandSource, CoreEvent, MediaVariant, OwnerLifecycle, PlaybackActor,
    PlaybackEngine, PlaybackError, PlaybackState, RejectReason, SessionPersistence,
};
use vyn_core::queue::Repeat;
use vyn_core::session::Session;
use vyn_core::storage::{AtomicStore, CommitOutcome, StorageError};

#[derive(Clone)]
struct FakeClock {
    mono_ms: Arc<AtomicU64>,
    unix_secs: Arc<AtomicU64>,
}

impl FakeClock {
    fn new(mono_ms: u64, unix_secs: u64) -> Self {
        Self {
            mono_ms: Arc::new(AtomicU64::new(mono_ms)),
            unix_secs: Arc::new(AtomicU64::new(unix_secs)),
        }
    }

    fn advance_ms(&self, delta: u64) {
        self.mono_ms.fetch_add(delta, Ordering::SeqCst);
    }
}

impl Clock for FakeClock {
    fn now_monotonic_ms(&self) -> u64 {
        self.mono_ms.load(Ordering::SeqCst)
    }

    fn now_unix_secs(&self) -> u64 {
        self.unix_secs.load(Ordering::SeqCst)
    }
}

#[derive(Clone, Debug, PartialEq)]
enum AudioOp {
    Start {
        generation: u64,
        track_id: String,
        variant: MediaVariant,
        at_ms: u64,
        rate: f32,
    },
    Pause(u64),
    Resume(u64),
    Seek {
        generation: u64,
        token: u64,
        at_ms: u64,
    },
    Stop(u64),
    Volume(f32),
    Rate(f32),
    Shutdown,
}

#[derive(Clone, Default)]
struct RecordingAudio {
    ops: Arc<Mutex<Vec<AudioOp>>>,
    fail_starts: Arc<Mutex<bool>>,
}

impl RecordingAudio {
    fn ops(&self) -> Vec<AudioOp> {
        self.ops.lock().unwrap().clone()
    }
}

impl AudioOutput for RecordingAudio {
    fn start(
        &mut self,
        generation: u64,
        track: &Track,
        variant: MediaVariant,
        at_ms: u64,
        rate: f32,
    ) -> Result<AudioStartInfo, PlaybackError> {
        if *self.fail_starts.lock().unwrap() {
            return Err(PlaybackError::DecodeFailed);
        }
        self.ops.lock().unwrap().push(AudioOp::Start {
            generation,
            track_id: track.id.clone(),
            variant,
            at_ms,
            rate,
        });
        Ok(AudioStartInfo {
            duration_ms: track.duration.map(|d| u64::from(d) * 1000),
        })
    }

    fn pause(&mut self, generation: u64) -> Result<(), PlaybackError> {
        self.ops.lock().unwrap().push(AudioOp::Pause(generation));
        Ok(())
    }

    fn resume(&mut self, generation: u64) -> Result<(), PlaybackError> {
        self.ops.lock().unwrap().push(AudioOp::Resume(generation));
        Ok(())
    }

    fn seek(&mut self, generation: u64, seek_token: u64, at_ms: u64) -> Result<(), PlaybackError> {
        self.ops.lock().unwrap().push(AudioOp::Seek {
            generation,
            token: seek_token,
            at_ms,
        });
        Ok(())
    }

    fn stop(&mut self, generation: u64) {
        self.ops.lock().unwrap().push(AudioOp::Stop(generation));
    }

    fn set_volume(&mut self, volume: f32) {
        self.ops.lock().unwrap().push(AudioOp::Volume(volume));
    }

    fn set_rate(&mut self, rate: f32) {
        self.ops.lock().unwrap().push(AudioOp::Rate(rate));
    }

    fn shutdown(&mut self) {
        self.ops.lock().unwrap().push(AudioOp::Shutdown);
    }
}

#[derive(Default)]
struct MemoryStore {
    saved: Option<String>,
    saves: usize,
    fail_saves: bool,
}

impl SessionPersistence for MemoryStore {
    fn load_session(&self) -> Result<Option<Session>, StorageError> {
        self.saved
            .as_deref()
            .map(|raw| serde_json::from_str(raw).map_err(|_| StorageError::InvalidSession))
            .transpose()
    }

    fn save_session(&mut self, session: &Session) -> Result<CommitOutcome, StorageError> {
        if self.fail_saves {
            return Err(StorageError::ExternalChange);
        }
        let json = serde_json::to_string(session).map_err(|_| StorageError::InvalidSession)?;
        self.saved = Some(json);
        self.saves += 1;
        Ok(CommitOutcome::Published {
            directory_synced: true,
            previous_backup: vyn_core::storage::BackupState::NotChanged,
        })
    }
}

struct TempDir(PathBuf);
impl TempDir {
    fn new() -> Self {
        let dir = std::env::temp_dir().join(format!("vyn-owner-test-{}", uuid::Uuid::new_v4()));
        fs::create_dir(&dir).unwrap();
        Self(dir)
    }
    fn state_path(&self) -> PathBuf {
        self.0.join("app.ron")
    }
}
impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn fixture_track(id: &str, title: &str, secs: u32) -> Track {
    Track {
        id: id.into(),
        title: title.into(),
        duration: Some(secs),
        ..Track::default()
    }
}

#[test]
fn duplicate_cmd_id_and_stale_revision_preconditions_are_enforced() {
    let clock = FakeClock::new(1000, 1_700_000_000);
    let audio = RecordingAudio::default();
    let store = MemoryStore::default();
    let mut engine = PlaybackEngine::new(clock, audio, store);

    let pre = engine.handle(CommandEnvelope::new(1, Command::Play));
    assert!(matches!(
        pre.ack,
        CommandAck::Rejected {
            reason: RejectReason::NotInitialized,
            ..
        }
    ));

    let init = engine.handle(CommandEnvelope::new(2, Command::Initialize));
    let rev = match init.ack {
        CommandAck::Accepted { revision, .. } => revision,
        other => panic!("expected accepted init, got {other:?}"),
    };

    let play = engine.handle(CommandEnvelope::new(
        3,
        Command::PlayTracks {
            tracks: vec![fixture_track("a", "Fixture A", 120)],
            start_index: 0,
            list: None,
        },
    ));
    assert!(matches!(play.ack, CommandAck::Accepted { .. }));

    // Duplicate cmd_id must never duplicate queue items.
    let add1 = engine.handle(CommandEnvelope::new(
        42,
        Command::AddToQueue {
            track: fixture_track("b", "Fixture B", 90),
        },
    ));
    assert!(matches!(add1.ack, CommandAck::Accepted { .. }));
    let add2 = engine.handle(CommandEnvelope::new(
        42,
        Command::AddToQueue {
            track: fixture_track("b", "Fixture B", 90),
        },
    ));
    assert!(matches!(add2.ack, CommandAck::Duplicate { .. }));
    assert_eq!(engine.queue_snapshot().items.len(), 2);

    // Stale expected_revision must be rejected without mutating queue.
    let stale = engine.handle(
        CommandEnvelope::new(
            43,
            Command::AddToQueue {
                track: fixture_track("c", "Fixture C", 60),
            },
        )
        .with_expected_revision(rev),
    );
    assert!(matches!(
        stale.ack,
        CommandAck::Rejected {
            reason: RejectReason::StaleRevision { .. },
            ..
        }
    ));
    assert_eq!(engine.queue_snapshot().items.len(), 2);
}

#[test]
fn failed_command_does_not_burn_cmd_id_and_seek_from_ended_parks_at_target() {
    let clock = FakeClock::new(1000, 1_700_000_000);
    let audio = RecordingAudio::default();
    let store = MemoryStore::default();
    let mut engine = PlaybackEngine::new(clock, audio.clone(), store);
    engine.handle(CommandEnvelope::new(1, Command::Initialize));

    // Transient start failure must NOT burn cmd_id 10.
    *audio.fail_starts.lock().unwrap() = true;
    let first = engine.handle(CommandEnvelope::new(
        10,
        Command::PlayTracks {
            tracks: vec![fixture_track("a", "Alpha", 100)],
            start_index: 0,
            list: None,
        },
    ));
    assert!(matches!(
        first.ack,
        CommandAck::Rejected {
            reason: RejectReason::AudioFailed(PlaybackError::DecodeFailed),
            ..
        }
    ));
    assert_eq!(engine.playback_snapshot().duration_ms, 100_000);

    // Retry with the exact same cmd_id succeeds once backend recovers.
    *audio.fail_starts.lock().unwrap() = false;
    let retry = engine.handle(CommandEnvelope::new(
        10,
        Command::PlayTracks {
            tracks: vec![fixture_track("a", "Alpha", 100)],
            start_index: 0,
            list: None,
        },
    ));
    assert!(matches!(retry.ack, CommandAck::Accepted { .. }));
    let gen1 = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen1,
            duration_ms: Some(100_000),
            position_ms: 0,
        }),
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended { generation: gen1 }),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Ended);

    // Seeking while Ended parks at sought position so Play starts there (not 0ms).
    engine.handle(CommandEnvelope::new(
        11,
        Command::Seek {
            position_ms: 33_000,
        },
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Paused);
    assert_eq!(engine.playback_snapshot().position_ms, 33_000);
    let ops_before = audio.ops().len();
    engine.handle(CommandEnvelope::new(12, Command::Play));
    assert!(
        audio.ops()[ops_before..]
            .iter()
            .any(|op| matches!(op, AudioOp::Start { at_ms: 33_000, .. }))
    );
}

#[test]
fn generation_and_track_epoch_fence_rejects_stale_callbacks_and_fires_eof_once() {
    let clock = FakeClock::new(1000, 1_700_000_000);
    let audio = RecordingAudio::default();
    let store = MemoryStore::default();
    let mut engine = PlaybackEngine::new(clock.clone(), audio, store);
    engine.handle(CommandEnvelope::new(1, Command::Initialize));

    engine.handle(CommandEnvelope::new(
        2,
        Command::PlayTracks {
            tracks: vec![
                fixture_track("t1", "Track 1", 100),
                fixture_track("t2", "Track 2", 110),
                fixture_track("t3", "Track 3", 120),
            ],
            start_index: 0,
            list: None,
        },
    ));
    let snap1 = engine.playback_snapshot();
    assert_eq!(snap1.state, PlaybackState::Buffering);
    let gen1 = snap1.generation;
    let epoch1 = snap1.track_epoch;

    engine.handle(CommandEnvelope::new(3, Command::Next));
    let snap2 = engine.playback_snapshot();
    let gen2 = snap2.generation;
    let epoch2 = snap2.track_epoch;
    assert_ne!(gen1, gen2);
    assert_ne!(epoch1, epoch2);
    assert_eq!(snap2.current_track.as_ref().unwrap().id, "t2");

    // Stale Started / Ended / Failed / Artwork from track 1 MUST be ignored.
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen1,
            duration_ms: Some(100_000),
            position_ms: 0,
        }),
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended { generation: gen1 }),
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Failed {
            generation: gen1,
            error: PlaybackError::DecodeFailed,
        }),
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::ArtworkResolved {
            track_epoch: epoch1,
            artwork_revision: 1,
            artwork_ref: "art-track-1".into(),
        }),
    ));
    let after_stale = engine.playback_snapshot();
    assert_eq!(after_stale.generation, gen2);
    assert_eq!(after_stale.state, PlaybackState::Buffering);
    assert_eq!(after_stale.artwork_ref, None);
    assert_eq!(after_stale.last_error, None);

    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen2,
            duration_ms: Some(110_000),
            position_ms: 0,
        }),
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::ArtworkResolved {
            track_epoch: epoch2,
            artwork_revision: 2,
            artwork_ref: "art-track-2-hi".into(),
        }),
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::ArtworkResolved {
            track_epoch: epoch2,
            artwork_revision: 1,
            artwork_ref: "art-track-2-lo".into(),
        }),
    ));
    assert_eq!(
        engine.playback_snapshot().artwork_ref.as_deref(),
        Some("art-track-2-hi")
    );

    // Simultaneous seek + queue add while playing preserves pending seek until SeekFinished.
    engine.handle(CommandEnvelope::new(
        4,
        Command::Seek {
            position_ms: 45_000,
        },
    ));
    engine.handle(CommandEnvelope::new(
        5,
        Command::AddToQueue {
            track: fixture_track("t4", "Track 4", 130),
        },
    ));
    clock.advance_ms(500);
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Position {
            generation: gen2,
            position_ms: 10_000,
            duration_ms: None,
        }),
    ));
    assert_eq!(engine.playback_snapshot().position_ms, 45_000);

    // Duplicate Ended for gen2 advances to t3 strictly once (never skips to t4).
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended { generation: gen2 }),
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended { generation: gen2 }),
    ));
    assert_eq!(engine.playback_snapshot().current_track.unwrap().id, "t3");
}

#[test]
fn stale_started_ended_and_out_of_order_seek_finished_never_corrupt_state() {
    let clock = FakeClock::new(1000, 1_700_000_000);
    let audio = RecordingAudio::default();
    let store = MemoryStore::default();
    let mut engine = PlaybackEngine::new(clock, audio, store);
    engine.handle(CommandEnvelope::new(1, Command::Initialize));
    engine.handle(CommandEnvelope::new(
        2,
        Command::PlayTracks {
            tracks: vec![
                fixture_track("a", "Alpha", 100),
                fixture_track("b", "Beta", 100),
            ],
            start_index: 0,
            list: None,
        },
    ));
    let gen1 = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen1,
            duration_ms: Some(100_000),
            position_ms: 5_000,
        }),
    ));

    // Rapid scrub: seek 1 (token 1 -> 20s), seek 2 (token 2 -> 60s).
    engine.handle(CommandEnvelope::new(
        3,
        Command::Seek {
            position_ms: 20_000,
        },
    ));
    engine.handle(CommandEnvelope::new(
        4,
        Command::Seek {
            position_ms: 60_000,
        },
    ));
    // Out-of-order SeekFinished for token 1 must be ignored.
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::SeekFinished {
            generation: gen1,
            seek_token: 1,
            position_ms: 20_000,
        }),
    ));
    assert_eq!(engine.playback_snapshot().position_ms, 60_000);
    // Token 2 lands, playback advances, then duplicate SeekFinished for token 2 MUST NOT rewind.
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::SeekFinished {
            generation: gen1,
            seek_token: 2,
            position_ms: 60_100,
        }),
    ));
    assert_eq!(engine.playback_snapshot().position_ms, 60_100);
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Position {
            generation: gen1,
            position_ms: 65_000,
            duration_ms: None,
        }),
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::SeekFinished {
            generation: gen1,
            seek_token: 2,
            position_ms: 60_100,
        }),
    ));
    assert_eq!(engine.playback_snapshot().position_ms, 65_000);

    // Pause + Seek: stale Position or duplicate Started on gen1 MUST NOT overwrite or unpause.
    engine.handle(CommandEnvelope::new(5, Command::Pause));
    engine.handle(CommandEnvelope::new(
        6,
        Command::Seek {
            position_ms: 75_000,
        },
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Position {
            generation: gen1,
            position_ms: 61_000,
            duration_ms: None,
        }),
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen1,
            duration_ms: Some(100_000),
            position_ms: 61_000,
        }),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Paused);
    assert_eq!(engine.playback_snapshot().position_ms, 75_000);

    // Failed clears audio_loaded_generation so subsequent Started / Ended on gen1 are ignored.
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Failed {
            generation: gen1,
            error: PlaybackError::DecodeFailed,
        }),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Error);
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen1,
            duration_ms: Some(100_000),
            position_ms: 0,
        }),
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended { generation: gen1 }),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Error);
    assert_eq!(engine.playback_snapshot().current_track.unwrap().id, "a");
}

#[test]
fn remove_track_current_mid_queue_and_last_track_resets_idle_and_fences_artwork() {
    let clock = FakeClock::new(1000, 1_700_000_000);
    let audio = RecordingAudio::default();
    let store = MemoryStore::default();
    let mut engine = PlaybackEngine::new(clock, audio.clone(), store);
    engine.handle(CommandEnvelope::new(1, Command::Initialize));
    engine.handle(CommandEnvelope::new(
        2,
        Command::PlayTracks {
            tracks: vec![
                fixture_track("a", "Alpha", 100),
                fixture_track("b", "Beta", 120),
                fixture_track("c", "Gamma", 90),
            ],
            start_index: 0,
            list: None,
        },
    ));

    // Remove non-current track ("c") keeps "a" playing.
    assert!(matches!(
        engine
            .handle(CommandEnvelope::new(3, Command::RemoveTrack { index: 2 }))
            .ack,
        CommandAck::Accepted { .. }
    ));
    assert_eq!(engine.queue_snapshot().items.len(), 2);
    assert_eq!(engine.playback_snapshot().current_track.unwrap().id, "a");

    // Remove current track ("a") actually deletes it and starts "b".
    assert!(matches!(
        engine
            .handle(CommandEnvelope::new(4, Command::RemoveTrack { index: 0 }))
            .ack,
        CommandAck::Accepted { .. }
    ));
    assert_eq!(engine.queue_snapshot().items.len(), 1);
    assert_eq!(engine.playback_snapshot().current_track.unwrap().id, "b");
    let epoch_b = engine.playback_snapshot().track_epoch;
    let gen_b = engine.generation();

    // Remove last remaining track ("b") stops audio, enters Idle, clears artwork, fences epoch_b.
    assert!(matches!(
        engine
            .handle(CommandEnvelope::new(5, Command::RemoveTrack { index: 0 }))
            .ack,
        CommandAck::Accepted { .. }
    ));
    let idle = engine.playback_snapshot();
    assert_eq!(idle.state, PlaybackState::Idle);
    assert_eq!(idle.current_index, None);
    assert_eq!(idle.current_track, None);
    assert_eq!(idle.artwork_ref, None);
    assert!(audio.ops().iter().any(|op| *op == AudioOp::Stop(gen_b)));

    // Stale artwork callback for removed track "b" MUST NOT attach to Idle player.
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::ArtworkResolved {
            track_epoch: epoch_b,
            artwork_revision: 1,
            artwork_ref: "art-b".into(),
        }),
    ));
    assert_eq!(engine.playback_snapshot().artwork_ref, None);
}

#[test]
fn move_track_preserves_playing_cursor_and_rejects_invalid_moves() {
    let clock = FakeClock::new(1000, 1_700_000_000);
    let audio = RecordingAudio::default();
    let store = MemoryStore::default();
    let mut engine = PlaybackEngine::new(clock, audio, store);
    engine.handle(CommandEnvelope::new(1, Command::Initialize));
    engine.handle(CommandEnvelope::new(
        2,
        Command::PlayTracks {
            tracks: vec![
                fixture_track("a", "Alpha", 100),
                fixture_track("b", "Beta", 100),
                fixture_track("c", "Gamma", 100),
            ],
            start_index: 1,
            list: None,
        },
    ));
    assert_eq!(engine.playback_snapshot().current_index, Some(1));

    // Move "c" (index 2) to gap 0 -> order [c, a, b], current "b" shifts to index 2.
    assert!(matches!(
        engine
            .handle(CommandEnvelope::new(
                3,
                Command::MoveTrack { from: 2, gap: 0 }
            ))
            .ack,
        CommandAck::Accepted { .. }
    ));
    assert_eq!(engine.playback_snapshot().current_index, Some(2));
    assert_eq!(engine.playback_snapshot().current_track.unwrap().id, "b");

    // Out-of-bounds move rejected cleanly.
    assert!(matches!(
        engine
            .handle(CommandEnvelope::new(
                4,
                Command::MoveTrack { from: 9, gap: 0 }
            ))
            .ack,
        CommandAck::Rejected {
            reason: RejectReason::InvalidIndex,
            ..
        }
    ));
}

#[test]
fn background_lock_and_detached_ui_keep_media_controls_active_while_recents_swipe_stops() {
    let clock = FakeClock::new(2000, 1_700_000_000);
    let audio = RecordingAudio::default();
    let store = MemoryStore::default();
    let mut engine = PlaybackEngine::new(clock, audio.clone(), store);
    engine.handle(CommandEnvelope::new(1, Command::Initialize));
    engine.handle(CommandEnvelope::new(
        2,
        Command::PlayTracks {
            tracks: vec![
                fixture_track("s1", "Song 1", 100),
                fixture_track("s2", "Song 2", 100),
            ],
            start_index: 0,
            list: None,
        },
    ));
    let gen1 = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen1,
            duration_ms: Some(100_000),
            position_ms: 15_000,
        }),
    ));

    engine.handle(CommandEnvelope::new(
        3,
        Command::Lifecycle(AppLifecycleEvent::Background),
    ));
    engine.handle(CommandEnvelope::new(
        4,
        Command::Lifecycle(AppLifecycleEvent::LockScreen),
    ));
    engine.handle(CommandEnvelope::new(
        5,
        Command::Lifecycle(AppLifecycleEvent::UiDetached),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Playing);
    assert!(!engine.playback_snapshot().ui_attached);

    engine.handle(CommandEnvelope::new(6, Command::Next).with_source(CommandSource::MediaSession));
    let gen2 = engine.generation();
    assert_eq!(engine.playback_snapshot().current_track.unwrap().id, "s2");
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Buffering);

    // True Android Recents swipe stops gen2 explicitly, saves state, fences stale Started.
    engine.handle(CommandEnvelope::new(
        7,
        Command::Lifecycle(AppLifecycleEvent::AndroidRecentsSwiped),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Paused);
    assert!(audio.ops().iter().any(|op| *op == AudioOp::Stop(gen2)));
    assert!(engine.store().saves >= 1);

    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen2,
            duration_ms: Some(100_000),
            position_ms: 0,
        }),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Paused);

    let ops_before = audio.ops().len();
    engine.handle(CommandEnvelope::new(8, Command::Play));
    let new_ops = &audio.ops()[ops_before..];
    assert!(
        new_ops
            .iter()
            .any(|op| matches!(op, AudioOp::Start { track_id, .. } if track_id == "s2")),
        "expected fresh Start after stop, got {new_ops:?}"
    );
}

#[test]
fn nested_interruption_and_explicit_pause_during_interruption_honor_intent() {
    let clock = FakeClock::new(1000, 1_700_000_000);
    let audio = RecordingAudio::default();
    let store = MemoryStore::default();
    let mut engine = PlaybackEngine::new(clock, audio, store);
    engine.handle(CommandEnvelope::new(1, Command::Initialize));
    engine.handle(CommandEnvelope::new(
        2,
        Command::PlayTracks {
            tracks: vec![fixture_track("s1", "Song 1", 100)],
            start_index: 0,
            list: None,
        },
    ));
    let generation = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation,
            duration_ms: Some(100_000),
            position_ms: 5_000,
        }),
    ));

    // Nested AudioInterruptionBegan MUST NOT clear resume intent.
    engine.handle(CommandEnvelope::new(
        3,
        Command::Lifecycle(AppLifecycleEvent::AudioInterruptionBegan),
    ));
    engine.handle(CommandEnvelope::new(
        4,
        Command::Lifecycle(AppLifecycleEvent::AudioInterruptionBegan),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Paused);
    engine.handle(CommandEnvelope::new(
        5,
        Command::Lifecycle(AppLifecycleEvent::AudioInterruptionEnded {
            should_resume: true,
        }),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Playing);

    // Explicit user Pause DURING an interruption clears intent so end does NOT auto-resume.
    engine.handle(CommandEnvelope::new(
        6,
        Command::Lifecycle(AppLifecycleEvent::AudioInterruptionBegan),
    ));
    engine.handle(CommandEnvelope::new(7, Command::Pause));
    engine.handle(CommandEnvelope::new(
        8,
        Command::Lifecycle(AppLifecycleEvent::AudioInterruptionEnded {
            should_resume: true,
        }),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Paused);

    // Route disconnect pauses active playback cleanly.
    engine.handle(CommandEnvelope::new(9, Command::Play));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Playing);
    engine.handle(CommandEnvelope::new(
        10,
        Command::Lifecycle(AppLifecycleEvent::RouteDisconnected),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Paused);
}

#[test]
fn set_media_variant_while_paused_starts_new_variant_and_validates_video() {
    let clock = FakeClock::new(1000, 1_700_000_000);
    let audio = RecordingAudio::default();
    let store = MemoryStore::default();
    let mut engine = PlaybackEngine::new(clock, audio.clone(), store);
    engine.handle(CommandEnvelope::new(1, Command::Initialize));
    engine.handle(CommandEnvelope::new(
        2,
        Command::PlayTracks {
            tracks: vec![fixture_track("song-1", "Pure Song", 180)],
            start_index: 0,
            list: None,
        },
    ));
    let gen1 = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen1,
            duration_ms: Some(180_000),
            position_ms: 30_000,
        }),
    ));

    // Video without alternate and non-video current rejects.
    assert!(matches!(
        engine
            .handle(CommandEnvelope::new(
                3,
                Command::SetMediaVariant {
                    variant: MediaVariant::Video,
                    alternate_track: None,
                    offset_ms: 0,
                },
            ))
            .ack,
        CommandAck::Rejected {
            reason: RejectReason::VariantUnavailable,
            ..
        }
    ));

    // Video with a non-video alternate track also rejects.
    assert!(matches!(
        engine
            .handle(CommandEnvelope::new(
                4,
                Command::SetMediaVariant {
                    variant: MediaVariant::Video,
                    alternate_track: Some(fixture_track("not-a-video", "Audio Only", 180)),
                    offset_ms: 0,
                },
            ))
            .ack,
        CommandAck::Rejected {
            reason: RejectReason::VariantUnavailable,
            ..
        }
    ));

    // Pause first, then switch to verified MV: must stop old loaded gen1 and start MV on Play.
    engine.handle(CommandEnvelope::new(5, Command::Pause));
    let mut mv = fixture_track("mv-1", "Pure Song (MV)", 185);
    mv.video = true;
    assert!(matches!(
        engine
            .handle(CommandEnvelope::new(
                6,
                Command::SetMediaVariant {
                    variant: MediaVariant::Video,
                    alternate_track: Some(mv),
                    offset_ms: 2_000,
                },
            ))
            .ack,
        CommandAck::Accepted { .. }
    ));
    assert!(audio.ops().iter().any(|op| *op == AudioOp::Stop(gen1)));
    assert_eq!(engine.playback_snapshot().variant, MediaVariant::Video);
    assert_eq!(engine.playback_snapshot().position_ms, 32_000);
    assert_eq!(engine.playback_snapshot().duration_ms, 185_000);

    let ops_before = audio.ops().len();
    engine.handle(CommandEnvelope::new(7, Command::Play));
    assert!(
        audio.ops()[ops_before..].iter().any(|op| matches!(
            op,
            AudioOp::Start {
                track_id,
                variant: MediaVariant::Video,
                at_ms: 32_000,
                ..
            } if track_id == "mv-1"
        )),
        "expected Play to start new MV variant, got {:?}",
        &audio.ops()[ops_before..]
    );

    // Switch back Video -> Music clearing playing_as.
    assert!(matches!(
        engine
            .handle(CommandEnvelope::new(
                8,
                Command::SetMediaVariant {
                    variant: MediaVariant::Music,
                    alternate_track: None,
                    offset_ms: -2_000,
                },
            ))
            .ack,
        CommandAck::Accepted { .. }
    ));
    assert_eq!(engine.playback_snapshot().variant, MediaVariant::Music);
    assert_eq!(engine.playback_snapshot().playing_as, None);
    assert_eq!(engine.playback_snapshot().position_ms, 30_000);
}

#[test]
fn position_progress_marks_session_dirty_and_late_restore_never_clobbers_live_playback() {
    let dir = TempDir::new();
    let state_path = dir.state_path();

    {
        let store = AtomicStore::open(&state_path).unwrap();
        let actor = PlaybackActor::spawn(
            FakeClock::new(100, 1_700_000_000),
            RecordingAudio::default(),
            store,
        );
        let handle = actor.handle();
        handle
            .send(CommandEnvelope::new(1, Command::Initialize))
            .unwrap();
        handle
            .send(CommandEnvelope::new(
                2,
                Command::PlayTracks {
                    tracks: vec![fixture_track("p1", "Progress Track", 200)],
                    start_index: 0,
                    list: None,
                },
            ))
            .unwrap();
        let gen1 = handle.snapshots().unwrap().0.generation;
        handle
            .send(CommandEnvelope::new(
                0,
                Command::Callback(AudioCallback::Started {
                    generation: gen1,
                    duration_ms: Some(200_000),
                    position_ms: 5_000,
                }),
            ))
            .unwrap();
        // Checkpoint clears session_dirty, then Position ticks advance progress.
        handle
            .send(CommandEnvelope::new(3, Command::SaveSession))
            .unwrap();
        handle
            .send(CommandEnvelope::new(
                0,
                Command::Callback(AudioCallback::Position {
                    generation: gen1,
                    position_ms: 88_000,
                    duration_ms: None,
                }),
            ))
            .unwrap();
        actor.shutdown().unwrap();
    }

    // Reopen: updated 88_000ms must be persisted, AND if live playback starts before
    // RestoreSession, a late RestoreSession must be a no-op.
    {
        let store = AtomicStore::open(&state_path).unwrap();
        let actor = PlaybackActor::spawn(
            FakeClock::new(200, 1_700_000_100),
            RecordingAudio::default(),
            store,
        );
        let handle = actor.handle();
        handle
            .send(CommandEnvelope::new(1, Command::RestoreSession))
            .unwrap();
        assert_eq!(handle.snapshots().unwrap().0.position_ms, 88_000);
        actor.shutdown().unwrap();
    }

    {
        let store = AtomicStore::open(&state_path).unwrap();
        let actor = PlaybackActor::spawn(
            FakeClock::new(300, 1_700_000_200),
            RecordingAudio::default(),
            store,
        );
        let handle = actor.handle();
        handle
            .send(CommandEnvelope::new(1, Command::Initialize))
            .unwrap();
        handle
            .send(CommandEnvelope::new(
                2,
                Command::PlayTracks {
                    tracks: vec![fixture_track("live-1", "Live Song", 150)],
                    start_index: 0,
                    list: None,
                },
            ))
            .unwrap();
        // Late RestoreSession must NOT overwrite live-1 with p1 from disk.
        handle
            .send(CommandEnvelope::new(3, Command::RestoreSession))
            .unwrap();
        assert_eq!(
            handle.snapshots().unwrap().0.current_track.unwrap().id,
            "live-1"
        );
        actor.shutdown().unwrap();
    }
}

#[test]
fn repeat_one_and_repeat_all_follow_queue_policy_and_skip_hidden_tracks() {
    let clock = FakeClock::new(1000, 1_700_000_000);
    let audio = RecordingAudio::default();
    let store = MemoryStore::default();
    let mut engine = PlaybackEngine::new(clock, audio, store);
    engine.handle(CommandEnvelope::new(1, Command::Initialize));
    engine.hidden_mut().songs.insert("hidden-2".into());

    engine.handle(CommandEnvelope::new(
        2,
        Command::PlayTracks {
            tracks: vec![
                fixture_track("ok-1", "Track 1", 60),
                fixture_track("hidden-2", "Hidden 2", 60),
                fixture_track("ok-3", "Track 3", 60),
            ],
            start_index: 0,
            list: None,
        },
    ));
    engine.handle(CommandEnvelope::new(
        3,
        Command::SetRepeat {
            repeat: Repeat::One,
        },
    ));
    let gen1 = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended { generation: gen1 }),
    ));
    assert_eq!(engine.playback_snapshot().current_track.unwrap().id, "ok-1");
    assert_ne!(engine.generation(), gen1);

    engine.handle(CommandEnvelope::new(
        4,
        Command::SetRepeat {
            repeat: Repeat::All,
        },
    ));
    let gen2 = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended { generation: gen2 }),
    ));
    assert_eq!(engine.playback_snapshot().current_track.unwrap().id, "ok-3");
}

#[test]
fn hide_explicit_enforced_across_play_queue_and_restore() {
    let clock = FakeClock::new(1000, 1_700_000_000);
    let audio = RecordingAudio::default();
    let store = MemoryStore::default();
    let mut engine = PlaybackEngine::new(clock, audio, store);
    engine.set_hide_explicit(true);
    engine.handle(CommandEnvelope::new(1, Command::Initialize));

    let mut explicit_track = fixture_track("exp-1", "Explicit Track", 120);
    explicit_track.explicit = true;

    engine.handle(CommandEnvelope::new(
        2,
        Command::PlayTracks {
            tracks: vec![
                fixture_track("clean-1", "Clean", 120),
                explicit_track.clone(),
            ],
            start_index: 0,
            list: None,
        },
    ));
    assert_eq!(engine.queue_snapshot().items.len(), 1);
    assert!(matches!(
        engine
            .handle(CommandEnvelope::new(
                3,
                Command::AddToQueue {
                    track: explicit_track.clone(),
                },
            ))
            .ack,
        CommandAck::Rejected {
            reason: RejectReason::InvalidArgument,
            ..
        }
    ));
    assert!(matches!(
        engine
            .handle(CommandEnvelope::new(
                4,
                Command::QueueNext {
                    track: explicit_track,
                },
            ))
            .ack,
        CommandAck::Rejected {
            reason: RejectReason::InvalidArgument,
            ..
        }
    ));
    assert_eq!(engine.queue_snapshot().items.len(), 1);
}

#[test]
fn actor_runtime_persists_with_atomic_store_and_emits_shutdown_complete_even_on_save_error() {
    let dir = TempDir::new();
    let state_path = dir.state_path();

    {
        let store = AtomicStore::open(&state_path).unwrap();
        let audio = RecordingAudio::default();
        let actor =
            PlaybackActor::try_spawn(FakeClock::new(100, 1_700_000_100), audio.clone(), store)
                .unwrap();
        let handle = actor.handle();
        let sub = handle.subscribe().unwrap();

        assert!(matches!(sub.recv().unwrap(), CoreEvent::Playback(_)));
        assert!(matches!(sub.recv().unwrap(), CoreEvent::Queue(_)));

        assert!(matches!(
            handle
                .send(CommandEnvelope::new(1, Command::Initialize))
                .unwrap(),
            CommandAck::Accepted { .. }
        ));
        assert!(matches!(
            handle
                .send(CommandEnvelope::new(2, Command::Initialize))
                .unwrap(),
            CommandAck::Accepted { .. }
        ));
        handle
            .send(CommandEnvelope::new(
                3,
                Command::PlayTracks {
                    tracks: vec![
                        fixture_track("a", "Alpha", 200),
                        fixture_track("b", "Beta", 180),
                    ],
                    start_index: 0,
                    list: None,
                },
            ))
            .unwrap();
        let (snap, _) = handle.snapshots().unwrap();
        handle
            .send(CommandEnvelope::new(
                0,
                Command::Callback(AudioCallback::Started {
                    generation: snap.generation,
                    duration_ms: Some(200_000),
                    position_ms: 42_000,
                }),
            ))
            .unwrap();
        handle
            .send(CommandEnvelope::new(
                4,
                Command::Seek {
                    position_ms: 67_500,
                },
            ))
            .unwrap();

        actor.shutdown().unwrap();
        actor.shutdown().unwrap();
        assert!(handle.is_closed());
        assert_eq!(
            handle.send(CommandEnvelope::new(5, Command::Play)),
            Err(PlaybackError::OwnerClosed)
        );
        let shutdown_count = audio
            .ops()
            .iter()
            .filter(|op| **op == AudioOp::Shutdown)
            .count();
        assert_eq!(shutdown_count, 1);
    }

    // Reopen and verify restored paused state.
    {
        let store = AtomicStore::open(&state_path).unwrap();
        let audio = RecordingAudio::default();
        let actor = PlaybackActor::spawn(FakeClock::new(200, 1_700_000_200), audio.clone(), store);
        let handle = actor.handle();
        handle
            .send(CommandEnvelope::new(1, Command::RestoreSession))
            .unwrap();
        let (snap, q) = handle.snapshots().unwrap();
        assert_eq!(snap.lifecycle, OwnerLifecycle::Active);
        assert_eq!(snap.state, PlaybackState::Paused);
        assert_eq!(snap.position_ms, 67_500);
        assert_eq!(snap.current_track.unwrap().id, "a");
        assert_eq!(q.items.len(), 2);
        assert!(audio.ops().is_empty());
        actor.shutdown().unwrap();
    }

    // Shutdown with storage error MUST still stop audio, emit ShutdownComplete, and close owner.
    {
        let audio = RecordingAudio::default();
        let store = MemoryStore {
            fail_saves: true,
            ..MemoryStore::default()
        };
        let actor = PlaybackActor::spawn(FakeClock::new(300, 1_700_000_300), audio.clone(), store);
        let handle = actor.handle();
        let sub = handle.subscribe().unwrap();
        handle
            .send(CommandEnvelope::new(1, Command::Initialize))
            .unwrap();
        handle
            .send(CommandEnvelope::new(
                2,
                Command::PlayTracks {
                    tracks: vec![fixture_track("err-1", "Error Save", 100)],
                    start_index: 0,
                    list: None,
                },
            ))
            .unwrap();
        let err = actor.shutdown().unwrap_err();
        assert_eq!(err, PlaybackError::Storage(StorageError::ExternalChange));
        assert!(handle.is_closed());
        assert!(audio.ops().iter().any(|op| *op == AudioOp::Shutdown));
        let mut saw_shutdown_complete = false;
        while let Some(ev) = sub.recv() {
            if matches!(ev, CoreEvent::ShutdownComplete { .. }) {
                saw_shutdown_complete = true;
            }
        }
        assert!(saw_shutdown_complete);
    }
}

#[test]
fn slow_subscriber_receives_resync_required_without_starvation_when_stream_goes_quiet() {
    let actor = PlaybackActor::spawn(
        FakeClock::new(100, 1_700_000_000),
        RecordingAudio::default(),
        MemoryStore::default(),
    );
    let handle = actor.handle();
    let slow_rx = handle.subscribe_with_capacity(2).unwrap();

    handle
        .send(CommandEnvelope::new(1, Command::Initialize))
        .unwrap();
    handle
        .send(CommandEnvelope::new(
            2,
            Command::PlayTracks {
                tracks: vec![fixture_track("a", "Alpha", 120)],
                start_index: 0,
                list: None,
            },
        ))
        .unwrap();

    // Drain initial two events — NO further events arrive, yet ResyncRequired is delivered!
    assert!(matches!(slow_rx.recv().unwrap(), CoreEvent::Playback(_)));
    assert!(matches!(slow_rx.recv().unwrap(), CoreEvent::Queue(_)));
    let next_event = slow_rx.recv().unwrap();
    assert!(
        matches!(next_event, CoreEvent::ResyncRequired { .. }),
        "expected starvation-free ResyncRequired, got {next_event:?}"
    );
    assert_eq!(handle.snapshots().unwrap().1.items.len(), 1);
    actor.shutdown().unwrap();
}

#[cfg(feature = "mobile-queue")]
#[test]
fn mobile_recents_swipe_restore_and_resume_clear_mobile_closed_and_enqueue_starts() {
    let dir = TempDir::new();
    let state_path = dir.state_path();

    {
        let store = AtomicStore::open(&state_path).unwrap();
        let actor = PlaybackActor::spawn(
            FakeClock::new(100, 1_700_000_000),
            RecordingAudio::default(),
            store,
        );
        let handle = actor.handle();
        handle
            .send(CommandEnvelope::new(1, Command::Initialize))
            .unwrap();
        handle
            .send(CommandEnvelope::new(
                2,
                Command::PlayTracks {
                    tracks: vec![
                        fixture_track("m1", "Mobile 1", 120),
                        fixture_track("m2", "Mobile 2", 120),
                    ],
                    start_index: 0,
                    list: None,
                },
            ))
            .unwrap();
        handle
            .send(CommandEnvelope::new(
                3,
                Command::Lifecycle(AppLifecycleEvent::AndroidRecentsSwiped),
            ))
            .unwrap();
        actor.shutdown().unwrap();
    }

    // Reopen: QueueOnlyClosed (index == None, queue preserved), then AddToQueue starts playback
    // and clears mobile_closed so a later shutdown restores Paused (not QueueOnlyClosed).
    {
        let store = AtomicStore::open(&state_path).unwrap();
        let actor = PlaybackActor::spawn(
            FakeClock::new(200, 1_700_000_100),
            RecordingAudio::default(),
            store,
        );
        let handle = actor.handle();
        handle
            .send(CommandEnvelope::new(1, Command::RestoreSession))
            .unwrap();
        let (snap, q) = handle.snapshots().unwrap();
        assert_eq!(snap.state, PlaybackState::Idle);
        assert_eq!(snap.current_index, None);
        assert_eq!(q.items.len(), 2);

        handle
            .send(CommandEnvelope::new(
                2,
                Command::AddToQueue {
                    track: fixture_track("m3", "Mobile 3", 120),
                },
            ))
            .unwrap();
        let after_enqueue = handle.snapshots().unwrap().0;
        assert_eq!(after_enqueue.state, PlaybackState::Buffering);
        assert_eq!(after_enqueue.current_track.unwrap().id, "m3");
        actor.shutdown().unwrap();
    }

    {
        let store = AtomicStore::open(&state_path).unwrap();
        let actor = PlaybackActor::spawn(
            FakeClock::new(300, 1_700_000_200),
            RecordingAudio::default(),
            store,
        );
        let handle = actor.handle();
        handle
            .send(CommandEnvelope::new(1, Command::RestoreSession))
            .unwrap();
        let snap = handle.snapshots().unwrap().0;
        assert_eq!(snap.state, PlaybackState::Paused);
        assert_eq!(snap.current_track.unwrap().id, "m3");
        actor.shutdown().unwrap();
    }
}
