//! Spotify the way open.spotify.com's web player reads it, ported from the
//! desktop `src/transfer/spotify.rs` onto vyn_core's synchronous ureq stack.
//!
//! Anonymously it reads public playlists. With the `sp_dc` cookie the Spotify
//! sign-in window captures, it reads as that user: their library, Liked Songs
//! and private playlists, without a developer app or Premium.

use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use base64::Engine;
use hmac::{Hmac, Mac};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha1::Sha1;

use crate::ytmapi::between;

const UA: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36";
const SECRETS_URL: &str =
    "https://code.thetadev.de/ThetaDev/spotify-secrets/raw/branch/main/secrets/secretDict.json";
/// Used when the secrets list can't be fetched (SpotAPI's fallback, version 61).
const FALLBACK_SECRET: (u32, &[u8]) = (
    61,
    &[
        44, 55, 47, 42, 70, 40, 34, 114, 76, 74, 50, 111, 120, 97, 75, 76, 94, 102, 43, 69, 49,
        120, 118, 80, 64, 78,
    ],
);
/// The largest playlist page the pathfinder API serves.
const PAGE: usize = 343;
/// Liked Songs and the library come in smaller pages.
const LIBRARY_PAGE: usize = 50;
const CDN: &str = "https://open.spotifycdn.com/cdn/build/web-player/";
/// The persisted queries this reads, found in the web player's bundle.
const OPERATIONS: [&str; 4] = [
    "fetchPlaylist",
    "fetchLibraryTracks",
    "libraryV3",
    "profileAttributes",
];
/// Where the query hashes are cached, so a new bundle (several MB) is read once per web-player release.
const HASH_CACHE: &str = "spotify_queries.json";
/// File name of the persisted Spotify session inside the bridge data dir.
pub const SESSION_FILE_NAME: &str = "spotify.json";
/// Access tokens last an hour; the session stores when this one dies.
const TOKEN_TTL_SECS: u64 = 3600;

/// Privacy-safe errors: never contain token values or file paths.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Error {
    Http { status: u16 },
    Transport(String),
    Io(io::ErrorKind),
    /// The saved `sp_dc` sign-in expired or was signed out elsewhere.
    SignedOut,
    /// Spotify has no such playlist, or it's private and this isn't its owner.
    NotFound,
    /// A signed-in call was made with no session saved.
    NoSession,
    Other(String),
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Http { status } => write!(f, "Spotify answered HTTP {status}"),
            Self::Transport(e) => write!(f, "couldn't reach Spotify: {e}"),
            Self::Io(kind) => write!(f, "Spotify storage {kind:?}"),
            Self::SignedOut => write!(f, "your Spotify sign-in has expired"),
            Self::NotFound => write!(f, "Spotify has no such playlist"),
            Self::NoSession => write!(f, "not signed in to Spotify"),
            Self::Other(e) => write!(f, "{e}"),
        }
    }
}

impl std::error::Error for Error {}

fn transport(e: ureq::Error) -> Error {
    Error::Transport(e.to_string())
}

fn unix_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
}

/// The persisted Spotify session: the web-player access token, when it dies,
/// and the `sp_dc` cookie of the captured sign-in when there is one.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SpotifySession {
    pub access_token: String,
    /// Unix seconds the access token expires at.
    pub expires_at: u64,
    /// The `sp_dc` cookie of the captured sign-in, when there is one.
    pub sp_dc: Option<String>,
}

impl SpotifySession {
    /// Whether the access token is still good.
    pub fn valid(&self) -> bool {
        self.expires_at > unix_secs()
    }
}

pub fn session_path(data_dir: &Path) -> PathBuf {
    data_dir.join(SESSION_FILE_NAME)
}

/// Loads the persisted session, or `None` when signed out / never signed in.
pub fn load_session(data_dir: &Path) -> Result<Option<SpotifySession>, Error> {
    match fs::read(session_path(data_dir)) {
        Ok(bytes) => serde_json::from_slice(&bytes)
            .map(Some)
            .map_err(|_| Error::Io(io::ErrorKind::InvalidData)),
        Err(err) if err.kind() == io::ErrorKind::NotFound => Ok(None),
        Err(err) => Err(Error::Io(err.kind())),
    }
}

pub fn save_session(data_dir: &Path, session: &SpotifySession) -> Result<(), Error> {
    let bytes = serde_json::to_vec(session).map_err(|_| Error::Io(io::ErrorKind::InvalidData))?;
    fs::write(session_path(data_dir), bytes).map_err(|e| Error::Io(e.kind()))
}

/// Idempotently removes the persisted session.
pub fn clear_session(data_dir: &Path) -> Result<(), Error> {
    match fs::remove_file(session_path(data_dir)) {
        Ok(()) => Ok(()),
        Err(err) if err.kind() == io::ErrorKind::NotFound => Ok(()),
        Err(err) => Err(Error::Io(err.kind())),
    }
}

/// What to transfer: a playlist, or the signed-in user's Liked Songs.
#[derive(Clone, PartialEq, Eq, Debug)]
pub enum Source {
    Playlist(String),
    /// The signed-in user's Liked Songs.
    Liked,
}

impl Source {
    /// An open.spotify.com playlist link, a `spotify:playlist:` URI, or a bare id.
    pub fn parse(link: &str) -> Result<Self, Error> {
        let link = link.trim();
        if link.ends_with("/collection/tracks") {
            return Ok(Self::Liked);
        }
        let id = if let Some(rest) = link.strip_prefix("spotify:playlist:") {
            rest
        } else if let Some((_, rest)) = link.split_once("://") {
            let (host, path) = rest.split_once('/').unwrap_or((rest, ""));
            if !matches!(host, "open.spotify.com" | "www.open.spotify.com") {
                return Err(Error::Other("not a Spotify link".into()));
            }
            let path = path.split(['?', '#']).next().unwrap_or("");
            let parts: Vec<&str> = path
                .split('/')
                .filter(|p| !p.is_empty() && !p.starts_with("intl-"))
                .collect();
            match parts[..] {
                ["playlist", id] => id,
                _ => return Err(Error::Other("not a playlist link".into())),
            }
        } else {
            link
        };
        if id.len() != 22 || !id.bytes().all(|b| b.is_ascii_alphanumeric()) {
            return Err(Error::Other("not a Spotify playlist id".into()));
        }
        Ok(Self::Playlist(id.to_owned()))
    }

    /// The key saved progress is filed under.
    pub fn key(&self) -> &str {
        match self {
            Self::Playlist(id) => id,
            Self::Liked => "liked",
        }
    }
}

/// One song of a Spotify playlist, as the transfer needs it.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SpotifyTrack {
    pub name: String,
    pub artists: Vec<String>,
    /// A file from someone's computer, not a Spotify song: just a title and an artist.
    #[serde(default)]
    pub local: bool,
    /// Album art, about 64 px.
    #[serde(default)]
    pub art: Option<String>,
    /// Length in seconds, when Spotify gives one.
    #[serde(default)]
    pub duration: Option<u32>,
    /// `spotify:track:…` (`spotify:local:…` for a file), which tells one song
    /// from another when a synced playlist is read again.
    #[serde(default)]
    pub uri: Option<String>,
}

impl SpotifyTrack {
    pub fn artist_line(&self) -> String {
        self.artists.join(", ")
    }
}

/// A whole Spotify playlist: its name, cover and songs.
#[derive(Clone, Debug)]
pub struct SpotifyPlaylist {
    pub name: String,
    /// The cover, about 64 px (none for Liked Songs).
    pub art: Option<String>,
    pub tracks: Vec<SpotifyTrack>,
    /// Removed songs, podcast episodes and other items with no title or artist.
    pub skipped: usize,
}

/// A playlist in the user's library, as the source list shows it.
#[derive(Clone, Debug)]
pub struct LibraryEntry {
    pub source: Source,
    pub name: String,
    pub owner: String,
    pub count: Option<usize>,
    pub art: Option<String>,
}

/// The signed-in user: their name and library.
pub struct Account {
    pub name: String,
    pub library: Vec<LibraryEntry>,
}

/// The connected Spotify client: a TOTP-gated access token, a client token,
/// and the persisted query hashes the web player's bundle carries.
pub struct Client {
    agent: ureq::Agent,
    access_token: String,
    client_token: String,
    client_version: String,
    hashes: Hashes,
}

#[derive(Default, Serialize, Deserialize)]
struct Hashes {
    /// The bundle they were read from.
    bundle: String,
    ops: std::collections::BTreeMap<String, String>,
}

impl Client {
    /// `sp_dc` signs in as the user it belongs to; `None` is anonymous. The
    /// fresh session is persisted to the data dir for the bridge to show.
    pub fn connect(sp_dc: Option<&str>, data_dir: &Path) -> Result<Self, Error> {
        let agent: ureq::Agent = ureq::Agent::config_builder()
            .timeout_global(Some(Duration::from_secs(20)))
            .build()
            .into();

        let resp = agent
            .get("https://open.spotify.com")
            .header("User-Agent", UA)
            .call()
            .map_err(transport)?;
        let device_id = resp
            .headers()
            .get("set-cookie")
            .and_then(|c| c.to_str().ok())
            .and_then(|c| c.strip_prefix("sp_t="))
            .and_then(|c| c.split(';').next())
            .unwrap_or_default()
            .to_owned();
        let status = resp.status().as_u16();
        let html = resp.into_body().read_to_string().map_err(transport)?;
        if status != 200 {
            return Err(Error::Http { status });
        }

        let config = between(
            &html,
            r#"<script id="appServerConfig" type="text/plain">"#,
            "</script>",
        )
        .ok_or_else(|| Error::Other("open.spotify.com is missing appServerConfig".into()))?;
        let config: Value = serde_json::from_slice(
            &base64::engine::general_purpose::STANDARD
                .decode(config.trim())
                .map_err(|e| Error::Other(e.to_string()))?,
        )
        .map_err(|e| Error::Other(e.to_string()))?;
        let client_version = config["clientVersion"]
            .as_str()
            .ok_or_else(|| Error::Other("appServerConfig has no clientVersion".into()))?
            .to_owned();
        let bundle = script_srcs(&html)
            .find(|s| s.contains("web-player/web-player") && s.ends_with(".js"))
            .ok_or_else(|| Error::Other("open.spotify.com has no web-player bundle".into()))?
            .to_owned();

        let (access_token, client_id) = access_token(&agent, sp_dc, &device_id)?;
        let client_token = client_token(&agent, &client_version, &client_id, &device_id)?;
        let hashes = query_hashes(&agent, &bundle, data_dir)?;
        save_session(
            data_dir,
            &SpotifySession {
                access_token: access_token.clone(),
                expires_at: unix_secs() + TOKEN_TTL_SECS,
                sp_dc: sp_dc.map(str::to_owned),
            },
        )?;
        Ok(Self {
            agent,
            access_token,
            client_token,
            client_version,
            hashes,
        })
    }

    fn hash(&self, operation: &str) -> Result<&str, Error> {
        self.hashes
            .ops
            .get(operation)
            .map(String::as_str)
            .ok_or_else(|| Error::Other(format!("couldn't find Spotify's {operation} query")))
    }

    /// One persisted GraphQL query, retried on server errors and rate limits.
    fn query(&self, operation: &str, variables: Value) -> Result<Value, Error> {
        let extensions =
            json!({"persistedQuery": {"version": 1, "sha256Hash": self.hash(operation)?}});
        let url = format!(
            "https://api-partner.spotify.com/pathfinder/v1/query?operationName={}&variables={}&extensions={}",
            pct_encode(operation),
            pct_encode(&variables.to_string()),
            pct_encode(&extensions.to_string()),
        );
        let mut tries = 0;
        loop {
            let resp = self
                .agent
                .get(&url)
                .header("User-Agent", UA)
                .header("Authorization", &format!("Bearer {}", self.access_token))
                .header("Client-Token", &self.client_token)
                .header("Spotify-App-Version", &self.client_version)
                .header("Accept-Language", "en")
                .call();
            tries += 1;
            match resp {
                Ok(resp) => {
                    let status = resp.status().as_u16();
                    let body = resp.into_body().read_to_string().map_err(transport)?;
                    if (200..300).contains(&status) {
                        return serde_json::from_str(&body).map_err(|e| Error::Other(e.to_string()));
                    }
                    if tries < 3 && (status >= 500 || status == 429) {
                        std::thread::sleep(Duration::from_millis(500 * tries as u64));
                        continue;
                    }
                    return Err(Error::Http { status });
                }
                Err(ureq::Error::StatusCode(status)) => {
                    if tries < 3 && (status >= 500 || status == 429) {
                        std::thread::sleep(Duration::from_millis(500 * tries as u64));
                        continue;
                    }
                    return Err(Error::Http { status });
                }
                Err(e) => return Err(transport(e)),
            }
        }
    }
}

impl Client {
    /// A playlist or Liked Songs, from any link [`Source::parse`] accepts.
    pub fn fetch_playlist(&self, uri: &str) -> Result<SpotifyPlaylist, Error> {
        match Source::parse(uri)? {
            Source::Liked => self.liked(),
            Source::Playlist(id) => self.playlist(&id),
        }
    }

    /// The whole playlist: one page for the name and total, then the rest.
    pub fn playlist(&self, id: &str) -> Result<SpotifyPlaylist, Error> {
        let first = self.page(id, 0, PAGE)?;
        let name = first["name"]
            .as_str()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .ok_or_else(|| Error::Other("Spotify returned no playlist name".into()))?
            .to_owned();
        let cover = first["images"]["items"]
            .as_array()
            .and_then(|i| i.first())
            .and_then(|i| art(&i["sources"]));
        let total = first["content"]["totalCount"].as_u64().unwrap_or(0) as usize;
        let mut items: Vec<Value> = first["content"]["items"]
            .as_array()
            .cloned()
            .unwrap_or_default();
        let mut offset = PAGE;
        while offset < total.max(items.len()) {
            let page = self.page(id, offset, PAGE)?;
            items.extend(
                page["content"]["items"]
                    .as_array()
                    .cloned()
                    .unwrap_or_default(),
            );
            offset += PAGE;
        }
        to_playlist(name, cover, &items)
    }

    /// The signed-in user's Liked Songs.
    pub fn liked(&self) -> Result<SpotifyPlaylist, Error> {
        let mut items: Vec<Value> = Vec::new();
        let mut offset = 0;
        loop {
            let body =
                self.query("fetchLibraryTracks", json!({"offset": offset, "limit": LIBRARY_PAGE}))?;
            let tracks = &body["data"]["me"]["library"]["tracks"];
            if !tracks.is_object() {
                return Err(Error::SignedOut);
            }
            let page: Vec<Value> = tracks["items"].as_array().cloned().unwrap_or_default();
            let total = tracks["totalCount"].as_u64().unwrap_or(0) as usize;
            items.extend(page);
            offset += LIBRARY_PAGE;
            if offset >= total.max(items.len()) {
                break;
            }
        }
        to_playlist("Liked Songs".to_owned(), None, &items)
    }

    fn page(&self, id: &str, offset: usize, limit: usize) -> Result<Value, Error> {
        let variables = json!({"uri": format!("spotify:playlist:{id}"), "offset": offset, "limit": limit, "enableWatchFeedEntrypoint": false});
        let body = self.query("fetchPlaylist", variables)?;
        let playlist = &body["data"]["playlistV2"];
        if playlist.is_null() || playlist["__typename"] == "NotFound" {
            return Err(Error::NotFound);
        }
        Ok(playlist.clone())
    }

    /// The signed-in user's library: their playlists, Liked Songs first.
    pub fn fetch_library(&self) -> Result<Vec<LibraryEntry>, Error> {
        let mut items: Vec<Value> = Vec::new();
        let mut offset = 0;
        loop {
            let variables = json!({
                "filters": ["Playlists"], "order": null, "textFilter": null, "features": ["LIKED_SONGS"],
                "limit": LIBRARY_PAGE, "offset": offset, "flatten": true, "folderUri": null,
                "includeFoldersWhenFlattening": true,
            });
            let body = self.query("libraryV3", variables)?;
            let lib = &body["data"]["me"]["libraryV3"];
            if !lib.is_object() {
                return Err(Error::SignedOut);
            }
            let total = lib["totalCount"].as_u64().unwrap_or(0) as usize;
            items.extend(lib["items"].as_array().cloned().unwrap_or_default());
            offset += LIBRARY_PAGE;
            if offset >= total.max(items.len()) {
                break;
            }
        }
        Ok(items.iter().filter_map(|i| library_entry(&i["item"])).collect())
    }

    /// The signed-in account: their name and their playlists, Liked Songs first.
    pub fn account(&self) -> Result<Account, Error> {
        let name = self
            .query("profileAttributes", json!({}))
            .ok()
            .and_then(|p| {
                p["data"]["me"]["profile"]["name"]
                    .as_str()
                    .map(str::to_owned)
            })
            .unwrap_or_default();
        let mut library = self.fetch_library()?;
        if !library.iter().any(|e| e.source == Source::Liked) {
            let count = self
                .query("fetchLibraryTracks", json!({"offset": 0, "limit": 1}))
                .ok()
                .and_then(|b| b["data"]["me"]["library"]["tracks"]["totalCount"].as_u64())
                .map(|c| c as usize);
            library.insert(
                0,
                LibraryEntry {
                    source: Source::Liked,
                    name: "Liked Songs".to_owned(),
                    owner: String::new(),
                    count,
                    art: None,
                },
            );
        }
        Ok(Account { name, library })
    }

    /// What a pasted playlist link turns out to be, for the transfer page.
    pub fn playlist_info(&self, id: &str) -> Result<LibraryEntry, Error> {
        let p = self.page(id, 0, 1)?;
        let art = p["images"]["items"]
            .as_array()
            .and_then(|i| i.first())
            .and_then(|i| art(&i["sources"]));
        Ok(LibraryEntry {
            source: Source::Playlist(id.to_owned()),
            name: p["name"].as_str().unwrap_or_default().trim().to_owned(),
            owner: p["ownerV2"]["data"]["name"]
                .as_str()
                .unwrap_or_default()
                .to_owned(),
            count: p["content"]["totalCount"].as_u64().map(|c| c as usize),
            art,
        })
    }
}

fn library_entry(item: &Value) -> Option<LibraryEntry> {
    let data = if item["data"].is_object() {
        &item["data"]
    } else {
        item
    };
    match data["__typename"].as_str()? {
        "PseudoPlaylist"
            if data["uri"]
                .as_str()
                .is_some_and(|u| u.ends_with(":collection"))
                || data["name"] == "Liked Songs" =>
        {
            Some(LibraryEntry {
                source: Source::Liked,
                name: "Liked Songs".to_owned(),
                owner: String::new(),
                count: data["count"].as_u64().map(|c| c as usize),
                art: None,
            })
        }
        "Playlist" => {
            let id = data["uri"]
                .as_str()?
                .strip_prefix("spotify:playlist:")?
                .to_owned();
            let name = data["name"].as_str()?.trim().to_owned();
            let owner = data["ownerV2"]["data"]["name"]
                .as_str()
                .unwrap_or_default()
                .to_owned();
            let art = data["images"]["items"]
                .as_array()
                .and_then(|i| i.first())
                .and_then(|i| art(&i["sources"]));
            Some(LibraryEntry {
                source: Source::Playlist(id),
                name,
                owner,
                count: None,
                art,
            })
        }
        _ => None,
    }
}

/// The smallest image at least 60 px wide (Spotify lists 64, 300 and 640).
fn art(sources: &Value) -> Option<String> {
    let list = sources.as_array()?;
    let width = |s: &Value| s["width"].as_u64().unwrap_or(0);
    list.iter()
        .filter(|s| width(s) >= 60)
        .min_by_key(|s| width(s))
        .or_else(|| list.first())
        .and_then(|s| s["url"].as_str())
        .map(str::to_owned)
}

fn to_playlist(name: String, art: Option<String>, items: &[Value]) -> Result<SpotifyPlaylist, Error> {
    let mut tracks = Vec::with_capacity(items.len());
    let mut skipped = 0;
    for item in items {
        match parse_track(item) {
            Some(t) => tracks.push(t),
            None => skipped += 1,
        }
    }
    if tracks.is_empty() {
        return Err(Error::Other("the playlist has no songs".into()));
    }
    Ok(SpotifyPlaylist {
        name,
        art,
        tracks,
        skipped,
    })
}

fn parse_track(item: &Value) -> Option<SpotifyTrack> {
    let mut track = ["itemV2", "item", "track"]
        .iter()
        .map(|k| &item[k])
        .find(|v| v.is_object())
        .unwrap_or(item);
    if track["data"].is_object() {
        track = &track["data"];
    }
    let name = track["name"].as_str()?.trim();
    let uri = track["uri"]
        .as_str()
        .filter(|u| !u.is_empty())
        .map(str::to_owned);
    if track["__typename"] == "LocalTrack" {
        let artists = split_artists(track["artistName"].as_str().unwrap_or_default());
        return (!name.is_empty()).then(|| SpotifyTrack {
            name: name.to_owned(),
            artists,
            local: true,
            art: None,
            duration: None,
            uri,
        });
    }
    let artists = track["artists"]["items"]
        .as_array()
        .or(track["artists"].as_array())?;
    let artists: Vec<String> = artists
        .iter()
        .filter_map(|a| a["profile"]["name"].as_str().or(a["name"].as_str()))
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
        .collect();
    let art = art(&track["albumOfTrack"]["coverArt"]["sources"]);
    let duration = [
        &track["trackDuration"]["totalMilliseconds"],
        &track["duration"]["totalMilliseconds"],
        &track["duration_ms"],
    ]
    .into_iter()
    .find_map(Value::as_u64)
    .map(|ms| ((ms + 500) / 1000) as u32);
    (!name.is_empty() && !artists.is_empty()).then(|| SpotifyTrack {
        name: name.to_owned(),
        artists,
        local: false,
        art,
        duration,
        uri,
    })
}

/// A local file's artist field, which lists every artist in one string.
fn split_artists(s: &str) -> Vec<String> {
    s.split([',', ';'])
        .map(str::trim)
        .filter(|a| !a.is_empty())
        .map(str::to_owned)
        .collect()
}

fn access_token(agent: &ureq::Agent, sp_dc: Option<&str>, device_id: &str) -> Result<(String, String), Error> {
    let (version, secret) = totp_secret(agent);
    let now = server_time(agent);
    let totp = totp(&secret, now);
    let version = version.to_string();
    let mut cookie = format!("sp_t={device_id}");
    if let Some(sp_dc) = sp_dc {
        cookie.push_str(&format!("; sp_dc={sp_dc}"));
    }
    let url = format!(
        "https://open.spotify.com/api/token?reason=init&productType=web-player&totp={totp}&totpServer={totp}&totpVer={version}"
    );
    let resp = agent
        .get(&url)
        .header("User-Agent", UA)
        .header("Cookie", &cookie)
        .call()
        .map_err(transport)?;
    let status = resp.status().as_u16();
    let body = resp.into_body().read_to_string().map_err(transport)?;
    if status != 200 {
        return Err(Error::Http { status });
    }
    let resp: Value = serde_json::from_str(&body).map_err(|e| Error::Other(e.to_string()))?;
    if sp_dc.is_some() && resp["isAnonymous"] != false {
        return Err(Error::SignedOut);
    }
    let token = resp["accessToken"]
        .as_str()
        .ok_or_else(|| Error::Other("Spotify returned no access token".into()))?;
    let client_id = resp["clientId"]
        .as_str()
        .ok_or_else(|| Error::Other("Spotify returned no client id".into()))?;
    Ok((token.to_owned(), client_id.to_owned()))
}

/// Spotify's clock, as the web player reads it: the code is refused once this
/// computer's clock is a minute or so off. Falls back to this computer's clock.
fn server_time(agent: &ureq::Agent) -> u64 {
    let fetched = || -> Result<u64, Error> {
        let resp = agent
            .get("https://open.spotify.com/api/server-time")
            .header("User-Agent", UA)
            .call()
            .map_err(transport)?;
        let status = resp.status().as_u16();
        let body = resp.into_body().read_to_string().map_err(transport)?;
        if status != 200 {
            return Err(Error::Http { status });
        }
        let body: Value = serde_json::from_str(&body).map_err(|e| Error::Other(e.to_string()))?;
        body["serverTime"]
            .as_u64()
            .ok_or_else(|| Error::Other("no serverTime".into()))
    };
    match fetched() {
        Ok(t) => t,
        Err(_) => unix_secs(),
    }
}

/// The newest web-player TOTP secret, falling back to a known one.
fn totp_secret(agent: &ureq::Agent) -> (u32, Vec<u8>) {
    let fetched = || -> Result<(u32, Vec<u8>), Error> {
        let resp = agent
            .get(SECRETS_URL)
            .header("User-Agent", UA)
            .call()
            .map_err(transport)?;
        let status = resp.status().as_u16();
        let body = resp.into_body().read_to_string().map_err(transport)?;
        if status != 200 {
            return Err(Error::Http { status });
        }
        let secrets: serde_json::Map<String, Value> =
            serde_json::from_str(&body).map_err(|e| Error::Other(e.to_string()))?;
        let (version, list) = secrets
            .iter()
            .filter_map(|(k, v)| Some((k.parse::<u32>().ok()?, v.as_array()?)))
            .max_by_key(|(k, _)| *k)
            .ok_or_else(|| Error::Other("empty secrets list".into()))?;
        let bytes = list
            .iter()
            .map(|n| n.as_u64().map(|n| n as u8))
            .collect::<Option<Vec<u8>>>()
            .ok_or_else(|| Error::Other("bad secret".into()))?;
        Ok((version, bytes))
    };
    fetched().unwrap_or_else(|_| (FALLBACK_SECRET.0, FALLBACK_SECRET.1.to_vec()))
}

/// RFC 6238 TOTP (SHA-1, 30 s, 6 digits) over Spotify's obfuscated secret.
fn totp(secret: &[u8], unix: u64) -> String {
    // The key is the decimal digits of each XOR-ed byte, joined, as ASCII.
    let key: String = secret
        .iter()
        .enumerate()
        .map(|(i, b)| (b ^ ((i % 33) as u8 + 9)).to_string())
        .collect();
    let mut mac = Hmac::<Sha1>::new_from_slice(key.as_bytes()).expect("HMAC takes any key length");
    mac.update(&(unix / 30).to_be_bytes());
    let hash = mac.finalize().into_bytes();
    let offset = (hash[19] & 0xf) as usize;
    let code = u32::from_be_bytes(hash[offset..offset + 4].try_into().unwrap()) & 0x7fff_ffff;
    format!("{:06}", code % 1_000_000)
}

fn client_token(agent: &ureq::Agent, client_version: &str, client_id: &str, device_id: &str) -> Result<String, Error> {
    let body = json!({"client_data": {
        "client_version": client_version,
        "client_id": client_id,
        "js_sdk_data": {"device_brand": "unknown", "device_model": "unknown", "os": "windows", "os_version": "NT 10.0", "device_id": device_id, "device_type": "computer"},
    }});
    // Sent as a string, not `send_json`: ureq appends `; charset=utf-8` to the
    // content type and the endpoint answers that with a bare 400.
    let resp = agent
        .post("https://clienttoken.spotify.com/v1/clienttoken")
        .header("User-Agent", UA)
        .header("Accept", "application/json")
        .header("Content-Type", "application/json")
        .send(body.to_string())
        .map_err(transport)?;
    let status = resp.status().as_u16();
    let body = resp.into_body().read_to_string().map_err(transport)?;
    if status != 200 {
        return Err(Error::Http { status });
    }
    let resp: Value = serde_json::from_str(&body).map_err(|e| Error::Other(e.to_string()))?;
    if resp["response_type"] != "RESPONSE_GRANTED_TOKEN_RESPONSE" {
        return Err(Error::Other(format!(
            "Spotify refused a client token: {}",
            resp["response_type"]
        )));
    }
    resp["granted_token"]["token"]
        .as_str()
        .map(str::to_owned)
        .ok_or_else(|| Error::Other("no client token".into()))
}

/// The persisted-query hashes, from the cache when the bundle hasn't changed.
/// They live in the main bundle; older builds kept them in lazy chunks, so
/// those are searched as a fallback.
fn query_hashes(agent: &ureq::Agent, bundle: &str, data_dir: &Path) -> Result<Hashes, Error> {
    let cache = data_dir.join(HASH_CACHE);
    if let Ok(bytes) = fs::read(&cache) {
        if let Ok(h) = serde_json::from_slice::<Hashes>(&bytes) {
            if h.bundle == bundle && h.ops.contains_key("fetchPlaylist") {
                return Ok(h);
            }
        }
    }
    let resp = agent.get(bundle).header("User-Agent", UA).call().map_err(transport)?;
    let status = resp.status().as_u16();
    let js = resp.into_body().read_to_string().map_err(transport)?;
    if status != 200 {
        return Err(Error::Http { status });
    }
    let mut ops = std::collections::BTreeMap::new();
    for op in OPERATIONS {
        if !ops.contains_key(op) {
            if let Some(h) = find_hash(&js, op) {
                ops.insert(op.to_owned(), h);
            }
        }
    }
    if ops.len() < OPERATIONS.len() {
        for url in chunk_urls(&js) {
            if let Ok(resp) = agent.get(&url).header("User-Agent", UA).call() {
                if let Ok(chunk) = resp.into_body().read_to_string() {
                    for op in OPERATIONS {
                        if !ops.contains_key(op) {
                            if let Some(h) = find_hash(&chunk, op) {
                                ops.insert(op.to_owned(), h);
                            }
                        }
                    }
                }
            }
            if ops.len() == OPERATIONS.len() {
                break;
            }
        }
    }
    if !ops.contains_key("fetchPlaylist") {
        return Err(Error::Other("couldn't find Spotify's fetchPlaylist query".into()));
    }
    let hashes = Hashes {
        bundle: bundle.to_owned(),
        ops,
    };
    let _ = fs::write(&cache, serde_json::to_vec(&hashes).unwrap_or_default());
    Ok(hashes)
}

fn find_hash(js: &str, operation: &str) -> Option<String> {
    let hash = between(js, &format!(r#""{operation}","query",""#), "\"")?;
    (hash.len() == 64 && hash.bytes().all(|b| b.is_ascii_hexdigit())).then(|| hash.to_owned())
}

/// Lazy chunk file names, from the bundle's `{id:"name"}` and `{id:"hash"}` maps.
fn chunk_urls(js: &str) -> Vec<String> {
    let maps: Vec<Vec<(&str, &str)>> = js
        .match_indices('{')
        .filter_map(|(i, _)| parse_id_map(&js[i..]))
        .collect();
    let is_hash = |v: &str| v.len() == 8 && v.bytes().all(|b| b.is_ascii_hexdigit());
    let mut urls = Vec::new();
    for names in maps.iter().filter(|m| m.iter().any(|(_, v)| !is_hash(v))) {
        for hashes in maps.iter().filter(|m| m.iter().all(|(_, v)| is_hash(v))) {
            for (id, name) in names {
                if let Some((_, hash)) = hashes.iter().find(|(k, _)| k == id) {
                    urls.push(format!("{CDN}{name}.{hash}.js"));
                }
            }
        }
    }
    urls.sort();
    urls.dedup();
    urls
}

/// Parse a `{12:"a",34:"b"}` literal at the start of `s`.
fn parse_id_map(s: &str) -> Option<Vec<(&str, &str)>> {
    let body = &s[1..s.find('}')?];
    let mut out = Vec::new();
    for entry in body.split(',') {
        let (id, value) = entry.split_once(':')?;
        let value = value.strip_prefix('"')?.strip_suffix('"')?;
        if id.is_empty()
            || !id.bytes().all(|b| b.is_ascii_digit())
            || value.is_empty()
            || value.contains('"')
        {
            return None;
        }
        out.push((id, value));
    }
    (out.len() > 1).then_some(out)
}

fn script_srcs(html: &str) -> impl Iterator<Item = &str> {
    html.split("<script")
        .skip(1)
        .filter_map(|tag| between(tag.split('>').next()?, "src=\"", "\""))
}

/// Percent-encode a query-string value (ureq sends URLs as given).
fn pct_encode(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for b in s.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(b as char)
            }
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_dir(tag: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!(
            "vyn-spotify-test-{}-{}",
            tag,
            uuid::Uuid::new_v4().simple()
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn sources() {
        let id = Source::Playlist("37i9dQZF1DXcBWIGoYBM5M".into());
        for link in [
            "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M",
            "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc",
            "https://open.spotify.com/intl-de/playlist/37i9dQZF1DXcBWIGoYBM5M",
            "spotify:playlist:37i9dQZF1DXcBWIGoYBM5M",
            "37i9dQZF1DXcBWIGoYBM5M",
        ] {
            assert_eq!(Source::parse(link).unwrap(), id, "{link}");
        }
        assert_eq!(Source::parse("https://open.spotify.com/collection/tracks").unwrap(), Source::Liked);
        assert!(Source::parse("https://evil.com/playlist/37i9dQZF1DXcBWIGoYBM5M").is_err());
        assert!(Source::parse("https://open.spotify.com/album/37i9dQZF1DXcBWIGoYBM5M").is_err());
        assert_eq!(Source::Liked.key(), "liked");
        assert_eq!(id.key(), "37i9dQZF1DXcBWIGoYBM5M");
    }

    #[test]
    fn totp_matches_reference() {
        // Computed independently with Python's hmac, the way pyotp derives it.
        assert_eq!(totp(FALLBACK_SECRET.1, 1_699_999_980), "371599");
        assert_eq!(totp(FALLBACK_SECRET.1, 1_700_000_009), "371599");
    }

    #[test]
    fn parses_a_track_from_a_playlist_item() {
        let item = json!({
            "itemV2": {
                "data": {
                    "name": "Harder, Better, Faster, Stronger",
                    "uri": "spotify:track:6rwnQ4E7fmQa6tNN3Kn51D",
                    "__typename": "Track",
                    "artists": {"items": [
                        {"profile": {"name": "Daft Punk"}},
                        {"profile": {"name": "Nile Rodgers"}}
                    ]},
                    "albumOfTrack": {"coverArt": {"sources": [
                        {"url": "https://i/64.jpg", "width": 64},
                        {"url": "https://i/640.jpg", "width": 640}
                    ]}},
                    "trackDuration": {"totalMilliseconds": 224640}
                }
            }
        });
        let t = parse_track(&item).unwrap();
        assert_eq!(t.name, "Harder, Better, Faster, Stronger");
        assert_eq!(t.artists, vec!["Daft Punk", "Nile Rodgers"]);
        assert_eq!(t.artist_line(), "Daft Punk, Nile Rodgers");
        assert_eq!(t.duration, Some(225));
        assert_eq!(t.art.as_deref(), Some("https://i/64.jpg"));
        assert_eq!(t.uri.as_deref(), Some("spotify:track:6rwnQ4E7fmQa6tNN3Kn51D"));
        assert!(!t.local);
    }

    #[test]
    fn parses_a_local_track() {
        let item = json!({
            "item": {
                "name": "Song.mp3",
                "uri": "spotify:local:Artist:Song",
                "__typename": "LocalTrack",
                "artistName": "Artist, Other; Third"
            }
        });
        let t = parse_track(&item).unwrap();
        assert!(t.local);
        assert_eq!(t.artists, vec!["Artist", "Other", "Third"]);
        assert_eq!(t.duration, None);
    }

    #[test]
    fn skips_items_without_a_name_or_artists() {
        assert!(parse_track(&json!({"itemV2": {"data": {"name": "  "}}})).is_none());
        assert!(parse_track(&json!({"itemV2": {"data": {"name": "x", "artists": {"items": []}}}})).is_none());
        assert!(parse_track(&json!({})).is_none());
    }
    #[test]
    fn library_entries() {
        let liked = json!({"item": {"data": {
            "__typename": "PseudoPlaylist",
            "uri": "spotify:collection:tracks",
            "name": "Liked Songs",
            "count": 42
        }}});
        let e = library_entry(&liked["item"]).unwrap();
        assert_eq!(e.source, Source::Liked);
        assert_eq!(e.count, Some(42));

        let pl = json!({"item": {"data": {
            "__typename": "Playlist",
            "uri": "spotify:playlist:37i9dQZF1DXcBWIGoYBM5M",
            "name": "My Mix",
            "ownerV2": {"data": {"name": "me"}},
            "images": {"items": [{"sources": [{"url": "https://i/64.jpg", "width": 64}]}]}
        }}});
        let e = library_entry(&pl["item"]).unwrap();
        assert_eq!(e.source, Source::Playlist("37i9dQZF1DXcBWIGoYBM5M".into()));
        assert_eq!(e.name, "My Mix");
        assert_eq!(e.owner, "me");
        assert_eq!(e.art.as_deref(), Some("https://i/64.jpg"));

        assert!(library_entry(&json!({"item": {"data": {"__typename": "Folder"}}})).is_none());
    }

    #[test]
    fn art_picks_the_smallest_image_at_least_60px() {
        let sources = json!([
            {"url": "https://i/small.jpg", "width": 32},
            {"url": "https://i/64.jpg", "width": 64},
            {"url": "https://i/640.jpg", "width": 640}
        ]);
        assert_eq!(art(&sources).as_deref(), Some("https://i/64.jpg"));
        let tiny = json!([{"url": "https://i/small.jpg", "width": 32}]);
        assert_eq!(art(&tiny).as_deref(), Some("https://i/small.jpg"));
        assert_eq!(art(&json!([])), None);
    }

    #[test]
    fn finds_persisted_query_hashes() {
        let js = r#"xx"fetchPlaylist","query","0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"yy"#;
        assert_eq!(
            find_hash(js, "fetchPlaylist").as_deref(),
            Some("0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef")
        );
        assert_eq!(find_hash(js, "libraryV3"), None);
        // A too-short hash is rejected.
        assert_eq!(find_hash(r#""fetchPlaylist","query","abc""#, "fetchPlaylist"), None);
    }

    #[test]
    fn id_maps() {
        let js = r#"x={1:"a",2:"b"};y={1:"0123abcd",2:"deadbeef"};"#;
        assert_eq!(
            chunk_urls(js),
            vec![format!("{CDN}a.0123abcd.js"), format!("{CDN}b.deadbeef.js")]
        );
    }
    #[test]
    fn script_srcs_finds_bundle_urls() {
        let html = r#"<html><script src="https://x/a.js"></script><script src="https://x/web-player/web-player.abc.js"></script></html>"#;
        let srcs: Vec<&str> = script_srcs(html).collect();
        assert!(srcs.contains(&"https://x/web-player/web-player.abc.js"));
    }

    #[test]
    fn pct_encode_leaves_unreserved_alone() {
        assert_eq!(pct_encode("a b&c=d"), "a%20b%26c%3Dd");
        assert_eq!(pct_encode("abc-_.~123"), "abc-_.~123");
    }

    #[test]
    fn session_roundtrip() {
        let dir = temp_dir("roundtrip");
        assert_eq!(load_session(&dir).unwrap(), None);
        let session = SpotifySession {
            access_token: "tok".into(),
            expires_at: unix_secs() + 100,
            sp_dc: Some("dc".into()),
        };
        assert!(session.valid());
        save_session(&dir, &session).unwrap();
        assert_eq!(load_session(&dir).unwrap(), Some(session));
        clear_session(&dir).unwrap();
        clear_session(&dir).unwrap(); // idempotent
        assert_eq!(load_session(&dir).unwrap(), None);
        let expired = SpotifySession {
            access_token: "tok".into(),
            expires_at: 1,
            sp_dc: None,
        };
        assert!(!expired.valid());
        fs::remove_dir_all(&dir).unwrap();
    }

    /// Live smoke test: set `SPOTIFY_SMOKE=1` to run it against real Spotify.
    #[test]
    fn smoke_live() {
        if std::env::var("SPOTIFY_SMOKE").ok().as_deref() != Some("1") {
            return;
        }
        let dir = temp_dir("smoke");
        let c = Client::connect(None, &dir).unwrap();
        let p = c.fetch_playlist("37i9dQZF1DXcBWIGoYBM5M").unwrap();
        println!("{}: {} songs", p.name, p.tracks.len());
        println!("  first: {} by {}", p.tracks[0].name, p.tracks[0].artist_line());
        assert!(p.tracks.len() > 20);
        assert!(p.tracks[0].art.is_some());
        assert!(p.tracks.iter().all(|t| t.duration.is_some()), "every song has a length");
        assert!(
            p.tracks
                .iter()
                .all(|t| t.uri.as_deref().is_some_and(|u| u.starts_with("spotify:track:"))),
            "every song has its id"
        );
        // The session was persisted by connect.
        let s = load_session(&dir).unwrap().unwrap();
        assert!(s.valid());
        assert_eq!(s.sp_dc, None);
        fs::remove_dir_all(&dir).unwrap();
    }
}
