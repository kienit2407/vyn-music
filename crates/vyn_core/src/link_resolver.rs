//! YouTube & YouTube Music deep-link parser ported from legacy `src/link.rs`.

use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum ExternalPlatformKind {
    Spotify,
    AppleMusic,
    Shazam,
    TikTok,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum ParsedMediaLink {
    Track {
        video_id: String,
        start_secs: Option<u32>,
    },
    Playlist {
        playlist_id: String,
    },
    Channel {
        channel_id: String,
    },
    Handle {
        handle: String,
    },
    External {
        platform: ExternalPlatformKind,
        entity_kind: String,
        entity_id: String,
        raw_url: String,
    },
}

/// Parses a YouTube / YouTube Music URL (including `youtu.be/`, `watch?v=`,
/// `playlist?list=`, `channel/`, and `@handle`) into a canonical [ParsedMediaLink].
pub fn parse_media_link(raw: &str) -> Option<ParsedMediaLink> {
    let trimmed = raw.trim();
    let start_idx = trimmed
        .find("https://")
        .or_else(|| trimmed.find("http://"))?;
    let url = trimmed[start_idx..]
        .split_whitespace()
        .next()?
        .trim_end_matches(|c: char| matches!(c, ')' | ']' | '>' | ',' | '.' | ';' | '"' | '\''));

    let without_scheme = url
        .strip_prefix("https://")
        .or_else(|| url.strip_prefix("http://"))?;
    let (host_raw, rest) = without_scheme
        .split_once('/')
        .map_or((without_scheme, ""), |(h, r)| (h, r));
    let host = host_raw.to_ascii_lowercase();
    let is_yt = matches!(
        host.as_str(),
        "youtube.com" | "www.youtube.com" | "m.youtube.com" | "music.youtube.com" | "youtu.be"
    );
    let (path, query) = rest.split_once('?').unwrap_or((rest, ""));
    let path = path.split('#').next().unwrap_or(path);
    let query = query.split('#').next().unwrap_or(query);
    let segs: Vec<&str> = path.split('/').filter(|s| !s.is_empty()).collect();

    if !is_yt {
        return parse_external_platform_link(&host, &segs, url);
    }

    if host == "youtu.be" {
        let vid = path.split('/').next().unwrap_or("").trim();
        if is_valid_video_id(vid) {
            return Some(ParsedMediaLink::Track {
                video_id: vid.to_owned(),
                start_secs: parse_query_timestamp(query),
            });
        }
        return None;
    }

    if let Some(vid) = query_param(query, "v")
        && is_valid_video_id(vid)
    {
        return Some(ParsedMediaLink::Track {
            video_id: vid.to_owned(),
            start_secs: parse_query_timestamp(query),
        });
    }

    if let Some(list_id) = query_param(query, "list")
        && !list_id.is_empty()
    {
        return Some(ParsedMediaLink::Playlist {
            playlist_id: list_id.to_owned(),
        });
    }

    if segs.len() >= 2 && segs[0] == "channel" && !segs[1].is_empty() {
        return Some(ParsedMediaLink::Channel {
            channel_id: segs[1].to_owned(),
        });
    }
    if segs.len() == 1 && segs[0].starts_with('@') && segs[0].len() > 1 {
        return Some(ParsedMediaLink::Handle {
            handle: segs[0].to_owned(),
        });
    }
    None
}

fn parse_external_platform_link(
    host: &str,
    segs: &[&str],
    raw_url: &str,
) -> Option<ParsedMediaLink> {
    if host == "open.spotify.com" || host == "play.spotify.com" {
        // Optional locale segment like `intl-vi/track/<id>`.
        let offset = usize::from(segs.first().is_some_and(|s| s.starts_with("intl-")));
        if segs.len() >= offset + 2 {
            let kind = segs[offset];
            let id = segs[offset + 1];
            if matches!(kind, "track" | "album" | "playlist" | "artist") && !id.is_empty() {
                return Some(ParsedMediaLink::External {
                    platform: ExternalPlatformKind::Spotify,
                    entity_kind: kind.to_owned(),
                    entity_id: id.to_owned(),
                    raw_url: raw_url.to_owned(),
                });
            }
        }
    } else if host == "music.apple.com" && segs.len() >= 3 {
        // e.g. /us/album/<slug>/<id> or /vn/playlist/<slug>/<id>
        let kind = segs[1];
        let id = *segs.last().unwrap_or(&"");
        if matches!(kind, "album" | "playlist" | "song" | "artist") && !id.is_empty() {
            return Some(ParsedMediaLink::External {
                platform: ExternalPlatformKind::AppleMusic,
                entity_kind: kind.to_owned(),
                entity_id: id.to_owned(),
                raw_url: raw_url.to_owned(),
            });
        }
    } else if (host == "shazam.com" || host == "www.shazam.com") && segs.len() >= 2 {
        if let Some(pos) = segs.iter().position(|s| matches!(*s, "song" | "track"))
            && pos + 1 < segs.len()
        {
            return Some(ParsedMediaLink::External {
                platform: ExternalPlatformKind::Shazam,
                entity_kind: "track".to_owned(),
                entity_id: segs[pos + 1].to_owned(),
                raw_url: raw_url.to_owned(),
            });
        }
    } else if (host == "tiktok.com" || host == "www.tiktok.com" || host == "vm.tiktok.com")
        && !segs.is_empty()
    {
        let id = *segs.last().unwrap_or(&"");
        if !id.is_empty() {
            return Some(ParsedMediaLink::External {
                platform: ExternalPlatformKind::TikTok,
                entity_kind: if segs.contains(&"music") {
                    "music".to_owned()
                } else {
                    "video".to_owned()
                },
                entity_id: id.to_owned(),
                raw_url: raw_url.to_owned(),
            });
        }
    }
    None
}

fn is_valid_video_id(id: &str) -> bool {
    id.len() == 11
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

fn query_param<'a>(query: &'a str, key: &str) -> Option<&'a str> {
    for pair in query.split('&') {
        if let Some((k, v)) = pair.split_once('=')
            && k == key
        {
            return Some(v);
        }
    }
    None
}

fn parse_query_timestamp(query: &str) -> Option<u32> {
    let raw = query_param(query, "t")?;
    if let Ok(secs) = raw.parse::<u32>() {
        return Some(secs);
    }
    let mut total: u32 = 0;
    let mut num: u32 = 0;
    let mut any = false;
    for ch in raw.chars() {
        if let Some(d) = ch.to_digit(10) {
            num = num.saturating_mul(10).saturating_add(d);
            any = true;
        } else {
            let mult = match ch {
                'h' | 'H' => 3600,
                'm' | 'M' => 60,
                's' | 'S' => 1,
                _ => return None,
            };
            total = total.saturating_add(num.saturating_mul(mult));
            num = 0;
        }
    }
    if !any {
        return None;
    }
    Some(total.saturating_add(num))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_youtube_and_ytm_links() {
        assert_eq!(
            parse_media_link("https://music.youtube.com/watch?v=lYBUbBu4W08&t=1m30s"),
            Some(ParsedMediaLink::Track {
                video_id: "lYBUbBu4W08".into(),
                start_secs: Some(90),
            })
        );
        assert_eq!(
            parse_media_link("listen to https://youtu.be/lYBUbBu4W08?t=45, great!"),
            Some(ParsedMediaLink::Track {
                video_id: "lYBUbBu4W08".into(),
                start_secs: Some(45),
            })
        );
        assert_eq!(
            parse_media_link("https://music.youtube.com/playlist?list=PL12345"),
            Some(ParsedMediaLink::Playlist {
                playlist_id: "PL12345".into(),
            })
        );
        assert_eq!(
            parse_media_link("https://music.youtube.com/@vynmusic"),
            Some(ParsedMediaLink::Handle {
                handle: "@vynmusic".into(),
            })
        );
        assert_eq!(parse_media_link("https://example.com/watch?v=lYBUbBu4W08"), None);
    }

    #[test]
    fn parses_spotify_apple_shazam_and_tiktok_links() {
        assert_eq!(
            parse_media_link("https://open.spotify.com/intl-vi/track/4cOdK2wGLETKBW3PvgPWqT?si=1"),
            Some(ParsedMediaLink::External {
                platform: ExternalPlatformKind::Spotify,
                entity_kind: "track".into(),
                entity_id: "4cOdK2wGLETKBW3PvgPWqT".into(),
                raw_url: "https://open.spotify.com/intl-vi/track/4cOdK2wGLETKBW3PvgPWqT?si=1"
                    .into(),
            })
        );
        assert_eq!(
            parse_media_link("https://music.apple.com/vn/album/midnight-sessions/1700123456"),
            Some(ParsedMediaLink::External {
                platform: ExternalPlatformKind::AppleMusic,
                entity_kind: "album".into(),
                entity_id: "1700123456".into(),
                raw_url: "https://music.apple.com/vn/album/midnight-sessions/1700123456".into(),
            })
        );
        assert_eq!(
            parse_media_link("https://www.shazam.com/song/654321/vyn-groove"),
            Some(ParsedMediaLink::External {
                platform: ExternalPlatformKind::Shazam,
                entity_kind: "track".into(),
                entity_id: "654321".into(),
                raw_url: "https://www.shazam.com/song/654321/vyn-groove".into(),
            })
        );
        assert_eq!(
            parse_media_link("https://www.tiktok.com/@vyn/video/7321987654321"),
            Some(ParsedMediaLink::External {
                platform: ExternalPlatformKind::TikTok,
                entity_kind: "video".into(),
                entity_id: "7321987654321".into(),
                raw_url: "https://www.tiktok.com/@vyn/video/7321987654321".into(),
            })
        );
    }
}
