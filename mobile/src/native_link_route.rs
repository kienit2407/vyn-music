//! External native URL intake accepts navigation-only app-owned routes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Route {
    Home,
    Explore,
    Search,
    Library,
    Downloads,
}

pub(crate) fn parse(url: &str) -> Option<Route> {
    // Deliberately no URL decoding, authority aliases, query, fragment or file
    // path handling. Never pass untrusted native URLs to the desktop link parser.
    Some(match url {
        "vyn://home" => Route::Home,
        "vyn://explore" => Route::Explore,
        "vyn://search" => Route::Search,
        "vyn://library" => Route::Library,
        "vyn://library/downloads" => Route::Downloads,
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::{Route, parse};

    #[test]
    fn exact_navigation_only_routes() {
        for (url, route) in [
            ("vyn://home", Route::Home),
            ("vyn://explore", Route::Explore),
            ("vyn://search", Route::Search),
            ("vyn://library", Route::Library),
            ("vyn://library/downloads", Route::Downloads),
        ] {
            assert_eq!(parse(url), Some(route));
        }
    }

    #[test]
    fn rejects_other_schemes_commands_and_injection() {
        for url in [
            "",
            "vyn://",
            "vyn://library/downloads?play=1",
            "vyn://library/downloads#anything",
            "vyn://library/../downloads",
            "vyn://library/%64ownloads",
            "vyn://library/downloads/",
            "vyn://user@library/downloads",
            "vyn://library:123/downloads",
            "vyn://search?q=anything",
            "vyn://home\n",
            " vyn://home",
            "vyn://song/id",
            "vyn://jam/R00M",
            "ytm-rs://jam/R00M",
            "file:///private/local.mp3",
            "content://provider/path",
            "https://music.example/watch?v=id",
            "vyn://library/downloads\0",
        ] {
            assert_eq!(parse(url), None, "{url:?}");
        }
    }
}
