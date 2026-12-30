//! Explicit one-playlist metadata copy. Device playlists and Google account data
//! remain separate; the only remote mutations are a private create and item inserts.
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet, HashSet};
use std::path::Path;
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

const FILE: &str = "library-copy-v1.json";
const MAX_ITEMS: usize = 50;
const JOURNAL_LIFETIME: u64 = 30 * 24 * 60 * 60;
static JOURNAL: Mutex<()> = Mutex::new(());

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct OwnerKey(String);
impl OwnerKey {
    pub fn from_channel(id: &str) -> Option<Self> {
        // This is an identifier validated by channels.list, not an email or auth token.
        (id.len() == 24 && id.starts_with("UC") && safe_id(id)).then(|| {
            Self(format!(
                "{:x}",
                Sha256::digest(format!("vyn-copy-channel-v1:{id}"))
            ))
        })
    }
}
fn safe_id(id: &str) -> bool {
    id.bytes()
        .all(|x| x.is_ascii_alphanumeric() || x == b'-' || x == b'_')
}
fn video_id(id: &str) -> bool {
    id.len() == 11 && safe_id(id)
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum Choice {
    #[default]
    Undecided,
    KeepSeparate,
    Reviewed,
}

// No title/description/path/Track is passed to the official validation request.
#[derive(Clone, Debug)]
pub struct Candidate {
    owner: OwnerKey,
    local_id: String,
    revision: u64,
    title: String,
    ids: Vec<String>,
    skipped: usize,
    duplicates: usize,
}
impl Candidate {
    pub fn new(
        owner: OwnerKey,
        local_id: &str,
        revision: u64,
        title: &str,
        ids: &[String],
    ) -> Option<Self> {
        let title = title.trim();
        if uuid::Uuid::parse_str(local_id).is_err()
            || title.is_empty()
            || title.chars().count() > 150
        {
            return None;
        }
        let mut seen = HashSet::new();
        let mut eligible = Vec::new();
        let mut skipped = 0;
        let mut duplicates = 0;
        for id in ids {
            if !video_id(id) {
                skipped += 1;
                continue;
            }
            if !seen.insert(id) {
                duplicates += 1;
                continue;
            }
            eligible.push(id.clone());
            // Never silently truncate a playlist. A bounded preview is one playlist.
            if eligible.len() > MAX_ITEMS {
                return None;
            }
        }
        Some(Self {
            owner,
            local_id: local_id.to_owned(),
            revision,
            title: title.to_owned(),
            ids: eligible,
            skipped,
            duplicates,
        })
    }
    pub fn owner(&self) -> &OwnerKey {
        &self.owner
    }
    pub fn ids(&self) -> &[String] {
        &self.ids
    }
    // Only the official metadata response can provide these verified IDs.
    pub(crate) fn verify(self, confirmed: &HashSet<String>, dir: &Path) -> Preview {
        let videos: Vec<_> = self
            .ids
            .iter()
            .filter(|id| confirmed.contains(*id))
            .cloned()
            .collect();
        let skipped = self.skipped + self.ids.len() - videos.len();
        let digest = format!(
            "{:x}",
            Sha256::digest(
                serde_json::to_vec(&(
                    &self.owner.0,
                    &self.local_id,
                    self.revision,
                    &self.title,
                    &videos
                ))
                .expect("simple strings serialize")
            )
        );
        let mut preview = Preview {
            local_id: self.local_id,
            revision: self.revision,
            title: self.title,
            eligible: videos.len(),
            skipped,
            duplicates: self.duplicates,
            status: PreviewStatus::Unavailable,
            owner: self.owner,
            videos,
            digest,
        };
        if preview.eligible > 0 {
            preview.status = state(dir, &preview).unwrap_or(PreviewStatus::Unavailable);
        }
        preview
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PreviewStatus {
    Ready,
    Resume,
    Complete,
    ReviewRequired,
    Unavailable,
}
#[derive(Clone, Debug)]
pub struct Preview {
    pub local_id: String,
    pub revision: u64,
    pub title: String,
    pub eligible: usize,
    pub skipped: usize,
    pub duplicates: usize,
    pub status: PreviewStatus,
    owner: OwnerKey,
    videos: Vec<String>,
    digest: String,
}
impl Preview {
    pub fn owner(&self) -> &OwnerKey {
        &self.owner
    }
    pub(crate) fn valid(&self) -> bool {
        matches!(self.status, PreviewStatus::Ready | PreviewStatus::Resume)
            && !self.videos.is_empty()
            && self.videos.len() <= MAX_ITEMS
            && self.eligible == self.videos.len()
            && self.videos.iter().all(|id| video_id(id))
    }
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CopyStatus {
    Complete,
    Partial,
    ReviewRequired,
    Denied,
    Failed,
}
#[derive(Clone, Debug)]
pub struct CopyReport {
    pub done: usize,
    pub total: usize,
    pub skipped: usize,
    pub added: usize,
    pub already_present: usize,
    pub status: CopyStatus,
}
impl CopyReport {
    pub(crate) fn from(preview: &Preview, status: CopyStatus) -> Self {
        Self {
            done: 0,
            total: preview.eligible,
            skipped: preview.skipped + preview.duplicates,
            added: 0,
            already_present: 0,
            status,
        }
    }
}
#[derive(Clone, Default, Serialize, Deserialize)]
struct Journal {
    choices: BTreeMap<String, Choice>,
    records: BTreeMap<String, Record>,
}
#[derive(Clone, Serialize, Deserialize)]
struct Record {
    digest: String,
    // An intent without a returned remote ID is ambiguous: never replay creation.
    remote: Option<String>,
    pending_item: Option<String>,
    complete: bool,
    started: u64,
}
fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}
fn key(plan: &Preview) -> String {
    format!("{}:{}", plan.owner.0, plan.local_id)
}
fn pending_key(id: &str) -> String {
    format!("{:x}", Sha256::digest(format!("vyn-copy-pending-v1:{id}")))
}
fn expired(record: &Record) -> bool {
    record.started == 0 || now().saturating_sub(record.started) > JOURNAL_LIFETIME
}
fn load(dir: &Path) -> std::io::Result<Journal> {
    match std::fs::read(dir.join(FILE)) {
        Ok(bytes) => serde_json::from_slice(&bytes).map_err(std::io::Error::other),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(Journal::default()),
        Err(e) => Err(e),
    }
}
fn with_store<T>(dir: &Path, f: impl FnOnce(&Journal) -> T) -> std::io::Result<T> {
    let _lock = JOURNAL.lock().unwrap_or_else(|e| e.into_inner());
    Ok(f(&load(dir)?))
}
fn change<T>(dir: &Path, f: impl FnOnce(&mut Journal) -> std::io::Result<T>) -> std::io::Result<T> {
    let _lock = JOURNAL.lock().unwrap_or_else(|e| e.into_inner());
    let mut s = load(dir)?;
    let value = f(&mut s)?;
    std::fs::create_dir_all(dir)?;
    // A unique temporary in the app sandbox, then an atomic rename; never lose
    // the old intent if the disk is full or interrupted.
    let mut temp = tempfile::Builder::new()
        .prefix("library-copy-")
        .tempfile_in(dir)?;
    serde_json::to_writer(&mut temp, &s).map_err(std::io::Error::other)?;
    temp.as_file().sync_all()?;
    temp.persist(dir.join(FILE)).map_err(|e| e.error)?;
    Ok(value)
}
fn invalid() -> std::io::Error {
    std::io::Error::other("copy journal stale")
}
pub fn choice(dir: &Path, owner: &OwnerKey) -> std::io::Result<Choice> {
    // Retain the hashed intent so an expired ambiguous request cannot become
    // a fresh create, but discard unneeded API identifiers after their lifetime.
    if with_store(dir, |s| {
        s.records
            .values()
            .any(|r| expired(r) && (r.remote.is_some() || r.pending_item.is_some()))
    })? {
        change(dir, |s| {
            for r in s.records.values_mut().filter(|r| expired(r)) {
                r.remote = None;
                r.pending_item = None;
            }
            Ok(())
        })?;
    }
    with_store(dir, |s| {
        s.choices.get(&owner.0).copied().unwrap_or_default()
    })
}
pub fn decline(dir: &Path, owner: &OwnerKey) -> std::io::Result<()> {
    change(dir, |s| {
        s.choices.insert(owner.0.clone(), Choice::KeepSeparate);
        Ok(())
    })
}
fn state(dir: &Path, p: &Preview) -> std::io::Result<PreviewStatus> {
    with_store(dir, |s| match s.records.get(&key(p)) {
        None => PreviewStatus::Ready,
        Some(r) if r.digest != p.digest => PreviewStatus::ReviewRequired,
        Some(r) if r.complete => PreviewStatus::Complete,
        Some(r) if expired(r) => PreviewStatus::ReviewRequired,
        Some(r) if r.remote.is_some() => PreviewStatus::Resume,
        Some(_) => PreviewStatus::ReviewRequired,
    })
}
fn begin(dir: &Path, p: &Preview) -> std::io::Result<()> {
    change(dir, |s| {
        if s.records.contains_key(&key(p)) {
            return Err(invalid());
        }
        s.choices.insert(p.owner.0.clone(), Choice::Reviewed);
        s.records.insert(
            key(p),
            Record {
                digest: p.digest.clone(),
                remote: None,
                pending_item: None,
                complete: false,
                started: now(),
            },
        );
        Ok(())
    })
}
fn record(dir: &Path, p: &Preview, f: impl FnOnce(&mut Record)) -> std::io::Result<()> {
    change(dir, |s| {
        let r = s
            .records
            .get_mut(&key(p))
            .filter(|r| r.digest == p.digest && !r.complete)
            .ok_or_else(invalid)?;
        f(r);
        Ok(())
    })
}
fn known_remote(dir: &Path, p: &Preview) -> std::io::Result<Option<String>> {
    with_store(dir, |s| {
        s.records
            .get(&key(p))
            .filter(|r| r.digest == p.digest)
            .and_then(|r| r.remote.clone())
    })
}
fn pending_item(dir: &Path, p: &Preview) -> std::io::Result<Option<String>> {
    with_store(dir, |s| {
        s.records
            .get(&key(p))
            .filter(|r| r.digest == p.digest)
            .and_then(|r| r.pending_item.clone())
    })
}
/// Bind every write to a previously verified destination and explicit preview.
/// Implementations must use only the official Data API under the ephemeral grant.
pub(crate) trait CopyApi {
    fn owner(&mut self) -> Result<OwnerKey, ()>;
    fn create_private(&mut self, title: &str) -> Result<String, ()>;
    fn membership(&mut self, owner: &OwnerKey, playlist: &str) -> Result<HashSet<String>, ()>;
    fn add(&mut self, playlist: &str, video: &str) -> Result<(), ()>;
}
pub(crate) fn copy<A: CopyApi>(
    api: &mut A,
    dir: &Path,
    p: &Preview,
    current: impl Fn() -> bool,
) -> CopyReport {
    let mut r = CopyReport::from(p, CopyStatus::Denied);
    if !p.valid() || !current() || api.owner().ok().as_ref() != Some(&p.owner) || !current() {
        return r;
    }
    // Re-read journal after final confirmation, before any external write.
    let target = match state(dir, p) {
        Ok(PreviewStatus::Ready) if p.status == PreviewStatus::Ready => {
            if begin(dir, p).is_err() {
                r.status = CopyStatus::Failed;
                return r;
            }
            if !current() {
                r.status = CopyStatus::ReviewRequired;
                return r;
            }
            let id = match api.create_private(&p.title) {
                Ok(id) if !id.is_empty() && safe_id(&id) => id,
                _ => {
                    r.status = CopyStatus::ReviewRequired;
                    return r;
                }
            };
            // Persist the precise ID before inserting a single item. If this save
            // fails the intent remains ambiguous, and no further request is sent.
            if record(dir, p, |x| x.remote = Some(id.clone())).is_err() {
                r.status = CopyStatus::ReviewRequired;
                return r;
            }
            id
        }
        Ok(PreviewStatus::Resume) if p.status == PreviewStatus::Resume => {
            match known_remote(dir, p) {
                Ok(Some(id)) => id,
                _ => {
                    r.status = CopyStatus::ReviewRequired;
                    return r;
                }
            }
        }
        Ok(PreviewStatus::Complete) => {
            r.done = r.total;
            r.status = CopyStatus::Complete;
            return r;
        }
        _ => {
            r.status = CopyStatus::ReviewRequired;
            return r;
        }
    };
    // The same remote playlist must still be private and owned by this channel.
    // Always re-read membership: a prior ambiguous insert might have succeeded.
    if !current() {
        r.status = CopyStatus::Partial;
        return r;
    }
    let mut existing = match api.membership(&p.owner, &target) {
        Ok(x) => x,
        Err(_) => {
            r.status = CopyStatus::ReviewRequired;
            return r;
        }
    };
    // A missing item after an ambiguous POST is not proof that the server
    // didn't accept it. Do not replay even on Resume unless canonical data
    // confirms its presence; a user can inspect the remote playlist manually.
    match pending_item(dir, p) {
        Ok(Some(pending)) if existing.iter().any(|id| pending_key(id) == pending) => {
            if record(dir, p, |x| x.pending_item = None).is_err() {
                r.status = CopyStatus::ReviewRequired;
                return r;
            }
        }
        Ok(None) => {}
        _ => {
            r.done = p.videos.iter().filter(|id| existing.contains(*id)).count();
            r.already_present = r.done;
            r.status = CopyStatus::ReviewRequired;
            return r;
        }
    }
    for id in &p.videos {
        if existing.contains(id) {
            r.done += 1;
            r.already_present += 1;
            continue;
        }
        if !current() {
            r.status = CopyStatus::Partial;
            return r;
        }
        if record(dir, p, |x| x.pending_item = Some(pending_key(id))).is_err() {
            r.status = CopyStatus::Partial;
            return r;
        }
        if !current() || api.add(&target, id).is_err() {
            // No automatic POST retry; explicit Resume will fetch membership.
            r.status = CopyStatus::Partial;
            return r;
        }
        r.done += 1;
        r.added += 1;
        existing.insert(id.clone());
        if record(dir, p, |x| x.pending_item = None).is_err() {
            r.status = CopyStatus::Partial;
            return r;
        }
    }
    if record(dir, p, |x| {
        x.complete = true;
        x.remote = None;
        x.pending_item = None
    })
    .is_err()
    {
        r.status = CopyStatus::Partial;
        return r;
    }
    r.status = CopyStatus::Complete;
    r
}

#[cfg(test)]
mod tests {
    use super::*;
    const LOCAL: &str = "00000000-0000-4000-8000-000000000001";
    const V1: &str = "abcde12345A";
    const V2: &str = "abcde12345B";
    fn owner(x: char) -> OwnerKey {
        OwnerKey::from_channel(&format!("UC{}", x.to_string().repeat(22))).unwrap()
    }
    fn preview(dir: &Path, o: OwnerKey, rev: u64) -> Preview {
        Candidate::new(
            o,
            LOCAL,
            rev,
            "My private copy",
            &[V1.into(), V2.into(), "device-audio-abc".into(), V1.into()],
        )
        .unwrap()
        .verify(&[V1.into(), V2.into()].into_iter().collect(), dir)
    }
    struct Fake {
        who: OwnerKey,
        created: usize,
        write: Vec<String>,
        members: HashSet<String>,
        fail_create: bool,
        fail_add: bool,
    }
    impl Fake {
        fn new(who: OwnerKey) -> Self {
            Self {
                who,
                created: 0,
                write: vec![],
                members: HashSet::new(),
                fail_create: false,
                fail_add: false,
            }
        }
    }
    impl CopyApi for Fake {
        fn owner(&mut self) -> Result<OwnerKey, ()> {
            Ok(self.who.clone())
        }
        fn create_private(&mut self, _: &str) -> Result<String, ()> {
            self.created += 1;
            if self.fail_create {
                Err(())
            } else {
                Ok("PL_copy_example".into())
            }
        }
        fn membership(&mut self, owner: &OwnerKey, _: &str) -> Result<HashSet<String>, ()> {
            if &self.who != owner {
                return Err(());
            }
            Ok(self.members.clone())
        }
        fn add(&mut self, _: &str, v: &str) -> Result<(), ()> {
            self.write.push(v.into());
            self.members.insert(v.into());
            if self.fail_add {
                self.fail_add = false;
                Err(())
            } else {
                Ok(())
            }
        }
    }
    #[test]
    fn preview_skips_unknown_local_duplicate_and_no_metadata() {
        let dir = tempfile::tempdir().unwrap();
        let p = preview(dir.path(), owner('a'), 1);
        assert_eq!((p.eligible, p.skipped, p.duplicates), (2, 1, 1));
        let p = Candidate::new(owner('a'), LOCAL, 2, "Title", &[V1.into(), V2.into()])
            .unwrap()
            .verify(&[V1.into()].into_iter().collect(), dir.path());
        assert_eq!((p.eligible, p.skipped), (1, 1));
        let ids: Vec<_> = (0..51).map(|x| format!("{x:011}")).collect();
        assert!(Candidate::new(owner('a'), LOCAL, 3, "Title", &ids).is_none());
    }
    #[test]
    fn decline_has_no_remote_side_effect_and_channel_switch_denies() {
        let d = tempfile::tempdir().unwrap();
        let o = owner('a');
        let p = preview(d.path(), o.clone(), 1);
        decline(d.path(), &o).unwrap();
        assert_eq!(choice(d.path(), &o).unwrap(), Choice::KeepSeparate);
        let mut a = Fake::new(owner('b'));
        assert_eq!(
            copy(&mut a, d.path(), &p, || true).status,
            CopyStatus::Denied
        );
        assert_eq!(a.created, 0);
        assert!(a.write.is_empty());
    }
    #[test]
    fn ambiguous_create_never_repeats() {
        let d = tempfile::tempdir().unwrap();
        let o = owner('a');
        let p = preview(d.path(), o.clone(), 1);
        let mut a = Fake::new(o.clone());
        a.fail_create = true;
        assert_eq!(
            copy(&mut a, d.path(), &p, || true).status,
            CopyStatus::ReviewRequired
        );
        assert_eq!(
            preview(d.path(), o, 1).status,
            PreviewStatus::ReviewRequired
        );
        assert_eq!(
            copy(&mut a, d.path(), &p, || true).status,
            CopyStatus::ReviewRequired
        );
        assert_eq!(a.created, 1);
    }
    #[test]
    fn ambiguous_item_resume_reconciles_and_never_duplicates() {
        let d = tempfile::tempdir().unwrap();
        let o = owner('a');
        let p = preview(d.path(), o.clone(), 1);
        let mut a = Fake::new(o.clone());
        a.fail_add = true;
        assert_eq!(
            copy(&mut a, d.path(), &p, || true).status,
            CopyStatus::Partial
        );
        let p = preview(d.path(), o.clone(), 1);
        assert_eq!(p.status, PreviewStatus::Resume);
        let r = copy(&mut a, d.path(), &p, || true);
        assert_eq!(
            (r.status, r.already_present, r.added),
            (CopyStatus::Complete, 1, 1)
        );
        assert_eq!(a.created, 1);
        assert_eq!(a.write, vec![V1, V2]);
        assert_eq!(
            preview(d.path(), o.clone(), 1).status,
            PreviewStatus::Complete
        );
        assert_eq!(
            preview(d.path(), o, 2).status,
            PreviewStatus::ReviewRequired
        );
    }
    #[test]
    fn ambiguous_item_missing_never_replays() {
        let d = tempfile::tempdir().unwrap();
        let o = owner('a');
        let p = preview(d.path(), o.clone(), 1);
        let mut f = Fake::new(o.clone());
        f.fail_add = true;
        assert_eq!(
            copy(&mut f, d.path(), &p, || true).status,
            CopyStatus::Partial
        );
        f.members.clear();
        let p = preview(d.path(), o, 1);
        assert_eq!(
            copy(&mut f, d.path(), &p, || true).status,
            CopyStatus::ReviewRequired
        );
        assert_eq!(f.created, 1);
        assert_eq!(f.write, vec![V1.to_owned()]);
    }
    #[test]
    fn two_local_lists_with_same_title_never_merge() {
        let d = tempfile::tempdir().unwrap();
        let o = owner('a');
        let mut a = Fake::new(o.clone());
        let p = preview(d.path(), o.clone(), 1);
        assert_eq!(
            copy(&mut a, d.path(), &p, || true).status,
            CopyStatus::Complete
        );
        let p = Candidate::new(
            o,
            "00000000-0000-4000-8000-000000000002",
            2,
            "My private copy",
            &[V1.into()],
        )
        .unwrap()
        .verify(&[V1.into()].into_iter().collect(), d.path());
        assert_eq!(p.status, PreviewStatus::Ready);
        assert_eq!(
            copy(&mut a, d.path(), &p, || true).status,
            CopyStatus::Complete
        );
        assert_eq!(a.created, 2);
    }
}
