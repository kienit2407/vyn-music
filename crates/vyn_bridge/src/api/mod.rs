//! Public language-neutral bridge API grouped by domain (Core, Player, Queue, Audio,
//! Lyrics, Playlist IO, Events) per `MIGRATION_PLAN.md` §4.1 and `BRIDGE_CONTRACT.md`.

use std::path::PathBuf;

use vyn_core::lyrics::{
    MAX_OFFSET_MS, language_base, parse_lrc as core_parse_lrc, parse_plain as core_parse_plain,
};
use vyn_core::model::Track;
use vyn_core::playback::{Command, CommandSource, MediaVariant, SleepTimer};
use vyn_core::playlist_io::{
    PortablePlaylist, export_csv, export_json, export_m3u8, import_apple_xml, import_csv,
    import_json, import_m3u8,
};
use vyn_core::queue::{MobileShuffle, Repeat};
use vyn_core::sound_profile::{OutputRouteKey, SoundProfile, VibePreset};

use crate::dto::{
    BRIDGE_API_VERSION, AccountStatusDto, BridgeInitConfigDto, CommandAckDto, CommandSourceDto,
    LifecycleEventDto, LyricsCursorDto, LyricsSourceDto, MediaVariantDto, MobileShuffleDto,
    OutputRouteDto, PlaybackSnapshotDto, PlaylistFormatDto, PlaylistImportReportDto,
    PortablePlaylistDto, QueueSnapshotDto, RepeatModeDto, SessionInfoDto, SleepTimerDto,
    SoundProfileDto, TrackDto, VibePresetDto, dto_to_lyrics_source, lyrics_set_select_dto,
};
use crate::error::{BridgeError, BridgeErrorCode};
use crate::runtime::{
    BridgeEventStream, active_global_session, init_global_session, shutdown_global_session,
};

/// Lossless `u64 -> usize` conversion safe on 32-bit `armeabi-v7a` Android targets.
#[inline]
fn to_usize(value: u64, field: &'static str) -> Result<usize, BridgeError> {
    usize::try_from(value)
        .map_err(|_| BridgeError::invalid_argument(format!("{field} exceeds platform index range")))
}

// ---------------------------------------------------------------------------
// Core lifecycle API
// ---------------------------------------------------------------------------

pub fn bridge_api_version() -> u32 {
    BRIDGE_API_VERSION
}

pub fn initialize(config: BridgeInitConfigDto) -> Result<SessionInfoDto, BridgeError> {
    init_global_session(
        &config.data_dir,
        config.local_media_dir.map(PathBuf::from),
        config.decode_chunk_pace_ms,
    )
}

pub fn restore_session(cmd_id: u64) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    let ack = session.send_command(cmd_id, CommandSource::System, None, Command::RestoreSession)?;
    Ok(ack.into())
}

pub fn get_playback_snapshot() -> Result<PlaybackSnapshotDto, BridgeError> {
    let session = active_global_session()?;
    let (playback, _) = session.snapshot()?;
    Ok(PlaybackSnapshotDto::from(&playback))
}

pub fn get_queue_snapshot() -> Result<QueueSnapshotDto, BridgeError> {
    let session = active_global_session()?;
    let (_, queue) = session.snapshot()?;
    Ok(QueueSnapshotDto::from(&queue))
}

pub fn observed_pcm_frames() -> Result<u64, BridgeError> {
    let session = active_global_session()?;
    Ok(session.observed_pcm_frames())
}

pub fn send_lifecycle_event(
    cmd_id: u64,
    event: LifecycleEventDto,
) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    let ack = session.send_command(
        cmd_id,
        CommandSource::System,
        None,
        Command::Lifecycle(event.into()),
    )?;
    Ok(ack.into())
}

pub fn tick(cmd_id: u64) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    let ack = session.send_command(cmd_id, CommandSource::System, None, Command::Tick)?;
    Ok(ack.into())
}

pub fn save_session(cmd_id: u64) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    let ack = session.send_command(cmd_id, CommandSource::System, None, Command::SaveSession)?;
    Ok(ack.into())
}

pub fn shutdown() -> Result<bool, BridgeError> {
    shutdown_global_session()
}

pub fn subscribe_events(capacity: u32) -> Result<BridgeEventStream, BridgeError> {
    let session = active_global_session()?;
    session.subscribe(capacity as usize)
}

// ---------------------------------------------------------------------------
// Account (cookie sign-in) API
// ---------------------------------------------------------------------------

fn account_error_to_bridge(err: vyn_core::account::AccountError) -> BridgeError {
    match err {
        vyn_core::account::AccountError::Io(_) => BridgeError::new(
            BridgeErrorCode::StorageError,
            true,
            "account session storage failure",
        ),
        other => BridgeError::invalid_argument(other.to_string()),
    }
}

/// Signs in with a harvested/pasted Google `Cookie` header (Aeri-style
/// webview-cookie flow). Persists the session inside the bridge data dir.
pub fn sign_in_with_cookie(cookie: String) -> Result<AccountStatusDto, BridgeError> {
    let session = active_global_session()?;
    let account =
        vyn_core::account::session_from_cookie(&cookie).map_err(account_error_to_bridge)?;
    vyn_core::account::save(session.data_dir(), &account).map_err(account_error_to_bridge)?;
    Ok(AccountStatusDto {
        signed_in: account.signed_in,
        display_name: account.display_name,
        handle: account.handle,
        account_id: Some(account.account_id),
    })
}

/// Clears the persisted cookie session (idempotent).
pub fn sign_out() -> Result<AccountStatusDto, BridgeError> {
    let session = active_global_session()?;
    vyn_core::account::clear(session.data_dir()).map_err(account_error_to_bridge)?;
    Ok(AccountStatusDto {
        signed_in: false,
        display_name: None,
        handle: None,
        account_id: None,
    })
}

/// Returns the persisted account session, or the signed-out view.
pub fn account_status() -> Result<AccountStatusDto, BridgeError> {
    let session = active_global_session()?;
    match vyn_core::account::load(session.data_dir()).map_err(account_error_to_bridge)? {
        Some(account) => Ok(AccountStatusDto {
            signed_in: account.signed_in,
            display_name: account.display_name,
            handle: account.handle,
            account_id: Some(account.account_id),
        }),
        None => Ok(AccountStatusDto {
            signed_in: false,
            display_name: None,
            handle: None,
            account_id: None,
        }),
    }
}

// ---------------------------------------------------------------------------
// Player transport & controls API
// ---------------------------------------------------------------------------

pub fn play_tracks(
    cmd_id: u64,
    tracks: Vec<TrackDto>,
    start_index: u64,
    source: CommandSourceDto,
    expected_revision: Option<u64>,
) -> Result<CommandAckDto, BridgeError> {
    let start_index = to_usize(start_index, "start_index")?;
    let session = active_global_session()?;
    let domain_tracks: Vec<Track> = tracks.into_iter().map(Track::from).collect();
    let ack = session.send_command(
        cmd_id,
        source.into(),
        expected_revision,
        Command::PlayTracks {
            tracks: domain_tracks,
            start_index,
            list: None,
        },
    )?;
    Ok(ack.into())
}

pub fn play(cmd_id: u64, source: CommandSourceDto) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(cmd_id, source.into(), None, Command::Play)?
        .into())
}

pub fn pause(cmd_id: u64, source: CommandSourceDto) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(cmd_id, source.into(), None, Command::Pause)?
        .into())
}

pub fn toggle_play_pause(
    cmd_id: u64,
    source: CommandSourceDto,
) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(cmd_id, source.into(), None, Command::TogglePlayPause)?
        .into())
}

pub fn seek(
    cmd_id: u64,
    position_ms: u64,
    source: CommandSourceDto,
) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(cmd_id, source.into(), None, Command::Seek { position_ms })?
        .into())
}

pub fn next_track(cmd_id: u64, source: CommandSourceDto) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(cmd_id, source.into(), None, Command::Next)?
        .into())
}

pub fn previous_track(cmd_id: u64, source: CommandSourceDto) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(cmd_id, source.into(), None, Command::Previous)?
        .into())
}

pub fn jump_to_index(
    cmd_id: u64,
    index: u64,
    source: CommandSourceDto,
) -> Result<CommandAckDto, BridgeError> {
    let index = to_usize(index, "index")?;
    let session = active_global_session()?;
    Ok(session
        .send_command(cmd_id, source.into(), None, Command::JumpToIndex { index })?
        .into())
}

pub fn set_media_variant(
    cmd_id: u64,
    variant: MediaVariantDto,
    alternate_track: Option<TrackDto>,
    offset_ms: i64,
) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(
            cmd_id,
            CommandSource::Ui,
            None,
            Command::SetMediaVariant {
                variant: MediaVariant::from(variant),
                alternate_track: alternate_track.map(Track::from),
                offset_ms,
            },
        )?
        .into())
}

pub fn set_volume(cmd_id: u64, volume: f32) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(
            cmd_id,
            CommandSource::Ui,
            None,
            Command::SetVolume { volume },
        )?
        .into())
}

pub fn set_rate(cmd_id: u64, rate: f32) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(cmd_id, CommandSource::Ui, None, Command::SetRate { rate })?
        .into())
}

pub fn set_crossfade_ms(cmd_id: u64, crossfade_ms: u64) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(
            cmd_id,
            CommandSource::Ui,
            None,
            Command::SetCrossfadeMs { crossfade_ms },
        )?
        .into())
}

pub fn set_ab_loop_start(cmd_id: u64, position_ms: u64) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(
            cmd_id,
            CommandSource::Ui,
            None,
            Command::SetAbLoopStart { position_ms },
        )?
        .into())
}

pub fn set_ab_loop_end(cmd_id: u64, position_ms: u64) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(
            cmd_id,
            CommandSource::Ui,
            None,
            Command::SetAbLoopEnd { position_ms },
        )?
        .into())
}

pub fn clear_ab_loop(cmd_id: u64) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(cmd_id, CommandSource::Ui, None, Command::ClearAbLoop)?
        .into())
}

pub fn set_sleep_timer(cmd_id: u64, timer: SleepTimerDto) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(
            cmd_id,
            CommandSource::Ui,
            None,
            Command::SetSleepTimer {
                timer: SleepTimer::from(timer),
            },
        )?
        .into())
}

// ---------------------------------------------------------------------------
// Queue & Radio API
// ---------------------------------------------------------------------------

pub fn queue_next(cmd_id: u64, track: TrackDto) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(
            cmd_id,
            CommandSource::Ui,
            None,
            Command::QueueNext {
                track: Track::from(track),
            },
        )?
        .into())
}

pub fn add_to_queue(cmd_id: u64, track: TrackDto) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(
            cmd_id,
            CommandSource::Ui,
            None,
            Command::AddToQueue {
                track: Track::from(track),
            },
        )?
        .into())
}

pub fn move_track(
    cmd_id: u64,
    from: u64,
    gap: u64,
    expected_revision: Option<u64>,
) -> Result<CommandAckDto, BridgeError> {
    let from = to_usize(from, "from")?;
    let gap = to_usize(gap, "gap")?;
    let session = active_global_session()?;
    Ok(session
        .send_command(
            cmd_id,
            CommandSource::Ui,
            expected_revision,
            Command::MoveTrack { from, gap },
        )?
        .into())
}

pub fn remove_track(
    cmd_id: u64,
    index: u64,
    expected_revision: Option<u64>,
) -> Result<CommandAckDto, BridgeError> {
    let index = to_usize(index, "index")?;
    let session = active_global_session()?;
    Ok(session
        .send_command(
            cmd_id,
            CommandSource::Ui,
            expected_revision,
            Command::RemoveTrack { index },
        )?
        .into())
}

pub fn set_repeat(cmd_id: u64, repeat: RepeatModeDto) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(
            cmd_id,
            CommandSource::Ui,
            None,
            Command::SetRepeat {
                repeat: Repeat::from(repeat),
            },
        )?
        .into())
}

pub fn toggle_shuffle(cmd_id: u64) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(cmd_id, CommandSource::Ui, None, Command::ToggleShuffle)?
        .into())
}

pub fn set_mobile_shuffle(
    cmd_id: u64,
    mode: MobileShuffleDto,
    seed: u64,
) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(
            cmd_id,
            CommandSource::Ui,
            None,
            Command::SetMobileShuffle {
                mode: MobileShuffle::from(mode),
                seed,
            },
        )?
        .into())
}

pub fn start_radio(
    cmd_id: u64,
    ask_id: u64,
    seed: TrackDto,
    keep_current: bool,
) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(
            cmd_id,
            CommandSource::Ui,
            None,
            Command::StartRadio {
                ask_id,
                seed: Track::from(seed),
                keep_current,
            },
        )?
        .into())
}

pub fn apply_radio(
    cmd_id: u64,
    ask_id: u64,
    seed_id: String,
    tracks: Vec<TrackDto>,
) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(
            cmd_id,
            CommandSource::System,
            None,
            Command::ApplyRadio {
                ask_id,
                seed: seed_id,
                tracks: tracks.into_iter().map(Track::from).collect(),
            },
        )?
        .into())
}

pub fn fail_radio(cmd_id: u64, ask_id: u64) -> Result<CommandAckDto, BridgeError> {
    let session = active_global_session()?;
    Ok(session
        .send_command(
            cmd_id,
            CommandSource::System,
            None,
            Command::FailRadio { ask_id },
        )?
        .into())
}

// ---------------------------------------------------------------------------
// Sound Profile & Output Route API
// ---------------------------------------------------------------------------

pub fn get_effective_sound_profile(
    route: OutputRouteDto,
    track_id: Option<String>,
    in_jam: bool,
) -> Result<SoundProfileDto, BridgeError> {
    let session = active_global_session()?;
    let key = OutputRouteKey::from(route);
    let profile = session.effective_sound_profile(&key, track_id.as_deref(), in_jam)?;
    Ok(SoundProfileDto::from(&profile))
}

pub fn apply_vibe_preset(base: SoundProfileDto, vibe: VibePresetDto) -> SoundProfileDto {
    let applied = VibePreset::from(vibe).apply(SoundProfile::from(base));
    SoundProfileDto::from(&applied)
}

pub fn set_usual_sound_profile(profile: SoundProfileDto) -> Result<SoundProfileDto, BridgeError> {
    let session = active_global_session()?;
    let updated = session.set_usual_sound(SoundProfile::from(profile))?;
    Ok(SoundProfileDto::from(&updated))
}

pub fn switch_output_route(route: OutputRouteDto) -> Result<SoundProfileDto, BridgeError> {
    let session = active_global_session()?;
    let key = OutputRouteKey::from(route);
    let effective = session.switch_output_route(&key)?;
    Ok(SoundProfileDto::from(&effective))
}

pub fn remember_track_sound(track_id: String, profile: SoundProfileDto) -> Result<(), BridgeError> {
    let session = active_global_session()?;
    session.remember_track_sound(&track_id, &SoundProfile::from(profile))
}

pub fn forget_track_sound(
    track_id: String,
    live: SoundProfileDto,
) -> Result<SoundProfileDto, BridgeError> {
    let session = active_global_session()?;
    let restored = session.forget_track_sound(&track_id, &SoundProfile::from(live))?;
    Ok(SoundProfileDto::from(&restored))
}

pub fn remember_output_sound(
    route: OutputRouteDto,
    profile: SoundProfileDto,
) -> Result<(), BridgeError> {
    let session = active_global_session()?;
    session.remember_output_sound(&OutputRouteKey::from(route), &SoundProfile::from(profile))
}

pub fn forget_output_sound(route: OutputRouteDto) -> Result<bool, BridgeError> {
    let session = active_global_session()?;
    session.forget_output_sound(&OutputRouteKey::from(route))
}

// ---------------------------------------------------------------------------
// Timed Lyrics API
// ---------------------------------------------------------------------------

pub fn parse_lrc_lyrics(
    raw: String,
    language: Option<String>,
) -> Result<LyricsSourceDto, BridgeError> {
    let mut parsed = core_parse_lrc(&raw)
        .map_err(|err| BridgeError::invalid_argument(format!("lrc parse error: {err:?}")))?;
    if let Some(normalized) = language.as_deref().and_then(language_base) {
        parsed.language = Some(normalized);
    }
    Ok(LyricsSourceDto::from(&parsed))
}

pub fn parse_plain_lyrics(
    raw: String,
    language: Option<String>,
) -> Result<LyricsSourceDto, BridgeError> {
    let parsed = core_parse_plain(&raw, language.as_deref())
        .map_err(|err| BridgeError::invalid_argument(format!("plain lyrics error: {err:?}")))?;
    Ok(LyricsSourceDto::from(&parsed))
}

pub fn select_lyrics_source(
    sources: Vec<LyricsSourceDto>,
    track_id: String,
) -> Result<Option<LyricsSourceDto>, BridgeError> {
    let session = active_global_session()?;
    session.with_lyrics_prefs(|prefs| lyrics_set_select_dto(&sources, &track_id, prefs))
}

pub fn lyrics_cursor_at(
    source: LyricsSourceDto,
    position_ms: u64,
    offset_ms: i64,
) -> Option<LyricsCursorDto> {
    let domain = dto_to_lyrics_source(&source)?;
    let clamped = offset_ms.clamp(-MAX_OFFSET_MS, MAX_OFFSET_MS);
    let clock_ms = if clamped >= 0 {
        position_ms.saturating_sub(clamped as u64)
    } else {
        position_ms.saturating_add(clamped.unsigned_abs())
    };
    domain.cursor_at(clock_ms).map(LyricsCursorDto::from)
}

pub fn get_lyrics_offset_ms(track_id: String, provider_key: String) -> Result<i64, BridgeError> {
    let session = active_global_session()?;
    session.lyrics_offset_ms(&track_id, &provider_key)
}

pub fn set_lyrics_offset_ms(
    track_id: String,
    provider_key: String,
    offset_ms: i64,
) -> Result<(), BridgeError> {
    let session = active_global_session()?;
    session.set_lyrics_offset_ms(&track_id, &provider_key, offset_ms)
}

// ---------------------------------------------------------------------------
// Portable Playlist IO API (metadata-only, zero network/path leakage)
// ---------------------------------------------------------------------------

pub fn export_portable_playlist(
    playlist: PortablePlaylistDto,
    format: PlaylistFormatDto,
) -> Result<String, BridgeError> {
    let domain = PortablePlaylist::from(playlist);
    match format {
        PlaylistFormatDto::Csv => export_csv(&domain.tracks).map_err(BridgeError::from),
        PlaylistFormatDto::Json => export_json(&domain).map_err(BridgeError::from),
        PlaylistFormatDto::M3u8 => export_m3u8(&domain).map_err(BridgeError::from),
        PlaylistFormatDto::AppleXml => Err(BridgeError::invalid_argument(
            "Apple XML export is unsupported; use CSV, JSON, or M3U8",
        )),
    }
}

pub fn import_portable_playlist(
    bytes: Vec<u8>,
    format: PlaylistFormatDto,
) -> Result<PlaylistImportReportDto, BridgeError> {
    let report = match format {
        PlaylistFormatDto::Csv => import_csv(&bytes)?,
        PlaylistFormatDto::Json => import_json(&bytes)?,
        PlaylistFormatDto::M3u8 => import_m3u8(&bytes)?,
        PlaylistFormatDto::AppleXml => import_apple_xml(&bytes)?,
    };
    Ok(PlaylistImportReportDto::from(report))
}

// ---------------------------------------------------------------------------
// Advanced Services Bridge API (SongRec Recognition, Casting, Scrobble,
// SponsorBlock, Link Resolver, InnerTube Guards)
// ---------------------------------------------------------------------------

/// Computes a SongRec 0.8.2 Shazam v5 identify request JSON from 16 kHz mono PCM samples.
pub fn recognize_build_shazam_request(
    samples_16khz: Vec<f32>,
    now_epoch_ms: u64,
) -> Result<vyn_core::recognize::ShazamIdentifyRequest, BridgeError> {
    if samples_16khz.is_empty() {
        return Err(BridgeError::invalid_argument(
            "samples_16khz must not be empty",
        ));
    }
    let sig = vyn_core::recognize::Signature::from_samples(&samples_16khz);
    Ok(vyn_core::recognize::build_identify_request(
        &sig,
        now_epoch_ms,
    ))
}

/// Computes 24-bar FFT spectrum levels for live recognition UI feedback.
pub fn recognize_meter_bars(samples: Vec<f32>, sample_rate: u32) -> Option<Vec<f32>> {
    vyn_core::recognize::Meter::default()
        .bars(&samples, sample_rate)
        .map(|arr| arr.to_vec())
}

/// Checks whether Last.fm API credentials (`VYN_LASTFM_API_KEY` + `VYN_LASTFM_API_SECRET`)
/// are configured in the environment.
pub fn lastfm_is_configured() -> bool {
    vyn_core::scrobble::LastFmConfig::from_env().is_some()
}

/// Builds the privacy-preserving SponsorBlock SHA-256 prefix lookup URL.
pub fn sponsorblock_lookup_url(video_id: String) -> String {
    vyn_core::sponsorblock::build_skip_segments_url(&video_id)
}

/// Parses a YouTube / YouTube Music URL into a canonical [vyn_core::link_resolver::ParsedMediaLink].
pub fn parse_media_link(raw_url: String) -> Option<vyn_core::link_resolver::ParsedMediaLink> {
    vyn_core::link_resolver::parse_media_link(&raw_url)
}

/// Upstream `#1500`: Remote/bridge now-playing lyrics snapshot endpoints.
pub use crate::lyrics_snapshot::{
    NowPlayingLyricsSnapshotDto, get_now_playing_lyrics_snapshot, set_now_playing_lyrics_source,
};

// ---------------------------------------------------------------------------
// Spotify → YouTube Music transfer API
// ---------------------------------------------------------------------------

use std::sync::{Arc, Mutex as StdMutex};

use vyn_core::spotify::Source as SpotifySource;
use vyn_core::transfer::{Decision, Dest, Transfer};
use vyn_core::ytmapi::Api;

use crate::dto::{
    SpotifyAccountDto, SpotifyLibraryEntryDto, TransferJobDto, TransferLookupDto,
    TransferResumableDto,
};

/// The one transfer engine, kept per data dir so a session reopen starts clean.
static TRANSFER_SLOT: StdMutex<Option<(String, Arc<Transfer>)>> = StdMutex::new(None);

fn transfer_engine() -> Result<Arc<Transfer>, BridgeError> {
    let session = active_global_session()?;
    let data_dir = session.data_dir().to_path_buf();
    let key = data_dir.display().to_string();
    let mut slot = TRANSFER_SLOT.lock().unwrap_or_else(|e| e.into_inner());
    if let Some((k, engine)) = slot.as_ref() {
        if *k == key {
            return Ok(engine.clone());
        }
    }
    let api = Arc::new(Api::new(&data_dir));
    // The UI polls `transfer_job`; the wake callback only needs to not panic.
    let engine = Transfer::new(&data_dir, api, Arc::new(|| {}));
    *slot = Some((key, engine.clone()));
    Ok(engine)
}

/// The Spotify sign-in state and library; reads the library on first call.
pub fn spotify_account() -> Result<SpotifyAccountDto, BridgeError> {
    let engine = transfer_engine()?;
    engine.ensure_account();
    Ok(SpotifyAccountDto::from(&engine.account_state()))
}

/// Save (or clear, with `None`) the Spotify `sp_dc` cookie and reload the account.
pub fn spotify_set_cookie(cookie: Option<String>) -> Result<SpotifyAccountDto, BridgeError> {
    let engine = transfer_engine()?;
    engine.set_cookie(cookie);
    Ok(SpotifyAccountDto::from(&engine.account_state()))
}

/// Look up a pasted playlist link; `None` while still loading.
pub fn spotify_lookup(link: String) -> Result<Option<TransferLookupDto>, BridgeError> {
    let engine = transfer_engine()?;
    engine.look_up(&link);
    Ok(engine.lookup().map(|(link, result)| TransferLookupDto {
        link,
        entry: result
            .as_ref()
            .and_then(|r| r.as_ref().ok())
            .map(SpotifyLibraryEntryDto::from),
        error: result
            .as_ref()
            .and_then(|r| r.as_ref().err())
            .cloned(),
    }))
}

/// Start a transfer. `source_kind` is `"playlist"` or `"liked"`; `dest_kind` the same,
/// with `dest_name` the new playlist's name when the destination is a playlist.
pub fn transfer_start(
    source_kind: String,
    source_id: String,
    dest_kind: String,
    dest_name: Option<String>,
    resume: bool,
) -> Result<(), BridgeError> {
    let engine = transfer_engine()?;
    let source = if source_kind == "liked" {
        SpotifySource::Liked
    } else {
        SpotifySource::Playlist(source_id)
    };
    let dest = if dest_kind == "liked" {
        Dest::Liked
    } else {
        Dest::Playlist(dest_name.unwrap_or_default())
    };
    engine.start(source, dest, resume);
    Ok(())
}

/// The running or finished transfer, or `None` when there is none.
pub fn transfer_job() -> Result<Option<TransferJobDto>, BridgeError> {
    let engine = transfer_engine()?;
    Ok(engine.job().map(|j| TransferJobDto::from(&j)))
}

/// A stopped transfer from an earlier run that can be resumed.
pub fn transfer_resumable() -> Result<Option<TransferResumableDto>, BridgeError> {
    let engine = transfer_engine()?;
    Ok(engine.resumable().map(|r| TransferResumableDto::from(&r)))
}

/// Record a review decision: `"keep"`, `"pick"` (with `pick`), or `"skip"`.
pub fn transfer_decide(index: u64, decision: String, pick: Option<u64>) -> Result<(), BridgeError> {
    let engine = transfer_engine()?;
    let decision = match decision.as_str() {
        "keep" => Decision::Keep,
        "skip" => Decision::Skip,
        "pick" => Decision::Pick(pick.unwrap_or(0) as usize),
        other => {
            return Err(BridgeError::invalid_argument(format!(
                "unknown transfer decision {other}"
            )))
        }
    };
    engine.decide(index as usize, decision);
    Ok(())
}

/// Stop the transfer and forget its progress.
pub fn transfer_cancel() -> Result<(), BridgeError> {
    transfer_engine()?.cancel();
    Ok(())
}

/// Pause or resume the transfer.
pub fn transfer_set_paused(paused: bool) -> Result<(), BridgeError> {
    transfer_engine()?.set_paused(paused);
    Ok(())
}

/// Keep the current picks for every song not reviewed yet.
pub fn transfer_finish_review() -> Result<(), BridgeError> {
    transfer_engine()?.finish_review();
    Ok(())
}

/// Close a finished or failed transfer, back to the start screen.
pub fn transfer_dismiss() -> Result<(), BridgeError> {
    transfer_engine()?.dismiss();
    Ok(())
}

/// Throw away a stopped transfer's saved progress.
pub fn transfer_discard(source_kind: String, source_id: String) -> Result<(), BridgeError> {
    let engine = transfer_engine()?;
    let source = if source_kind == "liked" {
        SpotifySource::Liked
    } else {
        SpotifySource::Playlist(source_id)
    };
    engine.discard_saved(&source);
    Ok(())
}
