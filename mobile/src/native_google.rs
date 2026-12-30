//! Native Google identity and explicitly authorized YouTube playlists, separate from playback auth.
use crate::google_playlists::{self, Content, Error, Library, Mutation, Playlist, WriteReport};
use crate::library_sync::{self, Candidate, Choice, CopyReport, CopyStatus, OwnerKey, Preview};
use std::sync::Mutex;

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Operation {
    Restore = 0,
    SignIn = 1,
    SignOut = 2,
    Authorize = 3,
    Refresh = 4,
    Write = 5,
}
#[derive(Clone)]
pub struct Profile {
    pub name: String,
    pub email: String,
    pub photo: Option<String>,
}
impl Profile {
    fn new(name: String, email: String, photo: String) -> Self {
        let photo = photo.starts_with("https://").then_some(photo);
        Self { name, email, photo }
    }
    pub fn display_name(&self) -> &str {
        if self.name.trim().is_empty() {
            &self.email
        } else {
            &self.name
        }
    }
}
enum RatingOp { Read, Write { video: String, like: bool } }
struct State {
    profile: Option<Profile>,
    pending: Option<(u64, Operation, egui::Context)>,
    pending_metadata: Option<(u64, String)>,
    pending_rating: Option<(u64, RatingOp)>,
    queued_rating: Option<(String, String, bool)>,
    rating_write_video: Option<String>,
    rated_music: Option<google_playlists::RatedMusic>,
    rating_error: Option<Error>,
    rating_write_failed: bool,
    rating_attempted: bool,
    song_metadata: Option<(u64, String, google_playlists::VideoMetadata)>,
    next: u64,
    restored: bool,
    failed: bool,
    library: Library,
    pending_write: Option<Mutation>,
    writing: bool,
    write_report: Option<WriteReport>,
    owner: Option<OwnerKey>,
    copy_choice: Option<Choice>,
    previewing: bool,
    pending_copy_preview: Option<Candidate>,
    copy_preview: Option<Preview>,
    pending_copy: Option<Preview>,
    copy_report: Option<CopyReport>,
}
static STATE: Mutex<State> = Mutex::new(State {
    profile: None,
    pending: None,
    pending_metadata: None,
    pending_rating: None,
    queued_rating: None,
    rating_write_video: None,
    rated_music: None,
    rating_error: None,
    rating_write_failed: false,
    rating_attempted: false,
    song_metadata: None,
    next: 0,
    restored: false,
    failed: false,
    library: Library {
        lists: None,
        selected: None,
        tracks: None,
        loading: false,
        error: None,
    },
    pending_write: None,
    writing: false,
    write_report: None,
    owner: None,
    copy_choice: None,
    previewing: false,
    pending_copy_preview: None,
    copy_preview: None,
    pending_copy: None,
    copy_report: None,
});
pub fn profile() -> Option<Profile> {
    STATE.lock().unwrap().profile.clone()
}
pub fn busy() -> bool {
    let s = STATE.lock().unwrap();
    s.pending.is_some() || s.writing || s.previewing
}
pub fn failed() -> bool {
    STATE.lock().unwrap().failed
}
pub fn restore_once(ctx: &egui::Context) {
    #[cfg(target_os = "ios")]
    {
        let mut s = STATE.lock().unwrap();
        if s.restored {
            return;
        }
        s.restored = true;
        drop(s);
        if available() {
            start(Operation::Restore, ctx);
        }
    }
    #[cfg(target_os = "android")]
    let _ = ctx; // Credential Manager sign-in stays explicit; no silent UI prompt.
}
pub fn start(op: Operation, ctx: &egui::Context) {
    if !available() || op == Operation::Write {
        return;
    }
    let mut s = STATE.lock().unwrap();
    if s.pending.is_some() || s.writing || s.previewing {
        return;
    }
    s.next = s.next.wrapping_add(1);
    let id = s.next;
    s.pending = Some((id, op, ctx.clone()));
    s.failed = false;
    if matches!(op, Operation::Refresh | Operation::Authorize) {
        s.library.loading = true;
        s.library.error = None;
    }
    drop(s);
    if !native_start(op, id) {
        complete(id, None, String::new(), -1);
    }
}
/// The SDK's Refresh operation is silent on both platforms. Reuse it only for a
/// signed-in user with existing permission; never open a new consent prompt.
pub fn request_song_metadata(video: &str, ctx: &egui::Context) {
    let ready = available();
    let mut s = STATE.lock().unwrap();
    s.song_metadata = None;
    if !ready || !crate::jam::is_video_id(video) || s.pending.is_some()
        || s.writing || s.previewing || s.library.loading
        || !s.profile.as_ref().is_some_and(|p| !p.email.is_empty()) {
        return;
    }
    s.next = s.next.wrapping_add(1);
    let id = s.next;
    s.pending = Some((id, Operation::Refresh, ctx.clone()));
    s.pending_metadata = Some((id, video.to_owned()));
    drop(s);
    if !native_start(Operation::Refresh, id) { complete(id, None, String::new(), -1); }
}

pub fn song_metadata(video: &str) -> Option<google_playlists::VideoMetadata> {
    let s = STATE.lock().unwrap();
    s.song_metadata.as_ref().filter(|(id, track, _)| {
        *id == s.next && track == video && s.profile.is_some()
    }).map(|(_, _, data)| data.clone())
}

/// A finite official YouTube Music-category result; unknown is never
/// represented as a confirmed unliked song.
pub fn rating(video: &str) -> Option<bool> {
    if !google_playlists::valid_video_id(video) { return None; }
    let s = STATE.lock().unwrap();
    s.profile.as_ref()?;
    let rated = s.rated_music.as_ref()?;
    known_rating(rated.tracks.iter().any(|t| t.id == video), rated.truncated)
}
fn known_rating(found: bool, truncated: bool) -> Option<bool> {
    if found { Some(true) } else if !truncated { Some(false) } else { None }
}
#[cfg(test)]
#[test]
fn unknown_partial_results_never_become_false_rating() {
    assert_eq!(known_rating(true, true), Some(true));
    assert_eq!(known_rating(true, false), Some(true));
    assert_eq!(known_rating(false, false), Some(false));
    assert_eq!(known_rating(false, true), None);
}
pub fn rated_music() -> Option<google_playlists::RatedMusic> {
    let s = STATE.lock().unwrap();
    s.profile.as_ref()?;
    s.rated_music.clone()
}
pub fn rating_error() -> Option<Error> { STATE.lock().unwrap().rating_error }
pub fn rating_read_needed()->bool {
    let s=STATE.lock().unwrap();
    s.profile.is_some() && !s.rating_attempted && s.pending.is_none() && !s.writing && !s.previewing && !s.library.loading
}
/// A queued or executing rating operation owns this exact video id until
/// the native grant/result or account reset, never an optimistic heart fill.
pub fn rating_pending(video:&str)->bool {
    STATE.lock().unwrap().rating_write_video.as_deref()==Some(video)
}
pub fn take_rating_failure() -> bool {
    std::mem::take(&mut STATE.lock().unwrap().rating_write_failed)
}
pub fn retry_ratings() {
    let mut s = STATE.lock().unwrap();
    if !s.writing && s.pending.is_none() { s.rating_attempted = false; }
}

/// A UI action queues one exact id and desired rating for the current account.
/// A duplicate pending tap cannot enqueue a second write.
fn can_queue_rating(known: Option<bool>, desired: bool, occupied: bool) -> bool {
    !occupied && known == Some(!desired)
}
fn same_rating_identity(generation: u64, expected_generation: u64, email: Option<&str>, expected_email: &str) -> bool {
    generation == expected_generation && !expected_email.is_empty() && email == Some(expected_email)
}
fn confirmed_rating(previous: Option<bool>, desired: bool, result_ok: bool) -> Option<bool> {
    if result_ok { Some(desired) } else { previous }
}
#[cfg(test)]
#[test]
fn rating_controller_rejects_duplicates_stale_identity_and_failed_update() {
    assert!(can_queue_rating(Some(false), true, false));
    assert!(!can_queue_rating(Some(false), true, true));
    assert!(!can_queue_rating(Some(true), true, false));
    assert!(!can_queue_rating(None, true, false));
    assert!(same_rating_identity(9, 9, Some("test@example.invalid"), "test@example.invalid"));
    assert!(!same_rating_identity(10, 9, Some("test@example.invalid"), "test@example.invalid"));
    assert!(!same_rating_identity(9, 9, Some("other@example.invalid"), "test@example.invalid"));
    assert!(!same_rating_identity(9, 9, None, "test@example.invalid"));
    assert_eq!(confirmed_rating(Some(true), false, false), Some(true));
    assert_eq!(confirmed_rating(Some(true), false, true), Some(false));
}

pub fn queue_rating(video: String, like: bool) -> bool {
    if !google_playlists::valid_video_id(&video) { return false; }
    let mut s = STATE.lock().unwrap();
    let known = s.rated_music.as_ref().and_then(|rated| known_rating(
        rated.tracks.iter().any(|t| t.id == video), rated.truncated));
    if !can_queue_rating(known, like,
        s.pending.is_some() || s.writing || s.previewing || s.queued_rating.is_some()) { return false; }
    let Some(email) = s.profile.as_ref().map(|p| p.email.clone()).filter(|e| !e.is_empty()) else { return false; };
    s.rating_write_video=Some(video.clone());
    s.queued_rating = Some((email, video, like));
    true
}

pub fn poll_ratings(ctx: &egui::Context, open_liked: bool) {
    if !available() { return; }
    let mut s = STATE.lock().unwrap();
    let Some(email) = s.profile.as_ref().map(|p| p.email.clone()).filter(|e| !e.is_empty()) else { return; };
    if s.pending.is_some() || s.writing || s.previewing || s.library.loading { return; }
    let op = if let Some((owner, video, like)) = s.queued_rating.take() {
        if owner != email { s.rating_write_video=None; return; }
        RatingOp::Write { video, like }
    } else if open_liked && !s.rating_attempted {
        RatingOp::Read
    } else { return; };
    let native_op = if matches!(&op, RatingOp::Read) { Operation::Refresh } else { Operation::Write };
    s.next = s.next.wrapping_add(1);
    let id = s.next;
    s.pending = Some((id, native_op, ctx.clone()));
    s.pending_rating = Some((id, op));
    s.rating_attempted = true;
    s.writing = true; // serialize against other native reads/writes
    s.rating_error = None;
    drop(s);
    if !native_start(native_op, id) { complete(id, None, String::new(), -1); }
}

fn reset_ratings(s: &mut State) {
    s.pending_rating = None;
    s.queued_rating = None;
    s.rating_write_video = None;
    s.rated_music = None;
    s.rating_error = None;
    s.rating_write_failed = false;
    s.rating_attempted = false;
}

pub fn library() -> Library {
    STATE.lock().unwrap().library.clone()
}

pub fn select_playlist(playlist: Option<Playlist>, ctx: &egui::Context) {
    let mut s = STATE.lock().unwrap();
    if s.profile.is_none() || s.writing || s.previewing {
        return;
    }
    if let Some((_, op, _)) = &s.pending {
        // Back can dismiss a track list even during a silent SDK refresh.
        // Its late callback must not re-open the playlist.
        if playlist.is_some() || *op != Operation::Refresh {
            return;
        }
        s.pending = None;
    }
    s.next = s.next.wrapping_add(1);
    let load = playlist.is_some();
    s.library.selected = playlist;
    s.library.loading = false;
    s.library.error = None;
    s.library.tracks = None;
    drop(s);
    if load {
        start(Operation::Refresh, ctx);
    }
    ctx.request_repaint();
}

/// Only an explicit confirmed user action may request the broader write scope.
pub fn write(mutation: Mutation, ctx: &egui::Context) -> bool {
    if !available() || !mutation.valid() {
        return false;
    }
    let mut s = STATE.lock().unwrap();
    if s.pending.is_some()
        || s.writing
        || s.previewing
        || !s.profile.as_ref().is_some_and(|p| !p.email.is_empty())
    {
        return false;
    }
    // All mutations are restricted to the current account's owned list. An
    // item's unique membership ID must be present in the selected owned list.
    if let Some(target) = mutation.target() {
        if !s
            .library
            .lists
            .as_ref()
            .is_some_and(|lists| lists.iter().any(|p| p.id == target))
        {
            return false;
        }
    }
    if let Mutation::Move {playlist_id,expected,..}=&mutation {
        if s.owner.is_none() || s.library.loading || s.library.error.is_some()
            || !s.library.selected.as_ref().is_some_and(|p| p.id==*playlist_id
                && s.library.tracks.as_ref().and_then(|items|google_playlists::reorder_snapshot(items,playlist_id,p.count)).as_ref()==Some(expected)) {
            return false;
        }
    }
    if let Mutation::Remove {
        playlist_id,
        item_id,
    } = &mutation
    {
        if !s
            .library
            .selected
            .as_ref()
            .is_some_and(|p| p.id == *playlist_id)
            || !s
                .library
                .tracks
                .as_ref()
                .is_some_and(|items| items.iter().any(|i| i.id == *item_id))
        {
            return false;
        }
    }
    s.next = s.next.wrapping_add(1);
    let id = s.next;
    s.pending = Some((id, Operation::Write, ctx.clone()));
    s.pending_write = Some(mutation);
    s.writing = true;
    s.write_report = None;
    // Supersede an earlier in-flight GET without clearing its last valid data.
    s.library.loading = false;
    drop(s);
    if !native_start(Operation::Write, id) {
        complete(id, None, String::new(), -1);
    }
    true
}
pub fn take_write_report() -> Option<WriteReport> {
    STATE.lock().unwrap().write_report.take()
}

/// This is a channel verified through the official channels.list endpoint,
/// never a guessed identity from the Google profile email.
pub fn verified_owner() -> Option<OwnerKey> {
    STATE.lock().unwrap().owner.clone()
}
pub fn copy_choice() -> Option<Choice> {
    STATE.lock().unwrap().copy_choice
}
pub fn keep_device_library_separate() -> bool {
    let mut s = STATE.lock().unwrap();
    if s.pending.is_some() || s.writing || s.previewing {
        return false;
    }
    let Some(owner) = s.owner.clone() else {
        return false;
    };
    // A local persisted preference only; no Google operation or token request.
    if library_sync::decline(&crate::data_dir(), &owner).is_err() {
        return false;
    }
    s.copy_choice = Some(Choice::KeepSeparate);
    s.copy_preview = None;
    true
}
/// Explicit preview only. The native SDK's existing read grant is refreshed,
/// then video IDs are validated by the official Data API. No writes here.
pub fn preview_device_playlist(
    local_id: &str,
    revision: u64,
    title: &str,
    ids: &[String],
    ctx: &egui::Context,
) -> bool {
    if !available() {
        return false;
    }
    let mut s = STATE.lock().unwrap();
    if s.pending.is_some() || s.writing || s.previewing || s.profile.is_none() {
        return false;
    }
    let Some(owner) = s.owner.clone() else {
        return false;
    };
    let Some(candidate) = Candidate::new(owner, local_id, revision, title, ids) else {
        return false;
    };
    s.next = s.next.wrapping_add(1);
    let id = s.next;
    s.pending = Some((id, Operation::Refresh, ctx.clone()));
    s.pending_copy_preview = Some(candidate);
    s.copy_preview = None;
    s.copy_report = None;
    s.previewing = true;
    drop(s);
    if !native_start(Operation::Refresh, id) {
        complete(id, None, String::new(), -1);
    }
    true
}
pub fn copy_preview() -> Option<Preview> {
    STATE.lock().unwrap().copy_preview.clone()
}
/// Final explicit confirmation. The UI must pass the CURRENT local store
/// revision, not an older snapshot. The approved preview is consumed atomically.
pub fn confirm_copy(local_id: &str, revision: u64, ctx: &egui::Context) -> bool {
    if !available() {
        return false;
    }
    let mut s = STATE.lock().unwrap();
    if s.pending.is_some() || s.writing || s.previewing || s.profile.is_none() {
        return false;
    }
    if !s.copy_preview.as_ref().is_some_and(|p| {
        p.local_id == local_id
            && p.revision == revision
            && p.valid()
            && s.owner.as_ref() == Some(p.owner())
    }) {
        return false;
    }
    let preview = s.copy_preview.take().unwrap();
    s.next = s.next.wrapping_add(1);
    let id = s.next;
    s.pending = Some((id, Operation::Write, ctx.clone()));
    s.pending_copy = Some(preview);
    s.writing = true;
    s.library.loading = false;
    s.copy_report = None;
    drop(s);
    if !native_start(Operation::Write, id) {
        complete(id, None, String::new(), -1);
    }
    true
}
pub fn take_copy_report() -> Option<CopyReport> {
    STATE.lock().unwrap().copy_report.take()
}
fn reset_copy_identity(s: &mut State) {
    s.owner = None;
    s.copy_choice = None;
    s.previewing = false;
    s.pending_copy_preview = None;
    s.copy_preview = None;
    s.pending_copy = None;
    s.copy_report = None;
}
fn write_grant(profile: &Option<Profile>, old: &Option<Profile>, token: &str, status: i32) -> bool {
    status == 1
        && !token.is_empty()
        && profile
            .as_ref()
            .zip(old.as_ref())
            .is_some_and(|(p, o)| !p.email.is_empty() && p.email == o.email)
}

fn complete(id: u64, profile: Option<Profile>, token: String, status: i32) {
    let mut s = STATE.lock().unwrap();
    if !matches!(s.pending, Some((pending, _, _)) if pending == id) {
        return;
    }
    let (_, op, ctx) = s.pending.take().unwrap();
    if s.pending_rating.as_ref().is_some_and(|(generation, _)| *generation == id) {
        let (_, rating) = s.pending_rating.take().unwrap();
        let read = matches!(&rating, RatingOp::Read);
        let expected = if read { Operation::Refresh } else { Operation::Write };
        if op != expected || !write_grant(&profile, &s.profile, &token, status) {
            s.writing = false;
            s.rating_error = Some(Error::Access);
            s.rating_write_failed = !read;
            if !read {s.rating_write_video=None;}
            drop(s);
            ctx.request_repaint();
            return;
        }
        let email = s.profile.as_ref().unwrap().email.clone();
        drop(s);
        std::thread::spawn(move || {
            let current = || {
                let s = STATE.lock().unwrap();
                same_rating_identity(s.next, id, s.profile.as_ref().map(|p| p.email.as_str()), &email)
            };
            match rating {
                RatingOp::Read => {
                    let result = google_playlists::liked_music(&token, &current);
                    let mut s = STATE.lock().unwrap();
                    if !same_rating_identity(s.next, id, s.profile.as_ref().map(|p| p.email.as_str()), &email) { return; }
                    s.writing = false;
                    match result {
                        Ok(data) => s.rated_music = Some(data),
                        Err(e) => s.rating_error = Some(e),
                    }
                }
                RatingOp::Write { video, like } => {
                    let result = google_playlists::rate_video(&token, &video, like, &current);
                    let mut s = STATE.lock().unwrap();
                    if !same_rating_identity(s.next, id, s.profile.as_ref().map(|p| p.email.as_str()), &email) { return; }
                    s.writing = false;
                    s.rating_write_video=None;
                    match result {
                        Ok(track) => if let Some(data) = &mut s.rated_music {
                            data.tracks.retain(|t| t.id != video);
                            if confirmed_rating(None, like, true) == Some(true) { data.tracks.insert(0, track); }
                        },
                        Err(e) => { s.rating_error = Some(e); s.rating_write_failed = true; }
                    }
                }
            }
            ctx.request_repaint();
        });
        return;
    }
    if s.pending_metadata.as_ref().is_some_and(|(generation, _)| *generation == id) {
        let (_, video) = s.pending_metadata.take().unwrap();
        if op != Operation::Refresh || !write_grant(&profile, &s.profile, &token, status) {
            drop(s);
            ctx.request_repaint();
            return;
        }
        let email = s.profile.as_ref().unwrap().email.clone();
        drop(s);
        std::thread::spawn(move || {
            let current = || {
                let s = STATE.lock().unwrap();
                s.next == id && s.profile.as_ref().is_some_and(|p| p.email == email)
            };
            let data = google_playlists::video_metadata(&token, &video, &current);
            let mut s = STATE.lock().unwrap();
            if s.next == id && s.profile.as_ref().is_some_and(|p| p.email == email) {
                s.song_metadata = data.map(|data| (id, video, data));
            }
            drop(s);
            ctx.request_repaint();
        });
        return;
    }
    if let Some(candidate) = s.pending_copy_preview.take() {
        if op != Operation::Refresh
            || !write_grant(&profile, &s.profile, &token, status)
            || s.owner.as_ref() != Some(candidate.owner())
        {
            s.previewing = false;
            s.copy_preview = Some(candidate.verify(&Default::default(), &crate::data_dir()));
            drop(s);
            ctx.request_repaint();
            return;
        }
        drop(s);
        std::thread::spawn(move || {
            let owner = candidate.owner().clone();
            let current = || {
                let s = STATE.lock().unwrap();
                s.next == id && s.owner.as_ref() == Some(&owner)
            };
            let dir = crate::data_dir();
            let result =
                google_playlists::verify_device_copy(&token, candidate.clone(), &dir, &current);
            let mut s = STATE.lock().unwrap();
            if s.next != id || s.owner.as_ref() != Some(&owner) {
                return;
            }
            s.previewing = false;
            s.copy_preview =
                Some(result.unwrap_or_else(|_| candidate.verify(&Default::default(), &dir)));
            drop(s);
            ctx.request_repaint();
        });
        return;
    }
    if let Some(preview) = s.pending_copy.take() {
        if op != Operation::Write
            || !write_grant(&profile, &s.profile, &token, status)
            || s.owner.as_ref() != Some(preview.owner())
        {
            s.writing = false;
            s.copy_report = Some(CopyReport::from(&preview, CopyStatus::Denied));
            drop(s);
            ctx.request_repaint();
            return;
        }
        drop(s);
        std::thread::spawn(move || {
            let owner = preview.owner().clone();
            let current = || {
                let s = STATE.lock().unwrap();
                s.next == id && s.owner.as_ref() == Some(&owner)
            };
            let dir = crate::data_dir();
            let report = google_playlists::copy_device_playlist(&token, &preview, &dir, &current);
            // Canonical read only after the explicit copy; don't retry mutations.
            let lists = if report.status != CopyStatus::Denied {
                google_playlists::fetch(token, None, &current).ok()
            } else {
                None
            };
            let choice = library_sync::choice(&dir, &owner).ok();
            let mut s = STATE.lock().unwrap();
            if s.next != id || s.owner.as_ref() != Some(&owner) {
                return;
            }
            s.writing = false;
            s.copy_report = Some(report);
            s.copy_choice = choice;
            if let Some(Content::Lists(lists)) = lists {
                s.library.lists = Some(lists.into());
            }
            drop(s);
            ctx.request_repaint();
        });
        return;
    }
    if op == Operation::Write {
        let mutation = s.pending_write.take();
        if !write_grant(&profile, &s.profile, &token, status) || mutation.is_none() {
            // A declined write permission must never erase a readable library.
            s.writing = false;
            s.write_report = Some(WriteReport::denied(if status < 0 {
                Error::Failed
            } else {
                Error::Access
            }));
            drop(s);
            ctx.request_repaint();
            return;
        }
        let mutation = mutation.unwrap();
        let selected = s.library.selected.as_ref().map(|p| p.id.clone());
        drop(s);
        std::thread::spawn(move || {
            let current = || STATE.lock().unwrap().next == id;
            let mut report = google_playlists::mutate(&token, &mutation, &current);
            // Refresh from Google's canonical metadata whether a sequence
            // completed or had a partial/ambiguous result. Never auto-retry a write.
            let lists = google_playlists::fetch(token.clone(), None, &current);
            let deleted = report.done > 0
                && matches!(&mutation,Mutation::Delete {playlist_id} if selected.as_ref()==Some(playlist_id));
            let detail = if deleted { None } else { selected.clone() };
            let items = detail
                .clone()
                .map(|p| google_playlists::fetch(token, Some(p), &current));
            // A successful response alone is insufficient if the canonical
            // order cannot be verified after the write (external race).
            if let Mutation::Move {playlist_id,expected,from,to,..}=&mutation
                && report.done>0 {
                let verified=items.as_ref().and_then(|result|match result {
                    Ok(Content::Tracks(items))=>google_playlists::reorder_snapshot(items,playlist_id,expected.len() as u64),
                    _=>None,
                });
                let count_verified=matches!(&lists,Ok(Content::Lists(all)) if all.iter().any(|p|p.id==*playlist_id && p.count==expected.len() as u64));
                if !count_verified || verified.is_none() || verified!=google_playlists::reordered_snapshot(expected,*from,*to) {
                    report.done=0;
                    report.error=Some(Error::Failed);
                }
            }
            let mut s = STATE.lock().unwrap();
            if s.next != id {
                return;
            }
            s.writing = false;
            s.write_report = Some(report);
            if let Ok(Content::Lists(lists)) = lists {
                if let Some(pid) = detail.as_ref() {
                    s.library.selected = lists.iter().find(|p| p.id == *pid).cloned();
                }
                s.library.lists = Some(lists.into());
                s.library.error = None;
            } else {
                s.library.error = Some(Error::Failed);
            }
            if deleted || s.library.selected.is_none() {
                s.library.selected = None;
                s.library.tracks = None;
            } else if let Some(Ok(Content::Tracks(items))) = items {
                s.library.tracks = Some(items.into());
            } else if detail.is_some() {
                s.library.error = Some(Error::Failed);
            }
            drop(s);
            ctx.request_repaint();
        });
        return;
    }
    let mut sync = false;
    if status == 1 && op == Operation::SignOut {
        s.profile = None;
        reset_ratings(&mut s);
        s.library = Library::default();
        s.write_report = None;
        reset_copy_identity(&mut s);
    } else if matches!(op, Operation::Authorize | Operation::Refresh) {
        if status == 1
            && profile
                .as_ref()
                .is_some_and(|p| s.profile.as_ref().is_some_and(|old| old.email == p.email))
        {
            s.profile = profile;
            sync = true;
        } else {
            s.library.loading = false;
            s.library.error = Some(if status == 0 {
                Error::Access
            } else {
                Error::Failed
            });
        }
    } else if status == 1
        && let Some(profile) = profile.filter(|p| !p.email.is_empty() || !p.name.is_empty())
    {
        reset_copy_identity(&mut s);
        reset_ratings(&mut s);
        s.profile = Some(profile);
        s.library = Library::default();
        sync = true;
    } else if status != 0 && op != Operation::Restore {
        s.failed = true;
    }
    if sync && token.is_empty() {
        s.library.error = Some(Error::Access);
        reset_copy_identity(&mut s);
        sync = false;
    }
    s.library.loading = sync;
    let selected = s.library.selected.as_ref().map(|p| p.id.clone());
    drop(s);
    ctx.request_repaint();
    if sync {
        std::thread::spawn(move || {
            let current = || STATE.lock().unwrap().next == id;
            let owner = google_playlists::channel_owner(&token, &current).ok();
            let choice = owner
                .as_ref()
                .and_then(|owner| library_sync::choice(&crate::data_dir(), owner).ok());
            let result = google_playlists::fetch(token, selected, &current);
            let mut s = STATE.lock().unwrap();
            if s.next != id {
                return;
            }
            s.library.loading = false;
            if s.owner != owner {
                reset_copy_identity(&mut s);
                s.owner = owner;
            }
            s.copy_choice = choice;
            match result {
                Ok(Content::Lists(lists)) => s.library.lists = Some(lists.into()),
                Ok(Content::Tracks(tracks)) => s.library.tracks = Some(tracks.into()),
                Err(error) => s.library.error = Some(error),
            }
            drop(s);
            ctx.request_repaint();
        });
    }
}

#[cfg(target_os = "ios")]
unsafe extern "C" {
    fn ytm_google_available() -> i32;
    fn ytm_google_start(
        op: i32,
        id: u64,
        callback: extern "C" fn(
            u64,
            *const std::ffi::c_char,
            *const std::ffi::c_char,
            *const std::ffi::c_char,
            *const std::ffi::c_char,
            i32,
        ),
    ) -> i32;
}
#[cfg(target_os = "ios")]
pub fn available() -> bool {
    unsafe { ytm_google_available() == 1 }
}
#[cfg(target_os = "ios")]
fn native_start(op: Operation, id: u64) -> bool {
    unsafe { ytm_google_start(op as i32, id, ios_complete) == 1 }
}
#[cfg(target_os = "ios")]
extern "C" fn ios_complete(
    id: u64,
    name: *const std::ffi::c_char,
    email: *const std::ffi::c_char,
    photo: *const std::ffi::c_char,
    token: *const std::ffi::c_char,
    status: i32,
) {
    fn string(pointer: *const std::ffi::c_char) -> String {
        if pointer.is_null() {
            String::new()
        } else {
            unsafe { std::ffi::CStr::from_ptr(pointer) }
                .to_string_lossy()
                .into_owned()
        }
    }
    let profile = (status == 1).then(|| Profile::new(string(name), string(email), string(photo)));
    complete(id, profile, string(token), status);
}

#[cfg(target_os = "android")]
pub fn available() -> bool {
    let mut ready = false;
    let _ = crate::android_insets::with_activity(|env, activity| {
        ready = env
            .call_method(activity, "googleIdentityAvailable", "()Z", &[])?
            .z()?;
        Ok(())
    });
    ready
}
#[cfg(target_os = "android")]
fn native_start(op: Operation, id: u64) -> bool {
    let mut started = false;
    let _ = crate::android_insets::with_activity(|env, activity| {
        started = env
            .call_method(
                activity,
                "googleIdentityStart",
                "(IJ)Z",
                &[
                    jni::objects::JValue::Int(op as i32),
                    jni::objects::JValue::Long(id as i64),
                ],
            )?
            .z()?;
        Ok(())
    });
    started
}
#[cfg(target_os = "android")]
#[unsafe(no_mangle)]
pub extern "system" fn Java_dev_ytmrs_mobile_GoogleIdentity_complete(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    id: jni::sys::jlong,
    name: jni::objects::JString,
    email: jni::objects::JString,
    photo: jni::objects::JString,
    token: jni::objects::JString,
    status: jni::sys::jint,
) {
    let profile = (status == 1).then(|| {
        let name = if name.is_null() {
            String::new()
        } else {
            env.get_string(&name).map(|v| v.into()).unwrap_or_default()
        };
        let email = if email.is_null() {
            String::new()
        } else {
            env.get_string(&email).map(|v| v.into()).unwrap_or_default()
        };
        let photo = if photo.is_null() {
            String::new()
        } else {
            env.get_string(&photo).map(|v| v.into()).unwrap_or_default()
        };
        Profile::new(name, email, photo)
    });
    let token = if token.is_null() {
        String::new()
    } else {
        env.get_string(&token).map(|v| v.into()).unwrap_or_default()
    };
    complete(id as u64, profile, token, status);
}

#[cfg(test)]
mod write_grant_tests {
    use super::*;
    fn p(email: &str) -> Option<Profile> {
        Some(Profile::new("Test".into(), email.into(), String::new()))
    }
    #[test]
    fn write_requires_same_account_and_token() {
        assert!(write_grant(
            &p("a@example.invalid"),
            &p("a@example.invalid"),
            "test",
            1
        ));
        assert!(!write_grant(
            &p("a@example.invalid"),
            &p("b@example.invalid"),
            "test",
            1
        ));
        assert!(!write_grant(
            &p("a@example.invalid"),
            &p("a@example.invalid"),
            "",
            1
        ));
        assert!(!write_grant(
            &p("a@example.invalid"),
            &p("a@example.invalid"),
            "test",
            0
        ));
        assert!(!write_grant(&p(""), &p(""), "test", 1));
    }
}
