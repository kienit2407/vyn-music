//! Device-only playlist, saved and liked metadata. Imported audio stays in the
//! downloads index; history has its own lifecycle. No account, network or audio IO.
use crate::model::{Link, Thumb, Track};
use serde::{Deserialize, Serialize};
use std::{
    collections::{BTreeMap, HashSet},
    fs::File,
    io::{self, Read, Write},
    path::{Path, PathBuf},
};
use uuid::Uuid;

const FILE: &str = "vyn-device-library.json";
const VERSION: u32 = 1;
const MAX_BYTES: u64 = 8 * 1024 * 1024;
const PREFIX: &str = "device-audio-";

/// A device import is keyed by its SHA-256, never by a user-supplied path.
/// The caller must still check that the indexed, authorized local file exists.
pub(super) fn is_imported_id(id: &str) -> bool {
    id.strip_prefix(PREFIX).is_some_and(|hash| {
        hash.len() == 64
            && hash
                .bytes()
                .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
    })
}

/// Metadata ID shape only, not proof of official API provenance or authorization.
pub(super) fn is_youtube_metadata_id(id: &str) -> bool {
    id.len() == 11
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

/// Device playlists store catalog references, not imported files. An empty
/// list is a valid new playlist; one invalid item rejects the entire edit.
pub(super) fn catalog_playlist_tracks(tracks: &[Track]) -> bool {
    tracks.iter().all(|t| is_youtube_metadata_id(&t.id))
}

/// Keep only already-known catalog thumbnail references on the public image
/// CDNs. This is reference validation, not proof of a successful CDN response.
pub(super) fn catalog_artwork(track: &Track) -> Vec<Thumb> {
    if !is_youtube_metadata_id(&track.id) {
        return Vec::new();
    }
    let mut seen = HashSet::new();
    track
        .thumbs
        .iter()
        .filter_map(|thumb| {
            if !(1..=4096).contains(&thumb.width) || !(1..=4096).contains(&thumb.height) {
                return None;
            }
            let url = public_thumbnail(&track.id, &thumb.url)?;
            seen.insert(url.clone()).then_some(Thumb {
                url,
                width: thumb.width,
                height: thumb.height,
            })
        })
        .take(4)
        .collect()
}

fn public_thumbnail(video_id: &str, url: &str) -> Option<String> {
    if url.len() > 1024
        || !url.is_ascii()
        || url
            .bytes()
            .any(|b| b.is_ascii_control() || b.is_ascii_whitespace())
        || url.contains(['#', '%', '@', '\\'])
    {
        return None;
    }
    // Video thumbnails have a public static path. Only the supplied same-video
    // path is accepted. Public image transformation parameters are not persisted.
    for host in ["https://i.ytimg.com/", "https://i9.ytimg.com/"] {
        if let Some(rest) = url.strip_prefix(host) {
            let (path, query) = rest
                .split_once('?')
                .map_or((rest, None), |(p, q)| (p, Some(q)));
            if query.is_some_and(|q| {
                !q.split('&').all(|param| {
                    param.split_once('=').is_some_and(|(key, val)| {
                        matches!(key, "sqp" | "rs")
                            && !val.is_empty()
                            && val.len() <= 512
                            && val.bytes().all(|b| {
                                b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'+' | b'=')
                            })
                    })
                })
            }) {
                return None;
            }
            let mut parts = path.split('/');
            let kind = parts.next()?;
            if parts.next()? != video_id {
                return None;
            }
            let (name, ext) = parts.next()?.split_once('.')?;
            if parts.next().is_some()
                || !matches!((kind, ext), ("vi", "jpg") | ("vi_webp", "webp"))
                || !matches!(
                    name,
                    "default"
                        | "mqdefault"
                        | "hqdefault"
                        | "sddefault"
                        | "maxresdefault"
                        | "hq720"
                        | "0"
                        | "1"
                        | "2"
                        | "3"
                )
            {
                return None;
            }
            return Some(format!("{host}{path}"));
        }
    }
    // The album-art CDN uses a single opaque image identifier and optional resize
    // options, not nested account/photo paths or query parameters.
    for host in [
        "https://lh3.googleusercontent.com/",
        "https://yt3.googleusercontent.com/",
        "https://yt3.ggpht.com/",
    ] {
        if let Some(rest) = url.strip_prefix(host) {
            let (asset, options) = rest
                .split_once('=')
                .map_or((rest, None), |(a, o)| (a, Some(o)));
            let lower = asset.to_ascii_lowercase();
            if asset.is_empty()
                || asset.len() > 800
                || !asset
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_'))
                || [
                    "access_token",
                    "auth",
                    "oauth",
                    "private",
                    "credential",
                    "secret",
                    "token",
                ]
                .into_iter()
                .any(|prefix| lower.starts_with(prefix))
                || options.is_some_and(|opts| {
                    opts.is_empty() || opts.len() > 100 || !opts.split('-').all(resize_option)
                })
            {
                return None;
            }
            return Some(url.to_owned());
        }
    }
    None
}

fn resize_option(option: &str) -> bool {
    if matches!(
        option,
        "p" | "c" | "k" | "no" | "rj" | "rw" | "nu" | "fo" | "mo"
    ) {
        return true;
    }
    if let Some(color) = option.strip_prefix("c0x") {
        return color.len() == 8 && color.bytes().all(|b| b.is_ascii_hexdigit());
    }
    if let Some((key, value)) = option.split_at_checked(1) {
        return matches!(key, "w" | "h" | "s" | "l")
            && !value.is_empty()
            && value.bytes().all(|b| b.is_ascii_digit())
            && value
                .parse::<u32>()
                .is_ok_and(|n| (1..=4096).contains(&n) && (key != "l" || n <= 100));
    }
    false
}

fn valid_id(id: &str) -> bool {
    is_imported_id(id) || is_youtube_metadata_id(id)
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub(super) struct Playlist {
    pub id: String,
    pub title: String,
    pub description: String,
    /// Unique stable track IDs in user order, not row offsets.
    pub tracks: Vec<String>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct Disk {
    version: u32,
    #[serde(default)]
    revision: u64,
    playlists: Vec<Playlist>,
    tracks: BTreeMap<String, Track>,
    saved: Vec<String>,
    liked: Vec<String>,
}

impl Default for Disk {
    fn default() -> Self {
        Self {
            version: VERSION,
            revision: 0,
            playlists: Vec::new(),
            tracks: BTreeMap::new(),
            saved: Vec::new(),
            liked: Vec::new(),
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum LoadError {
    Corrupt,
    UnsupportedVersion,
    Unavailable,
}

#[derive(Clone, Debug, Eq, PartialEq, Hash, Ord, PartialOrd)]
pub(super) enum GroupKey {
    ArtistId(String),
    ArtistName(String),
    AlbumId(String),
    AlbumName(String, Vec<GroupKey>),
}

#[derive(Clone, Debug, PartialEq)]
pub(super) struct Group {
    pub key: GroupKey,
    pub title: String,
    pub tracks: Vec<Track>,
}

pub(super) struct DeviceLibrary {
    path: PathBuf,
    data: Disk,
    error: Option<LoadError>,
}

impl DeviceLibrary {
    pub(super) fn load(dir: &Path) -> Self {
        let path = dir.join(FILE);
        let (data, error) = match load(&path) {
            Ok(data) => (data, None),
            Err(e) => (Disk::default(), Some(e)),
        };
        Self { path, data, error }
    }

    /// Never replace unreadable or newer-format data with an empty library.
    pub(super) fn load_error(&self) -> Option<LoadError> {
        self.error
    }

    /// Changes only after a successful durable edit and survives reopening.
    pub(super) fn revision(&self) -> u64 {
        self.data.revision
    }

    pub(super) fn saved_ids(&self) -> &[String] {
        &self.data.saved
    }

    pub(super) fn liked_ids(&self) -> &[String] {
        &self.data.liked
    }

    pub(super) fn playlists(&self) -> &[Playlist] {
        &self.data.playlists
    }

    pub(super) fn playlist(&self, id: &str) -> Option<&Playlist> {
        self.data.playlists.iter().find(|p| p.id == id)
    }

    pub(super) fn playlist_tracks(&self, id: &str) -> Vec<Track> {
        self.playlist(id)
            .map_or_else(Vec::new, |p| self.tracks(&p.tracks))
    }

    /// Catalog projection of the playlist. Legacy import memberships stay on disk.
    pub(super) fn playlist_catalog_tracks(&self, id: &str) -> Vec<Track> {
        self.playlist_tracks(id)
            .into_iter()
            .filter(|t| is_youtube_metadata_id(&t.id))
            .collect()
    }

    /// Separate legacy local projection, including references whose audio is missing.
    pub(super) fn playlist_imported_tracks(&self, id: &str) -> Vec<Track> {
        self.playlist_tracks(id)
            .into_iter()
            .filter(|t| is_imported_id(&t.id))
            .collect()
    }

    /// Repair old metadata-only entries from a caller's already loaded tracks.
    /// Match exact IDs; do not add membership, query a service or overwrite
    /// existing artwork. One batch/one atomic write, none when nothing changed.
    pub(super) fn hydrate_catalog_artwork(&mut self, known: &[Track]) -> io::Result<usize> {
        let mut repair = BTreeMap::new();
        for track in known {
            if self
                .data
                .tracks
                .get(&track.id)
                .is_some_and(|old| old.thumbs.is_empty())
                && !repair.contains_key(&track.id)
            {
                let thumbs = catalog_artwork(track);
                if !thumbs.is_empty() {
                    repair.insert(track.id.clone(), thumbs);
                }
            }
        }
        if repair.is_empty() {
            return Ok(0);
        }
        let count = repair.len();
        self.change(|d| {
            for (id, thumbs) in repair {
                if let Some(track) = d.tracks.get_mut(&id) {
                    track.thumbs = thumbs;
                }
            }
            Ok(count)
        })
    }

    pub(super) fn saved(&self) -> Vec<Track> {
        self.tracks(&self.data.saved)
    }

    pub(super) fn liked(&self) -> Vec<Track> {
        self.tracks(&self.data.liked)
    }

    pub(super) fn is_saved(&self, id: &str) -> bool {
        self.data.saved.iter().any(|i| i == id)
    }

    pub(super) fn is_liked(&self, id: &str) -> bool {
        self.data.liked.iter().any(|i| i == id)
    }

    pub(super) fn create_playlist(
        &mut self,
        title: &str,
        description: &str,
        tracks: &[Track],
    ) -> io::Result<String> {
        if !catalog_playlist_tracks(tracks) {
            return Err(invalid());
        }
        let (title, description) = playlist_text(title, description)?;
        let id = Uuid::new_v4().to_string();
        self.change(|d| {
            let tracks = d.remember(tracks)?;
            d.playlists.push(Playlist {
                id: id.clone(),
                title,
                description,
                tracks,
            });
            Ok(id)
        })
    }

    pub(super) fn edit_playlist(
        &mut self,
        id: &str,
        title: &str,
        description: &str,
    ) -> io::Result<()> {
        let (title, description) = playlist_text(title, description)?;
        self.change(|d| {
            let p = d.playlist_mut(id)?;
            p.title = title;
            p.description = description;
            Ok(())
        })
    }

    pub(super) fn delete_playlist(&mut self, id: &str) -> io::Result<()> {
        self.change(|d| {
            let index = d
                .playlists
                .iter()
                .position(|p| p.id == id)
                .ok_or_else(missing)?;
            d.playlists.remove(index);
            Ok(())
        })
    }

    /// From the catalog screen, deleting a playlist must not remove the
    /// legacy imported collection the user cannot see there.
    pub(super) fn delete_catalog_playlist(&mut self, id: &str) -> io::Result<()> {
        self.change(|d| {
            let index = d
                .playlists
                .iter()
                .position(|p| p.id == id)
                .ok_or_else(missing)?;
            let p = &mut d.playlists[index];
            if p.tracks.iter().any(|id| is_imported_id(id)) {
                p.tracks.retain(|id| !is_youtube_metadata_id(id));
            } else {
                d.playlists.remove(index);
            }
            Ok(())
        })
    }

    pub(super) fn add_tracks(&mut self, id: &str, tracks: &[Track]) -> io::Result<()> {
        if !catalog_playlist_tracks(tracks) {
            return Err(invalid());
        }
        self.change(|d| {
            let new = d.remember(tracks)?;
            let p = d.playlist_mut(id)?;
            // An old import-only collection is not a catalog destination.
            if !p.tracks.is_empty() && !p.tracks.iter().any(|id| is_youtube_metadata_id(id)) {
                return Err(invalid());
            }
            let mut present: HashSet<_> = p.tracks.iter().cloned().collect();
            p.tracks
                .extend(new.into_iter().filter(|id| present.insert(id.clone())));
            Ok(())
        })
    }

    pub(super) fn remove_track(&mut self, playlist: &str, track: &str) -> io::Result<()> {
        self.change(|d| {
            let p = d.playlist_mut(playlist)?;
            let index = p
                .tracks
                .iter()
                .position(|id| id == track)
                .ok_or_else(missing)?;
            p.tracks.remove(index);
            Ok(())
        })
    }

    /// `to` is the final index after removal, not a gap in the old order.
    pub(super) fn move_track(&mut self, playlist: &str, track: &str, to: usize) -> io::Result<()> {
        self.change(|d| {
            let p = d.playlist_mut(playlist)?;
            let from = p
                .tracks
                .iter()
                .position(|id| id == track)
                .ok_or_else(missing)?;
            if to >= p.tracks.len() {
                return Err(invalid());
            }
            let id = p.tracks.remove(from);
            p.tracks.insert(to, id);
            Ok(())
        })
    }

    /// Move within the catalog projection, keeping legacy imported members
    /// in their exact original slots (the old full-list API stays unchanged).
    pub(super) fn move_catalog_track(
        &mut self,
        playlist: &str,
        track: &str,
        to: usize,
    ) -> io::Result<()> {
        self.change(|d| {
            let p = d.playlist_mut(playlist)?;
            let slots: Vec<_> = p
                .tracks
                .iter()
                .enumerate()
                .filter_map(|(i, id)| is_youtube_metadata_id(id).then_some(i))
                .collect();
            if to >= slots.len() {
                return Err(invalid());
            }
            let from = slots
                .iter()
                .position(|&i| p.tracks[i] == track)
                .ok_or_else(missing)?;
            let mut catalog: Vec<_> = slots.iter().map(|&i| p.tracks[i].clone()).collect();
            let id = catalog.remove(from);
            catalog.insert(to, id);
            for (i, id) in slots.into_iter().zip(catalog) {
                p.tracks[i] = id;
            }
            Ok(())
        })
    }

    pub(super) fn set_saved(&mut self, tracks: &[Track], saved: bool) -> io::Result<()> {
        self.change(|d| {
            let ids = if saved {
                d.remember(tracks)?
            } else {
                track_ids(tracks)?
            };
            set_membership(&mut d.saved, ids, saved);
            Ok(())
        })
    }

    pub(super) fn set_liked(&mut self, track: &Track, liked: bool) -> io::Result<()> {
        self.set_liked_many(std::slice::from_ref(track), liked)
    }

    pub(super) fn set_liked_many(&mut self, tracks: &[Track], liked: bool) -> io::Result<()> {
        self.change(|d| {
            let ids = if liked {
                d.remember(tracks)?
            } else {
                track_ids(tracks)?
            };
            set_membership(&mut d.liked, ids, liked);
            Ok(())
        })
    }

    /// Imported tracks come from the existing index, not another persisted copy.
    /// A title shared by different artist(s) is not assumed to be the same album.
    pub(super) fn albums(&self, imported: &[Track]) -> Vec<Group> {
        self.groups(imported, true)
    }

    pub(super) fn artists(&self, imported: &[Track]) -> Vec<Group> {
        self.groups(imported, false)
    }

    fn tracks(&self, ids: &[String]) -> Vec<Track> {
        ids.iter()
            .filter_map(|id| self.data.tracks.get(id).cloned())
            .collect()
    }

    fn groups(&self, imported: &[Track], albums: bool) -> Vec<Group> {
        let mut seen = HashSet::new();
        let tracks = self
            .data
            .references()
            .filter_map(|id| self.data.tracks.get(id).cloned())
            .chain(
                imported
                    .iter()
                    .filter(|t| is_imported_id(&t.id))
                    .map(metadata),
            )
            .filter(|t| seen.insert(t.id.clone()));
        let mut groups: BTreeMap<GroupKey, Group> = BTreeMap::new();
        for track in tracks {
            let keys = if albums {
                track
                    .album
                    .as_ref()
                    .map(|album| {
                        let key = album.id.as_ref().map_or_else(
                            || {
                                GroupKey::AlbumName(
                                    album.name.to_lowercase(),
                                    track.artists.iter().map(artist_key).collect(),
                                )
                            },
                            |id| GroupKey::AlbumId(id.clone()),
                        );
                        vec![(key, album.name.clone())]
                    })
                    .unwrap_or_default()
            } else {
                track
                    .artists
                    .iter()
                    .map(|a| (artist_key(a), a.name.clone()))
                    .collect()
            };
            let mut seen = HashSet::new();
            for (key, title) in keys {
                if title.is_empty() || !seen.insert(key.clone()) {
                    continue;
                }
                let g = groups.entry(key.clone()).or_insert_with(|| Group {
                    key,
                    title,
                    tracks: Vec::new(),
                });
                g.tracks.push(track.clone());
            }
        }
        let mut groups: Vec<_> = groups.into_values().collect();
        groups.sort_by(|a, b| {
            a.title
                .to_lowercase()
                .cmp(&b.title.to_lowercase())
                .then(a.key.cmp(&b.key))
        });
        groups
    }

    fn change<T>(&mut self, edit: impl FnOnce(&mut Disk) -> io::Result<T>) -> io::Result<T> {
        if self.error.is_some() {
            return Err(io::Error::new(
                io::ErrorKind::InvalidData,
                "device library could not be read",
            ));
        }
        let mut next = self.data.clone();
        let result = edit(&mut next)?;
        next.prune();
        if next == self.data {
            return Ok(result);
        }
        next.revision = next.revision.checked_add(1).ok_or_else(invalid)?;
        let bytes = serde_json::to_vec(&next).map_err(io::Error::other)?;
        if bytes.len() as u64 > MAX_BYTES {
            return Err(io::Error::new(
                io::ErrorKind::StorageFull,
                "device library size limit",
            ));
        }
        let dir = self.path.parent().ok_or_else(invalid)?;
        // Fully write a private same-directory file before publishing it. A
        // failed write/rename leaves both the current UI and old file intact.
        let mut tmp = tempfile::NamedTempFile::new_in(dir)?;
        tmp.write_all(&bytes)?;
        tmp.as_file().sync_all()?;
        tmp.persist(&self.path).map_err(|e| e.error)?;
        self.data = next;
        Ok(result)
    }
}

impl Disk {
    fn references(&self) -> impl Iterator<Item = &String> {
        self.saved
            .iter()
            .chain(&self.liked)
            .chain(self.playlists.iter().flat_map(|p| &p.tracks))
    }

    fn prune(&mut self) {
        let refs: HashSet<String> = self.references().cloned().collect();
        self.tracks.retain(|id, _| refs.contains(id));
    }

    fn playlist_mut(&mut self, id: &str) -> io::Result<&mut Playlist> {
        self.playlists
            .iter_mut()
            .find(|p| p.id == id)
            .ok_or_else(missing)
    }

    fn remember(&mut self, tracks: &[Track]) -> io::Result<Vec<String>> {
        let ids = track_ids(tracks)?;
        for track in tracks {
            let t = metadata(track);
            // A sparse later catalog result must not erase already-known metadata.
            self.tracks
                .entry(t.id.clone())
                .and_modify(|old| {
                    let mut t = t.clone();
                    if t.title.is_empty() {
                        t.title.clone_from(&old.title);
                    }
                    if t.artists.is_empty() {
                        t.artists.clone_from(&old.artists);
                    }
                    if t.album.is_none() {
                        t.album.clone_from(&old.album);
                    }
                    if t.duration.is_none() {
                        t.duration = old.duration;
                    }
                    if t.track_nr.is_none() {
                        t.track_nr = old.track_nr;
                    }
                    if t.thumbs.is_empty() {
                        t.thumbs.clone_from(&old.thumbs);
                    }
                    *old = t;
                })
                .or_insert(t);
        }
        Ok(ids)
    }

    fn valid(&self) -> bool {
        let mut playlists = HashSet::new();
        let refs = |v: &[String]| {
            let mut seen = HashSet::new();
            v.iter()
                .all(|id| seen.insert(id) && self.tracks.contains_key(id))
        };
        self.tracks
            .iter()
            .all(|(id, t)| valid_id(id) && *id == t.id && *t == metadata(t))
            && refs(&self.saved)
            && refs(&self.liked)
            && self.playlists.iter().all(|p| {
                Uuid::parse_str(&p.id).is_ok_and(|id| id.to_string() == p.id)
                    && playlists.insert(&p.id)
                    && playlist_text(&p.title, &p.description)
                        .is_ok_and(|(t, d)| t == p.title && d == p.description)
                    && refs(&p.tracks)
            })
            && self.references().collect::<HashSet<_>>().len() == self.tracks.len()
    }
}

fn load(path: &Path) -> Result<Disk, LoadError> {
    let file = match File::open(path) {
        Ok(f) => f,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(Disk::default()),
        Err(_) => return Err(LoadError::Unavailable),
    };
    let mut bytes = Vec::new();
    file.take(MAX_BYTES + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| LoadError::Unavailable)?;
    if bytes.len() as u64 > MAX_BYTES {
        return Err(LoadError::Corrupt);
    }
    let data: Disk = serde_json::from_slice(&bytes).map_err(|_| LoadError::Corrupt)?;
    if data.version != VERSION {
        return Err(LoadError::UnsupportedVersion);
    }
    if !data.valid() {
        return Err(LoadError::Corrupt);
    }
    Ok(data)
}

fn playlist_text(title: &str, description: &str) -> io::Result<(String, String)> {
    let title = title.trim();
    let description = description.trim();
    if title.is_empty()
        || title.chars().count() > 256
        || title.chars().any(char::is_control)
        || description.chars().count() > 4096
        || description
            .chars()
            .any(|c| c.is_control() && !matches!(c, '\n' | '\t' | '\r'))
    {
        return Err(invalid());
    }
    Ok((title.to_owned(), description.to_owned()))
}

fn track_ids(tracks: &[Track]) -> io::Result<Vec<String>> {
    let mut seen = HashSet::new();
    let mut ids = Vec::new();
    for t in tracks {
        if !valid_id(&t.id) {
            return Err(invalid());
        }
        if seen.insert(&t.id) {
            ids.push(t.id.clone());
        }
    }
    Ok(ids)
}

fn set_membership(list: &mut Vec<String>, ids: Vec<String>, present: bool) {
    let keys: HashSet<_> = ids.iter().collect();
    list.retain(|id| !keys.contains(id));
    if present {
        list.splice(..0, ids);
    }
}

fn text(s: &str) -> String {
    s.trim()
        .chars()
        .filter(|c| !c.is_control())
        .take(512)
        .collect::<String>()
        .trim()
        .to_owned()
}

fn link(l: &Link) -> Option<Link> {
    let name = text(&l.name);
    if name.is_empty() {
        return None;
    }
    let id =
        l.id.as_ref()
            .filter(|id| {
                !id.is_empty()
                    && id.len() <= 128
                    && id
                        .bytes()
                        .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
            })
            .cloned();
    Some(Link { name, id })
}

/// Store only display/reference metadata and validated public catalog
/// artwork references. No audio/source URL, cookie, filename or account data.
fn metadata(t: &Track) -> Track {
    Track {
        id: t.id.clone(),
        title: text(&t.title),
        artists: t.artists.iter().filter_map(link).take(16).collect(),
        album: t.album.as_ref().and_then(link),
        thumbs: catalog_artwork(t),
        duration: t.duration,
        track_nr: t.track_nr,
        explicit: t.explicit,
        music_video: t.music_video,
        video: t.video,
        ..Track::default()
    }
}

fn artist_key(a: &Link) -> GroupKey {
    a.id.as_ref().map_or_else(
        || GroupKey::ArtistName(a.name.to_lowercase()),
        |id| GroupKey::ArtistId(id.clone()),
    )
}

fn missing() -> io::Error {
    io::Error::new(io::ErrorKind::NotFound, "device library item")
}

fn invalid() -> io::Error {
    io::Error::new(io::ErrorKind::InvalidInput, "invalid device library entry")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn t(id: &str, artist: &str, album: &str) -> Track {
        Track {
            id: id.to_owned(),
            title: format!("Track {id}"),
            artists: vec![Link {
                name: artist.into(),
                id: None,
            }],
            album: Some(Link {
                name: album.into(),
                id: None,
            }),
            ..Track::default()
        }
    }

    #[test]
    fn playlist_crud_dedup_order_and_reload() {
        let dir = tempfile::tempdir().unwrap();
        let dir = dir.path();
        let a = t("fixture0001", "Artist", "Album");
        let b = t("fixture0002", "Artist", "Album");
        let c = t("fixture0003", "Other", "Album");
        let mut lib = DeviceLibrary::load(dir);
        let first = lib
            .create_playlist("  Mix ", "Desc", &[a.clone(), b.clone(), a.clone()])
            .unwrap();
        let second = lib.create_playlist("Mix", "", &[]).unwrap();
        assert_ne!(first, second);
        lib.add_tracks(&first, &[c.clone(), b.clone()]).unwrap();
        lib.move_track(&first, &c.id, 0).unwrap();
        lib.edit_playlist(&first, "New name", "New description")
            .unwrap();
        let mut lib = DeviceLibrary::load(dir);
        assert_eq!(lib.playlist(&first).unwrap().title, "New name");
        assert_eq!(
            lib.playlist_tracks(&first),
            [c.clone(), a.clone(), b.clone()]
        );
        lib.remove_track(&first, &a.id).unwrap();
        assert_eq!(lib.playlist_tracks(&first), [c, b]);
        lib.delete_playlist(&first).unwrap();
        let lib = DeviceLibrary::load(dir);
        assert!(lib.playlist(&first).is_none());
        assert!(lib.playlist(&second).unwrap().tracks.is_empty());
        assert!(lib.data.tracks.is_empty());
    }

    #[test]
    fn membership_independent_and_metadata_is_minimal() {
        let dir = tempfile::tempdir().unwrap();
        let dir = dir.path();
        let mut a = t("fixture0001", "Artist", "Album");
        a.thumbs.push(crate::model::Thumb {
            url: "https://example.invalid/private-path".into(),
            width: 5,
            height: 5,
        });
        a.stands_for = Some("unused".into());
        let b = t("fixture0002", "Artist", "Album");
        let mut lib = DeviceLibrary::load(dir);
        lib.set_saved(&[a.clone(), b.clone()], true).unwrap();
        lib.set_liked(&a, true).unwrap();
        lib.set_saved(&[a.clone()], false).unwrap();
        let mut lib = DeviceLibrary::load(dir);
        assert!(lib.is_liked(&a.id));
        assert!(!lib.is_saved(&a.id));
        assert_eq!(lib.liked_ids(), [a.id.as_str()]);
        assert_eq!(lib.saved_ids(), [b.id.as_str()]);
        let revision = lib.revision();
        assert_eq!(revision, 3);
        lib.set_liked(&a, true).unwrap();
        assert_eq!(lib.revision(), revision);
        assert!(is_youtube_metadata_id(&a.id));
        assert!(!is_youtube_metadata_id(&format!(
            "{PREFIX}{}",
            "0".repeat(64)
        )));
        assert_eq!(lib.saved(), [b]);
        assert!(lib.liked()[0].thumbs.is_empty());
        assert!(lib.liked()[0].stands_for.is_none());
        let raw = std::fs::read_to_string(dir.join(FILE)).unwrap();
        assert!(!raw.contains("example.invalid") && !raw.contains("unused"));
        lib.set_liked(&a, false).unwrap();
        let reopened = DeviceLibrary::load(dir);
        assert!(!reopened.is_liked(&a.id));
        assert_eq!(reopened.revision(), revision + 1);
    }

    #[test]
    fn derives_groups_without_duplicate_ref_or_same_title_album_collision() {
        let dir = tempfile::tempdir().unwrap();
        let a = t("fixture0001", "Alice", "Greatest");
        let b = t("fixture0002", "Bob", "Greatest");
        let c = t(&format!("{PREFIX}{}", "a".repeat(64)), "alice", "Greatest");
        let invalid = t("not-a-valid-import", "Nobody", "Other");
        let mut lib = DeviceLibrary::load(dir.path());
        lib.set_saved(&[a.clone(), b.clone()], true).unwrap();
        lib.set_liked(&a, true).unwrap();
        lib.create_playlist("mix", "", &[a]).unwrap();
        // Other local-library memberships remain supported and separate from playlists.
        lib.set_saved(std::slice::from_ref(&c), true).unwrap();
        let imports = [c.clone(), invalid];
        let albums = lib.albums(&imports);
        assert_eq!(albums.len(), 2);
        assert_eq!(albums.iter().map(|g| g.tracks.len()).sum::<usize>(), 3);
        let artists = lib.artists(&imports);
        assert_eq!(artists.len(), 2);
        assert_eq!(artists[0].tracks.len(), 2);
        assert!(is_imported_id(&c.id));
        assert!(!is_imported_id("device-audio-../file.mp3"));
    }

    #[test]
    fn missing_audio_ref_retained_and_invalid_transactions_leave_file_unchanged() {
        let dir = tempfile::tempdir().unwrap();
        let dir = dir.path();
        let imported = t(&format!("{PREFIX}{}", "0".repeat(64)), "A", "B");
        let id = legacy_playlist(dir, std::slice::from_ref(&imported));
        let mut lib = DeviceLibrary::load(dir);
        let before = std::fs::read(dir.join(FILE)).unwrap();
        assert!(lib.add_tracks(&id, &[t("fixture0001", "", "")]).is_err());
        let invalid_track = t("../unsafe", "", "");
        assert!(
            lib.add_tracks(&id, &[t("fixture0001", "", ""), invalid_track])
                .is_err()
        );
        assert!(lib.move_track(&id, &imported.id, 5).is_err());
        assert!(lib.edit_playlist(&id, " ", "").is_err());
        assert!(
            lib.set_liked_many(&[t("fixture0001", "", ""), t("../unsafe", "", "")], true)
                .is_err()
        );
        assert!(!lib.is_liked("fixture0001"));
        assert_eq!(std::fs::read(dir.join(FILE)).unwrap(), before);
        assert_eq!(DeviceLibrary::load(dir).playlist_tracks(&id), [imported]);
    }

    /// Construct a synthetic v1 file from before the catalog-only restriction.
    /// No real local file, account or device records are accessed.
    fn legacy_playlist(dir: &Path, tracks: &[Track]) -> String {
        let mut d = Disk::default();
        let id = Uuid::new_v4().to_string();
        let tracks = d.remember(tracks).unwrap();
        d.playlists.push(Playlist {
            id: id.clone(),
            title: "Legacy".into(),
            description: String::new(),
            tracks,
        });
        assert!(d.valid());
        std::fs::write(dir.join(FILE), serde_json::to_vec(&d).unwrap()).unwrap();
        id
    }

    fn thumb(url: &str) -> Thumb {
        Thumb {
            url: url.into(),
            width: 120,
            height: 120,
        }
    }

    #[test]
    fn catalog_artwork_accepts_only_bounded_public_reference_shapes() {
        let mut a = t("fixture0001", "Artist", "Album");
        a.thumbs = [
            "https://lh3.googleusercontent.com/qLhu6P=w120-h120-l90-rj",
            "https://i.ytimg.com/vi/fixture0001/hq720.jpg?sqp=public-transform&rs=public-transform",
            "https://yt3.ggpht.com/JzRduI=s88-c-k-c0x00ffffff-no-rj",
            "https://yt3.googleusercontent.com/abc",
            "https://lh3.googleusercontent.com/abc=w240-h240",
            "https://lh3.googleusercontent.com/abc?token=secret",
        ]
        .map(thumb)
        .into();
        let safe = catalog_artwork(&a);
        assert_eq!(safe.len(), 4);
        assert_eq!(safe[1].url, "https://i.ytimg.com/vi/fixture0001/hq720.jpg");
        a.thumbs = [
            "http://lh3.googleusercontent.com/qLhu6P=w120-h120",
            "https://lh3.googleusercontent.com.evil.invalid/qLhu6P=w120-h120",
            "https://name:secret@lh3.googleusercontent.com/qLhu6P=w120-h120",
            "https://lh3.googleusercontent.com:443/qLhu6P=w120-h120",
            "https://lh3.googleusercontent.com/a-/private-profile",
            "https://lh3.googleusercontent.com/qLhu6P?access_token=secret",
            "https://lh3.googleusercontent.com/qLhu6P=w120-h120#frag",
            "https://lh3.googleusercontent.com/token-secret=w120-h120",
            "https://lh3.googleusercontent.com/qLhu6P=auth-secret",
            "https://i.ytimg.com/vi/other000001/hq720.jpg",
            "https://i.ytimg.com/vi/fixture0001/hq720.jpg?access_token=secret",
            "https://i.ytimg.com/vi/fixture0001/../hq720.jpg",
            "file:///private/cover.jpg",
        ]
        .map(thumb)
        .into();
        let mut oversized = thumb("https://lh3.googleusercontent.com/qLhu6P=w120-h120");
        oversized.width = 4097;
        a.thumbs.push(oversized);
        assert!(catalog_artwork(&a).is_empty());
        a.id = format!("{PREFIX}{}", "b".repeat(64));
        a.thumbs = vec![thumb("https://lh3.googleusercontent.com/qLhu6P=w120-h120")];
        assert!(catalog_artwork(&a).is_empty());
    }

    #[test]
    fn old_empty_art_is_repaired_by_exact_known_id_once_and_survives_sparse_edits() {
        let dir = tempfile::tempdir().unwrap();
        let dir = dir.path();
        let a = t("fixture0001", "A", "Album");
        let b = t("fixture0002", "B", "Album");
        let mut lib = DeviceLibrary::load(dir);
        let id = lib
            .create_playlist("Catalog", "", &[a.clone(), b.clone()])
            .unwrap();
        let mut lib = DeviceLibrary::load(dir);
        assert_eq!(lib.load_error(), None);
        let prior = lib.revision();
        let mut known = a.clone();
        known.thumbs = vec![thumb(
            "https://lh3.googleusercontent.com/qLhu6P=w120-h120-l90-rj",
        )];
        let mut unknown = t("fixture0003", "C", "Album");
        unknown.thumbs = known.thumbs.clone();
        let mut invalid = b.clone();
        invalid.thumbs = vec![thumb(
            "https://lh3.googleusercontent.com/qLhu6P?auth=secret",
        )];
        assert_eq!(
            lib.hydrate_catalog_artwork(&[invalid, unknown, known.clone()])
                .unwrap(),
            1
        );
        assert_eq!(lib.revision(), prior + 1);
        assert_eq!(lib.hydrate_catalog_artwork(&[known.clone()]).unwrap(), 0);
        assert_eq!(lib.revision(), prior + 1);
        lib.add_tracks(&id, std::slice::from_ref(&a)).unwrap();
        let reopened = DeviceLibrary::load(dir);
        let tracks = reopened.playlist_catalog_tracks(&id);
        assert_eq!(tracks.len(), 2);
        assert_eq!(tracks[0].thumbs, known.thumbs);
        assert!(tracks[1].thumbs.is_empty());
        assert!(!reopened.data.tracks.contains_key("fixture0003"));
    }

    #[test]
    fn new_playlists_and_adds_are_atomic_catalog_only() {
        let dir = tempfile::tempdir().unwrap();
        let dir = dir.path();
        let a = t("fixture0001", "A", "Album");
        let b = t("fixture0002", "B", "Album");
        let imported = t(&format!("{PREFIX}{}", "b".repeat(64)), "Local", "Album");
        let invalid = t("../unsafe", "", "");
        let mut lib = DeviceLibrary::load(dir);
        let id = lib.create_playlist("Catalog", "", &[]).unwrap();
        lib.add_tracks(&id, &[a.clone(), a.clone()]).unwrap();
        let before = std::fs::read(dir.join(FILE)).unwrap();
        let revision = lib.revision();
        for tracks in [
            vec![imported.clone()],
            vec![b.clone(), imported],
            vec![b.clone(), invalid],
        ] {
            assert!(!catalog_playlist_tracks(&tracks));
            assert!(lib.create_playlist("Rejected", "", &tracks).is_err());
            assert!(lib.add_tracks(&id, &tracks).is_err());
            assert_eq!(lib.revision(), revision);
            assert_eq!(std::fs::read(dir.join(FILE)).unwrap(), before);
        }
        let reopened = DeviceLibrary::load(dir);
        assert_eq!(reopened.playlist_catalog_tracks(&id), [a]);
        assert!(reopened.playlist_imported_tracks(&id).is_empty());
        assert_eq!(reopened.playlists().len(), 1);
    }

    #[test]
    fn legacy_mixed_playlist_projects_reorders_and_deletes_without_losing_import_refs() {
        let dir = tempfile::tempdir().unwrap();
        let dir = dir.path();
        let a = t("fixture0001", "A", "Album");
        let b = t("fixture0002", "B", "Album");
        let c = t("fixture0003", "C", "Album");
        let imported = t(&format!("{PREFIX}{}", "c".repeat(64)), "Local", "Album");
        let id = legacy_playlist(dir, &[a.clone(), imported.clone(), b.clone()]);
        let before = std::fs::read(dir.join(FILE)).unwrap();
        let mut lib = DeviceLibrary::load(dir);
        assert_eq!(lib.load_error(), None);
        assert_eq!(lib.playlist_catalog_tracks(&id), [a.clone(), b.clone()]);
        assert_eq!(lib.playlist_imported_tracks(&id), [imported.clone()]);
        // Reading the projections must not migrate/rewrite the original disk.
        assert_eq!(std::fs::read(dir.join(FILE)).unwrap(), before);
        lib.add_tracks(&id, std::slice::from_ref(&c)).unwrap();
        lib.move_catalog_track(&id, &c.id, 0).unwrap();
        assert_eq!(
            lib.playlist_tracks(&id),
            [c, imported.clone(), a.clone(), b.clone()]
        );
        assert!(lib.move_catalog_track(&id, &imported.id, 0).is_err());
        lib.remove_track(&id, &b.id).unwrap();
        lib.set_liked(&a, true).unwrap();
        lib.delete_catalog_playlist(&id).unwrap();
        let reopened = DeviceLibrary::load(dir);
        assert_eq!(reopened.playlist(&id).unwrap().title, "Legacy");
        assert!(reopened.playlist_catalog_tracks(&id).is_empty());
        assert_eq!(reopened.playlist_imported_tracks(&id), [imported]);
        assert!(reopened.is_liked(&a.id)); // unrelated membership untouched
    }

    #[test]
    fn corrupt_or_unknown_version_never_overwritten() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join(FILE);
        for (bytes, error) in [
            (b"bad json".to_vec(), LoadError::Corrupt),
            (
                serde_json::to_vec(&Disk {
                    version: 999,
                    ..Disk::default()
                })
                .unwrap(),
                LoadError::UnsupportedVersion,
            ),
        ] {
            std::fs::write(&path, &bytes).unwrap();
            let mut lib = DeviceLibrary::load(dir.path());
            assert_eq!(lib.load_error(), Some(error));
            assert!(lib.create_playlist("Preserve file", "", &[]).is_err());
            assert_eq!(std::fs::read(&path).unwrap(), bytes);
        }
    }

    #[test]
    fn failed_persist_does_not_publish_change() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join(FILE);
        let mut lib = DeviceLibrary::load(dir.path());
        // Force an atomic rename failure without touching any real user file.
        std::fs::create_dir(&path).unwrap();
        assert!(lib.create_playlist("Not saved", "", &[]).is_err());
        assert!(lib.playlists().is_empty());
        assert_eq!(std::fs::read_dir(dir.path()).unwrap().count(), 1);
    }
}
