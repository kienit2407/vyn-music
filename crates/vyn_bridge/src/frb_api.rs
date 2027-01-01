//! Thin Flutter Rust Bridge v2 API surface delegating 100% of logic to `vyn_bridge::api`.
//!
//! Non-negative timestamps, indices, revisions, and IDs cross Dart as signed 64-bit `i64`
//! (native Dart `int` on Android/iOS/macOS/Linux without `BigInt` overhead) and are validated
//! via `u64::try_from` before calling `vyn_bridge`.

use std::thread;

use crate::{
    AbLoopDto, AccountStatusDto, BridgeError, BridgeErrorCode, BridgeInitConfigDto, CommandAckDto,
    CommandAckStatusDto, CommandSourceDto, CoreEventDto, CrossfeedPresetDto, LifecycleEventDto,
    LinkDto, LyricsCursorDto, LyricsLineDto, LyricsSourceDto, LyricsWordDto, MediaVariantDto,
    MobileShuffleDto, OutputRouteDto, OwnerLifecycleDto, PlaybackSnapshotDto, PlaybackStateDto,
    PlaylistFormatDto, PlaylistImportReportDto, PortablePlaylistDto, PortableTrackDto,
    QueueItemDto, QueueSnapshotDto, RepeatModeDto, RoomPresetDto, SessionInfoDto, SleepTimerDto,
    SoundProfileDto, SpotifyAccountDto, SpotifyLibraryEntryDto, SyncKindDto, ThumbDto,
    TrackDto, TransferDoubtDto, TransferJobDto, TransferLookupDto, TransferResumableDto,
    TransferSummaryDto, VibePresetDto, api as bridge_api,
};
use flutter_rust_bridge::frb;

use crate::frb_generated::StreamSink;

#[inline]
fn to_u64(v: i64, field: &'static str) -> Result<u64, FrbBridgeError> {
    u64::try_from(v).map_err(|_| FrbBridgeError {
        code: "invalid_argument".to_owned(),
        recoverable: false,
        detail: format!("{field} must be non-negative"),
    })
}

#[inline]
fn to_i64_saturating(v: u64) -> i64 {
    i64::try_from(v).unwrap_or(i64::MAX)
}

#[derive(Clone, Debug)]
pub struct FrbBridgeError {
    pub code: String,
    pub recoverable: bool,
    pub detail: String,
}

impl std::fmt::Display for FrbBridgeError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}: {}", self.code, self.detail)
    }
}

impl std::error::Error for FrbBridgeError {}

impl From<BridgeError> for FrbBridgeError {
    fn from(err: BridgeError) -> Self {
        let code = match err.code {
            BridgeErrorCode::NotInitialized => "not_initialized",
            BridgeErrorCode::AlreadyInitialized => "already_initialized",
            BridgeErrorCode::SessionClosed => "session_closed",
            BridgeErrorCode::InvalidArgument => "invalid_argument",
            BridgeErrorCode::CommandRejected => "command_rejected",
            BridgeErrorCode::StorageError => "storage_error",
            BridgeErrorCode::PlaybackError => "playback_error",
            BridgeErrorCode::SoundProfileError => "sound_profile_error",
            BridgeErrorCode::PlaylistIoError => "playlist_io_error",
            BridgeErrorCode::InternalError => "internal_error",
        };
        Self {
            code: code.to_owned(),
            recoverable: err.recoverable,
            detail: err.detail,
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbInitConfig {
    pub data_dir: String,
    pub local_media_dir: Option<String>,
    pub decode_chunk_pace_ms: Option<u32>,
}

#[derive(Clone, Debug)]
pub struct FrbLink {
    pub name: String,
    pub id: Option<String>,
}

#[derive(Clone, Debug)]
pub struct FrbThumb {
    pub url: String,
    pub width: u32,
    pub height: u32,
}

#[derive(Clone, Debug)]
pub struct FrbTrack {
    pub id: String,
    pub title: String,
    pub artists: Vec<FrbLink>,
    pub album: Option<FrbLink>,
    pub duration_seconds: Option<u32>,
    pub thumbs: Vec<FrbThumb>,
    pub track_nr: Option<u16>,
    pub plays: Option<i64>,
    pub music_video: bool,
    pub video: bool,
    pub explicit: bool,
    pub stands_for: Option<String>,
}

impl From<&TrackDto> for FrbTrack {
    fn from(t: &TrackDto) -> Self {
        Self {
            id: t.id.clone(),
            title: t.title.clone(),
            artists: t
                .artists
                .iter()
                .map(|a| FrbLink {
                    name: a.name.clone(),
                    id: a.id.clone(),
                })
                .collect(),
            album: t.album.as_ref().map(|a| FrbLink {
                name: a.name.clone(),
                id: a.id.clone(),
            }),
            duration_seconds: t.duration_seconds,
            thumbs: t
                .thumbs
                .iter()
                .map(|th| FrbThumb {
                    url: th.url.clone(),
                    width: th.width,
                    height: th.height,
                })
                .collect(),
            track_nr: t.track_nr,
            plays: t.plays.map(to_i64_saturating),
            music_video: t.music_video,
            video: t.video,
            explicit: t.explicit,
            stands_for: t.stands_for.clone(),
        }
    }
}

impl TryFrom<FrbTrack> for TrackDto {
    type Error = FrbBridgeError;
    fn try_from(t: FrbTrack) -> Result<Self, Self::Error> {
        let plays = match t.plays {
            Some(p) => Some(to_u64(p, "plays")?),
            None => None,
        };
        Ok(Self {
            id: t.id,
            title: t.title,
            artists: t
                .artists
                .into_iter()
                .map(|a| LinkDto {
                    name: a.name,
                    id: a.id,
                })
                .collect(),
            album: t.album.map(|a| LinkDto {
                name: a.name,
                id: a.id,
            }),
            duration_seconds: t.duration_seconds,
            thumbs: t
                .thumbs
                .into_iter()
                .map(|th| ThumbDto {
                    url: th.url,
                    width: th.width,
                    height: th.height,
                })
                .collect(),
            track_nr: t.track_nr,
            plays,
            music_video: t.music_video,
            video: t.video,
            explicit: t.explicit,
            stands_for: t.stands_for,
        })
    }
}

#[derive(Clone, Copy, Debug)]
pub enum FrbRepeatMode {
    Off,
    All,
    One,
}

impl From<RepeatModeDto> for FrbRepeatMode {
    fn from(r: RepeatModeDto) -> Self {
        match r {
            RepeatModeDto::Off => Self::Off,
            RepeatModeDto::All => Self::All,
            RepeatModeDto::One => Self::One,
        }
    }
}

impl From<FrbRepeatMode> for RepeatModeDto {
    fn from(r: FrbRepeatMode) -> Self {
        match r {
            FrbRepeatMode::Off => Self::Off,
            FrbRepeatMode::All => Self::All,
            FrbRepeatMode::One => Self::One,
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub enum FrbMobileShuffle {
    Off,
    Random,
    Balanced,
}

impl From<FrbMobileShuffle> for MobileShuffleDto {
    fn from(m: FrbMobileShuffle) -> Self {
        match m {
            FrbMobileShuffle::Off => Self::Off,
            FrbMobileShuffle::Random => Self::Random,
            FrbMobileShuffle::Balanced => Self::Balanced,
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub enum FrbMediaVariant {
    Music,
    Video,
}

impl From<MediaVariantDto> for FrbMediaVariant {
    fn from(v: MediaVariantDto) -> Self {
        match v {
            MediaVariantDto::Music => Self::Music,
            MediaVariantDto::Video => Self::Video,
        }
    }
}

impl From<FrbMediaVariant> for MediaVariantDto {
    fn from(v: FrbMediaVariant) -> Self {
        match v {
            FrbMediaVariant::Music => Self::Music,
            FrbMediaVariant::Video => Self::Video,
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub enum FrbOwnerLifecycle {
    Created,
    Active,
    Closing,
    Closed,
}

impl From<OwnerLifecycleDto> for FrbOwnerLifecycle {
    fn from(l: OwnerLifecycleDto) -> Self {
        match l {
            OwnerLifecycleDto::Created => Self::Created,
            OwnerLifecycleDto::Active => Self::Active,
            OwnerLifecycleDto::Closing => Self::Closing,
            OwnerLifecycleDto::Closed => Self::Closed,
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub enum FrbPlaybackState {
    Idle,
    Buffering,
    Playing,
    Paused,
    Ended,
    Error,
}

impl From<PlaybackStateDto> for FrbPlaybackState {
    fn from(s: PlaybackStateDto) -> Self {
        match s {
            PlaybackStateDto::Idle => Self::Idle,
            PlaybackStateDto::Buffering => Self::Buffering,
            PlaybackStateDto::Playing => Self::Playing,
            PlaybackStateDto::Paused => Self::Paused,
            PlaybackStateDto::Ended => Self::Ended,
            PlaybackStateDto::Error => Self::Error,
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub enum FrbCommandSource {
    Ui,
    MediaSession,
    ControlCenter,
    Headset,
    Notification,
    Remote,
    System,
}

impl From<FrbCommandSource> for CommandSourceDto {
    fn from(s: FrbCommandSource) -> Self {
        match s {
            FrbCommandSource::Ui => Self::Ui,
            FrbCommandSource::MediaSession => Self::MediaSession,
            FrbCommandSource::ControlCenter => Self::ControlCenter,
            FrbCommandSource::Headset => Self::Headset,
            FrbCommandSource::Notification => Self::Notification,
            FrbCommandSource::Remote => Self::Remote,
            FrbCommandSource::System => Self::System,
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub enum FrbLifecycleEvent {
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

impl From<FrbLifecycleEvent> for LifecycleEventDto {
    fn from(e: FrbLifecycleEvent) -> Self {
        match e {
            FrbLifecycleEvent::Foreground => Self::Foreground,
            FrbLifecycleEvent::Background => Self::Background,
            FrbLifecycleEvent::LockScreen => Self::LockScreen,
            FrbLifecycleEvent::UiAttached => Self::UiAttached,
            FrbLifecycleEvent::UiDetached => Self::UiDetached,
            FrbLifecycleEvent::AudioInterruptionBegan => Self::AudioInterruptionBegan,
            FrbLifecycleEvent::AudioInterruptionEnded { should_resume } => {
                Self::AudioInterruptionEnded { should_resume }
            }
            FrbLifecycleEvent::RouteDisconnected => Self::RouteDisconnected,
            FrbLifecycleEvent::AndroidRecentsSwiped => Self::AndroidRecentsSwiped,
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct FrbAbLoop {
    pub start_ms: i64,
    pub end_ms: Option<i64>,
}

impl From<AbLoopDto> for FrbAbLoop {
    fn from(ab: AbLoopDto) -> Self {
        Self {
            start_ms: to_i64_saturating(ab.start_ms),
            end_ms: ab.end_ms.map(to_i64_saturating),
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub enum FrbSleepTimer {
    Off,
    AtMonotonicMs { deadline_ms: i64 },
    EndOfTrack,
}

impl From<SleepTimerDto> for FrbSleepTimer {
    fn from(t: SleepTimerDto) -> Self {
        match t {
            SleepTimerDto::Off => Self::Off,
            SleepTimerDto::AtMonotonicMs { deadline_ms } => Self::AtMonotonicMs {
                deadline_ms: to_i64_saturating(deadline_ms),
            },
            SleepTimerDto::EndOfTrack => Self::EndOfTrack,
        }
    }
}

impl TryFrom<FrbSleepTimer> for SleepTimerDto {
    type Error = FrbBridgeError;
    fn try_from(t: FrbSleepTimer) -> Result<Self, Self::Error> {
        Ok(match t {
            FrbSleepTimer::Off => Self::Off,
            FrbSleepTimer::AtMonotonicMs { deadline_ms } => Self::AtMonotonicMs {
                deadline_ms: to_u64(deadline_ms, "deadline_ms")?,
            },
            FrbSleepTimer::EndOfTrack => Self::EndOfTrack,
        })
    }
}

#[derive(Clone, Copy, Debug)]
pub enum FrbCommandAckStatus {
    Accepted,
    Duplicate,
    Rejected,
}

#[derive(Clone, Debug)]
pub struct FrbCommandAck {
    pub status: FrbCommandAckStatus,
    pub revision: i64,
    pub generation: Option<i64>,
    pub reject_reason: Option<String>,
}

impl From<CommandAckDto> for FrbCommandAck {
    fn from(ack: CommandAckDto) -> Self {
        Self {
            status: match ack.status {
                CommandAckStatusDto::Accepted => FrbCommandAckStatus::Accepted,
                CommandAckStatusDto::Duplicate => FrbCommandAckStatus::Duplicate,
                CommandAckStatusDto::Rejected => FrbCommandAckStatus::Rejected,
            },
            revision: to_i64_saturating(ack.revision),
            generation: ack.generation.map(to_i64_saturating),
            reject_reason: ack.reject_reason,
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbPlaybackSnapshot {
    pub revision: i64,
    pub lifecycle: FrbOwnerLifecycle,
    pub generation: i64,
    pub track_epoch: i64,
    pub state: FrbPlaybackState,
    pub current_index: Option<i64>,
    pub current_track: Option<FrbTrack>,
    pub playing_as: Option<FrbTrack>,
    pub variant: FrbMediaVariant,
    pub position_ms: i64,
    pub duration_ms: i64,
    pub observed_monotonic_ms: i64,
    pub rate: f32,
    pub volume: f32,
    pub repeat: FrbRepeatMode,
    pub shuffled: bool,
    pub ab_loop: Option<FrbAbLoop>,
    pub sleep_timer: FrbSleepTimer,
    pub artwork_revision: i64,
    pub artwork_ref: Option<String>,
    pub ui_attached: bool,
    pub last_error: Option<String>,
}

impl From<PlaybackSnapshotDto> for FrbPlaybackSnapshot {
    fn from(s: PlaybackSnapshotDto) -> Self {
        Self {
            revision: to_i64_saturating(s.revision),
            lifecycle: s.lifecycle.into(),
            generation: to_i64_saturating(s.generation),
            track_epoch: to_i64_saturating(s.track_epoch),
            state: s.state.into(),
            current_index: s.current_index.map(to_i64_saturating),
            current_track: s.current_track.as_ref().map(FrbTrack::from),
            playing_as: s.playing_as.as_ref().map(FrbTrack::from),
            variant: s.variant.into(),
            position_ms: to_i64_saturating(s.position_ms),
            duration_ms: to_i64_saturating(s.duration_ms),
            observed_monotonic_ms: to_i64_saturating(s.observed_monotonic_ms),
            rate: s.rate,
            volume: s.volume,
            repeat: s.repeat.into(),
            shuffled: s.shuffled,
            ab_loop: s.ab_loop.map(FrbAbLoop::from),
            sleep_timer: s.sleep_timer.into(),
            artwork_revision: to_i64_saturating(s.artwork_revision),
            artwork_ref: s.artwork_ref,
            ui_attached: s.ui_attached,
            last_error: s.last_error,
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbQueueItem {
    pub index: i64,
    pub track_id: String,
    pub title: String,
    pub jam_occurrence_id: Option<String>,
}

impl From<QueueItemDto> for FrbQueueItem {
    fn from(i: QueueItemDto) -> Self {
        Self {
            index: to_i64_saturating(i.index),
            track_id: i.track_id,
            title: i.title,
            jam_occurrence_id: i.jam_occurrence_id,
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbQueueSnapshot {
    pub revision: i64,
    pub current_index: Option<i64>,
    pub repeat: FrbRepeatMode,
    pub shuffled: bool,
    pub items: Vec<FrbQueueItem>,
}

impl From<QueueSnapshotDto> for FrbQueueSnapshot {
    fn from(q: QueueSnapshotDto) -> Self {
        Self {
            revision: to_i64_saturating(q.revision),
            current_index: q.current_index.map(to_i64_saturating),
            repeat: q.repeat.into(),
            shuffled: q.shuffled,
            items: q.items.into_iter().map(FrbQueueItem::from).collect(),
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbSessionInfo {
    pub api_version: u32,
    pub session_generation: i64,
    pub already_initialized: bool,
    pub playback: FrbPlaybackSnapshot,
    pub queue: FrbQueueSnapshot,
}

impl From<SessionInfoDto> for FrbSessionInfo {
    fn from(s: SessionInfoDto) -> Self {
        Self {
            api_version: s.api_version,
            session_generation: to_i64_saturating(s.session_generation),
            already_initialized: s.already_initialized,
            playback: s.playback.into(),
            queue: s.queue.into(),
        }
    }
}

#[derive(Clone, Debug)]
pub enum FrbCoreEvent {
    Playback {
        snapshot: FrbPlaybackSnapshot,
    },
    Queue {
        snapshot: FrbQueueSnapshot,
    },
    Progress {
        revision: i64,
        generation: i64,
        position_ms: i64,
        duration_ms: i64,
        observed_monotonic_ms: i64,
    },
    ResyncRequired {
        revision: i64,
    },
    ShutdownComplete {
        revision: i64,
    },
}

impl From<CoreEventDto> for FrbCoreEvent {
    fn from(ev: CoreEventDto) -> Self {
        match ev {
            CoreEventDto::Playback { snapshot } => Self::Playback {
                snapshot: snapshot.into(),
            },
            CoreEventDto::Queue { snapshot } => Self::Queue {
                snapshot: snapshot.into(),
            },
            CoreEventDto::Progress {
                revision,
                generation,
                position_ms,
                duration_ms,
                observed_monotonic_ms,
            } => Self::Progress {
                revision: to_i64_saturating(revision),
                generation: to_i64_saturating(generation),
                position_ms: to_i64_saturating(position_ms),
                duration_ms: to_i64_saturating(duration_ms),
                observed_monotonic_ms: to_i64_saturating(observed_monotonic_ms),
            },
            CoreEventDto::ResyncRequired { revision } => Self::ResyncRequired {
                revision: to_i64_saturating(revision),
            },
            CoreEventDto::ShutdownComplete { revision } => Self::ShutdownComplete {
                revision: to_i64_saturating(revision),
            },
        }
    }
}

// ---------------------------------------------------------------------------
// Sound Profile / Lyrics / Playlist IO FRB DTOs
// ---------------------------------------------------------------------------

#[derive(Clone, Copy, Debug)]
pub enum FrbRoomPreset {
    Room,
    Hall,
    BigHall,
}

impl From<RoomPresetDto> for FrbRoomPreset {
    fn from(r: RoomPresetDto) -> Self {
        match r {
            RoomPresetDto::Room => Self::Room,
            RoomPresetDto::Hall => Self::Hall,
            RoomPresetDto::BigHall => Self::BigHall,
        }
    }
}

impl From<FrbRoomPreset> for RoomPresetDto {
    fn from(r: FrbRoomPreset) -> Self {
        match r {
            FrbRoomPreset::Room => Self::Room,
            FrbRoomPreset::Hall => Self::Hall,
            FrbRoomPreset::BigHall => Self::BigHall,
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub enum FrbCrossfeedPreset {
    Off,
    Light,
    Medium,
    Strong,
}

impl From<CrossfeedPresetDto> for FrbCrossfeedPreset {
    fn from(c: CrossfeedPresetDto) -> Self {
        match c {
            CrossfeedPresetDto::Off => Self::Off,
            CrossfeedPresetDto::Light => Self::Light,
            CrossfeedPresetDto::Medium => Self::Medium,
            CrossfeedPresetDto::Strong => Self::Strong,
        }
    }
}

impl From<FrbCrossfeedPreset> for CrossfeedPresetDto {
    fn from(c: FrbCrossfeedPreset) -> Self {
        match c {
            FrbCrossfeedPreset::Off => Self::Off,
            FrbCrossfeedPreset::Light => Self::Light,
            FrbCrossfeedPreset::Medium => Self::Medium,
            FrbCrossfeedPreset::Strong => Self::Strong,
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub enum FrbVibePreset {
    Normal,
    Slowed,
    Daycore,
    Nightcore,
    SpedUp,
}

impl From<FrbVibePreset> for VibePresetDto {
    fn from(v: FrbVibePreset) -> Self {
        match v {
            FrbVibePreset::Normal => Self::Normal,
            FrbVibePreset::Slowed => Self::Slowed,
            FrbVibePreset::Daycore => Self::Daycore,
            FrbVibePreset::Nightcore => Self::Nightcore,
            FrbVibePreset::SpedUp => Self::SpedUp,
        }
    }
}

#[derive(Clone, Debug)]
pub enum FrbOutputRoute {
    Speaker,
    WiredHeadphones,
    Bluetooth { device_name: String },
    AirPlay,
    Cast,
    Other { label: String },
}

impl From<FrbOutputRoute> for OutputRouteDto {
    fn from(r: FrbOutputRoute) -> Self {
        match r {
            FrbOutputRoute::Speaker => Self::Speaker,
            FrbOutputRoute::WiredHeadphones => Self::WiredHeadphones,
            FrbOutputRoute::Bluetooth { device_name } => Self::Bluetooth { device_name },
            FrbOutputRoute::AirPlay => Self::AirPlay,
            FrbOutputRoute::Cast => Self::Cast,
            FrbOutputRoute::Other { label } => Self::Other { label },
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbSoundProfile {
    pub eq_on: bool,
    pub eq_gains: Vec<f32>,
    pub eq_no_clip: bool,
    pub tempo_on: bool,
    pub speed: f32,
    pub keep_pitch: bool,
    pub transpose: i32,
    pub reverb: u8,
    pub room: FrbRoomPreset,
    pub crossfeed: FrbCrossfeedPreset,
    pub mono: bool,
    pub balance: i8,
    pub night_mode: bool,
    pub normalization_enabled: bool,
    pub target_lufs: f32,
    pub ceiling_db: f32,
}

impl From<SoundProfileDto> for FrbSoundProfile {
    fn from(p: SoundProfileDto) -> Self {
        Self {
            eq_on: p.eq_on,
            eq_gains: p.eq_gains,
            eq_no_clip: p.eq_no_clip,
            tempo_on: p.tempo_on,
            speed: p.speed,
            keep_pitch: p.keep_pitch,
            transpose: p.transpose,
            reverb: p.reverb,
            room: p.room.into(),
            crossfeed: p.crossfeed.into(),
            mono: p.mono,
            balance: p.balance,
            night_mode: p.night_mode,
            normalization_enabled: p.normalization_enabled,
            target_lufs: p.target_lufs,
            ceiling_db: p.ceiling_db,
        }
    }
}

impl From<FrbSoundProfile> for SoundProfileDto {
    fn from(p: FrbSoundProfile) -> Self {
        Self {
            eq_on: p.eq_on,
            eq_gains: p.eq_gains,
            eq_no_clip: p.eq_no_clip,
            tempo_on: p.tempo_on,
            speed: p.speed,
            keep_pitch: p.keep_pitch,
            transpose: p.transpose,
            reverb: p.reverb,
            room: p.room.into(),
            crossfeed: p.crossfeed.into(),
            mono: p.mono,
            balance: p.balance,
            night_mode: p.night_mode,
            normalization_enabled: p.normalization_enabled,
            target_lufs: p.target_lufs,
            ceiling_db: p.ceiling_db,
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub enum FrbSyncKind {
    Syllable,
    Word,
    Line,
    Unsynced,
}

impl From<SyncKindDto> for FrbSyncKind {
    fn from(k: SyncKindDto) -> Self {
        match k {
            SyncKindDto::Syllable => Self::Syllable,
            SyncKindDto::Word => Self::Word,
            SyncKindDto::Line => Self::Line,
            SyncKindDto::Unsynced => Self::Unsynced,
        }
    }
}

impl From<FrbSyncKind> for SyncKindDto {
    fn from(k: FrbSyncKind) -> Self {
        match k {
            FrbSyncKind::Syllable => Self::Syllable,
            FrbSyncKind::Word => Self::Word,
            FrbSyncKind::Line => Self::Line,
            FrbSyncKind::Unsynced => Self::Unsynced,
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbLyricsWord {
    pub start_ms: i64,
    pub end_ms: Option<i64>,
    pub text: String,
}

#[derive(Clone, Debug)]
pub struct FrbLyricsLine {
    pub start_ms: i64,
    pub end_ms: Option<i64>,
    pub text: String,
    pub words: Vec<FrbLyricsWord>,
    pub romanization: Option<String>,
    pub instrumental: bool,
}

#[derive(Clone, Debug)]
pub struct FrbLyricsSource {
    pub provider_key: String,
    pub sync_kind: FrbSyncKind,
    pub language: Option<String>,
    pub lines: Vec<FrbLyricsLine>,
}

impl From<LyricsSourceDto> for FrbLyricsSource {
    fn from(s: LyricsSourceDto) -> Self {
        Self {
            provider_key: s.provider_key,
            sync_kind: s.sync_kind.into(),
            language: s.language,
            lines: s
                .lines
                .into_iter()
                .map(|l| FrbLyricsLine {
                    start_ms: to_i64_saturating(l.start_ms),
                    end_ms: l.end_ms.map(to_i64_saturating),
                    text: l.text,
                    words: l
                        .words
                        .into_iter()
                        .map(|w| FrbLyricsWord {
                            start_ms: to_i64_saturating(w.start_ms),
                            end_ms: w.end_ms.map(to_i64_saturating),
                            text: w.text,
                        })
                        .collect(),
                    romanization: l.romanization,
                    instrumental: l.instrumental,
                })
                .collect(),
        }
    }
}

impl TryFrom<FrbLyricsSource> for LyricsSourceDto {
    type Error = FrbBridgeError;
    fn try_from(s: FrbLyricsSource) -> Result<Self, Self::Error> {
        let mut lines = Vec::with_capacity(s.lines.len());
        for l in s.lines {
            let mut words = Vec::with_capacity(l.words.len());
            for w in l.words {
                words.push(LyricsWordDto {
                    start_ms: to_u64(w.start_ms, "word.start_ms")?,
                    end_ms: match w.end_ms {
                        Some(v) => Some(to_u64(v, "word.end_ms")?),
                        None => None,
                    },
                    text: w.text,
                });
            }
            lines.push(LyricsLineDto {
                start_ms: to_u64(l.start_ms, "line.start_ms")?,
                end_ms: match l.end_ms {
                    Some(v) => Some(to_u64(v, "line.end_ms")?),
                    None => None,
                },
                text: l.text,
                words,
                romanization: l.romanization,
                instrumental: l.instrumental,
            });
        }
        Ok(Self {
            provider_key: s.provider_key,
            sync_kind: s.sync_kind.into(),
            language: s.language,
            lines,
        })
    }
}

#[derive(Clone, Debug)]
pub struct FrbLyricsCursor {
    pub line_index: i64,
    pub word_index: Option<i64>,
    pub progress: f32,
}

impl From<LyricsCursorDto> for FrbLyricsCursor {
    fn from(c: LyricsCursorDto) -> Self {
        Self {
            line_index: to_i64_saturating(c.line_index),
            word_index: c.word_index.map(to_i64_saturating),
            progress: c.progress,
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub enum FrbPlaylistFormat {
    Csv,
    Json,
    M3u8,
    AppleXml,
}

impl From<FrbPlaylistFormat> for PlaylistFormatDto {
    fn from(f: FrbPlaylistFormat) -> Self {
        match f {
            FrbPlaylistFormat::Csv => Self::Csv,
            FrbPlaylistFormat::Json => Self::Json,
            FrbPlaylistFormat::M3u8 => Self::M3u8,
            FrbPlaylistFormat::AppleXml => Self::AppleXml,
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbPortableTrack {
    pub title: String,
    pub artists: Vec<String>,
    pub album: Option<String>,
    pub duration_seconds: Option<u32>,
    pub video_id: Option<String>,
    pub url: Option<String>,
}

impl From<PortableTrackDto> for FrbPortableTrack {
    fn from(t: PortableTrackDto) -> Self {
        Self {
            title: t.title,
            artists: t.artists,
            album: t.album,
            duration_seconds: t.duration_seconds,
            video_id: t.video_id,
            url: t.url,
        }
    }
}

impl From<FrbPortableTrack> for PortableTrackDto {
    fn from(t: FrbPortableTrack) -> Self {
        Self {
            title: t.title,
            artists: t.artists,
            album: t.album,
            duration_seconds: t.duration_seconds,
            video_id: t.video_id,
            url: t.url,
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbPortablePlaylist {
    pub name: String,
    pub id: Option<String>,
    pub description: Option<String>,
    pub tracks: Vec<FrbPortableTrack>,
}

impl From<PortablePlaylistDto> for FrbPortablePlaylist {
    fn from(p: PortablePlaylistDto) -> Self {
        Self {
            name: p.name,
            id: p.id,
            description: p.description,
            tracks: p.tracks.into_iter().map(FrbPortableTrack::from).collect(),
        }
    }
}

impl From<FrbPortablePlaylist> for PortablePlaylistDto {
    fn from(p: FrbPortablePlaylist) -> Self {
        Self {
            name: p.name,
            id: p.id,
            description: p.description,
            tracks: p.tracks.into_iter().map(PortableTrackDto::from).collect(),
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbPlaylistImportReport {
    pub playlist: FrbPortablePlaylist,
    pub skipped_uris: i64,
    pub skipped_entries: i64,
}

impl From<PlaylistImportReportDto> for FrbPlaylistImportReport {
    fn from(r: PlaylistImportReportDto) -> Self {
        Self {
            playlist: r.playlist.into(),
            skipped_uris: to_i64_saturating(r.skipped_uris),
            skipped_entries: to_i64_saturating(r.skipped_entries),
        }
    }
}

// ---------------------------------------------------------------------------
// Exposed FRB v2 Entrypoints
// ---------------------------------------------------------------------------

#[frb(sync)]
pub fn frb_bridge_api_version() -> u32 {
    bridge_api::bridge_api_version()
}

pub fn frb_initialize(config: FrbInitConfig) -> Result<FrbSessionInfo, FrbBridgeError> {
    let info = bridge_api::initialize(BridgeInitConfigDto {
        data_dir: config.data_dir,
        local_media_dir: config.local_media_dir,
        decode_chunk_pace_ms: config.decode_chunk_pace_ms,
    })?;
    Ok(info.into())
}

pub fn frb_restore_session(cmd_id: i64) -> Result<FrbCommandAck, FrbBridgeError> {
    Ok(bridge_api::restore_session(to_u64(cmd_id, "cmd_id")?)?.into())
}

pub fn frb_get_playback_snapshot() -> Result<FrbPlaybackSnapshot, FrbBridgeError> {
    Ok(bridge_api::get_playback_snapshot()?.into())
}

pub fn frb_get_queue_snapshot() -> Result<FrbQueueSnapshot, FrbBridgeError> {
    Ok(bridge_api::get_queue_snapshot()?.into())
}

pub fn frb_observed_pcm_frames() -> Result<i64, FrbBridgeError> {
    Ok(to_i64_saturating(bridge_api::observed_pcm_frames()?))
}

pub fn frb_send_lifecycle_event(
    cmd_id: i64,
    event: FrbLifecycleEvent,
) -> Result<FrbCommandAck, FrbBridgeError> {
    Ok(bridge_api::send_lifecycle_event(to_u64(cmd_id, "cmd_id")?, event.into())?.into())
}

pub fn frb_save_session(cmd_id: i64) -> Result<FrbCommandAck, FrbBridgeError> {
    Ok(bridge_api::save_session(to_u64(cmd_id, "cmd_id")?)?.into())
}

pub fn frb_shutdown() -> Result<bool, FrbBridgeError> {
    Ok(bridge_api::shutdown()?)
}

/// Pushes bounded `FrbCoreEvent` updates into a Dart `Stream` from a dedicated background pump
/// thread. Stops cleanly when Dart cancels the stream or when the single owner shuts down.
pub fn frb_watch_events(
    sink: StreamSink<FrbCoreEvent>,
    capacity: u32,
) -> Result<(), FrbBridgeError> {
    let subscription = bridge_api::subscribe_events(capacity)?;
    thread::Builder::new()
        .name("vyn-frb-event-pump".into())
        .spawn(move || {
            while let Some(ev) = subscription.recv() {
                if sink.add(ev.into()).is_err() {
                    break;
                }
            }
        })
        .map_err(|_| FrbBridgeError {
            code: "internal_error".to_owned(),
            recoverable: true,
            detail: "failed to spawn event pump thread".to_owned(),
        })?;
    Ok(())
}

pub fn frb_play_tracks(
    cmd_id: i64,
    tracks: Vec<FrbTrack>,
    start_index: i64,
    source: FrbCommandSource,
    expected_revision: Option<i64>,
) -> Result<FrbCommandAck, FrbBridgeError> {
    let cmd_id = to_u64(cmd_id, "cmd_id")?;
    let start_index = to_u64(start_index, "start_index")?;
    let expected_revision = match expected_revision {
        Some(v) => Some(to_u64(v, "expected_revision")?),
        None => None,
    };
    let dtos: Result<Vec<TrackDto>, FrbBridgeError> =
        tracks.into_iter().map(TrackDto::try_from).collect();
    Ok(
        bridge_api::play_tracks(cmd_id, dtos?, start_index, source.into(), expected_revision)?
            .into(),
    )
}

pub fn frb_play(cmd_id: i64, source: FrbCommandSource) -> Result<FrbCommandAck, FrbBridgeError> {
    Ok(bridge_api::play(to_u64(cmd_id, "cmd_id")?, source.into())?.into())
}

pub fn frb_pause(cmd_id: i64, source: FrbCommandSource) -> Result<FrbCommandAck, FrbBridgeError> {
    Ok(bridge_api::pause(to_u64(cmd_id, "cmd_id")?, source.into())?.into())
}

pub fn frb_toggle_play_pause(
    cmd_id: i64,
    source: FrbCommandSource,
) -> Result<FrbCommandAck, FrbBridgeError> {
    Ok(bridge_api::toggle_play_pause(to_u64(cmd_id, "cmd_id")?, source.into())?.into())
}

pub fn frb_seek(
    cmd_id: i64,
    position_ms: i64,
    source: FrbCommandSource,
) -> Result<FrbCommandAck, FrbBridgeError> {
    Ok(bridge_api::seek(
        to_u64(cmd_id, "cmd_id")?,
        to_u64(position_ms, "position_ms")?,
        source.into(),
    )?
    .into())
}

pub fn frb_next_track(
    cmd_id: i64,
    source: FrbCommandSource,
) -> Result<FrbCommandAck, FrbBridgeError> {
    Ok(bridge_api::next_track(to_u64(cmd_id, "cmd_id")?, source.into())?.into())
}

pub fn frb_previous_track(
    cmd_id: i64,
    source: FrbCommandSource,
) -> Result<FrbCommandAck, FrbBridgeError> {
    Ok(bridge_api::previous_track(to_u64(cmd_id, "cmd_id")?, source.into())?.into())
}

pub fn frb_move_track(
    cmd_id: i64,
    from: i64,
    gap: i64,
    expected_revision: Option<i64>,
) -> Result<FrbCommandAck, FrbBridgeError> {
    let expected = match expected_revision {
        Some(v) => Some(to_u64(v, "expected_revision")?),
        None => None,
    };
    Ok(bridge_api::move_track(
        to_u64(cmd_id, "cmd_id")?,
        to_u64(from, "from")?,
        to_u64(gap, "gap")?,
        expected,
    )?
    .into())
}

pub fn frb_remove_track(
    cmd_id: i64,
    index: i64,
    expected_revision: Option<i64>,
) -> Result<FrbCommandAck, FrbBridgeError> {
    let expected = match expected_revision {
        Some(v) => Some(to_u64(v, "expected_revision")?),
        None => None,
    };
    Ok(
        bridge_api::remove_track(to_u64(cmd_id, "cmd_id")?, to_u64(index, "index")?, expected)?
            .into(),
    )
}

pub fn frb_set_repeat(cmd_id: i64, repeat: FrbRepeatMode) -> Result<FrbCommandAck, FrbBridgeError> {
    Ok(bridge_api::set_repeat(to_u64(cmd_id, "cmd_id")?, repeat.into())?.into())
}

pub fn frb_set_mobile_shuffle(
    cmd_id: i64,
    mode: FrbMobileShuffle,
    seed: i64,
) -> Result<FrbCommandAck, FrbBridgeError> {
    Ok(bridge_api::set_mobile_shuffle(
        to_u64(cmd_id, "cmd_id")?,
        mode.into(),
        to_u64(seed, "seed")?,
    )?
    .into())
}

pub fn frb_apply_vibe_preset(base: FrbSoundProfile, vibe: FrbVibePreset) -> FrbSoundProfile {
    bridge_api::apply_vibe_preset(base.into(), vibe.into()).into()
}

pub fn frb_remember_output_sound(
    route: FrbOutputRoute,
    profile: FrbSoundProfile,
) -> Result<(), FrbBridgeError> {
    Ok(bridge_api::remember_output_sound(
        route.into(),
        profile.into(),
    )?)
}

pub fn frb_switch_output_route(route: FrbOutputRoute) -> Result<FrbSoundProfile, FrbBridgeError> {
    Ok(bridge_api::switch_output_route(route.into())?.into())
}

pub fn frb_parse_lrc_lyrics(
    raw: String,
    language: Option<String>,
) -> Result<FrbLyricsSource, FrbBridgeError> {
    Ok(bridge_api::parse_lrc_lyrics(raw, language)?.into())
}

pub fn frb_lyrics_cursor_at(
    source: FrbLyricsSource,
    position_ms: i64,
    offset_ms: i64,
) -> Result<Option<FrbLyricsCursor>, FrbBridgeError> {
    let dto = LyricsSourceDto::try_from(source)?;
    let pos = to_u64(position_ms, "position_ms")?;
    Ok(bridge_api::lyrics_cursor_at(dto, pos, offset_ms).map(FrbLyricsCursor::from))
}

pub fn frb_export_portable_playlist(
    playlist: FrbPortablePlaylist,
    format: FrbPlaylistFormat,
) -> Result<String, FrbBridgeError> {
    Ok(bridge_api::export_portable_playlist(
        playlist.into(),
        format.into(),
    )?)
}

pub fn frb_import_portable_playlist(
    bytes: Vec<u8>,
    format: FrbPlaylistFormat,
) -> Result<FrbPlaylistImportReport, FrbBridgeError> {
    Ok(bridge_api::import_portable_playlist(bytes, format.into())?.into())
}

// ---------------------------------------------------------------------------
// Account (cookie sign-in) FRB entrypoints
// ---------------------------------------------------------------------------

#[derive(Clone, Debug)]
pub struct FrbAccountStatus {
    pub signed_in: bool,
    pub display_name: Option<String>,
    pub handle: Option<String>,
    pub account_id: Option<String>,
}

impl From<AccountStatusDto> for FrbAccountStatus {
    fn from(s: AccountStatusDto) -> Self {
        Self {
            signed_in: s.signed_in,
            display_name: s.display_name,
            handle: s.handle,
            account_id: s.account_id,
        }
    }
}

pub fn frb_sign_in_with_cookie(cookie: String) -> Result<FrbAccountStatus, FrbBridgeError> {
    Ok(bridge_api::sign_in_with_cookie(cookie)?.into())
}

pub fn frb_sign_out() -> Result<FrbAccountStatus, FrbBridgeError> {
    Ok(bridge_api::sign_out()?.into())
}

pub fn frb_account_status() -> Result<FrbAccountStatus, FrbBridgeError> {
    Ok(bridge_api::account_status()?.into())
}

// ---------------------------------------------------------------------------
// Spotify → YouTube Music transfer FRB entrypoints
// ---------------------------------------------------------------------------

#[derive(Clone, Debug)]
pub struct FrbSpotifyLibraryEntry {
    pub kind: String,
    pub id: String,
    pub name: String,
    pub owner: String,
    pub count: Option<i64>,
    pub art: Option<String>,
}

impl From<&SpotifyLibraryEntryDto> for FrbSpotifyLibraryEntry {
    fn from(e: &SpotifyLibraryEntryDto) -> Self {
        Self {
            kind: e.kind.clone(),
            id: e.id.clone(),
            name: e.name.clone(),
            owner: e.owner.clone(),
            count: e.count.map(to_i64_saturating),
            art: e.art.clone(),
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbSpotifyAccount {
    pub signed_in: bool,
    pub loading: bool,
    pub failed: Option<String>,
    pub name: Option<String>,
    pub library: Vec<FrbSpotifyLibraryEntry>,
}

impl From<SpotifyAccountDto> for FrbSpotifyAccount {
    fn from(s: SpotifyAccountDto) -> Self {
        Self {
            signed_in: s.signed_in,
            loading: s.loading,
            failed: s.failed,
            name: s.name,
            library: s.library.iter().map(FrbSpotifyLibraryEntry::from).collect(),
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbTransferDoubt {
    pub index: i64,
    pub title: String,
    pub artists: Vec<String>,
    pub art: Option<String>,
    pub candidates: Vec<FrbTrack>,
    pub videos: Vec<bool>,
    pub decision: Option<String>,
    pub pick: Option<i64>,
    pub loading: bool,
}

impl From<&TransferDoubtDto> for FrbTransferDoubt {
    fn from(d: &TransferDoubtDto) -> Self {
        Self {
            index: d.index as i64,
            title: d.title.clone(),
            artists: d.artists.clone(),
            art: d.art.clone(),
            candidates: d.candidates.iter().map(FrbTrack::from).collect(),
            videos: d.videos.clone(),
            decision: d.decision.clone(),
            pick: d.pick.map(|p| p as i64),
            loading: d.loading,
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbTransferSummary {
    pub added: i64,
    pub duplicates: i64,
    pub already: i64,
    pub playlists: Vec<String>,
    pub elapsed_secs: i64,
}

impl From<&TransferSummaryDto> for FrbTransferSummary {
    fn from(s: &TransferSummaryDto) -> Self {
        Self {
            added: s.added as i64,
            duplicates: s.duplicates as i64,
            already: s.already as i64,
            playlists: s.playlists.clone(),
            elapsed_secs: s.elapsed_secs as i64,
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbTransferJob {
    pub phase: String,
    pub failed: Option<String>,
    pub name: String,
    pub source_kind: String,
    pub source_id: String,
    pub dest_kind: String,
    pub dest_name: Option<String>,
    pub read_done: i64,
    pub read_total: i64,
    pub read_secs: Option<f32>,
    pub eta_secs: Option<i64>,
    pub found: i64,
    pub unsure: i64,
    pub missing: i64,
    pub skipped: i64,
    pub doubts: Vec<FrbTransferDoubt>,
    pub saving_done: i64,
    pub saving_total: i64,
    pub redo_done: Option<i64>,
    pub redo_total: Option<i64>,
    pub summary: Option<FrbTransferSummary>,
    pub paused: bool,
    pub art: Option<String>,
}

impl From<&TransferJobDto> for FrbTransferJob {
    fn from(j: &TransferJobDto) -> Self {
        Self {
            phase: j.phase.clone(),
            failed: j.failed.clone(),
            name: j.name.clone(),
            source_kind: j.source_kind.clone(),
            source_id: j.source_id.clone(),
            dest_kind: j.dest_kind.clone(),
            dest_name: j.dest_name.clone(),
            read_done: j.read_done as i64,
            read_total: j.read_total as i64,
            read_secs: j.read_secs,
            eta_secs: j.eta_secs.map(|e| e as i64),
            found: j.found as i64,
            unsure: j.unsure as i64,
            missing: j.missing as i64,
            skipped: j.skipped as i64,
            doubts: j.doubts.iter().map(FrbTransferDoubt::from).collect(),
            saving_done: j.saving_done as i64,
            saving_total: j.saving_total as i64,
            redo_done: j.redo_done.map(|r| r as i64),
            redo_total: j.redo_total.map(|r| r as i64),
            summary: j.summary.as_ref().map(FrbTransferSummary::from),
            paused: j.paused,
            art: j.art.clone(),
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbTransferLookup {
    pub link: String,
    pub entry: Option<FrbSpotifyLibraryEntry>,
    pub error: Option<String>,
}

impl From<TransferLookupDto> for FrbTransferLookup {
    fn from(l: TransferLookupDto) -> Self {
        Self {
            link: l.link,
            entry: l.entry.as_ref().map(FrbSpotifyLibraryEntry::from),
            error: l.error,
        }
    }
}

#[derive(Clone, Debug)]
pub struct FrbTransferResumable {
    pub source_kind: String,
    pub source_id: String,
    pub name: String,
    pub dest_kind: String,
    pub dest_name: Option<String>,
    pub searched: i64,
    pub total: i64,
}

impl From<&TransferResumableDto> for FrbTransferResumable {
    fn from(r: &TransferResumableDto) -> Self {
        Self {
            source_kind: r.source_kind.clone(),
            source_id: r.source_id.clone(),
            name: r.name.clone(),
            dest_kind: r.dest_kind.clone(),
            dest_name: r.dest_name.clone(),
            searched: r.searched as i64,
            total: r.total as i64,
        }
    }
}

pub fn frb_spotify_account() -> Result<FrbSpotifyAccount, FrbBridgeError> {
    Ok(bridge_api::spotify_account()?.into())
}

pub fn frb_spotify_set_cookie(cookie: Option<String>) -> Result<FrbSpotifyAccount, FrbBridgeError> {
    Ok(bridge_api::spotify_set_cookie(cookie)?.into())
}

pub fn frb_spotify_lookup(link: String) -> Result<Option<FrbTransferLookup>, FrbBridgeError> {
    Ok(bridge_api::spotify_lookup(link)?.map(FrbTransferLookup::from))
}

pub fn frb_transfer_start(
    source_kind: String,
    source_id: String,
    dest_kind: String,
    dest_name: Option<String>,
    resume: bool,
) -> Result<(), FrbBridgeError> {
    Ok(bridge_api::transfer_start(
        source_kind,
        source_id,
        dest_kind,
        dest_name,
        resume,
    )?)
}

pub fn frb_transfer_job() -> Result<Option<FrbTransferJob>, FrbBridgeError> {
    Ok(bridge_api::transfer_job()?.map(|j| FrbTransferJob::from(&j)))
}

pub fn frb_transfer_resumable() -> Result<Option<FrbTransferResumable>, FrbBridgeError> {
    Ok(bridge_api::transfer_resumable()?.map(|r| FrbTransferResumable::from(&r)))
}

pub fn frb_transfer_decide(
    index: i64,
    decision: String,
    pick: Option<i64>,
) -> Result<(), FrbBridgeError> {
    Ok(bridge_api::transfer_decide(
        to_u64(index, "index")?,
        decision,
        pick.map(|p| to_u64(p, "pick")).transpose()?,
    )?)
}

pub fn frb_transfer_cancel() -> Result<(), FrbBridgeError> {
    Ok(bridge_api::transfer_cancel()?)
}

pub fn frb_transfer_set_paused(paused: bool) -> Result<(), FrbBridgeError> {
    Ok(bridge_api::transfer_set_paused(paused)?)
}

pub fn frb_transfer_finish_review() -> Result<(), FrbBridgeError> {
    Ok(bridge_api::transfer_finish_review()?)
}

pub fn frb_transfer_dismiss() -> Result<(), FrbBridgeError> {
    Ok(bridge_api::transfer_dismiss()?)
}

pub fn frb_transfer_discard(source_kind: String, source_id: String) -> Result<(), FrbBridgeError> {
    Ok(bridge_api::transfer_discard(source_kind, source_id)?)
}
