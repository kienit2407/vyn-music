//! Upstream `#1500`: Remote/bridge now-playing lyrics snapshot endpoint.
//!
//! Exposes a read-only snapshot of the currently playing track's lyrics,
//! active karaoke cursor, and effective offset from the single bridge session
//! (`#![forbid(unsafe_code)]`, zero network calls).

use serde::{Deserialize, Serialize};
use vyn_core::lyrics::should_romanize;

use crate::dto::{LyricsCursorDto, LyricsSourceDto, dto_to_lyrics_source};
use crate::error::BridgeError;
use crate::runtime::active_global_session;

/// Snapshot of the currently playing track's lyrics and live karaoke cursor
/// for remote clients (e.g., Aeri Link / companion controllers, upstream `#1500`).
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct NowPlayingLyricsSnapshotDto {
    pub track_id: Option<String>,
    pub position_ms: u64,
    pub offset_ms: i64,
    pub source: Option<LyricsSourceDto>,
    pub cursor: Option<LyricsCursorDto>,
}

/// Registers or clears the active lyrics source for `track_id` on the global
/// bridge session so remote/bridge consumers can fetch a live snapshot.
pub fn set_now_playing_lyrics_source(
    track_id: String,
    source: Option<LyricsSourceDto>,
) -> Result<(), BridgeError> {
    let session = active_global_session()?;
    let domain = match source {
        Some(dto) => Some(dto_to_lyrics_source(&dto).ok_or_else(|| {
            BridgeError::invalid_argument("unrecognized lyrics provider key")
        })?),
        None => None,
    };
    session.set_active_lyrics(track_id, domain)
}

/// Returns a synchronized lyrics snapshot for the currently playing track,
/// applying `#1531` `should_romanize(...)` and the active lyrics offset.
pub fn get_now_playing_lyrics_snapshot() -> Result<NowPlayingLyricsSnapshotDto, BridgeError> {
    let session = active_global_session()?;
    let (playback, _) = session.snapshot()?;
    let Some(track) = playback.current_track else {
        return Ok(NowPlayingLyricsSnapshotDto {
            track_id: None,
            position_ms: playback.position_ms,
            offset_ms: 0,
            source: None,
            cursor: None,
        });
    };

    let cached = session.active_lyrics_for(&track.id)?;
    let Some(mut source) = cached else {
        return Ok(NowPlayingLyricsSnapshotDto {
            track_id: Some(track.id),
            position_ms: playback.position_ms,
            offset_ms: 0,
            source: None,
            cursor: None,
        });
    };

    let (offset_ms, clock_ms, keep_romanization) = session.with_lyrics_prefs(|prefs| {
        let song_offset = prefs.song_offset_ms(&track.id, source.provider);
        let clock = prefs.effective_clock_ms(
            playback.position_ms,
            &track.id,
            source.provider,
            source.sync,
        );
        let rom = should_romanize(source.language.as_deref(), &prefs.no_romanize_languages);
        (song_offset.saturating_add(prefs.global_offset_ms), clock, rom)
    })?;

    if !keep_romanization {
        for line in &mut source.lines {
            line.romanization = None;
        }
    }

    let cursor = source.cursor_at(clock_ms).map(LyricsCursorDto::from);
    Ok(NowPlayingLyricsSnapshotDto {
        track_id: Some(track.id),
        position_ms: playback.position_ms,
        offset_ms,
        source: Some(LyricsSourceDto::from(&source)),
        cursor,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::{
        initialize, parse_lrc_lyrics, play_tracks, shutdown,
    };
    use crate::dto::{BridgeInitConfigDto, CommandSourceDto, TrackDto};

    #[test]
    fn now_playing_lyrics_snapshot_exposes_active_source_and_cursor_1500() {
        let _ = shutdown();
        let dir = std::env::temp_dir().join(format!(
            "vyn_bridge_lyrics_snap_{}",
            std::process::id()
        ));
        let _ = std::fs::create_dir_all(&dir);
        let _ = initialize(BridgeInitConfigDto {
            data_dir: dir.to_string_lossy().into_owned(),
            local_media_dir: None,
            decode_chunk_pace_ms: None,
        })
        .expect("init bridge session");

        let track = TrackDto {
            id: "snap_track_1".to_owned(),
            title: "Midnight Vinyl".to_owned(),
            artists: vec![],
            album: None,
            duration_seconds: Some(180),
            thumbs: vec![],
            track_nr: None,
            plays: None,
            music_video: false,
            video: false,
            explicit: false,
            stands_for: None,
        };
        let _ = play_tracks(1, vec![track], 0, CommandSourceDto::Ui, None).expect("play");

        let parsed = parse_lrc_lyrics(
            "[00:00.00]First line\n[00:10.00]Second line\n".to_owned(),
            Some("vi".to_owned()),
        )
        .expect("parse lrc");
        set_now_playing_lyrics_source("snap_track_1".to_owned(), Some(parsed))
            .expect("set lyrics");

        let snap = get_now_playing_lyrics_snapshot().expect("get snapshot");
        assert_eq!(snap.track_id.as_deref(), Some("snap_track_1"));
        assert!(snap.source.is_some());
        assert_eq!(snap.source.as_ref().unwrap().lines.len(), 2);
        assert_eq!(snap.cursor.as_ref().map(|c| c.line_index), Some(0));

        let _ = shutdown();
        let _ = std::fs::remove_dir_all(&dir);
    }
}
