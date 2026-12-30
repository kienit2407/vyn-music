//! Settings › Themes: Aeri's community listings, with explicit install and update actions.

use std::collections::{HashMap, HashSet};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use crossbeam_channel::{Receiver, Sender};
use egui::{RichText, Sense, Ui, vec2};
use serde_json::Value;

use super::{App, widgets};
use crate::backend::Backend;
use crate::preset::{Preset, community};
use crate::theme::{self, icon};

const SITE: &str = "https://themes.aerimusic.app";
const PAGE_SIZE: usize = 30;
const MAX_PAGES: usize = 10;
const MAX_LIST_BYTES: usize = 8 * 1024 * 1024;

#[derive(Clone, Copy, Default, PartialEq, Eq)]
enum Sort {
    #[default]
    Popular,
    New,
}

impl Sort {
    fn key(self) -> &'static str {
        match self {
            Self::Popular => "popular",
            Self::New => "new",
        }
    }
}

#[derive(Clone)]
pub(super) struct Card {
    pub slug: String,
    pub name: String,
    pub author: String,
    pub blurb: String,
    image: Option<String>,
    downloads: u64,
    published: Option<u64>,
}

struct Page {
    cards: Vec<Card>,
    more: bool,
}

#[derive(Default)]
struct List {
    cards: Vec<Card>,
    pages: usize,
    pending: bool,
    failed: bool,
    more: bool,
}

#[derive(Clone)]
struct Version {
    version: u64,
    author: String,
}

enum Event {
    Listed(Sort, Option<Page>),
    Versions(Option<HashMap<String, Version>>),
    Installed(
        Option<String>,
        Option<String>,
        Result<&'static Preset, community::Error>,
    ),
    Preview(String, Option<egui::ColorImage>),
}

pub(super) struct Marketplace {
    open: bool,
    sort: Sort,
    query: String,
    popular: List,
    new: List,
    pub(super) new_seen: Option<u64>,
    versions: HashMap<String, Version>,
    checking: bool,
    checked: bool,
    launch_checked: bool,
    removing: Option<String>,
    installing: HashSet<String>,
    previews: HashMap<String, Option<egui::TextureHandle>>,
    tx: Sender<Event>,
    rx: Receiver<Event>,
}

impl Default for Marketplace {
    fn default() -> Self {
        let (tx, rx) = crossbeam_channel::unbounded();
        Self {
            open: false,
            sort: Sort::Popular,
            query: String::new(),
            popular: List::default(),
            new: List::default(),
            new_seen: None,
            versions: HashMap::new(),
            checking: false,
            checked: false,
            launch_checked: false,
            removing: None,
            installing: HashSet::new(),
            previews: HashMap::new(),
            tx,
            rx,
        }
    }
}

impl Marketplace {
    pub(super) fn load(new_seen: Option<String>) -> Self {
        Self {
            new_seen: new_seen.and_then(|s| s.parse().ok()),
            ..Self::default()
        }
    }

    fn list(&mut self, sort: Sort) -> &mut List {
        match sort {
            Sort::Popular => &mut self.popular,
            Sort::New => &mut self.new,
        }
    }

    pub(super) fn known(&self) -> impl Iterator<Item = &Card> {
        self.popular.cards.iter().chain(self.new.cards.iter())
    }

    fn ask(&mut self, backend: &Backend, sort: Sort) {
        let list = self.list(sort);
        if list.pending || list.pages >= MAX_PAGES || (list.pages > 0 && !list.more) {
            return;
        }
        list.pending = true;
        list.failed = false;
        let page = list.pages;
        let (tx, wake) = (self.tx.clone(), backend.clone());
        backend.spawn(async move {
            let path = format!(
                "/api/themes?sort={}&page={page}&limit={PAGE_SIZE}",
                sort.key()
            );
            let answer = get(&path, MAX_LIST_BYTES).await.and_then(|b| page_from(&b));
            let _ = tx.send(Event::Listed(sort, answer));
            wake.wake();
        });
    }

    fn check(&mut self, backend: &Backend) {
        if self.checking {
            return;
        }
        self.checking = true;
        let (tx, wake) = (self.tx.clone(), backend.clone());
        backend.spawn(async move {
            // Ask for the complete catalogue. The request contains no installed theme IDs.
            let result = get("/api/versions", MAX_LIST_BYTES)
                .await
                .and_then(|b| versions_from(&b));
            let _ = tx.send(Event::Versions(result));
            wake.wake();
        });
    }

    fn newer(&self, theme: &Preset) -> Option<&Version> {
        let installed = version_of(&theme.source, &theme.id)?;
        self.versions
            .get(&theme.id)
            .filter(|v| v.version > installed && theme.creators.first() == Some(&v.author))
    }

    fn install(
        &mut self,
        backend: &Backend,
        slug: &str,
        using: Option<String>,
        update: Option<Version>,
    ) {
        if !community::valid_id(slug)
            || community::builtin(slug)
            || !self.installing.insert(slug.to_owned())
        {
            return;
        }
        let (tx, wake, slug) = (self.tx.clone(), backend.clone(), slug.to_owned());
        let dir = backend.data_dir().join("themes");
        backend.spawn(async move {
            let suffix = if update.is_some() { "?update=1" } else { "" };
            let file = get(
                &format!("/api/themes/{slug}/download{suffix}"),
                community::MAX_BYTES,
            )
            .await;
            let answer = match file.and_then(|bytes| String::from_utf8(bytes).ok()) {
                Some(json) => {
                    let id = slug.clone();
                    tokio::task::spawn_blocking(move || {
                        let theme = community::read(&json, &id)?;
                        let replacing = update.is_some();
                        if let Some(update) = update {
                            if !version_of(&theme.source, &theme.id)
                                .is_some_and(|v| v >= update.version)
                                || theme.creators.first() != Some(&update.author)
                            {
                                return Err(community::Error::Invalid);
                            }
                        }
                        community::install(&dir, theme, &json, replacing)
                    })
                    .await
                    .unwrap_or(Err(community::Error::Write))
                }
                None => {
                    let _ = tx.send(Event::Installed(
                        Some(slug),
                        using,
                        Err(community::Error::Download),
                    ));
                    wake.wake();
                    return;
                }
            };
            let _ = tx.send(Event::Installed(Some(slug), using, answer));
            wake.wake();
        });
    }

    fn preview(&mut self, backend: &Backend, path: &str) -> Option<&egui::TextureHandle> {
        if !self.previews.contains_key(path) {
            // One bounded preview per visible card. Failed previews leave the neutral swatch.
            let (tx, wake) = (self.tx.clone(), backend.clone());
            self.previews.insert(path.to_owned(), None);
            let path = path.to_owned();
            backend.spawn(async move {
                let image = match get(&path, 1024 * 1024).await {
                    Some(bytes) => tokio::task::spawn_blocking(move || preview_image(&bytes))
                        .await
                        .ok()
                        .flatten(),
                    None => None,
                };
                let _ = tx.send(Event::Preview(path, image));
                wake.wake();
            });
        }
        self.previews.get(path).and_then(Option::as_ref)
    }
}

pub(super) fn poll(app: &mut App, ctx: &egui::Context) {
    if !app.theme_marketplace.launch_checked && ctx.input(|i| i.time) >= 5.0 {
        app.theme_marketplace.launch_checked = true;
        if !app.theme_marketplace.checked && !community::installed().is_empty() {
            app.theme_marketplace.check(&app.backend);
        }
    }
    while let Ok(event) = app.theme_marketplace.rx.try_recv() {
        match event {
            Event::Listed(sort, answer) => {
                let list = app.theme_marketplace.list(sort);
                list.pending = false;
                list.failed = answer.is_none();
                if let Some(page) = answer {
                    for card in page.cards {
                        if !list.cards.iter().any(|seen| seen.slug == card.slug) {
                            list.cards.push(card);
                        }
                    }
                    list.pages += 1;
                    list.more = page.more && list.pages < MAX_PAGES;
                }
            }
            Event::Versions(answer) => {
                app.theme_marketplace.checking = false;
                app.theme_marketplace.checked = true;
                if let Some(versions) = answer {
                    app.theme_marketplace.versions = versions;
                } else if app.settings_open && app.settings_tab == super::pages::SettingsTab::Themes
                {
                    app.toast(tr!("mobile-themes-versions-failed"));
                }
            }
            Event::Installed(slug, switch_from, result) => {
                if let Some(slug) = slug {
                    app.theme_marketplace.installing.remove(&slug);
                }
                match result {
                    Ok(theme) => {
                        if app.theme_id == theme.id
                            || switch_from.as_deref() == Some(app.theme_id.as_str())
                        {
                            apply(app, &theme.id);
                        } else if app.lyric_prefs.look.as_deref() == Some(theme.id.as_str()) {
                            app.chrome_applied = Some(String::new());
                        }
                        app.toast(tr!("mobile-themes-installed", name = theme.name.as_str()));
                    }
                    Err(error) => app.toast(match error {
                        community::Error::Invalid => tr!("mobile-themes-invalid"),
                        community::Error::Incompatible => tr!("mobile-themes-unsupported"),
                        community::Error::Capacity => tr!("mobile-themes-limit"),
                        community::Error::Write => tr!("mobile-themes-write-error"),
                        community::Error::Download => tr!("mobile-themes-download-failed"),
                        community::Error::Exists => tr!("mobile-themes-already-installed"),
                    }),
                }
            }
            Event::Preview(path, image) => {
                let texture =
                    image.map(|image| ctx.load_texture(&path, image, egui::TextureOptions::LINEAR));
                app.theme_marketplace.previews.insert(path, texture);
            }
        }
        ctx.request_repaint();
    }
}

pub(super) fn apply(app: &mut App, slug: &str) {
    app.theme_id = slug.to_owned();
    crate::preset::set_active(slug);
    if app.chrome_applied.is_some() {
        app.chrome_applied = Some(String::new());
    }
    app.art_key = None;
    app.request_art();
}

pub(super) fn show(app: &mut App, ui: &mut Ui) {
    let expanded = app.theme_marketplace.open;
    let title = if expanded {
        tr!("mobile-themes-community")
    } else {
        tr!("mobile-themes-browse")
    };
    ui.horizontal_wrapped(|ui| {
        if widgets::pill(
            ui,
            title,
            Some(if expanded {
                icon::CHEVRON_UP
            } else {
                icon::CHEVRON_DOWN
            }),
            false,
        )
        .clicked()
        {
            app.theme_marketplace.open = !expanded;
        }
        if widgets::pill(ui, tr!("mobile-themes-import"), None, false).clicked() {
            import(app);
        }
    });
    if !app.theme_marketplace.open {
        return;
    }
    for sort in [Sort::Popular, Sort::New] {
        let list = app.theme_marketplace.list(sort);
        if list.pages == 0 && !list.failed {
            app.theme_marketplace.ask(&app.backend, sort);
        }
    }
    ui.add_space(6.0);
    let new_count = app.theme_marketplace.new_seen.map_or(0, |last| {
        app.theme_marketplace
            .new
            .cards
            .iter()
            .filter(|card| {
                card.published
                    .is_some_and(|time| time > last && days_since(time).is_some())
            })
            .count()
    });
    let new_label = if new_count > 0 && app.theme_marketplace.sort == Sort::Popular {
        tr!("mobile-themes-new-count", count = new_count)
    } else {
        tr!("mobile-themes-new").to_owned()
    };
    ui.horizontal_wrapped(|ui| {
        for (sort, title) in [
            (Sort::Popular, tr!("mobile-themes-popular")),
            (Sort::New, new_label.as_str()),
        ] {
            if widgets::pill(ui, title, None, app.theme_marketplace.sort == sort).clicked() {
                app.theme_marketplace.sort = sort;
            }
        }
    });
    let sort = app.theme_marketplace.sort;
    if sort == Sort::New {
        let newest = app
            .theme_marketplace
            .new
            .cards
            .iter()
            .filter_map(|c| c.published)
            .filter(|&time| days_since(time).is_some())
            .max();
        app.theme_marketplace.new_seen = app.theme_marketplace.new_seen.max(newest);
    }
    if !community::installed().is_empty() {
        if !app.theme_marketplace.checked {
            app.theme_marketplace.check(&app.backend);
        }
        let check = ui.add_enabled_ui(!app.theme_marketplace.checking, |ui| {
            widgets::pill(ui, tr!("mobile-themes-check-updates"), None, false)
        });
        if check.inner.clicked() {
            app.theme_marketplace.check(&app.backend);
        }
    }
    ui.add_sized(
        [ui.available_width(), 48.0],
        egui::TextEdit::singleline(&mut app.theme_marketplace.query)
            .char_limit(100)
            .hint_text(tr!("mobile-themes-search")),
    );
    if let Some(slug) = linked_id(&app.theme_marketplace.query).map(str::to_owned) {
        ui.horizontal_wrapped(|ui| {
            note(ui, &slug);
            actions(app, ui, &slug);
        });
        return;
    }
    let words: Vec<String> = app
        .theme_marketplace
        .query
        .split_whitespace()
        .map(str::to_lowercase)
        .collect();
    let list = app.theme_marketplace.list(sort);
    let cards: Vec<_> = list
        .cards
        .iter()
        .filter(|card| {
            let found = format!("{} {} {}", card.name, card.author, card.blurb).to_lowercase();
            words.iter().all(|word| found.contains(word))
        })
        .cloned()
        .collect();
    let (pending, failed, more) = (list.pending, list.failed, list.more);
    if cards.is_empty() && !pending && !failed {
        note(ui, tr!("mobile-themes-no-results"));
    }
    show_cards(app, ui, &cards, sort == Sort::New);
    if pending {
        ui.horizontal(|ui| {
            ui.spinner();
            note(ui, tr!("mobile-themes-loading"));
        });
    } else if failed {
        note(ui, tr!("mobile-themes-load-failed"));
        if widgets::pill(ui, tr!("mobile-themes-retry"), None, false).clicked() {
            app.theme_marketplace.ask(&app.backend, sort);
        }
    } else if more && widgets::pill(ui, tr!("mobile-themes-more"), None, false).clicked() {
        app.theme_marketplace.ask(&app.backend, sort);
    }
    ui.add_space(12.0);
}

fn import(app: &App) {
    let backend = app.backend.clone();
    let tx = app.theme_marketplace.tx.clone();
    let using = app.theme_id.clone();
    let dir = backend.data_dir().join("themes");
    crate::documents::import(crate::documents::Kind::Settings, move |picked| {
        let answer = picked
            .map_err(|_| community::Error::Invalid)
            .and_then(community::read_file)
            .and_then(|(theme, json)| community::install(&dir, theme, &json, false));
        let _ = tx.send(Event::Installed(None, Some(using), answer));
        backend.wake();
    });
}

pub(super) fn show_cards(app: &mut App, ui: &mut Ui, cards: &[Card], recent: bool) {
    for card in cards {
        ui.push_id(&card.slug, |ui| {
            egui::Frame::new()
                .fill(theme::glass_panel(0.09))
                .corner_radius(theme::panel_radius())
                .inner_margin(egui::Margin::same(10))
                .show(ui, |ui| {
                    ui.set_width(ui.available_width());
                    ui.horizontal(|ui| {
                        let (frame, _) = ui.allocate_exact_size(vec2(68.0, 50.0), Sense::hover());
                        ui.painter()
                            .rect_filled(frame, 8.0, theme::glass_panel(0.14));
                        if ui.is_rect_visible(frame)
                            && let Some(path) = card.image.as_deref()
                            && let Some(texture) = app.theme_marketplace.preview(&app.backend, path)
                        {
                            egui::Image::from_texture((texture.id(), texture.size_vec2()))
                                .corner_radius(8)
                                .paint_at(ui, frame);
                        } else {
                            widgets::icon_at(
                                ui,
                                frame.center(),
                                icon::SPARKLES,
                                20.0,
                                theme::text_dim(),
                            );
                        }
                        ui.vertical(|ui| {
                            ui.label(
                                egui::RichText::new(&card.name)
                                    .font(theme::semibold(15.0))
                                    .color(theme::text()),
                            );
                            if !card.author.is_empty() {
                                note(ui, &card.author);
                            }
                        });
                    });
                    ui.horizontal_wrapped(|ui| {
                        if recent {
                            if let Some(days) = card.published.and_then(days_since) {
                                note(ui, &tr!("mobile-themes-age", days = days));
                            }
                        } else {
                            note(
                                ui,
                                &tr!("mobile-themes-download-count", count = card.downloads),
                            );
                        }
                        actions(app, ui, &card.slug);
                    });
                });
        });
    }
}

fn actions(app: &mut App, ui: &mut Ui, slug: &str) {
    if app.theme_marketplace.installing.contains(slug) {
        ui.spinner();
        note(ui, tr!("mobile-themes-installing"));
    } else if let Some(theme) = community::find(slug) {
        if app.theme_id == slug {
            note(ui, tr!("mobile-themes-selected"));
        } else if widgets::pill(ui, tr!("mobile-themes-apply"), None, false).clicked() {
            apply(app, slug);
        }
        show_update(app, ui, theme);
    } else if widgets::pill(ui, tr!("mobile-themes-install"), Some(icon::DOWNLOAD), true).clicked()
    {
        app.theme_marketplace
            .install(&app.backend, slug, Some(app.theme_id.clone()), None);
    }
}

pub(super) fn show_update(app: &mut App, ui: &mut Ui, theme: &Preset) {
    if let Some(update) = app.theme_marketplace.newer(theme).cloned() {
        let pending = app.theme_marketplace.installing.contains(&theme.id);
        let label = tr!("mobile-themes-update", version = update.version);
        if ui
            .add_enabled_ui(!pending, |ui| widgets::pill(ui, &label, None, true))
            .inner
            .clicked()
        {
            app.theme_marketplace
                .install(&app.backend, &theme.id, None, Some(update));
        }
    }
}

pub(super) fn installed_controls(app: &mut App, ui: &mut Ui) {
    let installed = community::installed();
    if installed.is_empty() {
        return;
    }
    super::pages::section_label(ui, tr!("mobile-themes-installed-heading"), None);
    for theme in installed {
        ui.push_id(&theme.id, |ui| {
            ui.horizontal_wrapped(|ui| {
                note(ui, &short(&theme.name, 35));
                if app.theme_id == theme.id {
                    note(ui, tr!("mobile-themes-selected"));
                } else if widgets::pill(ui, tr!("mobile-themes-apply"), None, false).clicked() {
                    apply(app, &theme.id);
                }
                show_update(app, ui, theme);
                let pending = app.theme_marketplace.installing.contains(&theme.id);
                if ui
                    .add_enabled_ui(!pending, |ui| {
                        widgets::pill(ui, tr!("mobile-themes-remove"), None, false)
                    })
                    .inner
                    .clicked()
                {
                    app.theme_marketplace.removing = Some(theme.id.clone());
                }
            });
            if app.theme_marketplace.removing.as_deref() == Some(theme.id.as_str()) {
                note(
                    ui,
                    &tr!("mobile-themes-remove-question", name = theme.name.as_str()),
                );
                ui.horizontal_wrapped(|ui| {
                    if widgets::pill(ui, tr!("mobile-themes-cancel"), None, false).clicked() {
                        app.theme_marketplace.removing = None;
                    }
                    if widgets::pill(ui, tr!("mobile-themes-remove"), None, true).clicked() {
                        app.theme_marketplace.removing = None;
                        if community::remove(&app.backend.data_dir().join("themes"), &theme.id)
                            .is_ok()
                        {
                            if app.theme_id == theme.id {
                                apply(app, crate::preset::DEFAULT_ID);
                            }
                            if app.lyric_prefs.look.as_deref() == Some(theme.id.as_str()) {
                                app.lyric_prefs.look = None;
                                app.chrome_applied = Some(String::new());
                            }
                        } else {
                            app.toast(tr!("mobile-themes-remove-error"));
                        }
                    }
                });
            }
        });
    }
}

fn note(ui: &mut Ui, text: &str) {
    ui.label(
        RichText::new(text)
            .font(theme::regular(12.5))
            .color(theme::text_dim()),
    );
}

fn days_since(time: u64) -> Option<u64> {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .ok()?
        .as_millis() as u64;
    Some(now.checked_sub(time)? / 86_400_000)
}

fn page_from(bytes: &[u8]) -> Option<Page> {
    let json: Value = serde_json::from_slice(bytes).ok()?;
    let mut seen = HashSet::new();
    let cards = json["items"]
        .as_array()?
        .iter()
        .take(PAGE_SIZE)
        .filter_map(|item| {
            let slug = item["slug"].as_str()?;
            if !community::valid_id(slug) || community::builtin(slug) || !seen.insert(slug) {
                return None;
            }
            let first_creator = item["body"]["__creators"]
                .as_array()
                .filter(|_| item["official"] == true)
                .and_then(|a| a.first())
                .and_then(Value::as_str);
            let image = [&item["image"], &item["card"]]
                .into_iter()
                .filter_map(Value::as_str)
                .find(|path| valid_image(path))
                .map(str::to_owned);
            Some(Card {
                slug: slug.to_owned(),
                name: short(
                    item["name"]
                        .as_str()
                        .filter(|n| !n.trim().is_empty())
                        .unwrap_or(slug),
                    60,
                ),
                author: short(
                    first_creator
                        .or_else(|| item["owner"]["name"].as_str())
                        .or_else(|| item["owner"]["login"].as_str())
                        .unwrap_or_default(),
                    40,
                ),
                blurb: short(item["blurb"].as_str().unwrap_or_default(), 200),
                image,
                published: item["publishedAt"].as_u64().filter(|&v| v > 0),
                downloads: item["downloads"].as_u64().unwrap_or_default(),
            })
        })
        .collect();
    Some(Page {
        cards,
        more: json["more"] == true,
    })
}

fn versions_from(bytes: &[u8]) -> Option<HashMap<String, Version>> {
    let json: Value = serde_json::from_slice(bytes).ok()?;
    Some(
        json["items"]
            .as_array()?
            .iter()
            .take(2000)
            .filter_map(|item| {
                let id = item["slug"].as_str().filter(|id| community::valid_id(id))?;
                let author = item["by"].as_str().filter(|author| author.len() <= 400)?;
                let version = item["version"].as_u64().filter(|&v| v > 0)?;
                Some((
                    id.to_owned(),
                    Version {
                        version,
                        author: author.to_owned(),
                    },
                ))
            })
            .collect(),
    )
}

fn version_of(source: &str, id: &str) -> Option<u64> {
    let tail = source.rsplit(" | ").next()?;
    let path = tail
        .strip_prefix("Aeri themes: ")
        .or_else(|| tail.strip_prefix("ytm-rs themes: "))?
        .strip_prefix(SITE)?
        .strip_prefix("/theme/")?;
    let value = path.strip_prefix(id)?.strip_prefix(" v")?;
    value
        .bytes()
        .all(|b| b.is_ascii_digit())
        .then(|| value.parse().ok())
        .flatten()
        .filter(|&v| v > 0)
}

fn linked_id(link: &str) -> Option<&str> {
    let word = link.trim().split(['?', '#']).next()?;
    let slug = word
        .strip_prefix("aeri://theme/")
        .or_else(|| word.strip_prefix("ytm-rs://theme/"))
        .or_else(|| {
            word.strip_prefix(SITE)
                .and_then(|path| path.strip_prefix("/theme/"))
        })?;
    let slug = slug.trim_end_matches('/');
    (community::valid_id(slug) && !community::builtin(slug)).then_some(slug)
}

fn short(text: &str, max: usize) -> String {
    text.chars().filter(|c| !c.is_control()).take(max).collect()
}

fn valid_image(path: &str) -> bool {
    let Some((name, ext)) = path.strip_prefix("/media/").and_then(|f| f.split_once('.')) else {
        return false;
    };
    name.len() == 32
        && name
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
        && matches!(ext, "png" | "jpg" | "webp")
}

async fn get(path: &str, cap: usize) -> Option<Vec<u8>> {
    let mut response = crate::proxy::apply(reqwest::Client::builder())
        .user_agent(concat!("Vyn/", env!("CARGO_PKG_VERSION")))
        .connect_timeout(Duration::from_secs(6))
        .timeout(Duration::from_secs(16))
        .redirect(reqwest::redirect::Policy::none())
        .build()
        .ok()?
        .get(format!("{SITE}{path}"))
        .send()
        .await
        .ok()?;
    if !response.status().is_success() || response.content_length().is_some_and(|n| n > cap as u64)
    {
        return None;
    }
    let mut bytes = Vec::new();
    while let Some(chunk) = response.chunk().await.ok()? {
        if chunk.len() > cap - bytes.len() {
            return None;
        }
        bytes.extend_from_slice(&chunk);
    }
    Some(bytes)
}

fn preview_image(bytes: &[u8]) -> Option<egui::ColorImage> {
    let mut reader = image::ImageReader::new(std::io::Cursor::new(bytes))
        .with_guessed_format()
        .ok()?;
    let mut limits = image::Limits::default();
    limits.max_image_width = Some(4096);
    limits.max_image_height = Some(4096);
    limits.max_alloc = Some(32 * 1024 * 1024);
    reader.limits(limits);
    let preview = reader.decode().ok()?.thumbnail(136, 100).to_rgba8();
    let size = [preview.width() as usize, preview.height() as usize];
    Some(egui::ColorImage::from_rgba_unmultiplied(
        size,
        preview.as_raw(),
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_page_filters_duplicates_builtins_and_offsite_preview_urls() {
        let answer = br#"{"more":true,"items":[
            {"slug":"classic"},
            {"slug":"../bad"},
            {"slug":"example-theme","name":"Demo","image":"https://example.com/image.png","card":"/media/0123456789abcdef0123456789abcdef.png"},
            {"slug":"example-theme","name":"Duplicate"}
        ]}"#;
        let page = page_from(answer).unwrap();
        assert!(page.more);
        assert_eq!(page.cards.len(), 1);
        assert_eq!(page.cards[0].name, "Demo");
        assert_eq!(
            page.cards[0].image.as_deref(),
            Some("/media/0123456789abcdef0123456789abcdef.png")
        );
    }

    #[test]
    fn update_requires_marketplace_source_same_id_and_matching_creator() {
        let theme = community::read(r#"{"id":"example-theme","source":"Aeri themes: https://themes.aerimusic.app/theme/example-theme v1","creators":["Creator"]}"#, "example-theme").unwrap();
        let mut state = Marketplace::default();
        let slug = "example-theme";
        state.versions.insert(
            slug.into(),
            Version {
                version: 2,
                author: "Different creator".into(),
            },
        );
        assert!(state.newer(&theme).is_none());
        state.versions.get_mut(slug).unwrap().author = "Creator".into();
        assert_eq!(state.newer(&theme).unwrap().version, 2);
        assert_eq!(
            version_of(
                "Aeri themes: https://example.invalid/theme/example-theme v1",
                slug
            ),
            None
        );
        assert_eq!(version_of(&theme.source, "another-theme"), None);
    }
}
