//! Romanization and translation of lyric lines, the way the better-lyrics extension gets
//! them (translation.ts): Unison's translate endpoint first, which answers both at once,
//! then Google Translate's keyless `gtx` endpoint for whatever is still missing. Lyrics
//! that ship their own (Apple-style TTML) use those instead; see the renderer.
//! Results are cached on disk per song, source and target language, for up to 28 days unused.
//! The generated translation cache is capped at 25 MiB, least recently used first.

use std::path::{Path, PathBuf};
use std::sync::{
    Mutex,
    atomic::{AtomicU64, Ordering},
};
use std::time::{Duration, SystemTime};

use serde::{Deserialize, Serialize};
use serde_json::Value;

const UNISON_TRANSLATE: &str = "https://unison.betterlyrics.org/translate";
/// Same API under two client IDs. Google sometimes answers the first with a 429
/// "automated queries" page for a while; the Chrome dictionary extension's client
/// keeps working when it does.
const ENDPOINTS: [(&str, &str); 2] = [
    ("https://translate.googleapis.com/translate_a/single", "gtx"),
    (
        "https://clients5.google.com/translate_a/single",
        "dict-chrome-ex",
    ),
];
const BATCH_SEPARATOR: &str = "\n\n;\n\n";

/// Per-line extras, index-aligned with the lines they were asked for.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Extras {
    pub roman: Vec<Option<String>>,
    pub trans: Vec<Option<String>>,
    /// Fingerprint of the lines these were made from. The same song can be shown from a
    /// different source (a custom pick) with the same number of lines, and that source's
    /// translation must not be served in its place.
    #[serde(default)]
    pub lines_hash: u64,
}

const CACHE_CAP: u64 = 25 * 1024 * 1024;
const CACHE_TTL: Duration = Duration::from_secs(28 * 24 * 60 * 60);
const TMP_TTL: Duration = Duration::from_secs(5 * 60);
static CACHE_LOCK: Mutex<()> = Mutex::new(());

pub struct Client {
    http: reqwest::Client,
    dir: PathBuf,
}

impl Client {
    pub fn new(http: reqwest::Client, data_dir: &Path) -> Self {
        let dir = data_dir.join("translations");
        let startup = dir.clone();
        std::thread::spawn(move || {
            let _lock = CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
            sweep_cache(&startup, SystemTime::now(), CACHE_CAP);
        });
        Self { http, dir }
    }

    fn load(&self, file: &Path, hash: u64, len: usize) -> Option<Extras> {
        let _lock = CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let meta = std::fs::symlink_metadata(file).ok()?;
        if !meta.is_file() {
            return None;
        }
        if expired(&meta, SystemTime::now(), CACHE_TTL) || meta.len() > CACHE_CAP {
            let _ = std::fs::remove_file(file);
            return None;
        }
        let e: Extras = serde_json::from_slice(&std::fs::read(file).ok()?).ok()?;
        if e.roman.len() != len || e.trans.len() != len || e.lines_hash != hash {
            return None;
        }
        if let Ok(f) = std::fs::File::options().write(true).open(file) {
            let _ = f.set_modified(SystemTime::now());
        }
        Some(e)
    }

    fn store(&self, file: &Path, e: &Extras) {
        let Ok(bytes) = serde_json::to_vec(e) else {
            return;
        };
        if bytes.len() as u64 > CACHE_CAP {
            return;
        }
        let _lock = CACHE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        if let Err(err) = write_atomic(file, &bytes) {
            log::warn!("translations: cache write failed: {err}");
        }
        sweep_cache(&self.dir, SystemTime::now(), CACHE_CAP);
    }

    /// Romanization (non-Latin lines only) and translation into `target` for `lines`.
    /// `cache_key` names the song and source; `lang` is the language the lyrics say they're in.
    pub async fn extras(
        &self,
        cache_key: &str,
        lines: &[String],
        lang: Option<&str>,
        target: &str,
    ) -> Option<Extras> {
        let file = self.dir.join(format!(
            "{}.json",
            safe_name(&format!("{cache_key}_{target}"))
        ));
        let hash = lines_hash(lines);
        if let Some(e) = self.load(&file, hash, lines.len()) {
            return Some(e);
        }
        // Distinct non-empty lines only; choruses repeat.
        let mut uniq: Vec<&str> = Vec::new();
        for l in lines
            .iter()
            .map(|l| l.trim())
            .filter(|l| !l.is_empty() && *l != "♪")
        {
            if !uniq.contains(&l) {
                uniq.push(l);
            }
        }
        if uniq.is_empty() {
            return None;
        }
        let mut roman: Vec<Option<String>> = vec![None; uniq.len()];
        let mut trans: Vec<Option<String>> = vec![None; uniq.len()];
        let mut complete = true;

        match self.unison(&uniq, lang, target).await {
            Ok(rows) => {
                for (i, (t, r)) in rows.into_iter().enumerate() {
                    if let Some(t) = t.filter(|t| !t.eq_ignore_ascii_case(uniq[i])) {
                        trans[i] = Some(t);
                    }
                    if let Some(r) =
                        r.filter(|r| non_latin(uniq[i]) && !r.eq_ignore_ascii_case(uniq[i]))
                    {
                        roman[i] = Some(r);
                    }
                }
            }
            Err(e) => log::info!("unison translate: {e:#}"),
        }

        // Google for the rest.
        let need_roman: Vec<usize> = (0..uniq.len())
            .filter(|&i| roman[i].is_none() && non_latin(uniq[i]))
            .collect();
        if !need_roman.is_empty() {
            let texts: Vec<&str> = need_roman.iter().map(|&i| uniq[i]).collect();
            let rl = romanization_language(lang, &texts);
            match self.romanize(&texts, &rl).await {
                Ok(out) => {
                    for (k, &i) in need_roman.iter().enumerate() {
                        roman[i] = out
                            .get(k)
                            .cloned()
                            .flatten()
                            .filter(|r| !r.eq_ignore_ascii_case(uniq[i]));
                    }
                }
                Err(e) => {
                    complete = false;
                    log::warn!("romanization failed: {e:#}");
                }
            }
        }
        let need_trans: Vec<usize> = (0..uniq.len()).filter(|&i| trans[i].is_none()).collect();
        if !need_trans.is_empty()
            && lang.is_none_or(|l| {
                !same_lang(l, target) || need_trans.iter().any(|&i| non_latin(uniq[i]))
            })
        {
            // Non-Latin lines first, like the extension, so one language leads detection.
            let mut order = need_trans.clone();
            order.sort_by_key(|&i| !non_latin(uniq[i]));
            let texts: Vec<&str> = order.iter().map(|&i| uniq[i]).collect();
            match self.translate(&texts, target).await {
                Ok(out) => {
                    for (k, &i) in order.iter().enumerate() {
                        trans[i] = out
                            .get(k)
                            .cloned()
                            .flatten()
                            .filter(|t| !t.eq_ignore_ascii_case(uniq[i]));
                    }
                }
                Err(e) => {
                    complete = false;
                    log::warn!("translation failed: {e:#}");
                }
            }
        }

        let pick = |table: &[Option<String>], l: &str| {
            uniq.iter()
                .position(|u| *u == l.trim())
                .and_then(|i| table[i].clone())
        };
        let e = Extras {
            roman: lines.iter().map(|l| pick(&roman, l)).collect(),
            trans: lines.iter().map(|l| pick(&trans, l)).collect(),
            lines_hash: hash,
        };
        if complete {
            self.store(&file, &e);
        }
        Some(e)
    }

    /// Unison answers translation and romanization for every line in one request.
    async fn unison(
        &self,
        lines: &[&str],
        lang: Option<&str>,
        target: &str,
    ) -> anyhow::Result<Vec<(Option<String>, Option<String>)>> {
        let mut body = serde_json::json!({ "lines": lines, "to": target });
        if let Some(l) = lang {
            body["from"] = l.into();
        }
        let v: Value = self
            .http
            .post(UNISON_TRANSLATE)
            .json(&body)
            .timeout(Duration::from_secs(15))
            .send()
            .await?
            .error_for_status()?
            .json()
            .await?;
        let rows = v["lines"]
            .as_array()
            .ok_or_else(|| anyhow::anyhow!("{}", v["error"].as_str().unwrap_or("no lines")))?;
        anyhow::ensure!(
            rows.len() == lines.len(),
            "unison answered {} lines for {}",
            rows.len(),
            lines.len()
        );
        Ok(rows
            .iter()
            .map(|r| {
                let t = r["translation"]
                    .as_str()
                    .filter(|_| r["needsTranslation"].as_bool().unwrap_or(true))
                    .map(|s| s.trim().to_owned())
                    .filter(|s| !s.is_empty());
                let ro = r["romanization"]
                    .as_str()
                    .map(|s| s.trim().to_owned())
                    .filter(|s| !s.is_empty());
                (t, ro)
            })
            .collect())
    }

    async fn call(&self, query: &[(&str, &str)], text: &str) -> anyhow::Result<Value> {
        let mut last = None;
        for (url, client) in ENDPOINTS {
            let mut q = vec![("client", client)];
            q.extend_from_slice(query);
            let resp = self
                .http
                .post(url)
                .query(&q)
                .form(&[("q", text)])
                .timeout(Duration::from_secs(15))
                .send()
                .await?;
            match resp.error_for_status() {
                Ok(r) => return Ok(r.json().await?),
                Err(e) => last = Some(e),
            }
        }
        Err(last.expect("at least one endpoint").into())
    }

    /// Romanization comes back as one run-on string, so lines are joined with a numeric
    /// separator that survives (`romanizeBatch`).
    async fn romanize(&self, lines: &[&str], lang: &str) -> anyhow::Result<Vec<Option<String>>> {
        let mut sep = "0000".to_owned();
        while lines.iter().any(|l| l.contains(&sep)) {
            sep.push('0');
        }
        let latn = format!("{lang}-Latn");
        let v = self
            .call(
                &[("sl", lang), ("tl", &latn), ("dt", "t"), ("dt", "rm")],
                &lines.join(&format!(" {sep} ")),
            )
            .await?;
        let mut full = String::new();
        for part in v[0].as_array().into_iter().flatten() {
            if let Some(r) = part[3].as_str().or_else(|| part[2].as_str()) {
                full.push_str(r);
            }
        }
        let out: Vec<Option<String>> = full
            .split(sep.as_str())
            .map(|s| Some(s.trim().to_owned()).filter(|s| !s.is_empty()))
            .collect();
        anyhow::ensure!(
            out.len() == lines.len(),
            "romanization split into {} parts, expected {}",
            out.len(),
            lines.len()
        );
        Ok(out)
    }

    /// `translateBatch`'s Google pass: lines joined with a separator Google keeps.
    async fn translate(&self, lines: &[&str], target: &str) -> anyhow::Result<Vec<Option<String>>> {
        let v = self
            .call(
                &[("sl", "auto"), ("tl", target), ("dt", "t")],
                &lines.join(BATCH_SEPARATOR),
            )
            .await?;
        let text: String = v[0]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|s| s[0].as_str())
            .collect();
        let mut out: Vec<String> = text.split(BATCH_SEPARATOR).map(str::to_owned).collect();
        if out.len() < lines.len() {
            let semi: Vec<String> = text
                .split(';')
                .filter(|l| !l.trim().is_empty())
                .map(str::to_owned)
                .collect();
            let nl: Vec<String> = text
                .lines()
                .filter(|l| !l.trim().is_empty())
                .map(str::to_owned)
                .collect();
            if semi.len() == lines.len() {
                out = semi;
            } else if nl.len() == lines.len() {
                out = nl;
            } else if out.len() == 1 && lines.len() > 1 {
                anyhow::bail!(
                    "translation failed to split: expected {}, got 1",
                    lines.len()
                );
            }
        }
        Ok((0..lines.len())
            .map(|i| {
                out.get(i)
                    .map(|s| s.trim().to_owned())
                    .filter(|s| !s.is_empty())
            })
            .collect())
    }
}

/// Atomically replace a generated cache entry with a complete file, or keep the old one.
fn write_atomic(path: &Path, bytes: &[u8]) -> std::io::Result<()> {
    use std::io::Write;
    static WRITES: AtomicU64 = AtomicU64::new(0);
    let dir = path.parent().ok_or(std::io::ErrorKind::InvalidInput)?;
    std::fs::create_dir_all(dir)?;
    let spare = dir.join(format!(
        ".translation-{}-{}.tmp",
        std::process::id(),
        WRITES.fetch_add(1, Ordering::Relaxed),
    ));
    let mut f = std::fs::File::options()
        .write(true)
        .create_new(true)
        .open(&spare)?;
    let result = f.write_all(bytes).and_then(|()| f.sync_all());
    drop(f);
    result
        .and_then(|()| std::fs::rename(&spare, path))
        .inspect_err(|_| {
            let _ = std::fs::remove_file(&spare);
        })
}

fn expired(meta: &std::fs::Metadata, now: SystemTime, ttl: Duration) -> bool {
    meta.modified()
        .ok()
        .and_then(|m| now.duration_since(m).ok())
        .is_some_and(|age| age >= ttl)
}

/// Only the app's generated translations/ cache; never descend into folders or follow symlinks.
fn sweep_cache(dir: &Path, now: SystemTime, cap: u64) {
    let Ok(rd) = std::fs::read_dir(dir) else {
        return;
    };
    let mut kept = Vec::new();
    for e in rd.flatten() {
        if !e.file_type().is_ok_and(|t| t.is_file()) {
            continue;
        }
        let Ok(meta) = e.metadata() else { continue };
        let path = e.path();
        let name = e.file_name();
        let name = name.to_string_lossy();
        if !name.ends_with(".json") {
            if name.starts_with(".translation-")
                && name.ends_with(".tmp")
                && expired(&meta, now, TMP_TTL)
            {
                let _ = std::fs::remove_file(path);
            }
            continue;
        }
        if expired(&meta, now, CACHE_TTL) && std::fs::remove_file(&path).is_ok() {
            continue;
        }
        kept.push((
            meta.modified().unwrap_or(SystemTime::UNIX_EPOCH),
            meta.len(),
            path,
        ));
    }
    let mut total: u64 = kept.iter().map(|k| k.1).sum();
    if total > cap {
        kept.sort_by_key(|k| k.0);
        for (_, len, path) in kept {
            if total <= cap {
                break;
            }
            if std::fs::remove_file(path).is_ok() {
                total -= len;
            }
        }
    }
}

fn safe_name(s: &str) -> String {
    s.chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, '-' | '_') {
                c
            } else {
                '_'
            }
        })
        .collect()
}

/// A fingerprint of the exact lines extras were made from, so a cached set is only ever
/// reused for the same lyrics.
fn lines_hash(lines: &[String]) -> u64 {
    use std::hash::{Hash, Hasher};
    let mut h = std::collections::hash_map::DefaultHasher::new();
    lines.len().hash(&mut h);
    for l in lines {
        l.hash(&mut h);
    }
    h.finish()
}

fn same_lang(a: &str, b: &str) -> bool {
    let base = |s: &str| {
        s.split(['-', '_'])
            .next()
            .unwrap_or_default()
            .to_ascii_lowercase()
    };
    base(a) == base(b)
}

/// Languages Google romanizes (`ROMANIZATION_LANGUAGES`).
const ROMANIZATION_LANGUAGES: &[&str] = &[
    "ja", "ko", "zh", "ru", "hi", "ar", "th", "el", "he", "bn", "ta", "te", "ml", "kn", "gu", "pa",
    "si", "my", "ka", "km", "lo", "uk", "bg", "sr", "fa", "ur",
];

/// `resolveRomanizationLanguage`: the lyrics' language if Google romanizes it, else
/// the script most lines are written in.
fn romanization_language(lang: Option<&str>, lines: &[&str]) -> String {
    if let Some(l) = lang.filter(|l| ROMANIZATION_LANGUAGES.iter().any(|r| same_lang(l, r))) {
        return l.to_owned();
    }
    let mut tally: Vec<(&str, usize)> = Vec::new();
    for l in lines {
        if let Some(d) = script_language(l) {
            match tally.iter_mut().find(|(k, _)| *k == d) {
                Some((_, n)) => *n += 1,
                None => tally.push((d, 1)),
            }
        }
    }
    tally
        .into_iter()
        .max_by_key(|(_, n)| *n)
        .map_or("auto".to_owned(), |(k, _)| k.to_owned())
}

/// `detectNonLatinLanguage`: the language a script points to, in the same order.
#[allow(clippy::single_range_in_vec_init)]
pub fn script_language(s: &str) -> Option<&'static str> {
    let has = |r: &[std::ops::RangeInclusive<u32>]| {
        s.chars().any(|c| r.iter().any(|r| r.contains(&(c as u32))))
    };
    let table: &[(&[std::ops::RangeInclusive<u32>], &str)] = &[
        (
            &[
                0x3040..=0x309F,
                0x30A0..=0x30FF,
                0x31F0..=0x31FF,
                0xFF66..=0xFF9F,
            ],
            "ja",
        ),
        (&[0xAC00..=0xD7AF, 0x1100..=0x11FF, 0x3130..=0x318F], "ko"),
        (
            &[
                0x4E00..=0x9FFF,
                0x3400..=0x4DBF,
                0xF900..=0xFAFF,
                0x20000..=0x2A6DF,
            ],
            "zh",
        ),
        (&[0x0400..=0x04FF, 0x0500..=0x052F], "ru"),
        (&[0x0900..=0x097F], "hi"),
        (&[0x0600..=0x06FF, 0x0750..=0x077F], "ar"),
        (&[0x0E00..=0x0E7F], "th"),
        (&[0x0370..=0x03FF], "el"),
        (&[0x0590..=0x05FF], "he"),
        (&[0x0980..=0x09FF], "bn"),
        (&[0x0B80..=0x0BFF], "ta"),
        (&[0x0C00..=0x0C7F], "te"),
        (&[0x0D00..=0x0D7F], "ml"),
        (&[0x0C80..=0x0CFF], "kn"),
        (&[0x0A80..=0x0AFF], "gu"),
        (&[0x0A00..=0x0A7F], "pa"),
        (&[0x0D80..=0x0DFF], "si"),
        (&[0x1000..=0x109F], "my"),
        (&[0x10A0..=0x10FF], "ka"),
        (&[0x1780..=0x17FF], "km"),
        (&[0x0E80..=0x0EFF], "lo"),
    ];
    table.iter().find(|(r, _)| has(r)).map(|(_, l)| *l)
}

/// Whether a line has letters outside the Latin script (kana, hangul, Cyrillic, ...).
pub fn non_latin(s: &str) -> bool {
    s.chars().any(|c| c.is_alphabetic() && !matches!(c as u32, 0..=0x024F | 0x1E00..=0x1EFF | 0x2C60..=0x2C7F | 0xA720..=0xA7FF | 0xFF21..=0xFF5A))
}

#[cfg(test)]
mod tests {
    use super::*;

    // A unique disposable directory avoids touching any installed application's data.
    fn test_dir() -> PathBuf {
        static ID: AtomicU64 = AtomicU64::new(0);
        let dir = std::env::temp_dir().join(format!(
            "vyn-translation-cache-test-{}-{}",
            std::process::id(),
            ID.fetch_add(1, Ordering::Relaxed)
        ));
        std::fs::create_dir(&dir).unwrap();
        dir
    }

    fn used_at(path: &Path, time: SystemTime) {
        std::fs::File::options()
            .write(true)
            .open(path)
            .unwrap()
            .set_modified(time)
            .unwrap();
    }

    #[test]
    fn cache_writes_whole_and_leaves_no_spare_even_on_failure() {
        let dir = test_dir();
        let file = dir.join("song.json");
        write_atomic(&file, b"old").unwrap();
        write_atomic(&file, b"new").unwrap();
        assert_eq!(std::fs::read(&file).unwrap(), b"new");
        let blocked = dir.join("blocked.json");
        std::fs::create_dir(&blocked).unwrap();
        assert!(write_atomic(&blocked, b"data").is_err());
        assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 2);
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn cache_sweep_ttl_lru_and_only_generated_files() {
        let dir = test_dir();
        let now = SystemTime::now();
        for name in [
            "old.json",
            "older.json",
            "newer.json",
            ".translation-test.tmp",
            ".translation-live.tmp",
            "import.lrc",
            "other.tmp",
        ] {
            write_atomic(&dir.join(name), b"test").unwrap();
        }
        used_at(
            &dir.join("old.json"),
            now - CACHE_TTL - Duration::from_secs(1),
        );
        used_at(&dir.join("older.json"), now - Duration::from_secs(3600));
        used_at(
            &dir.join(".translation-test.tmp"),
            now - TMP_TTL - Duration::from_secs(1),
        );
        used_at(
            &dir.join("import.lrc"),
            now - CACHE_TTL - Duration::from_secs(1),
        );
        used_at(
            &dir.join("other.tmp"),
            now - TMP_TTL - Duration::from_secs(1),
        );
        std::fs::create_dir(dir.join("folder.json")).unwrap();
        sweep_cache(&dir, now, 4);
        assert!(!dir.join("old.json").exists());
        assert!(!dir.join("older.json").exists());
        assert!(!dir.join(".translation-test.tmp").exists());
        for name in [
            "newer.json",
            ".translation-live.tmp",
            "import.lrc",
            "other.tmp",
            "folder.json",
        ] {
            assert!(dir.join(name).exists(), "{name}");
        }
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn cache_read_validates_hash_length_and_touches_for_lru() {
        let dir = test_dir();
        let c = Client {
            http: reqwest::Client::new(),
            dir: dir.clone(),
        };
        let file = dir.join("song.json");
        let lines = vec!["alpha".to_owned()];
        let hash = lines_hash(&lines);
        let e = Extras {
            roman: vec![None],
            trans: vec![Some("beta".into())],
            lines_hash: hash,
        };
        c.store(&file, &e);
        let old = SystemTime::now() - Duration::from_secs(3600);
        used_at(&file, old);
        assert!(c.load(&file, hash.wrapping_add(1), 1).is_none());
        assert!(c.load(&file, hash, 2).is_none());
        assert!(c.load(&file, hash, 1).is_some());
        assert!(std::fs::metadata(&file).unwrap().modified().unwrap() > old);
        used_at(
            &file,
            SystemTime::now() - CACHE_TTL - Duration::from_secs(1),
        );
        assert!(c.load(&file, hash, 1).is_none());
        assert!(!file.exists());
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn a_cache_entry_only_matches_the_lines_it_was_made_from() {
        let a = vec!["one".to_owned(), "two".to_owned()];
        let b = vec!["một".to_owned(), "hai".to_owned()];
        assert_eq!(lines_hash(&a), lines_hash(&a.clone()));
        // Same line count, different lyrics (another source for the same song): not the same.
        assert_ne!(lines_hash(&a), lines_hash(&b));
        // Same lyrics with one line moved: not the same either.
        let swapped = vec!["two".to_owned(), "one".to_owned()];
        assert_ne!(lines_hash(&a), lines_hash(&swapped));
    }
}
