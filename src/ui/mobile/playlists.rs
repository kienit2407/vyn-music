use super::*;
use crate::model::Track;
use crate::{
    google_playlists::{Draft, Error, Item, Mutation, Playlist, Privacy, valid_video_id},
    native_google as google,
};
use std::sync::Mutex;

// A mobile-only editor. The account is checked on every frame; it cannot
// accidentally carry a selected playlist into another Google session.
enum Editor {
    New {
        draft: Draft,
        videos: Vec<String>,
    },
    Pick {
        videos: Vec<String>,
        query: String,
    },
    Add {
        playlist: Playlist,
        videos: Vec<String>,
    },
    Edit {
        playlist: Playlist,
        draft: Draft,
    },
    Delete {
        playlist: Playlist,
    },
    Remove {
        playlist: Playlist,
        item: Item,
    },
}
struct ActiveEditor {
    owner: String,
    editor: Editor,
    opened_at: Option<f64>,
    closing_at: Option<(f64, f32)>,
    close_requested: bool,
    last_bounds: Option<Rect>,
}

static EDITOR: Mutex<Option<ActiveEditor>> = Mutex::new(None);

// One serialized native write, one confirmed report. The verified owner guards
// the optional name/operation feedback; the adapter separately rejects stale
// operation generations and clears its report on account changes.
#[derive(Clone, Copy, PartialEq, Eq)]
enum FeedbackKind { Add, Create, Edit, Delete, Remove }
struct Feedback {
    owner: crate::library_sync::OwnerKey,
    email: String,
    kind: FeedbackKind,
    title: String,
    expected: usize,
}
static FEEDBACK: Mutex<Option<Feedback>> = Mutex::new(None);

fn confirmed_feedback(editor: &Editor, email: &str) -> Option<Feedback> {
    use unicode_segmentation::UnicodeSegmentation;
    let (kind, title, expected) = match editor {
        Editor::New { draft, videos } => (FeedbackKind::Create, draft.title.as_str(), 1 + videos.len()),
        Editor::Add { playlist, videos } => (FeedbackKind::Add, playlist.title.as_str(), videos.len()),
        Editor::Edit { draft, .. } => (FeedbackKind::Edit, draft.title.as_str(), 1),
        Editor::Delete { playlist } => (FeedbackKind::Delete, playlist.title.as_str(), 1),
        Editor::Remove { playlist, .. } => (FeedbackKind::Remove, playlist.title.as_str(), 1),
        Editor::Pick { .. } => return None,
    };
    let mut clusters = title.trim().graphemes(true);
    let mut title = clusters.by_ref().take(36).collect::<String>();
    if clusters.next().is_some() { title.push('…'); }
    Some(Feedback { owner: google::verified_owner()?, email: email.to_owned(), kind, title, expected })
}

impl Feedback {
    fn current(&self) -> bool {
        google::profile().is_some_and(|p| p.email == self.email)
            && google::verified_owner().as_ref() == Some(&self.owner)
    }
    fn message(&self, report: &crate::google_playlists::WriteReport) -> Option<String> {
        // An ambiguous, partial, malformed or uncorrelated report keeps its
        // existing generic wording; never transform it into a claimed success.
        if report.error.is_some() || report.total != self.expected
            || report.done.checked_add(report.skipped) != Some(report.total) { return None; }
        let title = self.title.as_str();
        if self.kind == FeedbackKind::Add {
            return Some(if report.done == 0 && report.skipped > 0 {
                crate::tr!("mobile-device-playlist-already", playlist = title)
            } else if report.done > 0 && report.skipped > 0 {
                crate::tr!("mobile-device-playlist-added-skipped", count = report.done, skipped = report.skipped, playlist = title)
            } else if report.done > 0 {
                crate::tr!("mobile-device-playlist-added", count = report.done, playlist = title)
            } else { return None; });
        }
        if report.skipped != 0 || report.done == 0 { return None; }
        Some(match self.kind {
            FeedbackKind::Create if report.done == 1 => crate::tr!("mobile-device-playlist-created", playlist = title),
            FeedbackKind::Create => crate::tr!("mobile-device-playlist-created-with-songs", count = report.done - 1, playlist = title),
            FeedbackKind::Edit => crate::tr!("mobile-playlist-edited", playlist = title),
            FeedbackKind::Delete => crate::tr!("mobile-playlist-deleted", playlist = title),
            FeedbackKind::Remove => crate::tr!("mobile-playlist-removed", playlist = title),
            FeedbackKind::Add => return None,
        })
    }
}


fn begin_close(active: &mut ActiveEditor, ctx: &egui::Context, now: f64, progress: f32) {
    if active.closing_at.is_none() {
        active.closing_at = Some((now, progress));
        // Surrender the editor's keyboard once, keeping its last bounds during
        // the exit. Another screen never receives this closing editor's focus.
        ctx.memory_mut(|m| {
            if let Some(id) = m.focused() { m.surrender_focus(id); }
        });
        ctx.request_repaint();
    }
}


fn open(editor: Editor) -> bool {
    let Some(profile) = google::profile().filter(|p| !p.email.is_empty()) else {
        return false;
    };
    if google::busy() {
        return false;
    }
    *EDITOR.lock().unwrap() = Some(ActiveEditor {
        owner: profile.email, editor, opened_at: None, closing_at: None,
        close_requested: false, last_bounds: None,
    });
    true
}
fn videos(tracks: Vec<Track>) -> Option<Vec<String>> {
    let ids: Vec<_> = tracks.into_iter().map(|t| t.id).collect();
    (ids.len() <= 50 && ids.iter().all(|id| valid_video_id(id))).then_some(ids)
}
pub(in crate::ui) fn open_add(tracks: Vec<Track>) -> bool {
    videos(tracks)
        .filter(|v| !v.is_empty())
        .is_some_and(|videos| {
            open(Editor::Pick {
                videos,
                query: String::new(),
            })
        })
}
pub(in crate::ui) fn open_new(tracks: Vec<Track>) -> bool {
    videos(tracks).is_some_and(|videos| {
        open(Editor::New {
            draft: Draft::default(),
            videos,
        })
    })
}
pub(in crate::ui) fn open_remove(rows: Vec<usize>) -> bool {
    if rows.len() != 1 {
        return false;
    }
    let library = google::library();
    let Some(playlist) = library.selected else {
        return false;
    };
    let Some(item) = library
        .tracks
        .as_ref()
        .and_then(|items| items.get(rows[0]))
        .cloned()
    else {
        return false;
    };
    open(Editor::Remove { playlist, item })
}
pub(in crate::ui) fn editor_open() -> bool {
    EDITOR.lock().unwrap().is_some()
}
pub(in crate::ui) fn close_editor() {
    if let Some(active) = EDITOR.lock().unwrap().as_mut() {
        active.close_requested = true;
    }
}

fn draft_fields(ui: &mut Ui, draft: &mut Draft) {
    use super::super::dialogs::text_field;
    text_field(
        ui,
        crate::tr!("dialog-name"),
        &mut draft.title,
        false,
        crate::tr!("dialog-playlist-name"),
    );
    ui.add_space(8.0);
    text_field(
        ui,
        crate::tr!("dialog-description"),
        &mut draft.description,
        true,
        crate::tr!("dialog-optional-description"),
    );
    ui.add_space(10.0);
    ui.label(
        RichText::new(crate::tr!("dialog-visibility"))
            .font(theme::semibold(14.0))
            .color(ink()),
    );
    ui.horizontal_wrapped(|ui| {
        for privacy in [Privacy::Private, Privacy::Unlisted, Privacy::Public] {
            if widgets::pill(ui, privacy.label(), None, privacy == draft.privacy).clicked() {
                draft.privacy = privacy;
            }
        }
    });
    // All choices have a short explanation: the text changes, not the modal
    // structure or the API privacy value, when a different pill is selected.
    let help = match draft.privacy {
        Privacy::Private => crate::tr!("mobile-playlist-privacy-private-help"),
        Privacy::Unlisted => crate::tr!("mobile-playlist-privacy-link-help"),
        Privacy::Public => crate::tr!("mobile-playlist-privacy-public-help"),
    };
    ui.add_space(5.0);
    widgets::note(ui, help, theme::regular(12.5), secondary());
}
fn consent_note(ui: &mut Ui) {
    ui.add_space(12.0);
    widgets::note(
        ui,
        crate::tr!("mobile-playlist-write-consent"),
        theme::regular(12.5),
        secondary(),
    );
}
pub(in crate::ui) fn draw_editor(app: &mut App, ctx: &egui::Context) {
    let report = google::take_write_report();
    let pending = {
        let mut slot = FEEDBACK.lock().unwrap();
        if slot.as_ref().is_some_and(|f| !f.current()) { *slot = None; }
        if report.is_some() || !google::busy() { slot.take() } else { None }
    };
    if let Some(report) = report {
        let named = pending.and_then(|f| f.message(&report));
        let message = if let Some(message) = named { message }
        else if report.error == Some(Error::Access) && report.done == 0 {
            crate::tr!("mobile-playlist-write-denied").to_owned()
        } else if report.error.is_some() && report.done == 0 {
            crate::tr!("mobile-playlist-write-failed").to_owned()
        } else if report.error.is_some() {
            crate::tr!(
                "mobile-playlist-write-partial",
                done = report.done,
                total = report.total
            )
        } else if report.done == 0 && report.skipped > 0 {
            crate::tr!("mobile-playlist-write-already").to_owned()
        } else if report.skipped > 0 {
            crate::tr!(
                "mobile-playlist-write-skipped",
                done = report.done,
                skipped = report.skipped
            )
        } else if report.done > 0 {
            crate::tr!("mobile-playlist-write-ok").to_owned()
        } else {
            crate::tr!("mobile-playlist-write-failed").to_owned()
        };
        app.toast(message);
    }
    let Some(mut active) = EDITOR.lock().unwrap().take() else {
        return;
    };
    // Account changes abandon editing and any exit paint immediately.
    if !google::profile().is_some_and(|p| p.email == active.owner) {
        return;
    }
    let now = ctx.input(|i| i.time);
    let animations = !theme::anim_off();
    let opened = *active.opened_at.get_or_insert(now);
    let opening = if animations {
        theme::ease_out(((now - opened) / theme::secs(0.22)) as f32)
    } else { 1.0 };
    if active.close_requested {
        begin_close(&mut active, ctx, now, opening);
    }
    let closing = active.closing_at.is_some();
    let progress = active.closing_at.map_or(opening, |(at, from)| {
        if animations { from * (1.0 - theme::ease_in_out(((now - at) / theme::secs(0.18)) as f32)) }
        else { 0.0 }
    });
    if closing && progress <= 0.0 { return; }
    if progress < 1.0 || closing { ctx.request_repaint(); }
    let bounds = if closing {
        active.last_bounds.unwrap_or_else(|| playlist_dialog_bounds(ctx))
            .intersect(ctx.content_rect().shrink(12.0))
    } else {
        let bounds = playlist_dialog_bounds(ctx);
        active.last_bounds = Some(bounds);
        bounds
    };
    let mut next = None;
    // New editor sessions/variants have their own scroll/focus state, so a
    // scrolled playlist picker cannot start a new draft half way down.
    let id = egui::Id::unique(("mobile-google-playlist-editor", opened.to_bits(), std::mem::discriminant(&active.editor)));
    let (title, primary, tall) = match &active.editor {
        Editor::New { .. } => (crate::tr!("ui-new-playlist"), Some(crate::tr!("ui-create")), true),
        Editor::Edit { .. } => (crate::tr!("dialog-edit-playlist"), Some(crate::tr!("settings-save")), true),
        Editor::Pick { .. } => (crate::tr!("ui-add-playlist"), None, true),
        Editor::Add { .. } => (crate::tr!("ui-add-playlist"), Some(crate::tr!("ui-add-playlist")), false),
        Editor::Delete { .. } => (crate::tr!("dialog-delete-playlist-title"), Some(crate::tr!("dialog-delete-playlist")), false),
        Editor::Remove { .. } => (crate::tr!("ui-remove-playlist"), Some(crate::tr!("ui-remove-playlist")), false),
    };
    let editor = &mut active.editor;
    let (yes, cancel, closed) = playlist_glass_dialog(app, ctx, id, bounds, progress, closing, tall, primary, !google::busy(), |_, ui| {
        ui.label(RichText::new(title).font(theme::bold(20.0)).color(ink()));
        ui.add_space(12.0);
        match editor {
            Editor::New { draft, .. } | Editor::Edit { draft, .. } => {
                draft_fields(ui, draft);
                consent_note(ui);
                draft.valid()
            }
            Editor::Delete { playlist } => {
                ui.label(crate::tr!(
                    "dialog-delete-playlist-body",
                    title = playlist.title.as_str()
                ));
                consent_note(ui);
                true
            }
            Editor::Remove { playlist, item } => {
                ui.label(crate::tr!(
                    "mobile-playlist-remove-confirm",
                    title = item.track.title.as_str(),
                    playlist = playlist.title.as_str()
                ));
                consent_note(ui);
                true
            }
            Editor::Pick { videos, query } => {
                if widgets::pill(
                    ui,
                    crate::tr!("ui-new-playlist"),
                    Some(icon::LIST_PLUS),
                    false,
                )
                .clicked()
                {
                    next = Some(Editor::New {
                        draft: Draft::default(),
                        videos: videos.clone(),
                    });
                }
                ui.add_space(8.0);
                ui.add(
                    egui::TextEdit::singleline(query)
                        .hint_text(crate::tr!("dialog-search-playlists"))
                        .desired_width(ui.available_width()),
                );
                let library = google::library();
                if let Some(lists) = library.lists {
                    let query = query.to_lowercase();
                    for p in lists
                        .iter()
                        .filter(|p| p.title.to_lowercase().contains(&query))
                    {
                        let response = ui.add_sized(
                            [ui.available_width(), 44.0],
                            egui::Button::new(p.title.as_str()),
                        );
                        if response.clicked() {
                            next = Some(Editor::Add {
                                playlist: p.clone(),
                                videos: videos.clone(),
                            });
                        }
                    }
                } else if google::busy() || library.loading {
                    widgets::loader(ui);
                } else {
                    ui.label(crate::tr!("mobile-playlist-permission"));
                    if widgets::pill(ui, crate::tr!("mobile-playlist-connect"), None, false)
                        .clicked() && !closing
                    {
                        google::start(google::Operation::Authorize, ctx);
                    }
                }
                false
            }
            Editor::Add { playlist, videos } => {
                ui.label(crate::tr!(
                    "mobile-playlist-add-confirm",
                    count = videos.len(),
                    playlist = playlist.title.as_str()
                ));
                consent_note(ui);
                !videos.is_empty()
            }
        }
    });
    if closing {
        // Even if a widget were to report a stale click on the exit frame,
        // nothing may call google::write or reopen the editor after close.
        *EDITOR.lock().unwrap() = Some(active);
        return;
    }
    // A mutation is built only after the fixed footer's explicit primary
    // action. The same draft, account and validation are used as before.
    let mutation = if yes {
        match &active.editor {
            Editor::New { draft, videos } if draft.valid() => Some(Mutation::Create { draft: draft.clone(), videos: videos.clone() }),
            Editor::Edit { playlist, draft } if draft.valid() => Some(Mutation::Edit { playlist: playlist.clone(), draft: draft.clone() }),
            Editor::Delete { playlist } => Some(Mutation::Delete { playlist_id: playlist.id.clone() }),
            Editor::Remove { playlist, item } => Some(Mutation::Remove { playlist_id: playlist.id.clone(), item_id: item.id.clone() }),
            Editor::Add { playlist, videos } if !videos.is_empty() => Some(Mutation::Add { playlist_id: playlist.id.clone(), videos: videos.clone() }),
            _ => None,
        }
    } else { None };
    let dismiss = if let Some(mutation) = mutation {
        let feedback = confirmed_feedback(&active.editor, &active.owner);
        if google::write(mutation, ctx) {
            *FEEDBACK.lock().unwrap() = feedback;
            true
        } else {
            app.toast(crate::tr!("mobile-playlist-write-unavailable"));
            false
        }
    } else { cancel || closed };
    if dismiss {
        begin_close(&mut active, ctx, now, progress);
        if !animations { return; }
    } else if let Some(next) = next {
        active.editor = next;
    }
    *EDITOR.lock().unwrap() = Some(active);
}

pub(in crate::ui) fn detail_open(app: &App) -> bool {
    matches!(app.page, Page::Library(LibTab::Playlists)) && google::library().selected.is_some()
}

#[derive(Clone)]
struct PlaylistPreview {
    title: String,
    thumbs: Vec<crate::model::Thumb>,
    count: u64,
}

impl From<&Playlist> for PlaylistPreview {
    fn from(p: &Playlist) -> Self {
        Self { title: p.title.clone(), thumbs: p.thumbs.clone(), count: p.count }
    }
}

#[derive(Clone, Default)]
struct PlaylistMotion {
    owner: Option<crate::library_sync::OwnerKey>,
    motion: super::list_motion::Motion,
    visible: std::collections::HashMap<String, PlaylistPreview>,
}

fn playlist_catalog_rows(app: &App, ui: &mut Ui, lists: &[Playlist]) {
    let key = egui::Id::unique("google-playlist-catalog-motion");
    let owner = google::verified_owner();
    let mut state = ui.ctx().data(|d| d.get_temp::<PlaylistMotion>(key))
        .filter(|state| state.owner == owner && owner.is_some())
        .unwrap_or_else(|| PlaylistMotion { owner: owner.clone(), ..Default::default() });
    let old_visible = std::mem::take(&mut state.visible);
    let rows = state.motion.update(lists.iter().map(|p| p.id.clone()).collect(),
        ui.input(|i| i.time), !theme::anim_off() && !super::tab_slide_active(ui.ctx()),
        theme::secs(0.24), theme::secs(0.18), |key| old_visible.contains_key(key));
    let by_id: std::collections::HashMap<&str, &Playlist> =
        lists.iter().map(|p| (p.id.as_str(), p)).collect();
    if rows.is_empty() {
        empty_state(ui, app.page_insets[1], icon::LIST_MUSIC, crate::tr!("mobile-playlist-empty"));
    }
    for row in rows {
        let nominal = Rect::from_min_size(ui.cursor().min, vec2(ui.available_width(), 74.0));
        let visible = ui.is_rect_visible(nominal);
        if visible && (!row.alive || row.fraction < 1.0) {
            ui.ctx().request_repaint_after(std::time::Duration::from_millis(16));
        }
        let spacing = ui.spacing().item_spacing.y;
        if !row.alive || row.fraction < 1.0 {
            ui.spacing_mut().item_spacing.y = spacing * row.fraction;
        }
        let (_, rect) = ui.allocate_space(vec2(ui.available_width(), 74.0 * row.fraction));
        ui.spacing_mut().item_spacing.y = spacing;
        if !visible || !rect.is_positive() { continue; }
        let live = by_id.get(row.key.as_str()).copied().filter(|_| row.alive);
        let Some(preview) = live.map(PlaylistPreview::from)
            .or_else(|| old_visible.get(&row.key).cloned()) else { continue; };
        let clip = ui.clip_rect();
        let opacity = ui.opacity();
        ui.set_clip_rect(clip.intersect(rect));
        ui.multiply_opacity(row.fraction);
        // A tombstone does not register a click, long-press or menu.
        let response = live.map(|_| widgets::named(ui.interact(rect, ui.scope_id().with(("playlist", &row.key)), Sense::click()), &preview.title));
        let press = response.as_ref().map_or(0.0, |response| press_in(ui, response));
        ui.painter().rect_filled(rect, 14, theme::glass_panel(press * 0.12));
        // The full-sized thumbnail and title are clipped as their row collapses,
        // keeping the actual visible/hit rectangles in sync.
        let art = Rect::from_center_size(rect.left_center() + vec2(30.0, 0.0), Vec2::splat(58.0));
        widgets::paint_cover(ui, art, &preview.thumbs, 12.0, 1.0);
        let w = (rect.width() - 102.0).max(1.0);
        let title = widgets::galley(ui, &preview.title, theme::semibold(16.0), ink(), w);
        let count = crate::tr!("status-songs", count = preview.count);
        let count = widgets::galley(ui, &count, theme::regular(14.0), secondary(), w);
        ui.painter().galley(pos2(rect.left() + 72.0, rect.center().y - 23.0), title, ink());
        ui.painter().galley(pos2(rect.left() + 72.0, rect.center().y + 2.0), count, secondary());
        widgets::icon_at(ui, rect.right_center() - vec2(12.0, 0.0), icon::CHEVRON_RIGHT, 17.0, secondary());
        ui.set_clip_rect(clip);
        ui.set_opacity(opacity);
        if let (Some(p), Some(response)) = (live, response) {
            if response.clicked() { google::select_playlist(Some(p.clone()), ui.ctx()); }
        }
        if state.visible.len() < 32 {
            state.visible.insert(row.key, preview);
        }
    }
    ui.ctx().data_mut(|d| d.insert_temp(key, state));
}

pub(in crate::ui) fn show(app: &mut App, ui: &mut Ui, now: f64) {
    let library = google::library();
    let detail = library.selected.as_ref();
    let title = detail.map_or_else(
        || crate::tr!("nav-playlists").to_owned(),
        |p| p.title.clone(),
    );
    let access = library.error == Some(Error::Access);
    let label = match library.error {
        Some(Error::Access) => crate::tr!("mobile-playlist-connect"),
        Some(Error::Failed) => crate::tr!("mobile-retry"),
        None => crate::tr!("mobile-playlist-refresh"),
    };
    ui.horizontal_wrapped(|ui| {
        let action_width = if library.loading || google::busy() {
            HIT
        } else {
            widgets::pill_width(ui, label, None)
        };
        pages::compact_heading(ui, &title, action_width + ui.spacing().item_spacing.x);
        if library.loading || google::busy() {
            widgets::loader(ui);
        } else if widgets::pill(ui, label, None, false).clicked() {
            google::start(
                if access {
                    google::Operation::Authorize
                } else {
                    google::Operation::Refresh
                },
                ui.ctx(),
            );
        }
    });
    if let Some(error) = library.error {
        let message = match error {
            Error::Access => crate::tr!("mobile-playlist-permission"),
            Error::Failed => crate::tr!("mobile-playlist-failed"),
        };
        widgets::note(ui, message, theme::regular(14.0), secondary());
    }
    ui.add_space(10.0);
    // Create/edit controls are available even when the playlist is empty.
    super::home_rail(ui, "library-official-playlist-actions", |ui| {
        ui.add_enabled_ui(!google::busy(), |ui| ui.horizontal(|ui| {
            if let Some(p) = detail {
                if widgets::pill(ui, crate::tr!("dialog-edit-playlist"), None, false).clicked() {
                    open(Editor::Edit {
                        playlist: p.clone(),
                        draft: p.draft(),
                    });
                }
                if widgets::pill(ui, crate::tr!("dialog-delete-playlist"), None, false).clicked() {
                    open(Editor::Delete {
                        playlist: p.clone(),
                    });
                }
            } else if widgets::pill(
                ui,
                crate::tr!("ui-new-playlist"),
                Some(icon::LIST_PLUS),
                true,
            )
            .clicked()
            {
                open_new(Vec::new());
            }
        }));
    });
    ui.add_space(8.0);
    if detail.is_some() {
        if let Some(items) = library.tracks {
            let tracks: Vec<_> = items.iter().map(|item| item.track.clone()).collect();
            if tracks.is_empty() {
                let id=egui::Id::unique(("official-playlist-song-motion",&detail.expect("playlist detail").id));
                let owner=google::verified_owner();
                super::list_motion::SongPaint::begin(ui,id,Some(Vec::new()),owner.clone(),owner.is_some()).finish(ui);
                empty_state(ui, app.page_insets[1], icon::MUSIC, crate::tr!("nav-empty"));
                return;
            }
            super::home_rail(ui, "library-official-play-controls", |ui| ui.horizontal(|ui| {
                if widgets::pill(ui, crate::tr!("ui-play"), Some(icon::PLAY), true).clicked() {
                    app.actions.push(Action::PlayFound(tracks.clone(), 0));
                }
                if widgets::pill(ui, crate::tr!("ui-shuffle"), Some(icon::SHUFFLE), false).clicked()
                {
                    app.actions.push(Action::Shuffle(tracks.clone()));
                }
            }).inner);
            ui.add_space(12.0);
            // Sort/filter the metadata view only: original indexes still identify
            // playlist items for explicit removal and existing playback actions.
            let playlist=detail.expect("playlist detail");
            let (order, manual) = super::device_library::playlist_find(app,ui,&playlist.id,&tracks,true);
            let rows = pages::Rows::new(app, now);
            let snapshot=if manual && order.len()==tracks.len() && !google::busy() && !library.loading && library.error.is_none()
                && google::verified_owner().is_some() {
                crate::google_playlists::reorder_snapshot(&items,&playlist.id,playlist.count)
            } else {None};
            let list=egui::Id::unique(("official-playlist-reorder",&playlist.id));
            if snapshot.is_none() {super::super::row_drag::cancel_mobile_list(&mut app.row_drag,list);}
            let drag_rows=super::super::row_drag::Rows {top:ui.cursor().top(),first:0,lowest:0,end:order.len(),accent:accent(app),spaced:None};
            let drag=&mut app.row_drag;
            let can_move=snapshot.is_some();
            let busy=google::busy();
            let owner=google::verified_owner();
            let mut motion=super::list_motion::SongPaint::begin(ui,egui::Id::unique(("official-playlist-song-motion",&playlist.id)),
                (order.len()<=1000).then(||order.iter().map(|&i|items[i].id.clone()).collect()),owner.clone(),
                owner.is_some() && manual && drag.is_none());
            widgets::visible_rows(ui,order.len(),|ui,visible|{
                let i=order[visible];
                let t=&tracks[i];
                let mut opts=rows.opts(&app.liked,t,None,false);
                if !busy && drag.is_none(){opts.remove=Some(widgets::PlaylistRemove::PageRow(i));}
                if can_move && !motion.moving() {super::super::row_drag::mobile_grip(ui,drag,list,i,t,Some(&items[i].id));}
                let grip=if can_move {super::super::row_drag::MOBILE_GRIP}else{0.0};
                let before=app.actions.len();
                let resp=motion.row(ui,&items[i].id,t,|ui|
                    super::super::row_drag::mobile_shift(ui,drag,list,drag_rows,i,|ui|{
                        if can_move {super::super::row_drag::mobile_grip_paint(ui);}
                        widgets::mobile_playlist_drag_row(ui,t,&opts,&mut app.actions,grip)
                    }));
                if motion.moving(){app.actions.truncate(before);}
                if resp.clicked() && drag.is_none() && !motion.moving() {app.actions.push(Action::PlayFound(tracks.clone(),i));}
            });
            motion.finish(ui);
            if let Some(expected)=snapshot
                && let Some(d)=super::super::row_drag::feedback(ui,drag,list,drag_rows)
                && let Some(item)=items.get(d.from)
                && d.entry.as_deref()==Some(item.id.as_str()) && d.id==item.track.id {
                let to=if d.gap>d.from {d.gap-1}else{d.gap};
                if to!=d.from && to<items.len() && !google::write(Mutation::Move {
                    playlist_id:playlist.id.clone(),item_id:item.id.clone(),video_id:item.track.id.clone(),
                    from:d.from as u32,to:to as u32,expected,
                },ui.ctx()) {
                    app.toast(crate::tr!("mobile-playlist-write-failed"));
                }
            }
        } else if library.loading {
            list_loading(ui, now, 7);
        }
    } else if let Some(lists) = library.lists {
        playlist_catalog_rows(app, ui, &lists);
    } else if library.loading {
        list_loading(ui, now, 6);
    }
}
