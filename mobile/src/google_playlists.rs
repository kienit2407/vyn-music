//! Official YouTube Data API: owned playlist metadata and explicit user-authorized edits.
//! Bearers are scoped to the operation, never stored in App or logged.
use crate::model::{Link, Thumb, Track};
use serde_json::{Value, json};
use std::{collections::HashSet, sync::Arc, time::Duration};

#[derive(Clone)]
pub struct Playlist {
    pub id: String,
    pub title: String,
    pub thumbs: Vec<Thumb>,
    pub count: u64,
    pub description: String,
    pub privacy: Privacy,
    pub default_language: Option<String>,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Privacy {
    #[default]
    Private,
    Unlisted,
    Public,
}
impl Privacy {
    fn from_api(value: &str) -> Self {
        match value {
            "public" => Self::Public,
            "unlisted" => Self::Unlisted,
            _ => Self::Private,
        }
    }
    fn api(self) -> &'static str {
        match self {
            Self::Private => "private",
            Self::Unlisted => "unlisted",
            Self::Public => "public",
        }
    }
    pub fn label(self) -> &'static str {
        match self {
            Self::Private => crate::tr!("dialog-private"),
            Self::Unlisted => crate::tr!("dialog-unlisted"),
            Self::Public => crate::tr!("dialog-public"),
        }
    }
}

#[derive(Clone, Debug, Default)]
pub struct Draft {
    pub title: String,
    pub description: String,
    pub privacy: Privacy,
}
impl Draft {
    pub fn valid(&self) -> bool {
        let title = self.title.trim();
        !title.is_empty()
            && title.chars().count() <= 150
            && self.description.chars().count() <= 5000
    }
}
impl Playlist {
    pub fn draft(&self) -> Draft {
        Draft {
            title: self.title.clone(),
            description: self.description.clone(),
            privacy: self.privacy,
        }
    }
}
#[derive(Clone)]
pub struct Item {
    pub id: String,
    pub track: Track,
    pub playlist_id: Option<String>,
    pub position: Option<u32>,
}

/// A complete, unfiltered API order is mandatory for a positional write.
/// The membership id is unique even when the same video appears twice.
pub fn reorder_snapshot(items:&[Item],playlist:&str,count:u64)->Option<Vec<(String,String)>> {
    if count != items.len() as u64 || items.len()>5000 || items.len()<2 {return None;}
    let mut seen=HashSet::new();
    items.iter().enumerate().map(|(i,item)| {
        if item.playlist_id.as_deref()!=Some(playlist) || item.position!=Some(i as u32)
            || item.id.is_empty() || !valid_video_id(&item.track.id) || !seen.insert(item.id.as_str()) {return None;}
        Some((item.id.clone(),item.track.id.clone()))
    }).collect()
}
pub fn reordered_snapshot(expected:&[(String,String)],from:u32,to:u32)->Option<Vec<(String,String)>> {
    if from==to || from as usize>=expected.len() || to as usize>=expected.len(){return None;}
    let mut next=expected.to_vec();
    let row=next.remove(from as usize);
    next.insert(to as usize,row);
    Some(next)
}

#[derive(Clone)]
pub enum Mutation {
    Create {
        draft: Draft,
        videos: Vec<String>,
    },
    Edit {
        playlist: Playlist,
        draft: Draft,
    },
    Delete {
        playlist_id: String,
    },
    Add {
        playlist_id: String,
        videos: Vec<String>,
    },
    Remove {
        playlist_id: String,
        item_id: String,
    },
    Move {
        playlist_id: String,
        item_id: String,
        video_id: String,
        from: u32,
        to: u32,
        expected: Vec<(String,String)>,
    },
}
impl Mutation {
    pub fn target(&self) -> Option<&str> {
        match self {
            Self::Create { .. } => None,
            Self::Edit { playlist, .. } => Some(&playlist.id),
            Self::Delete { playlist_id }
            | Self::Add { playlist_id, .. }
            | Self::Remove { playlist_id, .. }
            | Self::Move { playlist_id, .. } => Some(playlist_id),
        }
    }
    pub fn valid(&self) -> bool {
        self.target().is_none_or(|id| !id.is_empty())
            && match self {
                Self::Create { draft, videos } => draft.valid() && valid_videos(videos),
                Self::Edit { draft, .. } => draft.valid(),
                Self::Delete { .. } => true,
                Self::Add { videos, .. } => !videos.is_empty() && valid_videos(videos),
                Self::Remove { item_id, .. } => !item_id.is_empty(),
                Self::Move { item_id,video_id,from,to,expected,.. } =>
                    !item_id.is_empty() && valid_video_id(video_id) && expected.len()<=5000
                    && expected.get(*from as usize).is_some_and(|(item,video)| item==item_id && video==video_id)
                    && reordered_snapshot(expected,*from,*to).is_some(),
            }
    }
}
pub fn valid_video_id(id: &str) -> bool {
    id.len() == 11
        && id
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || c == b'-' || c == b'_')
}
fn valid_videos(ids: &[String]) -> bool {
    ids.len() <= 50 && ids.iter().all(|id| valid_video_id(id))
}

#[derive(Clone, Debug)]
pub struct WriteReport {
    pub done: usize,
    pub total: usize,
    pub skipped: usize,
    pub error: Option<Error>,
}
impl WriteReport {
    pub fn denied(error: Error) -> Self {
        Self {
            done: 0,
            total: 1,
            skipped: 0,
            error: Some(error),
        }
    }
}

#[derive(Clone, Default)]
pub struct Library {
    pub lists: Option<Arc<Vec<Playlist>>>,
    pub selected: Option<Playlist>,
    pub tracks: Option<Arc<Vec<Item>>>,
    pub loading: bool,
    pub error: Option<Error>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Error {
    Access,
    Failed,
}

pub enum Content {
    Lists(Vec<Playlist>),
    Tracks(Vec<Item>),
}

fn thumbnails(snippet: &Value) -> Vec<Thumb> {
    snippet["thumbnails"]
        .as_object()
        .into_iter()
        .flat_map(|v| v.values())
        .filter_map(|t| {
            let url = t["url"].as_str()?.strip_prefix("https://")?;
            Some(Thumb {
                url: format!("https://{url}"),
                width: t["width"].as_u64()?.try_into().ok()?,
                height: t["height"].as_u64()?.try_into().ok()?,
            })
        })
        .collect()
}

fn playlist(item: &Value) -> Option<Playlist> {
    let snippet = &item["snippet"];
    Some(Playlist {
        id: item["id"].as_str()?.to_owned(),
        title: snippet["title"].as_str()?.to_owned(),
        thumbs: thumbnails(snippet),
        count: item["contentDetails"]["itemCount"].as_u64().unwrap_or(0),
        description: snippet["description"]
            .as_str()
            .unwrap_or_default()
            .to_owned(),
        privacy: Privacy::from_api(item["status"]["privacyStatus"].as_str().unwrap_or_default()),
        default_language: snippet["defaultLanguage"].as_str().map(str::to_owned),
    })
}

fn track(item: &Value) -> Option<Item> {
    let snippet = &item["snippet"];
    let id = snippet["resourceId"]["videoId"].as_str()?;
    if id.is_empty() || item["status"]["privacyStatus"] == "privacyStatusUnspecified" {
        return None;
    }
    let title = snippet["title"].as_str()?;
    if matches!(title, "Deleted video" | "Private video")
        && snippet["videoOwnerChannelTitle"].is_null()
    {
        return None;
    }
    let item_id = item["id"].as_str()?.to_owned();
    if item_id.is_empty() {
        return None;
    }
    Some(Item {
        id: item_id,
        playlist_id: snippet["playlistId"].as_str().map(str::to_owned),
        position: (snippet["resourceId"]["kind"]=="youtube#video")
            .then(||snippet["position"].as_u64().and_then(|p|u32::try_from(p).ok())).flatten(),
        track: Track {
            id: id.to_owned(),
            title: title.to_owned(),
            thumbs: thumbnails(snippet),
            artists: snippet["videoOwnerChannelTitle"]
                .as_str()
                .map(|name| Link {
                    name: name.to_owned(),
                    id: snippet["videoOwnerChannelId"].as_str().map(str::to_owned),
                })
                .into_iter()
                .collect(),
            video: true,
            ..Track::default()
        },
    })
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct VideoMetadata {
    pub views: Option<u64>,
    pub likes: Option<u64>,
    pub published_day: Option<String>,
}

fn parse_video_metadata(body: &Value, video: &str) -> Option<VideoMetadata> {
    let item = body["items"].as_array()?.iter().find(|v| v["id"].as_str() == Some(video))?;
    let count = |key: &str| item["statistics"][key].as_str()?.parse::<u64>().ok();
    let published_day = item["snippet"]["publishedAt"].as_str()
        .and_then(|stamp| {
            let day = stamp.get(..10)?;
            let bytes = day.as_bytes();
            if bytes[4] != b'-' || bytes[7] != b'-' || stamp.as_bytes().get(10) != Some(&b'T')
                || !bytes.iter().enumerate().all(|(i, b)| i == 4 || i == 7 || b.is_ascii_digit()) {
                return None;
            }
            let month = day[5..7].parse::<u8>().ok()?;
            let date = day[8..10].parse::<u8>().ok()?;
            ((1..=12).contains(&month) && (1..=31).contains(&date)).then(|| day.to_owned())
        });
    Some(VideoMetadata { views: count("viewCount"), likes: count("likeCount"), published_day })
}

/// An explicit Song Info request. No metadata or access token is persisted.
pub(crate) fn video_metadata(token: &str, video: &str, current: impl Fn() -> bool) -> Option<VideoMetadata> {
    if token.is_empty() || !crate::jam::is_video_id(video) || !current() { return None; }
    let rt = tokio::runtime::Builder::new_current_thread().enable_all().build().ok()?;
    rt.block_on(async {
        let client = reqwest::Client::builder().redirect(reqwest::redirect::Policy::none())
            .timeout(Duration::from_secs(12)).build().ok()?;
        if !current() { return None; }
        let body: Value = client.get("https://youtube.googleapis.com/youtube/v3/videos")
            .query(&[("part", "snippet,statistics"), ("id", video),
                ("fields", "items(id,snippet(publishedAt),statistics(viewCount,likeCount))")])
            .bearer_auth(token).send().await.ok()?.error_for_status().ok()?.json().await.ok()?;
        if !current() { return None; }
        parse_video_metadata(&body, video)
    })
}

#[cfg(test)]
mod video_metadata_tests {
    use super::*;
    #[test]
    fn only_matching_optional_fields_are_shown() {
        let body = json!({"items":[
            {"id":"abcdefghijk","snippet":{"publishedAt":"2026-12-01T01:00:00Z"},"statistics":{"viewCount":"123","likeCount":"0"}},
            {"id":"lmnopqrstuv","statistics":{"viewCount":"999","likeCount":"wrong"}}
        ]});
        assert_eq!(parse_video_metadata(&body,"abcdefghijk"),Some(VideoMetadata{views:Some(123),likes:Some(0),published_day:Some("2026-12-01".into())}));
        assert_eq!(parse_video_metadata(&body,"lmnopqrstuv"),Some(VideoMetadata{views:Some(999),likes:None,published_day:None}));
        assert_eq!(parse_video_metadata(&body,"another-id"),None);
        assert_eq!(parse_video_metadata(&json!({"items":[]}),"abcdefghijk"),None);
    }
}

pub fn fetch(
    token: String,
    id: Option<String>,
    current: impl Fn() -> bool,
) -> Result<Content, Error> {
    let rt = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|_| Error::Failed)?;
    rt.block_on(async {
        let client = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .timeout(Duration::from_secs(20))
            .build()
            .map_err(|_| Error::Failed)?;
        let mut lists = Vec::new();
        let mut tracks = Vec::new();
        let mut seen = HashSet::new();
        let mut next = String::new();
        while current() {
            let mut request = if let Some(id) = &id {
                client
                    .get("https://youtube.googleapis.com/youtube/v3/playlistItems")
                    .query(&[("part", "snippet,status"), ("playlistId", id.as_str())])
            } else {
                client
                    .get("https://youtube.googleapis.com/youtube/v3/playlists")
                    .query(&[("part", "snippet,contentDetails,status"), ("mine", "true")])
            };
            if !next.is_empty() {
                request = request.query(&[("pageToken", &next)]);
            }
            let response = request
                .query(&[("maxResults", "50")])
                .bearer_auth(&token)
                .send()
                .await
                .map_err(|_| Error::Failed)?;
            if response.status() == reqwest::StatusCode::UNAUTHORIZED {
                return Err(Error::Access);
            }
            let ok = response.status().is_success();
            let page: Value = response.json().await.map_err(|_| Error::Failed)?;
            if !ok {
                return Err(
                    if page["error"]["errors"][0]["reason"] == "insufficientPermissions" {
                        Error::Access
                    } else {
                        Error::Failed
                    },
                );
            }
            let items = page["items"].as_array().ok_or(Error::Failed)?;
            if id.is_some() {
                tracks.extend(items.iter().filter_map(track));
            } else {
                lists.extend(items.iter().filter_map(playlist));
            }
            let Some(key) = page["nextPageToken"].as_str().filter(|s| !s.is_empty()) else {
                return Ok(if id.is_some() {
                    Content::Tracks(tracks)
                } else {
                    Content::Lists(lists)
                });
            };
            next = key.to_owned();
            if !seen.insert(next.clone()) {
                return Err(Error::Failed);
            }
        }
        Err(Error::Failed)
    })
}

// Request specifications are pure and independently tested; only the native
// write-consent callback can supply the ephemeral bearer to execute them.
struct Call {
    method: reqwest::Method,
    path: &'static str,
    query: Vec<(&'static str, String)>,
    body: Option<Value>,
}
fn playlist_body(draft: &Draft, existing: Option<&Playlist>) -> Value {
    let mut snippet = json!({"title":draft.title.trim(), "description":draft.description});
    if let Some(lang) = existing.and_then(|p| p.default_language.as_ref()) {
        snippet["defaultLanguage"] = json!(lang);
    }
    let mut body = json!({"snippet":snippet, "status":{"privacyStatus":draft.privacy.api()}});
    if let Some(p) = existing {
        body["id"] = json!(p.id);
    }
    body
}
fn create_call(draft: &Draft) -> Call {
    Call {
        method: reqwest::Method::POST,
        path: "playlists",
        query: vec![("part", "snippet,status".into())],
        body: Some(playlist_body(draft, None)),
    }
}
fn edit_call(playlist: &Playlist, draft: &Draft) -> Call {
    Call {
        method: reqwest::Method::PUT,
        path: "playlists",
        query: vec![("part", "snippet,status".into())],
        body: Some(playlist_body(draft, Some(playlist))),
    }
}
fn delete_call(path: &'static str, id: &str) -> Call {
    Call {
        method: reqwest::Method::DELETE,
        path,
        query: vec![("id", id.to_owned())],
        body: None,
    }
}
fn add_call(playlist_id: &str, video_id: &str) -> Call {
    Call {
        method: reqwest::Method::POST,
        path: "playlistItems",
        query: vec![("part", "snippet".into())],
        body: Some(
            json!({"snippet":{"playlistId":playlist_id,"resourceId":{"kind":"youtube#video","videoId":video_id}}}),
        ),
    }
}
// Official playlistItems.update: only snippet is replaced, so existing
// contentDetails.note is not touched. Always specify the absolute position.
fn move_call(playlist_id:&str,item_id:&str,video_id:&str,position:u32)->Call {
    Call {method:reqwest::Method::PUT,path:"playlistItems",
        query:vec![("part","snippet".into())],
        body:Some(json!({"id":item_id,"snippet":{"playlistId":playlist_id,
            "resourceId":{"kind":"youtube#video","videoId":video_id},"position":position}}))}
}
async fn execute(client: &reqwest::Client, token: &str, call: Call) -> Result<Value, Error> {
    let mut request = client
        .request(
            call.method,
            format!("https://youtube.googleapis.com/youtube/v3/{}", call.path),
        )
        .query(&call.query)
        .bearer_auth(token);
    if let Some(body) = call.body {
        request = request.json(&body);
    }
    let response = request.send().await.map_err(|_| Error::Failed)?;
    let status = response.status();
    if status == reqwest::StatusCode::UNAUTHORIZED {
        return Err(Error::Access);
    }
    if !status.is_success() {
        let body = response.json::<Value>().await.unwrap_or_default();
        return Err(
            if body["error"]["errors"][0]["reason"] == "insufficientPermissions" {
                Error::Access
            } else {
                Error::Failed
            },
        );
    }
    if status == reqwest::StatusCode::NO_CONTENT {
        return Ok(Value::Null);
    }
    response.json().await.map_err(|_| Error::Failed)
}

/// Each requested change is submitted at most once. A partial result or
/// ambiguous network failure is surfaced; never silently retry a write.
pub fn mutate(token: &str, mutation: &Mutation, current: impl Fn() -> bool) -> WriteReport {
    if token.is_empty() || !mutation.valid() || !current() {
        return WriteReport::denied(Error::Access);
    }
    if let Mutation::Move {playlist_id,expected,..}=mutation {
        // Re-read official membership before any positional write. A stale
        // order, missing/deleted item or concurrent change cancels the request.
        let count=match fetch(token.to_owned(),None,&current) {
            Ok(Content::Lists(lists))=>lists.into_iter().find(|p|p.id==*playlist_id).map(|p|p.count),
            Err(error)=>return WriteReport::denied(error),
            _=>None,
        };
        if count!=Some(expected.len() as u64) {return WriteReport::denied(Error::Failed);}
        match fetch(token.to_owned(),Some(playlist_id.clone()),&current) {
            Ok(Content::Tracks(items)) if reorder_snapshot(&items,playlist_id,expected.len() as u64).as_ref()==Some(expected)=>{},
            Err(error)=>return WriteReport::denied(error),
            _=>return WriteReport::denied(Error::Failed),
        }
    }
    let total = match mutation {
        Mutation::Create { videos, .. } => 1 + videos.len(),
        Mutation::Add { videos, .. } => videos.len(),
        _ => 1,
    };
    let mut report = WriteReport {
        done: 0,
        total,
        skipped: 0,
        error: None,
    };
    // Read current membership before adding. Avoid adding the same video twice
    // accidentally, including repeated IDs within a bulk selection.
    let existing = if let Mutation::Add { playlist_id, .. } = mutation {
        match fetch(token.to_owned(), Some(playlist_id.clone()), &current) {
            Ok(Content::Tracks(items)) => items.into_iter().map(|item| item.track.id).collect(),
            Err(error) => {
                report.error = Some(error);
                return report;
            }
            Ok(_) => {
                report.error = Some(Error::Failed);
                return report;
            }
        }
    } else {
        HashSet::new()
    };
    let rt = match tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
    {
        Ok(rt) => rt,
        Err(_) => {
            report.error = Some(Error::Failed);
            return report;
        }
    };
    rt.block_on(async {
        let client = match reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .timeout(Duration::from_secs(20))
            .build()
        {
            Ok(client) => client,
            Err(_) => {
                report.error = Some(Error::Failed);
                return;
            }
        };
        let result = async {
            if !current() {
                return Err(Error::Access);
            }
            let (target, videos) = match mutation {
                Mutation::Create { draft, videos } => {
                    let body = execute(&client, token, create_call(draft)).await?;
                    report.done += 1;
                    let id = body["id"]
                        .as_str()
                        .filter(|id| !id.is_empty())
                        .ok_or(Error::Failed)?
                        .to_owned();
                    (id, videos.as_slice())
                }
                Mutation::Add {
                    playlist_id,
                    videos,
                } => (playlist_id.clone(), videos.as_slice()),
                Mutation::Edit { playlist, draft } => {
                    execute(&client, token, edit_call(playlist, draft)).await?;
                    report.done += 1;
                    return Ok(());
                }
                Mutation::Delete { playlist_id } => {
                    execute(&client, token, delete_call("playlists", playlist_id)).await?;
                    report.done += 1;
                    return Ok(());
                }
                Mutation::Move {playlist_id,item_id,video_id,to,..} => {
                    let body=execute(&client,token,move_call(playlist_id,item_id,video_id,*to)).await?;
                    if body["id"].as_str()!=Some(item_id.as_str())
                        || body["snippet"]["playlistId"].as_str()!=Some(playlist_id.as_str())
                        || body["snippet"]["resourceId"]["videoId"].as_str()!=Some(video_id.as_str())
                        || body["snippet"]["position"].as_u64()!=Some(u64::from(*to)) {
                        return Err(Error::Failed);
                    }
                    report.done+=1;
                    return Ok(());
                }
                Mutation::Remove { item_id, .. } => {
                    // Never use videoId: two occurrences may be separate rows.
                    execute(&client, token, delete_call("playlistItems", item_id)).await?;
                    report.done += 1;
                    return Ok(());
                }
            };
            let mut seen = existing;
            for id in videos {
                if !current() {
                    return Err(Error::Access);
                }
                if !seen.insert(id.clone()) {
                    report.skipped += 1;
                    continue;
                }
                execute(&client, token, add_call(&target, id)).await?;
                report.done += 1;
            }
            Ok::<(), Error>(())
        }
        .await;
        report.error = result.err();
    });
    report
}

// Optional device-library copy uses only these official metadata reads and
// private-playlist create/add operations under the existing V4 bearer.
use crate::library_sync::{self, Candidate, CopyApi, CopyReport, CopyStatus, OwnerKey, Preview};

fn parse_channel_owner(body: &Value) -> Option<OwnerKey> {
    let items = body["items"].as_array()?;
    // Never infer a channel from an email or choose among multiple channels.
    if items.len() != 1
        || body["nextPageToken"]
            .as_str()
            .is_some_and(|s| !s.is_empty())
    {
        return None;
    }
    OwnerKey::from_channel(items[0]["id"].as_str()?)
}

async fn copy_get(
    client: &reqwest::Client,
    token: &str,
    resource: &'static str,
    query: &[(&str, &str)],
) -> Result<Value, Error> {
    let response = client
        .get(format!(
            "https://youtube.googleapis.com/youtube/v3/{resource}"
        ))
        .query(query)
        .bearer_auth(token)
        .send()
        .await
        .map_err(|_| Error::Failed)?;
    if response.status() == reqwest::StatusCode::UNAUTHORIZED {
        return Err(Error::Access);
    }
    if !response.status().is_success() {
        return Err(Error::Failed);
    }
    response.json().await.map_err(|_| Error::Failed)
}
fn copy_client() -> Result<reqwest::Client, Error> {
    reqwest::Client::builder()
        .redirect(reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(20))
        .build()
        .map_err(|_| Error::Failed)
}
fn copy_runtime() -> Result<tokio::runtime::Runtime, Error> {
    tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|_| Error::Failed)
}
async fn read_channel(client: &reqwest::Client, token: &str) -> Result<OwnerKey, Error> {
    let value = copy_get(
        client,
        token,
        "channels",
        &[("part", "id"), ("mine", "true")],
    )
    .await?;
    parse_channel_owner(&value).ok_or(Error::Access)
}
pub(crate) fn channel_owner(token: &str, current: impl Fn() -> bool) -> Result<OwnerKey, Error> {
    if token.is_empty() || !current() {
        return Err(Error::Access);
    }
    let rt = copy_runtime()?;
    let cli = copy_client()?;
    let owner = rt.block_on(read_channel(&cli, token))?;
    if !current() {
        return Err(Error::Access);
    }
    Ok(owner)
}
pub(crate) fn verify_device_copy(
    token: &str,
    candidate: Candidate,
    dir: &std::path::Path,
    current: impl Fn() -> bool,
) -> Result<Preview, Error> {
    if token.is_empty() || !current() {
        return Err(Error::Access);
    }
    let rt = copy_runtime()?;
    let cli = copy_client()?;
    let confirmed = rt.block_on(async {
        if read_channel(&cli, token).await? != *candidate.owner() || !current() {
            return Err(Error::Access);
        }
        // This request just verifies existence/visibility of selected video IDs.
        // The candidate's title, local ID, paths and other local metadata are never sent.
        if candidate.ids().is_empty() {
            return Ok(HashSet::new());
        }
        let joined = candidate.ids().join(",");
        let body = copy_get(
            &cli,
            token,
            "videos",
            &[("part", "id"), ("id", joined.as_str())],
        )
        .await?;
        let items = body["items"].as_array().ok_or(Error::Failed)?;
        if !current() {
            return Err(Error::Access);
        }
        Ok(items
            .iter()
            .filter_map(|v| v["id"].as_str())
            .filter(|id| {
                candidate
                    .ids()
                    .iter()
                    .any(|expected| expected.as_str() == *id)
            })
            .map(str::to_owned)
            .collect::<HashSet<_>>())
    })?;
    Ok(candidate.verify(&confirmed, dir))
}

struct OfficialCopy<'a, F> {
    token: &'a str,
    owner: &'a OwnerKey,
    client: reqwest::Client,
    runtime: tokio::runtime::Runtime,
    current: F,
}
impl<F: Fn() -> bool> CopyApi for OfficialCopy<'_, F> {
    fn owner(&mut self) -> Result<OwnerKey, ()> {
        if !(self.current)() {
            return Err(());
        }
        self.runtime
            .block_on(read_channel(&self.client, self.token))
            .map_err(|_| ())
    }
    fn create_private(&mut self, title: &str) -> Result<String, ()> {
        if !(self.current)() {
            return Err(());
        }
        let draft = Draft {
            title: title.to_owned(),
            description: String::new(),
            privacy: Privacy::Private,
        };
        if !draft.valid() {
            return Err(());
        }
        let body = self
            .runtime
            .block_on(execute(&self.client, self.token, create_call(&draft)))
            .map_err(|_| ())?;
        // If the response is incomplete or unexpected, the POST is ambiguous.
        // The caller has already journaled its intent and cannot retry blindly.
        if body["status"]["privacyStatus"].as_str() != Some("private")
            || body["snippet"]["channelId"]
                .as_str()
                .and_then(OwnerKey::from_channel)
                .as_ref()
                != Some(self.owner)
        {
            return Err(());
        }
        body["id"]
            .as_str()
            .filter(|id| !id.is_empty())
            .map(str::to_owned)
            .ok_or(())
    }
    fn membership(&mut self, owner: &OwnerKey, playlist: &str) -> Result<HashSet<String>, ()> {
        if !(self.current)() || owner != self.owner {
            return Err(());
        }
        self.runtime.block_on(async {
            // This is a persisted remote ID from a confirmed Create response, not
            // name matching. Verify ownership and exact privacy again before insert.
            let body = copy_get(
                &self.client,
                self.token,
                "playlists",
                &[("part", "snippet,status"), ("id", playlist)],
            )
            .await
            .map_err(|_| ())?;
            let items = body["items"].as_array().ok_or(())?;
            if items.len() != 1
                || items[0]["id"].as_str() != Some(playlist)
                || items[0]["status"]["privacyStatus"].as_str() != Some("private")
                || items[0]["snippet"]["channelId"]
                    .as_str()
                    .and_then(OwnerKey::from_channel)
                    .as_ref()
                    != Some(owner)
            {
                return Err(());
            }
            let mut existing = HashSet::new();
            let mut seen = HashSet::new();
            let mut page = String::new();
            while (self.current)() {
                let mut query = vec![
                    ("part", "snippet"),
                    ("playlistId", playlist),
                    ("maxResults", "50"),
                ];
                if !page.is_empty() {
                    query.push(("pageToken", page.as_str()));
                }
                let body = copy_get(&self.client, self.token, "playlistItems", &query)
                    .await
                    .map_err(|_| ())?;
                let items = body["items"].as_array().ok_or(())?;
                // Read every membership ID, even when title is private/deleted;
                // the normal display decoder intentionally filters unavailable rows.
                for item in items {
                    if let Some(id) = item["snippet"]["resourceId"]["videoId"].as_str() {
                        if valid_video_id(id) {
                            existing.insert(id.to_owned());
                        }
                    }
                }
                let Some(next) = body["nextPageToken"].as_str().filter(|x| !x.is_empty()) else {
                    return Ok(existing);
                };
                page = next.to_owned();
                if !seen.insert(page.clone()) {
                    return Err(());
                }
            }
            Err(())
        })
    }
    fn add(&mut self, playlist: &str, video: &str) -> Result<(), ()> {
        if !(self.current)() || !valid_video_id(video) {
            return Err(());
        }
        let body = self
            .runtime
            .block_on(execute(&self.client, self.token, add_call(playlist, video)))
            .map_err(|_| ())?;
        if body["id"].as_str().is_none_or(str::is_empty)
            || body["snippet"]["resourceId"]["videoId"].as_str() != Some(video)
        {
            return Err(());
        }
        Ok(())
    }
}
pub(crate) fn copy_device_playlist(
    token: &str,
    preview: &Preview,
    dir: &std::path::Path,
    current: impl Fn() -> bool,
) -> CopyReport {
    if token.is_empty() || !current() {
        return CopyReport::from(preview, CopyStatus::Denied);
    }
    let Ok(runtime) = copy_runtime() else {
        return CopyReport::from(preview, CopyStatus::Failed);
    };
    let Ok(client) = copy_client() else {
        return CopyReport::from(preview, CopyStatus::Failed);
    };
    let mut api = OfficialCopy {
        token,
        owner: preview.owner(),
        client,
        runtime,
        current: &current,
    };
    library_sync::copy(&mut api, dir, preview, &current)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn copy_channel_identity_is_exact_and_unambiguous() {
        let id = format!("UC{}", "a".repeat(22));
        assert!(parse_channel_owner(&json!({"items":[{"id":id.clone()}]})).is_some());
        assert!(
            parse_channel_owner(&json!({"items":[{"id":id.clone()}],"nextPageToken":"next"}))
                .is_none()
        );
        assert!(
            parse_channel_owner(&json!({"items":[{"id":id.clone()},{"id":id.clone()}]})).is_none()
        );
        assert!(parse_channel_owner(&json!({"items":[{"id":"bad"}]})).is_none());
    }
    use serde_json::json;

    #[test]
    fn maps_playlist_and_accepts_only_valid_https_thumbnail_sizes() {
        let item = json!({
            "id": "PL1",
            "snippet": {"title": "Nhạc tối", "thumbnails": {
                "high": {"url": "https://example.org/art", "width": 480, "height": 360},
                "medium": {"url": "http://example.org/art", "width": 320, "height": 180},
                "default": {"url": "https://example.org/art", "width": -1, "height": 90}
            }},
            "contentDetails": {"itemCount": 73}
        });
        let list = playlist(&item).unwrap();
        assert_eq!(list.id, "PL1");
        assert_eq!(list.title, "Nhạc tối");
        assert_eq!(list.count, 73);
        assert_eq!(list.thumbs.len(), 1);
        assert_eq!(list.thumbs[0].width, 480);
        assert!(playlist(&json!({"snippet":{"title":"missing id"}})).is_none());
    }

    #[test]
    fn skips_unavailable_items_but_preserves_order_repeats_and_video_owner() {
        let items = json!([
            {"id":"row-a1","snippet":{"resourceId":{"videoId":"a"}, "title":"First",
                "videoOwnerChannelTitle":"Artist", "videoOwnerChannelId":"UC1"}},
            {"id":"gone","snippet":{"resourceId":{"videoId":"gone"}, "title":"Deleted video"}},
            {"id":"hidden","snippet":{"resourceId":{"videoId":"hidden"}, "title":"Private video"}},
            {"snippet":{"title":"missing id"}},
            {"id":"row-b","snippet":{"resourceId":{"videoId":"b"}, "title":"Second"}},
            {"id":"row-a2","snippet":{"resourceId":{"videoId":"a"}, "title":"First"}}
        ]);
        let tracks: Vec<_> = items.as_array().unwrap().iter().filter_map(track).collect();
        assert_eq!(
            tracks
                .iter()
                .map(|t| t.track.id.as_str())
                .collect::<Vec<_>>(),
            ["a", "b", "a"]
        );
        assert_eq!(tracks[0].track.artists[0].name, "Artist");
        assert_eq!(tracks[0].track.artists[0].id.as_deref(), Some("UC1"));
        assert!(tracks[1].track.artists.is_empty());
        assert_eq!(tracks[0].id, "row-a1");
        assert_eq!(tracks[2].id, "row-a2");
    }
    #[test]
    fn official_write_specs_use_correct_methods_privacy_and_membership_ids() {
        let draft = Draft {
            title: " New list ".into(),
            description: "Description".into(),
            ..Draft::default()
        };
        let create = create_call(&draft);
        assert_eq!(create.method, reqwest::Method::POST);
        assert_eq!(create.path, "playlists");
        let body = create.body.unwrap();
        assert_eq!(body["snippet"]["title"], "New list");
        assert_eq!(body["status"]["privacyStatus"], "private");
        let p = Playlist {
            id: "PL-one".into(),
            title: "old".into(),
            thumbs: vec![],
            count: 1,
            description: "old".into(),
            privacy: Privacy::Unlisted,
            default_language: Some("vi".into()),
        };
        let edit = edit_call(&p, &draft);
        assert_eq!(edit.method, reqwest::Method::PUT);
        let body = edit.body.unwrap();
        assert_eq!(body["id"], "PL-one");
        assert_eq!(body["snippet"]["defaultLanguage"], "vi");
        let add = add_call("PL-one", "AbCdEf123_-");
        assert_eq!(add.method, reqwest::Method::POST);
        assert_eq!(add.path, "playlistItems");
        let body = add.body.unwrap();
        assert_eq!(body["snippet"]["playlistId"], "PL-one");
        assert_eq!(body["snippet"]["resourceId"]["videoId"], "AbCdEf123_-");
        let remove = delete_call("playlistItems", "unique-row-id");
        assert_eq!(remove.method, reqwest::Method::DELETE);
        assert_eq!(remove.query, [("id", "unique-row-id".to_owned())]);
        assert_eq!(delete_call("playlists", "PL-one").path, "playlists");
    }
    #[test]
    fn invalid_or_missing_write_bearer_never_enters_http() {
        let m = Mutation::Add {
            playlist_id: "PL".into(),
            videos: vec!["AbCdEf123_-".into()],
        };
        assert!(m.valid());
        assert!(!valid_video_id("local-qa-test"));
        assert_eq!(mutate("", &m, || true).error, Some(Error::Access));
        assert_eq!(mutate("test-only", &m, || false).error, Some(Error::Access));
        let bad = Mutation::Add {
            playlist_id: "PL".into(),
            videos: vec!["imported-local-file".into()],
        };
        assert_eq!(
            mutate("test-only", &bad, || true).error,
            Some(Error::Access)
        );
    }
}

/// Official Data API likes are video ratings, not a YouTube Music saved library.
/// The caller must bind the bearer and completion to the currently signed-in account.
#[derive(Clone, Default)]
pub struct RatedMusic {
    pub tracks: Vec<Track>,
    pub truncated: bool,
}

fn rated_music_track(item: &Value) -> Option<Track> {
    let snippet = &item["snippet"];
    // Category 10 is a music video, not proof of a YTM song-version mapping.
    if snippet["categoryId"] != "10" { return None; }
    let id = item["id"].as_str()?;
    if !valid_video_id(id) { return None; }
    Some(Track {
        id: id.to_owned(),
        title: snippet["title"].as_str()?.to_owned(),
        artists: snippet["channelTitle"].as_str().map(|name| Link {
            name: name.to_owned(), id: None,
        }).into_iter().collect(),
        thumbs: thumbnails(snippet),
        ..Track::default()
    })
}

/// Read only the official authorized account's liked video metadata. The
/// explicit bounded result says when more API pages exist.
pub fn liked_music(token: &str, current: impl Fn() -> bool) -> Result<RatedMusic, Error> {
    let rt = tokio::runtime::Builder::new_current_thread().enable_all().build().map_err(|_| Error::Failed)?;
    rt.block_on(async {
        let client = reqwest::Client::builder().redirect(reqwest::redirect::Policy::none())
            .timeout(Duration::from_secs(20)).build().map_err(|_| Error::Failed)?;
        let mut out = RatedMusic::default();
        let mut seen = HashSet::new();
        let mut page = String::new();
        for _ in 0..10 {
            if !current() { return Err(Error::Failed); }
            let mut req = client.get("https://youtube.googleapis.com/youtube/v3/videos")
                .query(&[("part","snippet"),("myRating","like"),("maxResults","50"),
                    ("fields","nextPageToken,items(id,snippet(title,categoryId,channelTitle,thumbnails))")]);
            if !page.is_empty() { req = req.query(&[("pageToken", page.as_str())]); }
            let res = req.bearer_auth(token).send().await.map_err(|_| Error::Failed)?;
            if matches!(res.status().as_u16(),401 | 403) { return Err(Error::Access); }
            let data: Value = res.error_for_status().map_err(|_| Error::Failed)?.json().await.map_err(|_| Error::Failed)?;
            if !current() { return Err(Error::Failed); }
            let items = data["items"].as_array().ok_or(Error::Failed)?;
            for t in items.iter().filter_map(rated_music_track) {
                if seen.insert(t.id.clone()) { out.tracks.push(t); }
            }
            let next = data["nextPageToken"].as_str().unwrap_or_default();
            if next.is_empty() { return Ok(out); }
            if next == page { return Err(Error::Failed); }
            page = next.to_owned();
        }
        out.truncated = true;
        Ok(out)
    })
}

/// Explicit like/unlike only: no retries and no side effects from browsing.
/// A successful HTTP response is the sole write acknowledgment.
pub fn rate_video(token: &str, id: &str, like: bool, current: impl Fn() -> bool) -> Result<Track, Error> {
    if !valid_video_id(id) || !current() { return Err(Error::Failed); }
    let rt = tokio::runtime::Builder::new_current_thread().enable_all().build().map_err(|_| Error::Failed)?;
    rt.block_on(async {
        let client = reqwest::Client::builder().redirect(reqwest::redirect::Policy::none())
            .timeout(Duration::from_secs(20)).build().map_err(|_| Error::Failed)?;
        if !current() { return Err(Error::Failed); }
        // Validate the requested target using official metadata, not a playlist/account ID.
        let meta = client.get("https://youtube.googleapis.com/youtube/v3/videos")
            .query(&[("part","snippet"),("id",id),
                ("fields","items(id,snippet(title,categoryId,channelTitle,thumbnails))")])
            .bearer_auth(token).send().await.map_err(|_| Error::Failed)?;
        if matches!(meta.status().as_u16(),401 | 403) { return Err(Error::Access); }
        let body: Value = meta.error_for_status().map_err(|_| Error::Failed)?.json().await.map_err(|_| Error::Failed)?;
        let track = body["items"].as_array().and_then(|rows| rows.iter().filter_map(rated_music_track).find(|t| t.id == id))
            .ok_or(Error::Failed)?;
        if !current() { return Err(Error::Failed); }
        let res = client.post("https://youtube.googleapis.com/youtube/v3/videos/rate")
            .query(&[("id",id),("rating",if like {"like"} else {"none"})])
            .bearer_auth(token).send().await.map_err(|_| Error::Failed)?;
        if !current() { return Err(Error::Failed); }
        if matches!(res.status().as_u16(),401 | 403) { return Err(Error::Access); }
        res.error_for_status().map_err(|_| Error::Failed)?;
        Ok(track)
    })
}

#[cfg(test)]
mod rated_music_tests {
    use super::*;
    #[test]
    fn only_real_music_video_rows_are_shown() {
        let mut item = json!({"id":"abcdefghijk","snippet":{"categoryId":"10","title":"Synthetic","channelTitle":"Synthetic artist"}});
        assert_eq!(rated_music_track(&item).unwrap().id,"abcdefghijk");
        item["snippet"]["categoryId"] = json!("22");
        assert!(rated_music_track(&item).is_none());
        item["snippet"]["categoryId"] = json!("10");
        item["id"] = json!("private-account-id");
        assert!(rated_music_track(&item).is_none());
    }
}

#[cfg(test)]
mod reorder_tests {
    use super::*;
    fn item(id:&str,video:&str,pos:u32)->Item {
        Item {id:id.into(),track:Track {id:video.into(),..Track::default()},
              playlist_id:Some("PL-test".into()),position:Some(pos)}
    }
    #[test]
    fn complete_position_snapshot_uses_membership_not_video_id() {
        let mut items=vec![item("item-a","abcdefghijk",0),item("item-b","abcdefghijk",1),item("item-c","lmnopqrstuv",2)];
        let original=reorder_snapshot(&items,"PL-test",3).unwrap();
        let moved=reordered_snapshot(&original,0,2).unwrap();
        assert_eq!(moved.iter().map(|x|x.0.as_str()).collect::<Vec<_>>(),vec!["item-b","item-c","item-a"]);
        assert!(reorder_snapshot(&items,"PL-test",4).is_none());
        assert!(reorder_snapshot(&items,"PL-other",3).is_none());
        items[1].position=Some(3);
        assert!(reorder_snapshot(&items,"PL-test",3).is_none());
        items[1].position=Some(1);
        items[1].id=items[0].id.clone();
        assert!(reorder_snapshot(&items,"PL-test",3).is_none());
    }
    #[test]
    fn official_request_updates_only_snippet_and_absolute_position() {
        let call=move_call("PL-test","item-b","abcdefghijk",2);
        assert_eq!(call.method,reqwest::Method::PUT);
        assert_eq!(call.path,"playlistItems");
        assert_eq!(call.query,vec![("part","snippet".into())]);
        let b=call.body.unwrap();
        assert_eq!(b["id"],"item-b");
        assert_eq!(b["snippet"]["resourceId"]["videoId"],"abcdefghijk");
        assert_eq!(b["snippet"]["position"],2);
        assert!(b.get("contentDetails").is_none());
    }
}
