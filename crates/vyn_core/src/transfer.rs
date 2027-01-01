//! Copy a Spotify playlist, or Liked Songs, into YouTube Music (spot2ytm, built in).
//!
//! A transfer runs on its own thread while the app keeps playing: read the
//! Spotify playlist, search YouTube Music for every song, search the doubtful
//! ones again, let the user review what's still doubtful, then create a
//! private playlist or like the songs. The UI reads the shared [`Job`].
//! Progress is saved as it goes, so quitting or losing the connection never
//! repeats work.

use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

use serde::{Deserialize, Serialize};

use crate::model::Track as YtTrack;
use crate::spotify::{self, Source};
use crate::ytmapi::{self, Api, Duplicates, Filter};

pub type Result<T> = std::result::Result<T, Error>;

#[derive(Debug)]
pub enum Error {
    Spotify(spotify::Error),
    Youtube(ytmapi::Error),
    Cancelled,
    Other(String),
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Error::Spotify(e) => write!(f, "{e}"),
            Error::Youtube(e) => write!(f, "{e}"),
            Error::Cancelled => write!(f, "cancelled"),
            Error::Other(m) => write!(f, "{m}"),
        }
    }
}

impl std::error::Error for Error {}

impl From<spotify::Error> for Error {
    fn from(e: spotify::Error) -> Self {
        Error::Spotify(e)
    }
}

impl From<ytmapi::Error> for Error {
    fn from(e: ytmapi::Error) -> Self {
        Error::Youtube(e)
    }
}

/// Doubtful songs looked up at once for review. More gets the account rate
/// limited on long lists.
const CONCURRENCY: usize = 8;
/// Songs matched at once. Their searches are signed out, so they don't count
/// against the account; YouTube refuses some in short bursts, and more at once
/// keeps the rest going meanwhile.
const SEARCHES: usize = 16;
/// The most songs a YouTube Music playlist holds; longer lists are split.
const PLAYLIST_MAX: usize = 5000;
/// How often progress is written while searching or liking.
const SAVE_EVERY: Duration = Duration::from_secs(5);
/// The gap between likes, so YouTube Music doesn't answer some as taken.
const LIKE_GAP: Duration = Duration::from_millis(400);
/// The credential file the Spotify sign-in (`sp_dc` cookie) is saved under.
const COOKIE_FILE: &str = "spotify_sp_dc";

/// How a song came out of the search.
#[derive(Clone, PartialEq, Serialize, Deserialize)]
pub enum Search {
    Pending,
    Found(YtTrack),
    /// A result whose title or artist doesn't match; offered for review.
    Unsure(YtTrack),
    Missing,
    /// Left out during the review.
    Skipped,
}

impl Search {
    pub fn track(&self) -> Option<&YtTrack> {
        match self {
            Search::Found(t) | Search::Unsure(t) => Some(t),
            _ => None,
        }
    }
}

/// Where the songs go.
#[derive(Clone, PartialEq, Debug, Serialize, Deserialize)]
pub enum Dest {
    /// A new private playlist with this name.
    Playlist(String),
    /// The account's Liked Music.
    Liked,
}

#[derive(Clone, PartialEq, Debug)]
pub enum Phase {
    Reading,
    Searching,
    /// Searching the doubtful songs again, with videos.
    Checking,
    /// Waiting for the user to go through `doubts`.
    Review,
    Saving,
    Done,
    Failed(String),
}

impl Phase {
    pub fn running(&self) -> bool {
        !matches!(self, Phase::Done | Phase::Failed(_))
    }
}

/// A song the user picks for: the alternatives found for it and what they chose.
pub struct Doubt {
    pub index: usize,
    pub candidates: Vec<YtTrack>,
    /// Which candidates are videos rather than songs.
    pub videos: Vec<bool>,
    pub decision: Option<Decision>,
    /// A matched song opened for a change: its alternatives are still being searched.
    pub loading: bool,
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Decision {
    Keep,
    Pick(usize),
    Skip,
}

#[derive(Clone)]
pub struct Summary {
    pub added: usize,
    /// Songs that matched the same YouTube Music song as an earlier one.
    pub duplicates: usize,
    /// Liked Music only: songs that were liked already.
    pub already: usize,
    pub playlists: Vec<String>,
    pub elapsed: Duration,
}

pub struct Job {
    pub source: Source,
    pub name: String,
    pub dest: Dest,
    pub phase: Phase,
    /// Spotify songs read, of the total.
    pub read: (usize, usize),
    pub read_secs: Option<f32>,
    pub tracks: Vec<spotify::SpotifyTrack>,
    pub results: Vec<Search>,
    /// Removed songs and podcast episodes in the Spotify playlist.
    pub not_songs: usize,
    /// When the current search pass started, and how many songs it had left then.
    search_started: Option<(Instant, usize)>,
    pub doubts: Vec<Doubt>,
    /// Liking or adding: done, of the total.
    pub saving: (usize, usize),
    /// Liking again the songs YouTube Music dropped: done, of how many.
    pub redo: Option<(usize, usize)>,
    pub summary: Option<Summary>,
    pub paused: bool,
    started: Instant,
    /// Playlists already created, so a resumed transfer doesn't make them twice.
    created: Vec<String>,
    /// Songs added to those playlists so far (a batch at a time).
    added: usize,
    /// Songs this transfer has liked so far.
    liked: usize,
    /// The review is done; a resumed transfer goes straight to adding.
    reviewed: bool,
    /// The Spotify playlist's cover.
    pub art: Option<String>,
}

impl Job {
    pub fn searched(&self) -> usize {
        self.results
            .iter()
            .filter(|r| **r != Search::Pending)
            .count()
    }

    pub fn count(&self, f: impl Fn(&Search) -> bool) -> usize {
        self.results.iter().filter(|r| f(r)).count()
    }

    /// Seconds left in the search, from the pace so far.
    pub fn eta(&self) -> Option<u64> {
        let (at, left_then) = self.search_started?;
        let left = self.results.len() - self.searched();
        let done = left_then.saturating_sub(left);
        let secs = at.elapsed().as_secs_f64();
        (done >= 8 && secs > 1.0).then(|| (left as f64 * secs / done as f64).ceil() as u64)
    }

    /// The doubt shown now: the first without a decision.
    pub fn current_doubt(&self) -> Option<usize> {
        self.doubts.iter().position(|d| d.decision.is_none())
    }
}

/// Whether a Spotify playlist is someone's liked songs under another name, which the
/// transfer offers to add to Liked Music instead of a playlist.
pub fn is_likes(name: &str) -> bool {
    let n = name.trim().to_lowercase();
    matches!(n.as_str(), "liked songs" | "likes")
}

/// The Spotify side: the signed-in account and its library.
#[derive(Clone)]
pub enum AccountState {
    /// Signed in, not read yet (read when the transfer page or Settings first shows it).
    Unknown,
    SignedOut,
    Loading,
    SignedIn {
        name: String,
        library: Vec<spotify::LibraryEntry>,
    },
    Failed(String),
}

/// A transfer that stopped part way, from an earlier run.
#[derive(Clone)]
pub struct Resumable {
    pub source: Source,
    pub name: String,
    pub dest: Dest,
    pub searched: usize,
    pub total: usize,
}

/// A pasted playlist link and what it turned out to be (`None` while it's looked up).
pub type Lookup = (String, Option<std::result::Result<spotify::LibraryEntry, String>>);

/// The progress file: everything needed to pick a transfer up again.
#[derive(Serialize, Deserialize)]
struct Saved {
    version: u32,
    key: String,
    name: String,
    dest: Dest,
    tracks: Vec<spotify::SpotifyTrack>,
    results: Vec<Search>,
    not_songs: usize,
    created: Vec<String>,
    #[serde(default)]
    added: usize,
    #[serde(default)]
    liked: usize,
    #[serde(default)]
    reviewed: bool,
    #[serde(default)]
    sync: bool,
}

const SAVED_VERSION: u32 = 1;

pub struct Transfer {
    job: Mutex<Option<Job>>,
    account: Mutex<AccountState>,
    resumable: Mutex<Option<Resumable>>,
    lookup: Mutex<Option<Lookup>>,
    /// Signalled on cancel, pause toggles and review decisions.
    gate: Mutex<()>,
    signal: Condvar,
    cancel: AtomicBool,
    /// The YouTube Music channel the running job goes to.
    pinned_epoch: AtomicUsize,
    /// Bumped on every sign-in or sign-out, so a slow account read can't undo a newer one.
    account_gen: AtomicUsize,
    api: Arc<Api>,
    data_dir: PathBuf,
    wake: Arc<dyn Fn() + Send + Sync>,
}

impl Transfer {
    pub fn new(data_dir: &Path, api: Arc<Api>, wake: Arc<dyn Fn() + Send + Sync>) -> Arc<Self> {
        let this = Arc::new(Self {
            job: Mutex::new(None),
            account: Mutex::new(if cookie_path(data_dir).exists() {
                AccountState::Unknown
            } else {
                AccountState::SignedOut
            }),
            lookup: Mutex::new(None),
            resumable: Mutex::new(None),
            gate: Mutex::new(()),
            signal: Condvar::new(),
            cancel: AtomicBool::new(false),
            pinned_epoch: AtomicUsize::new(0),
            account_gen: AtomicUsize::new(0),
            api,
            data_dir: data_dir.to_owned(),
            wake,
        });
        *this.resumable.lock().unwrap() = this.find_resumable();
        this
    }

    fn dir(&self) -> PathBuf {
        self.data_dir.join("transfers")
    }

    fn path(&self, source: &Source) -> PathBuf {
        self.dir().join(format!("{}.json", source.key()))
    }

    fn forget(&self, source: &Source) {
        let _ = std::fs::remove_file(self.path(source));
    }

    /// Throw away a stopped transfer's progress.
    pub fn discard_saved(&self, source: &Source) {
        self.forget(source);
        *self.resumable.lock().unwrap() = self.find_resumable();
    }

    fn find_resumable(&self) -> Option<Resumable> {
        let newest = std::fs::read_dir(self.dir())
            .ok()?
            .flatten()
            .filter(|e| e.path().extension().is_some_and(|x| x == "json"))
            .max_by_key(|e| e.metadata().and_then(|m| m.modified()).ok())?;
        let s: Saved = serde_json::from_slice(&std::fs::read(newest.path()).ok()?).ok()?;
        let source = if s.key == "liked" {
            Source::Liked
        } else {
            Source::Playlist(s.key.clone())
        };
        Some(Resumable {
            source,
            name: s.name,
            dest: s.dest,
            searched: s.results.iter().filter(|r| **r != Search::Pending).count(),
            total: s.tracks.len(),
        })
    }

    fn wake(&self) {
        (self.wake)()
    }

    pub fn running(&self) -> bool {
        self.job
            .lock()
            .unwrap()
            .as_ref()
            .is_some_and(|j| j.phase.running())
    }

    /// A snapshot of the running job, for the UI to read each frame.
    pub fn job(&self) -> Option<JobView> {
        let j = self.job.lock().unwrap();
        j.as_ref().map(JobView::from)
    }

    /// The Spotify account state, cloned out for the UI.
    pub fn account_state(&self) -> AccountState {
        self.account.lock().unwrap().clone()
    }

    /// The pasted-link lookup in flight or done, cloned out for the UI.
    pub fn lookup(&self) -> Option<Lookup> {
        self.lookup.lock().unwrap().clone()
    }

    /// A stopped transfer from an earlier run that can be resumed.
    pub fn resumable(&self) -> Option<Resumable> {
        self.resumable.lock().unwrap().clone()
    }

    /// Stop the transfer and forget its progress.
    pub fn cancel(&self) {
        self.cancel.store(true, Ordering::Relaxed);
        self.signal.notify_all();
    }

    /// Close a finished or failed transfer, back to the start screen.
    pub fn dismiss(&self) {
        let mut job = self.job.lock().unwrap();
        if job.as_ref().is_some_and(|j| !j.phase.running()) {
            *job = None;
        }
    }

    pub fn set_paused(&self, paused: bool) {
        if let Some(j) = self.job.lock().unwrap().as_mut() {
            j.paused = paused;
        }
        self.signal.notify_all();
    }

    /// Record a review decision for the current doubt.
    pub fn decide(&self, doubt: usize, decision: Decision) {
        let mut guard = self.job.lock().unwrap();
        let Some(job) = guard.as_mut() else { return };
        if let Some(d) = job.doubts.get_mut(doubt) {
            d.decision = Some(decision);
            if job.current_doubt().is_none() {
                self.signal.notify_one();
            }
        }
    }

    /// Decide a doubt with a song found by hand (a search outside the candidates): it joins
    /// the candidates and is picked.
    pub fn decide_with(&self, doubt: usize, track: YtTrack) {
        {
            let mut guard = self.job.lock().unwrap();
            let Some(job) = guard.as_mut().filter(|j| j.phase == Phase::Review) else {
                return;
            };
            let Some(d) = job.doubts.get_mut(doubt) else {
                return;
            };
            let k = match d.candidates.iter().position(|c| c.id == track.id) {
                Some(k) => k,
                None => {
                    // Search results without an album are videos.
                    d.videos.push(track.album.is_none());
                    d.candidates.push(track);
                    d.candidates.len() - 1
                }
            };
            d.loading = false;
            d.decision = Some(Decision::Pick(k));
            if job.current_doubt().is_none() {
                self.signal.notify_one();
            }
        }
        self.wake();
    }

    /// Keep the current picks for every song not reviewed yet.
    pub fn finish_review(&self) {
        let mut guard = self.job.lock().unwrap();
        let Some(job) = guard.as_mut() else { return };
        for d in &mut job.doubts {
            d.decision.get_or_insert(Decision::Keep);
        }
        self.signal.notify_one();
    }

    /// Cancelled: stop. Paused: wait here.
    fn checkpoint(&self) -> Result<()> {
        loop {
            if self.cancel.load(Ordering::Relaxed) {
                return Err(Error::Cancelled);
            }
            // The rest would go to another channel than the part done.
            if self.pinned_epoch.load(Ordering::Relaxed) != self.api.epoch() as usize {
                return Err(Error::Other("the YouTube Music account changed".into()));
            }
            let paused = self.job.lock().unwrap().as_ref().is_some_and(|j| j.paused);
            if !paused {
                return Ok(());
            }
            let g = self.gate.lock().unwrap();
            let _ = self.signal.wait_timeout(g, Duration::from_millis(250));
        }
    }

    fn with_job<R>(&self, f: impl FnOnce(&mut Job) -> R) -> R {
        f(self.job.lock().unwrap().as_mut().expect("transfer job"))
    }

    fn save(&self) {
        let saved = {
            let guard = self.job.lock().unwrap();
            let Some(j) = guard.as_ref() else { return };
            if j.tracks.is_empty() {
                return;
            }
            Saved {
                version: SAVED_VERSION,
                key: j.source.key().to_owned(),
                name: j.name.clone(),
                dest: j.dest.clone(),
                tracks: j.tracks.clone(),
                results: j.results.clone(),
                not_songs: j.not_songs,
                created: j.created.clone(),
                added: j.added,
                liked: j.liked,
                reviewed: j.reviewed,
                sync: false,
            }
        };
        let path = self.path(&Source::from_key(&saved.key));
        let write = || -> std::result::Result<(), std::io::Error> {
            std::fs::create_dir_all(self.dir())?;
            let tmp = path.with_extension("json.tmp");
            std::fs::write(&tmp, serde_json::to_vec(&saved).unwrap())?;
            std::fs::rename(&tmp, &path)?;
            Ok(())
        };
        if let Err(e) = write() {
            eprintln!("[vyn_core] couldn't save transfer progress: {e}");
        }
    }

    fn load_saved(&self, source: &Source) -> Option<Saved> {
        let s: Saved = serde_json::from_slice(&std::fs::read(self.path(source)).ok()?).ok()?;
        (s.version == SAVED_VERSION && s.key == source.key() && s.results.len() == s.tracks.len())
            .then_some(s)
    }
}

impl Source {
    fn from_key(key: &str) -> Self {
        if key == "liked" {
            Source::Liked
        } else {
            Source::Playlist(key.to_owned())
        }
    }

}

fn cookie_path(data_dir: &Path) -> PathBuf {
    data_dir.join(COOKIE_FILE)
}

/// What the UI reads: the job's public state, cloned out of its lock.
#[derive(Clone)]
pub struct JobView {
    pub source: Source,
    pub name: String,
    pub dest: Dest,
    pub phase: Phase,
    pub read: (usize, usize),
    pub read_secs: Option<f32>,
    pub tracks: Vec<spotify::SpotifyTrack>,
    pub results: Vec<Search>,
    pub not_songs: usize,
    pub eta: Option<u64>,
    pub doubts: Vec<DoubtView>,
    pub saving: (usize, usize),
    pub redo: Option<(usize, usize)>,
    pub summary: Option<Summary>,
    pub paused: bool,
    pub art: Option<String>,
}

#[derive(Clone)]
pub struct DoubtView {
    pub index: usize,
    pub candidates: Vec<YtTrack>,
    pub videos: Vec<bool>,
    pub decision: Option<Decision>,
    pub loading: bool,
}

impl From<&Job> for JobView {
    fn from(j: &Job) -> Self {
        Self {
            source: j.source.clone(),
            name: j.name.clone(),
            dest: j.dest.clone(),
            phase: j.phase.clone(),
            read: j.read,
            read_secs: j.read_secs,
            tracks: j.tracks.clone(),
            results: j.results.clone(),
            not_songs: j.not_songs,
            eta: j.eta(),
            doubts: j
                .doubts
                .iter()
                .map(|d| DoubtView {
                    index: d.index,
                    candidates: d.candidates.clone(),
                    videos: d.videos.clone(),
                    decision: d.decision,
                    loading: d.loading,
                })
                .collect(),
            saving: j.saving,
            redo: j.redo,
            summary: j.summary.clone(),
            paused: j.paused,
            art: j.art.clone(),
        }
    }
}

impl Transfer {
    /// Start a transfer; `resume` picks up the saved progress for the same source and
    /// destination, otherwise it starts over.
    pub fn start(self: &Arc<Self>, source: Source, dest: Dest, resume: bool) {
        if self.running() {
            return;
        }
        if !resume {
            self.forget(&source);
        }
        self.cancel.store(false, Ordering::Relaxed);
        *self.resumable.lock().unwrap() = None;
        *self.job.lock().unwrap() = Some(Job {
            name: String::new(),
            source: source.clone(),
            dest,
            phase: Phase::Reading,
            read: (0, 0),
            read_secs: None,
            tracks: Vec::new(),
            results: Vec::new(),
            not_songs: 0,
            search_started: None,
            doubts: Vec::new(),
            saving: (0, 0),
            redo: None,
            paused: false,
            started: Instant::now(),
            created: Vec::new(),
            added: 0,
            liked: 0,
            reviewed: false,
            summary: None,
            art: None,
        });
        self.pinned_epoch.store(self.api.epoch() as usize, Ordering::Relaxed);
        let this = self.clone();
        std::thread::spawn(move || {
            let res = this.run();
            let mut guard = this.job.lock().unwrap();
            if let Some(job) = guard.as_mut() {
                match res {
                    Ok(()) => {}
                    Err(Error::Cancelled) => {
                        this.forget(&job.source);
                        *guard = None;
                    }
                    Err(e) => {
                        let saved = !job.tracks.is_empty();
                        job.phase = Phase::Failed(if saved {
                            format!("Progress saved. {e}")
                        } else {
                            e.to_string()
                        });
                        drop(guard);
                        *this.resumable.lock().unwrap() = this.find_resumable();
                    }
                }
            }
            this.wake();
        });
    }

    fn run(&self) -> Result<()> {
        if self.api.account().is_none() {
            return Err(Error::Other("sign in to YouTube Music first".into()));
        }
        let source = self.with_job(|j| j.source.clone());
        let dest = self.with_job(|j| j.dest.clone());

        // ---- read the Spotify side, or pick up saved progress (for the same destination)
        match self.load_saved(&source).filter(|s| s.dest == dest) {
            Some(s) => self.with_job(|j| {
                j.read = (s.tracks.len(), s.tracks.len());
                j.name = s.name;
                j.tracks = s.tracks;
                j.results = s.results;
                j.not_songs = s.not_songs;
                j.created = s.created;
                j.added = s.added;
                j.liked = s.liked;
                j.reviewed = s.reviewed;
            }),
            None => {
                let t = Instant::now();
                let cookie = self.cookie();
                if cookie.is_none() && source == Source::Liked {
                    return Err(Error::Other("sign in to Spotify to transfer Liked Songs".into()));
                }
                let client = spotify::Client::connect(cookie.as_deref(), &self.data_dir)?;
                let playlist = match &source {
                    Source::Playlist(id) => client.playlist(id)?,
                    Source::Liked => client.liked()?,
                };
                self.with_job(|j| {
                    j.read_secs = Some(t.elapsed().as_secs_f32());
                    j.read = (playlist.tracks.len(), playlist.tracks.len());
                    j.results = vec![Search::Pending; playlist.tracks.len()];
                    j.name = playlist.name;
                    j.art = playlist.art;
                    j.tracks = playlist.tracks;
                    j.not_songs = playlist.skipped;
                });
                self.save();
            }
        }

        // ---- search YouTube Music; a pass that hits network trouble leaves songs pending
        self.with_job(|j| j.phase = Phase::Searching);
        self.wake();
        for pass in 0..3 {
            if pass > 0 {
                std::thread::sleep(Duration::from_secs(3 * pass));
            }
            if self.search_pass()? == 0 {
                break;
            }
        }
        let pending = self.with_job(|j| j.count(|r| *r == Search::Pending));
        if pending != 0 {
            return Err(Error::Other(format!("{pending} songs could not be searched")));
        }

        // ---- search the doubtful songs again, with videos, for the review
        let doubtful: Vec<usize> = self.with_job(|j| {
            j.phase = Phase::Checking;
            if j.reviewed {
                return Vec::new();
            }
            (0..j.results.len())
                .filter(|&i| matches!(j.results[i], Search::Unsure(_) | Search::Missing))
                .collect()
        });
        self.wake();
        let tracks: Vec<spotify::SpotifyTrack> =
            self.with_job(|j| doubtful.iter().map(|&i| j.tracks[i].clone()).collect());
        let found = self.parallel(doubtful.len(), CONCURRENCY, |k| {
            let t = &tracks[k];
            if self.checkpoint().is_err() {
                return Vec::new();
            }
            candidates(&self.api, t).unwrap_or_default()
        });
        self.checkpoint()?;
        self.with_job(|j| {
            for (k, cands) in found.into_iter().enumerate() {
                let i = doubtful[k];
                // YouTube's results vary between searches, so the second one often has the
                // exact song, or at least a likelier pick than the first.
                let t = &j.tracks[i];
                let songs: Vec<YtTrack> = cands
                    .iter()
                    .filter(|(_, video)| !video)
                    .map(|(h, _)| h.clone())
                    .collect();
                if let Some((hit, sure)) = best(&songs, t) {
                    if sure {
                        j.results[i] = Search::Found(hit);
                        continue;
                    }
                    if j.results[i]
                        .track()
                        .is_none_or(|cur| score(&hit, t) > score(cur, t))
                    {
                        j.results[i] = Search::Unsure(hit);
                    }
                }
                let (candidates, videos): (Vec<YtTrack>, Vec<bool>) =
                    cands.into_iter().unzip();
                j.doubts.push(Doubt {
                    index: i,
                    candidates,
                    videos,
                    decision: None,
                    loading: false,
                });
            }
        });
        self.save();

        // ---- the user goes through what's still doubtful
        if self.with_job(|j| !j.doubts.is_empty()) {
            self.with_job(|j| j.phase = Phase::Review);
            self.wake();
            while self.with_job(|j| j.current_doubt().is_some()) {
                let g = self.gate.lock().unwrap();
                let _ = self.signal.wait_timeout(g, Duration::from_millis(250));
                self.checkpoint()?;
            }
            self.with_job(|j| {
                for d in std::mem::take(&mut j.doubts) {
                    match d.decision {
                        Some(Decision::Pick(k)) if k < d.candidates.len() => {
                            j.results[d.index] = Search::Found(d.candidates[k].clone())
                        }
                        Some(Decision::Skip) => j.results[d.index] = Search::Skipped,
                        _ => {}
                    }
                }
            });
        }
        self.with_job(|j| j.reviewed = true);
        self.save();

        // ---- add them
        self.with_job(|j| j.phase = Phase::Saving);
        self.wake();
        let (ids, picked, dest) = self.with_job(|j| {
            if j.dest == Dest::Playlist(String::new()) {
                j.dest = Dest::Playlist(format!("From Spotify: {}", j.name));
            }
            let mut seen = HashSet::new();
            let ids: Vec<String> = j
                .results
                .iter()
                .filter_map(Search::track)
                .filter(|t| seen.insert(t.id.clone()))
                .map(|t| t.id.clone())
                .collect();
            (
                ids,
                j.results.iter().filter(|r| r.track().is_some()).count(),
                j.dest.clone(),
            )
        });
        if ids.is_empty() {
            return Err(Error::Other("no songs were found on YouTube Music".into()));
        }
        let duplicates = picked - ids.len();
        let (playlists, already) = match &dest {
            Dest::Playlist(title) => (self.create_playlists(title, &ids)?, 0),
            Dest::Liked => (Vec::new(), self.like_all(&ids)?),
        };

        let elapsed = self.with_job(|j| j.started.elapsed());
        self.with_job(|j| {
            let added = if dest == Dest::Liked { j.liked } else { ids.len() };
            j.summary = Some(Summary {
                added,
                duplicates,
                already,
                playlists,
                elapsed,
            });
            j.phase = Phase::Done;
        });
        self.forget(&source);
        Ok(())
    }
}

impl Transfer {
    /// Run `f` over `0..n` on up to `workers` threads, in order of completion.
    fn parallel<G, F>(&self, n: usize, workers: usize, f: F) -> Vec<G>
    where
        F: Fn(usize) -> G + Sync,
        G: Send,
    {
        let next = AtomicUsize::new(0);
        let out: Mutex<Vec<Option<G>>> = Mutex::new((0..n).map(|_| None).collect());
        std::thread::scope(|s| {
            for _ in 0..workers.min(n) {
                s.spawn(|| loop {
                    let i = next.fetch_add(1, Ordering::Relaxed);
                    if i >= n {
                        break;
                    }
                    out.lock().unwrap()[i] = Some(f(i));
                });
            }
        });
        out
            .into_inner()
            .unwrap()
            .into_iter()
            .map(|o| o.unwrap())
            .collect()
    }

    /// One pass over the pending songs; returns how many are still pending (failed).
    fn search_pass(&self) -> Result<usize> {
        let todo: Vec<(usize, spotify::SpotifyTrack)> = self.with_job(|j| {
            let todo: Vec<(usize, spotify::SpotifyTrack)> = (0..j.tracks.len())
                .filter(|&i| j.results[i] == Search::Pending)
                .map(|i| (i, j.tracks[i].clone()))
                .collect();
            j.search_started = Some((Instant::now(), todo.len()));
            todo
        });
        let results = self.parallel(todo.len(), SEARCHES, |k| {
            let (i, t) = &todo[k];
            if let Err(e) = self.checkpoint() {
                return (*i, Err(e));
            }
            (*i, search_song(&self.api, t))
        });
        let mut failed = 0;
        let mut last_save = Instant::now();
        let mut last_wake = Instant::now();
        for (i, res) in results {
            self.checkpoint()?;
            let result = match res {
                Ok(Some((t, true))) => Search::Found(t),
                Ok(Some((t, false))) => Search::Unsure(t),
                Ok(None) => Search::Missing,
                Err(e) if signed_out(&e) => return Err(e),
                Err(_) => {
                    failed += 1;
                    Search::Pending
                }
            };
            self.with_job(|j| j.results[i] = result);
            if last_save.elapsed() > SAVE_EVERY {
                self.save();
                last_save = Instant::now();
            }
            // Repaint about 8 times a second, not once a song.
            if last_wake.elapsed() > Duration::from_millis(120) {
                self.wake();
                last_wake = Instant::now();
            }
        }
        self.save();
        self.wake();
        Ok(failed)
    }

    /// Create the playlist (parts of 5,000 for longer lists) and add the songs a batch at
    /// a time. Progress is saved after each step, so a retry never makes a second
    /// playlist or adds a batch twice.
    fn create_playlists(&self, title: &str, ids: &[String]) -> Result<Vec<String>> {
        const BATCH: usize = 200;
        let parts: Vec<&[String]> = ids.chunks(PLAYLIST_MAX).collect();
        self.with_job(|j| j.saving = (j.added.min(ids.len()), ids.len()));
        for (n, part) in parts.iter().enumerate() {
            let base = n * PLAYLIST_MAX;
            let id = match self.with_job(|j| j.created.get(n).cloned()) {
                Some(id) => id,
                None => {
                    self.checkpoint()?;
                    let part_title = if parts.len() > 1 {
                        format!("{title} ({})", n + 1)
                    } else {
                        title.to_owned()
                    };
                    let first = &part[..part.len().min(BATCH)];
                    // Not retried here: one that timed out may still have made the playlist.
                    let id = ytmapi::create_playlist_with(&self.api, &part_title, first)?;
                    self.with_job(|j| {
                        j.created.push(id.clone());
                        j.added = base + first.len();
                        j.saving.0 = j.added;
                    });
                    self.save();
                    self.wake();
                    id
                }
            };
            loop {
                let done = self
                    .with_job(|j| j.added.saturating_sub(base))
                    .min(part.len());
                if done == part.len() {
                    break;
                }
                self.checkpoint()?;
                let batch = &part[done..(done + BATCH).min(part.len())];
                // Adding skips songs already in the playlist, so a repeated batch is harmless.
                retry(|| ytmapi::add_videos(&self.api, &id, batch, Duplicates::Skip).map_err(Error::Youtube))?;
                self.with_job(|j| {
                    j.added = base + done + batch.len();
                    j.saving.0 = j.added;
                });
                self.save();
                self.wake();
            }
        }
        Ok(self.with_job(|j| j.created.clone()))
    }

    /// Like every song that isn't liked yet, oldest first, so Liked Music ends up in
    /// Spotify's order (newest at the top). Returns how many were liked before the
    /// transfer. Resuming skips what's liked by then, this transfer's likes included.
    fn like_all(&self, ids: &[String]) -> Result<usize> {
        let read_liked = || -> Result<HashSet<String>> {
            let lm = retry(|| ytmapi::playlist(&self.api, "LM", true, 20_000).map_err(Error::Youtube))?;
            Ok(lm.tracks.into_iter().map(|t| t.id).collect())
        };
        let liked = read_liked()?;
        let todo: Vec<&String> = ids.iter().rev().filter(|id| !liked.contains(*id)).collect();
        let earlier = self.with_job(|j| {
            j.saving = (j.liked, j.liked + todo.len());
            j.liked
        });
        let mut last_save = Instant::now();
        for id in &todo {
            self.like_one(id, true)?;
            std::thread::sleep(LIKE_GAP);
            if last_save.elapsed() > SAVE_EVERY {
                self.save();
                last_save = Instant::now();
            }
        }
        // Look again: YouTube Music drops some likes it answered as taken, and songs unliked
        // just before were skipped above as liked. Like what's missing once more.
        let (mut gone, mut before) = (0, usize::MAX);
        for round in 0..3 {
            std::thread::sleep(Duration::from_secs(2));
            let now = read_liked()?;
            let missing: Vec<&String> = ids.iter().rev().filter(|id| !now.contains(*id)).collect();
            if round == 0 {
                // Of those, the ones skipped as liked count as liked by this transfer now.
                gone = missing.iter().filter(|id| liked.contains(**id)).count();
                self.with_job(|j| j.saving.1 += gone);
            }
            if missing.is_empty() || missing.len() >= before {
                break;
            }
            before = missing.len();
            self.with_job(|j| j.redo = Some((0, missing.len())));
            self.wake();
            for (i, id) in missing.iter().enumerate() {
                self.like_one(id, round == 0 && liked.contains(*id))?;
                self.with_job(|j| j.redo = Some((i + 1, missing.len())));
                std::thread::sleep(LIKE_GAP);
            }
        }
        self.with_job(|j| j.redo = None);
        self.save();
        Ok((ids.len() - todo.len() - gone).saturating_sub(earlier))
    }

    /// Like one song; `count`: it adds to the transfer's liked songs (not when it's one
    /// liked once already that YouTube Music dropped).
    fn like_one(&self, id: &str, count: bool) -> Result<()> {
        self.checkpoint()?;
        let mut tries = 0;
        loop {
            tries += 1;
            let sent = ytmapi::set_like(&self.api, id, true);
            match sent {
                Ok(()) => break,
                Err(e) if signed_out_yt(&e) => return Err(Error::Youtube(e)),
                Err(_) if tries < 4 => {
                    std::thread::sleep(Duration::from_millis(800 * tries));
                }
                Err(_) => return Err(Error::Other(format!("couldn't like {id}"))),
            }
        }
        if count {
            self.with_job(|j| {
                j.liked += 1;
                j.saving.0 = j.liked;
            });
        }
        self.wake();
        Ok(())
    }
}

/// A signed-in request, tried up to three times: YouTube Music now and then refuses one
/// (a 403 or a timeout) and takes the same request a moment later.
fn retry<T>(mut f: impl FnMut() -> Result<T>) -> Result<T> {
    let mut tries = 0;
    loop {
        tries += 1;
        match f() {
            Err(e) if tries < 3 && !signed_out(&e) => {
                std::thread::sleep(Duration::from_millis(1000 * tries));
            }
            r => return r,
        }
    }
}

fn signed_out(e: &Error) -> bool {
    match e {
        Error::Youtube(ytmapi::Error::SignedOut) => true,
        Error::Youtube(ytmapi::Error::Http { status, .. }) => *status == 401,
        _ => false,
    }
}

fn signed_out_yt(e: &ytmapi::Error) -> bool {
    matches!(
        e,
        ytmapi::Error::SignedOut | ytmapi::Error::Http { status: 401, .. }
    )
}

/// What to search for, best first: the plain title and the main artist, the way a
/// person types it ("GO The Kid LAROI"), then everything Spotify lists.
fn queries(t: &spotify::SpotifyTrack) -> Vec<String> {
    let title = plain_title(&t.name);
    let first = t.artists.first().map(String::as_str).unwrap_or_default();
    let mut out = vec![format!("{title} {first}").trim().to_owned()];
    let full = format!("{} {}", t.name, t.artists.join(" "))
        .trim()
        .to_owned();
    if !out.contains(&full) {
        out.push(full);
    }
    out
}

/// The title without "(feat. ...)", "[Remastered]" or " - 2011 Remaster".
fn plain_title(s: &str) -> &str {
    let cut = s
        .find(['(', '['])
        .into_iter()
        .chain(s.find(" - "))
        .min()
        .unwrap_or(s.len());
    match s[..cut].trim() {
        "" => s.trim(),
        t => t,
    }
}

/// The best song result for a Spotify track, and whether it's surely the same song.
/// Searched signed out first: YouTube refuses far fewer of those. A song still not
/// found surely gets one signed-in search before settling.
fn search_song(api: &Api, t: &spotify::SpotifyTrack) -> Result<Option<(YtTrack, bool)>> {
    let mut hits: Vec<YtTrack> = Vec::new();
    let add = |hits: &mut Vec<YtTrack>, found: Vec<YtTrack>| {
        let new: Vec<YtTrack> = found
            .into_iter()
            .take(5)
            .filter(|h| !hits.iter().any(|x| x.id == h.id))
            .collect();
        hits.extend(new);
    };
    let queries = queries(t);
    for q in &queries {
        let found = match ytmapi::search_songs_in_english(api, q, false, 5) {
            Ok(found) => found,
            // Refused even after retries: the account's search may still answer.
            Err(_) => ytmapi::search_songs_in_english(api, q, true, 5)?,
        };
        add(&mut hits, found);
        if let Some(b) = best(&hits, t).filter(|(_, sure)| *sure) {
            return Ok(Some(b));
        }
    }
    if api.account().is_some() {
        match ytmapi::search_songs_in_english(api, &queries[0], true, 5) {
            Ok(found) => add(&mut hits, found),
            Err(e) if hits.is_empty() => return Err(Error::Youtube(e)),
            Err(_) => {}
        }
    }
    Ok(best(&hits, t))
}

/// What to offer for a doubtful song: the top songs, likeliest first, then videos.
fn candidates(api: &Api, t: &spotify::SpotifyTrack) -> Result<Vec<(YtTrack, bool)>> {
    let q = queries(t).swap_remove(0);
    let songs = ytmapi::search_songs_in_english(api, &q, true, 5)?;
    let videos = ytmapi::search_tracks_signed_in(api, &q, Filter::All)?;
    let signed_out = ytmapi::search_songs_in_english(api, &q, false, 5).ok();
    let songs = songs
        .into_iter()
        .take(5)
        .chain(signed_out.unwrap_or_default().into_iter().take(5));
    let mut out: Vec<(YtTrack, bool)> = Vec::new();
    for (hit, video) in songs.map(|s| (s, false)).chain(videos.into_iter().take(3).map(|v| (v, true)))
    {
        // The same song is often listed twice, from the album and a single.
        let label = |t: &YtTrack| (t.title.to_lowercase(), t.artist_line().to_lowercase());
        if !out
            .iter()
            .any(|(h, _)| h.id == hit.id || (!video && label(h) == label(&hit)))
        {
            out.push((hit, video));
        }
    }
    // Likeliest songs first; videos stay last, in YouTube's order.
    out.sort_by_key(|(h, video)| (*video, if *video { 0 } else { -score(h, t) }));
    // Five songs, as one search gave: the two searches mostly agree.
    let mut songs = 0;
    out.retain(|(_, video)| {
        songs += usize::from(!video);
        *video || songs <= 5
    });
    Ok(out)
}

/// The best song result for a Spotify track, and whether it's surely the same song.
fn best(hits: &[YtTrack], t: &spotify::SpotifyTrack) -> Option<(YtTrack, bool)> {
    // max_by_key keeps the last of equal scores, so walk from the bottom up.
    let hit = hits.iter().rev().max_by_key(|h| score(h, t))?;
    Some((hit.clone(), matches(hit, t)))
}

/// Whether a result is surely the track: its title, one of its artists (or, when YouTube
/// writes the artist in another script, the same length to a few seconds), and not a
/// recording of a very different length.
fn matches(hit: &YtTrack, t: &spotify::SpotifyTrack) -> bool {
    let same_length = gap(hit, t).is_some_and(|g| g <= 3);
    title_matches(hit, t)
        && !too_long_or_short(hit, t)
        && (artist_matches(hit, t) || (same_length && other_script(hit, t)))
}

fn title_matches(hit: &YtTrack, t: &spotify::SpotifyTrack) -> bool {
    title_score(hit, t) > 0
}

/// 4 for the same title, 3 for one a letter or so off, 2 when one holds the other.
/// YouTube writes Japanese and other titles as "はつこい - Hatsukoi": either half may be
/// the Spotify title.
fn title_score(hit: &YtTrack, t: &spotify::SpotifyTrack) -> i32 {
    let want = base_title(&t.name);
    let parts = std::iter::once(hit.title.as_str()).chain(hit.title.split(" - "));
    parts
        .map(base_title)
        .map(|got| match () {
            _ if want.is_empty() || got.is_empty() => 0,
            _ if want == got => 4,
            _ if similar(&want, &got) => 3,
            _ if want.contains(&got) || got.contains(&want) => 2,
            _ => 0,
        })
        .max()
        .unwrap_or(0)
}

/// At most one edit per seven letters, for titles of six letters or more.
fn similar(a: &str, b: &str) -> bool {
    let (a, b): (Vec<char>, Vec<char>) = (a.chars().collect(), b.chars().collect());
    let longest = a.len().max(b.len());
    if a.len().min(b.len()) < 6 || a.len().abs_diff(b.len()) * 7 > longest {
        return false;
    }
    let mut row: Vec<usize> = (0..=b.len()).collect();
    for (i, ca) in a.iter().enumerate() {
        let mut diag = row[0];
        row[0] = i + 1;
        for (j, cb) in b.iter().enumerate() {
            let next = (diag + (ca != cb) as usize)
                .min(row[j] + 1)
                .min(row[j + 1] + 1);
            diag = row[j + 1];
            row[j + 1] = next;
        }
    }
    row[b.len()] * 7 <= longest
}

fn artist_matches(hit: &YtTrack, t: &spotify::SpotifyTrack) -> bool {
    t.artists.iter().any(|a| same_artist(hit, a))
}

/// Whether a result credits this artist: by name, give or take "The" and a typo, or as
/// part of a group ("The Miracles" for "Smokey Robinson & The Miracles").
fn same_artist(hit: &YtTrack, artist: &str) -> bool {
    let name = |s: &str| {
        let s = s.trim();
        norm(
            s.get(..4)
                .filter(|p| p.eq_ignore_ascii_case("the "))
                .map_or(s, |_| &s[4..]),
        )
    };
    let (want, line) = (name(artist), norm(&hit.artist_line()));
    let members: Vec<String> = artist
        .split(" & ")
        .flat_map(|p| p.split(" and "))
        .flat_map(|p| p.split(", "))
        .map(name)
        .collect();
    !want.is_empty()
        && (line.contains(&want)
            || hit
                .artists
                .iter()
                .map(|a| name(&a.name))
                .any(|got| similar(&want, &got) || (members.len() > 1 && members.contains(&got))))
}

/// One side names the artist in Latin letters and the other doesn't.
fn other_script(hit: &YtTrack, t: &spotify::SpotifyTrack) -> bool {
    let latin = |s: &str| s.chars().any(|c| c.is_ascii_alphabetic());
    latin(&t.artist_line()) != latin(&hit.artist_line())
}

/// How many seconds apart the two lengths are, when both are known.
fn gap(hit: &YtTrack, t: &spotify::SpotifyTrack) -> Option<u32> {
    Some(hit.duration?.abs_diff(t.duration?))
}

/// A different recording (a live take, an extended mix), not just another master.
fn too_long_or_short(hit: &YtTrack, t: &spotify::SpotifyTrack) -> bool {
    gap(hit, t).is_some_and(|g| g > 30.max(t.duration.unwrap_or(0) / 5))
}

/// Lowercase alphanumerics, with "(feat. ...)" / " - Remastered" style suffixes cut off.
/// A title that starts with brackets keeps them.
fn base_title(s: &str) -> String {
    let s = s.trim();
    let from = if s.starts_with(['(', '[']) {
        s.find([')', ']']).map_or(s.len(), |i| i + 1)
    } else {
        0
    };
    let rest = &s[from..];
    let cut = rest
        .find(['(', '['])
        .into_iter()
        .chain(rest.find(" - "))
        .min()
        .map_or(s.len(), |i| from + i);
    norm(&s[..cut])
}

/// Lowercase letters and digits, with accents dropped and full-width forms made plain.
fn norm(s: &str) -> String {
    use unicode_normalization::UnicodeNormalization;
    s.replace('&', "and")
        .nfkd()
        .filter(|c| !('\u{300}'..='\u{36f}').contains(c) && c.is_alphanumeric())
        .flat_map(char::to_lowercase)
        .collect()
}

/// Versions that aren't the original recording unless the Spotify title says so.
const VARIANTS: &[&str] = &[
    "remix",
    "edit",
    "mix",
    "live",
    "karaoke",
    "instrumental",
    "cover",
    "sped up",
    "slowed",
    "acoustic",
    "version",
    "made famous",
    "originally performed",
    "in the style of",
    "tribute",
    "tv size",
];

fn score(hit: &YtTrack, t: &spotify::SpotifyTrack) -> i32 {
    let title = title_score(hit, t);
    let mut score = title;
    for (i, artist) in t.artists.iter().enumerate() {
        if same_artist(hit, artist) {
            score += if i == 0 { 3 } else { 1 };
        }
    }
    // The length only says something about a song with the title.
    score += match gap(hit, t) {
        Some(0..=3) if title > 0 => 3,
        Some(4..=10) if title > 0 => 1,
        _ if too_long_or_short(hit, t) => -3,
        _ => 0,
    };
    // A remix on Spotify should find that remix, and an original shouldn't find one.
    let (spotify, youtube) = (t.name.to_lowercase(), hit.title.to_lowercase());
    for v in VARIANTS {
        score += match (youtube.contains(v), spotify.contains(v)) {
            (true, false) => -1,
            (true, true) => 1,
            _ => 0,
        };
    }
    score
}

impl Transfer {
    fn cookie(&self) -> Option<String> {
        std::fs::read(cookie_path(&self.data_dir))
            .ok()
            .and_then(|b| String::from_utf8(b).ok())
    }

    /// Sign the Spotify side in or out; `None` signs out.
    pub fn set_cookie(self: &Arc<Self>, sp_dc: Option<String>) {
        match sp_dc {
            Some(c) => {
                if let Err(e) = std::fs::write(cookie_path(&self.data_dir), c.as_bytes()) {
                    *self.account.lock().unwrap() =
                        AccountState::Failed(format!("couldn't save the sign-in: {e}"));
                    return;
                }
                self.spotify_signed_in();
                self.load_account();
            }
            None => {
                self.account_gen.fetch_add(1, Ordering::Relaxed);
                let _ = std::fs::remove_file(cookie_path(&self.data_dir));
                *self.account.lock().unwrap() = AccountState::SignedOut;
            }
        }
    }

    fn spotify_signed_in(&self) {
        self.account_gen.fetch_add(1, Ordering::Relaxed);
        *self.account.lock().unwrap() = AccountState::Loading;
    }

    /// Read the signed-in Spotify account and its playlists.
    pub fn load_account(self: &Arc<Self>) {
        let Some(cookie) = self.cookie() else {
            *self.account.lock().unwrap() = AccountState::SignedOut;
            return;
        };
        *self.account.lock().unwrap() = AccountState::Loading;
        let generation = self.account_gen.fetch_add(1, Ordering::Relaxed) + 1;
        let this = self.clone();
        std::thread::spawn(move || {
            let res = spotify::Client::connect(Some(&cookie), &this.data_dir).and_then(|c| c.account());
            let mut account = this.account.lock().unwrap();
            if this.account_gen.load(Ordering::Relaxed) != generation {
                return; // signed out or in again meanwhile
            }
            *account = match res {
                Ok(a) => AccountState::SignedIn {
                    name: a.name,
                    library: a.library,
                },
                Err(spotify::Error::SignedOut) => {
                    let _ = std::fs::remove_file(cookie_path(&this.data_dir));
                    AccountState::Failed("the Spotify sign-in has expired".into())
                }
                Err(e) => AccountState::Failed(e.to_string()),
            };
            drop(account);
            this.wake();
        });
    }

    /// Read the account the first time something shows it.
    pub fn ensure_account(self: &Arc<Self>) {
        if matches!(*self.account.lock().unwrap(), AccountState::Unknown) {
            self.load_account();
        }
    }

    /// Look up a pasted playlist link (once per link), so the page can show what it is.
    pub fn look_up(self: &Arc<Self>, link: &str) {
        let link = link.trim().to_owned();
        {
            let mut slot = self.lookup.lock().unwrap();
            if slot.as_ref().is_some_and(|(l, _)| *l == link) {
                return;
            }
            let source = match Source::parse(&link) {
                Ok(s) => s,
                Err(e) => {
                    *slot = (!link.is_empty()).then(|| (link, Some(Err(e.to_string()))));
                    return;
                }
            };
            if source == Source::Liked {
                let entry = spotify::LibraryEntry {
                    source,
                    name: "Liked Songs".into(),
                    owner: String::new(),
                    count: None,
                    art: None,
                };
                *slot = Some((link, Some(Ok(entry))));
                return;
            }
            *slot = Some((link.clone(), None));
        }
        let this = self.clone();
        std::thread::spawn(move || {
            let res = (|| -> Result<spotify::LibraryEntry> {
                let Source::Playlist(id) = Source::parse(&link)? else {
                    return Err(Error::Other("not a playlist link".into()));
                };
                let client = spotify::Client::connect(this.cookie().as_deref(), &this.data_dir)?;
                Ok(client.playlist_info(&id)?)
            })();
            let res = res.map_err(|e| e.to_string());
            let mut slot = this.lookup.lock().unwrap();
            if slot.as_ref().is_some_and(|(l, _)| *l == link) {
                *slot = Some((link, Some(res)));
            }
            drop(slot);
            this.wake();
        });
    }

    /// The saved Spotify sign-in, if there is one.
    pub fn signed_in(&self) -> bool {
        self.cookie().is_some()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::Link;

    fn hit(title: &str, artists: &str) -> YtTrack {
        YtTrack {
            id: title.into(),
            title: title.into(),
            artists: vec![Link {
                name: artists.into(),
                id: None,
            }],
            ..Default::default()
        }
    }

    fn track(name: &str, artists: &[&str]) -> spotify::SpotifyTrack {
        spotify::SpotifyTrack {
            name: name.into(),
            artists: artists.iter().map(|a| a.to_string()).collect(),
            local: false,
            art: None,
            duration: None,
            uri: None,
        }
    }

    #[test]
    fn ranking() {
        let pick = |t: &spotify::SpotifyTrack, hits: Vec<YtTrack>| best(&hits, t).unwrap().0.id;
        // Another song by the same artist on top.
        let t = track("One Dance", &["Drake", "Wizkid", "Kyla"]);
        assert_eq!(
            pick(
                &t,
                vec![
                    hit("Passionfruit", "Drake"),
                    hit("One Dance", "Drake, Wizkid & Kyla")
                ]
            ),
            "One Dance"
        );
        // A cover or edit by someone else.
        let t = track("No Lie", &["Sean Paul", "Dua Lipa"]);
        assert_eq!(
            pick(
                &t,
                vec![
                    hit("No Lie (Relax Edit)", "Release"),
                    hit("No Lie", "Sean Paul & Dua Lipa")
                ]
            ),
            "No Lie"
        );
        // Ties go to YouTube's own order.
        let t = track("Numb", &["Linkin Park"]);
        let (a, mut b) = (hit("Numb", "Linkin Park"), hit("Numb", "Linkin Park"));
        b.id = "second".into();
        assert_eq!(pick(&t, vec![a, b]), "Numb");
        // Only a different song by the same artist: picked, but flagged for review.
        let t = track("Chimp", &["Juice WRLD"]);
        assert!(!best(&[hit("Lucid Dreams", "Juice WRLD")], &t).unwrap().1);
        assert!(best(&[hit("Chimp", "Juice WRLD")], &t).unwrap().1);
    }

    #[test]
    fn titles() {
        assert_eq!(base_title("Grenade (feat. Bruno Mars)"), "grenade");
        assert_eq!(base_title("Grenade [Remastered]"), "grenade");
        assert_eq!(base_title("Grenade - 2011 Remaster"), "grenade");
        assert_eq!(base_title("Respect (Mono)"), "respect");
        assert!(
            best(
                &[hit("I Left My Heart in San Francisco", "Tony Bennett")],
                &track("(I Left My Heart) In San Francisco", &["Tony Bennett"])
            )
            .unwrap()
            .1
        );
        assert!(
            best(
                &[hit("Wonderful World", "Sam Cooke")],
                &track("(What A) Wonderful World", &["Sam Cooke"])
            )
            .unwrap()
            .1
        );
        assert!(
            best(
                &[hit("Who's Lovin' You", "Jackson 5")],
                &track("Who's Lovin' You", &["The Jackson 5"])
            )
            .unwrap()
            .1
        );
        assert!(
            best(
                &[hit("The Tracks of My Tears", "The Miracles")],
                &track(
                    "The Tracks Of My Tears",
                    &["Smokey Robinson & The Miracles"]
                )
            )
            .unwrap()
            .1
        );
        assert!(
            best(
                &[hit("A Natural Woman", "Aretha Frankiln")],
                &track("A Natural Woman", &["Aretha Franklin"])
            )
            .unwrap()
            .1
        );
        // Someone else whose name is in the group's isn't the group.
        assert!(
            !best(
                &[hit("Black Magic Woman", "Madeaux")],
                &track("Black Magic Woman", &["Santana"])
            )
            .unwrap()
            .1
        );
        assert!(
            !best(
                &[hit("Found a Way", "Drake")],
                &track("Found a Way", &["Drake Bell"])
            )
            .unwrap()
            .1
        );
    }

    #[test]
    fn near_titles() {
        assert!(similar("masquenada", "maisquenada"));
        assert!(!similar("loveme", "loveyou"));
        assert!(!similar("numb", "numa"));
    }

    #[test]
    fn plain_queries() {
        assert_eq!(
            queries(&track(
                "GO (feat. Juice WRLD)",
                &["The Kid LAROI", "Juice WRLD"]
            ))[0],
            "GO The Kid LAROI"
        );
        assert_eq!(
            queries(&track(
                "Drunk And Nasty (feat. Sharc)",
                &["Pi'erre Bourne", "Sharc"]
            ))[0],
            "Drunk And Nasty Pi'erre Bourne"
        );
        assert_eq!(
            queries(&track("Numb", &["Linkin Park"])),
            vec!["Numb Linkin Park"]
        );
        assert_eq!(plain_title("Wonderwall - Remastered"), "Wonderwall");
        assert_eq!(
            plain_title("(What's the Story) Morning Glory?"),
            "(What's the Story) Morning Glory?"
        );
    }

    #[test]
    fn likes_playlists() {
        for name in ["Liked Songs", "likes", " Likes ", "LIKED SONGS"] {
            assert!(is_likes(name), "{name}");
        }
        for name in ["Liked Songs 2", "Vibe", "My likes mix", "Liked Music"] {
            assert!(!is_likes(name), "{name}");
        }
    }

    #[test]
    fn progress_file_resumes_from_saved_state() {
        let dir = std::env::temp_dir().join(format!(
            "vyn-transfer-resume-{}",
            uuid::Uuid::new_v4().simple()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        let api = Arc::new(Api::new(&dir));
        let transfer = Transfer::new(&dir, api, Arc::new(|| {}));

        let source = Source::Playlist("37i9dQZF1DXcBWIGoYBM5M".into());
        let saved = Saved {
            version: SAVED_VERSION,
            key: source.key().to_owned(),
            name: "Today's Top Hits".into(),
            dest: Dest::Playlist("Today's Top Hits".into()),
            tracks: vec![track("Song A", &["Artist A"]), track("Song B", &["Artist B"])],
            not_songs: 0,
            results: vec![Search::Found(hit("Song A", "Artist A")), Search::Pending],
            created: vec![],
            added: 0,
            liked: 0,
            reviewed: false,
            sync: true,
        };
        std::fs::create_dir_all(transfer.dir()).unwrap();
        std::fs::write(transfer.path(&source), serde_json::to_vec(&saved).unwrap()).unwrap();

        let resumable = transfer
            .find_resumable()
            .expect("saved progress should be detected as resumable");
        assert_eq!(resumable.name, "Today's Top Hits");
        assert_eq!(resumable.searched, 1);
        assert_eq!(resumable.total, 2);

        transfer.forget(&source);
        assert!(transfer.find_resumable().is_none());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn sync_records_persist_and_toggle() {
        let dir = std::env::temp_dir().join(format!(
            "vyn-transfer-sync-{}",
            uuid::Uuid::new_v4().simple()
        ));
        std::fs::create_dir_all(&dir).unwrap();

        let rec = SpotifySyncRecord {
            source_id: "37i9dQZF1DXcBWIGoYBM5M".into(),
            source_kind: "playlist".into(),
            dest_name: "Today's Top Hits".into(),
            enabled: true,
        };
        set_sync_record(&dir, rec.clone()).unwrap();
        let loaded = load_sync_records(&dir);
        assert_eq!(loaded.len(), 1);
        assert_eq!(loaded[0], rec);

        set_sync_record(
            &dir,
            SpotifySyncRecord {
                enabled: false,
                ..rec
            },
        )
        .unwrap();
        let updated = load_sync_records(&dir);
        assert_eq!(updated.len(), 1);
        assert!(!updated[0].enabled);

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn sync_diff_returns_only_newly_added_spotify_tracks() {
        let mut t1 = track("Song One", &["Artist A"]);
        t1.uri = Some("spotify:track:1".into());
        let mut t2 = track("Song Two", &["Artist B"]);
        t2.uri = Some("spotify:track:2".into());
        let mut t3 = track("Song Three", &["Artist C"]);
        t3.uri = Some("spotify:track:3".into());

        let existing_yt: HashSet<String> = ["yt_1".to_owned()].into_iter().collect();
        let mut known_map = std::collections::HashMap::new();
        known_map.insert("spotify:track:1".to_owned(), "yt_1".to_owned());
        known_map.insert("spotify:track:2".to_owned(), "yt_removed".to_owned());

        // t1 is already on YTM (`yt_1`), t2 was removed from YTM (not in existing_yt),
        // t3 is brand new -> sync diff returns [t2, t3] without duplicating t1.
        let diff = compute_sync_diff(&[t1, t2.clone(), t3.clone(), t3.clone()], &existing_yt, &known_map);
        assert_eq!(diff.len(), 2);
        assert_eq!(diff[0].name, "Song Two");
        assert_eq!(diff[1].name, "Song Three");
    }
}

/// Computes the ordered list of Spotify tracks that need to be added to keep a
/// previously transferred YouTube Music playlist in sync with its Spotify source.
pub fn compute_sync_diff(
    spotify_tracks: &[spotify::SpotifyTrack],
    existing_yt_ids: &HashSet<String>,
    known_uri_to_yt_id: &std::collections::HashMap<String, String>,
) -> Vec<spotify::SpotifyTrack> {
    let mut seen_keys = HashSet::new();
    let mut missing = Vec::new();
    for track in spotify_tracks {
        let dedup_key = track.uri.clone().unwrap_or_else(|| {
            format!(
                "{}|{}",
                track.name.to_lowercase(),
                track.artists.join(",").to_lowercase()
            )
        });
        if !seen_keys.insert(dedup_key.clone()) {
            continue;
        }
        if let Some(yt_id) = known_uri_to_yt_id.get(&dedup_key)
            && existing_yt_ids.contains(yt_id)
        {
            continue;
        }
        missing.push(track.clone());
    }
    missing
}

/// File storing playlists opted into continuous Spotify → YouTube Music sync.
const SYNC_RECORDS_FILE: &str = "spotify_sync.json";

/// Persisted sync-mode preference for a transferred Spotify source.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SpotifySyncRecord {
    pub source_id: String,
    pub source_kind: String,
    pub dest_name: String,
    pub enabled: bool,
}

pub fn load_sync_records(data_dir: &Path) -> Vec<SpotifySyncRecord> {
    let path = data_dir.join(SYNC_RECORDS_FILE);
    std::fs::read(&path)
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default()
}

pub fn set_sync_record(data_dir: &Path, record: SpotifySyncRecord) -> std::io::Result<()> {
    let mut records = load_sync_records(data_dir);
    if let Some(existing) = records
        .iter_mut()
        .find(|r| r.source_id == record.source_id && r.source_kind == record.source_kind)
    {
        *existing = record;
    } else {
        records.push(record);
    }
    let bytes = serde_json::to_vec(&records)
        .map_err(|_| std::io::Error::new(std::io::ErrorKind::InvalidData, "encode sync records"))?;
    std::fs::write(data_dir.join(SYNC_RECORDS_FILE), bytes)
}
