//! Replaceable single-owner bridge runtime (no process-global `OnceLock` lock-in).
//!
//! Manages one `PlaybackActor` backed by `AtomicStore` + `LocalAudioOutput` (or a custom
//! injected `AudioOutput`), plus device-local `SoundProfileStore` and in-memory `LyricsPreferences`.
//! Explicit `shutdown()` serializes teardown, persists final state, joins worker threads, and
//! allows clean reopen without overlapping owners.

use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use vyn_core::local_audio::{LocalAudioOutput, LocalMediaResolver, PcmSink};
use vyn_core::lyrics::{LyricsPreferences, LyricsProvider, LyricsSource};
use vyn_core::model::Track;
use vyn_core::playback::{
    AudioOutput, Command, CommandAck, CommandEnvelope, CommandSource, EventSubscription,
    MediaVariant, PlaybackActor, PlaybackHandle, PlaybackSnapshot, QueueSnapshot,
    SessionPersistence, SystemClock,
};
use vyn_core::sound_profile::{OutputRouteKey, SoundProfile, SoundProfileStore};
use vyn_core::storage::AtomicStore;

use crate::dto::{
    BRIDGE_API_VERSION, CoreEventDto, PlaybackSnapshotDto, QueueSnapshotDto, SessionInfoDto,
};
use crate::error::{BridgeError, BridgeErrorCode};

const SESSION_FILE_NAME: &str = "vyn-session.ron";
const DEFAULT_DECODE_PACE_MS: u32 = 5;
const MIN_DECODE_PACE_MS: u32 = 1;
const MAX_DECODE_PACE_MS: u32 = 50;

/// Strict local WAV resolver: only maps safe opaque track IDs (`[A-Za-z0-9_-]{1,128}`) to
/// regular (non-symlink) `<media_dir>/<id>.wav` files strictly inside the canonical `media_dir`.
#[derive(Clone, Debug)]
pub struct SafeDirectoryWavResolver {
    media_dir: Option<PathBuf>,
}

impl SafeDirectoryWavResolver {
    pub fn new(media_dir: Option<PathBuf>) -> Self {
        Self { media_dir }
    }
}

fn is_safe_media_stem(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 128
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

impl LocalMediaResolver for SafeDirectoryWavResolver {
    fn resolve_local_path(&self, track: &Track, _variant: MediaVariant) -> Option<PathBuf> {
        let dir = self.media_dir.as_ref()?;
        if !is_safe_media_stem(&track.id) {
            return None;
        }
        // Re-verify base directory is still a non-symlink regular directory.
        let dir_meta = fs::symlink_metadata(dir).ok()?;
        if dir_meta.file_type().is_symlink() || !dir_meta.file_type().is_dir() {
            return None;
        }
        let candidate = dir.join(format!("{}.wav", track.id));
        let meta = fs::symlink_metadata(&candidate).ok()?;
        if meta.file_type().is_symlink() || !meta.file_type().is_file() {
            return None;
        }
        let canonical = fs::canonicalize(&candidate).ok()?;
        if !canonical.starts_with(dir) {
            return None;
        }
        Some(canonical)
    }
}

/// Validates and canonicalizes a writable directory (rejecting empty paths and existing symlinks).
fn prepare_regular_dir(raw: &Path, create_if_missing: bool) -> Result<PathBuf, BridgeError> {
    if raw.as_os_str().is_empty() {
        return Err(BridgeError::invalid_argument(
            "directory path must not be empty",
        ));
    }
    match fs::symlink_metadata(raw) {
        Ok(meta) => {
            if meta.file_type().is_symlink() || !meta.file_type().is_dir() {
                return Err(BridgeError::new(
                    BridgeErrorCode::StorageError,
                    false,
                    "configured path must be a regular non-symlink directory",
                ));
            }
        }
        Err(err) if err.kind() == io::ErrorKind::NotFound => {
            if !create_if_missing {
                return Err(BridgeError::new(
                    BridgeErrorCode::StorageError,
                    false,
                    "configured media directory does not exist",
                ));
            }
            fs::create_dir_all(raw).map_err(|_| {
                BridgeError::new(
                    BridgeErrorCode::StorageError,
                    false,
                    "failed to prepare bridge directory",
                )
            })?;
            let created_meta = fs::symlink_metadata(raw).map_err(|_| {
                BridgeError::new(
                    BridgeErrorCode::StorageError,
                    false,
                    "unable to inspect bridge directory",
                )
            })?;
            if created_meta.file_type().is_symlink() || !created_meta.file_type().is_dir() {
                return Err(BridgeError::new(
                    BridgeErrorCode::StorageError,
                    false,
                    "configured path must be a regular non-symlink directory",
                ));
            }
        }
        Err(_) => {
            return Err(BridgeError::new(
                BridgeErrorCode::StorageError,
                false,
                "unable to inspect configured directory",
            ));
        }
    }
    fs::canonicalize(raw).map_err(|_| {
        BridgeError::new(
            BridgeErrorCode::StorageError,
            false,
            "unable to canonicalize configured directory",
        )
    })
}

/// PCM sink that counts total decoded audio frames across the active session for objective
/// Flutter/Rust end-to-end verification (never streams raw PCM over Dart FFI).
#[derive(Clone)]
pub struct CountingPcmSink {
    decoded_frames: Arc<AtomicU64>,
}

impl CountingPcmSink {
    pub fn new(decoded_frames: Arc<AtomicU64>) -> Self {
        Self { decoded_frames }
    }
}

impl PcmSink for CountingPcmSink {
    fn write_frames(
        &mut self,
        _generation: u64,
        _sample_rate: u32,
        channels: u16,
        _start_frame: u64,
        samples: &[f32],
    ) {
        let ch = usize::from(channels.max(1));
        let frames = (samples.len() / ch) as u64;
        self.decoded_frames.fetch_add(frames, Ordering::Relaxed);
    }
}

/// Bounded event stream wrapper handed to Flutter/FRB consumers.
pub struct BridgeEventStream {
    inner: EventSubscription,
}

impl BridgeEventStream {
    pub(crate) fn new(inner: EventSubscription) -> Self {
        Self { inner }
    }

    /// Blocks until the next `CoreEventDto` arrives or the owner closes (`None`).
    pub fn recv(&self) -> Option<CoreEventDto> {
        self.inner.recv().map(CoreEventDto::from)
    }

    /// Non-blocking pop of the next buffered event.
    pub fn try_recv(&self) -> Option<CoreEventDto> {
        self.inner.try_recv().map(CoreEventDto::from)
    }

    /// Waits up to `timeout` for the next event.
    pub fn recv_timeout(&self, timeout: Duration) -> Option<CoreEventDto> {
        self.inner.recv_timeout(timeout).map(CoreEventDto::from)
    }
}

/// Single-owner bridge session holding the active `PlaybackActor`, sound store, and lyrics prefs.
/// Note: `usual_sound` and `lyrics_prefs` are currently session-scoped (ephemeral across reopen)
/// while per-track/per-output `SoundProfileStore` and playback `Session` persist atomically on disk.
pub struct BridgeSession {
    session_generation: u64,
    data_dir: PathBuf,
    local_media_dir: Option<PathBuf>,
    actor: Mutex<Option<PlaybackActor>>,
    shutdown_lock: Mutex<()>,
    handle: PlaybackHandle,
    decoded_frames: Arc<AtomicU64>,
    sound_store: Mutex<SoundProfileStore>,
    usual_sound: Mutex<SoundProfile>,
    lyrics_prefs: Mutex<LyricsPreferences>,
    active_lyrics: Mutex<Option<(String, LyricsSource)>>,
}

impl BridgeSession {
    /// Opens a real headless bridge session backed by `AtomicStore` and `LocalAudioOutput`.
    pub fn open_local(
        session_generation: u64,
        data_dir: impl AsRef<Path>,
        local_media_dir: Option<PathBuf>,
        decode_chunk_pace_ms: Option<u32>,
    ) -> Result<Self, BridgeError> {
        let canonical_data_dir = prepare_regular_dir(data_dir.as_ref(), true)?;
        let canonical_media_dir = match local_media_dir {
            Some(dir) => Some(prepare_regular_dir(&dir, false)?),
            None => None,
        };

        let session_path = canonical_data_dir.join(SESSION_FILE_NAME);
        let store = AtomicStore::open(&session_path)?;
        let sound_store = SoundProfileStore::load_from_dir(&canonical_data_dir)?;

        let decoded_frames = Arc::new(AtomicU64::new(0));
        let pace_ms = decode_chunk_pace_ms
            .unwrap_or(DEFAULT_DECODE_PACE_MS)
            .clamp(MIN_DECODE_PACE_MS, MAX_DECODE_PACE_MS);
        let resolver = SafeDirectoryWavResolver::new(canonical_media_dir.clone());
        let sink = CountingPcmSink::new(Arc::clone(&decoded_frames));
        let audio =
            LocalAudioOutput::spawn(resolver, sink, Duration::from_millis(u64::from(pace_ms)))?;
        let binder = audio.callback_binder();

        let actor = PlaybackActor::try_spawn(SystemClock::new(), audio, store)?;
        let handle = actor.handle();
        let cb_handle = handle.clone();
        binder.bind(Arc::new(move |cb| cb_handle.post_callback(cb)));

        let session = Self {
            session_generation,
            data_dir: canonical_data_dir,
            local_media_dir: canonical_media_dir,
            actor: Mutex::new(Some(actor)),
            shutdown_lock: Mutex::new(()),
            handle,
            decoded_frames,
            sound_store: Mutex::new(sound_store),
            usual_sound: Mutex::new(SoundProfile::default()),
            lyrics_prefs: Mutex::new(LyricsPreferences::default()),
            active_lyrics: Mutex::new(None),
        };

        // Pass cmd_id = 0 (non-deduplicated) so caller cmd_id = 1 is never poisoned!
        let ack = session.send_command(0, CommandSource::System, None, Command::Initialize)?;
        match ack {
            CommandAck::Accepted { .. } | CommandAck::Duplicate { .. } => Ok(session),
            CommandAck::Rejected { reason, .. } => {
                let _ = session.shutdown();
                Err(BridgeError::from(reason))
            }
        }
    }

    /// Opens a session with caller-injected `AudioOutput` and `SessionPersistence` (for tests
    /// or future platform-native audio engines).
    pub fn open_with_ports<A, S>(
        session_generation: u64,
        data_dir: impl AsRef<Path>,
        audio: A,
        store: S,
    ) -> Result<Self, BridgeError>
    where
        A: AudioOutput,
        S: SessionPersistence,
    {
        let canonical_data_dir = prepare_regular_dir(data_dir.as_ref(), true)?;
        let sound_store = SoundProfileStore::load_from_dir(&canonical_data_dir)?;
        let actor = PlaybackActor::try_spawn(SystemClock::new(), audio, store)?;
        let handle = actor.handle();
        let session = Self {
            session_generation,
            data_dir: canonical_data_dir,
            local_media_dir: None,
            actor: Mutex::new(Some(actor)),
            shutdown_lock: Mutex::new(()),
            handle,
            decoded_frames: Arc::new(AtomicU64::new(0)),
            sound_store: Mutex::new(sound_store),
            usual_sound: Mutex::new(SoundProfile::default()),
            lyrics_prefs: Mutex::new(LyricsPreferences::default()),
            active_lyrics: Mutex::new(None),
        };
        let ack = session.send_command(0, CommandSource::System, None, Command::Initialize)?;
        match ack {
            CommandAck::Accepted { .. } | CommandAck::Duplicate { .. } => Ok(session),
            CommandAck::Rejected { reason, .. } => {
                let _ = session.shutdown();
                Err(BridgeError::from(reason))
            }
        }
    }

    pub fn session_generation(&self) -> u64 {
        self.session_generation
    }

    pub fn data_dir(&self) -> &Path {
        &self.data_dir
    }

    pub fn local_media_dir(&self) -> Option<&Path> {
        self.local_media_dir.as_deref()
    }

    pub fn observed_pcm_frames(&self) -> u64 {
        self.decoded_frames.load(Ordering::Relaxed)
    }

    fn ensure_open(&self) -> Result<(), BridgeError> {
        if self.handle.is_closed() {
            Err(BridgeError::new(
                BridgeErrorCode::SessionClosed,
                true,
                "bridge session is closed",
            ))
        } else {
            Ok(())
        }
    }

    /// Sends a command to the single playback owner.
    /// `cmd_id == 0` disables idempotency deduplication; non-zero `cmd_id` is deduplicated by core.
    pub fn send_command(
        &self,
        cmd_id: u64,
        source: CommandSource,
        expected_revision: Option<u64>,
        command: Command,
    ) -> Result<CommandAck, BridgeError> {
        let mut env = CommandEnvelope::new(cmd_id, command).with_source(source);
        if let Some(rev) = expected_revision {
            env = env.with_expected_revision(rev);
        }
        self.handle.send(env).map_err(BridgeError::from)
    }

    pub fn snapshot(&self) -> Result<(PlaybackSnapshot, QueueSnapshot), BridgeError> {
        self.handle.snapshots().map_err(BridgeError::from)
    }

    pub fn subscribe(&self, capacity: usize) -> Result<BridgeEventStream, BridgeError> {
        let bounded = capacity.clamp(4, 512);
        self.handle
            .subscribe_with_capacity(bounded)
            .map(BridgeEventStream::new)
            .map_err(BridgeError::from)
    }

    pub fn session_info(&self, already_initialized: bool) -> Result<SessionInfoDto, BridgeError> {
        let (playback, queue) = self.snapshot()?;
        Ok(SessionInfoDto {
            api_version: BRIDGE_API_VERSION,
            session_generation: self.session_generation,
            already_initialized,
            playback: PlaybackSnapshotDto::from(&playback),
            queue: QueueSnapshotDto::from(&queue),
        })
    }

    /// Serialized, idempotent, thread-joining shutdown: persists dirty session state, stops audio,
    /// closes streams, and ensures concurrent callers wait until worker teardown finishes.
    pub fn shutdown(&self) -> Result<(), BridgeError> {
        let _guard = self.shutdown_lock.lock().unwrap_or_else(|e| e.into_inner());
        let actor_opt = self.actor.lock().unwrap_or_else(|e| e.into_inner()).take();
        if let Some(actor) = actor_opt {
            actor.shutdown().map_err(BridgeError::from)
        } else {
            Ok(())
        }
    }

    // --- Sound Profile operations (synchronized with active playback track) ---

    fn sync_sound_store_with_active_track(
        &self,
        store: &mut SoundProfileStore,
        usual: &SoundProfile,
    ) -> Result<(), BridgeError> {
        let (playback, _) = self.snapshot()?;
        let route = store.current_route().clone();
        match playback.current_track.as_ref() {
            Some(track) => {
                let _ = store.enter_track_on_route(&route, &track.id, usual, false);
            }
            None => {
                let _ = store.leave_track(usual);
            }
        }
        Ok(())
    }

    pub fn effective_sound_profile(
        &self,
        route: &OutputRouteKey,
        track_id: Option<&str>,
        in_jam: bool,
    ) -> Result<SoundProfile, BridgeError> {
        self.ensure_open()?;
        let usual = self.usual_sound.lock().unwrap_or_else(|e| e.into_inner());
        let store = self.sound_store.lock().unwrap_or_else(|e| e.into_inner());
        Ok(store.resolve(&usual, route, track_id, in_jam))
    }

    pub fn set_usual_sound(&self, profile: SoundProfile) -> Result<SoundProfile, BridgeError> {
        self.ensure_open()?;
        let bounded = profile.bounded();
        let mut usual = self.usual_sound.lock().unwrap_or_else(|e| e.into_inner());
        *usual = bounded.clone();
        Ok(bounded)
    }

    pub fn switch_output_route(&self, route: &OutputRouteKey) -> Result<SoundProfile, BridgeError> {
        self.ensure_open()?;
        let usual = self.usual_sound.lock().unwrap_or_else(|e| e.into_inner());
        let mut store = self.sound_store.lock().unwrap_or_else(|e| e.into_inner());
        self.sync_sound_store_with_active_track(&mut store, &usual)?;
        Ok(store.switch_route(route, &usual))
    }

    pub fn remember_track_sound(
        &self,
        track_id: &str,
        profile: &SoundProfile,
    ) -> Result<(), BridgeError> {
        self.ensure_open()?;
        let usual = self.usual_sound.lock().unwrap_or_else(|e| e.into_inner());
        let mut store = self.sound_store.lock().unwrap_or_else(|e| e.into_inner());
        self.sync_sound_store_with_active_track(&mut store, &usual)?;
        store
            .remember_track(&self.data_dir, track_id, profile)
            .map_err(BridgeError::from)
    }

    pub fn forget_track_sound(
        &self,
        track_id: &str,
        live: &SoundProfile,
    ) -> Result<SoundProfile, BridgeError> {
        self.ensure_open()?;
        let usual = self.usual_sound.lock().unwrap_or_else(|e| e.into_inner());
        let mut store = self.sound_store.lock().unwrap_or_else(|e| e.into_inner());
        self.sync_sound_store_with_active_track(&mut store, &usual)?;
        store
            .forget_track(&self.data_dir, track_id, live)
            .map_err(BridgeError::from)
    }

    pub fn remember_output_sound(
        &self,
        route: &OutputRouteKey,
        profile: &SoundProfile,
    ) -> Result<(), BridgeError> {
        self.ensure_open()?;
        let mut store = self.sound_store.lock().unwrap_or_else(|e| e.into_inner());
        store
            .remember_output(&self.data_dir, route, profile)
            .map_err(BridgeError::from)
    }

    pub fn forget_output_sound(&self, route: &OutputRouteKey) -> Result<bool, BridgeError> {
        self.ensure_open()?;
        let mut store = self.sound_store.lock().unwrap_or_else(|e| e.into_inner());
        store
            .forget_output(&self.data_dir, route)
            .map_err(BridgeError::from)
    }

    // --- Lyrics Preferences operations ---

    pub fn lyrics_offset_ms(&self, track_id: &str, provider_key: &str) -> Result<i64, BridgeError> {
        self.ensure_open()?;
        let provider = LyricsProvider::from_pin_key(provider_key)
            .ok_or_else(|| BridgeError::invalid_argument("unknown lyrics provider key"))?;
        let prefs = self.lyrics_prefs.lock().unwrap_or_else(|e| e.into_inner());
        Ok(prefs.song_offset_ms(track_id, provider))
    }

    pub fn set_lyrics_offset_ms(
        &self,
        track_id: &str,
        provider_key: &str,
        offset_ms: i64,
    ) -> Result<(), BridgeError> {
        self.ensure_open()?;
        let provider = LyricsProvider::from_pin_key(provider_key)
            .ok_or_else(|| BridgeError::invalid_argument("unknown lyrics provider key"))?;
        let mut prefs = self.lyrics_prefs.lock().unwrap_or_else(|e| e.into_inner());
        prefs.set_song_offset_ms(track_id, provider, offset_ms);
        Ok(())
    }

    pub fn with_lyrics_prefs<R>(
        &self,
        f: impl FnOnce(&LyricsPreferences) -> R,
    ) -> Result<R, BridgeError> {
        self.ensure_open()?;
        let prefs = self.lyrics_prefs.lock().unwrap_or_else(|e| e.into_inner());
        Ok(f(&prefs))
    }

    /// Upstream `#1500`: caches or clears the active track's lyrics source so
    /// remote/bridge clients can query a live now-playing lyrics snapshot.
    pub fn set_active_lyrics(
        &self,
        track_id: String,
        source: Option<LyricsSource>,
    ) -> Result<(), BridgeError> {
        self.ensure_open()?;
        let mut slot = self.active_lyrics.lock().unwrap_or_else(|e| e.into_inner());
        *slot = source.map(|src| (track_id, src));
        Ok(())
    }

    /// Returns the cached lyrics source when it matches `track_id`.
    pub fn active_lyrics_for(&self, track_id: &str) -> Result<Option<LyricsSource>, BridgeError> {
        self.ensure_open()?;
        let slot = self.active_lyrics.lock().unwrap_or_else(|e| e.into_inner());
        Ok(slot
            .as_ref()
            .filter(|(id, _)| id == track_id)
            .map(|(_, src)| src.clone()))
    }
}

// ---------------------------------------------------------------------------
// Replaceable Process Slot for FRB Top-Level Entrypoints (NEVER OnceLock)
// ---------------------------------------------------------------------------

struct GlobalSlot {
    generation: u64,
    active: Option<Arc<BridgeSession>>,
}

/// Serializes `init_global_session` and `shutdown_global_session` end-to-end so two playback
/// owners can never overlap during shutdown/reopen, while keeping `GLOBAL_SLOT` lock-free of RPCs.
static LIFECYCLE_LOCK: Mutex<()> = Mutex::new(());

static GLOBAL_SLOT: Mutex<GlobalSlot> = Mutex::new(GlobalSlot {
    generation: 0,
    active: None,
});

/// Initializes (or idempotently returns if already active for the exact same canonical `data_dir`
/// and `local_media_dir`) the replaceable single-owner bridge session.
pub fn init_global_session(
    data_dir: impl AsRef<Path>,
    local_media_dir: Option<PathBuf>,
    decode_chunk_pace_ms: Option<u32>,
) -> Result<SessionInfoDto, BridgeError> {
    // Validate and canonicalize paths up front (before checking slot) so empty/invalid paths
    // always return InvalidArgument / StorageError rather than AlreadyInitialized.
    let canonical_data_dir = prepare_regular_dir(data_dir.as_ref(), true)?;
    let canonical_media_dir = match local_media_dir {
        Some(dir) => Some(prepare_regular_dir(&dir, false)?),
        None => None,
    };

    let _lifecycle = LIFECYCLE_LOCK.lock().unwrap_or_else(|e| e.into_inner());

    // Clone existing Arc under short lock, then perform snapshot RPC outside GLOBAL_SLOT.
    let existing = {
        let slot = GLOBAL_SLOT.lock().unwrap_or_else(|e| e.into_inner());
        slot.active.clone()
    };
    if let Some(existing) = existing {
        if existing.data_dir() == canonical_data_dir
            && existing.local_media_dir() == canonical_media_dir.as_deref()
        {
            return existing.session_info(true);
        }
        return Err(BridgeError::already_initialized());
    }

    let next_gen = {
        let slot = GLOBAL_SLOT.lock().unwrap_or_else(|e| e.into_inner());
        slot.generation + 1
    };
    let session = Arc::new(BridgeSession::open_local(
        next_gen,
        &canonical_data_dir,
        canonical_media_dir,
        decode_chunk_pace_ms,
    )?);
    let info = session.session_info(false)?;
    {
        let mut slot = GLOBAL_SLOT.lock().unwrap_or_else(|e| e.into_inner());
        slot.generation = next_gen;
        slot.active = Some(session);
    }
    Ok(info)
}

/// Returns the active global bridge session, or `NotInitialized` if closed/uninitialized.
pub fn active_global_session() -> Result<Arc<BridgeSession>, BridgeError> {
    let slot = GLOBAL_SLOT.lock().unwrap_or_else(|e| e.into_inner());
    slot.active
        .as_ref()
        .cloned()
        .ok_or_else(BridgeError::not_initialized)
}

/// Idempotently shuts down and releases the active global bridge session, joining all workers
/// under `LIFECYCLE_LOCK` so a concurrent `init_global_session()` never overlaps teardown.
pub fn shutdown_global_session() -> Result<bool, BridgeError> {
    let _lifecycle = LIFECYCLE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let session = {
        let mut slot = GLOBAL_SLOT.lock().unwrap_or_else(|e| e.into_inner());
        slot.active.take()
    };
    if let Some(session) = session {
        session.shutdown()?;
        Ok(true)
    } else {
        Ok(false)
    }
}
