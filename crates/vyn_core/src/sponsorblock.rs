//! SponsorBlock (`sponsor.ajay.app`) privacy-preserving prefix lookup & segment
//! parser ported from legacy `src/sponsorblock.rs`.
//!
//! Uses only the first 4 hex digits of SHA-256(video_id) so the remote API
//! never learns which exact track is playing. Zero API keys required.

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

pub const SPONSORBLOCK_API: &str = "https://sponsor.ajay.app/api/skipSegments";
pub const SPONSORBLOCK_CATEGORIES: &str =
    r#"["music_offtopic","sponsor","selfpromo","interaction"]"#;

/// A segment in seconds into a music video marked to skip during playback.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Segment {
    pub start: f64,
    pub end: f64,
    /// Length of the cut it was marked on, in seconds; 0 when unknown.
    pub video_duration: f64,
}

impl Segment {
    /// Whether this segment was marked on a cut matching `duration` (in seconds).
    pub fn fits(&self, duration: f64) -> bool {
        self.video_duration <= 0.0 || (self.video_duration - duration).abs() < 3.0
    }
}

/// Returns the first 4 lowercase hex chars of SHA-256(`video_id`).
pub fn hash_prefix(video_id: &str) -> String {
    let hash = Sha256::digest(video_id.as_bytes());
    format!("{:02x}{:02x}", hash[0], hash[1])
}

/// Builds the privacy-preserving SponsorBlock GET URL for `video_id`.
pub fn build_skip_segments_url(video_id: &str) -> String {
    let prefix = hash_prefix(video_id);
    format!(
        "{SPONSORBLOCK_API}/{prefix}?categories=%5B%22music_offtopic%22%2C%22sponsor%22%2C%22selfpromo%22%2C%22interaction%22%5D&actionType=skip"
    )
}

#[derive(Deserialize)]
struct RawVideo {
    #[serde(rename = "videoID")]
    video_id: String,
    segments: Vec<RawSegment>,
}

#[derive(Deserialize)]
struct RawSegment {
    segment: [f64; 2],
    #[serde(rename = "actionType")]
    action: String,
    #[serde(rename = "videoDuration", default)]
    duration: f64,
}

/// Parses SponsorBlock JSON response and returns sorted valid skip segments for `video_id`.
pub fn parse_skip_segments(video_id: &str, body_json: &str) -> Result<Vec<Segment>, serde_json::Error> {
    let videos: Vec<RawVideo> = serde_json::from_str(body_json)?;
    let mut out: Vec<Segment> = videos
        .into_iter()
        .filter(|v| v.video_id == video_id)
        .flat_map(|v| v.segments)
        .filter(|s| s.action == "skip" && s.segment[1] > s.segment[0] + 0.5)
        .map(|s| Segment {
            start: s.segment[0],
            end: s.segment[1],
            video_duration: s.duration,
        })
        .collect();
    out.sort_by(|a, b| a.start.total_cmp(&b.start));
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn privacy_prefix_and_segment_parsing() {
        let url = build_skip_segments_url("dQw4w9WgXcQ");
        assert!(url.starts_with("https://sponsor.ajay.app/api/skipSegments/"));
        assert!(!url.contains("dQw4w9WgXcQ"));

        let json = r#"[
          {"videoID": "other", "segments": [{"segment": [0.0, 10.0], "actionType": "skip", "videoDuration": 212.0}]},
          {"videoID": "dQw4w9WgXcQ", "segments": [
            {"segment": [180.0, 200.0], "actionType": "skip", "videoDuration": 212.0},
            {"segment": [0.0, 0.2], "actionType": "skip", "videoDuration": 212.0},
            {"segment": [5.0, 18.0], "actionType": "skip", "videoDuration": 212.0},
            {"segment": [20.0, 30.0], "actionType": "mute", "videoDuration": 212.0}
          ]}
        ]"#;
        let segs = parse_skip_segments("dQw4w9WgXcQ", json).unwrap();
        assert_eq!(segs.len(), 2);
        assert_eq!(segs[0].start, 5.0);
        assert_eq!(segs[1].start, 180.0);
        assert!(segs[0].fits(213.0));
        assert!(!segs[0].fits(250.0));
    }
}
