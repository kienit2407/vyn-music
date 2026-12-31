//! End-to-end local audio decode gate (BRIDGE_CONTRACT.md Step 3).
//!
//! Generates original synthetic RIFF/WAVE files in test-owned temp directories (zero
//! copyrighted media, zero network calls) and verifies real byte-level decoding into an
//! observed PCM sink under `PlaybackActor` + `AtomicStore`:
//! - Exact decoded frame counts, frequency verification, and EOF auto-advance
//! - PCM16, PCM24 (sign-extension boundaries), and IEEE Float32 (NaN/Inf/clamp) decoding
//! - RIFF/WAVE parser edge cases (odd-length JUNK padding, data-before-fmt, mono, malformed)
//! - Sample-accurate seek into a distinct frequency region (300 Hz -> 1200 Hz) + EOF seek clamp
//! - Pause stillness (0 frames while paused), Pause-vs-EOF race recovery, and resume continuity
//! - Volume scaling, SetRate, NaN volume/rate resilience, and rapid skip generation fencing
//! - Durable callback retry under QueueFull and deadlock-free shutdown on bound=1 actor

use std::collections::HashMap;
use std::f32::consts::TAU;
use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::{
    Arc, Mutex,
    atomic::{AtomicUsize, Ordering},
};
use std::time::{Duration, Instant};

use vyn_core::local_audio::{
    LocalAudioOutput, LocalMediaResolver, PcmSink, SampleFormat, WavReader,
};
use vyn_core::model::Track;
use vyn_core::playback::{
    AudioCallback, AudioOutput, Command, CommandAck, CommandEnvelope, CoreEvent, MediaVariant,
    PlaybackActor, PlaybackError, PlaybackState, RejectReason, SystemClock,
};
use vyn_core::storage::AtomicStore;

struct TempDir(PathBuf);
impl TempDir {
    fn new() -> Self {
        let dir = std::env::temp_dir().join(format!("vyn-local-audio-{}", uuid::Uuid::new_v4()));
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

/// Write a standard RIFF/WAVE PCM16 stereo file with pure synthetic sine wave(s).
fn write_synthetic_wav_pcm16(path: &Path, sample_rate: u32, segments: &[(f32, u32)]) {
    let channels: u16 = 2;
    let bits_per_sample: u16 = 16;
    let block_align = channels * (bits_per_sample / 8);
    let byte_rate = sample_rate * u32::from(block_align);

    let mut pcm_bytes: Vec<u8> = Vec::new();
    let mut frame_idx: u64 = 0;
    for &(freq_hz, dur_ms) in segments {
        let frames = (u64::from(sample_rate) * u64::from(dur_ms)) / 1000;
        for _ in 0..frames {
            let t = frame_idx as f32 / sample_rate as f32;
            let sample = (TAU * freq_hz * t).sin() * 0.5;
            let quantized = (sample * 32767.0).round().clamp(-32768.0, 32767.0) as i16;
            let le = quantized.to_le_bytes();
            pcm_bytes.extend_from_slice(&le);
            pcm_bytes.extend_from_slice(&le);
            frame_idx += 1;
        }
    }

    write_raw_wav(
        path,
        1,
        channels,
        sample_rate,
        byte_rate,
        block_align,
        bits_per_sample,
        &pcm_bytes,
    );
}

#[allow(clippy::too_many_arguments)]
fn write_raw_wav(
    path: &Path,
    audio_format: u16,
    channels: u16,
    sample_rate: u32,
    byte_rate: u32,
    block_align: u16,
    bits_per_sample: u16,
    data: &[u8],
) {
    let data_size = data.len() as u32;
    let riff_size = 36 + data_size;
    let mut f = File::create(path).unwrap();
    f.write_all(b"RIFF").unwrap();
    f.write_all(&riff_size.to_le_bytes()).unwrap();
    f.write_all(b"WAVE").unwrap();
    f.write_all(b"fmt ").unwrap();
    f.write_all(&16u32.to_le_bytes()).unwrap();
    f.write_all(&audio_format.to_le_bytes()).unwrap();
    f.write_all(&channels.to_le_bytes()).unwrap();
    f.write_all(&sample_rate.to_le_bytes()).unwrap();
    f.write_all(&byte_rate.to_le_bytes()).unwrap();
    f.write_all(&block_align.to_le_bytes()).unwrap();
    f.write_all(&bits_per_sample.to_le_bytes()).unwrap();
    f.write_all(b"data").unwrap();
    f.write_all(&data_size.to_le_bytes()).unwrap();
    f.write_all(data).unwrap();
    f.sync_all().unwrap();
}

struct MapResolver(HashMap<String, PathBuf>);
impl LocalMediaResolver for MapResolver {
    fn resolve_local_path(&self, track: &Track, _variant: MediaVariant) -> Option<PathBuf> {
        self.0.get(&track.id).cloned()
    }
}

#[derive(Clone, Debug)]
struct ObservedChunk {
    generation: u64,
    sample_rate: u32,
    channels: u16,
    start_frame: u64,
    samples: Vec<f32>,
}

#[derive(Clone, Default)]
struct ObservedPcmSink {
    chunks: Arc<Mutex<Vec<ObservedChunk>>>,
}

impl ObservedPcmSink {
    fn chunks(&self) -> Vec<ObservedChunk> {
        self.chunks.lock().unwrap().clone()
    }

    fn total_frames_for(&self, generation: u64) -> u64 {
        self.chunks
            .lock()
            .unwrap()
            .iter()
            .filter(|c| c.generation == generation)
            .map(|c| (c.samples.len() / usize::from(c.channels)) as u64)
            .sum()
    }
}

impl PcmSink for ObservedPcmSink {
    fn write_frames(
        &mut self,
        generation: u64,
        sample_rate: u32,
        channels: u16,
        start_frame: u64,
        samples: &[f32],
    ) {
        self.chunks.lock().unwrap().push(ObservedChunk {
            generation,
            sample_rate,
            channels,
            start_frame,
            samples: samples.to_vec(),
        });
    }
}

fn fixture_track(id: &str, title: &str) -> Track {
    Track {
        id: id.into(),
        title: title.into(),
        ..Track::default()
    }
}

fn wait_until(timeout: Duration, mut pred: impl FnMut() -> bool) -> bool {
    let deadline = Instant::now() + timeout;
    while Instant::now() < deadline {
        if pred() {
            return true;
        }
        std::thread::sleep(Duration::from_millis(5));
    }
    pred()
}

fn estimate_left_freq_hz(samples: &[f32], channels: u16, sample_rate: u32) -> f32 {
    let ch = usize::from(channels);
    let left: Vec<f32> = samples.iter().step_by(ch).copied().collect();
    let crossings = left
        .windows(2)
        .filter(|w| w[0] <= 0.0 && w[1] > 0.0)
        .count();
    let duration_secs = left.len() as f32 / sample_rate as f32;
    crossings as f32 / duration_secs
}

#[test]
fn wav_reader_decodes_pcm24_float32_odd_junk_data_before_fmt_and_rejects_malformed() {
    let dir = TempDir::new();

    // 1. PCM24 mono with sign-extension boundary values:
    //    0x800000 (-8388608 -> -1.0), 0xFFFFFF (-1 -> -1/8388608), 0x7FFFFF (+8388607 -> ~+1.0).
    let pcm24_path = dir.path("pcm24_mono.wav");
    let pcm24_data: Vec<u8> = vec![
        0x00, 0x00, 0x80, // -8388608
        0xFF, 0xFF, 0xFF, // -1
        0xFF, 0xFF, 0x7F, // +8388607
    ];
    write_raw_wav(&pcm24_path, 1, 1, 16_000, 48_000, 3, 24, &pcm24_data);
    let mut r24 = WavReader::open(&pcm24_path).unwrap();
    assert_eq!(r24.spec().format, SampleFormat::Pcm24);
    assert_eq!(r24.spec().channels, 1);
    assert_eq!(r24.spec().total_frames, 3);
    let mut out = Vec::new();
    assert_eq!(r24.read_frames(8, 1.0, &mut out).unwrap(), 3);
    assert_eq!(out[0], -1.0);
    assert!((out[1] - (-1.0 / 8_388_608.0)).abs() < 1e-7);
    assert!((out[2] - (8_388_607.0 / 8_388_608.0)).abs() < 1e-7);
    // NaN volume must safely mute to 0.0 (never emit NaN).
    r24.seek_ms(0).unwrap();
    r24.read_frames(3, f32::NAN, &mut out).unwrap();
    assert!(out.iter().all(|&s| s == 0.0));

    // 2. Float32 mono containing NaN, +Inf, -Inf, +2.5, -3.0, and valid 0.5.
    let f32_path = dir.path("float32_mono.wav");
    let mut f32_bytes = Vec::new();
    for val in [f32::NAN, f32::INFINITY, f32::NEG_INFINITY, 2.5, -3.0, 0.5] {
        f32_bytes.extend_from_slice(&val.to_le_bytes());
    }
    write_raw_wav(&f32_path, 3, 1, 16_000, 64_000, 4, 32, &f32_bytes);
    let mut rf32 = WavReader::open(&f32_path).unwrap();
    assert_eq!(rf32.spec().format, SampleFormat::Float32);
    assert_eq!(rf32.read_frames(10, 1.0, &mut out).unwrap(), 6);
    assert_eq!(out, vec![0.0, 0.0, 0.0, 1.0, -1.0, 0.5]);

    // 3. Odd-length 3-byte JUNK chunk (requires 1-byte pad) + data chunk BEFORE fmt chunk.
    let custom_path = dir.path("odd_junk_data_first.wav");
    {
        let mut payload = Vec::new();
        // JUNK chunk of 3 bytes + 1 pad byte
        payload.extend_from_slice(b"JUNK");
        payload.extend_from_slice(&3u32.to_le_bytes());
        payload.extend_from_slice(&[1, 2, 3, 0]);
        // data chunk BEFORE fmt (2 mono PCM16 frames = 4 bytes)
        payload.extend_from_slice(b"data");
        payload.extend_from_slice(&4u32.to_le_bytes());
        payload.extend_from_slice(&16384i16.to_le_bytes());
        payload.extend_from_slice(&(-16384i16).to_le_bytes());
        // fmt chunk after data
        payload.extend_from_slice(b"fmt ");
        payload.extend_from_slice(&16u32.to_le_bytes());
        payload.extend_from_slice(&1u16.to_le_bytes()); // PCM
        payload.extend_from_slice(&1u16.to_le_bytes()); // mono
        payload.extend_from_slice(&16_000u32.to_le_bytes());
        payload.extend_from_slice(&32_000u32.to_le_bytes());
        payload.extend_from_slice(&2u16.to_le_bytes()); // block_align
        payload.extend_from_slice(&16u16.to_le_bytes());

        let mut f = File::create(&custom_path).unwrap();
        f.write_all(b"RIFF").unwrap();
        f.write_all(&((4 + payload.len()) as u32).to_le_bytes())
            .unwrap();
        f.write_all(b"WAVE").unwrap();
        f.write_all(&payload).unwrap();
    }
    let mut rc = WavReader::open(&custom_path).unwrap();
    assert_eq!(rc.read_frames(4, 1.0, &mut out).unwrap(), 2);
    assert!((out[0] - 0.5).abs() < 1e-4 && (out[1] + 0.5).abs() < 1e-4);
    // Seek past duration clamps cleanly to EOF.
    assert_eq!(rc.seek_ms(999_999).unwrap(), rc.spec().duration_ms());
    assert_eq!(rc.read_frames(4, 1.0, &mut out).unwrap(), 0);

    // 4. Malformed files rejected cleanly: zero data, unaligned data, bad channels, >1024 chunks.
    let zero_data = dir.path("zero.wav");
    write_raw_wav(&zero_data, 1, 1, 16_000, 32_000, 2, 16, &[]);
    assert!(matches!(
        WavReader::open(&zero_data),
        Err(PlaybackError::DecodeFailed)
    ));

    let unaligned = dir.path("unaligned.wav");
    write_raw_wav(&unaligned, 1, 2, 16_000, 64_000, 4, 16, &[0, 0, 0]);
    assert!(matches!(
        WavReader::open(&unaligned),
        Err(PlaybackError::DecodeFailed)
    ));

    let bad_ch = dir.path("bad_ch.wav");
    write_raw_wav(&bad_ch, 1, 6, 16_000, 192_000, 12, 16, &[0; 24]);
    assert!(matches!(
        WavReader::open(&bad_ch),
        Err(PlaybackError::DecodeFailed)
    ));

    let too_many_chunks = dir.path("chunks.wav");
    {
        let mut f = File::create(&too_many_chunks).unwrap();
        let body_len = 1030 * 8;
        f.write_all(b"RIFF").unwrap();
        f.write_all(&((4 + body_len) as u32).to_le_bytes()).unwrap();
        f.write_all(b"WAVE").unwrap();
        for _ in 0..1030 {
            f.write_all(b"JUNK").unwrap();
            f.write_all(&0u32.to_le_bytes()).unwrap();
        }
    }
    assert!(matches!(
        WavReader::open(&too_many_chunks),
        Err(PlaybackError::DecodeFailed)
    ));
}

#[test]
fn real_local_wav_decodes_exact_frame_counts_and_auto_advances_to_eof() {
    let dir = TempDir::new();
    let wav1 = dir.path("track1.wav");
    let wav2 = dir.path("track2.wav");
    write_synthetic_wav_pcm16(&wav1, 16_000, &[(440.0, 250)]);
    write_synthetic_wav_pcm16(&wav2, 16_000, &[(660.0, 200)]);

    let mut map = HashMap::new();
    map.insert("local-1".into(), wav1);
    map.insert("local-2".into(), wav2);

    let sink = ObservedPcmSink::default();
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
    // Capture gen1 deterministically from CommandAck (no race with fast decode).
    let gen1 = match handle
        .send(CommandEnvelope::new(
            2,
            Command::PlayTracks {
                tracks: vec![
                    fixture_track("local-1", "Synth 1"),
                    fixture_track("local-2", "Synth 2"),
                ],
                start_index: 0,
                list: None,
            },
        ))
        .unwrap()
    {
        CommandAck::Accepted { generation, .. } => generation,
        other => panic!("expected Accepted, got {other:?}"),
    };

    assert!(
        wait_until(Duration::from_secs(3), || {
            let snap = handle.snapshots().unwrap().0;
            snap.state == PlaybackState::Ended
                && snap
                    .current_track
                    .as_ref()
                    .is_some_and(|t| t.id == "local-2")
        }),
        "expected queue to auto-advance and reach Ended, got {:?}",
        handle.snapshots().unwrap().0
    );

    let gen2 = handle.snapshots().unwrap().0.generation;
    assert_ne!(gen1, gen2);
    assert_eq!(sink.total_frames_for(gen1), 4_000);
    assert_eq!(sink.total_frames_for(gen2), 3_200);

    let gen1_samples: Vec<f32> = sink
        .chunks()
        .into_iter()
        .filter(|c| c.generation == gen1)
        .flat_map(|c| c.samples)
        .collect();
    let freq1 = estimate_left_freq_hz(&gen1_samples, 2, 16_000);
    assert!((freq1 - 440.0).abs() < 25.0, "measured {freq1} Hz");

    let gen2_samples: Vec<f32> = sink
        .chunks()
        .into_iter()
        .filter(|c| c.generation == gen2)
        .flat_map(|c| c.samples)
        .collect();
    let freq2 = estimate_left_freq_hz(&gen2_samples, 2, 16_000);
    assert!((freq2 - 660.0).abs() < 25.0, "measured {freq2} Hz");

    actor.shutdown().unwrap();
}

#[test]
fn real_local_wav_seek_pause_resume_volume_rate_and_seek_finished_event() {
    let dir = TempDir::new();
    let wav = dir.path("two_tone.wav");
    // 16 kHz stereo, 2000ms total (63 chunks @ 512 frames): 0..1000ms @ 300 Hz, 1000..2000ms @ 1200 Hz.
    write_synthetic_wav_pcm16(&wav, 16_000, &[(300.0, 1000), (1200.0, 1000)]);

    let mut map = HashMap::new();
    map.insert("tone".into(), wav);

    let sink = ObservedPcmSink::default();
    let audio =
        LocalAudioOutput::spawn(MapResolver(map), sink.clone(), Duration::from_millis(8)).unwrap();
    let binder = audio.callback_binder();
    let store = AtomicStore::open(&dir.path("app.ron")).unwrap();
    let actor = PlaybackActor::spawn(SystemClock::new(), audio, store);
    let handle = actor.handle();
    let sub = handle.subscribe().unwrap();
    let cb_handle = handle.clone();
    binder.bind(Arc::new(move |cb| cb_handle.post_callback(cb)));

    handle
        .send(CommandEnvelope::new(1, Command::Initialize))
        .unwrap();
    handle
        .send(CommandEnvelope::new(2, Command::SetVolume { volume: 0.25 }))
        .unwrap();
    let gen1 = match handle
        .send(CommandEnvelope::new(
            3,
            Command::PlayTracks {
                tracks: vec![fixture_track("tone", "Two-Tone Fixture")],
                start_index: 0,
                list: None,
            },
        ))
        .unwrap()
    {
        CommandAck::Accepted { generation, .. } => generation,
        other => panic!("expected Accepted, got {other:?}"),
    };

    assert!(wait_until(Duration::from_secs(2), || {
        handle.snapshots().unwrap().0.state == PlaybackState::Playing && !sink.chunks().is_empty()
    }));

    // Pause mid-track: wait until worker has settled, verify track is NOT at EOF, and 0 frames decode.
    handle
        .send(CommandEnvelope::new(4, Command::Pause))
        .unwrap();
    assert!(wait_until(Duration::from_secs(1), || {
        let a = sink.total_frames_for(gen1);
        std::thread::sleep(Duration::from_millis(25));
        sink.total_frames_for(gen1) == a
    }));
    let frames_at_pause = sink.total_frames_for(gen1);
    assert!(frames_at_pause > 0 && frames_at_pause < 32_000);
    std::thread::sleep(Duration::from_millis(35));
    assert_eq!(sink.total_frames_for(gen1), frames_at_pause);

    // Drain prior events, issue Seek(1200ms) = frame 19_200, and wait for BOTH the sync
    // Seek snapshot AND the async SeekFinished snapshot (2 Playback events with position_ms == 1200).
    while sub.try_recv().is_some() {}
    handle
        .send(CommandEnvelope::new(5, Command::Seek { position_ms: 1200 }))
        .unwrap();
    let mut seek_snapshots = 0;
    let deadline = Instant::now() + Duration::from_secs(2);
    while seek_snapshots < 2 && Instant::now() < deadline {
        if let Some(CoreEvent::Playback(s)) = sub.recv_timeout(Duration::from_millis(100))
            && s.position_ms == 1200
        {
            seek_snapshots += 1;
        }
    }
    assert_eq!(
        seek_snapshots, 2,
        "expected both synchronous Seek and async SeekFinished snapshots"
    );

    // Set playback rate to 2.0x and Resume; decode should start at exact frame 19_200 (1200 Hz).
    handle
        .send(CommandEnvelope::new(6, Command::SetRate { rate: 2.0 }))
        .unwrap();
    let chunk_count_before_resume = sink.chunks().len();
    handle.send(CommandEnvelope::new(7, Command::Play)).unwrap();

    assert!(wait_until(Duration::from_secs(3), || {
        handle.snapshots().unwrap().0.state == PlaybackState::Ended
    }));

    let post_seek_chunks: Vec<ObservedChunk> = sink
        .chunks()
        .into_iter()
        .skip(chunk_count_before_resume)
        .filter(|c| c.generation == gen1)
        .collect();
    assert!(!post_seek_chunks.is_empty());
    assert_eq!(post_seek_chunks[0].start_frame, 19_200);
    assert_eq!(post_seek_chunks[0].sample_rate, 16_000);
    // At 2.0x rate, first chunk decodes 1024 frames (2 * 512).
    assert_eq!(post_seek_chunks[0].samples.len() / 2, 1024);

    let post_seek_samples: Vec<f32> = post_seek_chunks
        .iter()
        .flat_map(|c| c.samples.iter().copied())
        .collect();
    let post_seek_freq = estimate_left_freq_hz(&post_seek_samples, 2, 16_000);
    assert!(
        (post_seek_freq - 1200.0).abs() < 40.0,
        "got {post_seek_freq}"
    );

    let peak = post_seek_samples
        .iter()
        .map(|s| s.abs())
        .fold(0.0f32, f32::max);
    assert!((peak - 0.125).abs() < 0.015, "got peak {peak}");

    actor.shutdown().unwrap();
    let mut saw_shutdown = false;
    while let Some(ev) = sub.recv_timeout(Duration::from_secs(1)) {
        if matches!(ev, CoreEvent::ShutdownComplete { .. }) {
            saw_shutdown = true;
            break;
        }
    }
    assert!(saw_shutdown);
}

#[test]
fn pause_vs_eof_race_and_durable_callback_retry_under_queue_full_never_hang() {
    let dir = TempDir::new();
    let wav = dir.path("short.wav");
    // Short 100ms track (1600 frames) so it hits EOF quickly.
    write_synthetic_wav_pcm16(&wav, 16_000, &[(440.0, 100)]);

    let mut map = HashMap::new();
    map.insert("short".into(), wav.clone());

    // Part A: Inject transient QueueFull on first 3 callback attempts and verify durable
    // Started + Ended still deliver via worker retry without hanging.
    let sink = ObservedPcmSink::default();
    let audio =
        LocalAudioOutput::spawn(MapResolver(map), sink.clone(), Duration::from_millis(1)).unwrap();
    let binder = audio.callback_binder();
    let store = AtomicStore::open(&dir.path("app_a.ron")).unwrap();
    // Tight bound = 1 stresses backpressure & verifies deadlock-free shutdown too.
    let actor = PlaybackActor::try_spawn_with_bounds(SystemClock::new(), audio, store, 1).unwrap();
    let handle = actor.handle();
    let cb_handle = handle.clone();
    let fail_budget = Arc::new(AtomicUsize::new(3));
    binder.bind(Arc::new(move |cb| {
        if !matches!(cb, AudioCallback::Position { .. })
            && fail_budget
                .try_update(Ordering::SeqCst, Ordering::SeqCst, |n| n.checked_sub(1))
                .is_ok()
        {
            return Err(PlaybackError::QueueFull);
        }
        cb_handle.post_callback(cb)
    }));

    handle
        .send(CommandEnvelope::new(1, Command::Initialize))
        .unwrap();
    handle
        .send(CommandEnvelope::new(
            2,
            Command::PlayTracks {
                tracks: vec![fixture_track("short", "Short")],
                start_index: 0,
                list: None,
            },
        ))
        .unwrap();
    assert!(
        wait_until(Duration::from_secs(3), || {
            handle
                .snapshots()
                .is_ok_and(|(s, _)| s.state == PlaybackState::Ended)
        }),
        "durable Started/Ended retry should reach Ended even after QueueFull"
    );
    // Double idempotent shutdown on bound=1 actor.
    actor.shutdown().unwrap();
    actor.shutdown().unwrap();
    assert_eq!(
        handle.post_callback(AudioCallback::Ended { generation: 1 }),
        Err(PlaybackError::OwnerClosed)
    );

    // Part B: Direct Pause-vs-EOF race on LocalAudioOutput:
    // Start at EOF -> worker enters ended=true -> Pause -> Resume MUST re-emit Ended;
    // then Seek back to 0ms MUST clear ended and resume decoding.
    let mut map_b = HashMap::new();
    map_b.insert("short".into(), wav);
    let sink_b = ObservedPcmSink::default();
    let mut local =
        LocalAudioOutput::spawn(MapResolver(map_b), sink_b.clone(), Duration::from_millis(1))
            .unwrap();
    let events: Arc<Mutex<Vec<AudioCallback>>> = Arc::new(Mutex::new(Vec::new()));
    let events_cb = Arc::clone(&events);
    local.attach_callback_poster(Arc::new(move |cb| {
        events_cb.lock().unwrap().push(cb);
        Ok(())
    }));

    // Start directly at_ms >= duration (100ms), verify immediate Ended.
    local
        .start(
            1,
            &fixture_track("short", "Short"),
            MediaVariant::Music,
            500,
            f32::NAN,
        )
        .unwrap();
    assert!(wait_until(Duration::from_secs(1), || {
        events
            .lock()
            .unwrap()
            .iter()
            .any(|e| matches!(e, AudioCallback::Ended { generation: 1 }))
    }));
    // Pause + Resume while ended=true MUST re-emit Ended rather than hanging silently.
    local.pause(1).unwrap();
    local.resume(1).unwrap();
    assert!(wait_until(Duration::from_secs(1), || {
        events
            .lock()
            .unwrap()
            .iter()
            .filter(|e| matches!(e, AudioCallback::Ended { generation: 1 }))
            .count()
            >= 2
    }));
    // Seek back to 0ms clears ended and decodes all 1600 frames.
    local.set_volume(f32::NAN);
    local.set_rate(f32::NAN);
    local.seek(1, 99, 0).unwrap();
    assert!(wait_until(Duration::from_secs(2), || {
        sink_b.total_frames_for(1) == 1_600
    }));
    local.shutdown();
    local.shutdown();
}

#[test]
fn corrupt_missing_symlink_rejection_and_rapid_skip_mid_decode_shutdown() {
    let dir = TempDir::new();
    let corrupt = dir.path("corrupt.wav");
    fs::write(
        &corrupt,
        b"NOT_A_WAV_FILE_123456789012345678901234567890123456",
    )
    .unwrap();

    let valid1 = dir.path("valid1.wav");
    let valid2 = dir.path("valid2.wav");
    write_synthetic_wav_pcm16(&valid1, 16_000, &[(440.0, 1500)]);
    write_synthetic_wav_pcm16(&valid2, 16_000, &[(880.0, 1500)]);

    let mut map = HashMap::new();
    map.insert("corrupt".into(), corrupt);
    map.insert("missing".into(), dir.path("does_not_exist.wav"));
    map.insert("long1".into(), valid1.clone());
    map.insert("long2".into(), valid2);

    #[cfg(unix)]
    {
        let link = dir.path("link.wav");
        std::os::unix::fs::symlink(&valid1, &link).unwrap();
        map.insert("symlink".into(), link);
    }

    let sink = ObservedPcmSink::default();
    let audio =
        LocalAudioOutput::spawn(MapResolver(map), sink.clone(), Duration::from_millis(5)).unwrap();
    let binder = audio.callback_binder();
    let store = AtomicStore::open(&dir.path("app.ron")).unwrap();
    let actor = PlaybackActor::spawn(SystemClock::new(), audio, store);
    let handle = actor.handle();
    let cb_handle = handle.clone();
    binder.bind(Arc::new(move |cb| cb_handle.post_callback(cb)));
    handle
        .send(CommandEnvelope::new(1, Command::Initialize))
        .unwrap();

    for (cmd_id, id) in [(2, "corrupt"), (3, "missing")] {
        let ack = handle
            .send(CommandEnvelope::new(
                cmd_id,
                Command::PlayTracks {
                    tracks: vec![fixture_track(id, id)],
                    start_index: 0,
                    list: None,
                },
            ))
            .unwrap();
        assert!(matches!(
            ack,
            CommandAck::Rejected {
                reason: RejectReason::AudioFailed(PlaybackError::DecodeFailed),
                ..
            }
        ));
        assert_eq!(handle.snapshots().unwrap().0.state, PlaybackState::Error);
    }

    #[cfg(unix)]
    {
        let ack = handle
            .send(CommandEnvelope::new(
                4,
                Command::PlayTracks {
                    tracks: vec![fixture_track("symlink", "symlink")],
                    start_index: 0,
                    list: None,
                },
            ))
            .unwrap();
        assert!(matches!(
            ack,
            CommandAck::Rejected {
                reason: RejectReason::AudioFailed(PlaybackError::DecodeFailed),
                ..
            }
        ));
    }
    assert!(sink.chunks().is_empty());

    // Start long1, rapidly Next to long2 mid-decode, then shut down cleanly.
    handle
        .send(CommandEnvelope::new(
            5,
            Command::PlayTracks {
                tracks: vec![
                    fixture_track("long1", "Long 1"),
                    fixture_track("long2", "Long 2"),
                ],
                start_index: 0,
                list: None,
            },
        ))
        .unwrap();
    assert!(wait_until(Duration::from_secs(2), || {
        handle.snapshots().unwrap().0.state == PlaybackState::Playing && !sink.chunks().is_empty()
    }));
    let gen2 = match handle.send(CommandEnvelope::new(6, Command::Next)).unwrap() {
        CommandAck::Accepted { generation, .. } => generation,
        other => panic!("expected Accepted, got {other:?}"),
    };
    assert!(wait_until(Duration::from_secs(2), || {
        handle.snapshots().unwrap().0.state == PlaybackState::Playing
            && sink.total_frames_for(gen2) > 0
    }));
    actor.shutdown().unwrap();
    assert!(handle.is_closed());
}
