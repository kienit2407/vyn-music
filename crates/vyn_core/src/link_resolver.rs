//! YouTube & YouTube Music deep-link parser ported from legacy `src/link.rs`.

use serde::{Deserialize, Serialize};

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
    if !is_yt {
        return None;
    }

    let (path, query) = rest.split_once('?').unwrap_or((rest, ""));
    let path = path.split('#').next().unwrap_or(path);
    let query = query.split('#').next().unwrap_or(query);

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

    let segs: Vec<&str> = path.split('/').filter(|s| !s.is_empty()).collect();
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
}
