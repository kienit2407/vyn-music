//! Reader and candidate single-owner writer for the legacy outer RON map.
//! Not connected to eframe or to the live application container. Callers must
//! explicitly hand off the sole writer before activating this implementation.
use crate::session::{RestoreDisposition, SESSION_KEY, Session};
use serde::{
    Deserialize, Deserializer,
    de::{self, MapAccess, Visitor},
};
use std::{
    collections::BTreeMap,
    ffi::OsString,
    fmt,
    fs::{self, File, OpenOptions},
    io::{self, Read, Write},
    path::{Path, PathBuf},
};

const MAX_STATE_BYTES: u64 = 64 * 1024 * 1024;

/// Errors contain no stored values, account details or file paths.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StorageError {
    InvalidPath,
    InvalidOuter,
    InvalidSession,
    UnsupportedSessionFields,
    InvalidSelection,
    TooLarge,
    WriterUnavailable,
    ExternalChange,
    NoBackup,
    RecoveryRequired,
    NoPendingRecovery,
    Io {
        operation: &'static str,
        kind: io::ErrorKind,
    },
}

impl fmt::Display for StorageError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Io { operation, kind } => write!(f, "storage {operation}: {kind:?}"),
            other => write!(f, "storage: {other:?}"),
        }
    }
}

impl std::error::Error for StorageError {}

fn io_error(operation: &'static str, e: io::Error) -> StorageError {
    StorageError::Io {
        operation,
        kind: e.kind(),
    }
}

/// Unknown outer keys and their exact string values remain opaque, never
/// interpreted as credentials or silently reinitialized after a parse error.
#[derive(Clone, Default, PartialEq, Eq)]
pub struct LegacyDocument {
    entries: BTreeMap<String, String>,
}

// eframe uses HashMap<String, String>. Reject duplicate keys instead of
// silently losing one when rewriting an ambiguous/malformed input.
struct UniqueMap(BTreeMap<String, String>);

impl<'de> Deserialize<'de> for UniqueMap {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        struct MapVisitor;
        impl<'de> Visitor<'de> for MapVisitor {
            type Value = UniqueMap;
            fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.write_str("a map of unique string keys and string values")
            }
            fn visit_map<A: MapAccess<'de>>(self, mut map: A) -> Result<Self::Value, A::Error> {
                let mut values = BTreeMap::new();
                while let Some((key, value)) = map.next_entry::<String, String>()? {
                    if values.insert(key, value).is_some() {
                        return Err(de::Error::custom("duplicate state key"));
                    }
                }
                Ok(UniqueMap(values))
            }
        }
        deserializer.deserialize_map(MapVisitor)
    }
}

impl LegacyDocument {
    pub fn decode(bytes: &[u8]) -> Result<Self, StorageError> {
        if bytes.len() as u64 > MAX_STATE_BYTES {
            return Err(StorageError::TooLarge);
        }
        let text = std::str::from_utf8(bytes).map_err(|_| StorageError::InvalidOuter)?;
        let UniqueMap(entries) = ron::de::from_str(text).map_err(|_| StorageError::InvalidOuter)?;
        Ok(Self { entries })
    }

    pub fn encode(&self) -> Result<Vec<u8>, StorageError> {
        let bytes = ron::ser::to_string_pretty(&self.entries, ron::ser::PrettyConfig::default())
            .map_err(|_| StorageError::InvalidOuter)?
            .into_bytes();
        if bytes.len() as u64 > MAX_STATE_BYTES {
            return Err(StorageError::TooLarge);
        }
        Ok(bytes)
    }

    pub fn get(&self, key: &str) -> Option<&str> {
        self.entries.get(key).map(String::as_str)
    }

    pub fn session(&self) -> Result<Option<Session>, StorageError> {
        self.get(SESSION_KEY)
            .map(|raw| serde_json::from_str(raw).map_err(|_| StorageError::InvalidSession))
            .transpose()
    }

    /// Updating an existing future/unknown inner schema is deliberately refused.
    /// Reading it does not mutate or erase the raw string; a later explicit
    /// migration can handle that version rather than dropping unknown data.
    pub fn replace_session(&mut self, session: &Session) -> Result<(), StorageError> {
        if session.restore_disposition(false) == RestoreDisposition::Ignore {
            return Err(StorageError::InvalidSelection);
        }
        if let Some(raw) = self.get(SESSION_KEY) {
            let _: Session = serde_json::from_str(raw).map_err(|_| StorageError::InvalidSession)?;
            let value: serde_json::Value =
                serde_json::from_str(raw).map_err(|_| StorageError::InvalidSession)?;
            let keys = value.as_object().ok_or(StorageError::InvalidSession)?;
            if keys.keys().any(|key| !known_session_field(key)) || !known_nested_session(&value) {
                return Err(StorageError::UnsupportedSessionFields);
            }
        }
        // serde's declaration order and omission rules belong to Session.
        let value = serde_json::to_string(session).map_err(|_| StorageError::InvalidSession)?;
        self.entries.insert(SESSION_KEY.into(), value);
        Ok(())
    }
}

fn known_session_field(key: &str) -> bool {
    if matches!(
        key,
        "queue"
            | "index"
            | "position_ms"
            | "duration_ms"
            | "listened_at"
            | "playing_as"
            | "unshuffled"
            | "mixed"
            | "queue_radio_rows"
            | "queue_manual_rows"
            | "queue_joined_ids"
            | "list"
    ) {
        return true;
    }
    #[cfg(feature = "mobile-queue")]
    if matches!(
        key,
        "mobile_closed" | "mobile_shuffle_mode" | "mobile_shuffle_pins"
    ) {
        return true;
    }
    false
}

/// Additional fields nested in a track, artist, album or thumbnail must not be
/// erased either. The exact legacy DTO still decodes unknown values for read.
fn known_nested_session(value: &serde_json::Value) -> bool {
    fn keys(value: &serde_json::Value, allowed: &[&str]) -> bool {
        value
            .as_object()
            .is_some_and(|obj| obj.keys().all(|name| allowed.contains(&name.as_str())))
    }
    fn track(value: &serde_json::Value) -> bool {
        keys(
            value,
            &[
                "id",
                "title",
                "artists",
                "album",
                "duration",
                "thumbs",
                "track_nr",
                "plays",
                "music_video",
                "video",
                "explicit",
                "stands_for",
            ],
        ) && value["artists"]
            .as_array()
            .is_some_and(|artists| artists.iter().all(|a| keys(a, &["id", "name"])))
            && (value["album"].is_null() || keys(&value["album"], &["id", "name"]))
            && value["thumbs"]
                .as_array()
                .is_some_and(|thumbs| thumbs.iter().all(|t| keys(t, &["url", "width", "height"])))
    }
    value["queue"]
        .as_array()
        .is_some_and(|q| q.iter().all(track))
        && (value["playing_as"].is_null() || track(&value["playing_as"]))
}

/// A failed return means the primary file was not renamed by this operation.
/// A successful rename is reported even when a subsequent directory sync
/// cannot be verified; that outcome isn't a failed write to retry blindly.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CommitOutcome {
    Unchanged,
    Published {
        directory_synced: bool,
        previous_backup: BackupState,
    },
}

/// Publication and backup promotion are separate atomic renames. A crash or
/// promotion failure after primary publication leaves the previous generation
/// in the durable pending file and must not be reported as a failed save.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BackupState {
    NotChanged,
    Promoted { directory_synced: bool },
    PendingRecovery,
}

/// Non-cloneable candidate writer: a process-visible advisory lease protects
/// cooperating writers for this filename. The old eframe writer does not use
/// it: never activate both. Byte comparison before publishing also detects
/// changes made since this store opened, but isn't a lock against other tools.
pub struct AtomicStore {
    path: PathBuf,
    backup: PathBuf,
    pending: PathBuf,
    rescue: PathBuf,
    _lease: File,
    original: Option<Vec<u8>>,
    document: LegacyDocument,
}

impl AtomicStore {
    /// Open a path supplied by the sole owner. The directory must exist. A
    /// missing original means a new empty document, not a malformed old one.
    /// The persistent, empty lock file is never unlinked (avoids lock inode races).
    pub fn open(path: &Path) -> Result<Self, StorageError> {
        let name = path.file_name().ok_or(StorageError::InvalidPath)?;
        let parent = path
            .parent()
            .filter(|p| !p.as_os_str().is_empty())
            .ok_or(StorageError::InvalidPath)?;
        if !parent.is_dir() {
            return Err(StorageError::InvalidPath);
        }
        let backup = with_suffix(parent, name, ".vyn-core-prev");
        let pending = with_suffix(parent, name, ".vyn-core-pending");
        let rescue = with_suffix(parent, name, ".vyn-core-before-rollback");
        let lock_path = with_suffix(parent, name, ".vyn-core-lock");
        check_regular(path)?;
        check_regular(&lock_path)?;
        let lease = private_options()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(&lock_path)
            .map_err(|e| io_error("open lease", e))?;
        match lease.try_lock() {
            Ok(()) => {}
            Err(fs::TryLockError::WouldBlock) => return Err(StorageError::WriterUnavailable),
            Err(fs::TryLockError::Error(e)) => return Err(io_error("lock lease", e)),
        }
        let original = read_regular(path)?;
        let document = match original.as_deref() {
            Some(bytes) => LegacyDocument::decode(bytes)?,
            None => LegacyDocument::default(),
        };
        Ok(Self {
            path: path.to_owned(),
            backup,
            pending,
            rescue,
            _lease: lease,
            original,
            document,
        })
    }

    pub fn document(&self) -> &LegacyDocument {
        &self.document
    }

    pub fn save_session(&mut self, session: &Session) -> Result<CommitOutcome, StorageError> {
        self.save_with_before_publish(session, || Ok(()))
    }

    fn save_with_before_publish(
        &mut self,
        session: &Session,
        before_publish: impl FnOnce() -> Result<(), StorageError>,
    ) -> Result<CommitOutcome, StorageError> {
        let mut next = self.document.clone();
        next.replace_session(session)?;
        self.ensure_unchanged()?;
        self.check_pending_before_save()?;
        if next == self.document {
            return Ok(CommitOutcome::Unchanged);
        }
        check_regular(&self.backup)?;
        let encoded = next.encode()?;
        let had_original = self.original.is_some();
        // Stage the current primary bytes in a *separate*, durable pending
        // generation. Do not overwrite the last real rollback version yet.
        if let Some(bytes) = &self.original {
            let durable = publish(&self.pending, bytes, || self.ensure_unchanged())?;
            if !durable {
                return Err(StorageError::Io {
                    operation: "pending directory sync",
                    kind: io::ErrorKind::Other,
                });
            }
        }
        let directory_synced = publish(&self.path, &encoded, || {
            self.ensure_unchanged()?;
            before_publish()
        })?;
        self.document = next;
        self.original = Some(encoded);
        let previous_backup = if had_original {
            if directory_synced {
                self.promote_pending()
            } else {
                BackupState::PendingRecovery
            }
        } else {
            BackupState::NotChanged
        };
        Ok(CommitOutcome::Published {
            directory_synced,
            previous_backup,
        })
    }

    /// Explicit rollback. Never run on startup automatically. A distinct
    /// pending generation takes precedence over the previous committed backup.
    /// Preserve the current primary in a separate rescue before publishing.
    pub fn restore_previous(&mut self) -> Result<CommitOutcome, StorageError> {
        self.ensure_unchanged()?;
        let pending = read_regular(&self.pending)?;
        let pending_is_redundant = pending.is_some() && pending == self.original;
        let (bytes, from_pending) = match pending.filter(|p| Some(p) != self.original.as_ref()) {
            Some(pending) => (pending, true),
            None => (
                read_regular(&self.backup)?.ok_or(StorageError::NoBackup)?,
                false,
            ),
        };
        let next = LegacyDocument::decode(&bytes)?;
        next.session()?;
        if self.original.as_ref() == Some(&bytes) {
            return Ok(CommitOutcome::Unchanged);
        }
        if let Some(current) = &self.original {
            let durable = publish(&self.rescue, current, || self.ensure_unchanged())?;
            if !durable {
                return Err(StorageError::Io {
                    operation: "rescue directory sync",
                    kind: io::ErrorKind::Other,
                });
            }
        }
        if pending_is_redundant {
            // This is only a candidate-owned failed-write snapshot of the
            // unchanged primary, now also preserved in rescue. Do not let it
            // masquerade as a distinct recovery version after rollback.
            self.ensure_unchanged()?;
            fs::remove_file(&self.pending).map_err(|e| io_error("retire redundant pending", e))?;
            if !sync_parent(&self.pending) {
                return Err(StorageError::Io {
                    operation: "retire pending directory sync",
                    kind: io::ErrorKind::Other,
                });
            }
        }
        let directory_synced = publish(&self.path, &bytes, || self.ensure_unchanged())?;
        self.document = next;
        self.original = Some(bytes);
        // Promote the restored pending generation into backup so a retry of
        // restore_previous() is idempotent and never clobbers the rescue copy.
        let previous_backup = if from_pending {
            if directory_synced {
                self.promote_pending()
            } else {
                BackupState::PendingRecovery
            }
        } else {
            BackupState::NotChanged
        };
        Ok(CommitOutcome::Published {
            directory_synced,
            previous_backup,
        })
    }

    /// Explicit recovery decision when a primary was published but its earlier
    /// generation was not promoted. Keep the currently published primary and
    /// finish the backup instead of automatically rolling back.
    pub fn finalize_pending_backup(&mut self) -> Result<BackupState, StorageError> {
        self.ensure_unchanged()?;
        if self.original.is_none() {
            return Err(StorageError::RecoveryRequired);
        }
        let bytes = read_regular(&self.pending)?.ok_or(StorageError::NoPendingRecovery)?;
        if self.original.as_ref() == Some(&bytes) {
            return Err(StorageError::NoPendingRecovery);
        }
        LegacyDocument::decode(&bytes)?.session()?;
        Ok(self.promote_pending())
    }

    fn check_pending_before_save(&self) -> Result<(), StorageError> {
        if let Some(bytes) = read_regular(&self.pending)? {
            if self.original.as_ref() != Some(&bytes) {
                return Err(StorageError::RecoveryRequired);
            }
        }
        if self.original.is_none() && read_regular(&self.backup)?.is_some() {
            return Err(StorageError::RecoveryRequired);
        }
        Ok(())
    }

    // Once the primary rename has succeeded, do not return a failed commit if
    // this secondary publication fails. The pending bytes are still available.
    fn promote_pending(&self) -> BackupState {
        let ready =
            check_regular(&self.pending).ok() == Some(true) && check_regular(&self.backup).is_ok();
        if ready && fs::rename(&self.pending, &self.backup).is_ok() {
            BackupState::Promoted {
                directory_synced: sync_parent(&self.backup),
            }
        } else {
            BackupState::PendingRecovery
        }
    }

    fn ensure_unchanged(&self) -> Result<(), StorageError> {
        if read_regular(&self.path)? != self.original {
            return Err(StorageError::ExternalChange);
        }
        Ok(())
    }
}

fn with_suffix(parent: &Path, name: &std::ffi::OsStr, suffix: &str) -> PathBuf {
    let mut file = OsString::from(name);
    file.push(suffix);
    parent.join(file)
}

fn private_options() -> OpenOptions {
    let mut options = OpenOptions::new();
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    options
}

fn check_regular(path: &Path) -> Result<bool, StorageError> {
    match fs::symlink_metadata(path) {
        Ok(meta) if meta.is_file() => Ok(true),
        Ok(_) => Err(StorageError::InvalidPath),
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(false),
        Err(e) => Err(io_error("inspect", e)),
    }
}

fn read_regular(path: &Path) -> Result<Option<Vec<u8>>, StorageError> {
    let expected = match fs::symlink_metadata(path) {
        Ok(meta) if meta.is_file() => meta,
        Ok(_) => return Err(StorageError::InvalidPath),
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(io_error("inspect", e)),
    };
    let file = File::open(path).map_err(|e| io_error("open", e))?;
    let actual = file.metadata().map_err(|e| io_error("inspect open", e))?;
    if !actual.is_file() {
        return Err(StorageError::InvalidPath);
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::MetadataExt;
        if expected.dev() != actual.dev() || expected.ino() != actual.ino() {
            return Err(StorageError::ExternalChange);
        }
    }
    #[cfg(not(unix))]
    let _ = expected;
    let mut bytes = Vec::new();
    file.take(MAX_STATE_BYTES + 1)
        .read_to_end(&mut bytes)
        .map_err(|e| io_error("read", e))?;
    if bytes.len() as u64 > MAX_STATE_BYTES {
        return Err(StorageError::TooLarge);
    }
    Ok(Some(bytes))
}

struct OwnedTemp(Option<PathBuf>);
impl Drop for OwnedTemp {
    fn drop(&mut self) {
        // Only our freshly created temporary file, never the original or backup.
        if let Some(path) = self.0.take() {
            let _ = fs::remove_file(path);
        }
    }
}

/// Write+sync a private same-directory temp, perform the last conflict check,
/// rename to publish, then sync the directory. No unlink-then-rename fallback.
fn publish(
    target: &Path,
    bytes: &[u8],
    before_publish: impl FnOnce() -> Result<(), StorageError>,
) -> Result<bool, StorageError> {
    check_regular(target)?;
    let parent = target.parent().ok_or(StorageError::InvalidPath)?;
    let filename = target.file_name().ok_or(StorageError::InvalidPath)?;
    let temp = with_suffix(
        parent,
        filename,
        &format!(".vyn-tmp-{}", uuid::Uuid::new_v4()),
    );
    // Declare cleanup before file so the file handle closes before unlinking on error.
    let mut cleanup = OwnedTemp(None);
    let mut file = private_options()
        .write(true)
        .create_new(true)
        .open(&temp)
        .map_err(|e| io_error("create temporary", e))?;
    cleanup.0 = Some(temp.clone());
    file.write_all(bytes)
        .map_err(|e| io_error("write temporary", e))?;
    file.sync_all().map_err(|e| io_error("sync temporary", e))?;
    drop(file);
    before_publish()?;
    check_regular(target)?;
    fs::rename(&temp, target).map_err(|e| io_error("publish", e))?;
    cleanup.0 = None;
    Ok(sync_parent(target))
}

fn sync_parent(target: &Path) -> bool {
    target
        .parent()
        .and_then(|parent| File::open(parent).ok())
        .is_some_and(|dir| dir.sync_all().is_ok())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    struct Sandbox(PathBuf);
    impl Sandbox {
        fn new() -> Self {
            let dir = std::env::temp_dir().join(format!("vyn-state-test-{}", uuid::Uuid::new_v4()));
            fs::create_dir(&dir).unwrap();
            Self(dir)
        }
        fn path(&self) -> PathBuf {
            self.0.join("app.ron")
        }
        fn named(&self, name: &str) -> PathBuf {
            self.0.join(name)
        }
        fn has_temp(&self) -> bool {
            fs::read_dir(&self.0).unwrap().any(|entry| {
                entry
                    .unwrap()
                    .file_name()
                    .to_string_lossy()
                    .contains(".vyn-tmp-")
            })
        }
    }
    impl Drop for Sandbox {
        fn drop(&mut self) {
            // Only this test-owned UUID directory.
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    fn session_value() -> serde_json::Value {
        json!({
            "queue":[{"id":"fixture-song","title":"Fixture audio","artists":[],
                      "album":null,"duration":90,"thumbs":[],"track_nr":null,"plays":null}],
            "index":0,"position_ms":5000,"duration_ms":90000,
        })
    }

    fn session_at(position: u64) -> Session {
        let mut value = session_value();
        value["position_ms"] = json!(position);
        serde_json::from_value(value).unwrap()
    }

    const OTHER_VALUE: &str = "opaque ☃\nfixture \"quoted\" {JSON}";

    fn original_with_session(session: &str) -> Vec<u8> {
        let mut entries = std::collections::HashMap::<String, String>::new();
        entries.insert(SESSION_KEY.into(), session.into());
        entries.insert("fixture-setting".into(), OTHER_VALUE.into());
        entries.insert("fixture-future".into(), "{\"extension\":true}".into());
        // Exact outer format the legacy eframe writer uses.
        ron::Options::default()
            .to_string_pretty(&entries, Default::default())
            .unwrap()
            .into_bytes()
    }

    fn write_fixture(sandbox: &Sandbox) -> Vec<u8> {
        let original = original_with_session(&session_value().to_string());
        fs::write(sandbox.path(), &original).unwrap();
        original
    }

    #[test]
    fn typed_projection_preserves_unknown_outer_values_and_old_ron_reader() {
        let raw = original_with_session(&session_value().to_string());
        let mut doc = LegacyDocument::decode(&raw).unwrap();
        assert_eq!(doc.session().unwrap().unwrap().position_ms, 5000);
        assert_eq!(doc.get("fixture-setting"), Some(OTHER_VALUE));
        doc.replace_session(&session_at(12000)).unwrap();
        let encoded = doc.encode().unwrap();
        let old_reader: std::collections::HashMap<String, String> =
            ron::de::from_str(std::str::from_utf8(&encoded).unwrap()).unwrap();
        assert_eq!(old_reader["fixture-setting"], OTHER_VALUE);
        assert_eq!(old_reader["fixture-future"], "{\"extension\":true}");
        let decoded: Session = serde_json::from_str(&old_reader[SESSION_KEY]).unwrap();
        assert_eq!(decoded.position_ms, 12000);
    }

    #[test]
    fn malformed_outer_and_duplicate_keys_are_not_empty_recovery() {
        for invalid in [
            b"bad ron".as_slice(),
            b"{\"x\": 1}",
            b"{\"x\": \"one\", \"x\": \"two\"}",
            &[0xff],
        ] {
            assert!(matches!(
                LegacyDocument::decode(invalid),
                Err(StorageError::InvalidOuter)
            ));
        }
        let scratch = Sandbox::new();
        fs::write(scratch.path(), "truncated {").unwrap();
        assert!(matches!(
            AtomicStore::open(&scratch.path()),
            Err(StorageError::InvalidOuter)
        ));
        assert_eq!(fs::read(scratch.path()).unwrap(), b"truncated {");
        assert!(!scratch.named("app.ron.vyn-core-prev").exists());
    }

    #[test]
    fn malformed_or_future_inner_content_is_not_overwritten() {
        let mut invalid = LegacyDocument::decode(&original_with_session("{truncated")).unwrap();
        assert_eq!(
            invalid.replace_session(&session_at(9000)),
            Err(StorageError::InvalidSession)
        );
        assert_eq!(invalid.get(SESSION_KEY), Some("{truncated"));
        let mut future = session_value();
        future["future-session-version"] = json!(2);
        let unknown = future.to_string();
        let mut doc = LegacyDocument::decode(&original_with_session(&unknown)).unwrap();
        assert!(doc.session().unwrap().is_some());
        assert_eq!(
            doc.replace_session(&session_at(9000)),
            Err(StorageError::UnsupportedSessionFields)
        );
        assert_eq!(doc.get(SESSION_KEY), Some(unknown.as_str()));

        let mut nested = session_value();
        nested["queue"][0]["future-track-field"] = json!("fixture");
        let unknown = nested.to_string();
        let mut doc = LegacyDocument::decode(&original_with_session(&unknown)).unwrap();
        assert_eq!(
            doc.replace_session(&session_at(9000)),
            Err(StorageError::UnsupportedSessionFields)
        );
        assert_eq!(doc.get(SESSION_KEY), Some(unknown.as_str()));
    }

    #[test]
    fn exclusive_writer_lease_and_new_document_commit() {
        let scratch = Sandbox::new();
        let mut store = AtomicStore::open(&scratch.path()).unwrap();
        assert!(store.document().session().unwrap().is_none());
        assert!(!scratch.path().exists());
        assert!(matches!(
            AtomicStore::open(&scratch.path()),
            Err(StorageError::WriterUnavailable)
        ));
        assert_eq!(store.restore_previous(), Err(StorageError::NoBackup));
        assert!(matches!(
            store.save_session(&session_at(1000)).unwrap(),
            CommitOutcome::Published { .. }
        ));
        assert!(!scratch.named("app.ron.vyn-core-prev").exists());
        drop(store);
        let reopened = AtomicStore::open(&scratch.path()).unwrap();
        assert_eq!(
            reopened.document().session().unwrap().unwrap().position_ms,
            1000
        );
    }

    #[test]
    fn save_is_atomic_at_file_boundary_preserves_backup_and_survives_reopen() {
        let scratch = Sandbox::new();
        let original = write_fixture(&scratch);
        let mut store = AtomicStore::open(&scratch.path()).unwrap();
        assert!(matches!(
            store.save_session(&session_at(17000)).unwrap(),
            CommitOutcome::Published { .. }
        ));
        assert_eq!(
            fs::read(scratch.named("app.ron.vyn-core-prev")).unwrap(),
            original
        );
        let new = fs::read(scratch.path()).unwrap();
        assert_ne!(new, original);
        assert_eq!(
            store.save_session(&session_at(17000)).unwrap(),
            CommitOutcome::Unchanged
        );
        assert_eq!(new, fs::read(scratch.path()).unwrap());
        assert!(!scratch.has_temp());
        drop(store);
        let read = AtomicStore::open(&scratch.path()).unwrap();
        assert_eq!(read.document().get("fixture-setting"), Some(OTHER_VALUE));
        assert_eq!(
            read.document().session().unwrap().unwrap().position_ms,
            17000
        );
    }

    #[test]
    fn explicit_restore_keeps_both_previous_and_rescue_bytes() {
        let scratch = Sandbox::new();
        let original = write_fixture(&scratch);
        let mut store = AtomicStore::open(&scratch.path()).unwrap();
        store.save_session(&session_at(19000)).unwrap();
        let updated = fs::read(scratch.path()).unwrap();
        assert!(matches!(
            store.restore_previous().unwrap(),
            CommitOutcome::Published { .. }
        ));
        assert_eq!(fs::read(scratch.path()).unwrap(), original);
        assert_eq!(
            fs::read(scratch.named("app.ron.vyn-core-prev")).unwrap(),
            original
        );
        assert_eq!(
            fs::read(scratch.named("app.ron.vyn-core-before-rollback")).unwrap(),
            updated
        );
        assert_eq!(
            store.document().session().unwrap().unwrap().position_ms,
            5000
        );
        assert_eq!(store.restore_previous().unwrap(), CommitOutcome::Unchanged);
    }

    #[test]
    fn pre_publish_failure_keeps_primary_and_in_memory_commit_then_explicit_retry() {
        let scratch = Sandbox::new();
        let original = write_fixture(&scratch);
        let mut store = AtomicStore::open(&scratch.path()).unwrap();
        let injected = StorageError::Io {
            operation: "fixture failure",
            kind: io::ErrorKind::Other,
        };
        let failed = store.save_with_before_publish(&session_at(19000), || Err(injected));
        assert_eq!(failed, Err(injected));
        assert_eq!(fs::read(scratch.path()).unwrap(), original);
        assert_eq!(
            store.document().session().unwrap().unwrap().position_ms,
            5000
        );
        assert!(!scratch.named("app.ron.vyn-core-prev").exists());
        assert_eq!(
            fs::read(scratch.named("app.ron.vyn-core-pending")).unwrap(),
            original
        );
        assert!(!scratch.has_temp());
        store.save_session(&session_at(19000)).unwrap();
        assert_eq!(
            store.document().session().unwrap().unwrap().position_ms,
            19000
        );
    }

    #[test]
    fn backup_failure_does_not_publish_or_change_projection() {
        let scratch = Sandbox::new();
        let original = write_fixture(&scratch);
        let mut store = AtomicStore::open(&scratch.path()).unwrap();
        fs::create_dir(scratch.named("app.ron.vyn-core-prev")).unwrap();
        assert_eq!(
            store.save_session(&session_at(9000)),
            Err(StorageError::InvalidPath)
        );
        assert_eq!(fs::read(scratch.path()).unwrap(), original);
        assert_eq!(
            store.document().session().unwrap().unwrap().position_ms,
            5000
        );
        assert!(!scratch.has_temp());
    }

    #[test]
    fn unexpected_other_writer_change_is_not_overwritten() {
        let scratch = Sandbox::new();
        write_fixture(&scratch);
        let mut store = AtomicStore::open(&scratch.path()).unwrap();
        let new_original =
            original_with_session(&serde_json::to_string(&session_at(21000)).unwrap());
        fs::write(scratch.path(), &new_original).unwrap();
        assert_eq!(
            store.save_session(&session_at(9000)),
            Err(StorageError::ExternalChange)
        );
        assert_eq!(fs::read(scratch.path()).unwrap(), new_original);
        assert!(!scratch.named("app.ron.vyn-core-prev").exists());
        assert_eq!(
            store.document().session().unwrap().unwrap().position_ms,
            5000
        );
    }

    #[test]
    fn invalid_selection_never_creates_session() {
        let scratch = Sandbox::new();
        let mut store = AtomicStore::open(&scratch.path()).unwrap();
        let mut invalid = session_at(1000);
        invalid.index = 99;
        assert_eq!(
            store.save_session(&invalid),
            Err(StorageError::InvalidSelection)
        );
        assert!(!scratch.path().exists());
    }

    #[test]
    fn failed_second_publish_keeps_actual_previous_rollback_generation() {
        let scratch = Sandbox::new();
        let initial = write_fixture(&scratch);
        let mut store = AtomicStore::open(&scratch.path()).unwrap();
        store.save_session(&session_at(12000)).unwrap();
        let current = fs::read(scratch.path()).unwrap();
        let injected = StorageError::Io {
            operation: "fixture failure",
            kind: io::ErrorKind::Other,
        };
        assert_eq!(
            store.save_with_before_publish(&session_at(13000), || Err(injected)),
            Err(injected)
        );
        assert_eq!(fs::read(scratch.path()).unwrap(), current);
        assert_eq!(
            fs::read(scratch.named("app.ron.vyn-core-prev")).unwrap(),
            initial
        );
        assert_eq!(
            fs::read(scratch.named("app.ron.vyn-core-pending")).unwrap(),
            current
        );
        // The redundant pending is not mistaken for the true previous version.
        store.restore_previous().unwrap();
        assert_eq!(fs::read(scratch.path()).unwrap(), initial);
        assert!(!scratch.named("app.ron.vyn-core-pending").exists());
        assert_eq!(
            fs::read(scratch.named("app.ron.vyn-core-before-rollback")).unwrap(),
            current
        );
    }

    #[test]
    fn crash_window_between_primary_and_backup_promotion_can_finalize_without_rollback() {
        let scratch = Sandbox::new();
        let original = write_fixture(&scratch);
        let mut store = AtomicStore::open(&scratch.path()).unwrap();
        let backup = scratch.named("app.ron.vyn-core-prev");
        let result = store
            .save_with_before_publish(&session_at(14000), || {
                // Force the later backup promotion to fail, after the primary
                // temp and pending generation are durable.
                fs::create_dir(&backup).unwrap();
                Ok(())
            })
            .unwrap();
        assert!(matches!(
            result,
            CommitOutcome::Published {
                previous_backup: BackupState::PendingRecovery,
                ..
            }
        ));
        assert_eq!(
            fs::read(scratch.named("app.ron.vyn-core-pending")).unwrap(),
            original
        );
        assert_eq!(
            store.document().session().unwrap().unwrap().position_ms,
            14000
        );
        drop(store);
        fs::remove_dir(backup).unwrap();
        let mut reopened = AtomicStore::open(&scratch.path()).unwrap();
        assert_eq!(
            reopened.save_session(&session_at(15000)),
            Err(StorageError::RecoveryRequired)
        );
        assert!(matches!(
            reopened.finalize_pending_backup().unwrap(),
            BackupState::Promoted { .. }
        ));
        assert_eq!(
            reopened.document().session().unwrap().unwrap().position_ms,
            14000
        );
        assert_eq!(
            fs::read(scratch.named("app.ron.vyn-core-prev")).unwrap(),
            original
        );
        assert!(!scratch.named("app.ron.vyn-core-pending").exists());
        reopened.save_session(&session_at(15000)).unwrap();
    }

    #[test]
    fn missing_primary_with_existing_backup_never_defaults_over_old_data() {
        let scratch = Sandbox::new();
        let original = original_with_session(&session_value().to_string());
        fs::write(scratch.named("app.ron.vyn-core-prev"), &original).unwrap();
        let mut reopened = AtomicStore::open(&scratch.path()).unwrap();
        assert_eq!(
            reopened.save_session(&session_at(1000)),
            Err(StorageError::RecoveryRequired)
        );
        assert!(!scratch.path().exists());
        reopened.restore_previous().unwrap();
        assert_eq!(fs::read(scratch.path()).unwrap(), original);
    }
    #[cfg(unix)]
    #[test]
    fn state_and_backup_new_files_are_private_and_symlink_primary_is_rejected() {
        use std::os::unix::fs::{PermissionsExt, symlink};
        let scratch = Sandbox::new();
        write_fixture(&scratch);
        let mut store = AtomicStore::open(&scratch.path()).unwrap();
        store.save_session(&session_at(16000)).unwrap();
        for file in [
            scratch.path(),
            scratch.named("app.ron.vyn-core-prev"),
            scratch.named("app.ron.vyn-core-lock"),
        ] {
            assert_eq!(fs::metadata(file).unwrap().permissions().mode() & 0o077, 0);
        }
        drop(store);
        let other = Sandbox::new();
        let payload = write_fixture(&other);
        let link_dir = Sandbox::new();
        symlink(other.path(), link_dir.path()).unwrap();
        assert!(matches!(
            AtomicStore::open(&link_dir.path()),
            Err(StorageError::InvalidPath)
        ));
        assert!(!link_dir.named("app.ron.vyn-core-lock").exists());
        assert_eq!(fs::read(other.path()).unwrap(), payload);
    }

    #[test]
    fn restore_from_pending_recovery_is_idempotent_and_preserves_rescue() {
        let scratch = Sandbox::new();
        let v0 = write_fixture(&scratch);
        let mut store = AtomicStore::open(&scratch.path()).unwrap();
        store.save_session(&session_at(11000)).unwrap();
        let v1 = fs::read(scratch.path()).unwrap();
        assert_eq!(
            fs::read(scratch.named("app.ron.vyn-core-prev")).unwrap(),
            v0
        );
        let backup = scratch.named("app.ron.vyn-core-prev");
        let res = store
            .save_with_before_publish(&session_at(12000), || {
                fs::remove_file(&backup).unwrap();
                fs::create_dir(&backup).unwrap();
                Ok(())
            })
            .unwrap();
        assert!(matches!(
            res,
            CommitOutcome::Published {
                previous_backup: BackupState::PendingRecovery,
                ..
            }
        ));
        let v2 = fs::read(scratch.path()).unwrap();
        assert_eq!(
            fs::read(scratch.named("app.ron.vyn-core-pending")).unwrap(),
            v1
        );
        fs::remove_dir(&backup).unwrap();
        fs::write(&backup, &v0).unwrap();

        // First rollback restores V1 from pending, saves V2 to rescue, and promotes pending.
        let outcome = store.restore_previous().unwrap();
        assert!(matches!(
            outcome,
            CommitOutcome::Published {
                previous_backup: BackupState::Promoted { .. },
                ..
            }
        ));
        assert_eq!(fs::read(scratch.path()).unwrap(), v1);
        assert_eq!(
            fs::read(scratch.named("app.ron.vyn-core-before-rollback")).unwrap(),
            v2
        );
        assert!(!scratch.named("app.ron.vyn-core-pending").exists());
        assert_eq!(fs::read(&backup).unwrap(), v1);

        // Retry is strictly idempotent: does not jump back to V0 or clobber rescue (V2).
        assert_eq!(store.restore_previous().unwrap(), CommitOutcome::Unchanged);
        assert_eq!(fs::read(scratch.path()).unwrap(), v1);
        assert_eq!(
            fs::read(scratch.named("app.ron.vyn-core-before-rollback")).unwrap(),
            v2
        );
    }

    #[test]
    fn full_session_allowlist_and_cross_profile_refusal() {
        #[cfg_attr(not(feature = "mobile-queue"), allow(unused_mut))]
        let mut full = json!({
            "queue": [{
                "id": "track-full",
                "title": "Full Fixture",
                "artists": [{"name": "Artist A", "id": "art-1"}],
                "album": {"name": "Album A", "id": "alb-1"},
                "duration": 185,
                "thumbs": [{"url": "https://example.invalid/a.jpg", "width": 544, "height": 544}],
                "track_nr": 2,
                "plays": 4200,
                "music_video": true,
                "video": true,
                "explicit": true,
                "stands_for": "orig-vid"
            }],
            "index": 0,
            "position_ms": 42000,
            "duration_ms": 185000,
            "listened_at": 1700000000u64,
            "playing_as": {
                "id": "song-ver",
                "title": "Song Version",
                "artists": [{"name": "Artist A", "id": null}],
                "album": null,
                "duration": 180,
                "thumbs": [],
                "track_nr": null,
                "plays": null
            },
            "unshuffled": ["track-full"],
            "mixed": ["track-mix"],
            "queue_radio_rows": [0],
            "queue_manual_rows": [],
            "queue_joined_ids": ["track-full"],
            "list": {"Playlist": "pl-1"}
        });
        #[cfg(feature = "mobile-queue")]
        {
            full["mobile_closed"] = json!(true);
            full["mobile_shuffle_mode"] = json!("Balanced");
            full["mobile_shuffle_pins"] = json!(["track-full"]);
            full["list"] = json!("MobileFiles");
        }
        let raw = original_with_session(&full.to_string());
        let mut doc = LegacyDocument::decode(&raw).unwrap();
        let mut decoded = doc.session().unwrap().unwrap();
        decoded.position_ms = 55000;
        doc.replace_session(&decoded).unwrap();
        let roundtrip = LegacyDocument::decode(&doc.encode().unwrap())
            .unwrap()
            .session()
            .unwrap()
            .unwrap();
        assert_eq!(roundtrip.position_ms, 55000);

        #[cfg(not(feature = "mobile-queue"))]
        {
            let mut mobile_saved = session_value();
            mobile_saved["mobile_closed"] = json!(true);
            let mut desktop_doc =
                LegacyDocument::decode(&original_with_session(&mobile_saved.to_string())).unwrap();
            assert_eq!(
                desktop_doc.replace_session(&session_at(9000)),
                Err(StorageError::UnsupportedSessionFields)
            );
        }
    }

    #[test]
    fn corrupt_pending_and_oversized_state_are_rejected_without_mutation() {
        let scratch = Sandbox::new();
        let original = write_fixture(&scratch);
        let backup = original_with_session(&session_at(3000).position_ms.to_string());
        fs::write(scratch.named("app.ron.vyn-core-prev"), &backup).unwrap();
        fs::write(scratch.named("app.ron.vyn-core-pending"), b"corrupt {").unwrap();
        let mut store = AtomicStore::open(&scratch.path()).unwrap();
        assert_eq!(
            store.finalize_pending_backup(),
            Err(StorageError::InvalidOuter)
        );
        assert_eq!(store.restore_previous(), Err(StorageError::InvalidOuter));
        assert_eq!(fs::read(scratch.path()).unwrap(), original);
        assert_eq!(
            fs::read(scratch.named("app.ron.vyn-core-prev")).unwrap(),
            backup
        );

        let oversized = vec![b' '; (MAX_STATE_BYTES as usize) + 1];
        assert!(matches!(
            LegacyDocument::decode(&oversized),
            Err(StorageError::TooLarge)
        ));
    }
}
