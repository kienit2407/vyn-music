//! Device metadata stays local and independent of the optional Google account.
use super::super::mobile_local_library::{Group, GroupKey, is_imported_id, is_youtube_metadata_id};
use super::*;
use crate::model::{Thumb, Track};
use std::collections::{HashMap, HashSet};
use std::hash::{Hash, Hasher};

#[derive(Default)]
pub(in crate::ui) struct View {
    youtube: bool,
    device_tab: Option<LibTab>,
    detail: Option<Detail>,
    editor: Option<Session>,
    device_find: super::super::find::ListFind,
    youtube_find: super::super::find::ListFind,
    playlist_tracks: Option<(String, u64, std::rc::Rc<Vec<Track>>)>,
    artwork_stamp: Option<u64>,
    artwork: HashMap<String, Vec<Thumb>>,
}
#[derive(Clone, Debug, Hash, PartialEq, Eq)]
enum Detail {
    Playlist(String),
    LegacyImports(String),
    Album(GroupKey),
    Artist(GroupKey),
    Recap,
    Cached,
    Recognized,
}
enum Editor {
    New {
        title: String,
        description: String,
        tracks: Vec<Track>,
    },
    Pick {
        tracks: Vec<Track>,
        query: String,
    },
    Edit {
        id: String,
        title: String,
        description: String,
    },
    Delete {
        id: String,
        title: String,
    },
}
struct Session {
    editor: Editor,
    opened: Option<f64>,
    closing: Option<(f64, f32)>,
    close: bool,
    bounds: Option<Rect>,
}

pub(in crate::ui) fn device_context(app: &App) -> bool {
    matches!(app.page, Page::Library(LibTab::Uploads | LibTab::Downloads | LibTab::History))
}
pub(super) fn normalize(app: &mut App) {
    if !matches!(app.page, Page::Library(_)) {
        return;
    }
    app.mobile_library_view.youtube = crate::native_google::profile().is_some()
        && app.page == Page::Library(LibTab::Playlists);
    if !matches!(app.mobile_library_view.detail, Some(Detail::Recap | Detail::Recognized | Detail::Cached))
        || (matches!(app.mobile_library_view.detail, Some(Detail::Cached))
            && app.page != Page::Library(LibTab::Downloads))
    {
        app.mobile_library_view.detail = None;
    }
    app.mobile_library_view.editor = None;
    if app.page == Page::Library(LibTab::Podcasts) {
        app.page = Page::Library(LibTab::Playlists);
    }
}
pub(in crate::ui) fn visit(app: &mut App) {
    normalize(app);
    if device_context(app) {
        app.mobile_library_view.artwork_stamp = None;
        if let Page::Library(tab) = app.page {
            if app.mobile_library_view.device_tab != Some(tab) {
                app.mobile_library_view.detail = None;
            }
            app.mobile_library_view.device_tab = Some(tab);
        }
        app.read_downloads();
    }
    app.loading = false;
    app.load_failed = false;
    app.offline = false;
    app.page_load = app.next_load();
}
pub(super) fn cached(app: &App) -> bool {
    !device_context(app) || app.downloads.is_some()
}
pub(in crate::ui) fn scroll_key(app: &App) -> egui::Id {
    if device_context(app) {
        egui::Id::new(("device-library", &app.mobile_library_view.detail))
    } else {
        egui::Id::new((
            "youtube-library",
            crate::native_google::library().selected.map(|p| p.id),
        ))
    }
}
pub(in crate::ui) fn detail_open(app: &App) -> bool {
    matches!(app.page, Page::Library(_))
        && device_context(app)
        && app.mobile_library_view.detail.is_some()
}
pub(in crate::ui) fn detail_playlist_id(app: &App) -> Option<&str> {
    if detail_open(app)
        && let Some(Detail::Playlist(id)) = &app.mobile_library_view.detail
    {
        Some(id)
    } else {
        None
    }
}
pub(in crate::ui) fn close_detail(app: &mut App) {
    app.mobile_library_view.detail = None;
    app.selection.clear();
}
pub(super) fn open_library(app: &mut App) {
    app.mobile_library_view.youtube = false;
    close_detail(app);
    if app.page != Page::Library(LibTab::Playlists) {
        app.go(Page::Library(LibTab::Playlists));
    } else {
        visit(app);
    }
}
fn change_source(app: &mut App, youtube: bool) {
    if app.mobile_library_view.youtube == youtube {
        return;
    }
    app.mobile_library_view.youtube = youtube;
    app.selection.clear();
    app.find.swap_mobile_filter(&mut Default::default());
    if youtube {
        app.page = Page::Library(LibTab::Playlists);
    } else {
        app.page = Page::Library(
            app.mobile_library_view
                .device_tab
                .unwrap_or(LibTab::Playlists),
        );
    }
    app.page_loaded();
}
fn library_filter_motion() -> egui::Id {
    egui::Id::unique("mobile-library-filter-content-motion")
}
fn change_tab(app: &mut App, ctx: &egui::Context, tab: LibTab) {
    if app.page == Page::Library(tab) {
        app.refresh();
        return;
    }
    close_detail(app);
    app.page = Page::Library(tab);
    let page_changed = app.page_changed;
    app.page_loaded();
    // A filter is not a new page: keep the existing title, chip rail and
    // page-arrival clock instead of fading/sliding the whole Library again.
    app.page_changed = page_changed;
    let now = ctx.input(|i| i.time);
    ctx.data_mut(|d| d.insert_temp(library_filter_motion(), (tab, page_changed, now)));
    ctx.request_repaint();
}
fn filter_content_opacity(start: f64, now: f64, duration: f64) -> f32 {
    let t = ((now - start) / duration.max(0.001)).clamp(0.0, 1.0) as f32;
    0.75 + 0.25 * (1.0 - (1.0 - t).powi(3))
}
const TABS: [LibTab; 8] = [
    LibTab::Playlists,
    LibTab::Saved,
    LibTab::Songs,
    LibTab::Albums,
    LibTab::Artists,
    LibTab::History,
    LibTab::Uploads,
    LibTab::Downloads,
];
fn label(tab: LibTab) -> &'static str {
    if tab == LibTab::Uploads {
        crate::tr!("mobile-device-imports")
    } else {
        tab.label()
    }
}
fn imported(app: &App) -> Vec<Track> {
    app.downloads
        .as_deref()
        .unwrap_or_default()
        .iter()
        .filter(|t| is_imported_id(&t.id))
        .cloned()
        .collect()
}
fn fail(app: &mut App) {
    app.toast(crate::tr!("mobile-device-library-write-failed"));
}
fn play_ordered(
    app: &mut App,
    tracks: &[Track],
    order: &[usize],
    picked: Option<usize>,
    shuffled: bool,
) {
    // Device metadata is never a streaming source. Every queued track must be
    // a strict imported ID with an existing playback file.
    let mut local = Vec::new();
    let mut index = None;
    for &i in order {
        let Some(t) = tracks.get(i) else { continue };
        if is_imported_id(&t.id)
            && !(app.hide_explicit && t.explicit)
            && crate::downloads::playback_file(&t.id, false, app.hide_explicit).is_some()
        {
            if picked == Some(i) {
                index = Some(local.len());
            }
            let mut t = t.clone();
            t.thumbs.clear();
            t.stands_for = None;
            t.artists.iter_mut().for_each(|a| a.id = None);
            if let Some(a) = &mut t.album {
                a.id = None;
            }
            local.push(t);
        }
    }
    if shuffled {
        super::super::shuffle::shuffle(&mut local, &[], |t| t);
    }
    if let Some(start) = if picked.is_some() {
        index
    } else if local.is_empty() {
        None
    } else {
        Some(0)
    } {
        app.actions.push(Action::PlayOffline(local, start));
    } else {
        app.toast(crate::tr!("mobile-device-file-unavailable"));
    }
}
/// A document picker can finish after the user switches screens.
pub(super) fn poll_import(app: &mut App, ctx: &egui::Context) {
    if let Some(result) = ctx.data_mut(|d|
        d.remove_temp::<Option<Result<(Track, bool), ()>>>(egui::Id::unique("mobile-cache-picker")).flatten()
    ) {
        match result {
            Ok((track, retained)) => {
                if retained {
                    app.toast(crate::tr!("mobile-file-cached"));
                } else if crate::mobile_audio_cache::is_id(&track.id) {
                    app.toast(crate::tr!("mobile-cached-not-retained"));
                }
                app.actions.push(Action::PlayOffline(vec![track], 0));
            }
            Err(()) => app.toast(crate::tr!("mobile-no-file-cached")),
        }
    }
    if ctx.data_mut(|d| d.remove_temp::<bool>(egui::Id::unique("mobile-import-unconfirmed"))).unwrap_or_default() {
        app.toast(crate::tr!("mobile-no-files-imported"));
    }
    let key = egui::Id::unique("mobile-import-result");
    if let Some((added, duplicates, failed)) = ctx
        .data_mut(|d| d.remove_temp::<(usize, usize, usize)>(key))
    {
        if added > 0 {
            app.read_downloads();
        }
        app.toast(crate::tr!(
            "mobile-local-import-summary",
            added = added,
            duplicates = duplicates,
            failed = failed
        ));
    }
}
fn import_button(ui: &mut Ui) {
    let key = egui::Id::unique("mobile-import-result");
    if widgets::pill(
        ui,
        crate::tr!("mobile-local-import"),
        Some(icon::FOLDER_OPEN),
        true,
    )
    .clicked()
    {
        let ctx = ui.ctx().clone();
        crate::documents::audio(move |picked| {
            let mut report = (0usize, 0usize, 0usize);
            match picked {
                Ok(batch) => {
                    for path in &batch.files {
                        match crate::downloads::local_import::import(path) {
                            Ok(true) => report.0 += 1,
                            Ok(false) => report.1 += 1,
                            Err(_) => report.2 += 1,
                        }
                    }
                }
                Err(()) => {
                    // The native picker reports cancellation and inaccessible files
                    // identically. No per-file import ran, so do not invent a failure count.
                    ctx.data_mut(|d| d.insert_temp(egui::Id::unique("mobile-import-unconfirmed"), true));
                    ctx.request_repaint();
                    return;
                }
            }
            ctx.data_mut(|d| {
                let sum = d.get_temp_mut_or_insert_with(key, || (0usize, 0usize, 0usize));
                sum.0 += report.0;
                sum.1 += report.1;
                sum.2 += report.2;
            });
            ctx.request_repaint();
        });
    }
    widgets::note(
        ui,
        crate::tr!("mobile-local-import-hint"),
        theme::regular(13.0),
        secondary(),
    );
}
// Device saves references, not audio. Catalog references can only open the
// official service; imported files retain the existing local playback path.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum DeviceRow {
    Local,
    MissingFile,
    Online,
    Invalid,
}
fn device_row(id: &str, present: bool) -> DeviceRow {
    if is_imported_id(id) {
        if present {
            DeviceRow::Local
        } else {
            DeviceRow::MissingFile
        }
    } else if is_youtube_metadata_id(id) {
        DeviceRow::Online
    } else {
        DeviceRow::Invalid
    }
}
fn official_watch_url(id: &str) -> Option<String> {
    is_youtube_metadata_id(id).then(|| format!("https://music.youtube.com/watch?v={id}"))
}
fn online_current(app: &App, t: &Track) -> bool {
    is_youtube_metadata_id(&t.id)
        && (app.current_id() == Some(t.id.as_str())
            || (!app.buffering
                && app.audio.status.started(app.generation)
                && app.playing_id() == Some(t.id.as_str())))
}
fn open_online(app: &mut App, t: &Track) {
    if app.hide_explicit && t.explicit {
        return;
    }
    if let Some(url) = official_watch_url(&t.id) {
        // User-initiated OS link handoff only. Never enqueue an online ID or
        // ask the app's backend to retrieve a stream.
        if crate::open::url(url.as_str()).is_err() {
            app.toast(crate::tr!("mobile-device-open-online-failed"));
        }
    } else {
        app.toast(crate::tr!("mobile-device-link-unavailable"));
    }
}
fn activate_row(app: &mut App, tracks: &[Track], order: &[usize], i: usize) {
    let Some(t) = tracks.get(i) else {
        return;
    };
    if app.hide_explicit && t.explicit {
        return;
    }
    if is_youtube_metadata_id(&t.id) {
        if online_current(app, t) {
            app.actions.push(Action::OpenNowPlaying(true));
        }
        // A different catalog reference opens the row's action menu, never
        // an automatic external app handoff or a stream request.
    } else if is_imported_id(&t.id) {
        play_ordered(app, tracks, order, Some(i), false);
    } else {
        app.toast(crate::tr!("mobile-device-link-unavailable"));
    }
}
fn local_play_controls(
    app: &mut App,
    ui: &mut Ui,
    tracks: &[Track],
    order: &[usize],
    shuffle: bool,
) {
    let ids = local_ids(app);
    let online = tracks.iter().any(|t| is_youtube_metadata_id(&t.id));
    let playable = order.iter().any(|&i| {
        tracks
            .get(i)
            .is_some_and(|t| ids.contains(&t.id) && !(app.hide_explicit && t.explicit))
    });
    if playable {
        super::home_rail(ui, "library-local-play-controls", |ui| ui.horizontal(|ui| {
            if widgets::pill(
                ui,
                if online {
                    crate::tr!("mobile-device-play-local")
                } else {
                    crate::tr!("ui-play")
                },
                Some(icon::PLAY),
                true,
            )
            .clicked()
            {
                play_ordered(app, tracks, order, None, false);
            }
            if shuffle
                && widgets::pill(
                    ui,
                    if online {
                        crate::tr!("mobile-device-shuffle-local")
                    } else {
                        crate::tr!("ui-shuffle")
                    },
                    Some(icon::SHUFFLE),
                    false,
                )
                .clicked()
            {
                play_ordered(app, tracks, order, None, true);
            }
        }).inner);
    }
    if !online && !playable
        && order.iter().any(|&i| {
            tracks
                .get(i)
                .is_some_and(|t| is_imported_id(&t.id) && !ids.contains(&t.id))
        })
    {
        widgets::note(
            ui,
            crate::tr!("mobile-device-file-unavailable"),
            theme::regular(12.5),
            secondary(),
        );
    }
}
fn row_menu(
    app: &mut App,
    ui: &mut Ui,
    t: &Track,
    playlist: Option<&str>,
    i: usize,
    n: usize,
    manual: bool,
    open_for_row: bool,
) {
    let button = button(
        ui,
        icon::ELLIPSIS_VERTICAL,
        crate::tr!("mobile-device-track-actions"),
        false,
    );
    // A catalog row tap reveals the same explicit actions as its ⋯ button.
    // The official source opens only if the user then chooses that action.
    let popup = widgets::menu_popup(&button);
    let popup = if open_for_row {
        popup.open_memory(Some(egui::SetOpenCommand::Bool(true)))
    } else {
        popup
    };
    popup.show(|ui| {
        widgets::menu_body(ui, 210.0);
        widgets::mobile_menu_scroll(ui, |ui| {
        if is_youtube_metadata_id(&t.id) && !(app.hide_explicit && t.explicit) {
            if online_current(app, t)
                && widgets::menu_action(
                    ui,
                    Some(icon::PLAY),
                    crate::tr!("mobile-device-now-playing"),
                )
            {
                app.actions.push(Action::OpenNowPlaying(true));
                ui.close();
            }
            if widgets::menu_action(
                ui,
                Some(icon::LINK),
                crate::tr!("mobile-device-open-online"),
            ) {
                open_online(app, t);
                ui.close();
            }
            ui.separator();
        }
        // A real imported audio file is separate from saved catalog metadata.
        // Never resolve a catalog ID to a remote download or alternate song file.
        if is_imported_id(&t.id)
            && let Some(path) = crate::downloads::path(&t.id)
            && let Some(file) = path.canonicalize().ok()
            && let Some(root) = crate::data_dir().canonicalize().ok()
            && file.is_file()
            && file.starts_with(root.join("Downloads/Imported"))
            && widgets::menu_action(ui, Some(icon::DOWNLOAD), crate::tr!("mobile-save-copy"))
        {
            app.actions.push(Action::SaveDownload(file));
            ui.close();
        }
        if let Some(id) = playlist {
            ui.separator();
            if manual
                && i > 0
                && widgets::menu_action(ui, None, crate::tr!("mobile-device-move-up"))
            {
                if app
                    .mobile_local_library
                    .move_catalog_track(id, &t.id, i - 1)
                    .is_err()
                {
                    fail(app);
                }
                ui.close();
            }
            if manual
                && i + 1 < n
                && widgets::menu_action(ui, None, crate::tr!("mobile-device-move-down"))
            {
                if app
                    .mobile_local_library
                    .move_catalog_track(id, &t.id, i + 1)
                    .is_err()
                {
                    fail(app);
                }
                ui.close();
            }
            if widgets::menu_action(ui, None, crate::tr!("ui-remove-playlist")) {
                if app.mobile_local_library.remove_track(id, &t.id).is_err() {
                    fail(app);
                }
                ui.close();
            }
        }
        });
    });
}
fn rows(app: &mut App, ui: &mut Ui, tracks: &[Track], playlist: Option<&str>) {
    let order: Vec<_> = (0..tracks.len()).collect();
    rows_ordered(app, ui, tracks, playlist, &order, true, true);
}

pub(in crate::ui) fn show_listen_again(app: &mut App, ui: &mut Ui, preview: Option<usize>) {
    let tracks: Vec<_> = app.mobile_listening_history.entries().iter()
        .filter(|t| !app.hide_explicit || !t.explicit)
        .filter(|t| !app.hidden_content.hides(t))
        .take(preview.unwrap_or(usize::MAX))
        .cloned()
        .collect();
    let order: Vec<_> = (0..tracks.len()).collect();
    if preview.is_none() {
        local_play_controls(app, ui, &tracks, &order, true);
    }
    rows_ordered(app, ui, &tracks, None, &order, true, false);
}

fn rows_ordered(
    app: &mut App,
    ui: &mut Ui,
    tracks: &[Track],
    playlist: Option<&str>,
    order: &[usize],
    manual: bool,
    controls: bool,
) {
    if order.is_empty() {
        empty_state(
            ui,
            app.page_insets[1],
            icon::LIST_MUSIC,
            crate::tr!("nav-empty"),
        );
        return;
    }
    let local_ids: HashSet<String> = app
        .downloads
        .as_deref()
        .unwrap_or_default()
        .iter()
        .filter(|t| is_imported_id(&t.id))
        .map(|t| t.id.clone())
        .collect();
    if controls {
        local_play_controls(app, ui, tracks, order, false);
    }
    ui.add_space(6.0);
    let col = accent(app);
    let mut picked = None;
    let h = 58.0 + ui.spacing().item_spacing.y;
    let top = ui.cursor().top();
    let first = (((ui.clip_rect().top() - top) / h).floor().max(0.0) as usize).min(order.len());
    let last = ((((ui.clip_rect().bottom() - top) / h).ceil().max(0.0) as usize) + 1)
        .clamp(first, order.len());
    if first > 0 {
        ui.add_space(first as f32 * h);
    }
    for &i in order.iter().take(last).skip(first) {
        let t = &tracks[i];
        let present = local_ids.contains(&t.id);
        let kind = device_row(&t.id, present);
        let current_online = kind == DeviceRow::Online && online_current(app, t);
        ui.push_id((&t.id, i), |ui| {
            ui.horizontal(|ui| {
                let width = (ui.available_width() - HIT - ui.spacing().item_spacing.x).max(1.0);
                let mut open_for_row = false;
                ui.allocate_ui_with_layout(vec2(width, 58.0), Layout::top_down(Align::Min), |ui| {
                    ui.set_width(width);
                    let (r, response) = ui.allocate_exact_size(vec2(width, 58.0), Sense::click());
                    // Accessibility keeps action intent without adding visible
                    // status labels to the song row.
                    let named = if kind == DeviceRow::Online {
                        let action = if current_online {
                            crate::tr!("mobile-device-now-playing")
                        } else {
                            crate::tr!("mobile-device-track-actions")
                        };
                        format!("{} · {action}", t.title)
                    } else {
                        t.title.clone()
                    };
                    let response = widgets::named(response, &named);
                    let r = r.translate(vec2(0.0, press_in(ui, &response)));
                    if response.is_pointer_button_down_on() || response.has_focus() {
                        ui.painter().rect_filled(r, 14.0, raised());
                    }
                    let center = r.left_center() + vec2(23.0, 0.0);
                    track_cover(
                        app,
                        ui,
                        Rect::from_center_size(center, Vec2::splat(40.0)),
                        Some(t),
                        &local_ids,
                        col,
                        10.0,
                    );
                    let x = r.left() + 52.0;
                    let full_w = (r.right() - x - 4.0).max(1.0);
                    let mut title_w = full_w;
                    let mut sub_w = full_w;
                    if let Some(duration) =
                        t.duration.map(|seconds| clock_text(u64::from(seconds)))
                    {
                        let g = ui.painter().layout_no_wrap(
                            duration,
                            theme::regular(12.0),
                            secondary(),
                        );
                        if full_w > g.size().x + 24.0 {
                            title_w = (full_w - g.size().x - 8.0).max(1.0);
                            sub_w = title_w;
                            ui.painter().galley(
                                pos2(r.right() - 4.0 - g.size().x, center.y - g.size().y * 0.5),
                                g,
                                secondary(),
                            );
                        }
                    }
                    let title =
                        widgets::galley(ui, &t.title, theme::semibold(15.0), ink(), title_w);
                    ui.painter().galley(pos2(x, r.top() + 10.0), title, ink());
                    // Only a genuinely missing imported file warrants a
                    // status. Catalog references use the same artist line as
                    // every other song, with duration in its own column.
                    let status = (kind == DeviceRow::MissingFile)
                        .then(|| crate::tr!("mobile-device-file-unavailable"));
                    let artist = t.artist_line();
                    let subtitle = status.map_or_else(
                        || artist.clone(),
                        |status| {
                            if artist.is_empty() {
                                status.to_owned()
                            } else {
                                format!("{status} · {artist}")
                            }
                        },
                    );
                    let sub =
                        widgets::galley(ui, &subtitle, theme::regular(12.0), secondary(), sub_w);
                    ui.painter()
                        .galley(pos2(x, r.top() + 31.0), sub, secondary());
                    if response.clicked() {
                        if kind == DeviceRow::Online && !current_online {
                            open_for_row = !(app.hide_explicit && t.explicit);
                        } else {
                            picked = Some(i);
                        }
                    }
                });
                row_menu(app, ui, t, playlist, i, tracks.len(), manual, open_for_row);
            });
        });
    }
    if last < order.len() {
        ui.add_space((order.len() - last) as f32 * h);
    }
    if let Some(i) = picked {
        activate_row(app, tracks, order, i);
    }
}
fn group_rows(app: &mut App, ui: &mut Ui, groups: Vec<Group>, album: bool) {
    let col = accent(app);
    if groups.is_empty() {
        empty_state(
            ui,
            app.page_insets[1],
            icon::LIST_MUSIC,
            crate::tr!("nav-empty"),
        );
    }
    for group in groups {
        if destination(ui, &group.title, col, |ui, p, c| {
            widgets::icon_at(ui, p, icon::LIST_MUSIC, 22.0, c)
        })
        .clicked()
        {
            app.mobile_library_view.detail = Some(if album {
                Detail::Album(group.key)
            } else {
                Detail::Artist(group.key)
            });
        }
    }
}
pub(in crate::ui) fn show(app: &mut App, ui: &mut Ui, tab: LibTab, now: f64) {
    normalize(app);
    let local = device_context(app);
    if detail_open(app) {
        show_detail(app, ui);
        return;
    }
    if !local && playlists::detail_open(app) {
        playlists::show(app, ui, now);
        return;
    }
    super::super::pages::page_title(ui, crate::tr!("nav-library"));
    ui.add_space(10.0);
    let tab = if tab == LibTab::Podcasts {
        LibTab::Playlists
    } else {
        tab
    };
    ui.scope_builder(
        egui::UiBuilder::new().scope_id(egui::Id::unique("mobile-library-categories")),
        |ui| {
            full_bleed_rail(ui, "library-categories", |ui, padding| {
                widgets::touch_home_rail(ui, "library-categories", padding, |ui| {
                    ui.horizontal(|ui| {
                        ui.spacing_mut().item_spacing.x = 7.0;
                        let changed = ui.ctx().data_mut(|d| {
                            let k = egui::Id::unique("mobile-device-library-chip");
                            let old = d.get_temp::<LibTab>(k);
                            d.insert_temp(k, tab);
                            old != Some(tab)
                        });
                        for t in TABS {
                            let response = widgets::chip(ui, label(t), tab == t);
                            if changed
                                && t == tab
                                && (response.rect.left() < ui.clip_rect().left()
                                    || response.rect.right() > ui.clip_rect().right())
                            {
                                response.scroll_to_me(None);
                            }
                            if response.clicked() {
                                change_tab(app, ui.ctx(), t);
                            }
                        }
                    });
                });
            });
        },
    );
    ui.add_space(12.0);
    let original_opacity = ui.opacity();
    let motion = ui.ctx().data(|d| d.get_temp::<(LibTab, f64, f64)>(library_filter_motion()));
    if let Some((target, page_changed, start)) = motion {
        let opacity = if target == tab && page_changed == app.page_changed
            && !theme::anim_off() && !super::tab_slide_active(ui.ctx())
        {
            filter_content_opacity(start, now, theme::secs(0.20))
        } else if target != tab && page_changed == app.page_changed {
            // The chip mutates the tab during this frame; its new content
            // is drawn on the next frame, so keep the new marker.
            1.0
        } else { 1.0 };
        if opacity < 1.0 {
            ui.multiply_opacity(opacity);
            super::super::pace::mobile_transition_frame(ui.ctx());
        } else if target == tab || page_changed != app.page_changed {
            ui.ctx().data_mut(|d| { d.remove::<(LibTab, f64, f64)>(library_filter_motion()); });
        }
    }
    let imports = imported(app);
    match tab {
        LibTab::Playlists if crate::native_google::profile().is_some() => {
            playlists::show(app, ui, now);
        }
        LibTab::Songs if crate::native_google::profile().is_some() => {
            ui.label(crate::tr!("mobile-liked-official"));
            if widgets::pill(ui, crate::tr!("ui-try-again"), None, false).clicked() {
                crate::native_google::retry_ratings();
                ui.ctx().request_repaint();
            }
            if let Some(rated) = crate::native_google::rated_music() {
                if rated.truncated { ui.label(crate::tr!("mobile-liked-partial")); }
                // Only official music video metadata; no remote playback introduced.
                let label = crate::tr!("ui-unlike");
                let action_w = HIT;
                let row_h = 64.0;
                let h = row_h + ui.spacing().item_spacing.y;
                let top = ui.cursor().top();
                let n = rated.tracks.len();
                let first = (((ui.clip_rect().top() - top) / h).floor().max(0.0) as usize).min(n);
                let last = ((((ui.clip_rect().bottom() - top) / h).ceil().max(0.0) as usize) + 1).clamp(first, n);
                ui.add_space(first as f32 * h);
                for track in &rated.tracks[first..last] {
                    ui.push_id(&track.id, |ui| {
                        let (rect, row) = ui.allocate_exact_size(vec2(ui.available_width(), row_h), Sense::hover());
                        let row = widgets::named(row, &track.title);
                        // Match every song row: title uses the space previously
                        // taken by the direct Unlike pill; the menu owns 48pt.
                        let title_w = (rect.width() - action_w - 10.0).max(1.0);
                        let g = widgets::galley_wrapped(ui, &track.title, theme::semibold(15.0), ink(), title_w, 2);
                        ui.painter_at(rect.with_max_x(rect.left() + title_w)).galley(
                            rect.left_center() - vec2(0.0, g.size().y * 0.5), g, ink());
                        let slot = Rect::from_center_size(
                            pos2(rect.right() - HIT * 0.5, rect.center().y), Vec2::splat(HIT));
                        let more = widgets::more_button(ui, slot, row.id.with("liked-options"),
                            crate::tr!("ui-song-options"));
                        widgets::menu_popup(&more).show(|ui| {
                            widgets::menu_body(ui, 190.0);
                            if let Some(state) = super::super::ratings::mobile_menu_heart(ui, track)
                                && widgets::menu_action(ui, Some(icon::HEART), label) {
                                // This list's only existing operation is Unlike;
                                // a lagging snapshot must never toggle it back on.
                                if matches!(state, super::super::ratings::MobileHeart::Known(false, _)) {
                                    app.toast(crate::tr!("mobile-rating-wait"));
                                } else {
                                    super::super::ratings::mobile_menu_like_action(track, state, &mut app.actions);
                                }
                            }
                        });
                    });
                }
                ui.add_space((n - last) as f32 * h);
                if rated.tracks.is_empty() { ui.label(crate::tr!("nav-empty")); }
            } else if crate::native_google::rating_error().is_some() {
                ui.label(crate::tr!("mobile-liked-read-failed"));
            } else { ui.spinner(); }
        }
        LibTab::Playlists | LibTab::Saved | LibTab::Songs | LibTab::Albums | LibTab::Artists => {
            account_notice(app, ui);
        }
        LibTab::History => {
            if destination(
                ui,
                crate::tr!("mobile-recap-title"),
                accent(app),
                |ui, p, c| widgets::icon_at(ui, p, icon::HEADPHONES, 22.0, c),
            )
            .clicked()
            {
                app.mobile_library_view.detail = Some(Detail::Recap);
            }
            if destination(
                ui,
                crate::tr!("mobile-recognized-library"),
                accent(app),
                |ui, p, c| widgets::icon_at(ui, p, icon::HEADPHONES, 22.0, c),
            ).clicked() {
                app.mobile_library_view.detail = Some(Detail::Recognized);
            }
            account_notice(app, ui);
        }
        LibTab::Uploads => {
            import_button(ui);
            rows(app, ui, &imports, None);
        }
        LibTab::Downloads => {
            if destination(ui, crate::tr!("mobile-cached-library"), accent(app), |ui, at, color| {
                widgets::icon_at(ui, at, icon::HEADPHONES, 22.0, color)
            }).clicked() {
                app.mobile_library_view.detail = Some(Detail::Cached);
            }
            super::super::pages::downloads_library(app, ui, now);
        },
        LibTab::Podcasts => {}
    }
    ui.set_opacity(original_opacity);
}
fn account_notice(app: &mut App, ui: &mut Ui) {
    ui.add_space(24.0);
    ui.vertical_centered(|ui| {
        let signed_in = crate::native_google::profile().is_some();
        ui.label(if signed_in { crate::tr!("mobile-playlist-only") } else { crate::tr!("nav-library-sign-in") });
        if !signed_in && widgets::pill(ui, crate::tr!("mobile-account-options"), Some(icon::CIRCLE_USER), true).clicked() {
            super::account(app);
        }
    });
}
fn copy_choice(app: &mut App, ui: &mut Ui) {
    use crate::{library_sync::Choice, native_google as google};
    if google::verified_owner().is_none() || google::copy_choice() != Some(Choice::Undecided) {
        return;
    }
    widgets::note(
        ui,
        crate::tr!("mobile-device-copy-choice"),
        theme::regular(13.0),
        secondary(),
    );
    if widgets::pill(ui, crate::tr!("mobile-device-keep-separate"), None, false).clicked() {
        if !google::keep_device_library_separate() {
            app.toast(crate::tr!("mobile-device-copy-unavailable"));
        }
    }
    ui.add_space(8.0);
}
fn copy_controls(app: &mut App, ui: &mut Ui, p: &super::super::mobile_local_library::Playlist) {
    use crate::{library_sync::PreviewStatus, native_google as google};
    if google::verified_owner().is_none() {
        return;
    }
    let revision = app.mobile_local_library.revision();
    let preview = google::copy_preview().filter(|v| v.local_id == p.id && v.revision == revision);
    ui.add_space(8.0);
    widgets::note(
        ui,
        crate::tr!("mobile-device-copy-privacy"),
        theme::regular(13.0),
        secondary(),
    );
    let catalog_ids: Vec<String> = p
        .tracks
        .iter()
        .filter(|id| is_youtube_metadata_id(id))
        .cloned()
        .collect();
    let supported = catalog_ids.len();
    if supported == 0 || supported > 50 {
        ui.label(crate::tr!("mobile-device-copy-limit"));
        return;
    }
    if let Some(v) = preview {
        ui.label(crate::tr!(
            "mobile-device-copy-preview-count",
            eligible = v.eligible,
            skipped = v.skipped,
            duplicates = v.duplicates
        ));
        match v.status {
            PreviewStatus::Ready | PreviewStatus::Resume => {
                if ui
                    .add_enabled_ui(!google::busy(), |ui| {
                        widgets::pill(ui, crate::tr!("mobile-device-copy-confirm"), None, true)
                    })
                    .inner
                    .clicked()
                {
                    if !google::confirm_copy(&p.id, revision, ui.ctx()) {
                        app.toast(crate::tr!("mobile-device-copy-unavailable"));
                    }
                }
            }
            PreviewStatus::Complete => {
                ui.label(crate::tr!("mobile-device-copy-complete"));
            }
            PreviewStatus::ReviewRequired => {
                ui.label(crate::tr!("mobile-device-copy-review"));
            }
            PreviewStatus::Unavailable => {
                ui.label(crate::tr!("mobile-device-copy-unavailable"));
            }
        }
    }
    if google::busy() {
        widgets::loader(ui);
    } else if widgets::pill(ui, crate::tr!("mobile-device-copy-preview"), None, false).clicked() {
        if !google::preview_device_playlist(&p.id, revision, &p.title, &catalog_ids, ui.ctx()) {
            app.toast(crate::tr!("mobile-device-copy-unavailable"));
        }
    }
}
pub(super) fn reset_source(app: &mut App) {
    app.mobile_library_view.youtube = false;
    app.mobile_library_view.youtube_find = Default::default();
    app.mobile_library_view.artwork_stamp = None;
    app.mobile_library_view.artwork.clear();
    // Local library metadata and its editor are never cleared by Google logout.
}
// A dedicated Find/Sort state per library source. The synthetic Page is only a
// local key for ListFind; it is never assigned to App::page or sent to a backend.
/// Only the focused Find field of the currently displayed playlist may resize
/// the shared browse viewport around the keyboard.
pub(in crate::ui) fn playlist_find_focused(app: &App, ctx: &egui::Context) -> bool {
    if let Some(id) = detail_playlist_id(app) {
        app.mobile_library_view
            .device_find
            .mobile_playlist_focused(&Page::Playlist(id.to_owned()), ctx)
    } else if !device_context(app) && playlists::detail_open(app) {
        crate::native_google::library().selected.is_some_and(|p| {
            app.mobile_library_view
                .youtube_find
                .mobile_playlist_focused(&Page::Playlist(p.id), ctx)
        })
    } else {
        false
    }
}
pub(super) fn playlist_find(
    app: &mut App,
    ui: &mut Ui,
    id: &str,
    tracks: &[Track],
    youtube: bool,
) -> (Vec<usize>, bool) {
    use super::super::find::Sort;
    let key = Page::Playlist(id.to_owned());
    let hide_explicit = app.hide_explicit;
    let header = app.page_insets[0];
    let find = if youtube {
        &mut app.mobile_library_view.youtube_find
    } else {
        &mut app.mobile_library_view.device_find
    };
    find.hide_explicit = hide_explicit;
    let options = [
        (Sort::Default, crate::tr!("ui-custom-order")),
        (Sort::Title, "A–Z"),
        (Sort::TitleDesc, "Z–A"),
        (Sort::Artist, crate::tr!("ui-artist")),
        (Sort::Album, crate::tr!("ui-album")),
        (Sort::Duration, crate::tr!("ui-duration")),
        (Sort::Reversed, crate::tr!("mobile-playlist-reversed")),
    ];
    ui.add_space(9.0);
    ui.push_id(("playlist-find-sort", youtube, id), |ui| {
        ui.allocate_ui_with_layout(
            vec2(ui.available_width(), HIT),
            Layout::right_to_left(Align::Center),
            |ui| {
                let selected = find.sort(&key);
                let response =
                    widgets::pill(ui, crate::tr!("ui-sort"), None, selected != Sort::Default);
                widgets::menu_popup(&response).show(|ui| {
                    widgets::menu_body(ui, 190.0);
                    for (sort, name) in options {
                        if widgets::menu_choice(ui, name, sort == selected) {
                            find.set_sort(&key, sort);
                            ui.close();
                        }
                    }
                });
                find.show_mobile_playlist(ui, &key, tracks, header);
            },
        );
    });
    let shown = find.rows(&key, tracks);
    // Reserve one line for result count and order in every state. Typing and
    // changing Sort must not move the list underneath the keyboard/finger.
    let found = crate::tr!(
        "ui-find-count",
        found = shown.as_ref().map_or(tracks.len(), |v| v.len()),
        total = tracks.len()
    );
    let sort_name = options
        .iter()
        .find(|(sort, _)| *sort == find.sort(&key))
        .map_or(crate::tr!("ui-custom-order"), |(_, name)| *name);
    let (meta, _) = ui.allocate_exact_size(vec2(ui.available_width(), 20.0), Sense::hover());
    let g = ui
        .painter()
        .layout_no_wrap(found, theme::regular(12.0), secondary());
    let found_width = g.size().x;
    ui.painter().galley(
        pos2(
            meta.right() - found_width,
            meta.center().y - g.size().y * 0.5,
        ),
        g,
        secondary(),
    );
    widgets::text_at(
        ui,
        meta.min + vec2(0.0, 2.0),
        sort_name,
        theme::regular(12.0),
        secondary(),
        (meta.width() - found_width - 12.0).max(1.0),
    );
    ui.add_space(6.0);
    let manual = shown.is_none();
    (
        shown.map_or_else(|| (0..tracks.len()).collect(), |v| v.to_vec()),
        manual,
    )
}
fn local_ids(app: &App) -> HashSet<String> {
    app.downloads
        .as_deref()
        .unwrap_or_default()
        .iter()
        .filter(|t| is_imported_id(&t.id))
        .map(|t| t.id.clone())
        .collect()
}
fn cached_tracks(app: &mut App, id: &str) -> std::rc::Rc<Vec<Track>> {
    let revision = app.mobile_local_library.revision();
    if let Some((key, rev, tracks)) = &app.mobile_library_view.playlist_tracks
        && key == id
        && *rev == revision
    {
        return tracks.clone();
    }
    let tracks = std::rc::Rc::new(app.mobile_local_library.playlist_catalog_tracks(id));
    app.mobile_library_view.playlist_tracks = Some((id.to_owned(), revision, tracks.clone()));
    tracks
}
fn clock_text(seconds: u64) -> String {
    if seconds >= 3600 {
        format!(
            "{}:{:02}:{:02}",
            seconds / 3600,
            seconds / 60 % 60,
            seconds % 60
        )
    } else {
        format!("{}:{:02}", seconds / 60, seconds % 60)
    }
}
fn playlist_summary(tracks: &[Track]) -> String {
    let count = crate::tr!("status-songs", count = tracks.len());
    let duration = tracks
        .iter()
        .try_fold(0u64, |sum, t| Some(sum + u64::from(t.duration?)));
    match duration {
        Some(seconds) if !tracks.is_empty() => format!("{count} · {}", clock_text(seconds)),
        _ => count,
    }
}
fn artwork_stamp(app: &App) -> u64 {
    let mut h = std::collections::hash_map::DefaultHasher::new();
    app.mobile_local_library.revision().hash(&mut h);
    for t in [app.current(), app.playing_track()].into_iter().flatten() {
        t.id.hash(&mut h);
        for art in t.thumbs.iter().take(4) {
            art.url.hash(&mut h);
        }
    }
    app.queue.entries.len().hash(&mut h);
    app.queue.entries.first().map(|e| &e.track.id).hash(&mut h);
    app.queue.entries.last().map(|e| &e.track.id).hash(&mut h);
    if let Some(search) = &app.search {
        search.query.hash(&mut h);
        search.tracks.len().hash(&mut h);
        search.videos.len().hash(&mut h);
    }
    if let Some(home) = &app.home {
        home.shelves.len().hash(&mut h);
    }
    if let Some(artist) = &app.artist {
        artist.id.hash(&mut h);
        artist.top.len().hash(&mut h);
    }
    h.finish()
}
fn hydrate_loaded_artwork(app: &mut App) {
    let stamp = artwork_stamp(app);
    if app.mobile_library_view.artwork_stamp == Some(stamp) {
        return;
    }
    use super::super::mobile_local_library::catalog_artwork;
    let wanted: HashSet<String> = app
        .mobile_local_library
        .playlists()
        .iter()
        .flat_map(|p| p.tracks.iter())
        .chain(app.mobile_local_library.saved_ids())
        .chain(app.mobile_local_library.liked_ids())
        .chain(app.mobile_listening_history.entries().iter().map(|t| &t.id))
        .filter(|id| is_youtube_metadata_id(id))
        .cloned()
        .collect();
    let mut found = HashMap::<String, Vec<Thumb>>::new();
    let mut candidates = Vec::new();
    let mut add = |t: &Track, card_art: Option<&[Thumb]>| {
        if candidates.len() >= 256 || !wanted.contains(&t.id) || found.contains_key(&t.id) {
            return;
        }
        let mut arts = catalog_artwork(t);
        if arts.is_empty()
            && let Some(card_art) = card_art
        {
            let mut card_track = t.clone();
            card_track.thumbs = card_art.to_vec();
            arts = catalog_artwork(&card_track);
        }
        if arts.is_empty() {
            return;
        }
        let mut candidate = t.clone();
        candidate.thumbs = arts.clone();
        found.insert(t.id.clone(), arts);
        candidates.push(candidate);
    };
    for t in [app.current(), app.playing_track()].into_iter().flatten() {
        add(t, None);
    }
    for entry in app.queue.entries.iter().take(512) {
        add(&entry.track, None);
    }
    if let Some(search) = &app.search {
        for t in search
            .tracks
            .iter()
            .take(128)
            .chain(search.videos.iter().take(128))
        {
            add(t, None);
        }
        if let Some(card) = &search.top
            && let Target::Song(t) = &card.target
        {
            add(t, Some(&card.thumbs));
        }
    }
    if let Some(home) = &app.home {
        for shelf in home.shelves.iter().take(24) {
            match &shelf.kind {
                ShelfKind::Songs { tracks, .. } => {
                    for t in tracks.iter().take(32) {
                        add(t, None);
                    }
                }
                ShelfKind::Cards(cards) => {
                    for card in cards.iter().take(32) {
                        if let Target::Song(t) = &card.target {
                            add(t, Some(&card.thumbs));
                        }
                    }
                }
            }
        }
    }
    if let Some(artist) = &app.artist {
        for t in artist.top.iter().take(128) {
            add(t, None);
        }
    }
    // Only existing missing-art references may change on disk. The sanitized
    // session fallback still renders if saving fails; no automatic lookup.
    let _ = app
        .mobile_local_library
        .hydrate_catalog_artwork(&candidates);
    // Keep prior sanitized in-session fallback for still-saved references if
    // the disk write failed and the originating browse page is no longer loaded.
    for (id, art) in &app.mobile_library_view.artwork {
        if found.len() >= 256 { break; }
        if wanted.contains(id) { found.entry(id.clone()).or_insert_with(|| art.clone()); }
    }
    app.mobile_library_view.artwork = found;
    app.mobile_library_view.artwork_stamp = Some(artwork_stamp(app));
}
fn track_art(app: &App, t: &Track) -> Vec<Thumb> {
    if !is_youtube_metadata_id(&t.id) {
        return Vec::new();
    }
    let art = super::super::mobile_local_library::catalog_artwork(t);
    if !art.is_empty() {
        art
    } else {
        app.mobile_library_view
            .artwork
            .get(&t.id)
            .cloned()
            .unwrap_or_default()
    }
}
fn track_cover(
    app: &App,
    ui: &Ui,
    rect: Rect,
    track: Option<&Track>,
    ids: &HashSet<String>,
    col: Color32,
    radius: f32,
) {
    if !ui.is_rect_visible(rect) {
        return;
    }
    if let Some(t) = track {
        let art = track_art(app, t);
        if !art.is_empty() {
            // Existing cache/resize/crop renderer; the only URLs here passed
            // the catalog artwork allowlist. Never retrieve audio or metadata.
            local_cover(ui,rect,None,col,radius);
            widgets::paint_cover(ui, rect, &art, radius, 1.0);
            return;
        }
        if ids.contains(&t.id) && is_imported_id(&t.id) {
            local_cover(ui, rect, Some(t), col, radius);
            return;
        }
    }
    local_cover(ui, rect, None, col, radius);
}
fn local_cover(ui: &Ui, rect: Rect, track: Option<&Track>, col: Color32, radius: f32) {
    if !ui.is_rect_visible(rect) {
        return;
    }
    ui.painter()
        .rect_filled(rect, radius, theme::with_alpha(col, 0.14));
    widgets::icon_at(
        ui,
        rect.center(),
        icon::MUSIC,
        (rect.width().min(rect.height()) * 0.35).clamp(16.0, 42.0),
        secondary(),
    );
    let Some(t) = track.filter(|t| is_imported_id(&t.id)) else {
        return;
    };
    let uri = format!("{}{}", crate::images::FILE_COVER, t.id);
    let uv = match egui::Image::new(uri.as_str()).load_for_size(ui.ctx(), rect.size()) {
        Ok(egui::load::TexturePoll::Ready { texture }) => {
            let size = texture.size;
            let edge = size.x.min(size.y).max(1.0);
            Rect::from_center_size(
                pos2(0.5, 0.5),
                vec2(edge / size.x.max(1.0), edge / size.y.max(1.0)),
            )
        }
        Ok(egui::load::TexturePoll::Pending { .. }) => {
            Rect::from_min_max(egui::Pos2::ZERO, pos2(1.0, 1.0))
        }
        Err(_) => return,
    };
    widgets::paint_remote(ui, &uri, rect, radius, uv, Color32::WHITE);
}
fn mosaic_extra(count: usize, four_tiles: bool) -> Option<usize> {
    (four_tiles && count > 4).then(|| count - 4)
}
fn mosaic(
    app: &App, ui: &Ui, rect: Rect, tracks: &[Track], ids: &HashSet<String>, col: Color32,
    card_count: Option<usize>,
) {
    let covers: Vec<_> = tracks
        .iter()
        .take(16)
        .filter(|t| (is_imported_id(&t.id) && ids.contains(&t.id)) || !track_art(app, t).is_empty())
        .take(4)
        .collect();
    if covers.is_empty() {
        local_cover(ui, rect, None, col, 14.0);
        return;
    }
    if covers.len() == 1 {
        track_cover(app, ui, rect, covers.first().copied(), ids, col, 14.0);
        return;
    }
    let gap = 3.0;
    let side = (rect.width() - gap) * 0.5;
    for i in 0..4 {
        let cell = Rect::from_min_size(
            rect.min + vec2((i % 2) as f32 * (side + gap), (i / 2) as f32 * (side + gap)),
            Vec2::splat(side),
        );
        track_cover(app, ui, cell, covers.get(i).copied(), ids, col, 7.0);
        if i == 3
            && let Some(extra) = card_count.and_then(|n| mosaic_extra(n, covers.len() >= 2))
        {
            // Keep the fourth cover visible, but ensure +N reads on any art.
            ui.painter().rect_filled(cell, 7.0, Color32::from_black_alpha(150));
            let text = format!("+{extra}");
            let size = (side * 0.26).clamp(14.0, 27.0);
            let g = ui.painter().layout_no_wrap(text.clone(), theme::bold(size), Color32::WHITE);
            let g = if g.size().x > side - 8.0 {
                let scale = ((side - 8.0) / g.size().x).clamp(0.4, 1.0);
                ui.painter().layout_no_wrap(text, theme::bold(size * scale), Color32::WHITE)
            } else {
                g
            };
            ui.painter().galley(cell.center() - g.size() * 0.5, g, Color32::WHITE);
        }
    }
}
fn playlist_columns(width: f32) -> (usize, f32) {
    let columns = if width >= 900.0 {
        4
    } else if width >= 600.0 {
        3
    } else {
        2
    };
    (
        columns,
        ((width - 12.0 * (columns - 1) as f32) / columns as f32).max(1.0),
    )
}
/// Empty playlists are catalog-ready; legacy import-only collections live
/// solely in Imports. Mixed old data is projected, never migrated or deleted.
fn catalog_visible(ids: &[String]) -> bool {
    ids.is_empty() || ids.iter().any(|id| is_youtube_metadata_id(id))
}
fn playlist_grid(app: &mut App, ui: &mut Ui) {
    let lists: Vec<_> = app
        .mobile_local_library
        .playlists()
        .iter()
        .filter(|p| catalog_visible(&p.tracks))
        .cloned()
        .collect();
    let col = accent(app);
    let ids = HashSet::new();
    let (columns, width) = playlist_columns(ui.available_width());
    ui.push_id("device-playlist-grid", |ui| {
        ui.spacing_mut().item_spacing = vec2(12.0, 12.0);
        for chunk in lists.chunks(columns) {
            ui.horizontal(|ui| {
                for p in chunk {
                    ui.push_id(&p.id, |ui| {
                        let (r, response) =
                            ui.allocate_exact_size(vec2(width, width + 56.0), Sense::click());
                        let response = widgets::named(response, &p.title);
                        if ui.is_rect_visible(r) {
                            let r = r.translate(vec2(0.0, press_in(ui, &response)));
                            ui.painter().rect_filled(r, 16.0, theme::glass_panel(0.12));
                            let art = Rect::from_min_size(
                                r.min + Vec2::splat(5.0),
                                Vec2::splat(width - 10.0),
                            );
                            let tracks = app.mobile_local_library.playlist_catalog_tracks(&p.id);
                            let count = p.tracks.iter().filter(|id| is_youtube_metadata_id(id)).count();
                            mosaic(app, ui, art, &tracks, &ids, col, Some(count));
                            let summary = playlist_summary(&tracks);
                            widgets::text_at(
                                ui,
                                pos2(r.left() + 10.0, art.bottom() + 9.0),
                                &p.title,
                                theme::semibold(15.0),
                                ink(),
                                width - 20.0,
                            );
                            widgets::text_at(
                                ui,
                                pos2(r.left() + 10.0, art.bottom() + 30.0),
                                &summary,
                                theme::regular(12.0),
                                secondary(),
                                width - 20.0,
                            );
                        }
                        if response.clicked() {
                            app.mobile_library_view.detail = Some(Detail::Playlist(p.id.clone()));
                        }
                    });
                }
            });
        }
    });
    let available = app.mobile_local_library.load_error().is_none();
    ui.add_space(8.0);
    ui.add_enabled_ui(available, |ui| {
        let label = crate::tr!("mobile-device-new-playlist");
        let (r, response) =
            ui.allocate_exact_size(vec2(ui.available_width(), 72.0), Sense::click());
        let response = widgets::named(response, label);
        let r = r.translate(vec2(0.0, press_in(ui, &response)));
        ui.painter().rect_filled(r, 16.0, theme::glass_panel(0.12));
        let icon_rect =
            Rect::from_center_size(r.left_center() + vec2(36.0, 0.0), Vec2::splat(56.0));
        ui.painter()
            .rect_filled(icon_rect, 12.0, theme::with_alpha(col, 0.16));
        widgets::icon_at(ui, icon_rect.center(), icon::LIST_PLUS, 24.0, col);
        let caption = widgets::galley(
            ui,
            label,
            theme::semibold(16.0),
            ink(),
            (r.width() - 92.0).max(1.0),
        );
        ui.painter().galley(
            pos2(r.left() + 78.0, r.center().y - caption.size().y * 0.5),
            caption,
            ink(),
        );
        if response.clicked() {
            open_new(app, Vec::new());
        }
    });
    if lists.is_empty() && available {
        widgets::note(
            ui,
            crate::tr!("mobile-device-playlists-empty"),
            theme::regular(13.0),
            secondary(),
        );
    }
}
fn playlist_hero(app: &App, ui: &mut Ui, title: &str, tracks: &[Track]) {
    let col = accent(app);
    let ids = local_ids(app);
    let side = ui.available_width().min(216.0).max(1.0);
    let (r, _) = ui.allocate_exact_size(vec2(ui.available_width(), side), Sense::hover());
    let art = Rect::from_center_size(r.center(), Vec2::splat(side));
    mosaic(app, ui, art, tracks, &ids, col, None);
    ui.add_space(12.0);
    ui.vertical_centered(|ui| {
        ui.label(RichText::new(title).font(theme::bold(22.0)).color(ink()));
        ui.label(
            RichText::new(playlist_summary(tracks))
                .font(theme::regular(13.0))
                .color(secondary()),
        );
    });
    ui.add_space(6.0);
}
fn legacy_import_collections(app: &mut App, ui: &mut Ui) {
    let collections: Vec<_> = app
        .mobile_local_library
        .playlists()
        .iter()
        .filter(|p| p.tracks.iter().any(|id| is_imported_id(id)))
        .cloned()
        .collect();
    if collections.is_empty() {
        return;
    }
    ui.add_space(10.0);
    ui.label(
        RichText::new(crate::tr!("mobile-device-legacy-import-collections"))
            .font(theme::semibold(16.0))
            .color(ink()),
    );
    widgets::note(
        ui,
        crate::tr!("mobile-device-legacy-import-note"),
        theme::regular(12.5),
        secondary(),
    );
    let col = accent(app);
    for p in collections {
        let count = p.tracks.iter().filter(|id| is_imported_id(id)).count();
        let label = format!(
            "{} · {}",
            p.title,
            crate::tr!("status-songs", count = count)
        );
        if destination(ui, &label, col, |ui, at, c| {
            widgets::icon_at(ui, at, icon::LIST_MUSIC, 21.0, c)
        })
        .clicked()
        {
            app.mobile_library_view.detail = Some(Detail::LegacyImports(p.id));
        }
    }
    ui.add_space(8.0);
}
/// Cache is a bounded, disposable copy of the files the listener explicitly selects.
/// It is not Downloads, Imports, or a remote-catalog playback source.
fn show_cached(app: &mut App, ui: &mut Ui) {
    use crate::mobile_audio_cache::LIMITS_MB;
    super::super::pages::page_title(ui, crate::tr!("mobile-cached-library"));
    let cache = app.backend.mobile_file_cache();
    let revision = cache.revision();
    let key = egui::Id::unique("mobile-cached-list");
    let snapshot = ui.ctx().data(|d| d.get_temp::<(u64, Vec<Track>, u64)>(key));
    let (_, tracks, size) = match snapshot {
        Some(value) if value.0 == revision => value,
        _ => {
            let value = (revision, cache.tracks(), cache.size());
            ui.ctx().data_mut(|d| d.insert_temp(key, value.clone()));
            value
        }
    };
    let limit = cache.quota_mb();
    ui.label(format!("{} / {} MB", crate::cache::size_text(size), limit));
    let busy_key = egui::Id::unique("mobile-cache-quota-busy");
    let request_key = egui::Id::unique("mobile-cache-quota-confirm");
    let result_key = egui::Id::unique("mobile-cache-quota-result");
    if let Some(ok) = ui.ctx().data_mut(|d| d.remove_temp::<bool>(result_key)) {
        ui.ctx().data_mut(|d| d.insert_temp(busy_key, false));
        app.toast(if ok { crate::tr!("mobile-cached-limit-saved") } else {
            crate::tr!("mobile-cached-limit-failed")
        });
    }
    let busy = ui.ctx().data(|d| d.get_temp::<bool>(busy_key)).unwrap_or(false);
    let pending = ui.ctx().data(|d| d.get_temp::<u32>(request_key));
    let mut requested = None;
    super::home_rail(ui, "library-cache-limit-controls", |ui| {
        ui.add_enabled_ui(!busy && pending.is_none(), |ui| ui.horizontal(|ui| {
            for mb in LIMITS_MB {
                if widgets::pill(ui, &format!("{mb} MB"), None, mb == limit).clicked() && mb != limit {
                    if size > (u64::from(mb) << 20) {
                        ui.ctx().data_mut(|d| d.insert_temp(request_key, mb));
                    } else {
                        requested = Some((mb, false));
                    }
                }
            }
        }));
    });
    if let Some(mb) = pending {
        widgets::note(ui, &crate::tr!("mobile-cached-limit-confirm", limit = mb),
            theme::regular(13.0), secondary());
        ui.horizontal(|ui| {
            if widgets::pill(ui, crate::tr!("ui-cancel"), None, false).clicked() {
                ui.ctx().data_mut(|d| { d.remove_temp::<u32>(request_key); });
            }
            if widgets::pill(ui, crate::tr!("mobile-cached-limit-apply"), None, true).clicked() {
                ui.ctx().data_mut(|d| { d.remove_temp::<u32>(request_key); });
                requested = Some((mb, true));
            }
        });
    }
    if let Some((mb, confirmed)) = requested {
        let cache = cache.clone();
        let ctx = ui.ctx().clone();
        ctx.data_mut(|d| d.insert_temp(busy_key, true));
        std::thread::spawn(move || {
            let ok = cache.set_quota(mb, confirmed).is_ok();
            ctx.data_mut(|d| d.insert_temp(result_key, ok));
            ctx.request_repaint();
        });
    }
    widgets::note(ui, crate::tr!("mobile-cached-note"), theme::regular(13.0), secondary());
    if !busy && pending.is_none() && requested.is_none() && widgets::pill(ui, crate::tr!("mobile-cached-pick"), Some(icon::FOLDER_OPEN), true).clicked() {
        let ctx = ui.ctx().clone();
        let cache = cache.clone();
        crate::documents::audio_single(move |picked| {
            // Document completion already runs off the UI thread; the batch keeps
            // its private temporary copy alive until this callback finishes.
            let result = picked.and_then(|batch| {
                let path = batch.files.first().ok_or(())?;
                let track = cache.select(path).map_err(|_| ())?;
                // Only this explicit user action enables retention.
                cache.set_enabled(true);
                let retained = crate::mobile_audio_cache::is_id(&track.id)
                    && cache.keep_played(&track.id).is_ok()
                    && cache.tracks().iter().any(|t| t.id == track.id);
                Ok((track, retained))
            });
            ctx.data_mut(|d| d.insert_temp(egui::Id::unique("mobile-cache-picker"), Some(result)));
            ctx.request_repaint();
        });
    }
    ui.add_space(12.0);
    if tracks.is_empty() {
        ui.label(crate::tr!("mobile-cached-empty"));
    }
    for track in tracks {
        if !crate::mobile_audio_cache::is_id(&track.id) {
            continue;
        }
        let subtitle = track.artist_line();
        let text = if subtitle.is_empty() { track.title.clone() } else {
            format!("{} · {}", track.title, subtitle)
        };
        if destination(ui, &text, accent(app), |ui, at, color| {
            widgets::icon_at(ui, at, icon::PLAY, 21.0, color)
        }).clicked() {
            app.actions.push(Action::PlayOffline(vec![track], 0));
        }
    }
}

fn show_detail(app: &mut App, ui: &mut Ui) {
    let Some(detail) = app.mobile_library_view.detail.clone() else {
        return;
    };
    match detail {
        Detail::Recap => super::recap::show(app, ui),
        Detail::Cached => show_cached(app, ui),
        Detail::Recognized => {
            super::super::pages::page_title(ui, crate::tr!("mobile-recognized-library"));
            let tracks = app.mobile_recognized_history.entries().to_vec();
            rows(app, ui, &tracks, None);
        }
        Detail::LegacyImports(id) => {
            let Some(p) = app.mobile_local_library.playlist(&id).cloned() else {
                close_detail(app);
                return;
            };
            let tracks = app.mobile_local_library.playlist_imported_tracks(&id);
            if tracks.is_empty() {
                close_detail(app);
                return;
            }
            playlist_hero(app, ui, &p.title, &tracks);
            widgets::note(
                ui,
                crate::tr!("mobile-device-legacy-import-note"),
                theme::regular(13.0),
                secondary(),
            );
            let order: Vec<_> = (0..tracks.len()).collect();
            local_play_controls(app, ui, &tracks, &order, true);
            // Legacy memberships are preserved and read-only in this view.
            rows_ordered(app, ui, &tracks, None, &order, false, false);
        }
        Detail::Playlist(id) => {
            let Some(p) = app.mobile_local_library.playlist(&id).cloned() else {
                close_detail(app);
                return;
            };
            if !catalog_visible(&p.tracks) {
                close_detail(app);
                return;
            }
            let tracks = cached_tracks(app, &id);
            playlist_hero(app, ui, &p.title, &tracks);

            if !p.description.is_empty() {
                widgets::note(ui, &p.description, theme::regular(14.0), secondary());
            }
            super::home_rail(ui, "library-device-playlist-controls", |ui| ui.horizontal(|ui| {
                if widgets::pill(ui, crate::tr!("dialog-edit-playlist"), None, false).clicked() {
                    open(
                        app,
                        Editor::Edit {
                            id: id.clone(),
                            title: p.title.clone(),
                            description: p.description.clone(),
                        },
                    );
                }
                if widgets::pill(ui, crate::tr!("dialog-delete-playlist"), None, false).clicked() {
                    open(
                        app,
                        Editor::Delete {
                            id: id.clone(),
                            title: p.title.clone(),
                        },
                    );
                }
            }).inner);
            copy_controls(app, ui, &p);
            let (order, manual) = playlist_find(app, ui, &id, &tracks, false);
            rows_ordered(app, ui, &tracks, Some(&id), &order, manual, false);
        }
        Detail::Album(ref key) | Detail::Artist(ref key) => {
            let imports = imported(app);
            let groups = if matches!(detail, Detail::Album(_)) {
                app.mobile_local_library.albums(&imports)
            } else {
                app.mobile_local_library.artists(&imports)
            };
            if let Some(g) = groups.into_iter().find(|g| &g.key == key) {
                super::super::pages::page_title(ui, &g.title);
                rows(app, ui, &g.tracks, None);
            } else {
                close_detail(app);
            }
        }
    }
}
// Count actual new membership only after a successful local transaction.
// Repeated selections of the same ID are one requested song, not extra adds.
fn added_counts(before: usize, after: usize, requested: usize) -> Option<(usize, usize)> {
    let added = after.checked_sub(before)?;
    Some((added, requested.checked_sub(added)?))
}
fn toast_playlist_name(title: &str) -> String {
    use unicode_segmentation::UnicodeSegmentation;
    let mut clusters = title.graphemes(true);
    let mut name: String = clusters.by_ref().take(36).collect();
    if clusters.next().is_some() {
        name.push('…');
    }
    name
}
fn add_to_playlist(app: &mut App, id: &str, tracks: &[Track]) -> bool {
    let Some(before) = app.mobile_local_library.playlist(id).map(|p| p.tracks.len()) else {
        fail(app);
        return false;
    };
    let requested = tracks.iter().map(|t| t.id.as_str()).collect::<HashSet<_>>().len();
    if app.mobile_local_library.add_tracks(id, tracks).is_err() {
        fail(app);
        return false;
    }
    let Some(p) = app.mobile_local_library.playlist(id) else {
        fail(app);
        return false;
    };
    let Some((added, skipped)) = added_counts(before, p.tracks.len(), requested) else {
        fail(app);
        return false;
    };
    let name = toast_playlist_name(&p.title);
    let message = if added == 0 {
        crate::tr!("mobile-device-playlist-already", playlist = name.as_str())
    } else if skipped > 0 {
        crate::tr!("mobile-device-playlist-added-skipped", count = added, skipped = skipped, playlist = name.as_str())
    } else {
        crate::tr!("mobile-device-playlist-added", count = added, playlist = name.as_str())
    };
    app.toast(message);
    true
}

// The chosen media stays in the sheet header, separate from the scrolling
// create/playlist list. These are actual catalog fields, never guessed stats.
fn playlist_picker_selection(app: &App, ui: &mut Ui, tracks: &[Track]) {
    let Some(first) = tracks.first() else { return; };
    let count = tracks.iter().map(|t| t.id.as_str()).collect::<HashSet<_>>().len();
    let (rect, _) = ui.allocate_exact_size(vec2(ui.available_width(), 72.0), Sense::hover());
    ui.painter().rect_filled(rect, 14.0, theme::glass_panel(0.10));
    let cover = Rect::from_center_size(rect.left_center() + vec2(36.0, 0.0), Vec2::splat(56.0));
    track_cover(app, ui, cover, Some(first), &HashSet::new(), accent(app), 10.0);
    let title = if count == 1 { first.title.as_str() } else { crate::tr!("ui-selected-songs") };
    let subtitle = if count == 1 {
        let mut detail = first.artist_line();
        if let Some(seconds) = first.duration {
            if !detail.is_empty() { detail.push_str(" · "); }
            detail.push_str(&clock_text(u64::from(seconds)));
        }
        detail
    } else {
        crate::tr!("status-songs", count = count)
    };
    let x = cover.right() + 12.0;
    let width = (rect.right() - x - 10.0).max(1.0);
    widgets::text_at(ui, pos2(x, rect.top() + 16.0), title, theme::semibold(15.0), ink(), width);
    widgets::text_at(ui, pos2(x, rect.top() + 38.0), &subtitle, theme::regular(12.0), secondary(), width);
}

enum PickerChoice { New, Existing(String) }
fn playlist_picker_rows(app: &App, ui: &mut Ui, query: &mut String) -> Option<PickerChoice> {
    let col = accent(app);
    let ids = HashSet::new();
    let list_count = app.mobile_local_library.playlists().iter()
        .filter(|p| catalog_visible(&p.tracks)).count();
    let mut choice = None;
    let (rect, response) = ui.allocate_exact_size(vec2(ui.available_width(), 64.0), Sense::click());
    let create = crate::tr!("ui-new-playlist");
    let response = widgets::named(response, create);
    let rect = rect.translate(vec2(0.0, press_in(ui, &response)));
    if response.is_pointer_button_down_on() || response.has_focus() {
        ui.painter().rect_filled(rect, 14.0, raised());
    }
    let art = Rect::from_center_size(rect.left_center() + vec2(29.0, 0.0), Vec2::splat(52.0));
    ui.painter().rect_filled(art, 10.0, theme::with_alpha(col, 0.16));
    widgets::icon_at(ui, art.center(), icon::LIST_PLUS, 24.0, col);
    widgets::text_at(ui, pos2(art.right() + 12.0, rect.center().y - 10.0),
        create, theme::semibold(15.0), ink(), (rect.right() - art.right() - 18.0).max(1.0));
    if response.clicked() { choice = Some(PickerChoice::New); }

    if list_count >= 8 || !query.is_empty() {
        ui.add_space(4.0);
        let (r, _) = ui.allocate_exact_size(vec2(ui.available_width(), HIT), Sense::hover());
        ui.painter().rect_filled(r, 14.0, theme::glass_panel(0.10));
        widgets::icon_at(ui, r.left_center() + vec2(18.0, 0.0), icon::SEARCH, 18.0, secondary());
        let inner = Rect::from_min_max(r.min + vec2(34.0, 5.0), r.max - vec2(10.0, 5.0));
        let font = theme::regular(14.0);
        super::super::find::put_mobile_centered(ui, inner, egui::TextEdit::singleline(query)
            .hint_text(egui::RichText::new(crate::tr!("dialog-search-playlists")).font(font.clone()))
            .font(font)
            .frame(egui::Frame::NONE)
            .desired_width(inner.width()));
    }
    let q = query.to_lowercase();
    let mut matched = 0;
    for p in app.mobile_local_library.playlists().iter().filter(|p| {
        catalog_visible(&p.tracks) && p.title.to_lowercase().contains(&q)
    }) {
        matched += 1;
        ui.push_id(&p.id, |ui| {
            let (rect, response) = ui.allocate_exact_size(vec2(ui.available_width(), 64.0), Sense::click());
            let response = widgets::named(response, &p.title);
            if ui.is_rect_visible(rect) {
                let rect = rect.translate(vec2(0.0, press_in(ui, &response)));
                if response.is_pointer_button_down_on() || response.has_focus() {
                    ui.painter().rect_filled(rect, 14.0, raised());
                }
                let art = Rect::from_center_size(rect.left_center() + vec2(29.0, 0.0), Vec2::splat(52.0));
                let items = app.mobile_local_library.playlist_catalog_tracks(&p.id);
                mosaic(app, ui, art, &items, &ids, col, None);
                let count = p.tracks.iter().filter(|id| is_youtube_metadata_id(id)).count();
                let summary = if items.len() == count {
                    playlist_summary(&items)
                } else {
                    crate::tr!("status-songs", count = count)
                };
                let x = art.right() + 12.0;
                let w = (rect.right() - x - 6.0).max(1.0);
                widgets::text_at(ui, pos2(x, rect.top() + 11.0), &p.title, theme::semibold(15.0), ink(), w);
                widgets::text_at(ui, pos2(x, rect.top() + 33.0), &summary, theme::regular(12.0), secondary(), w);
            }
            if response.clicked() { choice = Some(PickerChoice::Existing(p.id.clone())); }
        });
    }
    if matched == 0 && !q.is_empty() {
        ui.label(RichText::new(crate::tr!("nav-empty")).font(theme::regular(13.0)).color(secondary()));
    }
    choice
}

fn open(app: &mut App, editor: Editor) -> bool {
    if app.mobile_local_library.load_error().is_some() {
        return false;
    }
    app.mobile_library_view.editor = Some(Session {
        editor,
        opened: None,
        closing: None,
        close: false,
        bounds: None,
    });
    true
}
pub(in crate::ui) fn open_add(app: &mut App, tracks: Vec<Track>) -> bool {
    !tracks.is_empty()
        && super::super::mobile_local_library::catalog_playlist_tracks(&tracks)
        && open(
            app,
            Editor::Pick {
                tracks,
                query: String::new(),
            },
        )
}
pub(in crate::ui) fn open_new(app: &mut App, tracks: Vec<Track>) -> bool {
    if !super::super::mobile_local_library::catalog_playlist_tracks(&tracks) {
        return false;
    }
    open(
        app,
        Editor::New {
            title: String::new(),
            description: String::new(),
            tracks,
        },
    )
}
pub(in crate::ui) fn editor_open(app: &App) -> bool {
    app.mobile_library_view.editor.is_some()
}
pub(in crate::ui) fn close_editor(app: &mut App) {
    if let Some(e) = app.mobile_library_view.editor.as_mut() {
        e.close = true;
    }
}
fn fields(ui: &mut Ui, title: &mut String, description: &mut String) -> bool {
    use super::super::dialogs::text_field;
    text_field(
        ui,
        crate::tr!("dialog-name"),
        title,
        false,
        crate::tr!("dialog-playlist-name"),
    );
    ui.add_space(8.0);
    text_field(
        ui,
        crate::tr!("dialog-description"),
        description,
        true,
        crate::tr!("dialog-optional-description"),
    );
    !title.trim().is_empty()
}
pub(in crate::ui) fn draw_editor(app: &mut App, ctx: &egui::Context) {
    use crate::library_sync::CopyStatus;
    if let Some(report) = crate::native_google::take_copy_report() {
        let message = match report.status {
            CopyStatus::Complete => crate::tr!(
                "mobile-device-copy-report",
                done = report.done,
                total = report.total,
                skipped = report.skipped
            ),
            CopyStatus::Partial => crate::tr!(
                "mobile-device-copy-partial",
                done = report.done,
                total = report.total
            ),
            CopyStatus::ReviewRequired => crate::tr!("mobile-device-copy-review").to_owned(),
            CopyStatus::Denied | CopyStatus::Failed => {
                crate::tr!("mobile-device-copy-unavailable").to_owned()
            }
        };
        app.toast(message);
    }
    let Some(mut session) = app.mobile_library_view.editor.take() else {
        return;
    };
    let now = ctx.input(|i| i.time);
    let opened = *session.opened.get_or_insert(now);
    let opening = if theme::anim_off() {
        1.0
    } else {
        theme::ease_out(((now - opened) / theme::secs(0.22)) as f32)
    };
    if session.close && session.closing.is_none() {
        session.closing = Some((now, opening));
        ctx.memory_mut(|m| {
            if let Some(id) = m.focused() {
                m.surrender_focus(id);
            }
        });
    }
    let closing = session.closing.is_some();
    let progress = session.closing.map_or(opening, |(at, from)| {
        if theme::anim_off() {
            0.0
        } else {
            from * (1.0 - theme::ease_in_out(((now - at) / theme::secs(0.18)) as f32))
        }
    });
    if closing && progress <= 0.0 {
        return;
    }
    if progress < 1.0 || closing {
        ctx.request_repaint();
    }
    let bounds = if closing {
        session
            .bounds
            .unwrap_or_else(|| playlist_dialog_bounds(ctx))
    } else {
        let b = playlist_dialog_bounds(ctx);
        session.bounds = Some(b);
        b
    };
    let (title, primary, tall) = match &session.editor {
        Editor::New { .. } => (
            crate::tr!("mobile-device-new-playlist"),
            Some(crate::tr!("ui-create")),
            true,
        ),
        Editor::Pick { .. } => (crate::tr!("mobile-device-add-playlist"), None, true),
        Editor::Edit { .. } => (
            crate::tr!("dialog-edit-playlist"),
            Some(crate::tr!("settings-save")),
            true,
        ),
        Editor::Delete { .. } => (
            crate::tr!("dialog-delete-playlist-title"),
            Some(crate::tr!("dialog-delete-playlist")),
            false,
        ),
    };
    let id = egui::Id::unique((
        "mobile-device-editor",
        opened.to_bits(),
        std::mem::discriminant(&session.editor),
    ));
    let mut next = None;
    let mut add = None;
    let (yes, cancel, closed) = if let Editor::Pick { tracks, query } = &mut session.editor {
        let selected = tracks.as_slice();
        let closed = playlist_picker_sheet(
            app, ctx, id, bounds, progress, closing, crate::tr!("ui-add-playlist"),
            |app, ui| playlist_picker_selection(app, ui, selected),
            |app, ui| {
                match playlist_picker_rows(app, ui, query) {
                    Some(PickerChoice::New) => next = Some(Editor::New {
                        title: String::new(), description: String::new(), tracks: selected.to_vec(),
                    }),
                    Some(PickerChoice::Existing(id)) => add = Some((id, selected.to_vec())),
                    None => {}
                }
            },
        );
        (false, false, closed)
    } else {
        playlist_glass_dialog(
        app,
        ctx,
        id,
        bounds,
        progress,
        closing,
        tall,
        primary,
        true,
        |app, ui| {
            ui.label(RichText::new(title).font(theme::bold(20.0)).color(ink()));
            widgets::note(
                ui,
                crate::tr!("mobile-device-only-note"),
                theme::regular(13.0),
                secondary(),
            );
            ui.add_space(10.0);
            match &mut session.editor {
                Editor::New {
                    title, description, ..
                }
                | Editor::Edit {
                    title, description, ..
                } => fields(ui, title, description),
                Editor::Delete { id, title } => {
                    ui.label(crate::tr!(
                        "dialog-delete-playlist-body",
                        title = title.as_str()
                    ));
                    if app
                        .mobile_local_library
                        .playlist(id)
                        .is_some_and(|p| p.tracks.iter().any(|id| is_imported_id(id)))
                    {
                        widgets::note(
                            ui,
                            crate::tr!("mobile-device-delete-catalog-keeps-imports"),
                            theme::regular(12.5),
                            secondary(),
                        );
                    }
                    true
                }
                Editor::Pick { .. } => false,
            }
        },
        )
    };
    if !closing {
        if cancel || closed {
            session.close = true;
        } else if let Some((id, tracks)) = add {
            if add_to_playlist(app, &id, &tracks) {
                session.close = true;
            }
        } else if yes {
            let result = match &session.editor {
                Editor::New {
                    title,
                    description,
                    tracks,
                } => app
                    .mobile_local_library
                    .create_playlist(title, description, tracks)
                    .map(|id| {
                        if let Some(p) = app.mobile_local_library.playlist(&id) {
                            let name = toast_playlist_name(&p.title);
                            let count = p.tracks.len();
                            let message = if count == 0 {
                                crate::tr!("mobile-device-playlist-created", playlist = name.as_str())
                            } else {
                                crate::tr!("mobile-device-playlist-created-with-songs", count = count, playlist = name.as_str())
                            };
                            app.toast(message);
                        }
                    }),
                Editor::Edit {
                    id,
                    title,
                    description,
                } => app
                    .mobile_local_library
                    .edit_playlist(id, title, description),
                Editor::Delete { id, .. } => {
                    let result = app.mobile_local_library.delete_catalog_playlist(id);
                    if result.is_ok() {
                        close_detail(app);
                    }
                    result
                }
                Editor::Pick { .. } => Ok(()),
            };
            if result.is_ok() {
                session.close = true;
            } else {
                fail(app);
            }
        } else if let Some(next) = next {
            // Start the compact name dialog with a fresh opening phase and
            // do not keep the picker's search input focused.
            ctx.memory_mut(|m| {
                if let Some(id) = m.focused() { m.surrender_focus(id); }
            });
            session.editor = next;
            session.opened = None;
            session.bounds = None;
            ctx.request_repaint();
        }
    }
    app.mobile_library_view.editor = Some(session);
    if app
        .mobile_library_view
        .editor
        .as_ref()
        .is_some_and(|e| e.close)
    {
        ctx.request_repaint();
    }
}

#[cfg(test)]
mod playlist_ui_tests {
    use super::*;

    #[test]
    fn mosaic_extra_counts_membership_not_cover_availability() {
        for count in 0..=10 {
            assert_eq!(mosaic_extra(count, false), None);
            assert_eq!(mosaic_extra(count, true), (count > 4).then(|| count - 4));
        }
    }

    #[test]
    fn playlist_add_feedback_counts_actual_unique_membership() {
        assert_eq!(added_counts(4, 5, 1), Some((1, 0)));
        assert_eq!(added_counts(4, 4, 2), Some((0, 2)));
        assert_eq!(added_counts(4, 6, 3), Some((2, 1)));
        assert_eq!(added_counts(4, 3, 1), None);
        assert_eq!(added_counts(4, 7, 2), None);
    }

    #[test]
    fn playlist_grid_fits_phone_and_tablet_widths() {
        for width in [284.0, 354.0, 394.0, 564.0, 600.0, 900.0, 1024.0] {
            let (columns, card) = playlist_columns(width);
            assert!(columns >= 2 && card >= 136.0);
            assert!((columns as f32 * card + (columns - 1) as f32 * 12.0 - width).abs() < 0.001);
        }
        assert_eq!(playlist_columns(284.0).0, 2);
        assert_eq!(playlist_columns(600.0).0, 3);
        assert_eq!(playlist_columns(900.0).0, 4);
    }

    #[test]
    fn catalog_grid_projects_without_hiding_empty_online_playlists() {
        let local = format!("device-audio-{}", "a".repeat(64));
        let online = "Qa1234567_0".to_owned();
        assert!(catalog_visible(&[]));
        assert!(catalog_visible(&[online.clone()]));
        assert!(!catalog_visible(&[local.clone()]));
        assert!(catalog_visible(&[local, online]));
    }

    #[test]
    fn device_rows_distinguish_metadata_from_missing_files() {
        let local = format!("device-audio-{}", "a".repeat(64));
        assert_eq!(device_row(&local, true), DeviceRow::Local);
        assert_eq!(device_row(&local, false), DeviceRow::MissingFile);
        assert_eq!(device_row("Qa1234567_0", false), DeviceRow::Online);
        assert_eq!(device_row("Qa1234567_0", true), DeviceRow::Online);
        assert_eq!(device_row("not-a-valid-id", false), DeviceRow::Invalid);
        assert_eq!(
            official_watch_url("Qa1234567_0").as_deref(),
            Some("https://music.youtube.com/watch?v=Qa1234567_0")
        );
        for invalid in [
            local.as_str(),
            "abc",
            "https://elsewhere.test",
            "Qa1234567/0",
            "Qa1234567?0",
            "Qa1234567&0",
        ] {
            assert!(official_watch_url(invalid).is_none());
        }
    }
    #[test]
    fn actual_duration_clock_handles_hour_boundary() {
        assert_eq!(clock_text(0), "0:00");
        assert_eq!(clock_text(65), "1:05");
        assert_eq!(clock_text(3599), "59:59");
        assert_eq!(clock_text(3601), "1:00:01");
    }

    #[test]
    fn playlist_sort_is_a_view_and_keeps_original_indices() {
        use crate::ui::find::{ListFind, Sort};
        let key = Page::Playlist("playlist-a".into());
        let tracks = vec![
            Track {
                id: "one".into(),
                title: "Zulu".into(),
                duration: Some(90),
                ..Default::default()
            },
            Track {
                id: "two".into(),
                title: "Alpha".into(),
                duration: Some(180),
                ..Default::default()
            },
            Track {
                id: "three".into(),
                title: "Echo".into(),
                duration: None,
                ..Default::default()
            },
        ];
        let mut device = ListFind::default();
        let youtube = ListFind::default();
        device.set_sort(&key, Sort::Title);
        assert_eq!(&*device.rows(&key, &tracks).unwrap(), &[1, 2, 0]);
        assert!(youtube.rows(&key, &tracks).is_none());
        assert_eq!(tracks[0].id, "one");
        device.set_sort(&key, Sort::Duration);
        assert_eq!(&*device.rows(&key, &tracks).unwrap(), &[0, 1, 2]);
        device.set_sort(&key, Sort::Default);
        assert!(device.rows(&key, &tracks).is_none());
    }
}
