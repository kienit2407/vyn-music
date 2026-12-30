use std::path::{Path, PathBuf};

mod locale_coverage;

fn main() {
    let os = std::env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    if os == "ios" {
        println!("cargo:rerun-if-changed=ios/Bridge.m");
        println!("cargo:rerun-if-changed=ios/LinkVault.m");
        cc::Build::new()
            .file("ios/Bridge.m")
            .file("ios/LinkVault.m")
            .flag("-fobjc-arc")
            .flag("-fblocks")
            .compile("ytm_ios");
        for framework in ["UIKit", "UniformTypeIdentifiers", "AVFoundation", "Network", "Security"] {
            println!("cargo:rustc-link-lib=framework={framework}");
        }
        // The logger's NSLog; cpal's own frameworks come with its objc2 deps.
        println!("cargo:rustc-link-lib=framework=Foundation");
    } else if os == "android" {
        // cpal's AAudio backend talks to these directly; listed here so the
        // cdylib keeps them even though --as-needed could drop them.
        for library in ["mediandk", "aaudio", "android", "log"] {
            println!("cargo:rustc-link-lib={library}");
        }
    }
    locales();
    theme_presets();
    theme_covers();
    lastfm_key();
    wrappers();
}

// The desktop's flat modules that own a subdirectory (src/hls.rs with src/hls/, …)
// can't be included with #[path]: their `mod transport;` would resolve beside the
// desktop file, not here. They get a generated copy beside a symlink to their
// subdirectory, with the leading `//!` block turned into `//` (inner doc comments
// are only allowed at the very top of a file). Regenerated on every build, so the
// desktop file stays the one source.
fn wrappers() {
    for name in ["hls", "airplay", "audio", "media"] {
        let from = manifest_dir().join(format!("../src/{name}.rs"));
        println!("cargo:rerun-if-changed={}", from.display());
        let text = std::fs::read_to_string(&from).unwrap();
        let mut out = String::new();
        let mut in_header = true;
        for line in text.lines() {
            if in_header {
                if let Some(rest) = line.strip_prefix("//!") {
                    out += "//";
                    out += rest;
                    out += "\n";
                    continue;
                }
                if line.trim().is_empty() {
                    out += "\n";
                    continue;
                }
                in_header = false;
            }
            out += line;
            out += "\n";
        }
        std::fs::write(manifest_dir().join(format!("src/{name}.rs")), out).unwrap();
    }
}

// Embed the desktop catalog and the mobile-only additions, as src/i18n.rs expects:
// `&[(language, &[file text, ...])]`. The mobile files sit beside the desktop ones so
// translations that exist there work without copying.
fn locales() {
    let manifest = manifest_dir();
    let desktop = manifest.join("../locales");
    let mobile = manifest.join("locales");
    for dir in [&desktop, &mobile] {
        println!("cargo:rerun-if-changed={}", dir.display());
    }
    let mut langs: Vec<String> = std::fs::read_dir(&desktop)
        .map(|rd| {
            rd.filter_map(|e| e.ok())
                .map(|e| e.path())
                .filter(|p| p.is_dir())
                .filter_map(|p| p.file_name()?.to_str().map(str::to_owned))
                .collect()
        })
        .unwrap_or_default();
    if let Ok(rd) = std::fs::read_dir(&mobile) {
        for name in rd
            .filter_map(|e| e.ok())
            .map(|e| e.path())
            .filter(|p| p.is_dir())
            .filter_map(|p| p.file_name()?.to_str().map(str::to_owned))
        {
            if !langs.contains(&name) {
                langs.push(name);
            }
        }
    }
    langs.sort();
    let mut out = String::from("&[\n");
    let mut coverage = std::collections::BTreeMap::<String, std::collections::HashSet<String>>::new();
    println!("cargo:rerun-if-changed=locale_coverage.rs");
    for lang in langs {
        out += &format!("    ({lang:?}, &[\n");
        for root in [&desktop, &mobile] {
            let dir = root.join(&lang);
            if !dir.is_dir() {
                continue;
            }
            let mut files: Vec<_> = std::fs::read_dir(&dir)
                .unwrap()
                .filter_map(|e| e.ok())
                .map(|e| e.path())
                .filter(|p| p.extension().is_some_and(|x| x == "ftl"))
                .collect();
            files.sort();
            for p in files {
                println!("cargo:rerun-if-changed={}", p.display());
                coverage.entry(lang.clone()).or_default().extend(locale_coverage::ids(&std::fs::read_to_string(&p).unwrap()));
                out += &format!("        include_str!({:?}),\n", p.display().to_string());
            }
        }
        out += "    ]),\n";
    }
    out += "]\n";
    write_out("locales.rs", &out);
    let english = coverage.get("en-US").expect("English source messages");
    let mut progress = String::from("&[\n");
    for (lang, translated) in &coverage {
        progress += &format!("    ({lang:?}, {}),\n", locale_coverage::percent(english, translated));
    }
    progress += "]\n";
    write_out("locale_coverage.rs", &progress);
}

// Embed every theme (assets/themes/presets/<id>.json) as a table of id and text, as
// src/preset.rs expects.
fn theme_presets() {
    let dir = manifest_dir().join("../assets/themes/presets");
    println!("cargo:rerun-if-changed={}", dir.display());
    let mut entries: Vec<_> = std::fs::read_dir(&dir)
        .map(|rd| rd.filter_map(|e| e.ok()).map(|e| e.path()).filter(|p| p.extension().is_some_and(|x| x == "json")).collect())
        .unwrap_or_default();
    entries.sort();
    let mut out = String::from("&[\n");
    for p in entries {
        println!("cargo:rerun-if-changed={}", p.display());
        let id = p.file_stem().unwrap().to_string_lossy();
        out += &format!("    ({id:?}, include_str!({:?})),\n", p.display().to_string());
    }
    out += "]\n";
    write_out("theme_presets.rs", &out);
}

// Embed every theme preset's cover thumbnail (assets/themes/covers/<id>.jpg) as a
// table the settings page looks up by preset id, as src/preset.rs expects.
fn theme_covers() {
    let dir = manifest_dir().join("../assets/themes/covers");
    println!("cargo:rerun-if-changed={}", dir.display());
    let mut entries: Vec<_> = std::fs::read_dir(&dir)
        .map(|rd| rd.filter_map(|e| e.ok()).map(|e| e.path()).filter(|p| p.extension().is_some_and(|x| x == "jpg")).collect())
        .unwrap_or_default();
    entries.sort();
    let mut out = String::from("&[\n");
    for p in entries {
        println!("cargo:rerun-if-changed={}", p.display());
        let id = p.file_stem().unwrap().to_string_lossy();
        out += &format!("    ({id:?}, include_bytes!({:?}).as_slice()),\n", p.display().to_string());
    }
    out += "]\n";
    write_out("theme_covers.rs", &out);
}

// The Last.fm API key and secret, from YTM_LASTFM_API_KEY and YTM_LASTFM_API_SECRET,
// XORed with random bytes made for this build, as src/lastfm.rs expects. A build
// without them gets `None`, and Last.fm is off.
fn lastfm_key() {
    use std::hash::{BuildHasher, RandomState};
    println!("cargo:rerun-if-env-changed=YTM_LASTFM_API_KEY");
    println!("cargo:rerun-if-env-changed=YTM_LASTFM_API_SECRET");
    let var = |name| std::env::var(name).map(|v| v.trim().to_owned()).unwrap_or_default();
    let (key, secret) = (var("YTM_LASTFM_API_KEY"), var("YTM_LASTFM_API_SECRET"));
    let out = if key.is_empty() || secret.is_empty() {
        "None".to_owned()
    } else {
        // RandomState is seeded from the OS, so each build has its own pad.
        let seed = RandomState::new();
        let plain = format!("{key}\n{secret}").into_bytes();
        let pad: Vec<u8> = (0..plain.len()).map(|i| seed.hash_one(i) as u8).collect();
        let masked: Vec<u8> = plain.iter().zip(&pad).map(|(a, b)| a ^ b).collect();
        format!("Some((&{masked:?}, &{pad:?}))")
    };
    write_out("lastfm_key.rs", &out);
}

fn manifest_dir() -> PathBuf {
    Path::new(&std::env::var("CARGO_MANIFEST_DIR").unwrap()).to_path_buf()
}

fn write_out(name: &str, contents: &str) {
    std::fs::write(Path::new(&std::env::var("OUT_DIR").unwrap()).join(name), contents).unwrap();
}