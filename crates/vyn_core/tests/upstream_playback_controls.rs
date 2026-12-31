//! Phase 3 upstream parity regression tests:
//! - A-B repeat loop (min length, crossfade/rate margin, 500ms cooldown, track-change & variant
//!   reset, manual seek interaction, real local WAV fixture loop verification)
//! - Sleep timer (`AtMonotonicMs` while Playing/Buffering/Paused + `EndOfTrack` parking paused
//!   at 0ms without auto-playing, including on real local WAV EOF)

use std::collections::HashMap;
use std::f32::consts::TAU;
use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::{
    Arc, Mutex,
    atomic::{AtomicU64, Ordering},
};
use std::time::{Duration, Instant};

use vyn_core::local_audio::{LocalAudioOutput, LocalMediaResolver, PcmSink};
use vyn_core::model::Track;
use vyn_core::playback::{
    AudioCallback, AudioOutput, AudioStartInfo, Clock, Command, CommandAck, CommandEnvelope,
    MediaVariant, PlaybackActor, PlaybackEngine, PlaybackError, PlaybackState, RejectReason,
    SessionPersistence, SleepTimer, SystemClock,
};
use vyn_core::queue::Repeat;
use vyn_core::session::Session;
use vyn_core::storage::{AtomicStore, BackupState, CommitOutcome, StorageError};

#[derive(Clone)]
struct FakeClock(Arc<AtomicU64>);
impl FakeClock {
    fn new(ms: u64) -> Self {
        Self(Arc::new(AtomicU64::new(ms)))
    }
    fn advance(&self, delta: u64) {
        self.0.fetch_add(delta, Ordering::SeqCst);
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

#[derive(Clone, Debug, PartialEq, Eq)]
enum Op {
    Start(u64, String, u64),
    Pause(u64),
    Seek(u64, u64),
    Stop(u64),
}

#[derive(Clone, Default)]
struct SpyAudio {
    ops: Arc<Mutex<Vec<Op>>>,
    fail_pause: Arc<Mutex<bool>>,
    fail_seek: Arc<Mutex<bool>>,
}
impl SpyAudio {
    fn ops(&self) -> Vec<Op> {
        self.ops.lock().unwrap().clone()
    }
}
impl AudioOutput for SpyAudio {
    fn start(
        &mut self,
        generation: u64,
        track: &Track,
        _variant: MediaVariant,
        at_ms: u64,
        _rate: f32,
    ) -> Result<AudioStartInfo, PlaybackError> {
        self.ops
            .lock()
            .unwrap()
            .push(Op::Start(generation, track.id.clone(), at_ms));
        Ok(AudioStartInfo {
            duration_ms: track.duration.map(|d| u64::from(d) * 1000),
        })
    }
    fn pause(&mut self, generation: u64) -> Result<(), PlaybackError> {
        if *self.fail_pause.lock().unwrap() {
            return Err(PlaybackError::AudioDeviceUnavailable);
        }
        self.ops.lock().unwrap().push(Op::Pause(generation));
        Ok(())
    }
    fn resume(&mut self, _generation: u64) -> Result<(), PlaybackError> {
        Ok(())
    }
    fn seek(&mut self, generation: u64, _seek_token: u64, at_ms: u64) -> Result<(), PlaybackError> {
        if *self.fail_seek.lock().unwrap() {
            return Err(PlaybackError::SeekUnsupported);
        }
        self.ops.lock().unwrap().push(Op::Seek(generation, at_ms));
        Ok(())
    }
    fn stop(&mut self, generation: u64) {
        self.ops.lock().unwrap().push(Op::Stop(generation));
    }
    fn set_volume(&mut self, _volume: f32) {}
    fn set_rate(&mut self, _rate: f32) {}
    fn shutdown(&mut self) {}
}

#[derive(Default)]
struct MemStore;
impl SessionPersistence for MemStore {
    fn load_session(&self) -> Result<Option<Session>, StorageError> {
        Ok(None)
    }
    fn save_session(&mut self, _session: &Session) -> Result<CommitOutcome, StorageError> {
        Ok(CommitOutcome::Published {
            directory_synced: true,
            previous_backup: BackupState::NotChanged,
        })
    }
}

fn track(id: &str, secs: u32) -> Track {
    Track {
        id: id.into(),
        title: format!("Title {id}"),
        duration: Some(secs),
        ..Track::default()
    }
}

#[test]
fn ab_loop_loops_on_end_honors_cooldown_crossfade_margin_and_clears_on_track_or_variant_change() {
    let clock = FakeClock::new(1_000);
    let audio = SpyAudio::default();
    let mut engine = PlaybackEngine::new(clock.clone(), audio.clone(), MemStore);
    engine.handle(CommandEnvelope::new(1, Command::Initialize));
    engine.handle(CommandEnvelope::new(
        2,
        Command::SetCrossfadeMs {
            crossfade_ms: 5_000,
        },
    ));
    engine.handle(CommandEnvelope::new(
        3,
        Command::PlayTracks {
            tracks: vec![track("a", 60), track("b", 60)],
            start_index: 0,
            list: None,
        },
    ));
    let gen1 = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen1,
            duration_ms: Some(60_000),
            position_ms: 5_000,
        }),
    ));

    // Set loop A=10s, B=20s -> seeks immediately to 10s.
    engine.handle(CommandEnvelope::new(
        4,
        Command::SetAbLoopStart {
            position_ms: 10_000,
        },
    ));
    // Complete seek token 1.
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::SeekFinished {
            generation: gen1,
            seek_token: 1,
            position_ms: 10_000,
        }),
    ));
    assert!(matches!(
        engine
            .handle(CommandEnvelope::new(
                5,
                Command::SetAbLoopEnd {
                    position_ms: 20_000,
                },
            ))
            .ack,
        CommandAck::Accepted { .. }
    ));
    let loop_snap = engine.playback_snapshot().ab_loop.unwrap();
    assert_eq!(loop_snap.start_ms, 10_000);
    assert_eq!(loop_snap.end_ms, Some(20_000));

    // Advance past 500ms cooldown and hit 20_000ms -> triggers loop-back seek to 10_000ms!
    clock.advance(600);
    let seeks_before = audio
        .ops()
        .iter()
        .filter(|op| matches!(op, Op::Seek(_, 10_000)))
        .count();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Position {
            generation: gen1,
            position_ms: 20_100,
            duration_ms: None,
        }),
    ));
    let seeks_after = audio
        .ops()
        .iter()
        .filter(|op| matches!(op, Op::Seek(_, 10_000)))
        .count();
    assert_eq!(seeks_after, seeks_before + 1);

    // Another delayed Position tick within 500ms cooldown MUST NOT trigger a second seek.
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::SeekFinished {
            generation: gen1,
            seek_token: 2,
            position_ms: 10_000,
        }),
    ));
    clock.advance(100);
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Position {
            generation: gen1,
            position_ms: 20_200,
            duration_ms: None,
        }),
    ));
    assert_eq!(
        audio
            .ops()
            .iter()
            .filter(|op| matches!(op, Op::Seek(_, 10_000)))
            .count(),
        seeks_after
    );

    // Crossfade margin check: 60s track with 5s crossfade -> latest = 54.5s.
    // Setting start=53.5s, end=58s is clamped to 54.5s (< 53.5+2s) and rejected cleanly!
    engine.handle(CommandEnvelope::new(
        6,
        Command::SetAbLoopStart {
            position_ms: 53_500,
        },
    ));
    assert!(matches!(
        engine
            .handle(CommandEnvelope::new(
                7,
                Command::SetAbLoopEnd {
                    position_ms: 58_000,
                },
            ))
            .ack,
        CommandAck::Rejected {
            reason: RejectReason::InvalidArgument,
            ..
        }
    ));

    // Switching variant to Video clears A-B loop.
    let mut mv = track("a-mv", 60);
    mv.video = true;
    engine.handle(CommandEnvelope::new(
        8,
        Command::SetMediaVariant {
            variant: MediaVariant::Video,
            alternate_track: Some(mv),
            offset_ms: 0,
        },
    ));
    assert_eq!(engine.playback_snapshot().ab_loop, None);

    // Changing track via Next clears A-B loop.
    engine.handle(CommandEnvelope::new(
        9,
        Command::SetAbLoopStart { position_ms: 2_000 },
    ));
    assert!(engine.playback_snapshot().ab_loop.is_some());
    engine.handle(CommandEnvelope::new(10, Command::Next));
    assert_eq!(engine.playback_snapshot().ab_loop, None);
}

#[test]
fn sleep_timer_monotonic_deadline_and_end_of_track_park_paused_without_auto_play() {
    let clock = FakeClock::new(10_000);
    let audio = SpyAudio::default();
    let mut engine = PlaybackEngine::new(clock.clone(), audio.clone(), MemStore);
    engine.handle(CommandEnvelope::new(1, Command::Initialize));
    engine.handle(CommandEnvelope::new(
        2,
        Command::PlayTracks {
            tracks: vec![track("s1", 100), track("s2", 120)],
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
            position_ms: 20_000,
        }),
    ));

    // 1. AtMonotonicMs(15_000): Tick at 14_000 keeps playing; Tick at 15_000 pauses and clears timer.
    engine.handle(CommandEnvelope::new(
        3,
        Command::SetSleepTimer {
            timer: SleepTimer::AtMonotonicMs(15_000),
        },
    ));
    clock.advance(4_000);
    engine.handle(CommandEnvelope::new(4, Command::Tick));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Playing);
    assert_eq!(
        engine.playback_snapshot().sleep_timer,
        SleepTimer::AtMonotonicMs(15_000)
    );

    clock.advance(1_000);
    engine.handle(CommandEnvelope::new(5, Command::Tick));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Paused);
    assert_eq!(engine.playback_snapshot().sleep_timer, SleepTimer::Off);

    // 2. AtMonotonicMs while Buffering cancels buffering and parks Paused (no stale auto-start).
    engine.handle(CommandEnvelope::new(6, Command::Next));
    let gen_buf = engine.generation();
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Buffering);
    engine.handle(CommandEnvelope::new(
        7,
        Command::SetSleepTimer {
            timer: SleepTimer::AtMonotonicMs(15_000),
        },
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Paused);
    assert_eq!(engine.playback_snapshot().sleep_timer, SleepTimer::Off);
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen_buf,
            duration_ms: Some(120_000),
            position_ms: 0,
        }),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Paused);

    // 3. SleepTimer::EndOfTrack advances to next track (or stays on Repeat::One) and parks Paused @ 0ms.
    engine.handle(CommandEnvelope::new(8, Command::JumpToIndex { index: 0 }));
    let gen_eot = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen_eot,
            duration_ms: Some(100_000),
            position_ms: 90_000,
        }),
    ));
    engine.handle(CommandEnvelope::new(
        9,
        Command::SetSleepTimer {
            timer: SleepTimer::EndOfTrack,
        },
    ));
    let starts_before = audio
        .ops()
        .iter()
        .filter(|op| matches!(op, Op::Start(_, _, _)))
        .count();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended {
            generation: gen_eot,
        }),
    ));
    let snap = engine.playback_snapshot();
    assert_eq!(snap.sleep_timer, SleepTimer::Off);
    assert_eq!(snap.state, PlaybackState::Paused);
    assert_eq!(snap.current_track.unwrap().id, "s2");
    assert_eq!(snap.position_ms, 0);
    // MUST NOT have started audio for s2!
    let starts_after = audio
        .ops()
        .iter()
        .filter(|op| matches!(op, Op::Start(_, _, _)))
        .count();
    assert_eq!(starts_after, starts_before);

    // Repeat::One + EndOfTrack parks the SAME track at 0ms Paused.
    engine.handle(CommandEnvelope::new(
        10,
        Command::SetRepeat {
            repeat: Repeat::One,
        },
    ));
    engine.handle(CommandEnvelope::new(11, Command::Play));
    let gen_r1 = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: gen_r1,
            duration_ms: Some(120_000),
            position_ms: 50_000,
        }),
    ));
    engine.handle(CommandEnvelope::new(
        12,
        Command::SetSleepTimer {
            timer: SleepTimer::EndOfTrack,
        },
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended { generation: gen_r1 }),
    ));
    let snap2 = engine.playback_snapshot();
    assert_eq!(snap2.state, PlaybackState::Paused);
    assert_eq!(snap2.current_track.unwrap().id, "s2");
    assert_eq!(snap2.position_ms, 0);
}

struct TempDir(PathBuf);
impl TempDir {
    fn new() -> Self {
        let dir = std::env::temp_dir().join(format!("vyn-p3-controls-{}", uuid::Uuid::new_v4()));
        fs::create_dir(&dir).unwrap();
        Self(dir)
    }
    fn path(&self, name: &str) -> PathBuf {
        self.0.join(name)
    }
}
impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn write_wav(path: &Path, sample_rate: u32, dur_ms: u32) {
    let frames = (u64::from(sample_rate) * u64::from(dur_ms)) / 1000;
    let mut pcm = Vec::with_capacity((frames * 4) as usize);
    for i in 0..frames {
        let s = ((TAU * 440.0 * (i as f32 / sample_rate as f32)).sin() * 16000.0) as i16;
        let le = s.to_le_bytes();
        pcm.extend_from_slice(&le);
        pcm.extend_from_slice(&le);
    }
    let data_size = pcm.len() as u32;
    let mut f = File::create(path).unwrap();
    f.write_all(b"RIFF").unwrap();
    f.write_all(&(36 + data_size).to_le_bytes()).unwrap();
    f.write_all(b"WAVE").unwrap();
    f.write_all(b"fmt ").unwrap();
    f.write_all(&16u32.to_le_bytes()).unwrap();
    f.write_all(&1u16.to_le_bytes()).unwrap();
    f.write_all(&2u16.to_le_bytes()).unwrap();
    f.write_all(&sample_rate.to_le_bytes()).unwrap();
    f.write_all(&(sample_rate * 4).to_le_bytes()).unwrap();
    f.write_all(&4u16.to_le_bytes()).unwrap();
    f.write_all(&16u16.to_le_bytes()).unwrap();
    f.write_all(b"data").unwrap();
    f.write_all(&data_size.to_le_bytes()).unwrap();
    f.write_all(&pcm).unwrap();
}

struct MapResolver(HashMap<String, PathBuf>);
impl LocalMediaResolver for MapResolver {
    fn resolve_local_path(&self, track: &Track, _variant: MediaVariant) -> Option<PathBuf> {
        self.0.get(&track.id).cloned()
    }
}

#[derive(Clone, Default)]
struct CountingSink(Arc<AtomicU64>);
impl PcmSink for CountingSink {
    fn write_frames(
        &mut self,
        _generation: u64,
        _sample_rate: u32,
        channels: u16,
        _start_frame: u64,
        samples: &[f32],
    ) {
        self.0.fetch_add(
            (samples.len() / usize::from(channels)) as u64,
            Ordering::SeqCst,
        );
    }
}

#[test]
fn sleep_end_of_track_works_end_to_end_on_real_local_wav_fixture() {
    let dir = TempDir::new();
    let wav1 = dir.path("a.wav");
    let wav2 = dir.path("b.wav");
    write_wav(&wav1, 16_000, 200);
    write_wav(&wav2, 16_000, 200);
    let mut map = HashMap::new();
    map.insert("w1".into(), wav1);
    map.insert("w2".into(), wav2);

    let sink = CountingSink::default();
    let audio =
        LocalAudioOutput::spawn(MapResolver(map), sink.clone(), Duration::from_millis(2)).unwrap();
    let binder = audio.callback_binder();
    let store = AtomicStore::open(&dir.path("app.ron")).unwrap();
    let actor = PlaybackActor::spawn(SystemClock::new(), audio, store);
    let handle = actor.handle();
    let cb_handle = handle.clone();
    binder.bind(Arc::new(move |cb| cb_handle.post_callback(cb)));

    handle
        .send(CommandEnvelope::new(1, Command::Initialize))
        .unwrap();
    handle
        .send(CommandEnvelope::new(
            2,
            Command::SetSleepTimer {
                timer: SleepTimer::EndOfTrack,
            },
        ))
        .unwrap();
    handle
        .send(CommandEnvelope::new(
            3,
            Command::PlayTracks {
                tracks: vec![track("w1", 0), track("w2", 0)],
                start_index: 0,
                list: None,
            },
        ))
        .unwrap();

    let deadline = Instant::now() + Duration::from_secs(3);
    while Instant::now() < deadline {
        let snap = handle.snapshots().unwrap().0;
        if snap.sleep_timer == SleepTimer::Off && snap.state == PlaybackState::Paused {
            break;
        }
        std::thread::sleep(Duration::from_millis(5));
    }
    let snap = handle.snapshots().unwrap().0;
    assert_eq!(snap.state, PlaybackState::Paused);
    assert_eq!(snap.sleep_timer, SleepTimer::Off);
    assert_eq!(snap.current_track.unwrap().id, "w2");
    assert_eq!(snap.position_ms, 0);
    // Only w1 (3200 frames) decoded; w2 never started decoding!
    assert_eq!(sink.0.load(Ordering::SeqCst), 3_200);
    actor.shutdown().unwrap();
}

#[test]
fn sleep_and_ab_loop_edge_cases_rollback_recents_interruption_u64_max_and_real_wav_loop() {
    use vyn_core::playback::AppLifecycleEvent;

    // 1. u64::MAX overflow protection when duration_ms == 0 + seek failure rollback.
    let clock = FakeClock::new(1_000);
    let audio = SpyAudio::default();
    let mut engine = PlaybackEngine::new(clock.clone(), audio.clone(), MemStore);
    engine.handle(CommandEnvelope::new(1, Command::Initialize));
    engine.handle(CommandEnvelope::new(
        2,
        Command::PlayTracks {
            tracks: vec![track("zero-dur", 0)],
            start_index: 0,
            list: None,
        },
    ));
    let g1 = engine.generation();
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: g1,
            duration_ms: Some(0),
            position_ms: 0,
        }),
    ));
    engine.handle(CommandEnvelope::new(
        3,
        Command::SetAbLoopStart {
            position_ms: u64::MAX,
        },
    ));
    engine.handle(CommandEnvelope::new(
        4,
        Command::SetAbLoopEnd {
            position_ms: u64::MAX,
        },
    ));
    // End at u64::MAX with start at u64::MAX resets start to 0 (never produces 0ms loop!).
    let l = engine.playback_snapshot().ab_loop.unwrap();
    assert_eq!(l.start_ms, 0);
    assert_eq!(l.end_ms, Some(u64::MAX));
    engine.handle(CommandEnvelope::new(5, Command::ClearAbLoop));

    // Seek failure rolls back SetAbLoopStart cleanly.
    *audio.fail_seek.lock().unwrap() = true;
    assert!(matches!(
        engine
            .handle(CommandEnvelope::new(
                6,
                Command::SetAbLoopStart { position_ms: 5_000 },
            ))
            .ack,
        CommandAck::Rejected {
            reason: RejectReason::AudioFailed(PlaybackError::SeekUnsupported),
            ..
        }
    ));
    assert_eq!(engine.playback_snapshot().ab_loop, None);
    *audio.fail_seek.lock().unwrap() = false;

    // 2. audio.pause failure preserves armed sleep timer for retry.
    *audio.fail_pause.lock().unwrap() = true;
    engine.handle(CommandEnvelope::new(
        7,
        Command::SetSleepTimer {
            timer: SleepTimer::AtMonotonicMs(2_000),
        },
    ));
    clock.advance(1_500);
    assert!(matches!(
        engine.handle(CommandEnvelope::new(8, Command::Tick)).ack,
        CommandAck::Rejected {
            reason: RejectReason::AudioFailed(PlaybackError::AudioDeviceUnavailable),
            ..
        }
    ));
    assert_eq!(
        engine.playback_snapshot().sleep_timer,
        SleepTimer::AtMonotonicMs(2_000)
    );
    *audio.fail_pause.lock().unwrap() = false;
    engine.handle(CommandEnvelope::new(9, Command::Tick));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Paused);
    assert_eq!(engine.playback_snapshot().sleep_timer, SleepTimer::Off);

    // 3. Expired AtMonotonicMs during audio interruption clears resume intent (no auto-resume!).
    engine.handle(CommandEnvelope::new(10, Command::Play));
    engine.handle(CommandEnvelope::new(
        11,
        Command::SetSleepTimer {
            timer: SleepTimer::AtMonotonicMs(5_000),
        },
    ));
    engine.handle(CommandEnvelope::new(
        12,
        Command::Lifecycle(AppLifecycleEvent::AudioInterruptionBegan),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Paused);
    clock.advance(3_000); // now = 5_500 >= 5_000
    engine.handle(CommandEnvelope::new(13, Command::Tick));
    assert_eq!(engine.playback_snapshot().sleep_timer, SleepTimer::Off);
    engine.handle(CommandEnvelope::new(
        14,
        Command::Lifecycle(AppLifecycleEvent::AudioInterruptionEnded {
            should_resume: true,
        }),
    ));
    assert_eq!(engine.playback_snapshot().state, PlaybackState::Paused);

    // 4. Elapsed AtMonotonicMs at AudioCallback::Ended parks Paused instead of starting next track,
    //    AND preserves Video variant + artwork when Repeat::One stays on the same track.
    let mut mv = track("mv-1", 60);
    mv.video = true;
    engine.handle(CommandEnvelope::new(15, Command::Play));
    engine.handle(CommandEnvelope::new(
        16,
        Command::SetMediaVariant {
            variant: MediaVariant::Video,
            alternate_track: Some(mv),
            offset_ms: 0,
        },
    ));
    let g_mv = engine.generation();
    let epoch_mv = engine.playback_snapshot().track_epoch;
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Started {
            generation: g_mv,
            duration_ms: Some(60_000),
            position_ms: 10_000,
        }),
    ));
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::ArtworkResolved {
            track_epoch: epoch_mv,
            artwork_revision: 1,
            artwork_ref: "mv-art".into(),
        }),
    ));
    engine.handle(CommandEnvelope::new(
        17,
        Command::SetRepeat {
            repeat: Repeat::One,
        },
    ));
    engine.handle(CommandEnvelope::new(
        18,
        Command::SetSleepTimer {
            timer: SleepTimer::AtMonotonicMs(6_000),
        },
    ));
    clock.advance(1_000); // now = 6_500 >= 6_000 before Ended arrives
    engine.handle(CommandEnvelope::new(
        0,
        Command::Callback(AudioCallback::Ended { generation: g_mv }),
    ));
    let snap = engine.playback_snapshot();
    assert_eq!(snap.state, PlaybackState::Paused);
    assert_eq!(snap.sleep_timer, SleepTimer::Off);
    assert_eq!(snap.variant, MediaVariant::Video);
    assert_eq!(snap.artwork_ref.as_deref(), Some("mv-art"));

    // 5. AndroidRecentsSwiped clears sleep_timer and ab_loop.
    engine.handle(CommandEnvelope::new(19, Command::Play));
    engine.handle(CommandEnvelope::new(
        20,
        Command::SetAbLoopStart { position_ms: 1_000 },
    ));
    engine.handle(CommandEnvelope::new(
        21,
        Command::SetSleepTimer {
            timer: SleepTimer::EndOfTrack,
        },
    ));
    engine.handle(CommandEnvelope::new(
        22,
        Command::Lifecycle(AppLifecycleEvent::AndroidRecentsSwiped),
    ));
    assert_eq!(engine.playback_snapshot().sleep_timer, SleepTimer::Off);
    assert_eq!(engine.playback_snapshot().ab_loop, None);

    // 6. Real local WAV fixture A-B loop: 4s WAV with loop [500ms..2600ms] decodes > 64_000 frames
    //    (proving real loop-back past 1 full pass) until ClearAbLoop lets it reach Ended!
    let dir = TempDir::new();
    let wav = dir.path("loop.wav");
    write_wav(&wav, 16_000, 4_000); // 64_000 frames total
    let mut map = HashMap::new();
    map.insert("loop-wav".into(), wav);
    let sink = CountingSink::default();
    let local_audio =
        LocalAudioOutput::spawn(MapResolver(map), sink.clone(), Duration::from_millis(1)).unwrap();
    let binder = local_audio.callback_binder();
    let store = AtomicStore::open(&dir.path("app.ron")).unwrap();
    let actor = PlaybackActor::spawn(SystemClock::new(), local_audio, store);
    let handle = actor.handle();
    let cb_handle = handle.clone();
    binder.bind(Arc::new(move |cb| cb_handle.post_callback(cb)));

    handle
        .send(CommandEnvelope::new(1, Command::Initialize))
        .unwrap();
    handle
        .send(CommandEnvelope::new(
            2,
            Command::PlayTracks {
                tracks: vec![track("loop-wav", 0)],
                start_index: 0,
                list: None,
            },
        ))
        .unwrap();
    let start_wait = Instant::now() + Duration::from_secs(2);
    while Instant::now() < start_wait
        && handle.snapshots().unwrap().0.state != PlaybackState::Playing
    {
        std::thread::sleep(Duration::from_millis(2));
    }
    handle
        .send(CommandEnvelope::new(
            3,
            Command::SetAbLoopStart { position_ms: 500 },
        ))
        .unwrap();
    handle
        .send(CommandEnvelope::new(
            4,
            Command::SetAbLoopEnd { position_ms: 2_600 },
        ))
        .unwrap();

    // Wait until decoded frame count exceeds a full 4s track (> 66_000 frames -> proved looping!).
    let loop_wait = Instant::now() + Duration::from_secs(4);
    while Instant::now() < loop_wait && sink.0.load(Ordering::SeqCst) <= 66_000 {
        std::thread::sleep(Duration::from_millis(5));
    }
    assert!(
        sink.0.load(Ordering::SeqCst) > 66_000,
        "expected A-B loop to decode > 66_000 frames, got {}",
        sink.0.load(Ordering::SeqCst)
    );
    assert_eq!(handle.snapshots().unwrap().0.state, PlaybackState::Playing);

    // ClearAbLoop allows track to finish naturally to Ended.
    handle
        .send(CommandEnvelope::new(5, Command::ClearAbLoop))
        .unwrap();
    let end_wait = Instant::now() + Duration::from_secs(3);
    while Instant::now() < end_wait && handle.snapshots().unwrap().0.state != PlaybackState::Ended {
        std::thread::sleep(Duration::from_millis(5));
    }
    assert_eq!(handle.snapshots().unwrap().0.state, PlaybackState::Ended);
    actor.shutdown().unwrap();
}
