//! Language-neutral playback types, commands, snapshots, events, and injected ports.

use std::time::{Instant, SystemTime, UNIX_EPOCH};

use crate::model::Track;
use crate::queue::{QueueList, Repeat};
use crate::session::Session;
use crate::storage::{CommitOutcome, StorageError};

use super::ab_loop::AbLoop;

#[cfg(feature = "mobile-queue")]
use crate::queue::MobileShuffle;

/// Monotonic + wall-clock time source injected into the core owner.
pub trait Clock: Send + 'static {
    /// Monotonic milliseconds for position interpolation, seek timeouts, and event stamping.
    fn now_monotonic_ms(&self) -> u64;
    /// Wall-clock Unix seconds for session `listened_at` timestamps.
    fn now_unix_secs(&self) -> u64;
}

/// Default OS-backed clock.
pub struct SystemClock {
    origin: Instant,
}

impl Default for SystemClock {
    fn default() -> Self {
        Self::new()
    }
}

impl SystemClock {
    pub fn new() -> Self {
        Self {
            origin: Instant::now(),
        }
    }
}

impl Clock for SystemClock {
    fn now_monotonic_ms(&self) -> u64 {
        self.origin.elapsed().as_millis() as u64
    }

    fn now_unix_secs(&self) -> u64 {
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |d| d.as_secs())
    }
}

/// Metadata returned when an audio output accepts a start request.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct AudioStartInfo {
    pub duration_ms: Option<u64>,
}

/// Typed, privacy-safe playback errors (never carry credentials, URLs, or local paths).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PlaybackError {
    AudioDeviceUnavailable,
    DecodeFailed,
    SeekUnsupported,
    VariantUnavailable,
    Storage(StorageError),
    OwnerClosed,
    QueueFull,
    SpawnFailed,
}

/// Injected audio backend controlled exclusively by the playback owner.
pub trait AudioOutput: Send + 'static {
    fn start(
        &mut self,
        generation: u64,
        track: &Track,
        variant: MediaVariant,
        at_ms: u64,
        rate: f32,
    ) -> Result<AudioStartInfo, PlaybackError>;

    fn pause(&mut self, generation: u64) -> Result<(), PlaybackError>;
    fn resume(&mut self, generation: u64) -> Result<(), PlaybackError>;
    fn seek(&mut self, generation: u64, seek_token: u64, at_ms: u64) -> Result<(), PlaybackError>;
    /// Stop the previously started generation `generation` (and any older active stream).
    fn stop(&mut self, generation: u64);
    fn set_volume(&mut self, volume: f32);
    fn set_rate(&mut self, rate: f32);
    /// Idempotent teardown: stop playback, release hardware/workers, and join internal threads.
    fn shutdown(&mut self);
}

/// Injected single-writer session store (implemented by `AtomicStore` and test doubles).
pub trait SessionPersistence: Send + 'static {
    fn load_session(&self) -> Result<Option<Session>, StorageError>;
    fn save_session(&mut self, session: &Session) -> Result<CommitOutcome, StorageError>;
}

/// Active sleep timer mode owned by the playback engine (never depends on UI repaints).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum SleepTimer {
    #[default]
    Off,
    /// Pause when `Clock::now_monotonic_ms()` reaches or passes this timestamp.
    AtMonotonicMs(u64),
    /// Park paused at 0ms when the current track finishes.
    EndOfTrack,
}

/// Active media presentation mode under one playback owner and audio clock.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum MediaVariant {
    #[default]
    Music,
    Video,
}

/// Owner lifecycle state. Home/lock/UI-detach never transition to `Closing`.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum OwnerLifecycle {
    #[default]
    Created,
    Active,
    Closing,
    Closed,
}

/// Canonical playback transport state.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum PlaybackState {
    #[default]
    Idle,
    Buffering,
    Playing,
    Paused,
    Ended,
    Error,
}

/// Origin of a command for auditability and lifecycle policy.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum CommandSource {
    #[default]
    Ui,
    MediaSession,
    ControlCenter,
    Headset,
    Notification,
    Remote,
    System,
}

/// Commands accepted by the single playback owner.
#[derive(Clone, Debug)]
pub enum Command {
    Initialize,
    RestoreSession,
    PlayTracks {
        tracks: Vec<Track>,
        start_index: usize,
        list: Option<QueueList>,
    },
    /// Start a paginated playlist whose subsequent pages arrive via `AppendFillPage`.
    /// When `shuffled` is true, all arriving pages mix into the upcoming queue.
    PlayTracksFilling {
        tracks: Vec<Track>,
        start_index: usize,
        list: Option<QueueList>,
        fill_id: String,
        load_id: u64,
        shuffled: bool,
    },
    /// Deliver the next page of tracks for an active `PlayTracksFilling` load.
    AppendFillPage {
        fill_id: String,
        load_id: u64,
        tracks: Vec<Track>,
        more: bool,
    },
    /// Request radio from `seed`. When `keep_current` is true and `seed` is already the
    /// current song, playback continues uninterrupted without bumping audio generation.
    StartRadio {
        ask_id: u64,
        seed: Track,
        keep_current: bool,
    },
    /// Deliver radio suggestions for an in-flight `StartRadio` request.
    ApplyRadio {
        ask_id: u64,
        seed: String,
        tracks: Vec<Track>,
    },
    /// Notify that an in-flight `StartRadio` request failed or was cancelled.
    FailRadio {
        ask_id: u64,
    },
    Play,
    Pause,
    TogglePlayPause,
    Seek {
        position_ms: u64,
    },
    Next,
    Previous,
    JumpToIndex {
        index: usize,
    },
    QueueNext {
        track: Track,
    },
    AddToQueue {
        track: Track,
    },
    MoveTrack {
        from: usize,
        gap: usize,
    },
    RemoveTrack {
        index: usize,
    },
    SetRepeat {
        repeat: Repeat,
    },
    ToggleShuffle,
    #[cfg(feature = "mobile-queue")]
    SetMobileShuffle {
        mode: MobileShuffle,
        seed: u64,
    },
    SetVolume {
        volume: f32,
    },
    SetRate {
        rate: f32,
    },
    /// Set crossfade overlap in milliseconds (`0..=15_000`), used for A-B loop end clamping.
    SetCrossfadeMs {
        crossfade_ms: u64,
    },
    /// Set A-B loop start (in ms) on the currently heard track and seek to it.
    SetAbLoopStart {
        position_ms: u64,
    },
    /// Set A-B loop end (in ms) on the currently heard track (clamped for crossfade/rate).
    SetAbLoopEnd {
        position_ms: u64,
    },
    /// Clear any active A-B loop on the current track.
    ClearAbLoop,
    /// Configure or cancel the sleep timer.
    SetSleepTimer {
        timer: SleepTimer,
    },
    /// Evaluate monotonic timers (e.g., `SleepTimer::AtMonotonicMs`) independently of audio ticks.
    Tick,
    /// Switch between Music and an authorized, verified Video variant for the current track.
    SetMediaVariant {
        variant: MediaVariant,
        /// Optional verified alternate track (e.g., matched song or MV) and timestamp offset.
        alternate_track: Option<Track>,
        offset_ms: i64,
    },
    /// Persist the current session explicitly (e.g., periodic checkpoint or foreground pause).
    SaveSession,
    /// Platform lifecycle / audio route / OS dismissal notification.
    Lifecycle(AppLifecycleEvent),
    /// Asynchronous feedback from the audio backend or artwork/media resolver.
    Callback(AudioCallback),
}

/// Platform lifecycle events delivered by Android/iOS/Flutter host adapters.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AppLifecycleEvent {
    Foreground,
    Background,
    LockScreen,
    UiAttached,
    UiDetached,
    AudioInterruptionBegan,
    AudioInterruptionEnded {
        should_resume: bool,
    },
    RouteDisconnected,
    /// True Android Recents task swipe: stop audio, block stale resume, persist closed state.
    AndroidRecentsSwiped,
}

/// Asynchronous callbacks fenced by `generation` or `track_epoch`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AudioCallback {
    Started {
        generation: u64,
        duration_ms: Option<u64>,
        position_ms: u64,
    },
    Position {
        generation: u64,
        position_ms: u64,
        duration_ms: Option<u64>,
    },
    SeekFinished {
        generation: u64,
        seek_token: u64,
        position_ms: u64,
    },
    Ended {
        generation: u64,
    },
    Failed {
        generation: u64,
        error: PlaybackError,
    },
    ArtworkResolved {
        track_epoch: u64,
        artwork_revision: u64,
        artwork_ref: String,
    },
}

/// Command wrapper carrying idempotency key and optional optimistic-concurrency precondition.
#[derive(Clone, Debug)]
pub struct CommandEnvelope {
    pub cmd_id: u64,
    pub source: CommandSource,
    pub expected_revision: Option<u64>,
    pub command: Command,
}

impl CommandEnvelope {
    pub fn new(cmd_id: u64, command: Command) -> Self {
        Self {
            cmd_id,
            source: CommandSource::Ui,
            expected_revision: None,
            command,
        }
    }

    pub fn with_source(mut self, source: CommandSource) -> Self {
        self.source = source;
        self
    }

    pub fn with_expected_revision(mut self, revision: u64) -> Self {
        self.expected_revision = Some(revision);
        self
    }
}

/// Why a command was rejected by the owner.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RejectReason {
    OwnerClosing,
    OwnerClosed,
    NotInitialized,
    StaleRevision { current: u64 },
    EmptyQueue,
    InvalidIndex,
    VariantUnavailable,
    InvalidArgument,
    AudioFailed(PlaybackError),
    StorageFailed(StorageError),
}

/// Synchronous acknowledgment of command processing (distinct from asynchronous completion).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CommandAck {
    Accepted { revision: u64, generation: u64 },
    Duplicate { revision: u64 },
    Rejected { reason: RejectReason, revision: u64 },
}

/// Canonical playback state published on attach and after durable state transitions.
#[derive(Clone, Debug, PartialEq)]
pub struct PlaybackSnapshot {
    pub revision: u64,
    pub lifecycle: OwnerLifecycle,
    pub generation: u64,
    pub track_epoch: u64,
    pub state: PlaybackState,
    pub current_index: Option<usize>,
    pub current_track: Option<Track>,
    pub playing_as: Option<Track>,
    pub variant: MediaVariant,
    pub position_ms: u64,
    pub duration_ms: u64,
    pub observed_monotonic_ms: u64,
    pub rate: f32,
    pub volume: f32,
    pub repeat: Repeat,
    pub shuffled: bool,
    pub ab_loop: Option<AbLoop>,
    pub sleep_timer: SleepTimer,
    pub artwork_revision: u64,
    pub artwork_ref: Option<String>,
    pub ui_attached: bool,
    pub last_error: Option<PlaybackError>,
}

/// Compact queue entry view (keeps occurrence index + track identity).
#[derive(Clone, Debug, PartialEq)]
pub struct QueueItemView {
    pub index: usize,
    pub track_id: String,
    pub title: String,
    pub jam_occurrence_id: Option<String>,
}

/// Canonical queue snapshot published on attach and on queue mutations.
#[derive(Clone, Debug, PartialEq)]
pub struct QueueSnapshot {
    pub revision: u64,
    pub current_index: Option<usize>,
    pub repeat: Repeat,
    pub shuffled: bool,
    pub items: Vec<QueueItemView>,
}

/// Events pushed from the single owner to subscribers (Flutter / native media controls).
#[derive(Clone, Debug, PartialEq)]
pub enum CoreEvent {
    Playback(PlaybackSnapshot),
    Queue(QueueSnapshot),
    Progress {
        revision: u64,
        generation: u64,
        position_ms: u64,
        duration_ms: u64,
        observed_monotonic_ms: u64,
    },
    /// Emitted when a slow subscriber missed events; caller must re-read full snapshots.
    ResyncRequired {
        revision: u64,
    },
    ShutdownComplete {
        revision: u64,
    },
}
