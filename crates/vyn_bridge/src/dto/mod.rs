//! Flat, language-neutral, FFI-safe DTOs mapped cleanly to Dart by Flutter Rust Bridge v2.

use serde::{Deserialize, Serialize};
use vyn_core::lyrics::{
    ActiveCursor, LyricsLine, LyricsPreferences, LyricsProvider, LyricsSet, LyricsSource,
    LyricsWord, SyncKind,
};
use vyn_core::model::{Link, Thumb, Track};
use vyn_core::playback::{
    AbLoop, AppLifecycleEvent, CommandAck, CommandSource, CoreEvent, MediaVariant, OwnerLifecycle,
    PlaybackSnapshot, PlaybackState, QueueItemView, QueueSnapshot, RejectReason, SleepTimer,
};
use vyn_core::playlist_io::{ImportReport, PortablePlaylist, PortableTrack};
use vyn_core::queue::{MobileShuffle, Repeat};
use vyn_core::sound_profile::{
    CrossfeedPreset, NormalizationConfig, OutputRouteKey, RoomPreset, SoundProfile, StereoProfile,
    VibePreset,
};

/// API contract version negotiated between Flutter and Rust bridge.
pub const BRIDGE_API_VERSION: u32 = 1;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct BridgeInitConfigDto {
    /// App-private writable directory for session & sound profile stores.
    pub data_dir: String,
    /// Optional app-private directory containing authorized local `.wav` audio files.
    pub local_media_dir: Option<String>,
    /// Decode pacing in milliseconds per 512-frame chunk (clamped `1..=50`, default `5`).
    pub decode_chunk_pace_ms: Option<u32>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SessionInfoDto {
    pub api_version: u32,
    pub session_generation: u64,
    pub already_initialized: bool,
    pub playback: PlaybackSnapshotDto,
    pub queue: QueueSnapshotDto,
}

/// Secret-free account session view for the FRB boundary (never carries cookies).
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct AccountStatusDto {
    pub signed_in: bool,
    pub display_name: Option<String>,
    pub handle: Option<String>,
    pub account_id: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct LinkDto {
    pub name: String,
    pub id: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ThumbDto {
    pub url: String,
    pub width: u32,
    pub height: u32,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct TrackDto {
    pub id: String,
    pub title: String,
    pub artists: Vec<LinkDto>,
    pub album: Option<LinkDto>,
    pub duration_seconds: Option<u32>,
    pub thumbs: Vec<ThumbDto>,
    pub track_nr: Option<u16>,
    pub plays: Option<u64>,
    pub music_video: bool,
    pub video: bool,
    pub explicit: bool,
    pub stands_for: Option<String>,
}

impl From<&Track> for TrackDto {
    fn from(t: &Track) -> Self {
        Self {
            id: t.id.clone(),
            title: t.title.clone(),
            artists: t
                .artists
                .iter()
                .map(|a| LinkDto {
                    name: a.name.clone(),
                    id: a.id.clone(),
                })
                .collect(),
            album: t.album.as_ref().map(|a| LinkDto {
                name: a.name.clone(),
                id: a.id.clone(),
            }),
            duration_seconds: t.duration,
            thumbs: t
                .thumbs
                .iter()
                .map(|th| ThumbDto {
                    url: th.url.clone(),
                    width: th.width,
                    height: th.height,
                })
                .collect(),
            track_nr: t.track_nr,
            plays: t.plays,
            music_video: t.music_video,
            video: t.video,
            explicit: t.explicit,
            stands_for: t.stands_for.clone(),
        }
    }
}

impl From<TrackDto> for Track {
    fn from(dto: TrackDto) -> Self {
        Self {
            id: dto.id,
            title: dto.title,
            artists: dto
                .artists
                .into_iter()
                .map(|a| Link {
                    name: a.name,
                    id: a.id,
                })
                .collect(),
            album: dto.album.map(|a| Link {
                name: a.name,
                id: a.id,
            }),
            duration: dto.duration_seconds,
            thumbs: dto
                .thumbs
                .into_iter()
                .map(|th| Thumb {
                    url: th.url,
                    width: th.width,
                    height: th.height,
                })
                .collect(),
            track_nr: dto.track_nr,
            plays: dto.plays,
            music_video: dto.music_video,
            video: dto.video,
            explicit: dto.explicit,
            stands_for: dto.stands_for,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum RepeatModeDto {
    Off,
    All,
    One,
}

impl From<Repeat> for RepeatModeDto {
    fn from(r: Repeat) -> Self {
        match r {
            Repeat::Off => Self::Off,
            Repeat::All => Self::All,
            Repeat::One => Self::One,
        }
    }
}

impl From<RepeatModeDto> for Repeat {
    fn from(r: RepeatModeDto) -> Self {
        match r {
            RepeatModeDto::Off => Self::Off,
            RepeatModeDto::All => Self::All,
            RepeatModeDto::One => Self::One,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum MobileShuffleDto {
    Off,
    Random,
    Balanced,
}

impl From<MobileShuffleDto> for MobileShuffle {
    fn from(m: MobileShuffleDto) -> Self {
        match m {
            MobileShuffleDto::Off => Self::Off,
            MobileShuffleDto::Random => Self::Random,
            MobileShuffleDto::Balanced => Self::Balanced,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum MediaVariantDto {
    Music,
    Video,
}

impl From<MediaVariant> for MediaVariantDto {
    fn from(v: MediaVariant) -> Self {
        match v {
            MediaVariant::Music => Self::Music,
            MediaVariant::Video => Self::Video,
        }
    }
}

impl From<MediaVariantDto> for MediaVariant {
    fn from(v: MediaVariantDto) -> Self {
        match v {
            MediaVariantDto::Music => Self::Music,
            MediaVariantDto::Video => Self::Video,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum OwnerLifecycleDto {
    Created,
    Active,
    Closing,
    Closed,
}

impl From<OwnerLifecycle> for OwnerLifecycleDto {
    fn from(l: OwnerLifecycle) -> Self {
        match l {
            OwnerLifecycle::Created => Self::Created,
            OwnerLifecycle::Active => Self::Active,
            OwnerLifecycle::Closing => Self::Closing,
            OwnerLifecycle::Closed => Self::Closed,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum PlaybackStateDto {
    Idle,
    Buffering,
    Playing,
    Paused,
    Ended,
    Error,
}

impl From<PlaybackState> for PlaybackStateDto {
    fn from(s: PlaybackState) -> Self {
        match s {
            PlaybackState::Idle => Self::Idle,
            PlaybackState::Buffering => Self::Buffering,
            PlaybackState::Playing => Self::Playing,
            PlaybackState::Paused => Self::Paused,
            PlaybackState::Ended => Self::Ended,
            PlaybackState::Error => Self::Error,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum CommandSourceDto {
    Ui,
    MediaSession,
    ControlCenter,
    Headset,
    Notification,
    Remote,
    System,
}

impl From<CommandSourceDto> for CommandSource {
    fn from(s: CommandSourceDto) -> Self {
        match s {
            CommandSourceDto::Ui => Self::Ui,
            CommandSourceDto::MediaSession => Self::MediaSession,
            CommandSourceDto::ControlCenter => Self::ControlCenter,
            CommandSourceDto::Headset => Self::Headset,
            CommandSourceDto::Notification => Self::Notification,
            CommandSourceDto::Remote => Self::Remote,
            CommandSourceDto::System => Self::System,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum LifecycleEventDto {
    Foreground,
    Background,
    LockScreen,
    UiAttached,
    UiDetached,
    AudioInterruptionBegan,
    AudioInterruptionEnded { should_resume: bool },
    RouteDisconnected,
    AndroidRecentsSwiped,
}

impl From<LifecycleEventDto> for AppLifecycleEvent {
    fn from(e: LifecycleEventDto) -> Self {
        match e {
            LifecycleEventDto::Foreground => Self::Foreground,
            LifecycleEventDto::Background => Self::Background,
            LifecycleEventDto::LockScreen => Self::LockScreen,
            LifecycleEventDto::UiAttached => Self::UiAttached,
            LifecycleEventDto::UiDetached => Self::UiDetached,
            LifecycleEventDto::AudioInterruptionBegan => Self::AudioInterruptionBegan,
            LifecycleEventDto::AudioInterruptionEnded { should_resume } => {
                Self::AudioInterruptionEnded { should_resume }
            }
            LifecycleEventDto::RouteDisconnected => Self::RouteDisconnected,
            LifecycleEventDto::AndroidRecentsSwiped => Self::AndroidRecentsSwiped,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct AbLoopDto {
    pub start_ms: u64,
    pub end_ms: Option<u64>,
}

impl From<&AbLoop> for AbLoopDto {
    fn from(ab: &AbLoop) -> Self {
        Self {
            start_ms: ab.start_ms,
            end_ms: ab.end_ms,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum SleepTimerDto {
    Off,
    AtMonotonicMs { deadline_ms: u64 },
    EndOfTrack,
}

impl From<SleepTimer> for SleepTimerDto {
    fn from(t: SleepTimer) -> Self {
        match t {
            SleepTimer::Off => Self::Off,
            SleepTimer::AtMonotonicMs(deadline_ms) => Self::AtMonotonicMs { deadline_ms },
            SleepTimer::EndOfTrack => Self::EndOfTrack,
        }
    }
}

impl From<SleepTimerDto> for SleepTimer {
    fn from(t: SleepTimerDto) -> Self {
        match t {
            SleepTimerDto::Off => Self::Off,
            SleepTimerDto::AtMonotonicMs { deadline_ms } => Self::AtMonotonicMs(deadline_ms),
            SleepTimerDto::EndOfTrack => Self::EndOfTrack,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum CommandAckStatusDto {
    Accepted,
    Duplicate,
    Rejected,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CommandAckDto {
    pub status: CommandAckStatusDto,
    pub revision: u64,
    pub generation: Option<u64>,
    pub reject_reason: Option<String>,
}

impl From<CommandAck> for CommandAckDto {
    fn from(ack: CommandAck) -> Self {
        match ack {
            CommandAck::Accepted {
                revision,
                generation,
            } => Self {
                status: CommandAckStatusDto::Accepted,
                revision,
                generation: Some(generation),
                reject_reason: None,
            },
            CommandAck::Duplicate { revision } => Self {
                status: CommandAckStatusDto::Duplicate,
                revision,
                generation: None,
                reject_reason: None,
            },
            CommandAck::Rejected { reason, revision } => Self {
                status: CommandAckStatusDto::Rejected,
                revision,
                generation: None,
                reject_reason: Some(reject_reason_code(reason)),
            },
        }
    }
}

fn reject_reason_code(reason: RejectReason) -> String {
    match reason {
        RejectReason::OwnerClosing => "owner_closing".to_owned(),
        RejectReason::OwnerClosed => "owner_closed".to_owned(),
        RejectReason::NotInitialized => "not_initialized".to_owned(),
        RejectReason::StaleRevision { current } => format!("stale_revision:{current}"),
        RejectReason::EmptyQueue => "empty_queue".to_owned(),
        RejectReason::InvalidIndex => "invalid_index".to_owned(),
        RejectReason::VariantUnavailable => "variant_unavailable".to_owned(),
        RejectReason::InvalidArgument => "invalid_argument".to_owned(),
        RejectReason::AudioFailed(e) => format!("audio_failed:{e:?}"),
        RejectReason::StorageFailed(e) => format!("storage_failed:{e:?}"),
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct PlaybackSnapshotDto {
    pub revision: u64,
    pub lifecycle: OwnerLifecycleDto,
    pub generation: u64,
    pub track_epoch: u64,
    pub state: PlaybackStateDto,
    pub current_index: Option<u64>,
    pub current_track: Option<TrackDto>,
    pub playing_as: Option<TrackDto>,
    pub variant: MediaVariantDto,
    pub position_ms: u64,
    pub duration_ms: u64,
    pub observed_monotonic_ms: u64,
    pub rate: f32,
    pub volume: f32,
    pub repeat: RepeatModeDto,
    pub shuffled: bool,
    pub ab_loop: Option<AbLoopDto>,
    pub sleep_timer: SleepTimerDto,
    pub artwork_revision: u64,
    pub artwork_ref: Option<String>,
    pub ui_attached: bool,
    pub last_error: Option<String>,
}

impl From<&PlaybackSnapshot> for PlaybackSnapshotDto {
    fn from(s: &PlaybackSnapshot) -> Self {
        Self {
            revision: s.revision,
            lifecycle: s.lifecycle.into(),
            generation: s.generation,
            track_epoch: s.track_epoch,
            state: s.state.into(),
            current_index: s.current_index.map(|i| i as u64),
            current_track: s.current_track.as_ref().map(TrackDto::from),
            playing_as: s.playing_as.as_ref().map(TrackDto::from),
            variant: s.variant.into(),
            position_ms: s.position_ms,
            duration_ms: s.duration_ms,
            observed_monotonic_ms: s.observed_monotonic_ms,
            rate: s.rate,
            volume: s.volume,
            repeat: s.repeat.into(),
            shuffled: s.shuffled,
            ab_loop: s.ab_loop.as_ref().map(AbLoopDto::from),
            sleep_timer: s.sleep_timer.into(),
            artwork_revision: s.artwork_revision,
            artwork_ref: s.artwork_ref.clone(),
            ui_attached: s.ui_attached,
            last_error: s.last_error.map(|e| format!("{e:?}")),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct QueueItemDto {
    pub index: u64,
    pub track_id: String,
    pub title: String,
    pub jam_occurrence_id: Option<String>,
}

impl From<&QueueItemView> for QueueItemDto {
    fn from(item: &QueueItemView) -> Self {
        Self {
            index: item.index as u64,
            track_id: item.track_id.clone(),
            title: item.title.clone(),
            jam_occurrence_id: item.jam_occurrence_id.clone(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct QueueSnapshotDto {
    pub revision: u64,
    pub current_index: Option<u64>,
    pub repeat: RepeatModeDto,
    pub shuffled: bool,
    pub items: Vec<QueueItemDto>,
}

impl From<&QueueSnapshot> for QueueSnapshotDto {
    fn from(q: &QueueSnapshot) -> Self {
        Self {
            revision: q.revision,
            current_index: q.current_index.map(|i| i as u64),
            repeat: q.repeat.into(),
            shuffled: q.shuffled,
            items: q.items.iter().map(QueueItemDto::from).collect(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub enum CoreEventDto {
    Playback {
        snapshot: PlaybackSnapshotDto,
    },
    Queue {
        snapshot: QueueSnapshotDto,
    },
    Progress {
        revision: u64,
        generation: u64,
        position_ms: u64,
        duration_ms: u64,
        observed_monotonic_ms: u64,
    },
    ResyncRequired {
        revision: u64,
    },
    ShutdownComplete {
        revision: u64,
    },
}

impl From<CoreEvent> for CoreEventDto {
    fn from(ev: CoreEvent) -> Self {
        match ev {
            CoreEvent::Playback(s) => Self::Playback {
                snapshot: PlaybackSnapshotDto::from(&s),
            },
            CoreEvent::Queue(q) => Self::Queue {
                snapshot: QueueSnapshotDto::from(&q),
            },
            CoreEvent::Progress {
                revision,
                generation,
                position_ms,
                duration_ms,
                observed_monotonic_ms,
            } => Self::Progress {
                revision,
                generation,
                position_ms,
                duration_ms,
                observed_monotonic_ms,
            },
            CoreEvent::ResyncRequired { revision } => Self::ResyncRequired { revision },
            CoreEvent::ShutdownComplete { revision } => Self::ShutdownComplete { revision },
        }
    }
}

// ---------------------------------------------------------------------------
// Sound Profile DTOs
// ---------------------------------------------------------------------------

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum RoomPresetDto {
    Room,
    Hall,
    BigHall,
}

impl From<RoomPreset> for RoomPresetDto {
    fn from(r: RoomPreset) -> Self {
        match r {
            RoomPreset::Room => Self::Room,
            RoomPreset::Hall => Self::Hall,
            RoomPreset::BigHall => Self::BigHall,
        }
    }
}

impl From<RoomPresetDto> for RoomPreset {
    fn from(r: RoomPresetDto) -> Self {
        match r {
            RoomPresetDto::Room => Self::Room,
            RoomPresetDto::Hall => Self::Hall,
            RoomPresetDto::BigHall => Self::BigHall,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum CrossfeedPresetDto {
    Off,
    Light,
    Medium,
    Strong,
}

impl From<CrossfeedPreset> for CrossfeedPresetDto {
    fn from(c: CrossfeedPreset) -> Self {
        match c {
            CrossfeedPreset::Off => Self::Off,
            CrossfeedPreset::Light => Self::Light,
            CrossfeedPreset::Medium => Self::Medium,
            CrossfeedPreset::Strong => Self::Strong,
        }
    }
}

impl From<CrossfeedPresetDto> for CrossfeedPreset {
    fn from(c: CrossfeedPresetDto) -> Self {
        match c {
            CrossfeedPresetDto::Off => Self::Off,
            CrossfeedPresetDto::Light => Self::Light,
            CrossfeedPresetDto::Medium => Self::Medium,
            CrossfeedPresetDto::Strong => Self::Strong,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum VibePresetDto {
    Normal,
    Slowed,
    Daycore,
    Nightcore,
    SpedUp,
}

impl From<VibePresetDto> for VibePreset {
    fn from(v: VibePresetDto) -> Self {
        match v {
            VibePresetDto::Normal => Self::Normal,
            VibePresetDto::Slowed => Self::Slowed,
            VibePresetDto::Daycore => Self::Daycore,
            VibePresetDto::Nightcore => Self::Nightcore,
            VibePresetDto::SpedUp => Self::SpedUp,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum OutputRouteDto {
    Speaker,
    WiredHeadphones,
    Bluetooth { device_name: String },
    AirPlay,
    Cast,
    Other { label: String },
}

impl From<&OutputRouteKey> for OutputRouteDto {
    fn from(r: &OutputRouteKey) -> Self {
        match r {
            OutputRouteKey::Speaker => Self::Speaker,
            OutputRouteKey::WiredHeadphones => Self::WiredHeadphones,
            OutputRouteKey::Bluetooth(name) => Self::Bluetooth {
                device_name: name.clone(),
            },
            OutputRouteKey::AirPlay => Self::AirPlay,
            OutputRouteKey::Cast => Self::Cast,
            OutputRouteKey::Other(label) => Self::Other {
                label: label.clone(),
            },
        }
    }
}

impl From<OutputRouteDto> for OutputRouteKey {
    fn from(r: OutputRouteDto) -> Self {
        match r {
            OutputRouteDto::Speaker => Self::Speaker,
            OutputRouteDto::WiredHeadphones => Self::WiredHeadphones,
            OutputRouteDto::Bluetooth { device_name } => Self::Bluetooth(device_name),
            OutputRouteDto::AirPlay => Self::AirPlay,
            OutputRouteDto::Cast => Self::Cast,
            OutputRouteDto::Other { label } => Self::Other(label),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SoundProfileDto {
    pub eq_on: bool,
    pub eq_gains: Vec<f32>,
    pub eq_no_clip: bool,
    pub tempo_on: bool,
    pub speed: f32,
    pub keep_pitch: bool,
    pub transpose: i32,
    pub reverb: u8,
    pub room: RoomPresetDto,
    pub crossfeed: CrossfeedPresetDto,
    pub mono: bool,
    pub balance: i8,
    pub night_mode: bool,
    pub normalization_enabled: bool,
    pub target_lufs: f32,
    pub ceiling_db: f32,
}

impl From<&SoundProfile> for SoundProfileDto {
    fn from(p: &SoundProfile) -> Self {
        let b = p.clone().bounded();
        Self {
            eq_on: b.eq_on,
            eq_gains: b.eq_gains.to_vec(),
            eq_no_clip: b.eq_no_clip,
            tempo_on: b.tempo_on,
            speed: b.speed,
            keep_pitch: b.keep_pitch,
            transpose: b.transpose,
            reverb: b.reverb,
            room: b.room.into(),
            crossfeed: b.stereo.crossfeed.into(),
            mono: b.stereo.mono,
            balance: b.stereo.balance,
            night_mode: b.night_mode,
            normalization_enabled: b.normalization.enabled,
            target_lufs: b.normalization.target_lufs,
            ceiling_db: b.normalization.ceiling_db,
        }
    }
}

impl From<SoundProfileDto> for SoundProfile {
    fn from(dto: SoundProfileDto) -> Self {
        let mut gains = [0.0f32; 10];
        for (slot, val) in gains.iter_mut().zip(dto.eq_gains.into_iter()) {
            *slot = val;
        }
        Self {
            eq_on: dto.eq_on,
            eq_gains: gains,
            eq_no_clip: dto.eq_no_clip,
            tempo_on: dto.tempo_on,
            speed: dto.speed,
            keep_pitch: dto.keep_pitch,
            transpose: dto.transpose,
            reverb: dto.reverb,
            room: dto.room.into(),
            stereo: StereoProfile {
                crossfeed: dto.crossfeed.into(),
                mono: dto.mono,
                balance: dto.balance,
            },
            night_mode: dto.night_mode,
            normalization: NormalizationConfig {
                enabled: dto.normalization_enabled,
                target_lufs: dto.target_lufs,
                ceiling_db: dto.ceiling_db,
            },
        }
        .bounded()
    }
}

// ---------------------------------------------------------------------------
// Lyrics DTOs
// ---------------------------------------------------------------------------

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum SyncKindDto {
    Syllable,
    Word,
    Line,
    Unsynced,
}

impl From<SyncKind> for SyncKindDto {
    fn from(k: SyncKind) -> Self {
        match k {
            SyncKind::Syllable => Self::Syllable,
            SyncKind::Word => Self::Word,
            SyncKind::Line => Self::Line,
            SyncKind::Unsynced => Self::Unsynced,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct LyricsWordDto {
    pub start_ms: u64,
    pub end_ms: Option<u64>,
    pub text: String,
}

impl From<&LyricsWord> for LyricsWordDto {
    fn from(w: &LyricsWord) -> Self {
        Self {
            start_ms: w.start_ms,
            end_ms: w.end_ms,
            text: w.text.clone(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct LyricsLineDto {
    pub start_ms: u64,
    pub end_ms: Option<u64>,
    pub text: String,
    pub words: Vec<LyricsWordDto>,
    pub romanization: Option<String>,
    pub instrumental: bool,
}

impl From<&LyricsLine> for LyricsLineDto {
    fn from(l: &LyricsLine) -> Self {
        Self {
            start_ms: l.start_ms,
            end_ms: l.end_ms,
            text: l.text.clone(),
            words: l.words.iter().map(LyricsWordDto::from).collect(),
            romanization: l.romanization.clone(),
            instrumental: l.instrumental,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct LyricsSourceDto {
    pub provider_key: String,
    pub sync_kind: SyncKindDto,
    pub language: Option<String>,
    pub lines: Vec<LyricsLineDto>,
}

impl From<&LyricsSource> for LyricsSourceDto {
    fn from(s: &LyricsSource) -> Self {
        Self {
            provider_key: s.provider.key().to_owned(),
            sync_kind: s.sync.into(),
            language: s.language.clone(),
            lines: s.lines.iter().map(LyricsLineDto::from).collect(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct LyricsCursorDto {
    pub line_index: u64,
    pub word_index: Option<u64>,
    pub progress: f32,
}

impl From<ActiveCursor> for LyricsCursorDto {
    fn from(c: ActiveCursor) -> Self {
        Self {
            line_index: c.line_index as u64,
            word_index: c.word_index.map(|i| i as u64),
            progress: c.progress,
        }
    }
}

/// Converts a DTO back into a `LyricsSource` for cursor/selection lookup.
/// Returns `None` when `provider_key` is unrecognized so unknown keys cannot gain local priority.
pub(crate) fn dto_to_lyrics_source(dto: &LyricsSourceDto) -> Option<LyricsSource> {
    let provider = LyricsProvider::from_pin_key(&dto.provider_key)?;
    let sync = match dto.sync_kind {
        SyncKindDto::Syllable => SyncKind::Syllable,
        SyncKindDto::Word => SyncKind::Word,
        SyncKindDto::Line => SyncKind::Line,
        SyncKindDto::Unsynced => SyncKind::Unsynced,
    };
    let lines = dto
        .lines
        .iter()
        .map(|l| LyricsLine {
            start_ms: l.start_ms,
            end_ms: l.end_ms,
            text: l.text.clone(),
            words: l
                .words
                .iter()
                .map(|w| LyricsWord {
                    start_ms: w.start_ms,
                    end_ms: w.end_ms,
                    text: w.text.clone(),
                })
                .collect(),
            romanization: l.romanization.clone(),
            translations: std::collections::BTreeMap::new(),
            instrumental: l.instrumental,
        })
        .collect();
    Some(LyricsSource {
        provider,
        sync,
        language: dto.language.clone(),
        lines,
    })
}

pub(crate) fn lyrics_set_select_dto(
    sources: &[LyricsSourceDto],
    track_id: &str,
    prefs: &LyricsPreferences,
) -> Option<LyricsSourceDto> {
    let set = LyricsSet {
        sources: sources.iter().filter_map(dto_to_lyrics_source).collect(),
    };
    prefs.choose(track_id, &set).map(LyricsSourceDto::from)
}

// ---------------------------------------------------------------------------
// Portable Playlist IO DTOs
// ---------------------------------------------------------------------------

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum PlaylistFormatDto {
    Csv,
    Json,
    M3u8,
    AppleXml,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct PortableTrackDto {
    pub title: String,
    pub artists: Vec<String>,
    pub album: Option<String>,
    pub duration_seconds: Option<u32>,
    pub video_id: Option<String>,
    pub url: Option<String>,
}

impl From<&PortableTrack> for PortableTrackDto {
    fn from(t: &PortableTrack) -> Self {
        Self {
            title: t.title.clone(),
            artists: t.artists.clone(),
            album: t.album.clone(),
            duration_seconds: t.duration_seconds,
            video_id: t.video_id.clone(),
            url: t.url.clone(),
        }
    }
}

impl From<PortableTrackDto> for PortableTrack {
    fn from(dto: PortableTrackDto) -> Self {
        Self {
            title: dto.title,
            artists: dto.artists,
            album: dto.album,
            duration_seconds: dto.duration_seconds,
            video_id: dto.video_id,
            url: dto.url,
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct PortablePlaylistDto {
    pub name: String,
    pub id: Option<String>,
    pub description: Option<String>,
    pub tracks: Vec<PortableTrackDto>,
}

impl From<&PortablePlaylist> for PortablePlaylistDto {
    fn from(p: &PortablePlaylist) -> Self {
        Self {
            name: p.name.clone(),
            id: p.id.clone(),
            description: p.description.clone(),
            tracks: p.tracks.iter().map(PortableTrackDto::from).collect(),
        }
    }
}

impl From<PortablePlaylistDto> for PortablePlaylist {
    fn from(dto: PortablePlaylistDto) -> Self {
        Self {
            name: dto.name,
            id: dto.id,
            description: dto.description,
            tracks: dto.tracks.into_iter().map(PortableTrack::from).collect(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlaylistImportReportDto {
    pub playlist: PortablePlaylistDto,
    pub skipped_uris: u64,
    pub skipped_entries: u64,
}

impl From<ImportReport> for PlaylistImportReportDto {
    fn from(r: ImportReport) -> Self {
        Self {
            playlist: PortablePlaylistDto::from(&r.playlist),
            skipped_uris: r.skipped_uris as u64,
            skipped_entries: r.skipped_entries as u64,
        }
    }
}

// ---------------------------------------------------------------------------
// Spotify → YouTube Music transfer
// ---------------------------------------------------------------------------

use vyn_core::spotify::{LibraryEntry, Source as SpotifySource};
use vyn_core::transfer::{AccountState, Decision, Dest, JobView, Phase, Resumable, Search, Summary};

/// One playlist (or Liked Songs) in the signed-in Spotify library.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SpotifyLibraryEntryDto {
    /// `"playlist"` or `"liked"`.
    pub kind: String,
    /// The playlist id, or `"liked"` for Liked Songs.
    pub id: String,
    pub name: String,
    pub owner: String,
    pub count: Option<u64>,
    pub art: Option<String>,
}

impl From<&LibraryEntry> for SpotifyLibraryEntryDto {
    fn from(e: &LibraryEntry) -> Self {
        Self {
            kind: match e.source {
                SpotifySource::Liked => "liked".into(),
                SpotifySource::Playlist(_) => "playlist".into(),
            },
            id: e.source.key().to_owned(),
            name: e.name.clone(),
            owner: e.owner.clone(),
            count: e.count.map(|c| c as u64),
            art: e.art.clone(),
        }
    }
}

/// The Spotify sign-in state and library, for the transfer page.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SpotifyAccountDto {
    pub signed_in: bool,
    /// The library is being read.
    pub loading: bool,
    /// Why the last read failed, if it did.
    pub failed: Option<String>,
    pub name: Option<String>,
    pub library: Vec<SpotifyLibraryEntryDto>,
}

impl From<&AccountState> for SpotifyAccountDto {
    fn from(s: &AccountState) -> Self {
        match s {
            AccountState::Unknown => Self {
                signed_in: false,
                loading: false,
                failed: None,
                name: None,
                library: Vec::new(),
            },
            AccountState::SignedOut => Self {
                signed_in: false,
                loading: false,
                failed: None,
                name: None,
                library: Vec::new(),
            },
            AccountState::Loading => Self {
                signed_in: true,
                loading: true,
                failed: None,
                name: None,
                library: Vec::new(),
            },
            AccountState::SignedIn { name, library } => Self {
                signed_in: true,
                loading: false,
                failed: None,
                name: Some(name.clone()),
                library: library.iter().map(SpotifyLibraryEntryDto::from).collect(),
            },
            AccountState::Failed(msg) => Self {
                signed_in: true,
                loading: false,
                failed: Some(msg.clone()),
                name: None,
                library: Vec::new(),
            },
        }
    }
}

/// One song the user has to pick for during the review.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TransferDoubtDto {
    /// Index into the job's track list.
    pub index: u64,
    pub title: String,
    pub artists: Vec<String>,
    pub art: Option<String>,
    /// The alternatives found for it, as YouTube Music tracks.
    pub candidates: Vec<TrackDto>,
    /// Which candidates are videos rather than songs.
    pub videos: Vec<bool>,
    /// `"keep"`, `"pick"`, or `"skip"`, once decided.
    pub decision: Option<String>,
    /// Which candidate was picked, when the decision is `"pick"`.
    pub pick: Option<u64>,
    /// The alternatives are still being searched.
    pub loading: bool,
}

impl From<&vyn_core::transfer::DoubtView> for TransferDoubtDto {
    fn from(d: &vyn_core::transfer::DoubtView) -> Self {
        Self {
            index: d.index as u64,
            title: String::new(),
            artists: Vec::new(),
            art: None,
            candidates: d.candidates.iter().map(TrackDto::from).collect(),
            videos: d.videos.clone(),
            decision: d.decision.map(|dec| match dec {
                Decision::Keep => "keep".to_owned(),
                Decision::Pick(_) => "pick".to_owned(),
                Decision::Skip => "skip".to_owned(),
            }),
            pick: d.decision.and_then(|dec| match dec {
                Decision::Pick(k) => Some(k as u64),
                _ => None,
            }),
            loading: d.loading,
        }
    }
}

/// What a finished transfer did.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TransferSummaryDto {
    pub added: u64,
    /// Songs that matched the same YouTube Music song as an earlier one.
    pub duplicates: u64,
    /// Liked Music only: songs that were liked already.
    pub already: u64,
    pub playlists: Vec<String>,
    pub elapsed_secs: u64,
}

impl From<&Summary> for TransferSummaryDto {
    fn from(s: &Summary) -> Self {
        Self {
            added: s.added as u64,
            duplicates: s.duplicates as u64,
            already: s.already as u64,
            playlists: s.playlists.clone(),
            elapsed_secs: s.elapsed.as_secs(),
        }
    }
}

/// The running or finished transfer, for the UI to read each frame.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TransferJobDto {
    /// `reading`, `searching`, `checking`, `review`, `saving`, `done`, or `failed`.
    pub phase: String,
    /// Why it failed, when the phase is `failed`.
    pub failed: Option<String>,
    pub name: String,
    /// `"playlist"` or `"liked"`.
    pub source_kind: String,
    pub source_id: String,
    /// `"playlist"` or `"liked"`.
    pub dest_kind: String,
    /// The new playlist's name, when the destination is a playlist.
    pub dest_name: Option<String>,
    /// Spotify songs read, of the total.
    pub read_done: u64,
    pub read_total: u64,
    pub read_secs: Option<f32>,
    /// Seconds left in the search, from the pace so far.
    pub eta_secs: Option<u64>,
    pub found: u64,
    pub unsure: u64,
    pub missing: u64,
    pub skipped: u64,
    pub doubts: Vec<TransferDoubtDto>,
    /// Liking or adding: done, of the total.
    pub saving_done: u64,
    pub saving_total: u64,
    /// Liking again the songs YouTube Music dropped: done, of how many.
    pub redo_done: Option<u64>,
    pub redo_total: Option<u64>,
    pub summary: Option<TransferSummaryDto>,
    pub paused: bool,
    /// The Spotify playlist's cover.
    pub art: Option<String>,
}

impl From<&JobView> for TransferJobDto {
    fn from(j: &JobView) -> Self {
        let count = |f: fn(&Search) -> bool| j.results.iter().filter(|r| f(r)).count() as u64;
        Self {
            phase: match &j.phase {
                Phase::Reading => "reading".into(),
                Phase::Searching => "searching".into(),
                Phase::Checking => "checking".into(),
                Phase::Review => "review".into(),
                Phase::Saving => "saving".into(),
                Phase::Done => "done".into(),
                Phase::Failed(_) => "failed".into(),
            },
            failed: match &j.phase {
                Phase::Failed(msg) => Some(msg.clone()),
                _ => None,
            },
            name: j.name.clone(),
            source_kind: match j.source {
                SpotifySource::Liked => "liked".into(),
                SpotifySource::Playlist(_) => "playlist".into(),
            },
            source_id: j.source.key().to_owned(),
            dest_kind: match j.dest {
                Dest::Liked => "liked".into(),
                Dest::Playlist(_) => "playlist".into(),
            },
            dest_name: match &j.dest {
                Dest::Playlist(name) => Some(name.clone()),
                Dest::Liked => None,
            },
            read_done: j.read.0 as u64,
            read_total: j.read.1 as u64,
            read_secs: j.read_secs,
            eta_secs: j.eta,
            found: count(|r| matches!(r, Search::Found(_))),
            unsure: count(|r| matches!(r, Search::Unsure(_))),
            missing: count(|r| matches!(r, Search::Missing)),
            skipped: count(|r| matches!(r, Search::Skipped)),
            doubts: j
                .doubts
                .iter()
                .map(|d| {
                    let mut dto = TransferDoubtDto::from(d);
                    if let Some(t) = j.tracks.get(d.index) {
                        dto.title = t.name.clone();
                        dto.artists = t.artists.clone();
                        dto.art = t.art.clone();
                    }
                    dto
                })
                .collect(),
            saving_done: j.saving.0 as u64,
            saving_total: j.saving.1 as u64,
            redo_done: j.redo.map(|r| r.0 as u64),
            redo_total: j.redo.map(|r| r.1 as u64),
            summary: j.summary.as_ref().map(TransferSummaryDto::from),
            paused: j.paused,
            art: j.art.clone(),
        }
    }
}

/// A pasted playlist link and what it turned out to be.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TransferLookupDto {
    pub link: String,
    pub entry: Option<SpotifyLibraryEntryDto>,
    pub error: Option<String>,
}

/// A transfer that stopped part way and can be picked up again.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TransferResumableDto {
    pub source_kind: String,
    pub source_id: String,
    pub name: String,
    pub dest_kind: String,
    pub dest_name: Option<String>,
    pub searched: u64,
    pub total: u64,
}

impl From<&Resumable> for TransferResumableDto {
    fn from(r: &Resumable) -> Self {
        Self {
            source_kind: match r.source {
                SpotifySource::Liked => "liked".into(),
                SpotifySource::Playlist(_) => "playlist".into(),
            },
            source_id: r.source.key().to_owned(),
            name: r.name.clone(),
            dest_kind: match r.dest {
                Dest::Liked => "liked".into(),
                Dest::Playlist(_) => "playlist".into(),
            },
            dest_name: match &r.dest {
                Dest::Playlist(name) => Some(name.clone()),
                Dest::Liked => None,
            },
            searched: r.searched as u64,
            total: r.total as u64,
        }
    }
}
