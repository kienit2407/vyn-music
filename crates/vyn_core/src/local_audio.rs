//! Authorized local RIFF/WAVE file decoder and observed PCM sink adapter.
//!
//! Pure safe Rust (`#![forbid(unsafe_code)]`), zero external dependencies, zero network access.
//! Proves real local audio decoding, sample-accurate seeking, volume/rate handling, pause/resume
//! continuity, durable callback retry without shutdown deadlock, and clean worker thread join.

use std::collections::VecDeque;
use std::fs::{self, File};
use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::sync::{
    Arc, Mutex,
    atomic::{AtomicBool, Ordering},
    mpsc::{self, Receiver, RecvTimeoutError, Sender},
};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use crate::model::Track;
use crate::playback::{AudioCallback, AudioOutput, AudioStartInfo, MediaVariant, PlaybackError};

const MAX_WAV_BYTES: u64 = 256 * 1024 * 1024;
const MAX_RIFF_CHUNKS: usize = 1024;
const MIN_SAMPLE_RATE: u32 = 8_000;
const MAX_SAMPLE_RATE: u32 = 192_000;
const DEFAULT_CHUNK_FRAMES: usize = 512;
const RETRY_BACKOFF: Duration = Duration::from_millis(1);

/// Resolves a track ID to an authorized local audio file path (never URLs or arbitrary paths).
pub trait LocalMediaResolver: Send + Sync + 'static {
    fn resolve_local_path(&self, track: &Track, variant: MediaVariant) -> Option<PathBuf>;
}

/// Receives decoded, normalized interleaved `f32` PCM samples in `[-1.0, 1.0]`.
pub trait PcmSink: Send + 'static {
    fn write_frames(
        &mut self,
        generation: u64,
        sample_rate: u32,
        channels: u16,
        start_frame: u64,
        samples: &[f32],
    );
}

/// Parsed RIFF/WAVE PCM stream format.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SampleFormat {
    Pcm16,
    Pcm24,
    Float32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct WavSpec {
    pub sample_rate: u32,
    pub channels: u16,
    pub format: SampleFormat,
    pub block_align: u16,
    pub data_offset: u64,
    pub data_bytes: u64,
    pub total_frames: u64,
}

impl WavSpec {
    pub fn duration_ms(&self) -> u64 {
        ((u128::from(self.total_frames) * 1000) / u128::from(self.sample_rate)) as u64
    }
}

/// Streaming RIFF/WAVE local file decoder supporting PCM16, PCM24, and IEEE Float32.
pub struct WavReader {
    file: File,
    spec: WavSpec,
    current_frame: u64,
    byte_buf: Vec<u8>,
}

impl WavReader {
    pub fn open(path: &Path) -> Result<Self, PlaybackError> {
        let meta = fs::symlink_metadata(path).map_err(|_| PlaybackError::DecodeFailed)?;
        if !meta.is_file() || meta.len() > MAX_WAV_BYTES || meta.len() < 44 {
            return Err(PlaybackError::DecodeFailed);
        }
        let mut file = File::open(path).map_err(|_| PlaybackError::DecodeFailed)?;
        let opened = file.metadata().map_err(|_| PlaybackError::DecodeFailed)?;
        if !opened.is_file() || opened.len() > MAX_WAV_BYTES || opened.len() < 44 {
            return Err(PlaybackError::DecodeFailed);
        }
        #[cfg(unix)]
        {
            use std::os::unix::fs::MetadataExt;
            if meta.dev() != opened.dev() || meta.ino() != opened.ino() {
                return Err(PlaybackError::DecodeFailed);
            }
        }

        let file_len = opened.len();
        let mut riff = [0u8; 12];
        file.read_exact(&mut riff)
            .map_err(|_| PlaybackError::DecodeFailed)?;
        let riff_size = u32::from_le_bytes([riff[4], riff[5], riff[6], riff[7]]);
        if &riff[0..4] != b"RIFF" || riff_size < 4 || &riff[8..12] != b"WAVE" {
            return Err(PlaybackError::DecodeFailed);
        }

        let mut fmt_parsed: Option<(u32, u16, SampleFormat, u16)> = None;
        let mut data_span: Option<(u64, u64)> = None;
        let mut offset = 12u64;
        let mut chunks_seen = 0usize;

        while offset + 8 <= file_len {
            chunks_seen += 1;
            if chunks_seen > MAX_RIFF_CHUNKS {
                return Err(PlaybackError::DecodeFailed);
            }
            file.seek(SeekFrom::Start(offset))
                .map_err(|_| PlaybackError::DecodeFailed)?;
            let mut header = [0u8; 8];
            file.read_exact(&mut header)
                .map_err(|_| PlaybackError::DecodeFailed)?;
            let chunk_id = &header[0..4];
            let chunk_size = u64::from(u32::from_le_bytes([
                header[4], header[5], header[6], header[7],
            ]));
            let payload_start = offset + 8;
            let payload_end = payload_start
                .checked_add(chunk_size)
                .ok_or(PlaybackError::DecodeFailed)?;
            if payload_end > file_len {
                return Err(PlaybackError::DecodeFailed);
            }

            if chunk_id == b"fmt " {
                if chunk_size < 16 {
                    return Err(PlaybackError::DecodeFailed);
                }
                let mut fmt_bytes = [0u8; 16];
                file.read_exact(&mut fmt_bytes)
                    .map_err(|_| PlaybackError::DecodeFailed)?;
                let audio_format = u16::from_le_bytes([fmt_bytes[0], fmt_bytes[1]]);
                let channels = u16::from_le_bytes([fmt_bytes[2], fmt_bytes[3]]);
                let sample_rate =
                    u32::from_le_bytes([fmt_bytes[4], fmt_bytes[5], fmt_bytes[6], fmt_bytes[7]]);
                let block_align = u16::from_le_bytes([fmt_bytes[12], fmt_bytes[13]]);
                let bits_per_sample = u16::from_le_bytes([fmt_bytes[14], fmt_bytes[15]]);

                if channels == 0
                    || channels > 2
                    || !(MIN_SAMPLE_RATE..=MAX_SAMPLE_RATE).contains(&sample_rate)
                {
                    return Err(PlaybackError::DecodeFailed);
                }
                let format = match (audio_format, bits_per_sample) {
                    (1, 16) => SampleFormat::Pcm16,
                    (1, 24) => SampleFormat::Pcm24,
                    (3, 32) => SampleFormat::Float32,
                    _ => return Err(PlaybackError::DecodeFailed),
                };
                let expected_align = channels
                    .checked_mul(bits_per_sample / 8)
                    .ok_or(PlaybackError::DecodeFailed)?;
                if block_align != expected_align || block_align == 0 {
                    return Err(PlaybackError::DecodeFailed);
                }
                fmt_parsed = Some((sample_rate, channels, format, block_align));
            } else if chunk_id == b"data" {
                data_span = Some((payload_start, chunk_size));
                if fmt_parsed.is_some() {
                    break;
                }
            }

            // RIFF chunks are word-aligned (padded to even byte boundary).
            let padded = chunk_size + (chunk_size & 1);
            offset = payload_start
                .checked_add(padded)
                .ok_or(PlaybackError::DecodeFailed)?;
        }

        let (sample_rate, channels, format, block_align) =
            fmt_parsed.ok_or(PlaybackError::DecodeFailed)?;
        let (data_offset, data_bytes) = data_span.ok_or(PlaybackError::DecodeFailed)?;
        if data_bytes == 0 || !data_bytes.is_multiple_of(u64::from(block_align)) {
            return Err(PlaybackError::DecodeFailed);
        }
        let total_frames = data_bytes / u64::from(block_align);
        file.seek(SeekFrom::Start(data_offset))
            .map_err(|_| PlaybackError::DecodeFailed)?;

        Ok(Self {
            file,
            spec: WavSpec {
                sample_rate,
                channels,
                format,
                block_align,
                data_offset,
                data_bytes,
                total_frames,
            },
            current_frame: 0,
            byte_buf: Vec::new(),
        })
    }

    pub fn spec(&self) -> WavSpec {
        self.spec
    }

    pub fn current_frame(&self) -> u64 {
        self.current_frame
    }

    pub fn position_ms(&self) -> u64 {
        ((u128::from(self.current_frame) * 1000) / u128::from(self.spec.sample_rate)) as u64
    }

    pub fn seek_ms(&mut self, at_ms: u64) -> Result<u64, PlaybackError> {
        let frame = ((u128::from(at_ms) * u128::from(self.spec.sample_rate)) / 1000)
            .min(u128::from(self.spec.total_frames)) as u64;
        let byte_pos = self
            .spec
            .data_offset
            .checked_add(frame * u64::from(self.spec.block_align))
            .ok_or(PlaybackError::DecodeFailed)?;
        self.file
            .seek(SeekFrom::Start(byte_pos))
            .map_err(|_| PlaybackError::DecodeFailed)?;
        self.current_frame = frame;
        Ok(self.position_ms())
    }

    /// Decode up to `max_frames` frames into `out`, applying finite clamped `volume`.
    /// Non-finite `volume` (`NaN`/`Inf`) safely mutes to `0.0` so outputs stay in `[-1.0, 1.0]`.
    pub fn read_frames(
        &mut self,
        max_frames: usize,
        volume: f32,
        out: &mut Vec<f32>,
    ) -> Result<usize, PlaybackError> {
        out.clear();
        let remaining = self.spec.total_frames.saturating_sub(self.current_frame);
        if remaining == 0 || max_frames == 0 {
            return Ok(0);
        }
        let to_read = (max_frames as u64).min(remaining) as usize;
        let byte_len = to_read * usize::from(self.spec.block_align);
        self.byte_buf.resize(byte_len, 0);
        self.file
            .read_exact(&mut self.byte_buf)
            .map_err(|_| PlaybackError::DecodeFailed)?;

        let vol = sanitize_volume(volume);
        let sample_count = to_read * usize::from(self.spec.channels);
        out.reserve(sample_count);

        match self.spec.format {
            SampleFormat::Pcm16 => {
                for chunk in self.byte_buf.chunks_exact(2) {
                    let raw = i16::from_le_bytes([chunk[0], chunk[1]]);
                    let norm = (f32::from(raw) / 32768.0).clamp(-1.0, 1.0);
                    out.push(norm * vol);
                }
            }
            SampleFormat::Pcm24 => {
                for chunk in self.byte_buf.chunks_exact(3) {
                    let sign = if chunk[2] & 0x80 != 0 { 0xFF } else { 0x00 };
                    let extended = i32::from_le_bytes([chunk[0], chunk[1], chunk[2], sign]);
                    let norm = (extended as f32 / 8_388_608.0).clamp(-1.0, 1.0);
                    out.push(norm * vol);
                }
            }
            SampleFormat::Float32 => {
                for chunk in self.byte_buf.chunks_exact(4) {
                    let raw = f32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]);
                    let clean = if raw.is_finite() {
                        raw.clamp(-1.0, 1.0)
                    } else {
                        0.0
                    };
                    out.push(clean * vol);
                }
            }
        }

        self.current_frame += to_read as u64;
        Ok(to_read)
    }
}

fn sanitize_volume(v: f32) -> f32 {
    if v.is_finite() {
        v.clamp(0.0, 1.0)
    } else {
        0.0
    }
}

fn sanitize_rate(r: f32) -> f32 {
    if r.is_finite() {
        r.clamp(0.25, 4.0)
    } else {
        1.0
    }
}

enum WorkerCmd {
    Start {
        generation: u64,
        reader: WavReader,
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

struct ActiveStream {
    generation: u64,
    reader: WavReader,
    paused: bool,
    /// Kept alive at EOF until Stop/Start/Shutdown so a racing Pause+Resume or Pause+Seek
    /// never hangs PlaybackEngine.
    ended: bool,
}

/// Callback target invoked asynchronously from the decode worker thread.
/// Must be non-blocking (e.g., `PlaybackHandle::post_callback`) and return `Err(QueueFull)`
/// when saturated so durable callbacks can be retried without deadlocking shutdown.
pub type CallbackPoster = Arc<dyn Fn(AudioCallback) -> Result<(), PlaybackError> + Send + Sync>;

/// Real local-file `AudioOutput` backed by a dedicated decode worker thread and `PcmSink`.
pub struct LocalAudioOutput<R: LocalMediaResolver> {
    resolver: R,
    tx: Sender<WorkerCmd>,
    stopping: Arc<AtomicBool>,
    join: Mutex<Option<JoinHandle<()>>>,
    callback_slot: Arc<Mutex<Option<CallbackPoster>>>,
}

impl<R: LocalMediaResolver> LocalAudioOutput<R> {
    /// Spawn a local WAV decode backend with deadline-based per-chunk pacing (`chunk_pace`).
    pub fn spawn<P: PcmSink>(
        resolver: R,
        sink: P,
        chunk_pace: Duration,
    ) -> Result<Self, PlaybackError> {
        let (tx, rx) = mpsc::channel::<WorkerCmd>();
        let stopping = Arc::new(AtomicBool::new(false));
        let stopping_worker = Arc::clone(&stopping);
        let callback_slot: Arc<Mutex<Option<CallbackPoster>>> = Arc::new(Mutex::new(None));
        let cb_worker = Arc::clone(&callback_slot);

        let join = thread::Builder::new()
            .name("vyn-local-decode".into())
            .spawn(move || {
                run_decode_worker(rx, sink, stopping_worker, cb_worker, chunk_pace);
            })
            .map_err(|_| PlaybackError::SpawnFailed)?;

        Ok(Self {
            resolver,
            tx,
            stopping,
            join: Mutex::new(Some(join)),
            callback_slot,
        })
    }

    pub fn attach_callback_poster(&self, poster: CallbackPoster) {
        if let Ok(mut slot) = self.callback_slot.lock() {
            *slot = Some(poster);
        }
    }

    pub fn callback_binder(&self) -> CallbackBinder {
        CallbackBinder {
            slot: Arc::clone(&self.callback_slot),
        }
    }
}

/// Thread-safe handle allowing the host to wire `PlaybackHandle::post_callback` into
/// `LocalAudioOutput` right after `PlaybackActor::spawn` consumes the `AudioOutput`.
#[derive(Clone)]
pub struct CallbackBinder {
    slot: Arc<Mutex<Option<CallbackPoster>>>,
}

impl CallbackBinder {
    pub fn bind(&self, poster: CallbackPoster) {
        if let Ok(mut guard) = self.slot.lock() {
            *guard = Some(poster);
        }
    }
}

impl<R: LocalMediaResolver> AudioOutput for LocalAudioOutput<R> {
    fn start(
        &mut self,
        generation: u64,
        track: &Track,
        variant: MediaVariant,
        at_ms: u64,
        rate: f32,
    ) -> Result<AudioStartInfo, PlaybackError> {
        if self.stopping.load(Ordering::Acquire) {
            return Err(PlaybackError::OwnerClosed);
        }
        let path = self
            .resolver
            .resolve_local_path(track, variant)
            .ok_or(PlaybackError::DecodeFailed)?;
        let mut reader = WavReader::open(&path)?;
        let duration_ms = reader.spec().duration_ms();
        if at_ms > 0 {
            reader.seek_ms(at_ms)?;
        }
        self.tx
            .send(WorkerCmd::Start {
                generation,
                reader,
                rate: sanitize_rate(rate),
            })
            .map_err(|_| PlaybackError::OwnerClosed)?;
        Ok(AudioStartInfo {
            duration_ms: Some(duration_ms),
        })
    }

    fn pause(&mut self, generation: u64) -> Result<(), PlaybackError> {
        self.tx
            .send(WorkerCmd::Pause(generation))
            .map_err(|_| PlaybackError::OwnerClosed)
    }

    fn resume(&mut self, generation: u64) -> Result<(), PlaybackError> {
        self.tx
            .send(WorkerCmd::Resume(generation))
            .map_err(|_| PlaybackError::OwnerClosed)
    }

    fn seek(&mut self, generation: u64, seek_token: u64, at_ms: u64) -> Result<(), PlaybackError> {
        self.tx
            .send(WorkerCmd::Seek {
                generation,
                token: seek_token,
                at_ms,
            })
            .map_err(|_| PlaybackError::OwnerClosed)
    }

    fn stop(&mut self, generation: u64) {
        let _ = self.tx.send(WorkerCmd::Stop(generation));
    }

    fn set_volume(&mut self, volume: f32) {
        if volume.is_finite() {
            let _ = self.tx.send(WorkerCmd::Volume(volume.clamp(0.0, 1.0)));
        }
    }

    fn set_rate(&mut self, rate: f32) {
        if rate.is_finite() {
            let _ = self.tx.send(WorkerCmd::Rate(rate.clamp(0.25, 4.0)));
        }
    }

    fn shutdown(&mut self) {
        self.stopping.store(true, Ordering::Release);
        let _ = self.tx.send(WorkerCmd::Shutdown);
        if let Ok(mut slot) = self.join.lock()
            && let Some(handle) = slot.take()
        {
            let _ = handle.join();
        }
    }
}

impl<R: LocalMediaResolver> Drop for LocalAudioOutput<R> {
    fn drop(&mut self) {
        self.shutdown();
    }
}

fn is_transient(cb: &AudioCallback) -> bool {
    matches!(cb, AudioCallback::Position { .. })
}

fn enqueue_or_post(
    slot: &Arc<Mutex<Option<CallbackPoster>>>,
    pending: &mut VecDeque<AudioCallback>,
    cb: AudioCallback,
) {
    if is_transient(&cb) {
        // Never reorder a transient position ahead of queued durable callbacks, and drop on QueueFull.
        if !pending.is_empty() {
            return;
        }
        if let Some(poster) = slot.lock().ok().and_then(|g| g.clone()) {
            let _ = poster(cb);
        }
        return;
    }
    if pending.is_empty()
        && let Some(poster) = slot.lock().ok().and_then(|g| g.clone())
    {
        match poster(cb.clone()) {
            Ok(()) | Err(PlaybackError::OwnerClosed) => return,
            Err(PlaybackError::QueueFull) => {}
            Err(_) => return,
        }
    }
    pending.push_back(cb);
}

fn flush_pending(slot: &Arc<Mutex<Option<CallbackPoster>>>, pending: &mut VecDeque<AudioCallback>) {
    let Some(poster) = slot.lock().ok().and_then(|g| g.clone()) else {
        return;
    };
    while let Some(front) = pending.front() {
        match poster(front.clone()) {
            Ok(()) => {
                pending.pop_front();
            }
            Err(PlaybackError::QueueFull) => break,
            Err(PlaybackError::OwnerClosed) => {
                pending.clear();
                break;
            }
            Err(_) => {
                pending.pop_front();
            }
        }
    }
}

fn run_decode_worker<P: PcmSink>(
    rx: Receiver<WorkerCmd>,
    mut sink: P,
    stopping: Arc<AtomicBool>,
    callbacks: Arc<Mutex<Option<CallbackPoster>>>,
    chunk_pace: Duration,
) {
    let mut active: Option<ActiveStream> = None;
    let mut volume = 0.8f32;
    let mut rate = 1.0f32;
    let mut pcm_buf = Vec::with_capacity(DEFAULT_CHUNK_FRAMES * 2);
    let mut pending_durable: VecDeque<AudioCallback> = VecDeque::new();
    let mut next_decode_at: Option<Instant> = None;

    while !stopping.load(Ordering::Acquire) {
        flush_pending(&callbacks, &mut pending_durable);

        let is_decoding = active
            .as_ref()
            .is_some_and(|stream| !stream.paused && !stream.ended);

        let wait_timeout = if !pending_durable.is_empty() {
            Some(RETRY_BACKOFF)
        } else if is_decoding {
            let now = Instant::now();
            let target = next_decode_at.unwrap_or(now);
            Some(target.saturating_duration_since(now))
        } else {
            None
        };

        let next_cmd = match wait_timeout {
            Some(dur) if dur.is_zero() => match rx.try_recv() {
                Ok(cmd) => Some(cmd),
                Err(mpsc::TryRecvError::Empty) => None,
                Err(mpsc::TryRecvError::Disconnected) => break,
            },
            Some(dur) => match rx.recv_timeout(dur) {
                Ok(cmd) => Some(cmd),
                Err(RecvTimeoutError::Timeout) => None,
                Err(RecvTimeoutError::Disconnected) => break,
            },
            None => match rx.recv() {
                Ok(cmd) => Some(cmd),
                Err(_) => break,
            },
        };

        if let Some(cmd) = next_cmd
            && !apply_cmd(
                cmd,
                &mut active,
                &mut volume,
                &mut rate,
                &callbacks,
                &mut pending_durable,
                &mut next_decode_at,
            )
        {
            break;
        }

        let mut should_exit = false;
        while let Ok(cmd) = rx.try_recv() {
            if !apply_cmd(
                cmd,
                &mut active,
                &mut volume,
                &mut rate,
                &callbacks,
                &mut pending_durable,
                &mut next_decode_at,
            ) {
                should_exit = true;
                break;
            }
        }
        if should_exit || stopping.load(Ordering::Acquire) {
            break;
        }

        flush_pending(&callbacks, &mut pending_durable);

        let Some(stream) = active.as_mut() else {
            continue;
        };
        if stream.paused || stream.ended {
            continue;
        }

        let now = Instant::now();
        if let Some(deadline) = next_decode_at
            && now < deadline
        {
            // Woke up early for a control command (e.g., Volume/Rate); honor chunk_pace.
            continue;
        }
        next_decode_at = Some(now + chunk_pace);

        let frames_per_step = ((DEFAULT_CHUNK_FRAMES as f32) * sanitize_rate(rate))
            .round()
            .max(1.0) as usize;
        let start_frame = stream.reader.current_frame();
        let spec = stream.reader.spec();
        match stream
            .reader
            .read_frames(frames_per_step, volume, &mut pcm_buf)
        {
            Ok(0) => {
                stream.ended = true;
                let gen_done = stream.generation;
                enqueue_or_post(
                    &callbacks,
                    &mut pending_durable,
                    AudioCallback::Ended {
                        generation: gen_done,
                    },
                );
            }
            Ok(_read) => {
                sink.write_frames(
                    stream.generation,
                    spec.sample_rate,
                    spec.channels,
                    start_frame,
                    &pcm_buf,
                );
                let pos_ms = stream.reader.position_ms();
                let dur_ms = spec.duration_ms();
                let gen_now = stream.generation;
                enqueue_or_post(
                    &callbacks,
                    &mut pending_durable,
                    AudioCallback::Position {
                        generation: gen_now,
                        position_ms: pos_ms,
                        duration_ms: Some(dur_ms),
                    },
                );
                if stream.reader.current_frame() >= spec.total_frames {
                    stream.ended = true;
                    enqueue_or_post(
                        &callbacks,
                        &mut pending_durable,
                        AudioCallback::Ended {
                            generation: gen_now,
                        },
                    );
                }
            }
            Err(error) => {
                let gen_err = stream.generation;
                active = None;
                next_decode_at = None;
                enqueue_or_post(
                    &callbacks,
                    &mut pending_durable,
                    AudioCallback::Failed {
                        generation: gen_err,
                        error,
                    },
                );
            }
        }
    }
}

fn apply_cmd(
    cmd: WorkerCmd,
    active: &mut Option<ActiveStream>,
    volume: &mut f32,
    rate: &mut f32,
    callbacks: &Arc<Mutex<Option<CallbackPoster>>>,
    pending_durable: &mut VecDeque<AudioCallback>,
    next_decode_at: &mut Option<Instant>,
) -> bool {
    match cmd {
        WorkerCmd::Start {
            generation,
            reader,
            rate: new_rate,
        } => {
            *rate = sanitize_rate(new_rate);
            let duration_ms = reader.spec().duration_ms();
            let position_ms = reader.position_ms();
            let already_at_eof = reader.current_frame() >= reader.spec().total_frames;
            *active = Some(ActiveStream {
                generation,
                reader,
                paused: false,
                ended: false,
            });
            *next_decode_at = Some(Instant::now());
            enqueue_or_post(
                callbacks,
                pending_durable,
                AudioCallback::Started {
                    generation,
                    duration_ms: Some(duration_ms),
                    position_ms,
                },
            );
            if already_at_eof && let Some(stream) = active.as_mut() {
                stream.ended = true;
                enqueue_or_post(
                    callbacks,
                    pending_durable,
                    AudioCallback::Ended { generation },
                );
            }
            true
        }
        WorkerCmd::Pause(gen_id) => {
            if let Some(stream) = active.as_mut()
                && stream.generation == gen_id
            {
                stream.paused = true;
                *next_decode_at = None;
            }
            true
        }
        WorkerCmd::Resume(gen_id) => {
            if let Some(stream) = active.as_mut()
                && stream.generation == gen_id
            {
                stream.paused = false;
                if stream.ended {
                    // Pause raced with EOF and dropped the first Ended: re-emit Ended cleanly.
                    enqueue_or_post(
                        callbacks,
                        pending_durable,
                        AudioCallback::Ended { generation: gen_id },
                    );
                } else {
                    *next_decode_at = Some(Instant::now());
                }
            }
            true
        }
        WorkerCmd::Seek {
            generation,
            token,
            at_ms,
        } => {
            if let Some(stream) = active.as_mut()
                && stream.generation == generation
            {
                match stream.reader.seek_ms(at_ms) {
                    Ok(actual_ms) => {
                        let at_eof =
                            stream.reader.current_frame() >= stream.reader.spec().total_frames;
                        stream.ended = at_eof;
                        enqueue_or_post(
                            callbacks,
                            pending_durable,
                            AudioCallback::SeekFinished {
                                generation,
                                seek_token: token,
                                position_ms: actual_ms,
                            },
                        );
                        if at_eof && !stream.paused {
                            enqueue_or_post(
                                callbacks,
                                pending_durable,
                                AudioCallback::Ended { generation },
                            );
                        } else if !stream.paused {
                            *next_decode_at = Some(Instant::now());
                        }
                    }
                    Err(error) => {
                        *active = None;
                        *next_decode_at = None;
                        enqueue_or_post(
                            callbacks,
                            pending_durable,
                            AudioCallback::Failed { generation, error },
                        );
                    }
                }
            }
            true
        }
        WorkerCmd::Stop(gen_id) => {
            if active
                .as_ref()
                .is_some_and(|stream| stream.generation <= gen_id)
            {
                *active = None;
                *next_decode_at = None;
            }
            true
        }
        WorkerCmd::Volume(v) => {
            if v.is_finite() {
                *volume = v.clamp(0.0, 1.0);
            }
            true
        }
        WorkerCmd::Rate(r) => {
            if r.is_finite() {
                *rate = r.clamp(0.25, 4.0);
            }
            true
        }
        WorkerCmd::Shutdown => {
            *active = None;
            *next_decode_at = None;
            pending_durable.clear();
            false
        }
    }
}
