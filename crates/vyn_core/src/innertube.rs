//! YouTube Music InnerTube request builders & safety guards ported from legacy
//! `src/innertube.rs` + upstream delta fixes (`#1585` absurd duration guard,
//! `#1609` exact-title search ranking boost).

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

pub const INNERTUBE_API_BASE: &str = "https://music.youtube.com/youtubei/v1";

/// Maximum sane track duration accepted from remote metadata (24 hours).
/// Upstream `#1585`: absurd durations from the server are refused instead of wrapping.
pub const MAX_VALID_DURATION_SECS: u32 = 86_400;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum InnerTubeClientKind {
    WebRemix,
    AndroidMusic,
    IosMusic,
}

impl InnerTubeClientKind {
    pub fn client_name(self) -> &'static str {
        match self {
            Self::WebRemix => "WEB_REMIX",
            Self::AndroidMusic => "ANDROID_MUSIC",
            Self::IosMusic => "IOS_MUSIC",
        }
    }

    pub fn client_version(self) -> &'static str {
        match self {
            Self::WebRemix => "1.20260101.01.00",
            Self::AndroidMusic => "7.29.52",
            Self::IosMusic => "7.29.2",
        }
    }
}

/// Builds a standard InnerTube JSON context block (zero private/third-party keys).
pub fn build_client_context(kind: InnerTubeClientKind, hl: &str, gl: &str) -> Value {
    json!({
        "client": {
            "clientName": kind.client_name(),
            "clientVersion": kind.client_version(),
            "hl": hl,
            "gl": gl,
        }
    })
}

/// Validates a server-supplied duration in seconds (`#1585`): refuses negative,
/// zero, or absurdly large values (> 24h) instead of wrapping `u32`.
pub fn parse_safe_duration_secs(raw_secs: i64) -> Option<u32> {
    if raw_secs <= 0 || raw_secs > MAX_VALID_DURATION_SECS as i64 {
        return None;
    }
    Some(raw_secs as u32)
}

/// Ranks a search result title against a query (`#1609`): exact case-insensitive
/// matches receive the highest priority score.
pub fn search_title_match_rank(query: &str, title: &str) -> u8 {
    let q = query.trim().to_lowercase();
    let t = title.trim().to_lowercase();
    if q.is_empty() || t.is_empty() {
        return 0;
    }
    if t == q {
        3
    } else if t.starts_with(&q) {
        2
    } else if t.contains(&q) {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn refuses_absurd_durations_and_ranks_exact_titles_highest() {
        assert_eq!(parse_safe_duration_secs(215), Some(215));
        assert_eq!(parse_safe_duration_secs(0), None);
        assert_eq!(parse_safe_duration_secs(-10), None);
        assert_eq!(parse_safe_duration_secs(i64::MAX), None);
        assert_eq!(parse_safe_duration_secs(100_000), None);

        assert_eq!(search_title_match_rank("Glue Song", "glue song"), 3);
        assert_eq!(search_title_match_rank("Glue", "Glue Song"), 2);
        assert_eq!(search_title_match_rank("Song", "Glue Song"), 1);
        assert_eq!(search_title_match_rank("Jazz", "Glue Song"), 0);

        let ctx = build_client_context(InnerTubeClientKind::WebRemix, "vi", "VN");
        assert_eq!(ctx["client"]["clientName"], "WEB_REMIX");
        assert_eq!(ctx["client"]["gl"], "VN");
    }
}
