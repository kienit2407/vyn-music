//! Device-local submitted search terms. Never part of account or settings exports.
use std::{fs, io, path::Path};

const FILE: &str = "mobile-search-history.json";
const LIMIT: usize = 20;

#[derive(Default)]
pub(super) struct History(Vec<String>);

impl History {
    pub(super) fn load(dir: &Path) -> Self {
        let saved: Vec<String> = fs::read(dir.join(FILE))
            .ok()
            .and_then(|bytes| serde_json::from_slice(&bytes).ok())
            .unwrap_or_default();
        let mut entries = Vec::new();
        // Restore newest first, repairing older invalid, duplicate or excess entries.
        for query in saved.into_iter().rev() {
            remember(&mut entries, &query);
        }
        Self(entries)
    }

    pub(super) fn entries(&self) -> &[String] {
        &self.0
    }

    pub(super) fn remember(&mut self, dir: &Path, query: &str) -> io::Result<()> {
        let mut entries = self.0.clone();
        remember(&mut entries, query);
        self.replace(dir, entries)
    }

    pub(super) fn forget(&mut self, dir: &Path, query: &str) -> io::Result<()> {
        let key = query.to_lowercase();
        let mut entries = self.0.clone();
        entries.retain(|q| q.to_lowercase() != key);
        self.replace(dir, entries)
    }

    pub(super) fn clear(&mut self, dir: &Path) -> io::Result<()> {
        self.replace(dir, Vec::new())
    }

    fn replace(&mut self, dir: &Path, entries: Vec<String>) -> io::Result<()> {
        if entries == self.0 {
            return Ok(());
        }
        // Persist each deliberate action synchronously: a phone may suspend or
        // terminate before eframe's next autosave. At most 20 strings are written.
        let path = dir.join(FILE);
        let tmp = path.with_extension("json.tmp");
        let bytes = serde_json::to_vec(&entries).map_err(io::Error::other)?;
        let result = fs::write(&tmp, bytes).and_then(|()| fs::rename(&tmp, &path));
        if result.is_err() {
            let _ = fs::remove_file(tmp);
        }
        result?;
        self.0 = entries;
        Ok(())
    }
}

fn remember(entries: &mut Vec<String>, query: &str) {
    let query = query.trim();
    if query.is_empty() {
        return;
    }
    let key = query.to_lowercase();
    entries.retain(|q| q.to_lowercase() != key);
    entries.insert(0, query.to_owned());
    entries.truncate(LIMIT);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn trimmed_case_insensitive_recency_and_limit() {
        let mut entries = Vec::new();
        for query in ["  First ", "second", " first", "   ", "NHẠC", "nhạc"] {
            remember(&mut entries, query);
        }
        assert_eq!(entries, ["nhạc", "first", "second"]);
        for n in 0..25 {
            remember(&mut entries, &format!("query {n}"));
        }
        assert_eq!(entries.len(), 20);
        assert_eq!(entries.first().unwrap(), "query 24");
        assert_eq!(entries.last().unwrap(), "query 5");
    }

    #[test]
    fn saved_recency_survives_reload_and_removals() {
        let dir = tempfile::tempdir().unwrap();
        let dir = dir.path();
        let mut history = History::load(dir);
        history.remember(dir, "   ").unwrap();
        assert!(!dir.join(FILE).exists());
        history.remember(dir, "  Alpha ").unwrap();
        history.remember(dir, "Beta").unwrap();
        history.remember(dir, "ALPHA").unwrap();
        let mut history = History::load(dir);
        assert_eq!(history.entries(), ["ALPHA", "Beta"]);
        history.forget(dir, "alpha").unwrap();
        let mut history = History::load(dir);
        assert_eq!(history.entries(), ["Beta"]);
        history.clear(dir).unwrap();
        assert!(History::load(dir).entries().is_empty());
        assert_eq!(fs::read_to_string(dir.join(FILE)).unwrap(), "[]");
        assert!(!dir.join(FILE).with_extension("json.tmp").exists());
    }

    #[test]
    fn repairs_corrupt_and_excess_saved_data_and_does_not_claim_failed_deletion() {
        let dir = tempfile::tempdir().unwrap();
        let dir = dir.path();
        fs::write(dir.join(FILE), b"invalid").unwrap();
        assert!(History::load(dir).entries().is_empty());
        let mut saved = vec!["  Recent ".to_owned(), "RECENT".to_owned(), " ".to_owned()];
        saved.extend((0..22).map(|n| n.to_string()));
        fs::write(dir.join(FILE), serde_json::to_vec(&saved).unwrap()).unwrap();
        let mut history = History::load(dir);
        assert_eq!(history.entries().len(), 20);
        assert_eq!(history.entries()[0], "Recent");
        let blocked = dir.join("absent-directory");
        assert!(history.clear(&blocked).is_err());
        assert_eq!(history.entries()[0], "Recent");
    }
}
