//! Phase 3 upstream parity regression tests:
//! - Keep current song playing when starting radio (`db1d36eddd`)
//! - Stale/changed/failed radio requests never clobber user queue
//! - Manual queue ahead of autoplay & provenance preserved across restart (`277193ec81`, `c06c5b6663`)
//! - Multi-page playlist shuffle & late-page fill + waiting-at-end resume (`4be885ae07`)

use std::fs;
use std::path::PathBuf;
use std::sync::{
    Arc, Mutex,
    atomic::{AtomicU64, Ordering},
};

use vyn_core::model::Track;
use vyn_core::playback::{
    AudioCallback, AudioOutput, AudioStartInfo, Clock, Command, CommandEnvelope, MediaVariant,
    PlaybackActor, PlaybackEngine, PlaybackError, PlaybackState, SessionPersistence,
};
use vyn_core::queue::Repeat;
use vyn_core::session::Session;
use vyn_core::storage::{AtomicStore, BackupState, CommitOutcome, StorageError};

#[derive(Clone)]
struct FakeClock(Arc<AtomicU64>);
impl FakeClock {
    fn new() -> Self {
        Self(Arc::new(AtomicU64::new(1000)))
    }
}
impl Clock for FakeClock {
    fn now_monotonic_ms(&self) -> u64 {
        self.0.load(Ordering::SeqCst)
    }
    fn now_unix_secs(&self) -> u64 {
        1_700_000_000
    }
}

#[derive(Clone, Default)]
struct CountingAudio {
    starts: Arc<Mutex<Vec<(u64, String)>>>,
}
impl CountingAudio {
    fn starts(&self) -> Vec<(u64, String)> {
        self.starts.lock().unwrap().clone()
    }
}
impl AudioOutput for CountingAudio {
    fn start(
        &mut self,
        generation: u64,
        track: &Track,
        _variant: MediaVariant,
        _at_ms: u64,
        _rate: f32,
    ) -> Result<AudioStartInfo, PlaybackError> {
        self.starts
            .lock()
            .unwrap()
            .push((generation, track.id.clone()));
        Ok(AudioStartInfo {
            duration_ms: track.duration.map(|d| u64::from(d) * 1000),
        })
    }
    fn pause(&mut self, _generation: u64) -> Result<(), PlaybackError> {
        Ok(())
    }
    fn resume(&mut self, _generation: u64) -> Result<(), PlaybackError> {
        Ok(())
    }
    fn seek(
        &mut self,
        _generation: u64,
        _seek_token: u64,
        _at_ms: u64,
    ) -> Result<(), PlaybackError> {
        Ok(())
    }
    fn stop(&mut self, _generation: u64) {}
    fn set_volume(&mut self, _volume: f32) {}
    fn set_rate(&mut self, _rate: f32) {}
    fn shutdown(&mut self) {}
}

#[derive(Default)]
struct MemoryStore {
    saved: Option<String>,
}
impl SessionPersistence for MemoryStore {
    fn load_session(&self) -> Result<Option<Session>, StorageError> {
        self.saved
            .as_deref()
            .map(|s| serde_json::from_str(s).map_err(|_| StorageError::InvalidSession))
            .transpose()
    }
    fn save_session(&mut self, session: &Session) -> Result<CommitOutcome, StorageError> {
        self.saved =
            Some(serde_json::to_string(session).map_err(|_| StorageError::InvalidSession)?);
        Ok(CommitOutcome::Published {
            directory_synced: true,
            previous_backup: BackupState::NotChanged,
        })
    }
}

struct TempDir(PathBuf);
impl TempDir {
    fn new() -> Self {
        let dir = std::env::temp_dir().join(format!("vyn-p3-radio-{}", uuid::Uuid::new_v4()));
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

fn track(id: &str) -> Track {
    Track {
        id: id.into(),
        title: format!("Title {id}"),
        duration: Some(120),
        ..Track::default()
    }
}

fn ids(engine: &PlaybackEngine<FakeClock, CountingAudio, MemoryStore>) -> Vec<String> {
    engine
        .queue_snapshot()
        .items
        .into_iter()
        .map(|i| i.track_id)
        .collect()
}

#[test]
fn start_radio_on_current_song_keeps_playback_running_and_fences_stale_or_changed_results() {
    let audio = CountingAudio::default();
    let mut engine = PlaybackEngine::new(FakeClock::new(), audio.clone(), MemoryStore::default());
    engine.handle(CommandEnvelope::new(1, Command::Initialize));
    engine.handle(CommandEnvelope::new(
        2,
        Command::PlayTracks {
            tracks: vec![track("seed"), track("old-1"), track("old-2")],
            start_index: 0,
            list: None,
        },
    ));
    let gen_before = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen_before,
            duration_ms: Some(120_000),
            position_ms: 41_000,
        }),
    ));
    assert_eq!(audio.starts().len(), 1);

    // 1. StartRadio(keep_current=true) on the playing song MUST NOT restart audio or drop queue yet.
    engine.handle(CommandEnvelope::new(
        3,
        Command::StartRadio {
            ask_id: 10,
            seed: track("seed"),
            keep_current: true,
        },
    ));
    assert_eq!(engine.generation(), gen_before);
    assert_eq!(audio.starts().len(), 1);
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Playing);
    assert_eq!(ids(&engine), vec!["seed", "old-1", "old-2"]);

    // Stale ask_id=9 or wrong seed MUST be ignored.
    engine.handle(CommandEnvelope::new(
        4,
        Command::ApplyRadio {
            ask_id: 9,
            seed: "seed".into(),
            tracks: vec![track("wrong-ask")],
        },
    ));
    engine.handle(CommandEnvelope::new(
        5,
        Command::ApplyRadio {
            ask_id: 10,
            seed: "other-seed".into(),
            tracks: vec![track("wrong-seed")],
        },
    ));
    assert_eq!(ids(&engine), vec!["seed", "old-1", "old-2"]);

    // Eligible radio result for ask_id=10 replaces upcoming while keeping current song playing!
    engine.handle(CommandEnvelope::new(
        6,
        Command::ApplyRadio {
            ask_id: 10,
            seed: "seed".into(),
            tracks: vec![track("seed"), track("r1"), track("r2")],
        },
    ));
    assert_eq!(engine.generation(), gen_before);
    assert_eq!(audio.starts().len(), 1);
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Playing);
    assert_eq!(engine.playback_snapshot().position_ms, 41_000);
    assert_eq!(ids(&engine), vec!["seed", "r1", "r2"]);

    // 2. If user modifies queue while radio is in flight, deferred result is discarded (Changed).
    engine.handle(CommandEnvelope::new(
        7,
        Command::StartRadio {
            ask_id: 11,
            seed: track("seed"),
            keep_current: true,
        },
    ));
    engine.handle(CommandEnvelope::new(
        8,
        Command::AddToQueue {
            track: track("user-added"),
        },
    ));
    engine.handle(CommandEnvelope::new(
        9,
        Command::ApplyRadio {
            ask_id: 11,
            seed: "seed".into(),
            tracks: vec![track("stale-radio")],
        },
    ));
    assert_eq!(ids(&engine), vec!["seed", "user-added", "r1", "r2"]);

    // 3. Empty/failed radio result preserves existing queue untouched.
    engine.handle(CommandEnvelope::new(
        10,
        Command::StartRadio {
            ask_id: 12,
            seed: track("seed"),
            keep_current: true,
        },
    ));
    engine.handle(CommandEnvelope::new(11, Command::FailRadio { ask_id: 12 }));
    assert_eq!(ids(&engine), vec!["seed", "user-added", "r1", "r2"]);
}

#[test]
fn manual_queue_precedes_autoplay_and_provenance_survives_atomic_store_restart() {
    let dir = TempDir::new();
    let path = dir.state_path();

    // Launch 1: start radio on seed, receive radio rows [r1, r2], then AddToQueue m1 -> [seed, m1, r1, r2].
    {
        let store = AtomicStore::open(&path).unwrap();
        let actor = PlaybackActor::spawn(FakeClock::new(), CountingAudio::default(), store);
        let handle = actor.handle();
        handle
            .send(CommandEnvelope::new(1, Command::Initialize))
            .unwrap();
        handle
            .send(CommandEnvelope::new(
                2,
                Command::StartRadio {
                    ask_id: 1,
                    seed: track("seed"),
                    keep_current: false,
                },
            ))
            .unwrap();
        handle
            .send(CommandEnvelope::new(
                3,
                Command::ApplyRadio {
                    ask_id: 1,
                    seed: "seed".into(),
                    tracks: vec![track("r1"), track("r2")],
                },
            ))
            .unwrap();
        handle
            .send(CommandEnvelope::new(
                4,
                Command::AddToQueue { track: track("m1") },
            ))
            .unwrap();
        let q: Vec<String> = handle
            .snapshots()
            .unwrap()
            .1
            .items
            .into_iter()
            .map(|i| i.track_id)
            .collect();
        assert_eq!(q, vec!["seed", "m1", "r1", "r2"]);
        actor.shutdown().unwrap();
    }

    // Launch 2: restore session, AddToQueue m2 MUST still land ahead of [r1, r2]!
    {
        let store = AtomicStore::open(&path).unwrap();
        let actor = PlaybackActor::spawn(FakeClock::new(), CountingAudio::default(), store);
        let handle = actor.handle();
        handle
            .send(CommandEnvelope::new(1, Command::RestoreSession))
            .unwrap();
        handle
            .send(CommandEnvelope::new(
                2,
                Command::AddToQueue { track: track("m2") },
            ))
            .unwrap();
        let q: Vec<String> = handle
            .snapshots()
            .unwrap()
            .1
            .items
            .into_iter()
            .map(|i| i.track_id)
            .collect();
        assert_eq!(q, vec!["seed", "m1", "m2", "r1", "r2"]);
        actor.shutdown().unwrap();
    }
}

#[test]
fn multipage_shuffled_playlist_incorporates_all_pages_and_resumes_when_ran_out() {
    let audio = CountingAudio::default();
    let mut engine = PlaybackEngine::new(FakeClock::new(), audio, MemoryStore::default());
    engine.handle(CommandEnvelope::new(1, Command::Initialize));

    // Page 1 (2 tracks) starts shuffled with fill_id="pl-big", load_id=100.
    engine.handle(CommandEnvelope::new(
        2,
        Command::PlayTracksFilling {
            tracks: vec![track("p1-a"), track("p1-b")],
            start_index: 0,
            list: None,
            fill_id: "pl-big".into(),
            load_id: 100,
            shuffled: true,
        },
    ));
    assert!(engine.playback_snapshot().shuffled);
    assert_eq!(engine.queue_snapshot().items.len(), 2);

    // Stale page for old load_id=99 or wrong fill_id MUST be ignored.
    engine.handle(CommandEnvelope::new(
        3,
        Command::AppendFillPage {
            fill_id: "pl-big".into(),
            load_id: 99,
            tracks: vec![track("stale")],
            more: false,
        },
    ));
    assert_eq!(engine.queue_snapshot().items.len(), 2);

    // Page 2 arrives -> mixed into shuffled queue; Page 3 arrives after playback ran out at end!
    engine.handle(CommandEnvelope::new(
        4,
        Command::AppendFillPage {
            fill_id: "pl-big".into(),
            load_id: 100,
            tracks: vec![track("p2-a"), track("p2-b")],
            more: true,
        },
    ));
    assert_eq!(engine.queue_snapshot().items.len(), 4);

    // Jump to last track and reach EOF while more=true: engine waits in Buffering (not Ended).
    engine.handle(CommandEnvelope::new(5, Command::JumpToIndex { index: 3 }));
    let gen_last = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen_last,
            duration_ms: Some(120_000),
            position_ms: 0,
        }),
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended {
            generation: gen_last,
        }),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Buffering);

    // Page 3 arrives (more=false) -> automatically advances and starts track at index 4!
    engine.handle(CommandEnvelope::new(
        6,
        Command::AppendFillPage {
            fill_id: "pl-big".into(),
            load_id: 100,
            tracks: vec![track("p3-a"), track("p3-b")],
            more: false,
        },
    ));
    assert_eq!(engine.queue_snapshot().items.len(), 6);
    assert_eq!(engine.playback_snapshot().current_index, Some(4));
    assert_ne!(engine.generation(), gen_last);

    // Repeat::All wraps cleanly once fill has ended.
    engine.handle(CommandEnvelope::new(
        7,
        Command::SetRepeat {
            repeat: Repeat::All,
        },
    ));
    engine.handle(CommandEnvelope::new(8, Command::JumpToIndex { index: 5 }));
    let gen_end = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen_end,
            duration_ms: Some(120_000),
            position_ms: 0,
        }),
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended {
            generation: gen_end,
        }),
    ));
    assert_eq!(engine.playback_snapshot().current_index, Some(0));
}

#[test]
fn fill_waiting_respects_pause_recents_next_remove_and_empty_final_page() {
    use vyn_core::playback::{AppLifecycleEvent, CommandAck, RejectReason};

    // 1. Pause while waiting in Buffering (ran_out=true) MUST NOT auto-start on late AppendFillPage.
    let audio = CountingAudio::default();
    let mut engine = PlaybackEngine::new(FakeClock::new(), audio.clone(), MemoryStore::default());
    engine.handle(CommandEnvelope::new(1, Command::Initialize));
    engine.handle(CommandEnvelope::new(
        2,
        Command::PlayTracksFilling {
            tracks: vec![track("p1")],
            start_index: 0,
            list: None,
            fill_id: "pl".into(),
            load_id: 1,
            shuffled: false,
        },
    ));
    // Rejected Next on last track of filling playlist must NOT leak fill.ran_out = true!
    let gen1 = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen1,
            duration_ms: Some(120_000),
            position_ms: 10_000,
        }),
    ));
    assert!(matches!(
        engine.handle(CommandEnvelope::new(3, Command::Next)).ack,
        CommandAck::Rejected {
            reason: RejectReason::InvalidIndex,
            ..
        }
    ));
    engine.handle(CommandEnvelope::new(
        4,
        Command::AppendFillPage {
            fill_id: "pl".into(),
            load_id: 1,
            tracks: vec![track("p2")],
            more: true,
        },
    ));
    // p1 MUST still be Playing uninterrupted!
    assert_eq!(engine.playback_snapshot().current_track.unwrap().id, "p1");
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Playing);

    // Jump to p2, reach EOF -> enters waiting Buffering, then Pause -> late page must stay Paused.
    engine.handle(CommandEnvelope::new(5, Command::JumpToIndex { index: 1 }));
    let gen2 = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen2,
            duration_ms: Some(120_000),
            position_ms: 0,
        }),
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended { generation: gen2 }),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Buffering);
    engine.handle(CommandEnvelope::new(6, Command::Pause));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Paused);
    let starts_before = audio.starts().len();
    engine.handle(CommandEnvelope::new(
        7,
        Command::AppendFillPage {
            fill_id: "pl".into(),
            load_id: 1,
            tracks: vec![track("p3")],
            more: false,
        },
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Paused);
    assert_eq!(audio.starts().len(), starts_before);
    assert_eq!(engine.queue_snapshot().items.len(), 3);

    // 2. Empty final page (more=false) while waiting: Repeat::Off -> Ended; Repeat::All -> wraps to 0.
    let mut engine2 = PlaybackEngine::new(
        FakeClock::new(),
        CountingAudio::default(),
        MemoryStore::default(),
    );
    engine2.handle(CommandEnvelope::new(1, Command::Initialize));
    engine2.handle(CommandEnvelope::new(
        2,
        Command::PlayTracksFilling {
            tracks: vec![track("a")],
            start_index: 0,
            list: None,
            fill_id: "pl2".into(),
            load_id: 2,
            shuffled: false,
        },
    ));
    let g = engine2.generation();
    engine2.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: g,
            duration_ms: Some(60_000),
            position_ms: 0,
        }),
    ));
    engine2.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended { generation: g }),
    ));
    engine2.handle(CommandEnvelope::new(
        3,
        Command::AppendFillPage {
            fill_id: "pl2".into(),
            load_id: 2,
            tracks: vec![],
            more: false,
        },
    ));
    assert_eq!(engine2.playback_snapshot().state, PlaybackState::Ended);

    // 3. AndroidRecentsSwiped while waiting clears fill so late page cannot auto-start.
    let mut engine3 = PlaybackEngine::new(
        FakeClock::new(),
        CountingAudio::default(),
        MemoryStore::default(),
    );
    engine3.handle(CommandEnvelope::new(1, Command::Initialize));
    engine3.handle(CommandEnvelope::new(
        2,
        Command::PlayTracksFilling {
            tracks: vec![track("a")],
            start_index: 0,
            list: None,
            fill_id: "pl3".into(),
            load_id: 3,
            shuffled: false,
        },
    ));
    let g3 = engine3.generation();
    engine3.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: g3,
            duration_ms: Some(60_000),
            position_ms: 0,
        }),
    ));
    engine3.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended { generation: g3 }),
    ));
    engine3.handle(CommandEnvelope::new(
        3,
        Command::Lifecycle(AppLifecycleEvent::AndroidRecentsSwiped),
    ));
    engine3.handle(CommandEnvelope::new(
        4,
        Command::AppendFillPage {
            fill_id: "pl3".into(),
            load_id: 3,
            tracks: vec![track("late")],
            more: false,
        },
    ));
    assert_eq!(engine3.playback_snapshot().state, PlaybackState::Paused);
    assert_eq!(engine3.queue_snapshot().items.len(), 1);
}

#[test]
fn radio_dedupes_filters_hidden_and_advances_if_current_ended_mid_request() {
    use vyn_core::playback::{CommandAck, RejectReason};

    let audio = CountingAudio::default();
    let mut engine = PlaybackEngine::new(FakeClock::new(), audio.clone(), MemoryStore::default());
    engine.set_hide_explicit(true);
    engine.hidden_mut().songs.insert("hid-1".into());
    engine.handle(CommandEnvelope::new(1, Command::Initialize));

    // Explicit seed rejected when hide_explicit = true.
    let mut exp = track("exp-seed");
    exp.explicit = true;
    assert!(matches!(
        engine
            .handle(CommandEnvelope::new(
                2,
                Command::StartRadio {
                    ask_id: 1,
                    seed: exp.clone(),
                    keep_current: false,
                },
            ))
            .ack,
        CommandAck::Rejected {
            reason: RejectReason::InvalidArgument,
            ..
        }
    ));

    // Start playing seed, request deferred radio, then seed hits Ended BEFORE ApplyRadio arrives!
    engine.handle(CommandEnvelope::new(
        3,
        Command::PlayTracks {
            tracks: vec![track("seed")],
            start_index: 0,
            list: None,
        },
    ));
    let gen1 = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen1,
            duration_ms: Some(120_000),
            position_ms: 0,
        }),
    ));
    engine.handle(CommandEnvelope::new(
        4,
        Command::StartRadio {
            ask_id: 20,
            seed: track("seed"),
            keep_current: true,
        },
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended { generation: gen1 }),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Ended);

    // ApplyRadio with duplicates + hidden + explicit must filter & deduplicate AND auto-start r1!
    engine.handle(CommandEnvelope::new(
        5,
        Command::ApplyRadio {
            ask_id: 20,
            seed: "seed".into(),
            tracks: vec![track("hid-1"), exp, track("r1"), track("r1"), track("r2")],
        },
    ));
    assert_eq!(ids(&engine), vec!["seed", "r1", "r2"]);
    assert_eq!(engine.playback_snapshot().current_track.unwrap().id, "r1");
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Buffering);
}
