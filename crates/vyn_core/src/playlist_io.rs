//! Portable metadata-only playlist export and import (CSV, JSON, M3U8, and Apple XML plist).
//!
//! Security & privacy invariants:
//! - Strictly metadata-only: zero network requests, zero local filesystem reads of track URIs.
//! - Private local paths (`file://`, `/Users/...`, `C:\...`), credentials (`user:pass@`),
//!   and sensitive query/fragment parameters (`token`, `auth`, `cookie`, `key`, etc.) are never
//!   emitted in portable outputs and are skipped on import without fetching.
//! - CSV output includes a UTF-8 BOM and prefixes spreadsheet formula-like cells with `'`.
//! - Input bytes, row/track counts, column counts, artist counts, and XML entity scan lengths
//!   are strictly bounded inline during parsing to prevent CPU or memory DoS on mobile devices.

use std::fmt;

use serde::de::{self, Deserializer, SeqAccess, Visitor};
use serde::{Deserialize, Serialize};

use crate::model::{Link, Track};
use crate::sound_profile::is_video_id;

/// Maximum input payload size accepted by any playlist importer (8 MiB).
pub const MAX_PLAYLIST_IO_BYTES: usize = 8 * 1024 * 1024;
/// Maximum number of tracks allowed in a single portable export or import.
pub const MAX_PLAYLIST_TRACKS: usize = 10_000;
const MAX_CSV_COLUMNS: usize = 64;
const MAX_ARTISTS_PER_TRACK: usize = 64;
const MAX_XML_DEPTH: usize = 32;
const MAX_XML_ENTITY_BYTES: usize = 16;

/// Portable metadata representation of one playlist entry.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct PortableTrack {
    pub title: String,
    pub artists: Vec<String>,
    pub album: Option<String>,
    pub duration_seconds: Option<u32>,
    pub video_id: Option<String>,
    pub url: Option<String>,
}

impl PortableTrack {
    /// Projects a domain [`Track`] into a portable metadata-only record.
    /// Private/unrecognized identifiers never leak as filesystem paths or untrusted URLs.
    pub fn from_track(track: &Track) -> Self {
        let artists: Vec<String> = track
            .artists
            .iter()
            .map(|a| a.name.trim().to_owned())
            .filter(|s| !s.is_empty())
            .take(MAX_ARTISTS_PER_TRACK)
            .collect();
        let album = track
            .album
            .as_ref()
            .map(|a| a.name.trim().to_owned())
            .filter(|s| !s.is_empty());
        let (video_id, url) = sanitize_track_identity(Some(&track.id), None);
        Self {
            title: track.title.clone(),
            artists,
            album,
            duration_seconds: track.duration,
            video_id,
            url,
        }
    }

    /// Converts back into a domain [`Track`] (thumbnails and stream flags stay empty).
    pub fn to_track(&self) -> Track {
        Track {
            id: self.video_id.clone().unwrap_or_default(),
            title: self.title.clone(),
            artists: self
                .artists
                .iter()
                .map(|name| Link {
                    name: name.clone(),
                    id: None,
                })
                .collect(),
            album: self.album.as_ref().map(|name| Link {
                name: name.clone(),
                id: None,
            }),
            duration: self.duration_seconds,
            ..Track::default()
        }
    }
}

/// Portable metadata-only playlist container.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct PortablePlaylist {
    pub name: String,
    pub id: Option<String>,
    pub description: Option<String>,
    pub tracks: Vec<PortableTrack>,
}

/// Outcome of importing a portable playlist, including counts of skipped unsafe/unknown URIs.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ImportReport {
    pub playlist: PortablePlaylist,
    /// Number of unsafe/private/unknown URIs dropped without any external fetch.
    pub skipped_uris: usize,
    /// Number of entries skipped entirely (no metadata and no recognized portable identity).
    pub skipped_entries: usize,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PlaylistIoError {
    InputTooLarge,
    TooManyTracks,
    InvalidUtf8,
    UnsafeXmlConstruct,
    MalformedInput(&'static str),
}

impl fmt::Display for PlaylistIoError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InputTooLarge => f.write_str("playlist payload exceeds size limit"),
            Self::TooManyTracks => f.write_str("playlist exceeds track count limit"),
            Self::InvalidUtf8 => f.write_str("playlist payload is not valid UTF-8"),
            Self::UnsafeXmlConstruct => f.write_str("unsafe XML DTD/ENTITY declaration rejected"),
            Self::MalformedInput(msg) => write!(f, "malformed playlist input: {msg}"),
        }
    }
}

impl std::error::Error for PlaylistIoError {}

/// Whether a spreadsheet cell could be interpreted as a formula (`=`, `+`, `-`, `@`,
/// `\t`, `\r`, `\n`, including after any leading whitespace).
pub fn formula_like(cell: &str) -> bool {
    let trimmed = cell.trim_start();
    cell.starts_with(['=', '+', '-', '@', '\t', '\r', '\n'])
        || trimmed.starts_with(['=', '+', '-', '@', '\t', '\r', '\n'])
}

/// Whether `id` is a safe opaque identifier (`[A-Za-z0-9_-]{1,128}`) with no path or
/// URI delimiters.
fn is_safe_opaque_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 128
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

/// Canonical YouTube Music URL for an 11-char video ID.
fn canonical_ytm_url(video_id: &str) -> String {
    format!("https://music.youtube.com/watch?v={video_id}")
}

/// Extracts a safe portable `(video_id, canonical_url)` from a recognized URI without ever
/// fetching the network or leaking credentials/private paths/tokens.
/// Returns `Ok((id, url))` if recognized (or empty), `Err(())` if unknown/private/unsafe.
fn parse_portable_uri(raw: &str) -> Result<(Option<String>, Option<String>), ()> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Ok((None, None));
    }
    if trimmed.chars().any(|c| c.is_control()) {
        return Err(());
    }
    // Reject obvious local/private filesystem paths immediately.
    if trimmed.starts_with(['/', '\\', '~'])
        || trimmed.starts_with("./")
        || trimmed.starts_with("../")
        || (trimmed.len() >= 3
            && trimmed.as_bytes()[0].is_ascii_alphabetic()
            && trimmed.as_bytes()[1] == b':'
            && matches!(trimmed.as_bytes()[2], b'\\' | b'/'))
    {
        return Err(());
    }
    // Portable local-reference URN emitted for device-local tracks without exposing paths.
    if let Some(id) = trimmed.strip_prefix("urn:vyn:track:") {
        if is_safe_opaque_id(id) {
            return Ok((Some(id.to_owned()), None));
        }
        return Err(());
    }
    // Only canonical HTTPS YouTube / YouTube Music URLs without userinfo are accepted.
    // Check raw bytes first so non-ASCII UTF-8 strings crossing byte 8 never panic.
    if !trimmed
        .as_bytes()
        .get(..8)
        .is_some_and(|b| b.eq_ignore_ascii_case(b"https://"))
    {
        return Err(());
    }
    let rest = &trimmed[8..];
    let authority_end = rest.find(['/', '?', '#']).unwrap_or(rest.len());
    let authority = &rest[..authority_end];
    if authority.is_empty() || authority.contains('@') {
        return Err(());
    }
    let host = match authority.split_once(':') {
        Some((h, port)) => {
            // Reject invalid / non-numeric ports (e.g. `:notaport`).
            let p: u16 = port.parse().map_err(|_| ())?;
            if p == 0 {
                return Err(());
            }
            h.to_ascii_lowercase()
        }
        None => authority.to_ascii_lowercase(),
    };
    let tail = &rest[authority_end..];
    let (path_and_query, fragment) = tail.split_once('#').unwrap_or((tail, ""));
    let (path, query) = path_and_query
        .split_once('?')
        .unwrap_or((path_and_query, ""));

    // Reject if query or fragment contains sensitive credential/token parameters.
    if has_sensitive_params(query) || has_sensitive_params(fragment) {
        return Err(());
    }

    let extracted_id = match host.as_str() {
        "music.youtube.com" | "www.youtube.com" | "youtube.com" | "m.youtube.com" => {
            if path == "/watch" {
                query.split(['&', ';']).find_map(|pair| {
                    let (k, v) = pair.split_once('=')?;
                    (k == "v" && is_video_id(v)).then(|| v.to_owned())
                })
            } else if let Some(short) = path.strip_prefix("/shorts/") {
                let candidate = short.split('/').next().unwrap_or("");
                is_video_id(candidate).then(|| candidate.to_owned())
            } else {
                None
            }
        }
        "youtu.be" => {
            let candidate = path.trim_start_matches('/').split('/').next().unwrap_or("");
            is_video_id(candidate).then(|| candidate.to_owned())
        }
        _ => None,
    };

    match extracted_id {
        Some(id) => Ok((Some(id.clone()), Some(canonical_ytm_url(&id)))),
        None => Err(()),
    }
}

fn percent_decode_ascii_lower(raw: &str) -> String {
    let bytes = raw.as_bytes();
    let mut out = String::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%'
            && i + 2 < bytes.len()
            && let (Some(hi), Some(lo)) = (hex_val(bytes[i + 1]), hex_val(bytes[i + 2]))
        {
            let b = (hi << 4) | lo;
            if b.is_ascii() {
                out.push((b as char).to_ascii_lowercase());
            }
            i += 3;
            continue;
        }
        out.push((bytes[i] as char).to_ascii_lowercase());
        i += 1;
    }
    out
}

fn hex_val(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

fn has_sensitive_params(params: &str) -> bool {
    if params.is_empty() {
        return false;
    }
    const SENSITIVE: &[&str] = &[
        "token",
        "access_token",
        "refresh_token",
        "auth",
        "authorization",
        "key",
        "api_key",
        "apikey",
        "sig",
        "signature",
        "cookie",
        "session",
        "sid",
        "secret",
        "password",
        "passwd",
        "credential",
        "bearer",
        "jwt",
        "oauth",
    ];
    params.split(['&', ';']).any(|pair| {
        let raw_key = pair.split_once('=').map_or(pair, |(k, _)| k);
        let key = percent_decode_ascii_lower(raw_key);
        SENSITIVE.iter().any(|s| key == *s || key.contains(s))
    })
}

fn sanitize_track_identity(
    raw_id: Option<&str>,
    raw_url: Option<&str>,
) -> (Option<String>, Option<String>) {
    let clean_id = raw_id
        .map(str::trim)
        .filter(|s| !s.is_empty() && is_safe_opaque_id(s))
        .map(str::to_owned);

    if let Some(id) = clean_id {
        let url = if is_video_id(&id) {
            Some(canonical_ytm_url(&id))
        } else {
            None
        };
        return (Some(id), url);
    }

    if let Some(url_str) = raw_url
        && let Ok((id, url)) = parse_portable_uri(url_str)
    {
        return (id, url);
    }
    (None, None)
}

fn single_line_meta(raw: &str) -> String {
    raw.chars()
        .map(|c| {
            if matches!(c, '\r' | '\n' | '\0') || c.is_control() {
                ' '
            } else {
                c
            }
        })
        .collect::<String>()
        .trim()
        .to_owned()
}

// ---------------------------------------------------------------------------
// CSV Export & Streaming RFC 4180 Import (UTF-8 BOM + spreadsheet formula defense)
// ---------------------------------------------------------------------------

/// Exports playlist track metadata to RFC 4180 CSV with UTF-8 BOM and formula-injection guard.
pub fn export_csv(tracks: &[PortableTrack]) -> Result<String, PlaylistIoError> {
    if tracks.len() > MAX_PLAYLIST_TRACKS {
        return Err(PlaylistIoError::TooManyTracks);
    }
    let mut out =
        String::from("\u{feff}position,title,artists,album,durationSeconds,videoId,url\r\n");
    for (idx, track) in tracks.iter().enumerate() {
        let (safe_id, safe_url) =
            sanitize_track_identity(track.video_id.as_deref(), track.url.as_deref());
        let artists_joined = track.artists.join(", ");
        let album = track.album.as_deref().unwrap_or("");

        out.push_str(&(idx + 1).to_string());
        for field in [track.title.as_str(), artists_joined.as_str(), album] {
            out.push_str(",\"");
            if formula_like(field) {
                out.push('\'');
            }
            push_csv_escaped(&mut out, field);
            out.push('"');
        }
        out.push(',');
        if let Some(sec) = track.duration_seconds {
            out.push_str(&sec.to_string());
        }
        out.push_str(",\"");
        if let Some(id) = &safe_id {
            push_csv_escaped(&mut out, id);
        }
        out.push_str("\",\"");
        if let Some(url) = &safe_url {
            push_csv_escaped(&mut out, url);
        }
        out.push_str("\"\r\n");
    }
    Ok(out)
}

fn push_csv_escaped(out: &mut String, value: &str) {
    for ch in value.chars() {
        if ch == '"' {
            out.push_str("\"\"");
        } else {
            out.push(ch);
        }
    }
}

fn unescape_csv_formula(cell: &str) -> String {
    if let Some(rest) = cell.strip_prefix('\'')
        && formula_like(rest)
    {
        return rest.to_owned();
    }
    cell.to_owned()
}

/// Streaming RFC 4180 CSV row parser with O(row) memory and bounded column count so
/// 8 MiB newline/comma floods never cause memory amplification.
struct CsvRowStream<'a> {
    chars: std::iter::Peekable<std::str::Chars<'a>>,
    done: bool,
}

impl<'a> CsvRowStream<'a> {
    fn new(text: &'a str) -> Self {
        Self {
            chars: text.chars().peekable(),
            done: false,
        }
    }

    fn next_row(&mut self) -> Result<Option<Vec<String>>, PlaylistIoError> {
        if self.done || self.chars.peek().is_none() {
            self.done = true;
            return Ok(None);
        }
        let mut row: Vec<String> = Vec::new();
        let mut field = String::new();
        let mut in_quotes = false;
        let mut at_field_start = true;
        let mut just_closed_quote = false;
        let mut saw_any_char = false;

        let push_field = |row: &mut Vec<String>, field: &mut String| {
            let val = std::mem::take(field);
            if row.len() < MAX_CSV_COLUMNS {
                row.push(val);
            }
        };

        while let Some(ch) = self.chars.next() {
            saw_any_char = true;
            if in_quotes {
                if ch == '"' {
                    if self.chars.peek() == Some(&'"') {
                        self.chars.next();
                        if row.len() < MAX_CSV_COLUMNS {
                            field.push('"');
                        }
                    } else {
                        in_quotes = false;
                        just_closed_quote = true;
                    }
                } else if row.len() < MAX_CSV_COLUMNS {
                    field.push(ch);
                }
                continue;
            }

            if just_closed_quote {
                match ch {
                    ',' => {
                        push_field(&mut row, &mut field);
                        at_field_start = true;
                        just_closed_quote = false;
                    }
                    '\r' => {
                        if self.chars.peek() == Some(&'\n') {
                            self.chars.next();
                        }
                        push_field(&mut row, &mut field);
                        return Ok(Some(row));
                    }
                    '\n' => {
                        push_field(&mut row, &mut field);
                        return Ok(Some(row));
                    }
                    _ => {
                        return Err(PlaylistIoError::MalformedInput(
                            "unexpected character after closing quote",
                        ));
                    }
                }
                continue;
            }

            match ch {
                '"' if at_field_start => {
                    in_quotes = true;
                    at_field_start = false;
                }
                '"' => {
                    return Err(PlaylistIoError::MalformedInput(
                        "unescaped quote inside unquoted CSV field",
                    ));
                }
                ',' => {
                    push_field(&mut row, &mut field);
                    at_field_start = true;
                }
                '\r' => {
                    if self.chars.peek() == Some(&'\n') {
                        self.chars.next();
                    }
                    push_field(&mut row, &mut field);
                    return Ok(Some(row));
                }
                '\n' => {
                    push_field(&mut row, &mut field);
                    return Ok(Some(row));
                }
                _ => {
                    if row.len() < MAX_CSV_COLUMNS {
                        field.push(ch);
                    }
                    at_field_start = false;
                }
            }
        }

        self.done = true;
        if in_quotes {
            return Err(PlaylistIoError::MalformedInput(
                "unterminated quoted CSV field",
            ));
        }
        if saw_any_char {
            push_field(&mut row, &mut field);
            Ok(Some(row))
        } else {
            Ok(None)
        }
    }
}

/// Imports playlist track metadata from RFC 4180 CSV (optional UTF-8 BOM) with streaming O(1)
/// blank-row handling and immediate track-limit enforcement.
pub fn import_csv(bytes: &[u8]) -> Result<ImportReport, PlaylistIoError> {
    if bytes.len() > MAX_PLAYLIST_IO_BYTES {
        return Err(PlaylistIoError::InputTooLarge);
    }
    let text = std::str::from_utf8(bytes).map_err(|_| PlaylistIoError::InvalidUtf8)?;
    let text = text.strip_prefix('\u{feff}').unwrap_or(text);
    let mut stream = CsvRowStream::new(text);

    // Find first non-empty header row without buffering blank lines.
    let header = loop {
        match stream.next_row()? {
            None => {
                return Ok(ImportReport {
                    playlist: PortablePlaylist::default(),
                    skipped_uris: 0,
                    skipped_entries: 0,
                });
            }
            Some(row) if row.iter().all(|c| c.trim().is_empty()) => continue,
            Some(row) => break row,
        }
    };

    let col = |names: &[&str]| -> Option<usize> {
        header.iter().position(|h| {
            let norm = h.trim().to_ascii_lowercase();
            names.iter().any(|n| norm == *n)
        })
    };

    let idx_title = col(&["title", "name", "track"]);
    let idx_artists = col(&["artists", "artist"]);
    let idx_album = col(&["album"]);
    let idx_duration = col(&["durationseconds", "duration_seconds", "duration"]);
    let idx_video_id = col(&["videoid", "video_id", "id"]);
    let idx_url = col(&["url", "uri", "link"]);

    if idx_title.is_none() && idx_video_id.is_none() && idx_url.is_none() {
        return Err(PlaylistIoError::MalformedInput(
            "CSV header missing title, videoId, or url column",
        ));
    }

    let mut tracks = Vec::new();
    let mut skipped_uris = 0usize;
    let mut skipped_entries = 0usize;

    while let Some(row) = stream.next_row()? {
        if row.iter().all(|c| c.trim().is_empty()) {
            continue;
        }
        let get = |idx: Option<usize>| -> Option<&str> {
            idx.and_then(|i| row.get(i)).map(String::as_str)
        };
        let title = get(idx_title).map(unescape_csv_formula).unwrap_or_default();
        let artists: Vec<String> = get(idx_artists)
            .map(unescape_csv_formula)
            .map(|s| {
                s.split(',')
                    .map(|p| p.trim().to_owned())
                    .filter(|p| !p.is_empty())
                    .take(MAX_ARTISTS_PER_TRACK)
                    .collect()
            })
            .unwrap_or_default();
        let album = get(idx_album)
            .map(unescape_csv_formula)
            .filter(|s| !s.trim().is_empty());
        let duration_seconds = get(idx_duration).and_then(|s| s.trim().parse::<u32>().ok());

        let raw_id = get(idx_video_id).map(str::trim).filter(|s| !s.is_empty());
        let raw_url = get(idx_url).map(str::trim).filter(|s| !s.is_empty());

        let mut uri_bad = false;
        let parsed_url = match raw_url {
            Some(u) => match parse_portable_uri(u) {
                Ok(pair) => pair,
                Err(()) => {
                    uri_bad = true;
                    (None, None)
                }
            },
            None => (None, None),
        };
        if uri_bad {
            skipped_uris += 1;
        }

        let (video_id, url) = match raw_id {
            Some(id) if is_safe_opaque_id(id) => {
                let canonical = if is_video_id(id) {
                    Some(canonical_ytm_url(id))
                } else {
                    None
                };
                (Some(id.to_owned()), canonical)
            }
            Some(_) => {
                if !uri_bad {
                    skipped_uris += 1;
                }
                parsed_url
            }
            None => parsed_url,
        };

        if title.trim().is_empty() && video_id.is_none() {
            skipped_entries += 1;
            continue;
        }
        if tracks.len() >= MAX_PLAYLIST_TRACKS {
            return Err(PlaylistIoError::TooManyTracks);
        }
        tracks.push(PortableTrack {
            title,
            artists,
            album,
            duration_seconds,
            video_id,
            url,
        });
    }

    Ok(ImportReport {
        playlist: PortablePlaylist {
            tracks,
            ..PortablePlaylist::default()
        },
        skipped_uris,
        skipped_entries,
    })
}

// ---------------------------------------------------------------------------
// JSON Export & Bounded Streaming Import (exact camelCase parity with src/playlist_export.rs)
// ---------------------------------------------------------------------------

const TOO_MANY_TRACKS_SENTINEL: &str = "__vyn_too_many_tracks__";

fn deserialize_bounded_artists<'de, D>(deserializer: D) -> Result<Vec<String>, D::Error>
where
    D: Deserializer<'de>,
{
    struct ArtistsVisitor;
    impl<'de> Visitor<'de> for ArtistsVisitor {
        type Value = Vec<String>;

        fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            f.write_str("an array of artist names")
        }

        fn visit_seq<A>(self, mut seq: A) -> Result<Self::Value, A::Error>
        where
            A: SeqAccess<'de>,
        {
            let mut out = Vec::new();
            while let Some(name) = seq.next_element::<String>()? {
                if out.len() < MAX_ARTISTS_PER_TRACK {
                    let trimmed = name.trim();
                    if !trimmed.is_empty() {
                        out.push(trimmed.to_owned());
                    }
                }
            }
            Ok(out)
        }
    }
    deserializer.deserialize_seq(ArtistsVisitor)
}

fn deserialize_bounded_tracks<'de, D>(deserializer: D) -> Result<Vec<JsonRow>, D::Error>
where
    D: Deserializer<'de>,
{
    struct TracksVisitor;
    impl<'de> Visitor<'de> for TracksVisitor {
        type Value = Vec<JsonRow>;

        fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            f.write_str("an array of playlist tracks")
        }

        fn visit_seq<A>(self, mut seq: A) -> Result<Self::Value, A::Error>
        where
            A: SeqAccess<'de>,
        {
            let cap = seq.size_hint().unwrap_or(0).min(MAX_PLAYLIST_TRACKS);
            let mut out = Vec::with_capacity(cap);
            while let Some(row) = seq.next_element::<JsonRow>()? {
                if out.len() >= MAX_PLAYLIST_TRACKS {
                    return Err(de::Error::custom(TOO_MANY_TRACKS_SENTINEL));
                }
                out.push(row);
            }
            Ok(out)
        }
    }
    deserializer.deserialize_seq(TracksVisitor)
}

#[derive(Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct JsonRow {
    #[serde(default)]
    position: usize,
    #[serde(default)]
    title: String,
    #[serde(default, deserialize_with = "deserialize_bounded_artists")]
    artists: Vec<String>,
    #[serde(default)]
    album: Option<String>,
    #[serde(default)]
    duration_seconds: Option<u32>,
    #[serde(default)]
    video_id: String,
    #[serde(default)]
    url: String,
}

#[derive(Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct JsonPlaylist {
    #[serde(default)]
    name: String,
    #[serde(default)]
    id: String,
    #[serde(default)]
    description: Option<String>,
    #[serde(default)]
    track_count: usize,
    #[serde(deserialize_with = "deserialize_bounded_tracks")]
    tracks: Vec<JsonRow>,
}

/// Exports a portable playlist to pretty JSON matching Vyn's camelCase export schema.
pub fn export_json(playlist: &PortablePlaylist) -> Result<String, PlaylistIoError> {
    if playlist.tracks.len() > MAX_PLAYLIST_TRACKS {
        return Err(PlaylistIoError::TooManyTracks);
    }
    let rows: Vec<JsonRow> = playlist
        .tracks
        .iter()
        .enumerate()
        .map(|(idx, track)| {
            let (safe_id, safe_url) =
                sanitize_track_identity(track.video_id.as_deref(), track.url.as_deref());
            JsonRow {
                position: idx + 1,
                title: track.title.clone(),
                artists: track
                    .artists
                    .iter()
                    .take(MAX_ARTISTS_PER_TRACK)
                    .cloned()
                    .collect(),
                album: track.album.clone(),
                duration_seconds: track.duration_seconds,
                video_id: safe_id.unwrap_or_default(),
                url: safe_url.unwrap_or_default(),
            }
        })
        .collect();
    let doc = JsonPlaylist {
        name: playlist.name.clone(),
        id: playlist
            .id
            .as_deref()
            .filter(|id| is_safe_opaque_id(id))
            .unwrap_or_default()
            .to_owned(),
        description: playlist.description.clone(),
        track_count: rows.len(),
        tracks: rows,
    };
    serde_json::to_string_pretty(&doc)
        .map_err(|_| PlaylistIoError::MalformedInput("JSON serialization failed"))
}

/// Imports a portable playlist from JSON, aborting immediately if `tracks` exceeds
/// `MAX_PLAYLIST_TRACKS` and stripping any private paths or unsafe URIs.
pub fn import_json(bytes: &[u8]) -> Result<ImportReport, PlaylistIoError> {
    if bytes.len() > MAX_PLAYLIST_IO_BYTES {
        return Err(PlaylistIoError::InputTooLarge);
    }
    let text = std::str::from_utf8(bytes).map_err(|_| PlaylistIoError::InvalidUtf8)?;
    let text = text.strip_prefix('\u{feff}').unwrap_or(text);
    let doc: JsonPlaylist = serde_json::from_str(text).map_err(|err| {
        if err.to_string().contains(TOO_MANY_TRACKS_SENTINEL) {
            PlaylistIoError::TooManyTracks
        } else {
            PlaylistIoError::MalformedInput("invalid JSON playlist schema")
        }
    })?;

    let mut tracks = Vec::with_capacity(doc.tracks.len());
    let mut skipped_uris = 0usize;
    let mut skipped_entries = 0usize;

    for row in doc.tracks {
        let mut uri_bad = false;
        let parsed_url = if row.url.trim().is_empty() {
            (None, None)
        } else {
            match parse_portable_uri(&row.url) {
                Ok(pair) => pair,
                Err(()) => {
                    uri_bad = true;
                    (None, None)
                }
            }
        };
        if uri_bad {
            skipped_uris += 1;
        }
        let raw_id = row.video_id.trim();
        let (video_id, url) = if raw_id.is_empty() {
            parsed_url
        } else if is_safe_opaque_id(raw_id) {
            let canonical = if is_video_id(raw_id) {
                Some(canonical_ytm_url(raw_id))
            } else {
                None
            };
            (Some(raw_id.to_owned()), canonical)
        } else {
            if !uri_bad {
                skipped_uris += 1;
            }
            parsed_url
        };

        let album = row.album.filter(|a| !a.trim().is_empty());

        if row.title.trim().is_empty() && video_id.is_none() {
            skipped_entries += 1;
            continue;
        }
        tracks.push(PortableTrack {
            title: row.title,
            artists: row.artists,
            album,
            duration_seconds: row.duration_seconds,
            video_id,
            url,
        });
    }

    let safe_playlist_id = {
        let trimmed = doc.id.trim();
        (!trimmed.is_empty() && is_safe_opaque_id(trimmed)).then(|| trimmed.to_owned())
    };

    Ok(ImportReport {
        playlist: PortablePlaylist {
            name: doc.name,
            id: safe_playlist_id,
            description: doc.description,
            tracks,
        },
        skipped_uris,
        skipped_entries,
    })
}

// ---------------------------------------------------------------------------
// M3U8 Export & Import (metadata-only, zero local path leakage)
// ---------------------------------------------------------------------------

const META_ONLY_MARKER: &str = "#EXTVYN-META-ONLY";

/// Exports a portable playlist to UTF-8 M3U8 without emitting any private local paths.
pub fn export_m3u8(playlist: &PortablePlaylist) -> Result<String, PlaylistIoError> {
    if playlist.tracks.len() > MAX_PLAYLIST_TRACKS {
        return Err(PlaylistIoError::TooManyTracks);
    }
    let mut out = String::from("#EXTM3U\n");
    let playlist_name = single_line_meta(&playlist.name);
    if !playlist_name.is_empty() {
        out.push_str("#PLAYLIST:");
        out.push_str(&playlist_name);
        out.push('\n');
    }
    for track in &playlist.tracks {
        let dur = track.duration_seconds.map_or(-1_i64, i64::from);
        let title = single_line_meta(&track.title);
        let artists = single_line_meta(&track.artists.join(", "));
        out.push_str("#EXTINF:");
        out.push_str(&dur.to_string());
        out.push(',');
        if artists.is_empty() {
            out.push_str(&title);
        } else {
            out.push_str(&artists);
            out.push_str(" - ");
            out.push_str(&title);
        }
        out.push('\n');
        if let Some(album) = track.album.as_deref().map(single_line_meta)
            && !album.is_empty()
        {
            out.push_str("#EXTALB:");
            out.push_str(&album);
            out.push('\n');
        }
        let (safe_id, safe_url) =
            sanitize_track_identity(track.video_id.as_deref(), track.url.as_deref());
        if let Some(url) = safe_url {
            out.push_str(&url);
            out.push('\n');
        } else if let Some(id) = safe_id {
            out.push_str("urn:vyn:track:");
            out.push_str(&id);
            out.push('\n');
        } else {
            out.push_str(META_ONLY_MARKER);
            out.push('\n');
        }
    }
    Ok(out)
}

#[derive(Default)]
struct PendingExtInf {
    title: String,
    artists: Vec<String>,
    album: Option<String>,
    duration_seconds: Option<u32>,
}

fn parse_extinf_duration(token: &str) -> Option<u32> {
    if let Ok(int_dur) = token.parse::<i64>() {
        return u32::try_from(int_dur).ok();
    }
    if let Ok(flt_dur) = token.parse::<f64>()
        && flt_dur.is_finite()
        && flt_dur >= 0.0
        && flt_dur <= u32::MAX as f64
    {
        return Some(flt_dur.round() as u32);
    }
    None
}

/// Imports an M3U / M3U8 playlist, keeping safe metadata and skipping unknown/private URIs
/// without performing any network request or filesystem read.
pub fn import_m3u8(bytes: &[u8]) -> Result<ImportReport, PlaylistIoError> {
    if bytes.len() > MAX_PLAYLIST_IO_BYTES {
        return Err(PlaylistIoError::InputTooLarge);
    }
    let text = std::str::from_utf8(bytes).map_err(|_| PlaylistIoError::InvalidUtf8)?;
    let text = text.strip_prefix('\u{feff}').unwrap_or(text);

    let mut playlist_name = String::new();
    let mut tracks = Vec::new();
    let mut skipped_uris = 0usize;
    let mut skipped_entries = 0usize;
    let mut pending: Option<PendingExtInf> = None;

    let flush_pending = |pending: &mut Option<PendingExtInf>,
                         tracks: &mut Vec<PortableTrack>,
                         video_id: Option<String>,
                         url: Option<String>|
     -> Result<bool, PlaylistIoError> {
        let meta = pending.take().unwrap_or_default();
        if meta.title.trim().is_empty() && video_id.is_none() {
            return Ok(false);
        }
        if tracks.len() >= MAX_PLAYLIST_TRACKS {
            return Err(PlaylistIoError::TooManyTracks);
        }
        tracks.push(PortableTrack {
            title: meta.title,
            artists: meta.artists,
            album: meta.album,
            duration_seconds: meta.duration_seconds,
            video_id,
            url,
        });
        Ok(true)
    };

    for raw_line in text.lines() {
        let line = raw_line.trim();
        if line.is_empty() || line == "#EXTM3U" {
            continue;
        }
        if let Some(name) = line.strip_prefix("#PLAYLIST:") {
            playlist_name = name.trim().to_owned();
            continue;
        }
        if let Some(rest) = line.strip_prefix("#EXTINF:") {
            if pending.is_some() && !flush_pending(&mut pending, &mut tracks, None, None)? {
                skipped_entries += 1;
            }
            let (dur_part, display) = rest.split_once(',').unwrap_or((rest, ""));
            let dur_token = dur_part.split_whitespace().next().unwrap_or("");
            let duration_seconds = parse_extinf_duration(dur_token);
            let display = display.trim();
            let (artists, title) = if let Some((artist_str, title_str)) = display.split_once(" - ")
            {
                let artists = artist_str
                    .split(',')
                    .map(|a| a.trim().to_owned())
                    .filter(|a| !a.is_empty())
                    .take(MAX_ARTISTS_PER_TRACK)
                    .collect();
                (artists, title_str.trim().to_owned())
            } else {
                (Vec::new(), display.to_owned())
            };
            pending = Some(PendingExtInf {
                title,
                artists,
                album: None,
                duration_seconds,
            });
            continue;
        }
        if let Some(album) = line.strip_prefix("#EXTALB:") {
            let album = album.trim();
            if !album.is_empty()
                && let Some(meta) = pending.as_mut()
            {
                meta.album = Some(album.to_owned());
            }
            continue;
        }
        if line == META_ONLY_MARKER {
            if pending.is_some() && !flush_pending(&mut pending, &mut tracks, None, None)? {
                skipped_entries += 1;
            }
            continue;
        }
        if line.starts_with('#') {
            continue;
        }

        // URI line
        match parse_portable_uri(line) {
            Ok((video_id, url)) => {
                if !flush_pending(&mut pending, &mut tracks, video_id, url)? {
                    skipped_entries += 1;
                }
            }
            Err(()) => {
                skipped_uris += 1;
                if pending.is_some() {
                    if !flush_pending(&mut pending, &mut tracks, None, None)? {
                        skipped_entries += 1;
                    }
                } else {
                    skipped_entries += 1;
                }
            }
        }
    }

    if pending.is_some() && !flush_pending(&mut pending, &mut tracks, None, None)? {
        skipped_entries += 1;
    }

    Ok(ImportReport {
        playlist: PortablePlaylist {
            name: playlist_name,
            id: None,
            description: None,
            tracks,
        },
        skipped_uris,
        skipped_entries,
    })
}

// ---------------------------------------------------------------------------
// Apple Music / iTunes XML Plist Metadata-Only Import (XXE-safe, O(N), zero deps)
// ---------------------------------------------------------------------------

/// Imports track metadata from an Apple Music / iTunes XML `<plist>` export.
/// Drops all `<key>Location</key>` filesystem URIs (incrementing `skipped_uris`), handles
/// XML comments and CDATA cleanly, and rejects `<!ENTITY` / DTD internal subsets.
pub fn import_apple_xml(bytes: &[u8]) -> Result<ImportReport, PlaylistIoError> {
    if bytes.len() > MAX_PLAYLIST_IO_BYTES {
        return Err(PlaylistIoError::InputTooLarge);
    }
    let text = std::str::from_utf8(bytes).map_err(|_| PlaylistIoError::InvalidUtf8)?;
    let text = text.strip_prefix('\u{feff}').unwrap_or(text);
    if contains_ascii_case_insensitive(text, "<!entity") {
        return Err(PlaylistIoError::UnsafeXmlConstruct);
    }

    #[derive(Default)]
    struct DictFrame {
        in_playlist_items: bool,
        pending_key: Option<String>,
        name: Option<String>,
        artist: Option<String>,
        album: Option<String>,
        total_time_ms: Option<u64>,
        has_track_id: bool,
        saw_location: bool,
    }

    let mut stack: Vec<DictFrame> = Vec::new();
    let mut array_key_stack: Vec<Option<String>> = Vec::new();
    let mut tracks = Vec::new();
    let mut playlist_name = String::new();
    let mut skipped_uris = 0usize;
    let mut skipped_entries = 0usize;
    let mut saw_plist = false;
    let mut pos = 0usize;

    while pos < text.len() {
        let Some(lt_rel) = text[pos..].find('<') else {
            break;
        };
        let tag_start = pos + lt_rel;
        let rest = &text[tag_start..];

        // Handle XML comments <!-- ... --> explicitly so inner `>` never terminates early.
        if rest.starts_with("<!--") {
            let Some(end_rel) = rest[4..].find("-->") else {
                return Err(PlaylistIoError::MalformedInput("unterminated XML comment"));
            };
            pos = tag_start + 4 + end_rel + 3;
            continue;
        }
        // Handle stray CDATA outside value tags.
        if rest.starts_with("<![CDATA[") {
            let Some(end_rel) = rest[9..].find("]]>") else {
                return Err(PlaylistIoError::MalformedInput("unterminated XML CDATA"));
            };
            pos = tag_start + 9 + end_rel + 3;
            continue;
        }
        // Processing instruction <? ... ?>
        if rest.starts_with("<?") {
            let Some(end_rel) = rest[2..].find("?>") else {
                return Err(PlaylistIoError::MalformedInput(
                    "unterminated XML processing instruction",
                ));
            };
            pos = tag_start + 2 + end_rel + 2;
            continue;
        }
        // Reject DTD internal subsets (`<!DOCTYPE ... [`) while allowing external public DOCTYPE.
        // Check raw bytes first so non-ASCII tags crossing byte 9 never panic.
        if rest
            .as_bytes()
            .get(..9)
            .is_some_and(|b| b.eq_ignore_ascii_case(b"<!doctype"))
        {
            let Some(gt_rel) = rest.find('>') else {
                return Err(PlaylistIoError::MalformedInput("unterminated XML DOCTYPE"));
            };
            if rest[..gt_rel].contains('[') {
                return Err(PlaylistIoError::UnsafeXmlConstruct);
            }
            pos = tag_start + gt_rel + 1;
            continue;
        }

        let Some(gt_rel) = rest.find('>') else {
            return Err(PlaylistIoError::MalformedInput("unterminated XML tag"));
        };
        let tag_inner = rest[1..gt_rel].trim();
        pos = tag_start + gt_rel + 1;

        if tag_inner.is_empty() || tag_inner.starts_with('!') {
            continue;
        }

        let is_closing = tag_inner.starts_with('/');
        let is_self_closing = !is_closing && tag_inner.ends_with('/');
        let name_slice = tag_inner
            .trim_start_matches('/')
            .trim_end_matches('/')
            .trim();
        let tag_name = name_slice
            .split(|c: char| c.is_ascii_whitespace())
            .next()
            .unwrap_or("");

        if tag_name == "plist" && !is_closing {
            saw_plist = true;
            continue;
        }

        if tag_name == "array" {
            if is_closing {
                let _ = array_key_stack.pop();
            } else if is_self_closing {
                if let Some(frame) = stack.last_mut() {
                    frame.pending_key = None;
                }
            } else {
                let parent_key = stack.last_mut().and_then(|f| f.pending_key.take());
                if array_key_stack.len() >= MAX_XML_DEPTH {
                    return Err(PlaylistIoError::MalformedInput("XML nesting too deep"));
                }
                array_key_stack.push(parent_key);
            }
            continue;
        }

        if tag_name == "dict" {
            if is_closing {
                let Some(frame) = stack.pop() else {
                    return Err(PlaylistIoError::MalformedInput("unmatched </dict>"));
                };
                if frame.saw_location {
                    skipped_uris += 1;
                }
                if frame.in_playlist_items {
                    continue;
                }
                let is_track_dict = frame.has_track_id
                    || frame.artist.is_some()
                    || frame.album.is_some()
                    || frame.total_time_ms.is_some();
                if is_track_dict {
                    if let Some(title) = frame.name.filter(|s| !s.trim().is_empty()) {
                        if tracks.len() >= MAX_PLAYLIST_TRACKS {
                            return Err(PlaylistIoError::TooManyTracks);
                        }
                        let artists = frame
                            .artist
                            .filter(|s| !s.trim().is_empty())
                            .into_iter()
                            .collect();
                        let album = frame.album.filter(|s| !s.trim().is_empty());
                        let duration_seconds = frame
                            .total_time_ms
                            .and_then(|ms| u32::try_from(ms / 1000).ok());
                        tracks.push(PortableTrack {
                            title,
                            artists,
                            album,
                            duration_seconds,
                            video_id: None,
                            url: None,
                        });
                    } else {
                        skipped_entries += 1;
                    }
                } else if playlist_name.is_empty()
                    && let Some(name) = frame.name.filter(|s| !s.trim().is_empty())
                {
                    playlist_name = name;
                }
            } else if is_self_closing {
                if let Some(frame) = stack.last_mut() {
                    frame.pending_key = None;
                }
            } else {
                // Consume the parent dict's pending key before pushing the nested dict.
                if let Some(parent) = stack.last_mut() {
                    parent.pending_key = None;
                }
                if stack.len() >= MAX_XML_DEPTH {
                    return Err(PlaylistIoError::MalformedInput("XML nesting too deep"));
                }
                let in_playlist_items = array_key_stack
                    .last()
                    .and_then(|k| k.as_deref())
                    .is_some_and(|k| k == "Playlist Items");
                stack.push(DictFrame {
                    in_playlist_items,
                    ..DictFrame::default()
                });
            }
            continue;
        }

        if matches!(tag_name, "key" | "string" | "integer") && !is_closing {
            if is_self_closing {
                // Empty self-closing value tag (e.g. `<string/>`, `<key/>`) consumes pending_key.
                if let Some(frame) = stack.last_mut() {
                    frame.pending_key = None;
                }
                continue;
            }
            let (val, next_pos) = read_xml_element_text(text, pos, tag_name)?;
            pos = next_pos;

            if let Some(frame) = stack.last_mut() {
                match tag_name {
                    "key" => {
                        frame.pending_key = Some(val.trim().to_owned());
                    }
                    "string" => {
                        if let Some(key) = frame.pending_key.take() {
                            match key.as_str() {
                                "Name" => frame.name = Some(val),
                                "Artist" => frame.artist = Some(val),
                                "Album" => frame.album = Some(val),
                                "Location" => {
                                    // Never preserve local file:// paths from Apple XML.
                                    if !val.trim().is_empty() {
                                        frame.saw_location = true;
                                    }
                                }
                                _ => {}
                            }
                        }
                    }
                    "integer" => {
                        if let Some(key) = frame.pending_key.take() {
                            let trimmed = val.trim();
                            match key.as_str() {
                                "Track ID" => frame.has_track_id = true,
                                "Total Time" => {
                                    frame.total_time_ms = trimmed.parse::<u64>().ok();
                                }
                                _ => {}
                            }
                        }
                    }
                    _ => {}
                }
            }
            continue;
        }

        // Any other plist value tag (`<true/>`, `<true />`, `<false/>`, `<date>`, `<real>`, `<data>`)
        // consumes the pending key in the current dict so subsequent keys never shift.
        if !is_closing
            && matches!(tag_name, "true" | "false" | "date" | "real" | "data")
            && let Some(frame) = stack.last_mut()
        {
            frame.pending_key = None;
        }
    }

    if !saw_plist {
        return Err(PlaylistIoError::MalformedInput(
            "missing <plist> root element",
        ));
    }
    if !stack.is_empty() {
        return Err(PlaylistIoError::MalformedInput("unclosed <dict> element"));
    }

    Ok(ImportReport {
        playlist: PortablePlaylist {
            name: playlist_name,
            id: None,
            description: None,
            tracks,
        },
        skipped_uris,
        skipped_entries,
    })
}

/// Reads the decoded text body of `<tag_name>...</tag_name>`, handling `<![CDATA[...]]>` verbatim
/// (without entity decoding and without terminating early on closing tags inside CDATA) and
/// skipping inline XML comments.
fn read_xml_element_text(
    text: &str,
    start: usize,
    tag_name: &str,
) -> Result<(String, usize), PlaylistIoError> {
    let mut out = String::new();
    let mut pos = start;
    while pos < text.len() {
        let Some(lt_rel) = text[pos..].find('<') else {
            return Err(PlaylistIoError::MalformedInput("unclosed XML value tag"));
        };
        if lt_rel > 0 {
            out.push_str(&decode_xml_entities(&text[pos..pos + lt_rel]));
        }
        let tag_pos = pos + lt_rel;
        let rest = &text[tag_pos..];

        if rest.starts_with("<![CDATA[") {
            let Some(end_rel) = rest[9..].find("]]>") else {
                return Err(PlaylistIoError::MalformedInput("unterminated XML CDATA"));
            };
            // Copy CDATA verbatim (strip NUL/illegal XML control chars only).
            for ch in rest[9..9 + end_rel].chars() {
                if is_safe_xml_char(ch) {
                    out.push(ch);
                }
            }
            pos = tag_pos + 9 + end_rel + 3;
            continue;
        }
        if rest.starts_with("<!--") {
            let Some(end_rel) = rest[4..].find("-->") else {
                return Err(PlaylistIoError::MalformedInput("unterminated XML comment"));
            };
            pos = tag_pos + 4 + end_rel + 3;
            continue;
        }
        let Some(gt_rel) = rest.find('>') else {
            return Err(PlaylistIoError::MalformedInput("unterminated XML tag"));
        };
        let inner = rest[1..gt_rel].trim();
        if let Some(closing) = inner.strip_prefix('/')
            && closing.trim() == tag_name
        {
            return Ok((out, tag_pos + gt_rel + 1));
        }
        return Err(PlaylistIoError::MalformedInput(
            "unexpected nested tag inside XML value element",
        ));
    }
    Err(PlaylistIoError::MalformedInput("unclosed XML value tag"))
}

fn contains_ascii_case_insensitive(haystack: &str, needle: &str) -> bool {
    let h = haystack.as_bytes();
    let n = needle.as_bytes();
    if n.is_empty() || n.len() > h.len() {
        return false;
    }
    h.windows(n.len()).any(|w| w.eq_ignore_ascii_case(n))
}

#[inline]
fn is_safe_xml_char(ch: char) -> bool {
    let c = ch as u32;
    matches!(c, 0x09 | 0x0A | 0x0D | 0x20..=0xD7FF | 0xE000..=0xFFFD | 0x10000..=0x10FFFF)
}

/// Strictly O(N) XML entity decoder (caps `;` scan to `MAX_XML_ENTITY_BYTES` bytes per `&`)
/// and filters out NUL / illegal XML 1.0 control characters.
fn decode_xml_entities(input: &str) -> String {
    if !input.contains('&') {
        return input.chars().filter(|&c| is_safe_xml_char(c)).collect();
    }
    let mut out = String::with_capacity(input.len());
    let mut rest = input;
    while let Some(amp) = rest.find('&') {
        for ch in rest[..amp].chars() {
            if is_safe_xml_char(ch) {
                out.push(ch);
            }
        }
        let after = &rest[amp + 1..];
        // Bound `;` search to MAX_XML_ENTITY_BYTES (on a valid UTF-8 boundary) for O(N) worst case.
        let mut scan_limit = after.len().min(MAX_XML_ENTITY_BYTES);
        while scan_limit > 0 && !after.is_char_boundary(scan_limit) {
            scan_limit -= 1;
        }
        if let Some(semi) = after[..scan_limit].find(';') {
            let entity = &after[..semi];
            let decoded = match entity {
                "amp" => Some(Some('&')),
                "lt" => Some(Some('<')),
                "gt" => Some(Some('>')),
                "quot" => Some(Some('"')),
                "apos" => Some(Some('\'')),
                _ => entity.strip_prefix('#').and_then(|num| {
                    let code = if let Some(hex) = num.strip_prefix(['x', 'X']) {
                        u32::from_str_radix(hex, 16).ok()?
                    } else {
                        num.parse::<u32>().ok()?
                    };
                    let ch = char::from_u32(code)?;
                    Some(is_safe_xml_char(ch).then_some(ch))
                }),
            };
            if let Some(maybe_ch) = decoded {
                if let Some(ch) = maybe_ch {
                    out.push(ch);
                }
                rest = &after[semi + 1..];
                continue;
            }
        }
        out.push('&');
        rest = after;
    }
    for ch in rest.chars() {
        if is_safe_xml_char(ch) {
            out.push(ch);
        }
    }
    out
}
