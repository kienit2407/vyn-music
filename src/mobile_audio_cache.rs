//! Temporary playback from the system file picker and optional offline retention.
//! A cache entry can only come from a file explicitly selected through that picker.

use std::{
    fs::{self, File},
    io::{Read, Write},
    path::{Path, PathBuf},
    sync::{Arc, Mutex, atomic::{AtomicBool, AtomicU64, Ordering}},
    time::SystemTime,
};

use anyhow::{Context, Result, ensure};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::{downloads, model::Track, stream::Shared};

pub(crate) const DIR: &str = "cached_audio";
const PREFIX: &str = "device-audio-cache-";
const TAG: &[u8; 8] = b"vynac\0\x01\n";
const MAX_HEADER: usize = 64 * 1024;
const MAX_CACHE_FILE: u64 = 40 * 1024 * 1024;
const SUFFIX: &str = ".cache";
const WRITING: &str = ".writing-";
const QUOTA: &str = "quota-v1";
const QUOTA_TAG: &str = "VYN-CACHE-LIMIT\n";
pub(crate) const LIMITS_MB: [u32; 4] = [128, 256, 512, 1024];
pub(crate) const DEFAULT_MB: u32 = 256;

pub(crate) fn is_id(id: &str) -> bool {
    id.strip_prefix(PREFIX).is_some_and(|hash| {
        hash.len() == 64 && hash.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
    })
}

fn imported_id(id: &str) -> Option<String> {
    is_id(id).then(|| format!("{}{}", downloads::local_import::PREFIX, &id[PREFIX.len()..]))
}

fn already_imported(id: &str) -> Option<String> {
    imported_id(id).filter(|id| downloads::path(id).is_some_and(|p| p.is_file()))
}

#[derive(Clone, Copy, Serialize, Deserialize)]
enum Format { Mp3, Aac, Opus }

impl Format {
    fn buffer(self, data: Vec<u8>, duration_ms: u64) -> Arc<Shared> {
        match self {
            Format::Mp3 => Shared::from_local_mp3(data, duration_ms),
            Format::Aac => Shared::from_local_aac(data, duration_ms),
            Format::Opus => Shared::from_bytes(data, duration_ms, None),
        }
    }
}

#[derive(Clone, Serialize, Deserialize)]
struct Header {
    track: Track,
    format: Format,
    duration_ms: u64,
    bytes: u64,
}

#[derive(Clone)]
struct Selected {
    header: Header,
    audio: Arc<Shared>,
    epoch: u64,
}

struct Entry {
    path: PathBuf,
    used: SystemTime,
    bytes: u64,
}

pub(crate) struct Cache {
    directory: PathBuf,
    selected: Mutex<Option<Selected>>,
    active: Mutex<Option<String>>,
    io: Mutex<()>,
    enabled: AtomicBool,
    cap: AtomicU64,
    epoch: AtomicU64,
    revision: AtomicU64,
}

impl Cache {
    pub(crate) fn new(data: &Path) -> Self {
        let cache = Self {
            directory: data.join(DIR),
            selected: Mutex::new(None),
            active: Mutex::new(None),
            io: Mutex::new(()),
            enabled: AtomicBool::new(false),
            cap: AtomicU64::new(u64::from(DEFAULT_MB) << 20),
            epoch: AtomicU64::new(0),
            revision: AtomicU64::new(0),
        };
        if cache.safe_directory()
            && let Ok(Some(mb)) = read_quota(&cache.directory.join(QUOTA))
        {
            cache.cap.store(u64::from(mb) << 20, Ordering::Release);
        }
        cache
    }

    pub(crate) fn revision(&self) -> u64 { self.revision.load(Ordering::Acquire) }

    pub(crate) fn quota_mb(&self) -> u32 {
        (self.cap.load(Ordering::Acquire) >> 20) as u32
    }

    pub(crate) fn set_enabled(&self, enabled: bool) {
        if self.enabled.swap(enabled, Ordering::AcqRel) && !enabled {
            self.epoch.fetch_add(1, Ordering::AcqRel);
        }
        self.revision.fetch_add(1, Ordering::Release);
    }

    /// Takes ownership of only the picker's bounded private file copy.
    pub(crate) fn select(&self, path: &Path) -> Result<Track> {
        let epoch = self.epoch.load(Ordering::Acquire);
        let size = fs::symlink_metadata(path)?;
        ensure!(size.is_file() && (1..=downloads::local_import::MAX_BYTES).contains(&size.len()), "file size or type");
        let (extension, mut track, duration_ms) = downloads::local_import::metadata(path)?;
        let mut bytes = Vec::with_capacity(size.len() as usize);
        File::open(path)?.take(downloads::local_import::MAX_BYTES + 1).read_to_end(&mut bytes)?;
        ensure!(bytes.len() as u64 == size.len(), "file size changed");
        track.id = format!("{PREFIX}{:x}", Sha256::digest(&bytes));
        if let Some(id) = already_imported(&track.id) {
            track.id = id;
            return Ok(track);
        }
        let format = match extension {
            "mp3" => Format::Mp3,
            "m4a" => Format::Aac,
            "opus" => Format::Opus,
            _ => anyhow::bail!("unsupported audio"),
        };
        let header = Header { track: track.clone(), format, duration_ms, bytes: size.len() };
        let audio = format.buffer(bytes, duration_ms);
        *self.selected.lock().unwrap() = Some(Selected { header, audio, epoch });
        Ok(track)
    }

    fn selected(&self, id: &str) -> Option<Selected> {
        self.selected.lock().unwrap().as_ref().filter(|s| s.header.track.id == id).cloned()
    }

    /// Cheap existence gate; `open` still verifies header/size/hash before decoding.
    pub(crate) fn has_local(&self,id:&str)->bool {
        already_imported(id).is_some() || self.selected(id).is_some()
            || self.path(id).is_some_and(|p|p.is_file())
    }

    pub(crate) fn open(&self, id: &str) -> Option<Arc<Shared>> {
        if let Some(id) = already_imported(id) {
            return downloads::open(&id);
        }
        if let Some(selected) = self.selected(id) {
            *self.active.lock().unwrap() = Some(id.to_owned());
            return Some(selected.audio);
        }
        let _io = self.io.lock().unwrap();
        let path = self.path(id)?;
        let mut file = File::open(path).ok()?;
        let header = read_header(&mut file)?;
        if header.track.id != id {
            return None;
        }
        let mut bytes = Vec::with_capacity(header.bytes as usize);
        (&mut file).take(header.bytes).read_to_end(&mut bytes).ok()?;
        if bytes.len() as u64 != header.bytes || format!("{PREFIX}{:x}", Sha256::digest(&bytes)) != id {
            return None;
        }
        let _ = file.set_modified(SystemTime::now());
        *self.active.lock().unwrap() = Some(id.to_owned());
        self.revision.fetch_add(1, Ordering::Release);
        Some(header.format.buffer(bytes, header.duration_ms))
    }

    pub(crate) fn tracks(&self) -> Vec<Track> {
        let _io = self.io.lock().unwrap();
        let mut entries = self.entries();
        entries.sort_by(|a, b| b.used.cmp(&a.used).then_with(|| a.path.cmp(&b.path)));
        entries.into_iter().filter_map(|entry| {
            let id = id_from_path(&entry.path)?;
            let mut file = File::open(&entry.path).ok()?;
            let header = read_header(&mut file)?;
            (header.track.id == id && already_imported(id).is_none()).then_some(header.track)
        }).collect()
    }

    /// The total size of recognized, app-owned cache entries.
    pub(crate) fn size(&self) -> u64 {
        let _io = self.io.lock().unwrap();
        self.entries().iter().map(|e| e.bytes).sum()
    }

    pub(crate) fn keep_played(&self, id: &str) -> Result<()> {
        if !self.enabled.load(Ordering::Acquire) || already_imported(id).is_some() {
            return Ok(());
        }
        let Some(selected) = self.selected(id).filter(|s| s.header.bytes <= MAX_CACHE_FILE) else {
            // Replaying an existing cache entry touches it in open().
            return Ok(());
        };
        if let Some(data) = selected.audio.bytes() {
            self.keep(&selected.header, &data, selected.epoch)?;
        }
        Ok(())
    }

    fn keep(&self, header: &Header, data: &[u8], epoch: u64) -> Result<()> {
        ensure!((1..=MAX_CACHE_FILE).contains(&header.bytes) && data.len() as u64 == header.bytes, "invalid cache entry size");
        let json = serde_json::to_vec(header)?;
        ensure!(json.len() <= MAX_HEADER, "metadata too large");
        let len = TAG.len() as u64 + 4 + json.len() as u64 + header.bytes;
        let id = &header.track.id;
        let allowed = || self.enabled.load(Ordering::Acquire) && epoch == self.epoch.load(Ordering::Acquire);
        let _io = self.io.lock().unwrap();
        if !allowed() || len > self.cap.load(Ordering::Acquire) {
            return Ok(());
        }
        let path = self.path(id).context("invalid audio cache location")?;
        fs::create_dir_all(&self.directory)?;
        ensure!(self.safe_directory(), "invalid cache directory");
        if let Ok(existing) = File::open(&path) {
            ensure!(owned_payload(&path), "unknown or damaged cache entry");
            let _ = existing.set_modified(SystemTime::now());
            self.revision.fetch_add(1, Ordering::Release);
            return Ok(());
        }
        let mut file = tempfile::Builder::new().prefix(WRITING).tempfile_in(&self.directory)?;
        file.write_all(TAG)?;
        file.write_all(&(json.len() as u32).to_le_bytes())?;
        file.write_all(&json)?;
        file.write_all(data)?;
        file.as_file().sync_all()?;
        if !allowed() || !self.trim_locked(len, Some(&path)) {
            return Ok(());
        }
        // An unknown or damaged file is never overwritten.
        file.persist_noclobber(path)?;
        self.revision.fetch_add(1, Ordering::Release);
        Ok(())
    }

    pub(crate) fn trim(&self) {
        let _io = self.io.lock().unwrap();
        if self.enabled.load(Ordering::Acquire) {
            self.trim_locked(0, None);
        }
    }

    fn trim_locked(&self, extra: u64, replacing: Option<&Path>) -> bool {
        let cap = self.cap.load(Ordering::Acquire);
        let mut entries = self.entries();
        entries.retain(|e| Some(e.path.as_path()) != replacing);
        entries.sort_by(|a, b| a.used.cmp(&b.used).then_with(|| a.path.cmp(&b.path)));
        let mut bytes = extra.saturating_add(entries.iter().map(|e| e.bytes).sum());
        for entry in entries {
            if bytes <= cap {
                break;
            }
            if !self.protected(&entry.path) && owned_payload(&entry.path) && fs::remove_file(entry.path).is_ok() {
                bytes = bytes.saturating_sub(entry.bytes);
                self.revision.fetch_add(1, Ordering::Release);
            }
        }
        bytes <= cap
    }

    fn protected(&self, path: &Path) -> bool {
        let Some(id) = id_from_path(path) else { return true; };
        self.active.lock().unwrap().as_deref() == Some(id)
            || self.selected.lock().unwrap().as_ref().is_some_and(|s| s.header.track.id == id)
    }

    /// Lowering a quota that needs eviction always requires an explicit confirmation.
    /// Preflight all candidates and leave the previous cap unchanged on any failure.
    pub(crate) fn set_quota(&self, mb: u32, confirmed: bool) -> Result<()> {
        ensure!(LIMITS_MB.contains(&mb), "unsupported cache quota");
        let _io = self.io.lock().unwrap();
        let cap = u64::from(mb) << 20;
        let mut entries = self.entries();
        let mut remaining: u64 = entries.iter().map(|e| e.bytes).sum();
        ensure!(remaining <= cap || confirmed, "cache eviction requires confirmation");
        entries.sort_by(|a, b| a.used.cmp(&b.used).then_with(|| a.path.cmp(&b.path)));
        let mut evict = Vec::new();
        for entry in entries {
            if remaining <= cap { break; }
            if !self.protected(&entry.path) && owned_payload(&entry.path) {
                remaining = remaining.saturating_sub(entry.bytes);
                evict.push(entry.path);
            }
        }
        ensure!(remaining <= cap, "active or unknown cache files must be preserved");
        fs::create_dir_all(&self.directory)?;
        ensure!(self.safe_directory(), "invalid cache directory");
        let path = self.directory.join(QUOTA);
        // An unrecognized or symlinked preference is not ours to overwrite.
        read_quota(&path)?;
        let mut pending = tempfile::Builder::new().prefix(WRITING).tempfile_in(&self.directory)?;
        pending.write_all(format!("{QUOTA_TAG}{mb}\n").as_bytes())?;
        pending.as_file().sync_all()?;
        // Stage only verified disposable copies. A failed preference commit puts
        // them back and leaves the previous cap in memory and on disk.
        let stage = tempfile::Builder::new().prefix(WRITING).tempdir_in(&self.directory)?;
        let mut moved = Vec::new();
        let changed = (|| -> Result<()> {
            for source in evict {
                ensure!(!self.protected(&source) && owned_payload(&source), "cache entry changed");
                let target = stage.path().join(source.file_name().context("missing cache filename")?);
                fs::rename(&source, &target)?;
                moved.push((source, target));
            }
            pending.persist(path)?;
            Ok(())
        })();
        if let Err(error) = changed {
            let mut restored = true;
            for (source, target) in moved.into_iter().rev() {
                // Never overwrite a path that appeared after staging.
                if source.exists() || fs::rename(target, source).is_err() { restored = false; }
            }
            if !restored {
                // Keep the private staging directory instead of destroying a
                // cache copy that could not be safely returned.
                std::mem::forget(stage);
            }
            return Err(error);
        }
        self.cap.store(cap, Ordering::Release);
        self.revision.fetch_add(1, Ordering::Release);
        Ok(())
    }

    pub(crate) fn clear(&self) -> u64 {
        let _io = self.io.lock().unwrap();
        self.epoch.fetch_add(1, Ordering::AcqRel);
        self.revision.fetch_add(1, Ordering::Release);
        self.entries().into_iter().filter_map(|entry| {
            // Temporary writes are managed by their TempFile owners. Never sweep
            // unknown names, user files or even malformed cache envelopes.
            (!self.protected(&entry.path) && owned_payload(&entry.path) && fs::remove_file(entry.path).is_ok()).then_some(entry.bytes)
        }).sum()
    }

    fn entries(&self) -> Vec<Entry> {
        if !self.safe_directory() {
            return Vec::new();
        }
        let Ok(entries) = fs::read_dir(&self.directory) else { return Vec::new() };
        entries.flatten().filter_map(|entry| {
            let path = entry.path();
            let id = id_from_path(&path)?;
            let meta = fs::symlink_metadata(&path).ok()?;
            if !meta.is_file() { return None; }
            let mut file = File::open(&path).ok()?;
            let header = read_header(&mut file)?;
            (header.track.id == id).then(|| Entry { path, used: meta.modified().unwrap_or(SystemTime::UNIX_EPOCH), bytes: meta.len() })
        }).collect()
    }

    fn safe_directory(&self) -> bool {
        match fs::symlink_metadata(&self.directory) {
            Ok(meta) => meta.is_dir() && self.directory.parent().and_then(|p| p.canonicalize().ok())
                .zip(self.directory.canonicalize().ok()).is_some_and(|(root, dir)| dir == root.join(DIR)),
            Err(error) => error.kind() == std::io::ErrorKind::NotFound,
        }
    }

    fn path(&self, id: &str) -> Option<PathBuf> {
        if !is_id(id) || !self.safe_directory() {
            return None;
        }
        let path = self.directory.join(format!("{id}{SUFFIX}"));
        if fs::symlink_metadata(&path).is_ok_and(|m| !m.is_file()) {
            return None;
        }
        Some(path)
    }
}

fn read_quota(path: &Path) -> Result<Option<u32>> {
    let meta = match fs::symlink_metadata(path) {
        Ok(meta) => meta,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(e.into()),
    };
    ensure!(meta.is_file() && meta.len() <= 64, "unknown cache quota preference");
    let text = fs::read_to_string(path)?;
    let mb: u32 = text.strip_prefix(QUOTA_TAG).and_then(|s| s.strip_suffix("\n"))
        .context("unknown cache quota preference")?.parse()?;
    ensure!(LIMITS_MB.contains(&mb), "unsupported cache quota");
    Ok(Some(mb))
}

fn id_from_path(path: &Path) -> Option<&str> {
    let id = path.file_name()?.to_str()?.strip_suffix(SUFFIX)?;
    is_id(id).then_some(id)
}

fn read_header(file: &mut File) -> Option<Header> {
    let mut prefix = [0; TAG.len() + 4];
    file.read_exact(&mut prefix).ok()?;
    if !prefix.starts_with(TAG) {
        return None;
    }
    let n = u32::from_le_bytes(prefix[TAG.len()..].try_into().ok()?) as usize;
    if n > MAX_HEADER {
        return None;
    }
    let mut json = vec![0; n];
    file.read_exact(&mut json).ok()?;
    let header: Header = serde_json::from_slice(&json).ok()?;
    if !(1..=MAX_CACHE_FILE).contains(&header.bytes) {
        return None;
    }
    let len = (prefix.len() + n) as u64 + header.bytes;
    (file.metadata().ok()?.len() == len).then_some(header)
}

/// Before deleting a cache entry, verify the private envelope and its content hash.
/// No merely matching filename can authorize deletion.
fn owned_payload(path: &Path) -> bool {
    let Some(id) = id_from_path(path) else { return false; };
    if !fs::symlink_metadata(path).is_ok_and(|m| m.is_file()) { return false; }
    let Ok(mut file) = File::open(path) else { return false; };
    let Some(header) = read_header(&mut file) else { return false; };
    if header.track.id != id { return false; }
    let mut hash = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    let mut remaining = header.bytes;
    while remaining != 0 {
        let n = remaining.min(buf.len() as u64) as usize;
        if file.read_exact(&mut buf[..n]).is_err() { return false; }
        hash.update(&buf[..n]);
        remaining -= n as u64;
    }
    format!("{PREFIX}{:x}", hash.finalize()) == id
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn quota_persists_and_rejects_unknown_values() {
        let dir = tempfile::tempdir().unwrap();
        let cache = Cache::new(dir.path());
        assert_eq!(cache.quota_mb(), DEFAULT_MB);
        cache.set_quota(512, false).unwrap();
        assert_eq!(cache.quota_mb(), 512);
        assert_eq!(Cache::new(dir.path()).quota_mb(), 512);
        assert!(cache.set_quota(42, true).is_err());
        assert_eq!(cache.quota_mb(), 512);
        cache.set_quota(128, false).unwrap(); // Empty cache needs no eviction.
        assert_eq!(Cache::new(dir.path()).quota_mb(), 128);
        let config = dir.path().join(DIR).join(QUOTA);
        fs::write(&config, b"unrelated fixture").unwrap();
        assert!(cache.set_quota(256, false).is_err());
        assert_eq!(cache.quota_mb(), 128);
        assert_eq!(fs::read(config).unwrap(), b"unrelated fixture");
    }

    #[test]
    fn active_copy_is_protected() {
        let dir = tempfile::tempdir().unwrap();
        let cache = Cache::new(dir.path());
        let id = format!("{PREFIX}{}", "a".repeat(64));
        let path = cache.directory.join(format!("{id}{SUFFIX}"));
        assert!(!cache.protected(&path));
        *cache.active.lock().unwrap() = Some(id);
        assert!(cache.protected(&path));
        assert!(cache.protected(&cache.directory.join("unrelated")));
    }

    #[test]
    fn owned_payload_requires_envelope_and_matching_hash() {
        let dir = tempfile::tempdir().unwrap();
        let bytes = b"synthetic-cache-fixture";
        let id = format!("{PREFIX}{:x}", Sha256::digest(bytes));
        let path = dir.path().join(format!("{id}{SUFFIX}"));
        let header = Header {
            track: Track { id, ..Track::default() },
            format: Format::Mp3, duration_ms: 1, bytes: bytes.len() as u64,
        };
        let json = serde_json::to_vec(&header).unwrap();
        let mut f = File::create(&path).unwrap();
        f.write_all(TAG).unwrap();
        f.write_all(&(json.len() as u32).to_le_bytes()).unwrap();
        f.write_all(&json).unwrap();
        f.write_all(bytes).unwrap();
        drop(f);
        assert!(owned_payload(&path));
        let mut f = fs::OpenOptions::new().write(true).open(&path).unwrap();
        use std::io::{Seek, SeekFrom};
        f.seek(SeekFrom::End(-1)).unwrap();
        f.write_all(b"?").unwrap();
        drop(f);
        assert!(!owned_payload(&path));
        assert!(!owned_payload(&dir.path().join("arbitrary")));
    }
}
