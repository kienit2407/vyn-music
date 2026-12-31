//! Last.fm & ListenBrainz scrobbling protocol core ported from legacy
//! `src/lastfm.rs` and `src/listenbrainz.rs`.
//!
//! - Zero hardcoded API keys: [LastFmConfig::from_env] reads
//!   `VYN_LASTFM_API_KEY` / `VYN_LASTFM_API_SECRET` (or `YTM_LASTFM_*`).
//! - ListenBrainz requires zero developer API keys (uses user-supplied token).

use std::collections::BTreeMap;

use md5::{Digest, Md5};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

pub const LASTFM_API_ROOT: &str = "https://ws.audioscrobbler.com/2.0/";
pub const LASTFM_MAX_BATCH: usize = 50;

pub const LISTENBRAINZ_API_ROOT: &str = "https://api.listenbrainz.org/1/";
pub const LISTENBRAINZ_MAX_BATCH: usize = 100;

/// Standard scrobble eligibility rule (Last.fm & ListenBrainz):
/// - Tracks shorter than 30 seconds never count.
/// - Counts once played at least half the track's length OR 4 minutes (240 s).
pub fn should_scrobble(played_secs: u32, duration_secs: u32) -> bool {
    if duration_secs < 30 {
        return false;
    }
    played_secs >= 240 || played_secs.saturating_mul(2) >= duration_secs
}

/// Build-time / runtime Last.fm API client credentials (never hardcoded).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LastFmConfig {
    pub api_key: String,
    pub api_secret: String,
}

impl LastFmConfig {
    /// Reads `VYN_LASTFM_API_KEY` + `VYN_LASTFM_API_SECRET` (falling back to
    /// `YTM_LASTFM_API_KEY` + `YTM_LASTFM_API_SECRET`). Returns `None` if either
    /// is unset or blank so Last.fm stays cleanly disabled.
    pub fn from_env() -> Option<Self> {
        let key = std::env::var("VYN_LASTFM_API_KEY")
            .or_else(|_| std::env::var("YTM_LASTFM_API_KEY"))
            .ok()?;
        let secret = std::env::var("VYN_LASTFM_API_SECRET")
            .or_else(|_| std::env::var("YTM_LASTFM_API_SECRET"))
            .ok()?;
        Self::new(key, secret)
    }

    pub fn new(api_key: String, api_secret: String) -> Option<Self> {
        let k = api_key.trim();
        let s = api_secret.trim();
        if k.is_empty() || s.is_empty() {
            return None;
        }
        Some(Self {
            api_key: k.to_owned(),
            api_secret: s.to_owned(),
        })
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ScrobbleRecord {
    pub artist: String,
    pub track: String,
    pub album: Option<String>,
    pub duration_secs: Option<u32>,
    pub timestamp_unix: i64,
    pub video_id: Option<String>,
}

/// Computes Last.fm MD5 `api_sig` over sorted parameter key/value pairs + `api_secret`.
pub fn sign_lastfm_params(params: &BTreeMap<String, String>, api_secret: &str) -> String {
    let mut hasher = Md5::new();
    for (k, v) in params {
        if k == "format" || k == "callback" {
            continue;
        }
        hasher.update(k.as_bytes());
        hasher.update(v.as_bytes());
    }
    hasher.update(api_secret.as_bytes());
    let digest = hasher.finalize();
    let mut out = String::with_capacity(32);
    for byte in digest {
        out.push_str(&format!("{byte:02x}"));
    }
    out
}

/// Builds signed form parameters for `track.scrobble` (capped at [LASTFM_MAX_BATCH]).
pub fn build_lastfm_scrobble_form(
    cfg: &LastFmConfig,
    session_key: &str,
    records: &[ScrobbleRecord],
) -> BTreeMap<String, String> {
    let mut params = BTreeMap::new();
    params.insert("method".to_owned(), "track.scrobble".to_owned());
    params.insert("api_key".to_owned(), cfg.api_key.clone());
    params.insert("sk".to_owned(), session_key.to_owned());
    for (i, rec) in records.iter().take(LASTFM_MAX_BATCH).enumerate() {
        params.insert(format!("artist[{i}]"), rec.artist.clone());
        params.insert(format!("track[{i}]"), rec.track.clone());
        params.insert(format!("timestamp[{i}]"), rec.timestamp_unix.to_string());
        if let Some(album) = &rec.album
            && !album.is_empty()
        {
            params.insert(format!("album[{i}]"), album.clone());
        }
        if let Some(dur) = rec.duration_secs {
            params.insert(format!("duration[{i}]"), dur.to_string());
        }
    }
    let sig = sign_lastfm_params(&params, &cfg.api_secret);
    params.insert("api_sig".to_owned(), sig);
    params.insert("format".to_owned(), "json".to_owned());
    params
}

/// Builds the ListenBrainz `submit-listens` JSON payload (`playing_now` or `import`).
pub fn build_listenbrainz_payload(records: &[ScrobbleRecord], playing_now: bool) -> Value {
    let payload: Vec<Value> = records
        .iter()
        .take(LISTENBRAINZ_MAX_BATCH)
        .map(|rec| {
            let mut meta = serde_json::Map::new();
            meta.insert("artist_name".to_owned(), json!(rec.artist));
            meta.insert("track_name".to_owned(), json!(rec.track));
            if let Some(album) = &rec.album
                && !album.is_empty()
            {
                meta.insert("release_name".to_owned(), json!(album));
            }
            if let Some(dur) = rec.duration_secs {
                meta.insert("additional_info".to_owned(), json!({ "duration": dur }));
            }
            if playing_now {
                json!({ "track_metadata": Value::Object(meta) })
            } else {
                json!({
                    "listened_at": rec.timestamp_unix,
                    "track_metadata": Value::Object(meta),
                })
            }
        })
        .collect();
    json!({
        "listen_type": if playing_now { "playing_now" } else { "import" },
        "payload": payload,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn scrobble_threshold_matches_standard() {
        assert!(!should_scrobble(25, 29));
        assert!(!should_scrobble(89, 180));
        assert!(should_scrobble(90, 180));
        assert!(should_scrobble(240, 600));
        assert!(!should_scrobble(239, 600));
    }

    #[test]
    fn lastfm_signature_and_form_generation() {
        let cfg = LastFmConfig::new("test_key".into(), "test_secret".into()).unwrap();
        let rec = ScrobbleRecord {
            artist: "Vyn Band".into(),
            track: "Midnight Study".into(),
            album: Some("Tape 1".into()),
            duration_secs: Some(210),
            timestamp_unix: 1_735_600_000,
            video_id: None,
        };
        let form = build_lastfm_scrobble_form(&cfg, "sk_123", &[rec]);
        assert_eq!(form.get("method").map(String::as_str), Some("track.scrobble"));
        assert_eq!(form.get("api_sig").map(String::len), Some(32));
        assert_eq!(form.get("format").map(String::as_str), Some("json"));
    }

    #[test]
    fn listenbrainz_payload_shape() {
        let rec = ScrobbleRecord {
            artist: "Vyn Band".into(),
            track: "Midnight Study".into(),
            album: None,
            duration_secs: Some(210),
            timestamp_unix: 1_735_600_000,
            video_id: Some("abc".into()),
        };
        let body = build_listenbrainz_payload(&[rec], false);
        assert_eq!(body["listen_type"], "import");
        assert_eq!(body["payload"][0]["listened_at"], 1_735_600_000);
        assert_eq!(body["payload"][0]["track_metadata"]["track_name"], "Midnight Study");
    }
}
