//! Shazam's discovery v5 match protocol (pure request builder & response parser).
//!
//! Follows SongRec 0.8.2 (`src/core/fingerprinting/communication.rs`),
//! copyright marin-m and the SongRec contributors, https://github.com/marin-m/SongRec,
//! licensed under the GNU GPL v3.

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use super::signature::Signature;

/// What Shazam heard.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Heard {
    pub title: String,
    /// All artists in one line (e.g. "Rihanna Feat. Calvin Harris").
    pub artist: String,
}

pub const SHAZAM_USER_AGENT: &str =
    "Dalvik/2.1.0 (Linux; U; Android 6.0.1; SM-G920F Build/MMB29K)";

/// Default cooldown in seconds when Shazam returns HTTP 429 without Retry-After.
pub const COOL_DOWN_SECS: u64 = 60;

/// Serialized HTTP POST request for Shazam v5 discovery endpoint.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ShazamIdentifyRequest {
    pub url: String,
    pub user_agent: String,
    pub content_language: String,
    pub body_json: String,
    pub sample_ms: u32,
    pub peak_count: usize,
}

/// Builds a ready-to-send Shazam v5 identify POST request from a computed [Signature].
pub fn build_identify_request(sig: &Signature, now_epoch_ms: u64) -> ShazamIdentifyRequest {
    let body = json!({
        "geolocation": { "altitude": 300, "latitude": 45, "longitude": 2 },
        "signature": {
            "samplems": sig.duration_ms(),
            "timestamp": now_epoch_ms,
            "uri": sig.to_uri(),
        },
        "timestamp": now_epoch_ms,
        "timezone": "Europe/Paris",
    });
    let url = format!(
        "https://amp.shazam.com/discovery/v5/en/US/android/-/tag/{}/{}?sync=true&webv3=true&sampling=true&connected=&shazamapiversion=v3&sharehub=true&video=v3",
        uuid::Uuid::new_v4().to_string().to_uppercase(),
        uuid::Uuid::new_v4(),
    );
    ShazamIdentifyRequest {
        url,
        user_agent: SHAZAM_USER_AGENT.to_owned(),
        content_language: "en_US".to_owned(),
        body_json: body.to_string(),
        sample_ms: sig.duration_ms(),
        peak_count: sig.peaks(),
    }
}

/// Parses a Shazam JSON response into a verified [Heard] match or `None`.
pub fn parse_shazam_response(v: &Value) -> Option<Heard> {
    let t = &v["track"];
    let title = t["title"].as_str()?.trim();
    if title.is_empty() {
        return None;
    }
    Some(Heard {
        title: title.to_owned(),
        artist: t["subtitle"].as_str().unwrap_or_default().trim().to_owned(),
    })
}

/// Parses an untrusted `Retry-After` header into bounded cooldown seconds (max 3600s).
pub fn parse_retry_after_secs(header_value: Option<&str>) -> u64 {
    header_value
        .and_then(|s| s.trim().parse::<u64>().ok())
        .map_or(COOL_DOWN_SECS, |s| s.clamp(1, 3600))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_the_track_or_none() {
        let v = json!({
            "matches": [{}],
            "track": {"title": "Glue Song", "subtitle": "beabadoobee"}
        });
        let h = parse_shazam_response(&v).unwrap();
        assert_eq!(h.title, "Glue Song");
        assert_eq!(h.artist, "beabadoobee");
        assert!(parse_shazam_response(&json!({"matches": [], "retryms": 6000})).is_none());
        assert!(parse_shazam_response(&json!({"track": {"title": "   "}})).is_none());
    }

    #[test]
    fn builds_valid_shazam_request_and_clamps_retry_after() {
        let sig = Signature::from_samples(&vec![0.0; 16_000]);
        let req = build_identify_request(&sig, 1_735_600_000_000);
        assert!(req.url.starts_with("https://amp.shazam.com/discovery/v5/en/US/android/-/tag/"));
        assert_eq!(req.sample_ms, 1000);
        let parsed: Value = serde_json::from_str(&req.body_json).unwrap();
        assert!(
            parsed["signature"]["uri"]
                .as_str()
                .unwrap()
                .starts_with("data:audio/vnd.shazam.sig;base64,")
        );
        assert_eq!(parse_retry_after_secs(None), COOL_DOWN_SECS);
        assert_eq!(parse_retry_after_secs(Some("120")), 120);
        assert_eq!(parse_retry_after_secs(Some("999999")), 3600);
    }
}
