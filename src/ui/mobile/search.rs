//! Search is a tab. Only the field is pinned; suggestions scroll on the same surface as results.
use super::*;

pub(super) fn submit(app: &mut App, ctx: &egui::Context, state: &mut State, query: String) {
    let query = query.trim().to_owned();
    if query.is_empty() {
        return;
    }
    app.suggestions = Default::default();
    app.suggest_sel = None;
    app.suggest_due = None;
    app.suggest_round = app.suggest_round.wrapping_add(1);
    app.search_refocus = false;
    app.search_focused = false;
    app.forget_held = false;
    app.search_menu = false;
    ctx.memory_mut(|m| m.surrender_focus(egui::Id::unique("mobile-search-input")));
    if let Some(link) = crate::link::parse(&query) {
        app.actions.push(Action::OpenLink(link, false));
    } else {
        if app
            .mobile_search_history
            .remember(app.backend.data_dir(), &query)
            .is_err()
        {
            app.toast(crate::tr!("mobile-search-history-save-failed"));
        }
        state.search_landing = false;
        app.search_text.clone_from(&query);
        app.go(Page::Search(query));
    }
    ctx.request_repaint();
}

#[derive(Debug, PartialEq, Eq)]
enum Pick {
    Search(String),
    Edit(String),
    Forget(String),
}

// A long touch is reported as a secondary click by egui, sometimes in the
// same frame as clicked(). Give it priority over re-submitting this term.
fn recent_pick(text: &str, held: bool, tapped: bool) -> Option<Pick> {
    if held {
        Some(Pick::Forget(text.to_owned()))
    } else if tapped {
        Some(Pick::Search(text.to_owned()))
    } else {
        None
    }
}

#[derive(Clone)]
struct PendingForget {
    term: String,
    wait_release: bool,
}

impl PendingForget {
    fn ready(&mut self, down: bool, released: bool) -> bool {
        // The original long press must finish before the dialog can accept a
        // click (including its backdrop). Do not treat its release as Delete.
        if self.wait_release && !down && !released {
            self.wait_release = false;
        }
        !self.wait_release
    }

    fn still_valid(&self, eligible: bool, query: &str, entries: &[String]) -> bool {
        eligible && query.trim().is_empty() && entries.iter().any(|term| term == &self.term)
    }
}

// A dismissal always wins over a simultaneous click; only an armed explicit
// destructive action is allowed to change the local history.
fn forget_choice(ready: bool, delete: bool, cancel: bool, closed: bool) -> Option<bool> {
    if !ready {
        None
    } else if cancel || closed {
        Some(false)
    } else if delete {
        Some(true)
    } else {
        None
    }
}

fn term_row(ui: &mut Ui, text: &str, recent: bool) -> Option<Pick> {
    term_row_fraction(ui, text, recent, 1.0, true)
}

fn term_row_fraction(ui: &mut Ui, text: &str, recent: bool, fraction: f32, alive: bool) -> Option<Pick> {
    let visible = Rect::from_min_size(ui.cursor().min, vec2(ui.available_width(), 52.0));
    if (fraction < 1.0 || !alive) && ui.is_rect_visible(visible) {
        ui.ctx().request_repaint_after(std::time::Duration::from_millis(16));
    }
    let (_, rect) = ui.allocate_space(vec2(ui.available_width(), 52.0 * fraction));
    if !rect.is_positive() || !ui.is_rect_visible(rect) { return None; }
    let clip = ui.clip_rect();
    let opacity = ui.opacity();
    ui.set_clip_rect(clip.intersect(rect));
    ui.multiply_opacity(fraction);
    let result = paint_term(ui, rect, text, recent, alive);
    ui.set_clip_rect(clip);
    ui.set_opacity(opacity);
    result
}

fn paint_term(ui: &mut Ui, rect: Rect, text: &str, recent: bool, alive: bool) -> Option<Pick> {
    let end = rect.right() - HIT;
    let edit = rect.with_min_x(end);
    let title = if recent { rect } else { rect.with_max_x(end) };
    let id = ui.next_auto_id();
    let row = alive.then(|| widgets::named(ui.interact(title, id.with("term"), Sense::click()), text));
    let press = row.as_ref().map_or(0.0, |r| press_in(ui, r));
    ui.painter()
        .rect_filled(rect, 16, theme::glass_panel(0.10 * press));
    let glyph = if recent { icon::HISTORY } else { icon::SEARCH };
    widgets::icon_at(
        ui,
        title.left_center() + vec2(15.0, 0.0),
        glyph,
        19.0,
        secondary(),
    );
    let galley = widgets::galley(
        ui,
        text,
        theme::regular(16.5),
        ink(),
        (title.width() - 44.0).max(1.0),
    );
    ui.painter_at(title).galley(
        title.left_center() + vec2(38.0, -galley.size().y / 2.0),
        galley,
        ink(),
    );
    let Some(row) = row else { return None; };
    if recent {
        // The whole history row is the hit target. Using egui's native
        // long-touch recognizer leaves vertical drag scrolling to ScrollArea.
        return recent_pick(text, row.secondary_clicked(), row.clicked());
    }
    let fill = widgets::named(
        ui.interact(edit, id.with("edit"), Sense::click()),
        crate::tr!("mobile-fill-search"),
    );
    let c = edit.center() + vec2(4.0, 0.0);
    let stroke = egui::Stroke::new(1.7, secondary());
    ui.painter()
        .line_segment([c + vec2(6.0, 6.0), c - vec2(6.0, 6.0)], stroke);
    ui.painter().add(egui::Shape::line(
        vec![c + vec2(4.0, -6.0), c - vec2(6.0, 6.0), c + vec2(-6.0, 4.0)],
        stroke,
    ));
    if fill.clicked() {
        Some(Pick::Edit(text.to_owned()))
    } else if row.clicked() {
        Some(Pick::Search(text.to_owned()))
    } else {
        None
    }
}

pub(super) fn body(app: &mut App, ui: &mut Ui, state: &mut State, now: f64) {
    let query = app.search_text.trim().to_owned();
    let editing = search_editing(app);
    let [top, dock] = app.page_insets;
    let reserve = if editing { 0.0 } else { dock };
    if let Some(y) = keyboard_top(ui.ctx()) {
        let bottom = (y - 8.0).min(ui.max_rect().bottom());
        ui.set_max_height((bottom - ui.max_rect().top()).max(0.0));
        ui.set_clip_rect(ui.clip_rect().with_max_y(bottom));
    }
    let salt = ("mobile-discovery", &query);
    let _parent = widgets::native_scroll_parent(ui, salt);
    let mut pick = None;
    app.search_menu = false;
    let out = egui::ScrollArea::vertical()
        .id_salt(salt)
        .content_margin(egui::Margin::symmetric(PAD as i8, 0))
        .auto_shrink(false)
        .show_native(ui, |ui| {
            ui.spacing_mut().item_spacing.y = 0.0;
            ui.add_space(top);
            if let Some(link) = crate::link::parse(&query) {
                shell::link_row(ui, app, link);
            } else {
                let fresh = app.suggestions.0 == query;
                if query.is_empty() {
                    // The initiating click must never continue into a
                    // recommendation in the same immediate-mode frame.
                    if !crate::microphone::pending() {
                        recent(app, ui, &mut pick);
                        discover(app, ui, now, &mut pick);
                    }
                } else if fresh && (!app.suggestions.1.is_empty() || !app.suggestions.2.is_empty())
                {
                    for term in &app.suggestions.1 {
                        if let Some(choice) = term_row(ui, &term.text, false) {
                            pick = Some(choice);
                        }
                    }
                    if !app.suggestions.2.is_empty() {
                        shell::suggested_hits(ui, app, None);
                    }
                } else {
                    // A search remains actionable even if autocomplete is offline.
                    pick = term_row(ui, &query, false);
                    let id = ui.scope_id().with("typing");
                    let since = ui
                        .ctx()
                        .data_mut(|d| *d.get_temp_mut_or_insert_with(id, || now));
                    if !fresh && (0.35..3.0).contains(&(now - since)) {
                        list_loading(ui, now, 3);
                    } else if !fresh && now - since < 0.35 {
                        ui.ctx()
                            .request_repaint_after(std::time::Duration::from_millis(100));
                    }
                }
            }
            ui.add_space(reserve + 24.0);
        });
    app.page_scrolled = out.state.clamped_offset().y;
    // The history pane stays painted under its own modal. Ignore a stale
    // row release from the originating touch while its confirmation exists.
    if ui.ctx().data(|d| d.get_temp::<PendingForget>(forget_modal_layer().id).is_some()) {
        return;
    }
    match pick {
        Some(Pick::Search(text)) => submit(app, ui.ctx(), state, text),
        Some(Pick::Edit(text)) => {
            app.search_text = text;
            app.search_refocus = true;
            app.suggest_due = Some(now);
            state.search_landing = true;
            ui.ctx().request_repaint();
        }
        Some(Pick::Forget(text)) => {
            app.search_refocus = false;
            app.search_focused = false;
            ui.ctx()
                .memory_mut(|m| m.surrender_focus(egui::Id::unique("mobile-search-input")));
            ui.ctx().data_mut(|d| d.insert_temp(forget_modal_layer().id, PendingForget {
                term: text, wait_release: true,
            }));
            ui.ctx().request_repaint();
        }
        None => {}
    }
}

#[derive(Clone, Default)]
struct RecentMotion {
    motion: super::list_motion::Motion,
    visible: std::collections::HashSet<String>,
}

fn recent(app: &App, ui: &mut Ui, pick: &mut Option<Pick>) {
    let key = ui.scope_id().with("recent-list-motion");
    let mut state = ui.ctx().data(|d| d.get_temp::<RecentMotion>(key)).unwrap_or_default();
    let old_visible = std::mem::take(&mut state.visible);
    let active = !theme::anim_off() && !super::tab_slide_active(ui.ctx());
    let rows = state.motion.update(app.mobile_search_history.entries().to_vec(),
        ui.input(|i| i.time), active, theme::secs(0.24), theme::secs(0.18),
        |key| old_visible.contains(key));
    if !rows.is_empty() {
        // When the last term leaves, its heading also shrinks; it never flashes blank.
        let section = if rows.iter().any(|r| r.alive) { 1.0 }
            else { rows.iter().map(|r| r.fraction).fold(0.0f32, f32::max) };
        ui.add_space(12.0 * section);
        if section >= 1.0 {
            ui.label(RichText::new(crate::tr!("mobile-recent-searches"))
                .font(theme::bold(22.0)).color(ink()));
        } else {
            let g = widgets::galley(ui, crate::tr!("mobile-recent-searches"), theme::bold(22.0),
                ink(), ui.available_width());
            let (_, r) = ui.allocate_space(vec2(ui.available_width(), g.size().y * section));
            ui.painter_at(r).galley(r.min, g, theme::with_alpha(ink(), section));
        }
        ui.add_space(8.0 * section);
        for row in rows {
            let bounds = Rect::from_min_size(ui.cursor().min, vec2(ui.available_width(), 52.0));
            if ui.is_rect_visible(bounds) { state.visible.insert(row.key.clone()); }
            if let Some(choice) = ui.push_id(&row.key, |ui| {
                term_row_fraction(ui, &row.key, true, row.fraction, row.alive)
            }).inner {
                *pick = Some(choice);
            }
        }
    }
    ui.ctx().data_mut(|d| d.insert_temp(key, state));
}

pub(super) fn forget_modal_layer() -> egui::LayerId {
    egui::LayerId::new(
        egui::Order::Foreground,
        egui::Id::unique("mobile-search-history-forget"),
    )
}

/// Draw outside Search's covered body: the modal must not hide its own renderer.
pub(super) fn forget_confirmation(app: &mut App, ctx: &egui::Context, eligible: bool) {
    let id = forget_modal_layer().id;
    let Some(mut pending) = ctx.data(|d| d.get_temp::<PendingForget>(id)) else { return; };
    if !pending.still_valid(eligible, &app.search_text, app.mobile_search_history.entries()) {
        ctx.data_mut(|d| d.remove::<PendingForget>(id));
        return;
    }
    let (down, released) = ctx.input(|i| (i.pointer.any_down(), i.pointer.any_released()));
    let ready = pending.ready(down, released);
    if !ready && !down {
        // Arm on the next frame, not the originating pointer-release frame.
        ctx.request_repaint();
    }
    ctx.data_mut(|d| d.insert_temp(id, pending.clone()));
    let ((delete, cancel), closed) = glass_dialog(app, ctx, id, 300.0, |app, ui| {
        ui.label(
            RichText::new(crate::tr!("mobile-search-history-delete"))
                .font(theme::bold(19.0))
                .color(ink()),
        );
        ui.add_space(10.0);
        ui.label(
            RichText::new(crate::tr!("mobile-search-history-delete-confirm", query = pending.term.as_str()))
                .font(theme::regular(14.0))
                .color(secondary()),
        );
        ui.add_space(10.0);
        let width = (ui.available_width() - ui.spacing().item_spacing.x) * 0.5;
        let color = accent(app);
        ui.add_enabled_ui(ready, |ui| ui.horizontal(|ui| {
            let cancel = resume_option(ui, crate::tr!("ui-cancel"), width, HIT, false, color);
            let delete = resume_option(ui, crate::tr!("ui-delete"), width, HIT, true, color);
            (delete, cancel)
        }).inner).inner
    });
    match forget_choice(ready, delete, cancel, closed) {
        Some(true) => {
            if app.mobile_search_history.forget(app.backend.data_dir(), &pending.term).is_err() {
                // Keep the confirmation and the row on a failed local save.
                app.toast(crate::tr!("mobile-search-history-save-failed"));
            } else {
                ctx.data_mut(|d| d.remove::<PendingForget>(id));
                ctx.request_repaint();
            }
        }
        Some(false) => {
            ctx.data_mut(|d| d.remove::<PendingForget>(id));
            ctx.request_repaint();
        }
        None => {}
    }
}

fn discover(app: &mut App, ui: &mut Ui, now: f64, pick: &mut Option<Pick>) {
    let rows = pages::Rows::new(app, now);
    let mut tracks = Vec::new();
    if let Some(home) = &app.home {
        for shelf in &home.shelves {
            if app.hidden_home.contains(&shelf.title) {
                continue;
            }
            if let ShelfKind::Songs {
                tracks: songs,
                episodes: false,
                ..
            } = &shelf.kind
            {
                for t in songs.iter().filter(|t| rows.shows(t)) {
                    if !tracks.iter().any(|other: &Track| other.id == t.id) {
                        tracks.push(t.clone());
                    }
                    if tracks.len() == 6 {
                        break;
                    }
                }
            }
            if tracks.len() == 6 {
                break;
            }
        }
    }
    heading(ui, crate::tr!("mobile-try-search"));
    for term in [
        crate::tr!("mobile-query-pop"),
        crate::tr!("mobile-query-acoustic"),
        crate::tr!("mobile-query-focus"),
        crate::tr!("mobile-query-live"),
    ] {
        if let Some(choice) = term_row(ui, term, false) {
            *pick = Some(choice);
        }
    }
    if !tracks.is_empty() {
        heading(ui, crate::tr!("mobile-for-you"));
        for t in &tracks {
            ui.push_id(&t.id, |ui| track_row(app, ui, &rows, t));
        }
    } else if app.home_loading {
        list_loading(ui, now, 4);
    }
}


#[cfg(test)]
mod history_touch_tests {
    use super::*;

    #[test]
    fn hold_takes_priority_and_scroll_is_not_a_search() {
        assert_eq!(recent_pick("synthetic", false, true), Some(Pick::Search("synthetic".into())));
        assert_eq!(recent_pick("synthetic", true, true), Some(Pick::Forget("synthetic".into())));
        assert_eq!(recent_pick("synthetic", true, false), Some(Pick::Forget("synthetic".into())));
        assert_eq!(recent_pick("synthetic", false, false), None);
    }

    #[test]
    fn confirmation_arms_only_after_release_and_preserves_exact_term() {
        let mut pending = PendingForget { term: "Nhạc mẫu".into(), wait_release: true };
        let terms = vec!["Khác".into(), "Nhạc mẫu".into()];
        assert!(pending.still_valid(true, "", &terms));
        assert!(!pending.still_valid(false, "", &terms));
        assert!(!pending.still_valid(true, "other", &terms));
        assert!(!pending.still_valid(true, "", &["NHẠC MẪU".into()]));
        assert!(!pending.ready(true, false));
        assert!(!pending.ready(false, true));
        assert!(pending.ready(false, false));
        assert_eq!(pending.term, "Nhạc mẫu");
        assert!(pending.ready(true, false)); // a later tap is now eligible
    }

    #[test]
    fn cancel_back_and_origin_release_never_delete() {
        assert_eq!(forget_choice(false, true, false, false), None);
        assert_eq!(forget_choice(false, false, false, true), None);
        assert_eq!(forget_choice(true, false, true, false), Some(false));
        assert_eq!(forget_choice(true, true, false, true), Some(false));
        assert_eq!(forget_choice(true, false, false, false), None);
        assert_eq!(forget_choice(true, true, false, false), Some(true));
    }
}
