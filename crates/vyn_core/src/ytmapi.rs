//! YouTube Music's InnerTube API as music.youtube.com calls it (the `WEB_REMIX`
//! client), ported from the desktop `src/ytmapi.rs` + the parsing subset of
//! `src/ytm.rs` for the Spotify transfer: request context, signed-in or
//! anonymous headers, visitor data and the current client version, plus the
//! search / playlist / like / playlist-edit calls the transfer engine needs.
//!
//! Differences from the desktop original: synchronous `ureq` instead of
//! reqwest+tokio, the persisted cookie header from [`crate::account`] instead
//! of a full session (no cookie rotation), hardcoded `hl`/`gl`, and a typed
//! [`Error`] instead of `anyhow`.

use std::path::{Path, PathBuf};
use std::sync::{Mutex, RwLock};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering::Relaxed};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde_json::{Value, json};

use crate::account::{self, AccountSession};
use crate::model::{Link, Thumb, Track};

const ORIGIN: &str = "https://music.youtube.com";
/// Used until the live version is read from music.youtube.com.
const FALLBACK_VERSION: &str = "1.20261006.10.00";
/// How long a scraped client version (and visitor ID) is trusted before re-reading it.
const REFRESH_SECS: u64 = 24 * 3600;
/// Accepts YouTube's cookie consent, so anonymous requests get content, not a consent page.
const CONSENT: &str = "SOCS=CAISAiAD";
/// Same browser the desktop app sends.
const UA: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36";
/// Language and country titles and names come in, hardcoded for the transfer.
const HL: &str = "en";
const GL: &str = "US";

fn unix_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

fn unix_secs() -> u64 {
    unix_ms() / 1000
}

/// Client version and visitor ID read from music.youtube.com, cached on disk.
#[derive(Default, Clone, serde::Serialize, serde::Deserialize)]
struct Web {
    version: String,
    visitor_data: String,
    /// Unix seconds when read.
    at: u64,
}

/// Privacy-safe, typed errors: never contain cookie values or file paths.
#[derive(Debug)]
pub enum Error {
    /// YouTube answered with this status and (maybe) a message.
    Http { status: u16, message: String },
    /// The request never got an answer (offline, timeout, TLS).
    Transport(String),
    /// A signed-in call was asked for with no account signed in.
    NoAccount,
    /// A signed-in request came back answered as signed out.
    SignedOut,
    /// YouTube answered for a playlist with a bare page, no contents at all.
    EmptyPlaylist,
    /// A change was answered without `SUCCEEDED`.
    Rejected,
    /// `playlist/create` answered without a playlist id.
    NoPlaylistId,
    /// The cookie header could not be turned into a session.
    Cookie(account::AccountError),
    Other(String),
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Http { status, message } if message.is_empty() => {
                write!(f, "YouTube Music answered HTTP {status}")
            }
            Self::Http { status, message } => {
                write!(f, "YouTube Music answered HTTP {status}: {message}")
            }
            Self::Transport(e) => write!(f, "couldn't reach YouTube Music: {e}"),
            Self::NoAccount => write!(f, "sign in first"),
            Self::SignedOut => write!(f, "Your YouTube sign-in has expired"),
            Self::EmptyPlaylist => write!(f, "YouTube Music returned an empty playlist"),
            Self::Rejected => write!(f, "YouTube Music rejected the change"),
            Self::NoPlaylistId => write!(f, "YouTube Music did not return a playlist"),
            Self::Cookie(e) => write!(f, "{e}"),
            Self::Other(m) => write!(f, "{m}"),
        }
    }
}

impl std::error::Error for Error {}

impl From<account::AccountError> for Error {
    fn from(e: account::AccountError) -> Self {
        Self::Cookie(e)
    }
}

pub type Result<T> = std::result::Result<T, Error>;

/// The cached client version and visitor ID, and the signed-in account's
/// cookie header, both kept for the life of the process and the data dir.
pub struct Api {
    data_dir: PathBuf,
    account: RwLock<Option<AccountSession>>,
    web: Mutex<Option<Web>>,
    /// A signed-in request was answered as signed out (see [`Api::take_signed_out`]).
    signed_out: AtomicBool,
    /// Which sign-in requests go as: changes with each sign-in and sign-out, so
    /// an answer asked for before one can be told apart.
    epoch: AtomicU64,
}

impl Api {
    pub fn new(data_dir: &Path) -> Self {
        let web = std::fs::read(data_dir.join("ytmapi.json"))
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok());
        Self {
            data_dir: data_dir.to_path_buf(),
            account: RwLock::new(account::load(data_dir).ok().flatten()),
            web: Mutex::new(web),
            signed_out: AtomicBool::new(false),
            epoch: AtomicU64::new(0),
        }
    }

    pub fn account(&self) -> Option<AccountSession> {
        self.account.read().unwrap_or_else(|e| e.into_inner()).clone()
    }

    /// Which sign-in and requests go as: changes with each sign-in and
    /// sign-out, so an answer asked for before one can be told apart.
    pub fn epoch(&self) -> u64 {
        self.epoch.load(Relaxed)
    }

    /// Sign in from a pasted or harvested `Cookie` header: validate, persist
    /// and use it.
    pub fn sign_in(&self, header: &str) -> Result<AccountSession> {
        let session = account::session_from_cookie(header)?;
        account::save(&self.data_dir, &session)?;
        *self.account.write().unwrap_or_else(|e| e.into_inner()) = Some(session.clone());
        self.signed_out.store(false, Relaxed);
        self.epoch.fetch_add(1, Relaxed);
        Ok(session)
    }

    /// Sign out: forget the session, saved copy included.
    pub fn sign_out(&self) {
        let _ = account::clear(&self.data_dir);
        *self.account.write().unwrap_or_else(|e| e.into_inner()) = None;
        self.signed_out.store(false, Relaxed);
        self.epoch.fetch_add(1, Relaxed);
    }

    /// Whether a signed-in request came back signed out since the last call:
    /// Google may have revoked the session.
    pub fn take_signed_out(&self) -> bool {
        self.signed_out.swap(false, Relaxed)
    }

    /// The cached client version and visitor ID, read from music.youtube.com
    /// when missing or a day old.
    fn web(&self, fresh: bool) -> Web {
        let mut slot = self.web.lock().unwrap_or_else(|e| e.into_inner());
        let now = unix_secs();
        let stale = slot.as_ref().is_none_or(|w| {
            fresh || now.saturating_sub(w.at) > REFRESH_SECS || w.visitor_data.is_empty()
        });
        if stale {
            match self.read_web() {
                Ok(w) => {
                    let _ = std::fs::write(
                        self.data_dir.join("ytmapi.json"),
                        serde_json::to_vec(&w).unwrap_or_default(),
                    );
                    *slot = Some(w);
                }
                Err(e) => log_warn(&format!("couldn't read music.youtube.com: {e}")),
            }
        }
        slot.clone()
            .unwrap_or_else(|| Web {
                version: FALLBACK_VERSION.into(),
                ..Default::default()
            })
    }

    fn read_web(&self) -> Result<Web> {
        let agent: ureq::Agent = ureq::Agent::config_builder()
            .timeout_global(Some(Duration::from_secs(20)))
            .build()
            .into();
        let resp = agent
            .get(ORIGIN)
            .header("User-Agent", UA)
            .header("Cookie", CONSENT)
            .call()
            .map_err(transport)?;
        // The visitor ID also arrives as a cookie; the page's ytcfg has it too.
        let cookie = resp
            .headers()
            .get("set-cookie")
            .and_then(|c| c.to_str().ok())
            .and_then(|c| c.strip_prefix("__Secure-YEC="))
            .and_then(|c| c.split(';').next())
            .filter(|v| !v.is_empty())
            .map(str::to_owned);
        let html = resp.into_body().read_to_string().map_err(transport)?;
        let visitor_data = cookie
            .or_else(|| between(&html, "\"VISITOR_DATA\":\"", "\"").map(str::to_owned))
            .ok_or_else(|| Error::Other("no visitor data on the page".into()))?;
        let version = between(&html, "\"INNERTUBE_CLIENT_VERSION\":\"", "\"")
            .or_else(|| between(&html, "\"INNERTUBE_CONTEXT_CLIENT_VERSION\":\"", "\""))
            .unwrap_or(FALLBACK_VERSION)
            .to_owned();
        Ok(Web {
            version,
            visitor_data,
            at: unix_secs(),
        })
    }
}

fn transport(e: ureq::Error) -> Error {
    Error::Transport(e.to_string())
}

fn log_warn(msg: &str) {
    eprintln!("[vyn_core] {msg}");
}

/// The text between `start` and the next `end`.
pub fn between<'a>(s: &'a str, start: &str, end: &str) -> Option<&'a str> {
    let i = s.find(start)? + start.len();
    let j = s[i..].find(end)?;
    Some(&s[i..i + j])
}

/// The playlist page a search or browse answered: the tracks, the token for
/// the next page, and how many the page says there are.
#[derive(Clone, Debug, Default)]
pub struct SearchPage {
    pub tracks: Vec<Track>,
    pub token: Option<String>,
    pub count: Option<u64>,
}

/// A playlist as the transfer needs it: the desktop `Collection` minus the
/// fields nothing here reads (album credit videos, sorts, description).
#[derive(Clone, Debug, Default)]
pub struct Playlist {
    pub id: String,
    pub title: String,
    pub subtitle: String,
    pub artists: Vec<Link>,
    pub thumbs: Vec<Thumb>,
    pub tracks: Vec<Track>,
    /// One per track: the id that un-likes it when it was liked before.
    pub set_ids: Vec<Option<String>>,
    pub count: Option<u64>,
    pub owned: bool,
}

/// What a signed-in search should return: songs only, or everything.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Filter {
    /// Everything YouTube can play for the query, songs first.
    All,
    /// Only items that are songs.
    Songs,
    /// Only albums and EPs.
    Albums,
    /// Only artists.
    Artists,
    /// Only playlists.
    Playlists,
}

impl Filter {
    /// The `filters` protobuf InnerTube takes, base64-encoded.
    pub fn params(self) -> &'static str {
        match self {
            Self::All => "",
            Self::Songs => "EgWKAQIIAWoQEAMQBBAJEAoQBRAREBAQFQ%3D%3D",
            Self::Albums => "EgWKAQIYAWoQEAMQBBAJEAoQBRAREBAQFQ%3D%3D",
            Self::Artists => "EgWKAQIgAWoQEAMQBBAJEAoQBRAREBAQFQ%3D%3D",
            Self::Playlists => "EgeKAQQoADgBahIQAxAEEAkQDhAKEAUQERAQEBU%3D",
        }
    }

    fn field(self) -> &'static str {
        match self {
            Self::All => "",
            Self::Songs => "song",
            Self::Albums => "album",
            Self::Artists => "artist",
            Self::Playlists => "playlist",
        }
    }
}

/// Whether a status is one the same request can be retried on, signed out or not.
fn retryable(e: &Error, signed_in: bool) -> bool {
    match e {
        Error::Transport(_) => true,
        Error::Http { status, message } => {
            if signed_in {
                // Throttled (a 403 without "permission" is the throttle) and the
                // gateway's own 5xx; everything else is the request's own fault.
                (*status == 403 && !message.contains("permission")) || (502..=504).contains(status)
            } else {
                // Anonymous: YouTube answers a bad request with 400/403/429 too.
                (400..=403).contains(status) || *status == 429 || *status >= 500
            }
        }
        _ => false,
    }
}

fn retry_wait(signed_in: bool, attempt: usize) -> Duration {
    let waits = if signed_in {
        [700u64, 2000, 4000]
    } else {
        [500u64, 1500, 3000]
    };
    let base = waits[attempt.min(waits.len() - 1)];
    Duration::from_millis(base + unix_ms() % 300)
}

/// Whether a signed-in response says the account is no longer signed in.
pub fn logged_out(v: &Value) -> bool {
    v["response"]["context"]
        .get("visitorData")
        .and_then(Value::as_str)
        .is_some_and(|_vd| {
            v["onResponseReceivedActions"][0]["reloadContinuationItemsCommand"]["continuationItems"]
                [0]["itemSectionRenderer"]["contents"][0]["messageRenderer"]
                .get("text")
                .and_then(Value::as_str)
                .is_some_and(|t| t.contains("Sign in to confirm it's you"))
        })
}

impl Api {
    /// A call to `youtubei/v1/{endpoint}` as the signed-in account, or as an
    /// anonymous visitor when there is none.
    pub fn call(&self, endpoint: &str, body: Value, signed_in: bool) -> Result<Value> {
        let web = self.web(false);
        let mut payload = body;
        let context = payload
            .as_object_mut()
            .expect("call body is an object")
            .entry("context")
            .or_insert_with(|| {
                json!({
                    "client": {
                        "clientName": "WEB_REMIX",
                        "clientVersion": web.version,
                        "hl": HL,
                        "gl": GL,
                        "userAgent": UA,
                        "platform": "DESKTOP",
                    },
                })
            });
        context["client"]["visitorData"] = json!(web.visitor_data);
        let mut attempt = 0;
        loop {
            match self.call_once(endpoint, &payload, signed_in) {
                Ok(v) => return Ok(v),
                Err(e) if retryable(&e, signed_in) && attempt < 3 => {
                    log_warn(&format!("{endpoint} attempt {attempt} failed: {e}, retrying"));
                    std::thread::sleep(retry_wait(signed_in, attempt));
                    attempt += 1;
                }
                Err(e) => return Err(e),
            }
        }
    }

    fn call_once(&self, endpoint: &str, payload: &Value, signed_in: bool) -> Result<Value> {
        let account = self.account();
        if signed_in && account.is_none() {
            return Err(Error::NoAccount);
        }
        let web = self.web(false);
        let agent: ureq::Agent = ureq::Agent::config_builder()
            .timeout_global(Some(Duration::from_secs(20)))
            .build()
            .into();
        let mut req = agent
            .post(&format!("{ORIGIN}/youtubei/v1/{endpoint}?prettyPrint=false"))
            .header("User-Agent", UA)
            .header("Origin", ORIGIN)
            .header("X-Origin", ORIGIN)
            .header("Referer", &format!("{ORIGIN}/"))
            .header("X-YouTube-Client-Name", "67")
            .header("X-YouTube-Client-Version", &web.version);
        if !web.visitor_data.is_empty() {
            req = req.header("X-Goog-Visitor-Id", &web.visitor_data);
        }
        match &account {
            Some(a) => req = req.header("Cookie", &a.cookie_header),
            None => req = req.header("Cookie", CONSENT),
        }
        let resp = req.send_json(&payload).map_err(transport)?;
        let status = resp.status().as_u16();
        let body = resp.into_body().read_to_string().map_err(transport)?;
        if !(200..300).contains(&status) {
            let message = serde_json::from_str::<Value>(&body)
                .ok()
                .and_then(|v| v["error"]["message"].as_str().map(str::to_owned))
                .unwrap_or_default();
            return Err(Error::Http { status, message });
        }
        let v: Value = serde_json::from_str(&body).map_err(|e| Error::Other(e.to_string()))?;
        if signed_in && logged_out(&v) {
            self.signed_out.store(true, Relaxed);
            return Err(Error::SignedOut);
        }
        Ok(v)
    }

    /// A call that needs the account: fails with [`Error::NoAccount`] when
    /// there is none, and flags [`Api::take_signed_out`] when Google answers
    /// as signed out.
    pub fn call_signed_in(&self, endpoint: &str, body: Value) -> Result<Value> {
        let mut attempt = 0;
        loop {
            match self.call_once(endpoint, &body, true) {
                Ok(v) => return Ok(v),
                Err(e) if retryable(&e, true) && attempt < 3 => {
                    std::thread::sleep(retry_wait(true, attempt));
                    attempt += 1;
                }
                Err(e) => return Err(e),
            }
        }
    }

    /// A change that must come back `SUCCEEDED`, or [`Error::Rejected`].
    pub fn write(&self, endpoint: &str, body: Value) -> Result<Value> {
        let v = self.call_signed_in(endpoint, body)?;
        if v["status"] != "SUCCEEDED" {
            return Err(Error::Rejected);
        }
        Ok(v)
    }
}

/// The library's liked songs, the playlist the transfer likes into and reads
/// back from.
pub const LIBRARY_SONGS: &str = "FEmusic_liked_videos";

/// The first page of a playlist: its tracks, the token for the next page, and
/// how many the header says there are.
pub fn playlist_start(
    api: &Api,
    id: &str,
    signed_in: bool,
    limit: usize,
) -> Result<(Playlist, Option<String>, usize)> {
    let browse_id = if id.starts_with("FEmusic") {
        id.to_owned()
    } else {
        format!("VL{id}")
    };
    let v = api.call("browse", json!({ "browseId": browse_id }), signed_in)?;
    let two = &v["contents"]["twoColumnBrowseResultsRenderer"];
    let header = header(two).ok_or(Error::EmptyPlaylist)?;
    // The tracks live in the page's secondary column, in a playlist shelf.
    let shelf = &two["secondaryContents"]["sectionListRenderer"]["contents"][0];
    let shelf = if shelf["musicPlaylistShelfRenderer"].is_null() {
        &shelf["musicShelfRenderer"]
    } else {
        &shelf["musicPlaylistShelfRenderer"]
    };
    let items = shelf["contents"].as_array().cloned().unwrap_or_default();
    let (page, token, count) = parse_playlist(&header, &items)?;
    let total = count.unwrap_or(page.tracks.len() as u64) as usize;
    let take = total.min(limit).max(1);
    let tracks = page.tracks.len().min(take);
    Ok((
        Playlist {
            id: id.to_owned(),
            title: page.title,
            subtitle: page.subtitle,
            artists: page.artists,
            thumbs: page.thumbs,
            tracks: page.tracks[..tracks].to_vec(),
            set_ids: page.set_ids[..tracks].to_vec(),
            count,
            owned: page.owned,
        },
        token,
        tracks,
    ))
}

/// The next page of a playlist, from the token [`playlist_start`] returned.
pub fn playlist_more(
    api: &Api,
    token: &str,
    signed_in: bool,
) -> Result<(Vec<Track>, Vec<Option<String>>, Option<String>)> {
    let v = api.call("browse", json!({ "continuation": token }), signed_in)?;
    let contents = v["onResponseReceivedActions"][0]
        ["reloadContinuationItemsCommand"]["continuationItems"]
        .as_array()
        .cloned()
        .unwrap_or_default();
    let tracks: Vec<Track> = contents.iter().filter_map(list_item).collect();
    let set_ids: Vec<Option<String>> = contents.iter().map(|c| item_token(c)).collect();
    let token = contents
        .iter()
        .find_map(|c| continuation(c))
        .map(str::to_owned);
    Ok((tracks, set_ids, token))
}

/// A whole playlist, up to `limit` tracks.
pub fn playlist(api: &Api, id: &str, signed_in: bool, limit: usize) -> Result<Playlist> {
    let (mut page, mut token, mut got) = playlist_start(api, id, signed_in, limit)?;
    while got < limit && token.is_some() {
        let (tracks, set_ids, next) = playlist_more(api, token.as_deref().unwrap(), signed_in)?;
        page.tracks.extend(tracks);
        page.set_ids.extend(set_ids);
        token = next;
        got = page.tracks.len();
    }
    Ok(page)
}
/// The page a search answered: tracks, the token for the next page, and the
/// count the header says.
fn search_page(v: &Value) -> SearchPage {
    let contents = v["contents"]["tabbedSearchResultsRenderer"]["tabs"][0]
        ["tabRenderer"]["content"]["sectionListRenderer"]["contents"]
        .as_array()
        .cloned()
        .unwrap_or_default();
    // A filtered search puts its rows in one shelf; an anonymous search spreads
    // them over one `itemSectionRenderer` per row instead.
    let shelf = contents
        .iter()
        .find(|c| c["musicShelfRenderer"].is_object())
        .and_then(|c| c["musicShelfRenderer"].as_object());
    let items = match shelf {
        Some(s) => s
            .get("contents")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default(),
        None => contents
            .iter()
            .filter_map(|c| c["itemSectionRenderer"]["contents"].as_array())
            .flatten()
            .cloned()
            .collect(),
    };
    let tracks: Vec<Track> = items.iter().filter_map(list_item).collect();
    let token = items
        .iter()
        .find_map(|c| continuation(c))
        .map(str::to_owned);
    let count = shelf
        .and_then(|s| s.get("subtitle"))
        .and_then(|s| s.get("runs"))
        .and_then(Value::as_array)
        .and_then(|runs| {
            runs.iter()
                .find_map(|r| r["text"].as_str())
                .and_then(|t| t.split(' ').next())
                .and_then(|n| n.parse::<u64>().ok())
        });
    SearchPage {
        tracks,
        token,
        count,
    }
}

/// The first page of a search, signed in or not.
pub fn search_songs_page(api: &Api, query: &str, signed_in: bool) -> Result<SearchPage> {
    let v = api.call("search", json!({ "query": query }), signed_in)?;
    Ok(search_page(&v))
}

/// The next page of a search, from the token [`search_songs_page`] returned.
pub fn search_more(api: &Api, token: &str, signed_in: bool) -> Result<SearchPage> {
    let v = api.call("search", json!({ "continuation": token }), signed_in)?;
    Ok(search_page(&v))
}

/// The first `n` songs a search finds, signed in or not.
pub fn search_songs_in_english(
    api: &Api,
    query: &str,
    signed_in: bool,
    n: usize,
) -> Result<Vec<Track>> {
    let page = search_songs_page(api, query, signed_in)?;
    let mut tracks: Vec<Track> = page.tracks.into_iter().take(n).collect();
    let mut token = page.token;
    while tracks.len() < n && token.is_some() {
        let page = search_more(api, token.as_deref().unwrap(), signed_in)?;
        tracks.extend(page.tracks);
        token = page.token;
        tracks.truncate(n);
    }
    Ok(tracks)
}

/// The songs a signed-in search finds, filtered by [`Filter`].
pub fn search_tracks_signed_in(api: &Api, query: &str, filter: Filter) -> Result<Vec<Track>> {
    let v = api.call_signed_in(
        "search",
        json!({
            "query": query,
            "filters": filter.params(),
            "context": { "client": { "clientName": "WEB_REMIX", "clientVersion": FALLBACK_VERSION } },
        }),
    )?;
    let mut tracks: Vec<Track> = search_page(&v).tracks;
    if filter != Filter::All {
        let want = filter.field();
        tracks.retain(|t| {
            if want == "song" {
                !t.has_video()
            } else if want == "video" {
                t.has_video()
            } else {
                true
            }
        });
    }
    Ok(tracks)
}
/// Like or unlike a video: the library's liked-songs playlist follows.
pub fn set_like(api: &Api, video_id: &str, like: bool) -> Result<()> {
    let endpoint = if like { "like/like" } else { "like/removelike" };
    api.write(
        endpoint,
        json!({ "target": { "videoId": video_id } }),
    )?;
    Ok(())
}

/// A new playlist with `title` and `video_ids` already in it. Returns its id.
pub fn create_playlist_with(api: &Api, title: &str, video_ids: &[String]) -> Result<String> {
    let title = title.replace('<', "").replace('>', "");
    let v = api.write(
        "playlist/create",
        json!({ "playlistId": "", "title": title }),
    )?;
    let id = v["playlistId"].as_str().ok_or(Error::NoPlaylistId)?;
    if !video_ids.is_empty() {
        add_videos(api, id, video_ids, Duplicates::Add)?;
    }
    Ok(id.to_owned())
}

/// What to do when a video is already in the playlist.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Duplicates {
    /// Ask YouTube; it may answer that the playlist would get too big.
    Ask,
    /// Add the video again anyway.
    Add,
    /// Leave the existing one and add nothing.
    Skip,
}

/// Add videos to a playlist. Returns false when YouTube answered that the
/// playlist would get too big and nothing was added.
pub fn add_videos(
    api: &Api,
    playlist_id: &str,
    video_ids: &[String],
    duplicates: Duplicates,
) -> Result<bool> {
    let v = api.write(
        "browse/edit_playlist",
        json!({
            "playlistId": playlist_id,
            "actions": [
                {
                    "setPlaylistIdAction": { "playlistId": playlist_id }
                },
                {
                    "videosToAddAction": {
                        "videoIds": video_ids,
                    }
                },
                {
                    "onAddAction": {
                        "strategy": match duplicates {
                            Duplicates::Ask => "ADD_IF_NOT_IN_PLAYLIST",
                            Duplicates::Add => "ADD_FORCED",
                            Duplicates::Skip => "ADD_IF_NOT_IN_PLAYLIST",
                        }
                    }
                },
            ],
        }),
    )?;
    Ok(!asks_about_duplicates(&v))
}

/// Whether the answer asks whether to add the video anyway.
fn asks_about_duplicates(v: &Value) -> bool {
    v["actions"][0]["addListenerToPlaylistRenderer"]["items"][0]
        ["confirmDialogRenderer"]["dialogMessages"]
        .as_array()
        .is_some_and(|msgs| {
            msgs.iter()
                .any(|m| m["content"].as_str().is_some_and(|c| c.contains("already in the playlist")))
        })
}

/// The playlist header: title, subtitle, artists, thumbs, and whether it is
/// the user's own.
fn header(two: &Value) -> Option<Value> {
    let c = &two["tabs"][0]["tabRenderer"]["content"]["sectionListRenderer"]["contents"][0];
    for h in [
        &c["musicResponsiveHeaderRenderer"],
        &c["musicEditablePlaylistDetailHeaderRenderer"]["header"]["musicResponsiveHeaderRenderer"],
        &c["musicDetailHeaderRenderer"],
    ] {
        if h.is_object() {
            return Some(h.clone());
        }
    }
    None
}

/// The playlist's tracks and its continuation token, from the header and the
/// contents that follow it.
fn parse_playlist(header: &Value, contents: &[Value]) -> Result<(Playlist, Option<String>, Option<u64>)> {
    let title = header["title"]["runs"]
        .as_array()
        .and_then(|runs| runs.first())
        .and_then(|r| r["text"].as_str())
        .unwrap_or_default()
        .to_owned();
    let subtitle = header["subtitle"]["runs"]
        .as_array()
        .and_then(|runs| runs.first())
        .and_then(|r| r["text"].as_str())
        .unwrap_or_default()
        .to_owned();
    let artists: Vec<Link> = header["straplineTextOne"]["runs"]
        .as_array()
        .map(|runs| {
            runs.iter()
                .filter_map(|r| {
                    let name = r["text"].as_str()?;
                    let id = r["navigationEndpoint"]["watchEndpoint"]["videoId"]
                        .as_str()
                        .unwrap_or_default()
                        .to_owned();
                    Some(Link { id: Some(id), name: name.to_owned() })
                })
                .collect()
        })
        .unwrap_or_else(|| {
            // Newer pages name the owner in a facepile instead of a strapline.
            let face = &header["facepile"]["avatarStackViewModel"];
            face["text"]["content"]
                .as_str()
                .map(|name| vec![Link { id: None, name: name.to_owned() }])
                .unwrap_or_default()
        });
    let thumbs = thumbs(&header["thumbnail"]["musicThumbnailRenderer"]["thumbnail"]);
    let owned = header["ownerBadge"]["musicInlineBadgeRenderer"]["icon"]["iconType"]
        .as_str()
        .is_some_and(|t| t == "MUSIC_LIBRARY_BADGE");
    let count = song_count(&header["secondSubtitle"]);
    // Anonymous pages spread the rows over one `itemSectionRenderer` each;
    // signed-in pages list them directly after the header.
    let rows: Vec<Value> = contents
        .iter()
        .filter_map(|c| c["itemSectionRenderer"]["contents"].as_array())
        .flatten()
        .cloned()
        .collect();
    let rows: Vec<Value> = if rows.is_empty() {
        contents
            .iter()
            .skip_while(|c| c["musicDetailHeaderRenderer"].is_object())
            .cloned()
            .collect()
    } else {
        rows
    };
    let tracks: Vec<Track> = rows.iter().filter_map(list_item).collect();
    let set_ids: Vec<Option<String>> = rows.iter().map(|c| item_token(c)).collect();
    let token = rows.iter().find_map(|c| continuation(c)).map(str::to_owned);
    Ok((
        Playlist {
            id: String::new(),
            title,
            subtitle,
            artists,
            thumbs,
            tracks,
            set_ids,
            count,
            owned,
        },
        token,
        count,
    ))
}

/// How many songs a playlist header's second subtitle says it has: "[views •]
/// 39 songs [• duration]". In English by the word, in another language by
/// where it stands.
fn song_count(subtitle: &Value) -> Option<u64> {
    let runs = runs(subtitle);
    let parts: Vec<&str> = runs
        .iter()
        .filter_map(|r| r["text"].as_str())
        .filter(|t| t.trim() != "•")
        .collect();
    let part = parts
        .iter()
        .find(|t| {
            ["song", "track", "episode", "video"]
                .iter()
                .any(|w| t.contains(w))
        })
        .or(parts.get(if parts.len() == 3 { 1 } else { 0 }))?;
    leading_int(&part[part.find(|c: char| c.is_ascii_digit())?..])
}

/// The whole number `s` starts with, its digits grouped by commas, dots or
/// spaces as a language writes them ("1,046", "1.046", "1 046"); `None` when
/// it doesn't start with one.
fn leading_int(s: &str) -> Option<u64> {
    let mut digits = String::new();
    let mut chars = s.trim_start().chars().peekable();
    while let Some(c) = chars.next() {
        match c {
            '0'..='9' => digits.push(c),
            ',' | '.' | '\u{a0}' | '\u{202f}' => {
                if chars.peek().is_some_and(|c| c.is_ascii_digit()) {
                    continue;
                }
                break;
            }
            _ => break,
        }
    }
    digits.parse().ok()
}

/// The id that un-likes a video when it was liked before: the item's own
/// `playlistItemData.playlistSetVideoId`, or the `watchEndpoint`'s when the
/// item is a row in a playlist.
fn item_token(item: &Value) -> Option<String> {
    item["playlistItemData"]["playlistSetVideoId"]
        .as_str()
        .or_else(|| {
            item["musicResponsiveListItemRenderer"]["flexColumns"][0]
                ["musicResponsiveListItemFlexColumnRenderer"]["text"]["runs"][0]
                ["navigationEndpoint"]["watchEndpoint"]["playlistId"]
                .as_str()
        })
        .or_else(|| {
            item["musicResponsiveListItemRenderer"]["navigationEndpoint"]
                .get("watchEndpoint")
                .and_then(|w| w.get("playlistId"))
                .and_then(Value::as_str)
        })
        .map(str::to_owned)
}

/// The continuation token of a shelf or grid, if it has one.
fn continuation(item: &Value) -> Option<&str> {
    item["continuationCommand"]["token"]
        .as_str()
        .or_else(|| {
            item["continuationItemRenderer"]["continuationEndpoint"]
                .get("continuationCommand")
                .and_then(|c| c.get("token"))
                .and_then(Value::as_str)
        })
}

/// One row of a playlist or search: the video id, title, artists, album,
/// duration, and whether it is a video rather than a song.
fn list_item(item: &Value) -> Option<Track> {
    // Navigate through `Value` indexing, which yields Null for missing keys
    // instead of panicking the way indexing a `Map` does.
    let renderer = &item["musicResponsiveListItemRenderer"];
    if !renderer.is_object() {
        return None;
    }
    let video_id = renderer["playlistItemData"]["videoId"]
        .as_str()
        .or_else(|| {
            renderer["flexColumns"][0]["musicResponsiveListItemFlexColumnRenderer"]["text"]
                ["runs"][0]["navigationEndpoint"]["watchEndpoint"]["videoId"]
                .as_str()
        })
        .or_else(|| {
            renderer["navigationEndpoint"]
                .get("watchEndpoint")
                .and_then(|w| w.get("videoId"))
                .and_then(Value::as_str)
        })?
        .to_owned();
    let columns = renderer["flexColumns"].as_array()?;
    let title_col = columns.first()?;
    let title = title_col["musicResponsiveListItemFlexColumnRenderer"]["text"]["runs"]
        .as_array()
        .and_then(|runs| runs.first())
        .and_then(|r| r["text"].as_str())
        .unwrap_or_default()
        .to_owned();
    let second = columns.get(1)?;
    let second_runs = second["musicResponsiveListItemFlexColumnRenderer"]["text"]["runs"]
        .as_array()
        .cloned()
        .unwrap_or_default();
    let (artists, album) = parse_second_column(&second_runs);
    let duration = second_runs
        .iter()
        .find_map(|r| r["text"].as_str())
        .and_then(|t| parse_duration(t))
        .unwrap_or(0);
    let kind = if has_video(&[item, &renderer["overlay"], &columns[0], &renderer["navigationEndpoint"]]) {
        "video"
    } else {
        ""
    };
    Some(Track {
        id: video_id,
        title,
        artists,
        album: if album.is_empty() { None } else { Some(Link { id: None, name: album }) },
        duration: Some(duration as u32),
        music_video: kind == "video",
        video: kind == "video",
        ..Default::default()
    })
}

/// The artists and album from a second column's runs: "Artist • Album • Year".
fn parse_second_column(runs: &[Value]) -> (Vec<Link>, String) {
    let mut artists = Vec::new();
    let mut album = String::new();
    let mut part = String::new();
    let mut is_artist = true;
    for r in runs {
        let text = r["text"].as_str().unwrap_or_default();
        if text == "•" {
            if is_artist {
                if !part.is_empty() {
                    artists.push(Link { id: None, name: part.clone() });
                }
                part.clear();
            } else {
                album = part.clone();
                part.clear();
            }
            is_artist = false;
            continue;
        }
        if !part.is_empty() {
            part.push(' ');
        }
        part.push_str(text);
    }
    if is_artist && !part.is_empty() {
        artists.push(Link { id: None, name: part });
    } else if !is_artist && !part.is_empty() {
        album = part;
    }
    (artists, album)
}
/// The runs of a text field: `runs` when present, else the single `text`.
fn runs(v: &Value) -> Vec<Value> {
    if let Some(runs) = v.get("runs").and_then(Value::as_array) {
        return runs.clone();
    }
    if let Some(t) = v.get("text").and_then(Value::as_str) {
        return vec![json!({ "text": t })];
    }
    Vec::new()
}

/// The text of a field: its `simpleText`, or its runs joined.
#[allow(dead_code)]
fn text(v: &Value) -> String {
    if let Some(t) = v.get("simpleText").and_then(Value::as_str) {
        return t.to_owned();
    }
    runs(v)
        .iter()
        .filter_map(|r| r["text"].as_str())
        .collect::<Vec<_>>()
        .join(" ")
}

/// The thumbnail URLs of a `thumbnail` field, largest first.
fn thumbs(v: &Value) -> Vec<Thumb> {
    v.get("thumbnails")
        .and_then(Value::as_array)
        .map(|ts| {
            ts.iter()
                .filter_map(|t| {
                    let url = t["url"].as_str()?;
                    Some(Thumb {
                        url: url.to_owned(),
                        width: t["width"].as_u64().unwrap_or(0) as u32,
                        height: t["height"].as_u64().unwrap_or(0) as u32,
                    })
                })
                .collect()
        })
        .unwrap_or_default()
}

/// Whether a duration string looks like a duration ("3:45", "1:02:03").
#[allow(dead_code)]
fn looks_like_duration(s: &str) -> bool {
    let parts: Vec<&str> = s.split(':').collect();
    parts.len() == 2 || parts.len() == 3
}

/// A duration string to seconds: "3:45" → 225, "1:02:03" → 3723.
fn parse_duration(s: &str) -> Option<u64> {
    let parts: Vec<&str> = s.split(':').collect();
    match parts.len() {
        2 => {
            let m: u64 = parts[0].parse().ok()?;
            let sec: u64 = parts[1].parse().ok()?;
            Some(m * 60 + sec)
        }
        3 => {
            let h: u64 = parts[0].parse().ok()?;
            let m: u64 = parts[1].parse().ok()?;
            let sec: u64 = parts[2].parse().ok()?;
            Some(h * 3600 + m * 60 + sec)
        }
        _ => None,
    }
}

/// The array of a field, or empty.
#[allow(dead_code)]
fn arr(v: &Value) -> Vec<Value> {
    v.as_array().cloned().unwrap_or_default()
}

/// Whether a video is a music video rather than a song.
fn has_video(parts: &[&Value]) -> bool {
    matches!(
        video_type(parts),
        Some(
            "MUSIC_VIDEO_TYPE_OMV"
                | "MUSIC_VIDEO_TYPE_UGC"
                | "MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC"
        )
    )
}

/// The first `musicVideoType` under these parts of an item.
fn video_type<'a>(parts: &[&'a Value]) -> Option<&'a str> {
    fn find(v: &Value) -> Option<&str> {
        match v {
            Value::Object(m) => m
                .get("musicVideoType")
                .and_then(Value::as_str)
                .or_else(|| m.values().find_map(find)),
            Value::Array(a) => a.iter().find_map(find),
            _ => None,
        }
    }
    parts.iter().find_map(|p| find(p))
}

/// The liked songs playlist, read like any other.
pub fn library_songs(api: &Api, limit: usize) -> Result<Playlist> {
    playlist(api, LIBRARY_SONGS, true, limit)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn test_song_count() {
        let subtitle = json!({
            "runs": [
                {"text": "1,234,567 views"},
                {"text": "•"},
                {"text": "39 songs"},
                {"text": "•"},
                {"text": "2 hr 15 min"}
            ]
        });
        assert_eq!(song_count(&subtitle), Some(39));

        let subtitle2 = json!({
            "runs": [
                {"text": "5 songs"}
            ]
        });
        assert_eq!(song_count(&subtitle2), Some(5));

        let subtitle3 = json!({
            "runs": [
                {"text": "no count here"}
            ]
        });
        assert_eq!(song_count(&subtitle3), None);
    }

    #[test]
    fn test_leading_int() {
        assert_eq!(leading_int("39 songs"), Some(39));
        assert_eq!(leading_int("1,234 videos"), Some(1234));
        assert_eq!(leading_int("no number"), None);
        assert_eq!(leading_int(""), None);
    }

    #[test]
    fn test_parse_duration() {
        assert_eq!(parse_duration("3:45"), Some(225));
        assert_eq!(parse_duration("1:02:03"), Some(3723));
        assert_eq!(parse_duration("0:30"), Some(30));
        assert_eq!(parse_duration("invalid"), None);
        assert_eq!(parse_duration("3:45:60:00"), None);
    }

    #[test]
    fn test_looks_like_duration() {
        assert!(looks_like_duration("3:45"));
        assert!(looks_like_duration("1:02:03"));
        assert!(!looks_like_duration("3:45:60:00"));
        assert!(!looks_like_duration("invalid"));
    }

    #[test]
    fn test_text() {
        let v1 = json!({"simpleText": "Hello"});
        assert_eq!(text(&v1), "Hello");

        let v2 = json!({
            "runs": [
                {"text": "World"},
                {"text": "!"}
            ]
        });
        assert_eq!(text(&v2), "World !");

        let v3 = json!({});
        assert_eq!(text(&v3), "");
    }

    #[test]
    fn test_arr() {
        let v1 = json!([1, 2, 3]);
        assert_eq!(arr(&v1), vec![json!(1), json!(2), json!(3)]);

        let v2 = json!("not an array");
        let empty: Vec<Value> = vec![];
        assert_eq!(arr(&v2), empty);
    }

    #[test]
    fn test_has_video() {
        let v1 = json!({"musicVideoType": "MUSIC_VIDEO_TYPE_OMV"});
        assert!(has_video(&[&v1]));

        let v2 = json!({"musicVideoType": "MUSIC_VIDEO_TYPE_UGC"});
        assert!(has_video(&[&v2]));

        let v3 = json!({"musicVideoType": "MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC"});
        assert!(has_video(&[&v3]));

        let v4 = json!({"musicVideoType": "MUSIC_VIDEO_TYPE_ATV"});
        assert!(!has_video(&[&v4]));

        let v5 = json!({"other": "field"});
        assert!(!has_video(&[&v5]));
    }

    #[test]
    fn test_video_type() {
        let v1 = json!({"musicVideoType": "MUSIC_VIDEO_TYPE_ATV"});
        assert_eq!(video_type(&[&v1]), Some("MUSIC_VIDEO_TYPE_ATV"));

        let v2 = json!({"musicVideoType": "MUSIC_VIDEO_TYPE_OMV"});
        assert_eq!(video_type(&[&v2]), Some("MUSIC_VIDEO_TYPE_OMV"));

        let v3 = json!({"other": "field"});
        assert_eq!(video_type(&[&v3]), None);
    }

    #[test]
    fn test_thumbs() {
        let v = json!({
            "thumbnails": [
                {"url": "http://example.com/1.jpg", "width": 100, "height": 100},
                {"url": "http://example.com/2.jpg", "width": 200, "height": 200}
            ]
        });
        let result = thumbs(&v);
        assert_eq!(result.len(), 2);
        assert_eq!(result[0].url, "http://example.com/1.jpg");
        assert_eq!(result[1].width, 200);

        let v2 = json!({});
        assert_eq!(thumbs(&v2).len(), 0);
    }

    #[test]
    fn test_runs() {
        let v1 = json!({
            "runs": [
                {"text": "a"},
                {"text": "b"}
            ]
        });
        assert_eq!(runs(&v1).len(), 2);

        let v2 = json!({"simpleText": "c"});
        assert_eq!(runs(&v2).len(), 0);

        let v3 = json!({});
        assert_eq!(runs(&v3).len(), 0);
    }

    /// Live smoke test: set `YTM_SMOKE=1` to run it against real YouTube Music.
    #[test]
    fn smoke_live() {
        if std::env::var("YTM_SMOKE").ok().as_deref() != Some("1") {
            return;
        }
        let dir = std::env::temp_dir().join("vyn-smoke");
        std::fs::create_dir_all(&dir).unwrap();
        let api = Api::new(&dir);

        // Anonymous search must come back with parsed tracks.
        let raw = api
            .call("search", serde_json::json!({ "query": "daft punk playlist" }), false)
            .unwrap();
        let tracks = search_songs_in_english(&api, "daft punk playlist", false, 5).unwrap();
        println!("search found {} tracks", tracks.len());
        for t in &tracks {
            println!(
                "  {} — {} ({}s, video={})",
                t.id,
                t.title,
                t.duration.unwrap_or_default(),
                t.has_video()
            );
        }
        assert!(!tracks.is_empty(), "search returned no tracks");
        assert!(tracks.iter().all(|t| !t.title.is_empty()), "empty title parsed");

        // A public playlist must come back with tracks and a title. Take a real
        // playlist id from the search answer instead of guessing one.
        fn find_all_browse_ids(v: &Value, out: &mut Vec<String>) {
            match v {
                Value::Object(map) => {
                    for (k, val) in map {
                        if k == "browseId" {
                            if let Some(s) = val.as_str() {
                                out.push(s.to_owned());
                            }
                        }
                        find_all_browse_ids(val, out);
                    }
                }
                Value::Array(items) => items.iter().for_each(|i| find_all_browse_ids(i, out)),
                _ => {}
            }
        }
        let mut ids = Vec::new();
        find_all_browse_ids(&raw, &mut ids);
        ids.dedup();
        let pl_id = ids
            .iter()
            .find_map(|s| s.strip_prefix("VL").filter(|r| r.starts_with("PL")).map(str::to_owned));
        let Some(pl_id) = pl_id else {
            println!("no playlist id in answer; skipping playlist check");
            return;
        };
        println!("using playlist {pl_id}");
        let page = playlist(&api, &pl_id, false, 10).unwrap();
        println!("playlist '{}' has {} tracks", page.title, page.tracks.len());
        for t in page.tracks.iter().take(5) {
            println!("  {} — {}", t.id, t.title);
        }
        assert!(!page.tracks.is_empty(), "playlist returned no tracks");
        assert!(!page.title.is_empty(), "playlist title empty");
    }
}