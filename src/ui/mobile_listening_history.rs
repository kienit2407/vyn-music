//! Device listening history; this never uses an account history or sends a request.
use std::{fs, io::{self, Write}, path::Path};

use crate::model::{Link, Track};

const FILE: &str = "mobile-listening-history.json";
const LIMIT: usize = 250;
const MAX_FILE: u64 = 4 * 1024 * 1024;
// Observe the engine clock, rather than a smooth UI clock or an unconfirmed tap.
const CONFIRMED_MS: u64 = 250;

pub(super) fn device_audio(id: &str) -> bool {
    id.strip_prefix(crate::downloads::local_import::PREFIX)
        .is_some_and(|hash| hash.len() == 64 && hash.bytes().all(|b| b.is_ascii_hexdigit()))
}

fn recordable_id(id: &str) -> bool {
    device_audio(id) || crate::jam::is_video_id(id)
}

#[derive(Default)]
struct Confirmation {
    handled: Option<u64>,
    watched: Option<(u64, u64, u64)>,
}

impl Confirmation {
    fn needs(&self, generation: u64) -> bool {
        generation != 0 && self.handled != Some(generation)
    }

    fn observe(&mut self, generation: u64, allowed: bool, position_ms: u64, seek_token: u64, seeking: bool) -> bool {
        if !self.needs(generation) {
            return false;
        }
        if !allowed {
            // Do not turn an account play into a device-history entry after logout.
            self.handled = Some(generation);
            self.watched = None;
            return false;
        }
        // A completed seek can acknowledge between UI frames. Its token still
        // changes, so a jump in the decoder clock must earn fresh progress.
        let baseline = self.watched.filter(|(g, _, token)| *g == generation && *token == seek_token)
            .map(|(_, at, _)| at);
        if seeking || baseline.is_none_or(|at| position_ms < at) {
            self.watched = Some((generation, position_ms, seek_token));
            return false;
        }
        if position_ms.saturating_sub(baseline.unwrap()) < CONFIRMED_MS {
            return false;
        }
        self.handled = Some(generation);
        self.watched = None;
        true
    }
}

#[derive(Default)]
pub(super) struct History {
    entries: Vec<Track>,
    confirmation: Confirmation,
}

impl History {
    pub(super) fn load(dir: &Path) -> Self {
        let path = dir.join(FILE);
        let saved: Vec<Track> = fs::metadata(&path)
            .ok()
            .filter(|m| m.len() <= MAX_FILE)
            .and_then(|_| fs::read(&path).ok())
            .and_then(|bytes| serde_json::from_slice(&bytes).ok())
            .unwrap_or_default();
        let mut entries = Vec::new();
        // Newest first; repair older duplicates, malformed identifiers and excess rows.
        for track in saved.into_iter().rev() {
            remember(&mut entries, &track);
        }
        Self { entries, confirmation: Confirmation::default() }
    }

    pub(super) fn entries(&self) -> &[Track] {
        &self.entries
    }

    pub(super) fn needs_confirmation(&self, generation: u64) -> bool {
        self.confirmation.needs(generation)
    }

    pub(super) fn observe(
        &mut self,
        dir: &Path,
        generation: u64,
        track: &Track,
        guest: bool,
        position_ms: u64,
        seek_token: u64,
        seeking: bool,
    ) -> io::Result<()> {
        let allowed = recordable_id(&track.id) && (guest || device_audio(&track.id));
        if !self.confirmation.observe(generation, allowed, position_ms, seek_token, seeking) {
            return Ok(());
        }
        let mut entries = self.entries.clone();
        remember(&mut entries, track);
        if self.entries == entries {
            return Ok(());
        }
        let bytes = serde_json::to_vec(&entries).map_err(io::Error::other)?;
        if bytes.len() as u64 > MAX_FILE {
            return Err(io::Error::other("device history exceeds its limit"));
        }
        let path = dir.join(FILE);
        let temp = path.with_extension("json.tmp");
        let result = (|| {
            let mut file = fs::File::create(&temp)?;
            file.write_all(&bytes)?;
            file.sync_all()?;
            fs::rename(&temp, &path)
        })();
        if result.is_err() {
            let _ = fs::remove_file(&temp);
        }
        result?;
        self.entries = entries;
        Ok(())
    }
}

/// Recognition results are separate from actual playback history. Only an explicitly
/// initiated, confirmed recognition calls record; no audio or account data is retained.
#[derive(Default)]
pub(super) struct Recognized {
    entries: Vec<Track>,
}
impl Recognized {
    const FILE: &'static str = "mobile-recognized.json";
    pub(super) fn load(dir: &Path) -> Self {
        let path = dir.join(Self::FILE);
        let saved: Vec<Track> = fs::metadata(&path).ok()
            .filter(|m| m.len() <= MAX_FILE)
            .and_then(|_| fs::read(&path).ok())
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default();
        let mut entries = Vec::new();
        for t in saved.into_iter().rev() {
            Self::remember(&mut entries, &t);
        }
        Self { entries }
    }

    fn remember(entries: &mut Vec<Track>, t: &Track) {
        if !crate::jam::is_video_id(&t.id) { return; }
        let mut metadata = t.clone();
        // Recognition history needs labels only, not images/URLs.
        metadata.thumbs.clear();
        remember(entries, &metadata);
    }

    pub(super) fn entries(&self) -> &[Track] { &self.entries }

    pub(super) fn record(&mut self, dir: &Path, t: &Track) -> io::Result<()> {
        let mut entries = self.entries.clone();
        Self::remember(&mut entries, t);
        if entries == self.entries { return Ok(()); }
        let bytes = serde_json::to_vec(&entries).map_err(io::Error::other)?;
        if bytes.len() as u64 > MAX_FILE {
            return Err(io::Error::other("recognized metadata exceeds its limit"));
        }
        let path = dir.join(Self::FILE);
        let temp = path.with_extension("json.tmp");
        let result = (|| {
            let mut file = fs::File::create(&temp)?;
            file.write_all(&bytes)?;
            file.sync_all()?;
            fs::rename(&temp, &path)
        })();
        if result.is_err() { let _ = fs::remove_file(&temp); }
        result?;
        self.entries = entries;
        Ok(())
    }
}

fn clean_text(s: &str) -> String {
    s.chars().filter(|c| !c.is_control()).take(256).collect()
}

fn public_art(url: &str) -> bool {
    // No private file paths, account/signed URLs, bearer tokens or query strings.
    url.len() <= 1024 && !url.contains(['?', '#']) && [
        "https://i.ytimg.com/",
        "https://lh3.googleusercontent.com/",
        "https://lh4.googleusercontent.com/",
        "https://yt3.ggpht.com/",
        "https://yt3.googleusercontent.com/",
    ].iter().any(|prefix| url.starts_with(prefix))
}

fn remember(entries: &mut Vec<Track>, track: &Track) {
    if !recordable_id(&track.id) {
        return;
    }
    let name = |l: &Link| Link { name: clean_text(&l.name), id: None };
    // Only the information needed to show/find a local item again. Do not retain
    // account browse identifiers or alternate stream/source URLs. Missing files
    // remain metadata, not a request to download or replay them.
    let entry = Track {
        id: track.id.clone(),
        title: clean_text(&track.title),
        artists: track.artists.iter().take(16).map(name).collect(),
        album: track.album.as_ref().map(name),
        duration: track.duration,
        thumbs: track.thumbs.iter().filter(|t| public_art(&t.url)).take(4).cloned().collect(),
        track_nr: track.track_nr,
        explicit: track.explicit,
        ..Track::default()
    };
    entries.retain(|t| t.id != entry.id);
    entries.insert(0, entry);
    entries.truncate(LIMIT);
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::Thumb;

    fn track(n: usize) -> Track {
        Track { id: format!("{n:011}"), title: format!("Synthetic {n}"), ..Track::default() }
    }

    #[test]
    fn recognition_keeps_only_confirmed_public_metadata_and_recent_unique_entries() {
        let mut entries = Vec::new();
        let mut t = track(1);
        t.artists.push(Link { name: "Artist".into(), id: Some("account-browse-id".into()) });
        t.stands_for = Some("alternate-id".into());
        Recognized::remember(&mut entries, &t);
        assert_eq!(entries.len(), 1);
        assert_eq!(entries[0].artists[0].id, None);
        assert!(entries[0].stands_for.is_none());
        assert!(entries[0].thumbs.is_empty());
        for n in 2..=LIMIT+2 { Recognized::remember(&mut entries, &track(n)); }
        assert_eq!(entries.len(), LIMIT);
        assert_eq!(entries[0].id, track(LIMIT+2).id);
        Recognized::remember(&mut entries, &track(3));
        assert_eq!(entries[0].id, track(3).id);
        assert_eq!(entries.iter().filter(|t| t.id == track(3).id).count(), 1);
        let mut invalid = track(0);
        invalid.id = "account/private".into();
        Recognized::remember(&mut entries, &invalid);
        assert_eq!(entries.len(), LIMIT);
        assert!(!entries.iter().any(|t| t.id == invalid.id));
    }

    #[test]
    fn requires_actual_progress_excludes_account_play_and_seek_jump() {
        let mut g = Confirmation::default();
        assert!(!g.observe(1, true, 5_000, 0, false)); // confirmed resume starts here
        assert!(!g.observe(1, true, 5_249, 0, false));
        assert!(g.observe(1, true, 5_250, 0, false));
        assert!(!g.observe(1, true, 7_000, 0, false)); // same play
        assert!(!g.observe(2, false, 0, 0, false)); // signed-in catalog track
        assert!(!g.observe(2, true, 5_000, 0, false)); // logout does not backfill account play
        assert!(!g.observe(3, true, 10, 0, false));
        assert!(!g.observe(3, true, 60_000, 1, false)); // seek already acknowledged
        assert!(!g.observe(3, true, 60_100, 1, false));
        assert!(g.observe(3, true, 60_250, 1, false));
    }

    #[test]
    fn local_files_record_while_signed_in_with_no_account_or_url_metadata() {
        let dir = tempfile::tempdir().unwrap();
        let mut history = History::load(dir.path());
        let mut t = track(1);
        t.id = format!("{}{}", crate::downloads::local_import::PREFIX, "a".repeat(64));
        t.artists.push(Link { name: "Example".into(), id: Some("private-browse-id".into()) });
        t.thumbs = vec![Thumb { url: "https://i.ytimg.com/vi/example/art.jpg".into(), width: 100, height: 100 },
            Thumb { url: "https://lh3.googleusercontent.com/avatar?token=secret".into(), width: 100, height: 100 }];
        history.observe(dir.path(), 1, &t, false, 0, 0, false).unwrap();
        history.observe(dir.path(), 1, &t, false, 250, 0, false).unwrap();
        let reload = History::load(dir.path());
        assert_eq!(reload.entries()[0].id, t.id);
        assert_eq!(reload.entries()[0].artists[0].id, None);
        assert_eq!(reload.entries()[0].thumbs.len(), 1);
        let stored = fs::read_to_string(dir.path().join(FILE)).unwrap();
        assert!(!stored.contains("private-browse-id"));
        assert!(!stored.contains("token=secret"));
        assert!(!dir.path().join(FILE).with_extension("json.tmp").exists());
    }

    #[test]
    fn dedup_limits_and_does_not_claim_failed_save() {
        let mut entries = Vec::new();
        for n in 0..=LIMIT {
            remember(&mut entries, &track(n));
        }
        assert_eq!(entries.len(), LIMIT);
        remember(&mut entries, &track(3));
        assert_eq!(entries[0].id, track(3).id);
        assert_eq!(entries.iter().filter(|t| t.id == track(3).id).count(), 1);
        let dir = tempfile::tempdir().unwrap();
        let mut history = History::load(dir.path());
        history.observe(dir.path(), 1, &track(9), true, 0, 0, false).unwrap();
        history.observe(dir.path(), 1, &track(9), true, 250, 0, false).unwrap();
        let absent = dir.path().join("absent");
        history.observe(&absent, 2, &track(10), true, 0, 0, false).unwrap();
        assert!(history.observe(&absent, 2, &track(10), true, 250, 0, false).is_err());
        assert_eq!(history.entries()[0].id, track(9).id);
    }

    #[test]
    fn only_guest_catalog_or_imports_are_recordable_and_metadata_survives_file_deletion() {
        let dir = tempfile::tempdir().unwrap();
        let mut h = History::load(dir.path());
        h.observe(dir.path(), 1, &track(10), false, 0, 0, false).unwrap();
        h.observe(dir.path(), 1, &track(10), false, 1000, 0, false).unwrap();
        assert!(h.entries().is_empty());
        h.observe(dir.path(), 2, &track(11), true, 0, 0, false).unwrap();
        h.observe(dir.path(), 2, &track(11), true, 250, 0, false).unwrap();
        h.observe(dir.path(), 3, &track(11), true, 60_000, 0, false).unwrap();
        h.observe(dir.path(), 3, &track(11), true, 60_250, 0, false).unwrap();
        assert_eq!(History::load(dir.path()).entries(), &[track(11)]);
        // Stored history has no media bytes or file path. Reload does not recreate media.
        assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
    }
}
