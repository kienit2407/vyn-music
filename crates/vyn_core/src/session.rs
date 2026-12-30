//! Legacy playback session wire schema; no media loading or host storage.
use crate::{model::Track, queue};

pub const SESSION_KEY: &str = "session";

/// What's saved between launches so the player picks up where it left off.
#[derive(serde::Serialize, serde::Deserialize)]
pub struct Session {
    pub queue: Vec<Track>,
    pub index: usize,
    pub position_ms: u64,
    pub duration_ms: u64,
    #[cfg(feature = "mobile-queue")]
    #[serde(default)]
    pub mobile_closed: bool,
    #[serde(default)]
    pub listened_at: u64,
    /// The song version that was playing for the current music video (or the music video
    /// for the current song): the position is its.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub playing_as: Option<Track>,
    /// Shuffled: the order to go back to, so shuffle is still on after a restart.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub unshuffled: Option<Vec<String>>,
    #[cfg(feature = "mobile-queue")]
    #[serde(default)]
    pub mobile_shuffle_mode: queue::MobileShuffle,
    #[cfg(feature = "mobile-queue")]
    #[serde(default)]
    pub mobile_shuffle_pins: Vec<String>,
    /// Shuffled: the songs Smart shuffle mixed in, which shuffle going off takes out.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub mixed: Vec<String>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub queue_radio_rows: Vec<usize>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub queue_manual_rows: Vec<usize>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub queue_joined_ids: Vec<String>,
    /// The list the queue was started from.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub list: Option<queue::QueueList>,
}

/// The state to present after decoding a session. Neither retained position nor
/// queue restoration is an instruction to start playback.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RestoreDisposition {
    Ignore,
    Paused,
    QueueOnlyClosed,
}

impl Session {
    /// Keep the original host checks in order: invalid row, hidden explicit song,
    /// then the mobile-dismissed marker. A dismissed session retains its queue
    /// and saved position but must have no selected/current playback cursor.
    pub fn restore_disposition(&self, hide_explicit: bool) -> RestoreDisposition {
        let Some(track) = self.queue.get(self.index) else {
            return RestoreDisposition::Ignore;
        };
        if hide_explicit && track.explicit {
            return RestoreDisposition::Ignore;
        }
        #[cfg(feature = "mobile-queue")]
        if self.mobile_closed {
            return RestoreDisposition::QueueOnlyClosed;
        }
        RestoreDisposition::Paused
    }
}

#[cfg(test)]
mod session_tests {
    use super::*;

    #[test]
    fn sessions_saved_before_song_versions_still_load() {
        let old = r#"{"queue":[{"id":"a","title":"A","artists":[],"album":null,"duration":null,"thumbs":[],"track_nr":null,"plays":null}],"index":0,"position_ms":5000,"duration_ms":0}"#;
        let s: Session = serde_json::from_str(old).unwrap();
        assert!(!s.queue[0].music_video && !s.queue[0].explicit && s.playing_as.is_none());
        // A song (or a session without a song version) saves as before, so an older
        // version, or a jam guest on one, reads it too.
        let saved = serde_json::to_string(&s).unwrap();
        assert!(
            !saved.contains("music_video")
                && !saved.contains("explicit")
                && !saved.contains("playing_as"),
            "{saved}"
        );
        let video = Track {
            music_video: true,
            explicit: true,
            ..s.queue[0].clone()
        };
        let back: Track = serde_json::from_str(&serde_json::to_string(&video).unwrap()).unwrap();
        assert!(back.music_video && back.explicit);
        // A song standing in for a liked video keeps that video across launches.
        assert!(!saved.contains("stands_for"), "{saved}");
        let stand_in = Track {
            stands_for: Some("u6Pr452s_2s".into()),
            ..s.queue[0].clone()
        };
        let back: Track = serde_json::from_str(&serde_json::to_string(&stand_in).unwrap()).unwrap();
        assert_eq!(back.stands_for.as_deref(), Some("u6Pr452s_2s"));
    }
}
