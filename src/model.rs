//! App-side data types, parsed from YouTube Music's responses in `ytm.rs`.

// The domain model has one canonical definition in the standalone core.
pub use vyn_core::model::{Link, Target, Thumb, Track, pick, pick_thumb, square_crop_px};

/// A YouTube video thumbnail's largest size (1280×720), for one listed smaller. Not every
/// video has one that big: it fails to load, and the one listed stays.
pub fn ytimg_max(url: &str) -> Option<String> {
    let id = url
        .split_once("i.ytimg.com/vi/")?
        .1
        .split('/')
        .next()
        .filter(|id| !id.is_empty())?;
    Some(format!("https://i.ytimg.com/vi/{id}/maxresdefault.jpg"))
}

/// Ask Google's image CDN for a specific size (`=w226-h226…` / `=s120` suffixes), so
/// thumbnails are sharp at the size drawn without downloading huge originals.
pub fn sized(url: &str, px: u32) -> String {
    if (url.contains("googleusercontent.com") || url.contains("ggpht.com"))
        && let Some(i) = url.rfind('=')
    {
        // A square one that asked to be cropped to fill (`-p`, `-c`; artist photos are
        // often portrait) keeps that, or it comes back its own shape and is drawn
        // stretched into the square.
        let crop = square_crop(&url[i + 1..]);
        return format!(
            "{}=w{px}-h{px}{}-l90-rj",
            &url[..i],
            if crop { "-p" } else { "" }
        );
    }
    url.to_owned()
}

/// Whether image options like `w120-h120-p-l90-rj` or `s120-c-k-no` ask for a square crop.
fn square_crop(opts: &str) -> bool {
    let parts: Vec<&str> = opts.split('-').collect();
    if !parts.iter().any(|p| *p == "p" || *p == "c") {
        return false;
    }
    let num = |prefix: char| {
        parts
            .iter()
            .find_map(|p| p.strip_prefix(prefix)?.parse::<u32>().ok())
    };
    parts.iter().any(|p| {
        p.strip_prefix('s')
            .is_some_and(|n| n.parse::<u32>().is_ok())
    }) || matches!((num('w'), num('h')), (Some(w), Some(h)) if w == h)
}

#[cfg(test)]
mod sized_tests {
    use super::{Thumb, pick_thumb, sized, ytimg_max};

    #[test]
    fn pick_thumb_uses_the_square_crop_size() {
        let thumbs = [
            Thumb {
                url: "small-square".into(),
                width: 480,
                height: 480,
            },
            Thumb {
                url: "large-wide".into(),
                width: 1280,
                height: 720,
            },
        ];
        assert_eq!(
            pick_thumb(&thumbs, 600).map(|t| t.url.as_str()),
            Some("large-wide")
        );
    }

    #[test]
    fn a_video_thumbnail_has_a_biggest_size() {
        let listed =
            "https://i.ytimg.com/vi/3JBKp0YbSEc/hq720.jpg?sqp=-oaymwEKCNUGEN8DIABIWg&rs=AMzJL3mWm";
        assert_eq!(
            ytimg_max(listed).as_deref(),
            Some("https://i.ytimg.com/vi/3JBKp0YbSEc/maxresdefault.jpg")
        );
        assert_eq!(
            ytimg_max("https://lh3.googleusercontent.com/abc=w544-h544"),
            None
        );
    }

    #[test]
    fn square_crops_stay_cropped() {
        let base = "https://yt3.ggpht.com/abc";
        assert_eq!(
            sized(&format!("{base}=w120-h120-p-l90-rj"), 544),
            format!("{base}=w544-h544-p-l90-rj")
        );
        assert_eq!(
            sized(&format!("{base}=s88-c-k-c0x00ffffff-no-rj"), 544),
            format!("{base}=w544-h544-p-l90-rj")
        );
        // Album art doesn't ask, and a wide banner isn't squared.
        assert_eq!(
            sized("https://lh3.googleusercontent.com/x=w120-h120-l90-rj", 544),
            "https://lh3.googleusercontent.com/x=w544-h544-l90-rj"
        );
        assert_eq!(
            sized(
                "https://lh3.googleusercontent.com/x=w1440-h600-p-l90-rj",
                544
            ),
            "https://lh3.googleusercontent.com/x=w544-h544-l90-rj"
        );
    }
}

#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct Card {
    pub title: String,
    pub subtitle: String,
    pub thumbs: Vec<Thumb>,
    pub target: Target,
    /// Artists are shown as circles.
    pub round: bool,
    /// Artists named in the subtitle; clicking one opens their page.
    pub links: Vec<Link>,
    /// A song card's album, from its menu: the card's own text doesn't name it, so its
    /// song doesn't have it (an album without a name would show blank wherever it went).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub album: Option<String>,
}

#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub enum ShelfKind {
    /// Square/round cards in one horizontal row.
    Cards(Vec<Card>),
    /// Song rows laid out in columns of `rows` (Quick picks).
    Songs {
        tracks: Vec<Track>,
        rows: usize,
        /// Podcast episodes (Home › Podcasts), which don't queue together as Play all.
        #[serde(default)]
        episodes: bool,
    },
}

#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct Shelf {
    pub title: String,
    /// Small line above the title ("GRAPE JUICE" on Listen again).
    pub strapline: Option<String>,
    pub strap_thumb: Option<String>,
    /// Listen again: its thumbnail is the account's own channel. Told by that, not the
    /// title, which comes in the language asked for.
    #[serde(default)]
    pub own: bool,
    /// The speed dial shelf (Listen again): told by its More button or its title opening
    /// `FEmusic_listen_again`, not the title, which comes translated. Drawn in two rows
    /// when it arrives as cards.
    #[serde(default)]
    pub speed_dial: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub listen_again_params: Option<String>,
    pub kind: ShelfKind,
}

/// Which of Home's shelves is Quick picks: by its title in English (`hl`, Settings › Song
/// info), and in another language ("Schnellauswahl", "曲のミックス") as the first shelf of song rows.
pub fn quick_picks(shelves: &[Shelf], hl: &str) -> Option<usize> {
    let rows = |s: &Shelf| matches!(s.kind, ShelfKind::Songs { .. });
    if hl == crate::locale::ENGLISH.hl {
        return shelves.iter().position(|s| s.title == "Quick picks");
    }
    shelves.iter().position(rows)
}

#[cfg(test)]
mod quick_picks_tests {
    use super::{Shelf, ShelfKind, quick_picks};

    fn shelf(title: &str, songs: bool) -> Shelf {
        let kind = if songs {
            ShelfKind::Songs {
                tracks: vec![],
                rows: 4,
                episodes: false,
            }
        } else {
            ShelfKind::Cards(vec![])
        };
        Shelf {
            title: title.into(),
            strapline: None,
            strap_thumb: None,
            own: false,
            speed_dial: false,
            listen_again_params: None,
            kind,
        }
    }

    #[test]
    fn quick_picks_by_title_or_else_the_first_song_rows() {
        assert_eq!(
            quick_picks(
                &[
                    shelf("Listen again", false),
                    shelf("Covers", true),
                    shelf("Quick picks", true)
                ],
                "en"
            ),
            Some(2)
        );
        // In English, song rows by another name aren't it.
        assert_eq!(
            quick_picks(&[shelf("Listen again", false), shelf("Covers", true)], "en"),
            None
        );
        assert_eq!(
            quick_picks(
                &[
                    shelf("もう一度聴く", false),
                    shelf("曲のミックス", true),
                    shelf("カバー", true)
                ],
                "ja"
            ),
            Some(1)
        );
        assert_eq!(quick_picks(&[shelf("Mixed for you", false)], "ja"), None);
    }

    #[test]
    fn older_cached_song_shelves_default_to_songs() {
        let json = r#"{"title":"Song mixes","strapline":null,"strap_thumb":null,"kind":{"Songs":{"tracks":[],"rows":4}}}"#;
        let parsed: Shelf = serde_json::from_str(json).unwrap();
        assert!(matches!(
            parsed.kind,
            ShelfKind::Songs {
                episodes: false,
                rows: 4,
                ..
            }
        ));
    }
}

#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct Chip {
    pub title: String,
    /// Browse params selecting this mood; `None` clears the filter.
    pub params: Option<String>,
    pub selected: bool,
}
