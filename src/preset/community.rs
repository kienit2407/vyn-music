//! Installed theme files use Aeri's JSON format and the same renderer as built-in presets.

use std::collections::BTreeMap;
use std::io::{Read, Write};
use std::path::Path;
use std::sync::Mutex;

use serde_json::Value;

use super::Preset;

pub const MAX_BYTES: usize = 512 * 1024;
const MAX_INSTALLED: usize = 64;
const MAX_VERSIONS_PER_RUN: usize = 256;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Error {
    Invalid,
    Incompatible,
    Capacity,
    Write,
    Download,
    Exists,
}

struct Registry {
    presets: BTreeMap<String, &'static Preset>,
    versions: usize,
}

static REGISTRY: Mutex<Registry> = Mutex::new(Registry {
    presets: BTreeMap::new(),
    versions: 0,
});

pub fn installed() -> Vec<&'static Preset> {
    let mut presets: Vec<_> = REGISTRY.lock().unwrap().presets.values().copied().collect();
    presets.sort_by_cached_key(|theme| theme.name.to_lowercase());
    presets
}

pub fn find(id: &str) -> Option<&'static Preset> {
    REGISTRY.lock().unwrap().presets.get(id).copied()
}

pub fn builtin(id: &str) -> bool {
    super::all().iter().any(|theme| theme.id == id)
}

/// The upstream slug grammar, also used as a filename in the app's own data directory.
pub fn valid_id(id: &str) -> bool {
    let bytes = id.as_bytes();
    let plain = |b: u8| b.is_ascii_lowercase() || b.is_ascii_digit();
    let reserved = matches!(id, "aux" | "con" | "nul" | "prn")
        || (bytes.len() == 4
            && (id.starts_with("com") || id.starts_with("lpt"))
            && bytes[3].is_ascii_digit());
    (3..=40).contains(&bytes.len())
        && plain(bytes[0])
        && plain(bytes[bytes.len() - 1])
        && bytes.iter().all(|&b| plain(b) || b == b'-')
        && !reserved
}

pub fn load(dir: &Path) {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten().take(MAX_VERSIONS_PER_RUN) {
        let path = entry.path();
        if path.extension().and_then(|ext| ext.to_str()) != Some("json")
            || !entry.file_type().is_ok_and(|kind| kind.is_file())
        {
            continue;
        }
        let mut json = String::new();
        if std::fs::File::open(&path)
            .and_then(|file| file.take((MAX_BYTES + 1) as u64).read_to_string(&mut json))
            .is_err()
        {
            continue;
        }
        if let Some(id) = path.file_stem().and_then(|id| id.to_str())
            && let Ok(theme) = read(&json, id)
        {
            let mut registry = REGISTRY.lock().unwrap();
            if !registry.room(&theme.id) {
                break;
            }
            if !registry.presets.contains_key(&theme.id) {
                registry.add(theme);
            }
        }
    }
}

pub fn install(
    dir: &Path,
    theme: Preset,
    json: &str,
    update: bool,
) -> Result<&'static Preset, Error> {
    let mut registry = REGISTRY.lock().unwrap();
    let file = dir.join(format!("{}.json", theme.id));
    if !update && (registry.presets.contains_key(&theme.id) || file.exists()) {
        return Err(Error::Exists);
    }
    if !registry.room(&theme.id) {
        return Err(Error::Capacity);
    }
    // Write beside the existing version first. A failed write keeps the previous version.
    std::fs::create_dir_all(dir).map_err(|_| Error::Write)?;
    let mut part = tempfile::NamedTempFile::new_in(dir).map_err(|_| Error::Write)?;
    part.write_all(json.as_bytes()).map_err(|_| Error::Write)?;
    part.as_file().sync_all().map_err(|_| Error::Write)?;
    part.persist(file).map_err(|_| Error::Write)?;
    Ok(registry.add(theme))
}

pub fn remove(dir: &Path, id: &str) -> Result<(), Error> {
    let mut registry = REGISTRY.lock().unwrap();
    if !valid_id(id) || builtin(id) || !registry.presets.contains_key(id) {
        return Err(Error::Invalid);
    }
    match std::fs::remove_file(dir.join(format!("{id}.json"))) {
        Ok(()) => {}
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
        Err(_) => return Err(Error::Write),
    }
    registry.presets.remove(id);
    Ok(())
}

pub fn read_file(file: &Path) -> Result<(Preset, String), Error> {
    let mut json = String::new();
    std::fs::File::open(file)
        .and_then(|file| file.take((MAX_BYTES + 1) as u64).read_to_string(&mut json))
        .map_err(|_| Error::Invalid)?;
    if json.len() > MAX_BYTES {
        return Err(Error::Invalid);
    }
    let value: Value = serde_json::from_str(&json).map_err(|_| Error::Invalid)?;
    let id = value["id"].as_str().ok_or(Error::Invalid)?;
    let theme = read(&json, id)?;
    Ok((theme, json))
}

impl Registry {
    fn room(&self, id: &str) -> bool {
        self.versions < MAX_VERSIONS_PER_RUN
            && (self.presets.contains_key(id) || self.presets.len() < MAX_INSTALLED)
    }

    fn add(&mut self, theme: Preset) -> &'static Preset {
        // Existing widgets hold a static reference. Keep earlier versions alive as they finish
        // painting and bound the total number retained per launch.
        let theme: &'static Preset = Box::leak(Box::new(theme));
        self.presets.insert(theme.id.clone(), theme);
        self.versions += 1;
        theme
    }
}

pub fn read(json: &str, expected_id: &str) -> Result<Preset, Error> {
    if json.len() > MAX_BYTES || !valid_id(expected_id) || builtin(expected_id) {
        return Err(Error::Invalid);
    }
    let mut value: Value = serde_json::from_str(json).map_err(|_| Error::Invalid)?;
    if value["id"] != expected_id || !bounded(&value) {
        return Err(Error::Invalid);
    }
    adapt_for_mobile(&mut value);
    let mut theme: Preset = serde_json::from_value(value).map_err(|e| {
        if e.to_string().starts_with("unknown ") {
            Error::Incompatible
        } else {
            Error::Invalid
        }
    })?;
    sanitize(&mut theme);
    Ok(theme)
}

fn bounded(value: &Value) -> bool {
    match value {
        Value::Number(n) => n.as_f64().is_some_and(|n| n.abs() <= 1_000_000.0),
        Value::String(text) => text.len() <= 20_000,
        Value::Array(items) => items.len() <= 64 && items.iter().all(bounded),
        Value::Object(fields) => fields.values().all(bounded),
        _ => true,
    }
}

/// Fields in Aeri's current format with no equivalent in this mobile renderer. The original
/// file is kept whole, so a newer mobile renderer can use those fields without re-downloading.
fn adapt_for_mobile(value: &mut Value) {
    for (section, ignored) in [
        ("app", &["sidebar_full_height"][..]),
        ("chrome", &["bar_align"][..]),
        (
            "lyrics",
            &[
                "pill_alpha",
                "pill_color",
                "pill_line_alpha",
                "pill_line_color",
                "roman_alpha",
                "roman_color",
                "roman_pill",
                "roman_scale",
                "trans_alpha",
                "trans_color",
                "trans_pill",
                "trans_scale",
            ][..],
        ),
    ] {
        if let Some(fields) = value.get_mut(section).and_then(Value::as_object_mut) {
            for field in ignored {
                fields.remove(*field);
            }
        }
    }
    if let Some(overlays) = value
        .get_mut("background")
        .and_then(|bg| bg.get_mut("overlays"))
        .and_then(Value::as_array_mut)
    {
        for fields in overlays.iter_mut().filter_map(Value::as_object_mut) {
            fields.remove("drift");
            fields.remove("drift_secs");
        }
    }
}

/// Match upstream's safe ranges for draw cost, pair bounds and font/row sizes.
fn sanitize(p: &mut Preset) {
    fn text(s: &mut String, max: usize) {
        *s = s.chars().filter(|c| !c.is_control()).take(max).collect();
    }
    fn limit(value: &mut f32, lo: f32, hi: f32) {
        *value = value.clamp(lo, hi);
    }
    fn optional(value: &mut Option<f32>, lo: f32, hi: f32) {
        if let Some(value) = value {
            limit(value, lo, hi);
        }
    }
    fn pair(lo: &mut f32, hi: &mut f32, least: f32, most: f32) {
        limit(lo, least, most);
        limit(hi, *lo, most);
    }

    text(&mut p.name, 200);
    text(&mut p.blurb, 600);
    text(&mut p.source, 200);
    p.creators.truncate(12);
    p.creators.iter_mut().for_each(|s| text(s, 100));
    if p.name.trim().is_empty() {
        p.name = p.id.clone();
    }
    for s in [
        &mut p.lyrics.font,
        &mut p.app.font,
        &mut p.now_playing.no_lyrics_text,
        &mut p.app.nav_item.playlists_label,
        &mut p.app.top_bar.logo_text,
    ] {
        text(s, 200);
    }
    let l = &mut p.lyrics;
    limit(&mut l.rem, 4.0, 64.0);
    l.font_rem
        .iter_mut()
        .for_each(|size| limit(&mut size[1], 0.5, 40.0));
    for [lo, _, hi] in [&mut l.font_vw, &mut l.font_vw_full].into_iter().flatten() {
        pair(lo, hi, 0.5, 40.0);
    }
    for [_, lo, _, hi] in &mut l.font_vw_steps {
        pair(lo, hi, 0.5, 40.0);
    }
    for [lo, _, hi] in [&mut l.padding_vw, &mut l.line_padding_vh]
        .into_iter()
        .flatten()
    {
        pair(lo, hi, 0.0, 4000.0);
    }
    limit(&mut l.fullscreen_scale, 0.25, 8.0);
    limit(&mut l.line_height, 0.5, 4.0);
    limit(&mut l.line_padding_rem, 0.0, 50.0);
    optional(&mut l.fullscreen_padding_rem, 0.0, 50.0);
    for scale in [&mut l.background_em, &mut l.rest_scale, &mut l.active_scale] {
        limit(scale, 0.1, 4.0);
    }
    for scale in [&mut l.hover_scale, &mut l.scroll_scale] {
        optional(scale, 0.1, 4.0);
    }
    optional(&mut l.instrumental_rem, 0.5, 40.0);
    optional(&mut l.resume_text_px, 1.0, 200.0);
    limit(&mut l.stroke_em, 0.0, 0.5);
    limit(&mut l.glow_rem, 0.0, 20.0);
    limit(&mut l.letter_wave.glow_rem, 0.0, 20.0);
    optional(&mut l.active_blur_from, 0.0, 64.0);
    for [_, blur] in [
        &mut l.past,
        &mut l.upcoming,
        &mut l.past_line_synced,
        &mut l.upcoming_line_synced,
    ]
    .into_iter()
    .flatten()
    {
        limit(blur, 0.0, 64.0);
    }

    let n = &mut p.now_playing;
    let c = &mut p.chrome;
    let a = &mut p.app;
    for px in [
        &mut n.title_px,
        &mut n.artist_px,
        &mut c.bar_title_px,
        &mut c.bar_byline_px,
        &mut a.heading_px,
        &mut a.header_title_px,
        &mut a.card_look.title_px,
        &mut a.card_look.play_glyph_px,
    ] {
        limit(px, 1.0, 400.0);
    }
    n.fullscreen_text_px
        .iter_mut()
        .flatten()
        .for_each(|px| limit(px, 1.0, 400.0));
    limit(&mut n.no_lyrics.rem, 0.1, 40.0);
    limit(&mut n.cover_play_px, 1.0, 1000.0);
    limit(&mut a.card_look.play_px, 1.0, 1000.0);
    limit(&mut a.row_look.height, 8.0, 1000.0);
    for scale in [&mut c.icon_scale, &mut c.transport_scale, &mut c.play_scale] {
        limit(scale, 0.1, 8.0);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn marketplace_cannot_replace_builtins_or_install_a_different_slug() {
        assert!(matches!(
            read(r#"{"id":"classic"}"#, "classic"),
            Err(Error::Invalid)
        ));
        assert!(matches!(
            read(r#"{"id":"another"}"#, "example-theme"),
            Err(Error::Invalid)
        ));
        for slug in ["../sneak", "foo%2fbar", "com1", "-bad", "MIXED"] {
            assert!(!valid_id(slug), "{slug}");
        }
    }

    #[test]
    fn upstream_non_mobile_fields_do_not_leak_into_the_renderer() {
        let theme = read(r#"{"id":"example-theme","lyrics":{"rem":0,"font_vw":[900,0,-900],"roman_scale":1.2},"app":{"sidebar_full_height":true}}"#, "example-theme").unwrap();
        assert_eq!(theme.lyrics.rem, 4.0);
        assert_eq!(theme.lyrics.font_vw, Some([40.0, 0.0, 40.0]));
        assert!(matches!(
            read(
                r#"{"id":"example-theme","future_field":true}"#,
                "example-theme"
            ),
            Err(Error::Incompatible)
        ));
    }

    #[test]
    fn installing_again_cannot_replace_a_theme_until_the_update_is_explicit() {
        let dir = tempfile::tempdir().unwrap();
        let id = "install-test";
        let initial = r#"{"id":"install-test","name":"Initial"}"#;
        let updated = r#"{"id":"install-test","name":"Updated"}"#;
        install(dir.path(), read(initial, id).unwrap(), initial, false).unwrap();
        assert!(matches!(
            install(dir.path(), read(updated, id).unwrap(), updated, false),
            Err(Error::Exists)
        ));
        assert_eq!(
            std::fs::read_to_string(dir.path().join("install-test.json")).unwrap(),
            initial
        );
        install(dir.path(), read(updated, id).unwrap(), updated, true).unwrap();
        assert_eq!(find(id).unwrap().name, "Updated");
        remove(dir.path(), id).unwrap();
        assert!(find(id).is_none());
        assert!(!dir.path().join("install-test.json").exists());
    }
}
