//! Domain media identity and thumbnail geometry shared by both application hosts.
//! Types and serde shape are retained from the pre-migration Vyn model.

#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct Thumb {
    pub url: String,
    pub width: u32,
    pub height: u32,
}

/// Renderer-independent normalized texture bounds. Coordinates are [u, v].
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct UvBounds {
    pub min: [f32; 2],
    pub max: [f32; 2],
}

impl Thumb {
    /// UV rect that shows a centred square of this image, trimming the letterboxing of
    /// 4:3 video thumbnails and the sides of 16:9 ones.
    pub fn square_uv_bounds(&self) -> UvBounds {
        let ratio = if self.height > 0 {
            self.width as f32 / self.height as f32
        } else {
            1.0
        };
        if ratio > 1.6 {
            let w = 1.0 / ratio;
            UvBounds {
                min: [0.5 - w / 2.0, 0.0],
                max: [0.5 + w / 2.0, 1.0],
            }
        } else if ratio > 1.2 {
            // 16:9 picture inside a 4:3 frame: content is the middle 75% vertically.
            let w = 0.75 / ratio;
            UvBounds {
                min: [0.5 - w / 2.0, 0.125],
                max: [0.5 + w / 2.0, 0.875],
            }
        } else {
            UvBounds {
                min: [0.0, 0.0],
                max: [1.0, 1.0],
            }
        }
    }
}

#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct Link {
    pub name: String,
    /// Browse id (artist channel / album) when the name is clickable.
    pub id: Option<String>,
}

#[derive(Clone, Debug, Default, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct Track {
    pub id: String,
    pub title: String,
    pub artists: Vec<Link>,
    pub album: Option<Link>,
    /// Seconds; unknown for some home-feed items until playback reports it.
    pub duration: Option<u32>,
    pub thumbs: Vec<Thumb>,
    pub track_nr: Option<u16>,
    /// Play count, as YouTube Music shows it on artist pages and in search.
    pub plays: Option<u64>,
    /// An official music video (not the song), which plays its song version instead
    /// when one is found and that's switched on.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub music_video: bool,
    /// A video to show, not a song: an official music video or any other upload (a
    /// channel's own video of a song, a live performance).
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub video: bool,
    /// Marked explicit (the "E" badge), which can be hidden.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub explicit: bool,
    /// The video this song stands in for: a video liked on YouTube shows in Liked Music
    /// as the song YouTube Music matched it to, and the like is the video's.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub stands_for: Option<String>,
}

impl Track {
    pub fn artist_line(&self) -> String {
        self.artists
            .iter()
            .map(|a| a.name.as_str())
            .collect::<Vec<_>>()
            .join(", ")
    }

    /// Whether there's a video to show. Saved before `video` was, an official music video
    /// only says `music_video`.
    pub fn has_video(&self) -> bool {
        self.video || self.music_video
    }

    pub fn first_artist_id(&self) -> Option<&str> {
        self.artists.iter().find_map(|a| a.id.as_deref())
    }
}

/// Smallest thumbnail at least `min_px` wide (falls back to the largest).
pub fn pick_thumb(thumbs: &[Thumb], min_px: u32) -> Option<&Thumb> {
    let square_side =
        |t: &&Thumb| square_crop_px(t.width, t.height).map_or(t.width, |(_, _, side)| side);
    thumbs
        .iter()
        .filter(|t| square_side(t) >= min_px)
        .min_by_key(square_side)
        .or_else(|| thumbs.iter().max_by_key(square_side))
}

/// The square region of a `w × h` image that [`Thumb::square_uv_bounds`] shows, as
/// `(x, y, side)` in pixels: `None` when the image already is that square (or close
/// enough that nothing shows). Image work that doesn't run through a texture's UV —
/// the backdrop's colours — crops with this first, so what it reads matches the
/// sleeve crops in flight.
pub fn square_crop_px(w: u32, h: u32) -> Option<(u32, u32, u32)> {
    let ratio = if h > 0 { w as f32 / h as f32 } else { 1.0 };
    let side = if ratio > 1.6 {
        // A 16:9 picture: its middle square, the sides off.
        h
    } else if ratio > 1.2 {
        // 16:9 picture inside a 4:3 frame: content is the middle 75% vertically.
        (h as f32 * 0.75) as u32
    } else {
        return None;
    };
    Some(((w - side) / 2, (h - side) / 2, side.max(1)))
}

pub fn pick(thumbs: &[Thumb], min_px: u32) -> Option<&str> {
    pick_thumb(thumbs, min_px).map(|t| t.url.as_str())
}

/// What a card or shelf item opens.
#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub enum Target {
    Song(Track),
    Album(String),
    Playlist(String),
    Artist(String),
}
