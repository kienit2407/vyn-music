//! Per-track and per-output audio sound profiles (EQ, tempo/vibe, reverb, stereo,
//! loudness normalization) with strict parameter bounds and legacy `mobile-song-sound.json`
//! compatibility. Pure domain state and persistence: zero GUI, audio-device, or network imports.

use std::collections::BTreeMap;
use std::f32::consts::{FRAC_PI_4, SQRT_2};
use std::fs::{self, OpenOptions};
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

/// Legacy file name used by Vyn Mobile 1.0.x for per-track sound memory.
pub const LEGACY_SONG_SOUND_FILE: &str = "mobile-song-sound.json";
/// Vyn 1.1.0 profile store file name (includes both per-track and per-output profiles).
pub const SOUND_PROFILES_FILE: &str = "sound-profiles.json";
/// Current schema version for `sound-profiles.json`.
pub const SOUND_PROFILES_SCHEMA_VERSION: u32 = 1;
/// Maximum remembered per-track sound profiles (parity with `mobile_song_sound.rs`).
pub const MAX_TRACK_PROFILES: usize = 500;
/// Maximum remembered per-output-route profiles.
pub const MAX_OUTPUT_PROFILES: usize = 64;
/// Maximum serialized store file size (2 MiB).
pub const MAX_PROFILE_FILE_BYTES: u64 = 2 * 1024 * 1024;
/// Maximum custom device label length for an output route key (in Unicode scalars).
pub const MAX_ROUTE_LABEL_CHARS: usize = 64;

pub const MIN_EQ_DB: f32 = -12.0;
pub const MAX_EQ_DB: f32 = 12.0;
pub const MIN_SPEED: f32 = 0.5;
pub const MAX_SPEED: f32 = 2.0;
pub const MAX_SEMITONES: i32 = 12;
pub const MAX_REVERB: u8 = 100;
pub const MIN_BALANCE: i8 = -100;
pub const MAX_BALANCE: i8 = 100;
pub const MIN_TARGET_LUFS: f32 = -24.0;
pub const MAX_TARGET_LUFS: f32 = -6.0;
pub const DEFAULT_TARGET_LUFS: f32 = -14.0;
pub const MIN_CEILING_DB: f32 = -6.0;
pub const MAX_CEILING_DB: f32 = 0.0;
pub const DEFAULT_CEILING_DB: f32 = -1.0;

#[inline]
fn clean_f32(value: f32, fallback: f32, min: f32, max: f32) -> f32 {
    let clamped = if value.is_finite() {
        value.clamp(min, max)
    } else {
        fallback
    };
    if clamped == 0.0 || clamped.is_subnormal() {
        0.0
    } else {
        clamped
    }
}

#[inline]
fn normalize_zero(value: f32) -> f32 {
    if value == 0.0 || value.is_subnormal() {
        0.0
    } else {
        value
    }
}

/// 11 ASCII letters, digits, `-`, or `_` (matches upstream `jam::is_video_id`).
pub fn is_video_id(id: &str) -> bool {
    id.len() == 11
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

/// Valid track identifier for per-track sound memory: YouTube 11-char ID or
/// content-addressed local track `device-audio-<64 hex>`.
pub fn is_valid_track_id(id: &str) -> bool {
    is_video_id(id)
        || id
            .strip_prefix("device-audio-")
            .is_some_and(|hex| hex.len() == 64 && hex.bytes().all(|b| b.is_ascii_hexdigit()))
}

/// Lowest transpose semitones achievable at `speed` with `keep_pitch` (exact parity with
/// `src/audio/tempo.rs::lowest_semitones`).
pub fn lowest_semitones(speed: f32, keep_pitch: bool) -> i32 {
    if !keep_pitch {
        return -MAX_SEMITONES;
    }
    let speed = clean_f32(speed, 1.0, MIN_SPEED, MAX_SPEED);
    let lowest = (12.0 * (speed / MAX_SPEED).log2() - 0.05).ceil() as i32;
    lowest.clamp(-MAX_SEMITONES, 0)
}

/// Reverb room preset (keys match `mobile_song_sound.rs`: `"room" | "hall" | "big_hall"`).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RoomPreset {
    #[default]
    Room,
    Hall,
    BigHall,
}

impl RoomPreset {
    pub const fn key(self) -> &'static str {
        match self {
            Self::Room => "room",
            Self::Hall => "hall",
            Self::BigHall => "big_hall",
        }
    }

    pub fn from_key(key: &str) -> Self {
        match key {
            "hall" => Self::Hall,
            "big_hall" => Self::BigHall,
            _ => Self::Room,
        }
    }
}

/// Bauer stereophonic-to-binaural headphone crossfeed preset (parity with `src/audio/stereo.rs`).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CrossfeedPreset {
    #[default]
    Off,
    Light,
    Medium,
    Strong,
}

impl CrossfeedPreset {
    pub const ALL: [Self; 4] = [Self::Off, Self::Light, Self::Medium, Self::Strong];

    pub const fn key(self) -> &'static str {
        match self {
            Self::Off => "off",
            Self::Light => "light",
            Self::Medium => "medium",
            Self::Strong => "strong",
        }
    }

    pub fn from_key(key: &str) -> Self {
        match key {
            "light" => Self::Light,
            "medium" => Self::Medium,
            "strong" => Self::Strong,
            _ => Self::Off,
        }
    }
}

/// Stereo shaping parameters (crossfeed, mono downmix, L/R balance).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct StereoProfile {
    #[serde(default)]
    pub crossfeed: CrossfeedPreset,
    #[serde(default)]
    pub mono: bool,
    /// `-100` (all left) to `100` (all right).
    #[serde(default)]
    pub balance: i8,
}

impl StereoProfile {
    pub fn bounded(mut self) -> Self {
        self.balance = self.balance.clamp(MIN_BALANCE, MAX_BALANCE);
        self
    }

    /// Constant-power left/right gain pair matching `src/audio/stereo.rs::balance_gains`.
    pub fn balance_gains(self) -> [f32; 2] {
        let balance = self.balance.clamp(MIN_BALANCE, MAX_BALANCE);
        if balance == 0 {
            return [1.0, 1.0];
        }
        let pan = balance as f32 / 100.0;
        let t = (pan.clamp(-1.0, 1.0) + 1.0) * FRAC_PI_4;
        [
            clean_f32((SQRT_2 * t.cos()).max(0.0), 1.0, 0.0, SQRT_2),
            clean_f32((SQRT_2 * t.sin()).max(0.0), 1.0, 0.0, SQRT_2),
        ]
    }

    /// Deterministic stereo frame helper (mono fold + constant-power balance, overflow/NaN-safe,
    /// `-0.0`-free) for synthetic audio verification.
    pub fn apply_frame(self, frame: [f32; 2]) -> [f32; 2] {
        if !frame[0].is_finite() || !frame[1].is_finite() {
            return [0.0, 0.0];
        }
        let [l, r] = if self.mono {
            // Avoid overflow when inputs are near f32::MAX.
            let mid = 0.5 * frame[0] + 0.5 * frame[1];
            [mid, mid]
        } else {
            frame
        };
        let [gl, gr] = self.balance_gains();
        let out = [l * gl, r * gr];
        if out[0].is_finite() && out[1].is_finite() {
            [normalize_zero(out[0]), normalize_zero(out[1])]
        } else {
            [0.0, 0.0]
        }
    }
}

/// Loudness normalization target and limiter ceiling.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct NormalizationConfig {
    #[serde(default)]
    pub enabled: bool,
    #[serde(default = "default_target_lufs")]
    pub target_lufs: f32,
    #[serde(default = "default_ceiling_db")]
    pub ceiling_db: f32,
}

const fn default_target_lufs() -> f32 {
    DEFAULT_TARGET_LUFS
}

const fn default_ceiling_db() -> f32 {
    DEFAULT_CEILING_DB
}

impl Default for NormalizationConfig {
    fn default() -> Self {
        Self {
            enabled: false,
            target_lufs: DEFAULT_TARGET_LUFS,
            ceiling_db: DEFAULT_CEILING_DB,
        }
    }
}

impl NormalizationConfig {
    pub fn bounded(mut self) -> Self {
        self.target_lufs = clean_f32(
            self.target_lufs,
            DEFAULT_TARGET_LUFS,
            MIN_TARGET_LUFS,
            MAX_TARGET_LUFS,
        );
        self.ceiling_db = clean_f32(
            self.ceiling_db,
            DEFAULT_CEILING_DB,
            MIN_CEILING_DB,
            MAX_CEILING_DB,
        );
        self
    }
}

/// Full bounded audio sound profile for global default, output route, or active playback.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SoundProfile {
    #[serde(default)]
    pub eq_on: bool,
    #[serde(default)]
    pub eq_gains: [f32; 10],
    #[serde(default = "default_true")]
    pub eq_no_clip: bool,
    #[serde(default)]
    pub tempo_on: bool,
    #[serde(default = "default_speed")]
    pub speed: f32,
    #[serde(default = "default_true")]
    pub keep_pitch: bool,
    #[serde(default)]
    pub transpose: i32,
    #[serde(default)]
    pub reverb: u8,
    #[serde(default)]
    pub room: RoomPreset,
    #[serde(default)]
    pub stereo: StereoProfile,
    #[serde(default)]
    pub night_mode: bool,
    #[serde(default)]
    pub normalization: NormalizationConfig,
}

const fn default_true() -> bool {
    true
}

const fn default_speed() -> f32 {
    1.0
}

impl Default for SoundProfile {
    fn default() -> Self {
        Self {
            eq_on: false,
            eq_gains: [0.0; 10],
            eq_no_clip: true,
            tempo_on: false,
            speed: 1.0,
            keep_pitch: true,
            transpose: 0,
            reverb: 0,
            room: RoomPreset::Room,
            stereo: StereoProfile::default(),
            night_mode: false,
            normalization: NormalizationConfig::default(),
        }
    }
}

impl SoundProfile {
    /// Clamps every parameter to safe, finite DSP ranges.
    pub fn bounded(mut self) -> Self {
        self.eq_gains = self
            .eq_gains
            .map(|g| clean_f32(g, 0.0, MIN_EQ_DB, MAX_EQ_DB));
        self.speed = clean_f32(self.speed, 1.0, MIN_SPEED, MAX_SPEED);
        self.transpose = self
            .transpose
            .clamp(-MAX_SEMITONES, MAX_SEMITONES)
            .max(lowest_semitones(self.speed, self.keep_pitch));
        self.reverb = self.reverb.min(MAX_REVERB);
        self.stereo = self.stereo.bounded();
        self.normalization = self.normalization.bounded();
        self
    }

    /// Effective `(speed, keep_pitch, transpose)` applied to playback.
    /// In a Jam session or when `tempo_on` is disabled, playback runs at normal speed and 0 semitones.
    pub fn effective_tempo(&self, in_jam: bool) -> (f32, bool, i32) {
        let bounded = self.clone().bounded();
        if in_jam || !bounded.tempo_on {
            (1.0, bounded.keep_pitch, 0)
        } else {
            (bounded.speed, bounded.keep_pitch, bounded.transpose)
        }
    }
}

/// Real bounded speed/pitch/reverb vibe presets (exact parity with `mobile_song_sound.rs`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum VibePreset {
    Normal,
    Slowed,
    Daycore,
    Nightcore,
    SpedUp,
}

impl VibePreset {
    pub const ALL: [Self; 5] = [
        Self::Normal,
        Self::Slowed,
        Self::Daycore,
        Self::Nightcore,
        Self::SpedUp,
    ];

    /// Applies vibe tempo/reverb/room without touching EQ, stereo, night mode, or normalization.
    pub fn apply(self, mut profile: SoundProfile) -> SoundProfile {
        profile.tempo_on = true;
        profile.transpose = 0;
        (
            profile.speed,
            profile.keep_pitch,
            profile.reverb,
            profile.room,
        ) = match self {
            Self::Normal => (1.0, true, 0, RoomPreset::Room),
            Self::Slowed => (0.85, false, 55, RoomPreset::Hall),
            Self::Daycore => (0.75, false, 65, RoomPreset::BigHall),
            Self::Nightcore => (1.25, false, 0, RoomPreset::Room),
            Self::SpedUp => (1.15, true, 10, RoomPreset::Room),
        };
        profile.bounded()
    }
}

/// Audio output route identity for per-output EQ/stereo profiles (e.g. Speaker vs Bluetooth headset).
#[derive(Clone, Debug, Default, PartialEq, Eq, Hash)]
pub enum OutputRouteKey {
    #[default]
    Speaker,
    WiredHeadphones,
    Bluetooth(String),
    AirPlay,
    Cast,
    Other(String),
}

fn sanitize_route_label(raw: &str) -> String {
    // Filter control chars, truncate to MAX_ROUTE_LABEL_CHARS, then trim so the key is
    // strictly idempotent across `storage_key()` -> `from_storage_key()` -> `storage_key()`.
    let filtered: String = raw
        .chars()
        .filter(|c| !c.is_control())
        .map(|c| if c == ':' { '_' } else { c })
        .collect();
    let truncated: String = filtered
        .trim()
        .chars()
        .take(MAX_ROUTE_LABEL_CHARS)
        .collect();
    let final_label = truncated.trim();
    if final_label.is_empty() {
        "default".to_owned()
    } else {
        final_label.to_ascii_lowercase()
    }
}

impl OutputRouteKey {
    /// Canonical, idempotent storage key (`from_storage_key(k)?.storage_key() == k`).
    pub fn storage_key(&self) -> String {
        match self {
            Self::Speaker => "speaker".to_owned(),
            Self::WiredHeadphones => "wired".to_owned(),
            Self::Bluetooth(name) => format!("bt:{}", sanitize_route_label(name)),
            Self::AirPlay => "airplay".to_owned(),
            Self::Cast => "cast".to_owned(),
            Self::Other(name) => format!("other:{}", sanitize_route_label(name)),
        }
    }

    pub fn from_storage_key(key: &str) -> Option<Self> {
        let key = key.trim();
        match key {
            "speaker" => Some(Self::Speaker),
            "wired" => Some(Self::WiredHeadphones),
            "airplay" => Some(Self::AirPlay),
            "cast" => Some(Self::Cast),
            _ => {
                if let Some(rest) = key.strip_prefix("bt:") {
                    Some(Self::Bluetooth(sanitize_route_label(rest)))
                } else if let Some(rest) = key.strip_prefix("other:") {
                    Some(Self::Other(sanitize_route_label(rest)))
                } else {
                    None
                }
            }
        }
    }
}

/// Saved tempo/reverb effects sub-block matching legacy `mobile-song-sound.json`.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SavedEffects {
    pub tempo_on: bool,
    pub speed: f32,
    pub keep_pitch: bool,
    pub transpose: i32,
    pub reverb: u8,
    pub room: String,
}

impl SavedEffects {
    pub fn from_profile(profile: &SoundProfile) -> Self {
        let b = profile.clone().bounded();
        Self {
            tempo_on: b.tempo_on,
            speed: b.speed,
            keep_pitch: b.keep_pitch,
            transpose: b.transpose,
            reverb: b.reverb,
            room: b.room.key().to_owned(),
        }
    }

    pub fn apply(&self, profile: &mut SoundProfile) {
        profile.tempo_on = self.tempo_on;
        profile.speed = self.speed;
        profile.keep_pitch = self.keep_pitch;
        profile.transpose = self.transpose;
        profile.reverb = self.reverb;
        profile.room = RoomPreset::from_key(&self.room);
    }
}

/// Legacy-compatible per-track saved sound entry.
/// Earlier mobile versions saved only `{on, gains, no_clip}`; missing `effects` keeps the
/// listener's usual tempo/reverb, and missing `stereo` keeps the route's stereo settings.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SavedTrackSound {
    pub on: bool,
    pub gains: [f32; 10],
    pub no_clip: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub effects: Option<SavedEffects>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub stereo: Option<StereoProfile>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub night_mode: Option<bool>,
}

impl SavedTrackSound {
    pub fn from_profile(profile: &SoundProfile) -> Self {
        let b = profile.clone().bounded();
        Self {
            on: b.eq_on,
            gains: b.eq_gains,
            no_clip: b.eq_no_clip,
            effects: Some(SavedEffects::from_profile(&b)),
            stereo: Some(b.stereo),
            night_mode: Some(b.night_mode),
        }
    }

    pub fn bounded(mut self) -> Self {
        self.gains = self.gains.map(|g| clean_f32(g, 0.0, MIN_EQ_DB, MAX_EQ_DB));
        if let Some(effects) = &self.effects {
            let mut probe = SoundProfile::default();
            effects.apply(&mut probe);
            self.effects = Some(SavedEffects::from_profile(&probe.bounded()));
        }
        if let Some(stereo) = self.stereo {
            self.stereo = Some(stereo.bounded());
        }
        self
    }

    pub fn apply(&self, mut base: SoundProfile) -> SoundProfile {
        base.eq_on = self.on;
        base.eq_gains = self.gains;
        base.eq_no_clip = self.no_clip;
        if let Some(effects) = &self.effects {
            effects.apply(&mut base);
        }
        if let Some(stereo) = self.stereo {
            base.stereo = stereo;
        }
        if let Some(night_mode) = self.night_mode {
            base.night_mode = night_mode;
        }
        base.bounded()
    }
}

#[derive(Debug, PartialEq, Eq)]
pub enum SoundStoreError {
    InvalidTrackId,
    TrackLimitReached,
    OutputLimitReached,
    FileTooLarge,
    UnsafePath,
    UnsupportedVersion(u32),
    MalformedData,
    Io(io::ErrorKind),
}

impl std::fmt::Display for SoundStoreError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::InvalidTrackId => f.write_str("invalid track identifier"),
            Self::TrackLimitReached => f.write_str("remembered per-track profile limit reached"),
            Self::OutputLimitReached => f.write_str("remembered per-output profile limit reached"),
            Self::FileTooLarge => f.write_str("sound profile store exceeds size limit"),
            Self::UnsafePath => f.write_str("sound profile store path is not a regular file"),
            Self::UnsupportedVersion(v) => {
                write!(f, "unsupported sound profile schema version: {v}")
            }
            Self::MalformedData => f.write_str("malformed sound profile data"),
            Self::Io(kind) => write!(f, "sound profile I/O error: {kind:?}"),
        }
    }
}

impl std::error::Error for SoundStoreError {}

impl From<io::Error> for SoundStoreError {
    fn from(err: io::Error) -> Self {
        Self::Io(err.kind())
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct PersistedStore {
    version: u32,
    #[serde(default)]
    per_track: BTreeMap<String, SavedTrackSound>,
    #[serde(default)]
    per_output: BTreeMap<String, SoundProfile>,
}

/// Manages device-local per-track and per-output audio sound profiles with baseline
/// restoration when entering/leaving tracks, switching output routes, or joining Jam sessions.
#[derive(Clone, Debug, Default)]
pub struct SoundProfileStore {
    per_track: BTreeMap<String, SavedTrackSound>,
    per_output: BTreeMap<String, SoundProfile>,
    current_route: OutputRouteKey,
    current_track: Option<String>,
    baseline: Option<SoundProfile>,
    overriding: bool,
    in_jam: bool,
}

impl SoundProfileStore {
    pub fn new() -> Self {
        Self::default()
    }

    /// Loads the 1.1.0 store (`sound-profiles.json`) if present, otherwise falls back to
    /// reading legacy 1.0.x `mobile-song-sound.json` so existing per-song memory survives upgrade.
    pub fn load_from_dir(dir: &Path) -> Result<Self, SoundStoreError> {
        let modern_path = dir.join(SOUND_PROFILES_FILE);
        if path_exists_no_follow(&modern_path)? {
            let bytes = read_bounded_regular(&modern_path)?;
            return Self::from_json_bytes(&bytes);
        }
        let legacy_path = dir.join(LEGACY_SONG_SOUND_FILE);
        if path_exists_no_follow(&legacy_path)? {
            let bytes = read_bounded_regular(&legacy_path)?;
            return Self::from_legacy_json_bytes(&bytes);
        }
        Ok(Self::new())
    }

    /// Parses a 1.1.0 `sound-profiles.json` payload. Rejects unknown schema versions or
    /// unknown root fields so future schemas are never silently overwritten.
    pub fn from_json_bytes(bytes: &[u8]) -> Result<Self, SoundStoreError> {
        if bytes.len() as u64 > MAX_PROFILE_FILE_BYTES {
            return Err(SoundStoreError::FileTooLarge);
        }
        let raw: PersistedStore =
            serde_json::from_slice(bytes).map_err(|_| SoundStoreError::MalformedData)?;
        if raw.version != SOUND_PROFILES_SCHEMA_VERSION {
            return Err(SoundStoreError::UnsupportedVersion(raw.version));
        }

        let per_track = raw
            .per_track
            .into_iter()
            .filter(|(id, _)| is_valid_track_id(id))
            .take(MAX_TRACK_PROFILES)
            .map(|(id, s)| (id, s.bounded()))
            .collect();

        // Deduplicate canonical route keys before enforcing MAX_OUTPUT_PROFILES.
        let mut per_output = BTreeMap::new();
        for (raw_key, profile) in raw.per_output {
            let Some(route) = OutputRouteKey::from_storage_key(&raw_key) else {
                continue;
            };
            let canonical = route.storage_key();
            if !per_output.contains_key(&canonical) && per_output.len() >= MAX_OUTPUT_PROFILES {
                continue;
            }
            per_output.insert(canonical, profile.bounded());
        }

        Ok(Self {
            per_track,
            per_output,
            ..Self::default()
        })
    }

    /// Parses a legacy 1.0.x `mobile-song-sound.json` map (`{track_id: SavedTrackSound}`).
    pub fn from_legacy_json_bytes(bytes: &[u8]) -> Result<Self, SoundStoreError> {
        if bytes.len() as u64 > MAX_PROFILE_FILE_BYTES {
            return Err(SoundStoreError::FileTooLarge);
        }
        let raw: BTreeMap<String, SavedTrackSound> =
            serde_json::from_slice(bytes).map_err(|_| SoundStoreError::MalformedData)?;
        Ok(Self {
            per_track: raw
                .into_iter()
                .filter(|(id, _)| is_valid_track_id(id))
                .take(MAX_TRACK_PROFILES)
                .map(|(id, s)| (id, s.bounded()))
                .collect(),
            ..Self::default()
        })
    }

    pub fn track_count(&self) -> usize {
        self.per_track.len()
    }

    pub fn output_count(&self) -> usize {
        self.per_output.len()
    }

    pub fn has_track(&self, id: &str) -> bool {
        self.per_track.contains_key(id)
    }

    pub fn output_profile(&self, route: &OutputRouteKey) -> Option<&SoundProfile> {
        self.per_output.get(&route.storage_key())
    }

    pub fn current_route(&self) -> &OutputRouteKey {
        &self.current_route
    }

    /// Resolves the effective profile for `(route, track_id)` on top of `global_usual`.
    /// Priority: `global_usual` -> `per_output[route]` -> `per_track[track_id]` (disabled in Jam).
    pub fn resolve(
        &self,
        global_usual: &SoundProfile,
        route: &OutputRouteKey,
        track_id: Option<&str>,
        in_jam: bool,
    ) -> SoundProfile {
        let base = self
            .per_output
            .get(&route.storage_key())
            .cloned()
            .unwrap_or_else(|| global_usual.clone())
            .bounded();
        if in_jam {
            return base;
        }
        if let Some(saved) = track_id.and_then(|id| self.per_track.get(id)) {
            saved.apply(base)
        } else {
            base
        }
    }

    /// Recovers the listener's usual profile before an active per-track override was applied.
    pub fn usual(&self, live: &SoundProfile) -> SoundProfile {
        let mut usual = live.clone().bounded();
        if let Some(base) = self.baseline.as_ref().filter(|_| self.overriding) {
            usual.eq_on = base.eq_on;
            usual.eq_gains = base.eq_gains;
            usual.eq_no_clip = base.eq_no_clip;
            if let Some(saved) = self
                .current_track
                .as_ref()
                .and_then(|id| self.per_track.get(id))
            {
                if saved.effects.is_some() {
                    SavedEffects::from_profile(base).apply(&mut usual);
                }
                if saved.stereo.is_some() {
                    usual.stereo = base.stereo;
                }
                if saved.night_mode.is_some() {
                    usual.night_mode = base.night_mode;
                }
            }
        }
        usual.bounded()
    }

    /// Enters `track_id` on `route`, updating baseline to the active route's profile and
    /// layering any per-track override (disabled in Jam).
    pub fn enter_track_on_route(
        &mut self,
        route: &OutputRouteKey,
        track_id: &str,
        global_usual: &SoundProfile,
        in_jam: bool,
    ) -> SoundProfile {
        let route_base = self
            .per_output
            .get(&route.storage_key())
            .cloned()
            .unwrap_or_else(|| global_usual.clone())
            .bounded();
        self.current_route = route.clone();
        self.current_track = Some(track_id.to_owned());
        self.in_jam = in_jam;
        self.baseline = Some(route_base.clone());
        let saved = if in_jam {
            None
        } else {
            self.per_track.get(track_id)
        };
        self.overriding = saved.is_some();
        saved.map_or(route_base.clone(), |s| s.apply(route_base))
    }

    /// Switches the active output route mid-track (e.g. Speaker -> Bluetooth), updating the
    /// baseline to the new route and re-applying any active per-track override cleanly.
    pub fn switch_route(
        &mut self,
        route: &OutputRouteKey,
        global_usual: &SoundProfile,
    ) -> SoundProfile {
        let route_base = self
            .per_output
            .get(&route.storage_key())
            .cloned()
            .unwrap_or_else(|| global_usual.clone())
            .bounded();
        self.current_route = route.clone();
        self.baseline = Some(route_base.clone());
        if self.in_jam {
            self.overriding = false;
            return route_base;
        }
        if let Some(saved) = self
            .current_track
            .as_deref()
            .and_then(|id| self.per_track.get(id))
        {
            self.overriding = true;
            saved.apply(route_base)
        } else {
            self.overriding = false;
            route_base
        }
    }

    /// Route-agnostic track entry (parity with legacy `mobile_song_sound.rs::Store::enter`).
    pub fn enter_track(
        &mut self,
        track_id: &str,
        live: &SoundProfile,
        in_jam: bool,
    ) -> SoundProfile {
        let wants_override = !in_jam && self.per_track.contains_key(track_id);
        if self.current_track.as_deref() == Some(track_id)
            && self.overriding == wants_override
            && self.in_jam == in_jam
        {
            return live.clone().bounded();
        }
        let usual = self.usual(live);
        self.current_track = Some(track_id.to_owned());
        self.in_jam = in_jam;
        self.baseline = Some(usual.clone());
        let saved = if in_jam {
            None
        } else {
            self.per_track.get(track_id)
        };
        self.overriding = saved.is_some();
        saved.map_or(usual.clone(), |s| s.apply(usual))
    }

    /// Leaves the active track and restores the listener's usual (or active route) profile.
    pub fn leave_track(&mut self, live: &SoundProfile) -> SoundProfile {
        let usual = self.usual(live);
        self.current_track = None;
        self.baseline = None;
        self.overriding = false;
        self.in_jam = false;
        usual
    }

    /// Persists a per-track profile atomically; on write failure in-memory state is unchanged.
    /// Does not corrupt active-session tracking when called for a non-current track or during Jam.
    pub fn remember_track(
        &mut self,
        dir: &Path,
        track_id: &str,
        profile: &SoundProfile,
    ) -> Result<(), SoundStoreError> {
        if !is_valid_track_id(track_id) {
            return Err(SoundStoreError::InvalidTrackId);
        }
        let mut next_tracks = self.per_track.clone();
        if !next_tracks.contains_key(track_id) && next_tracks.len() >= MAX_TRACK_PROFILES {
            return Err(SoundStoreError::TrackLimitReached);
        }
        next_tracks.insert(track_id.to_owned(), SavedTrackSound::from_profile(profile));
        persist_store(dir, &next_tracks, &self.per_output)?;
        self.per_track = next_tracks;
        if self.current_track.as_deref() == Some(track_id) && !self.in_jam {
            if self.baseline.is_none() {
                self.baseline = Some(profile.clone().bounded());
            }
            self.overriding = true;
        }
        Ok(())
    }

    /// Forgets a per-track profile atomically and returns the restored usual profile when active.
    /// No disk write occurs if `track_id` was not remembered.
    pub fn forget_track(
        &mut self,
        dir: &Path,
        track_id: &str,
        live: &SoundProfile,
    ) -> Result<SoundProfile, SoundStoreError> {
        if !self.per_track.contains_key(track_id) {
            return Ok(live.clone().bounded());
        }
        let usual = self.usual(live);
        let mut next_tracks = self.per_track.clone();
        next_tracks.remove(track_id);
        persist_store(dir, &next_tracks, &self.per_output)?;
        self.per_track = next_tracks;
        if self.current_track.as_deref() == Some(track_id) {
            self.overriding = false;
            self.baseline = Some(usual.clone());
            Ok(usual)
        } else {
            Ok(live.clone().bounded())
        }
    }

    /// Persists a per-output-route profile atomically (e.g. Speaker vs Bluetooth device).
    pub fn remember_output(
        &mut self,
        dir: &Path,
        route: &OutputRouteKey,
        profile: &SoundProfile,
    ) -> Result<(), SoundStoreError> {
        let key = route.storage_key();
        let mut next_outputs = self.per_output.clone();
        if !next_outputs.contains_key(&key) && next_outputs.len() >= MAX_OUTPUT_PROFILES {
            return Err(SoundStoreError::OutputLimitReached);
        }
        next_outputs.insert(key, profile.clone().bounded());
        persist_store(dir, &self.per_track, &next_outputs)?;
        self.per_output = next_outputs;
        Ok(())
    }

    /// Removes a per-output-route profile atomically.
    pub fn forget_output(
        &mut self,
        dir: &Path,
        route: &OutputRouteKey,
    ) -> Result<bool, SoundStoreError> {
        let key = route.storage_key();
        let mut next_outputs = self.per_output.clone();
        let removed = next_outputs.remove(&key).is_some();
        if removed {
            persist_store(dir, &self.per_track, &next_outputs)?;
            self.per_output = next_outputs;
        }
        Ok(removed)
    }
}

struct OwnedTemp {
    path: PathBuf,
    armed: bool,
}

impl OwnedTemp {
    fn new(path: PathBuf) -> Self {
        Self { path, armed: true }
    }

    fn disarm(&mut self) {
        self.armed = false;
    }
}

impl Drop for OwnedTemp {
    fn drop(&mut self) {
        if self.armed {
            let _ = fs::remove_file(&self.path);
        }
    }
}

fn path_exists_no_follow(path: &Path) -> Result<bool, SoundStoreError> {
    match fs::symlink_metadata(path) {
        Ok(meta) => {
            if meta.file_type().is_symlink() || !meta.file_type().is_file() {
                Err(SoundStoreError::UnsafePath)
            } else {
                Ok(true)
            }
        }
        Err(err) if err.kind() == io::ErrorKind::NotFound => Ok(false),
        Err(err) => Err(SoundStoreError::from(err)),
    }
}

fn read_bounded_regular(path: &Path) -> Result<Vec<u8>, SoundStoreError> {
    let meta = fs::symlink_metadata(path)?;
    if meta.file_type().is_symlink() || !meta.file_type().is_file() {
        return Err(SoundStoreError::UnsafePath);
    }
    if meta.len() > MAX_PROFILE_FILE_BYTES {
        return Err(SoundStoreError::FileTooLarge);
    }
    let file = fs::File::open(path)?;
    let opened_meta = file.metadata()?;
    if !opened_meta.is_file() {
        return Err(SoundStoreError::UnsafePath);
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::MetadataExt;
        if meta.dev() != opened_meta.dev() || meta.ino() != opened_meta.ino() {
            return Err(SoundStoreError::UnsafePath);
        }
    }
    if opened_meta.len() > MAX_PROFILE_FILE_BYTES {
        return Err(SoundStoreError::FileTooLarge);
    }
    let mut buf = Vec::with_capacity(opened_meta.len() as usize);
    file.take(MAX_PROFILE_FILE_BYTES + 1)
        .read_to_end(&mut buf)?;
    if buf.len() as u64 > MAX_PROFILE_FILE_BYTES {
        return Err(SoundStoreError::FileTooLarge);
    }
    Ok(buf)
}

fn sync_parent_best_effort(dir: &Path) {
    #[cfg(unix)]
    {
        if let Ok(d) = fs::File::open(dir) {
            let _ = d.sync_all();
        }
    }
    #[cfg(not(unix))]
    {
        let _ = dir;
    }
}

fn persist_store(
    dir: &Path,
    per_track: &BTreeMap<String, SavedTrackSound>,
    per_output: &BTreeMap<String, SoundProfile>,
) -> Result<(), SoundStoreError> {
    let payload = PersistedStore {
        version: SOUND_PROFILES_SCHEMA_VERSION,
        per_track: per_track.clone(),
        per_output: per_output.clone(),
    };
    let bytes = serde_json::to_vec(&payload).map_err(|_| SoundStoreError::MalformedData)?;
    if bytes.len() as u64 > MAX_PROFILE_FILE_BYTES {
        return Err(SoundStoreError::FileTooLarge);
    }
    let path = dir.join(SOUND_PROFILES_FILE);
    let _ = path_exists_no_follow(&path)?;
    let tmp = dir.join(format!(".vyn-sound-{}.tmp", uuid::Uuid::new_v4()));

    let mut opts = OpenOptions::new();
    opts.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        opts.mode(0o600);
    }
    let mut file = opts.open(&tmp)?;
    // Arm RAII cleanup ONLY after create_new succeeded so we never delete an unrelated file.
    let mut guard = OwnedTemp::new(tmp.clone());
    file.write_all(&bytes)?;
    file.sync_all()?;
    drop(file);
    let _ = path_exists_no_follow(&path)?;
    fs::rename(&tmp, &path)?;
    guard.disarm();
    sync_parent_best_effort(dir);
    Ok(())
}
