//! Phone presentation of the shared app. Navigation and controls dispatch the same
//! actions as desktop; requests, responses, account state and playback stay in App.

use egui::{Align, Align2, Color32, Layout, Rect, Response, RichText, Sense, Ui, Vec2, pos2, vec2};

use super::{Action, App, LibTab, NpTab, Page, Repeat, pages, shell, widgets};
use super::widgets::NativeScrollAreaExt;
use crate::model::{Card, ShelfKind, Target, Track};
use crate::theme::{self, icon};

mod tab_nav;
pub(super) mod player_geometry;
mod search;
pub(super) mod list_motion;
mod dock_motion;
pub(super) mod network_banner;
pub(super) mod pull_refresh;
pub(super) mod track_visual;
mod detail_dialog_geometry;
mod resume_motion;
#[cfg(target_os = "ios")]
mod ios_back;
pub(super) mod playlists;
pub(in crate::ui) mod device_library;
mod recap;
pub(super) use tab_nav::TabMemory;
pub(super) use tab_nav::{forget_tabs, note_response};
use tab_nav::{select, navigation_id};

const PAD: f32 = 18.0;
const HIT: f32 = 48.0;
const TAB_SLIDE_SECS: f64 = 0.32;

// A snapshot contains paint shapes only, never widgets, actions or network state.
type PagePaint = std::sync::Arc<Vec<egui::epaint::ClippedShape>>;

#[derive(Clone)]
struct TabSlide {
    scope: egui::Id,
    tab: Tab,
    since: f64,
    direction: f32,
    outgoing: PagePaint,
    seen: PagePaint,
}

pub(super) fn tab_slide_active(ctx: &egui::Context) -> bool {
    ctx.data(|d| d.get_temp::<bool>(egui::Id::unique("mobile-tab-sliding")))
        .unwrap_or(false)
}

fn begin_tab_slide(ctx: &egui::Context, scope: egui::Id, tab: Tab, now: f64) -> (TabSlide, f32) {
    let id = egui::Id::unique("mobile-tab-slide");
    let mut motion = ctx.data(|d| d.get_temp::<TabSlide>(id))
        .filter(|m| m.scope == scope)
        .unwrap_or_else(|| TabSlide {
        scope,
        tab,
        since: f64::NEG_INFINITY,
        direction: 0.0,
        outgoing: PagePaint::default(),
        seen: PagePaint::default(),
    });
    if tab != motion.tab {
        motion.direction = if tab as u8 > motion.tab as u8 { 1.0 } else { -1.0 };
        motion.tab = tab;
        motion.since = now;
        motion.outgoing = motion.seen.clone();
    }
    let t = if theme::anim_off() || motion.outgoing.is_empty() {
        1.0
    } else {
        theme::ease_out(((now - motion.since) / theme::secs(TAB_SLIDE_SECS)) as f32)
    };
    ctx.data_mut(|d| d.insert_temp(egui::Id::unique("mobile-tab-sliding"), t < 1.0));
    if t < 1.0 {
        ctx.request_repaint();
    } else {
        motion.outgoing = PagePaint::default();
    }
    (motion, t)
}

fn has_gpu_callback(shape: &egui::Shape) -> bool {
    match shape {
        egui::Shape::Callback(_) => true,
        egui::Shape::Vec(shapes) => shapes.iter().any(has_gpu_callback),
        _ => false,
    }
}

fn paint_snapshot(ui: &Ui, shapes: &PagePaint, delta: f32, viewport: Rect) {
    let transform = egui::emath::TSTransform::from_translation(vec2(delta, 0.0));
    ui.ctx().graphics_mut(|g| {
        let list = g.entry(ui.layer_id());
        for shape in shapes.iter() {
            let mut shape = shape.clone();
            shape.transform(transform);
            shape.clip_rect = shape.clip_rect.intersect(viewport);
            if shape.clip_rect.is_positive() {
                let i = list.add(shape.clip_rect, egui::Shape::Noop);
                list.mutate_shape(i, |slot| *slot = shape);
            }
        }
    });
}

fn paint_previous_page(ui: &Ui, motion: &TabSlide, t: f32, viewport: Rect) {
    if t < 1.0 {
        paint_snapshot(ui, &motion.outgoing, -motion.direction * viewport.width() * t, viewport);
    }
}

fn visible_page_paint(ui: &Ui, first: usize, viewport: Rect) -> PagePaint {
    std::sync::Arc::new(ui.ctx().graphics(|g| {
        g.get(ui.layer_id()).into_iter().flat_map(|list| list.all_entries()).skip(first)
            .filter(|s| !matches!(s.shape, egui::Shape::Noop) && !has_gpu_callback(&s.shape))
            .filter_map(|s| {
                let clip_rect = s.clip_rect.intersect(viewport);
                if !clip_rect.is_positive()
                    || !(s.transform_after_tessellation * s.shape.visual_bounding_rect()).intersects(clip_rect)
                {
                    return None;
                }
                let mut copy = s.clone();
                copy.clip_rect = clip_rect;
                Some(copy)
            })
            .collect()
    }))
}

fn paint_index(ui: &Ui) -> usize {
    ui.ctx().graphics(|g| g.get(ui.layer_id()).map_or(0, |l| l.next_idx().0))
}

fn remember_tab_paint(ui: &Ui, mut motion: TabSlide, first: usize, viewport: Rect) {
    if theme::anim_off() {
        motion.seen = PagePaint::default();
        ui.ctx().data_mut(|d| d.insert_temp(egui::Id::unique("mobile-tab-slide"), motion));
        return;
    }
    motion.seen = visible_page_paint(ui, first, viewport);
    ui.ctx().data_mut(|d| d.insert_temp(egui::Id::unique("mobile-tab-slide"), motion));
}

/// Settings is a stack over the preserved browse route. Only the destination
/// is live; the departing body is a paint snapshot, not another layout pass.
#[derive(Clone, Copy, PartialEq, Eq)]
enum SettingsRoute {
    Browse,
    Root,
    Category(pages::SettingsTab),
}

#[derive(Clone)]
pub(super) struct SettingsMotion {
    scope: egui::Id,
    route: SettingsRoute,
    since: f64,
    direction: f32,
    t: f32,
    outgoing: PagePaint,
    seen: PagePaint,
}

fn settings_motion(app: &App, ctx: &egui::Context, now: f64) -> SettingsMotion {
    let scope = navigation_id(app);
    let route = if !app.settings_open || app.np_open || app.fullscreen {
        SettingsRoute::Browse
    } else if app.settings_page && app.settings_query.trim().is_empty() {
        SettingsRoute::Category(app.settings_tab)
    } else {
        SettingsRoute::Root
    };
    let id = scope.with("settings-route-motion");
    let mut motion = ctx.data(|d| d.get_temp::<SettingsMotion>(id)).unwrap_or_else(|| SettingsMotion {
        scope, route: SettingsRoute::Browse, since: f64::NEG_INFINITY, direction: 0.0, t: 1.0,
        outgoing: PagePaint::default(), seen: PagePaint::default(),
    });
    if route != motion.route {
        // Push from the right, pop from the left. Search edits stay on Root.
        motion.direction = if route == SettingsRoute::Browse
            || (route == SettingsRoute::Root && matches!(motion.route, SettingsRoute::Category(_))) {
            -1.0
        } else {
            1.0
        };
        motion.outgoing = if motion.route == SettingsRoute::Browse {
            ctx.data(|d| d.get_temp::<TabSlide>(egui::Id::unique("mobile-tab-slide")))
                .filter(|tab| tab.scope == scope).map_or_else(PagePaint::default, |tab| tab.seen)
        } else {
            motion.seen.clone()
        };
        motion.route = route;
        motion.since = now;
    }
    motion.t = if theme::anim_off() || app.np_open || app.fullscreen {
        1.0
    } else {
        theme::ease_out(((now - motion.since) / theme::secs(0.28)) as f32)
    };
    if motion.t < 1.0 {
        ctx.request_repaint();
    } else {
        motion.outgoing = PagePaint::default();
        if route == SettingsRoute::Browse { motion.seen = PagePaint::default(); }
    }
    ctx.data_mut(|d| d.insert_temp(id, motion.clone()));
    motion
}

impl SettingsMotion {
    fn exiting(&self) -> bool { self.route == SettingsRoute::Browse && self.t < 1.0 }

    /// The header and clip never move. The incoming body retains its stable
    /// route/scroll widget IDs and is the only body that can consume input.
    pub(super) fn body(&self, ui: &Ui, viewport: Rect) -> (Rect, usize) {
        if self.t < 1.0 {
            paint_snapshot(ui, &self.outgoing, -self.direction * viewport.width() * self.t, viewport);
        }
        (viewport.translate(vec2(self.direction * viewport.width() * (1.0 - self.t), 0.0)), paint_index(ui))
    }

    pub(super) fn remember(mut self, ui: &Ui, first: usize, viewport: Rect) {
        self.seen = if theme::anim_off() { PagePaint::default() } else { visible_page_paint(ui, first, viewport) };
        ui.ctx().data_mut(|d| d.insert_temp(self.scope.with("settings-route-motion"), self));
    }
}

#[derive(Clone, Copy, Default, PartialEq)]
enum Tab {
    #[default]
    Home,
    Explore,
    Search,
    Library,
}

#[derive(Clone, Default)]
struct State {
    tab: Tab,
    last_page: Option<Page>,
    search_landing: bool,
    search_from: Tab,
    tools: bool,
    last_surface: Option<(Tab, bool, bool)>,
    surface_since: f64,
}

pub(super) fn dock_height(app: &App) -> f32 {
    if app.np_open && app.current().is_some() {
        268.0
    } else if app.current().is_some() {
        148.0
    } else {
        76.0
    }
}

#[derive(Clone)]
struct DockPaint {
    shapes: PagePaint,
    origin: f32,
    presence: f32,
}

#[derive(Clone)]
struct DockPresentation {
    motion: dock_motion::Motion,
    viewport: Rect,
    seen_frame: u64,
    height: f32,
    snapshot: Option<DockPaint>,
}

fn dock_presentation_id() -> egui::Id { egui::Id::unique("mobile-dock-presence") }

/// Only the visible, collapsed dock owns this animation. A hidden screen or
/// changed safe area snaps; reopening during an exit retargets from this frame.
fn dock_presence(app: &App, ctx: &egui::Context, now: f64, visible: bool) -> f32 {
    let present = app.current().is_some();
    let viewport = ctx.content_rect();
    let frame = ctx.cumulative_frame_nr();
    let mut state = ctx.data(|d| d.get_temp::<DockPresentation>(dock_presentation_id()))
        .filter(|s| s.viewport == viewport && frame.saturating_sub(s.seen_frame) <= 1)
        .unwrap_or_else(|| DockPresentation {
            motion: dock_motion::Motion::settled(present, now),
            viewport, seen_frame: frame, height: dock_height(app), snapshot: None,
        });
    let enabled = visible && !theme::anim_off();
    if !enabled || (present && !state.motion.target()) {
        state.snapshot = None;
    }
    let presence = state.motion.step(present, now, enabled, theme::secs(0.24), theme::secs(0.20));
    state.seen_frame = frame;
    state.height = if app.np_open { dock_height(app) } else { dock_motion::height(presence) };
    if !present && presence <= 0.0 { state.snapshot = None; }
    if enabled && state.motion.running(now) {
        ctx.request_repaint_after(std::time::Duration::from_millis(16));
    }
    ctx.data_mut(|d| d.insert_temp(dock_presentation_id(), state));
    presence
}

/// Overlays use the same current inset as the visible glass and page list.
pub(super) fn visible_dock_height(app: &App, ctx: &egui::Context) -> f32 {
    ctx.data(|d| d.get_temp::<DockPresentation>(dock_presentation_id()))
        .filter(|s| s.viewport == ctx.content_rect() && s.seen_frame == ctx.cumulative_frame_nr())
        .map_or_else(|| dock_height(app), |s| s.height)
}

fn mini_exit_opacity(shape: &mut egui::Shape, opacity: f32) {
    match shape {
        egui::Shape::Text(t) => t.opacity_factor *= opacity,
        egui::Shape::Vec(shapes) => shapes.iter_mut().for_each(|shape| mini_exit_opacity(shape, opacity)),
        egui::Shape::Callback(_) => {},
        _ => egui::epaint::shape_transform::adjust_colors(shape, move |color| {
            if *color != Color32::PLACEHOLDER { *color = color.gamma_multiply(opacity); }
        }),
    }
}

/// An exiting mini row is paint only; no Track object, click target, audio
/// request or GPU callback remains alive after CloseMobilePlayback.
fn paint_mini_exit(ui: &Ui, rect: Rect, origin: f32, presence: f32) {
    let snapshot = ui.ctx().data(|d| d.get_temp::<DockPresentation>(dock_presentation_id()))
        .and_then(|s| s.snapshot);
    let Some(snapshot) = snapshot.filter(|s| s.presence > 0.0) else { return; };
    if !rect.is_positive() { return; }
    let transform = egui::emath::TSTransform::from_translation(vec2(0.0, origin - snapshot.origin));
    let opacity = (presence / snapshot.presence).clamp(0.0, 1.0);
    ui.ctx().graphics_mut(|g| {
        let list = g.entry(ui.layer_id());
        for source in snapshot.shapes.iter() {
            let mut shape = source.clone();
            shape.transform(transform);
            shape.clip_rect = shape.clip_rect.intersect(rect);
            if !shape.clip_rect.is_positive() { continue; }
            mini_exit_opacity(&mut shape.shape, opacity);
            let index = list.add(shape.clip_rect, egui::Shape::Noop);
            list.mutate_shape(index, |slot| *slot = shape);
        }
    });
}

/// A short landscape player cannot afford the portrait's 268pt bottom
/// transport. Both platforms use these same safe-area rectangles.
pub(super) fn landscape_player_regions(screen: Rect) -> Option<(Rect, Rect)> {
    let (left, right) = player_geometry::split(screen.width(), screen.height())?;
    let to_rect = |[x0, y0, x1, y1]: [f32; 4]| Rect::from_min_max(
        screen.min + vec2(x0, y0), screen.min + vec2(x1, y1));
    Some((to_rect(left), to_rect(right)))
}

fn ink() -> Color32 {
    theme::text()
}
fn secondary() -> Color32 {
    theme::text_dim()
}
fn surface() -> Color32 {
    theme::surface_fill()
}
pub(super) fn raised() -> Color32 {
    theme::glass(0.10)
}
fn accent(app: &App) -> Color32 {
    app.accent_color()
}

/// A narrow bevel catches light at the curved ends. The center is transparent
/// so the page's existing cover transition, flat color or file theme stays intact.
pub(super) fn glass_edge(ui: &Ui, rect: Rect, radius: f32) {
    if !crate::shader::glass_enabled() || !ui.is_rect_visible(rect) || !rect.is_positive() {
        return;
    }
    let r = radius.min(rect.width().min(rect.height()) * 0.5);
    let mut mesh = egui::Mesh::default();
    let corners = [
        rect.right_bottom() - vec2(r, r),
        rect.left_bottom() + vec2(r, -r),
        rect.left_top() + vec2(r, r),
        rect.right_top() + vec2(-r, r),
    ];
    for (i, center) in corners.into_iter().enumerate() {
        for step in 0..=12 {
            let angle = (i as f32 + step as f32 / 12.0) * std::f32::consts::FRAC_PI_2;
            let n = Vec2::angled(angle);
            let shine = (n.y * 0.91 + n.x * 0.42).abs().powi(3);
            let edge = center + n * r;
            mesh.colored_vertex(edge, theme::glass_panel(0.09 + shine * 0.4));
            mesh.colored_vertex(edge - n * 0.9, theme::glass_panel(shine * 0.10));
            mesh.colored_vertex(edge - n * 5.0, Color32::TRANSPARENT);
        }
    }
    let count = mesh.vertices.len() as u32;
    for a in (0..count).step_by(3) {
        let b = (a + 3) % count;
        for d in 0..2 {
            mesh.add_triangle(a + d, b + d, a + d + 1);
            mesh.add_triangle(b + d, b + d + 1, a + d + 1);
        }
    }
    ui.painter().add(egui::Shape::mesh(mesh));
}

/// Mark the dock in paint order so the mobile WGPU renderer can frost the
/// actual page below it, then draw the crisp dock controls afterwards.
fn dock_glass(app: &App, ui: &Ui, rect: Rect, radius: f32) {
    ui.painter().add(frost_panel(app, rect, radius));
    glass_edge(ui, rect, radius);
}

pub(super) fn frost_panel(app: &App, rect: Rect, radius: f32) -> egui::Shape {
    frost_panel_kind(app, rect, radius, false, rect, 1.0)
}

/// A readable frosted menu, in its own GPU slot so it never demotes the dock.
pub(super) fn frost_popup(app: &App, rect: Rect, radius: f32) -> egui::Shape {
    frost_popup_transformed(app, rect, egui::emath::TSTransform::IDENTITY, radius)
}

/// The callback rect follows the popup layer transform; its fallback mesh
/// and corner radius are already expressed in the resulting global geometry.
pub(super) fn frost_popup_transformed(
    app: &App, local_rect: Rect, transform: egui::emath::TSTransform, radius: f32,
) -> egui::Shape {
    frost_panel_kind(app, transform * local_rect, radius * transform.scaling.abs(), true, local_rect, 1.0)
}

fn frost_panel_kind(
    app: &App, rect: Rect, radius: f32, popup: bool, marker_rect: Rect, opacity: f32,
) -> egui::Shape {
    frost_panel_material(app,rect,radius,popup,marker_rect,opacity,None)
}

// Update prompt alone uses a lighter tint on the same actual backdrop slot.
fn frost_panel_material(
    app: &App, rect: Rect, radius: f32, popup: bool, marker_rect: Rect,
    opacity: f32, tint_override: Option<f32>,
) -> egui::Shape {
    let base = theme::over(surface(), theme::bg());
    let tone = theme::over(theme::with_alpha(accent(app), 0.18), base);
    let top = theme::over(Color32::from_white_alpha(if theme::light() { 22 } else { 38 }), tone);
    let bottom = theme::over(theme::shade(if theme::light() { 0.065 } else { 0.16 }), tone);
    // An opaque rounded mesh for unsupported render targets. It is substituted
    // by the renderer instead of the blur marker, never painted over the scene.
    let inner = rect;
    if !inner.is_positive() {
        return egui::Shape::Noop;
    }
    let r = radius.max(0.0).min(inner.width().min(inner.height()) * 0.5);
    let color = |p: egui::Pos2| {
        let x = (p.x - inner.left()) / inner.width();
        let y = (p.y - inner.top()) / inner.height();
        theme::lerp_color(top, bottom, 0.23 * x + 0.77 * y).gamma_multiply(opacity)
    };
    let mut mesh = egui::Mesh::default();
    mesh.colored_vertex(inner.center(), color(inner.center()));
    let corners = [
        inner.right_bottom() - vec2(r, r),
        inner.left_bottom() + vec2(r, -r),
        inner.left_top() + vec2(r, r),
        inner.right_top() + vec2(-r, r),
    ];
    for (i, center) in corners.into_iter().enumerate() {
        for step in 0..=12 {
            let angle = (i as f32 + step as f32 / 12.0) * std::f32::consts::FRAC_PI_2;
            let p = center + Vec2::angled(angle) * r;
            mesh.colored_vertex(p, color(p));
        }
    }
    let n = mesh.vertices.len() as u32;
    for i in 1..n {
        mesh.add_triangle(0, i, if i + 1 == n { 1 } else { i + 1 });
    }
    let tint = [
        tone.r() as f32 / 255.0,
        tone.g() as f32 / 255.0,
        tone.b() as f32 / 255.0,
        tint_override.unwrap_or(if popup {
            if theme::light() { 0.75 } else { 0.69 }
        } else if theme::light() { 0.64 } else { 0.52 }),
    ];
    eframe::egui_wgpu::BackdropFrost { radius:r, tint, fallback:mesh, opacity, vertical_fade: None, popup }.callback(marker_rect).into()
}

/// Visual-only press motion. The response/hit rect and click semantics never
/// move, and idle controls don't request frames. A very short tap still gets a
/// small release pulse; dragging/cancelling a touch does not activate anything.
#[derive(Clone, Copy)]
struct PressMotion {
    from: f32,
    to: f32,
    since: f64,
}

pub(super) fn press_in(ui: &Ui, response: &Response) -> f32 {
    press_in_allowed(ui, response, true)
}

/// Circular artwork filters square corners while reusing the same press spring.
pub(super) fn press_in_allowed(ui: &Ui, response: &Response, allowed: bool) -> f32 {
    if theme::anim_off() {
        return 0.0;
    }
    let ctx = ui.ctx();
    let id = response.id.with("phone-press-in");
    let held = allowed && response.is_pointer_button_down_on() && ctx.input(|i| {
        i.pointer.primary_down() && i.pointer.latest_pos().is_some()
            && !i.pointer.is_decidedly_dragging()
            && !i.events.iter().any(|event| matches!(event,
                egui::Event::Touch { phase: egui::TouchPhase::Cancel, .. }))
    });
    let target = if held { 1.0 } else { 0.0 };
    let now = ui.input(|i| i.time);
    let previous = ctx.data(|d| d.get_temp::<PressMotion>(id));
    let clicked = allowed && response.clicked();
    if previous.is_none() && !held && !clicked {
        return 0.0;
    }
    let mut motion = previous.unwrap_or(PressMotion {
        from: 0.0, to: 0.0, since: now,
    });
    let duration = |m: PressMotion| theme::secs(if m.to > m.from { 0.07 } else { 0.16 });
    let sample = |m: PressMotion| {
        let t = ((now - m.since) / duration(m).max(0.001)).clamp(0.0, 1.0) as f32;
        let ease = if m.to > m.from {
            theme::ease_out(t)
        } else {
            let p = t - 1.0;
            // A restrained spring return, only a fraction of a point overshoot.
            1.0 + 1.25 * p.powi(3) + 0.25 * p.powi(2)
        };
        (egui::lerp(m.from..=m.to, ease), t)
    };
    let (mut value, mut progress) = sample(motion);
    if clicked && !held && motion.to == 0.0 && value < 0.45 {
        motion = PressMotion { from: 0.65, to: 0.0, since: now };
        value = 0.65;
        progress = 0.0;
    } else if target != motion.to {
        motion = PressMotion { from: value, to: target, since: now };
        progress = 0.0;
    }
    if motion.to == 0.0 && progress >= 1.0 {
        ctx.data_mut(|d| d.remove::<PressMotion>(id));
        return 0.0;
    }
    ctx.data_mut(|d| d.insert_temp(id, motion));
    if progress < 1.0 {
        super::pace::mobile_transition_frame(ctx);
    }
    value.clamp(-0.1, 1.0)
}

pub(super) fn pressed_rect(rect: Rect, t: f32) -> Rect {
    Rect::from_center_size(rect.center() + vec2(0.0, t), rect.size() * (1.0 - 0.04 * t))
}

/// The two arcs share a phase but start opposite and travel in opposite directions.
fn loading_arc_angles(phase: f32) -> (f32, f32) {
    let angle = std::f32::consts::TAU * phase;
    (
        angle - std::f32::consts::FRAC_PI_2,
        std::f32::consts::FRAC_PI_2 - angle,
    )
}

fn play_button(app: &mut App, ui: &mut Ui, size: f32) {
    let (rect, response) = ui.allocate_exact_size(Vec2::splat(size), Sense::click());
    let loading = app.buffering
        && app.current().is_some()
        && !app.audio.status.started(app.generation);
    let playing = app.playing() && app.resume_at.is_none();
    let label = if loading && !app.jam.guest() {
        crate::tr!("mobile-cancel-loading")
    } else if playing || loading {
        crate::tr!("mobile-pause-action")
    } else {
        crate::tr!("ui-play")
    };
    let t = press_in(ui, &response);
    let rect = pressed_rect(rect, t);
    // Keep the hit target stable and reserve the outer band even when idle.
    let radius = rect.width() * 0.5 - 6.0;
    if response.is_pointer_button_down_on() || response.has_focus() {
        ui.painter().circle_filled(rect.center(), radius, raised());
    }
    ui.painter().circle_stroke(
        rect.center(),
        radius,
        egui::Stroke::new(1.5, if loading { theme::with_alpha(ink(), 0.64) } else { ink() }),
    );
    if loading {
        // No timer pretending to load: this only exists while playback is preparing.
        let phase = if theme::anim_off() {
            0.0
        } else {
            ui.ctx().request_repaint();
            (ui.input(|i| i.time) / theme::secs(0.9)).fract() as f32
        };
        // The real preparation ring follows the outer circumference, never the glyph.
        let r = radius + 4.75;
        let (angle, counter_angle) = loading_arc_angles(phase);
        let arc = (0..=24)
            .map(|i| {
                let a = angle + (i as f32 / 24.0) * std::f32::consts::TAU * 0.72;
                rect.center() + vec2(a.cos(), a.sin()) * r
            })
            .collect();
        ui.painter().add(egui::Shape::line(arc, egui::Stroke::new(2.5, accent(app))));
        // Reuse the inner outline so the reverse arc never crowds the glyph or
        // increases the button's outer footprint. The two tracks cannot intersect.
        let counter_arc = (0..=24)
            .map(|i| {
                let a = counter_angle - (i as f32 / 24.0) * std::f32::consts::TAU * 0.48;
                rect.center() + vec2(a.cos(), a.sin()) * radius
            })
            .collect();
        ui.painter().add(egui::Shape::line(counter_arc, egui::Stroke::new(2.0, Color32::WHITE)));
    }
    let pause = loading || playing;
    let mix = if theme::anim_off() {
        u8::from(pause) as f32
    } else {
        theme::anim_bool_soft(ui.ctx(), response.id.with("transport-glyph"), pause, 0.42)
    };
    if (0.001..0.999).contains(&mix) {
        super::pace::mobile_transition_frame(ui.ctx());
    }
    for (glyph_pause, opacity) in [(false, 1.0 - mix), (true, mix)] {
        if opacity > 0.001 {
            widgets::play_pause_glyph(
                ui, rect.center(), radius * 0.44, theme::with_alpha(ink(), opacity), glyph_pause,
            );
        }
    }
    if widgets::named(response, label).clicked()
        && !super::nowplaying::horizontal_swipe_claimed(ui.ctx())
    {
        app.user_toggle();
    }
}

pub(super) fn button(ui: &mut Ui, glyph: char, label: &str, selected: bool) -> Response {
    button_width(ui, glyph, label, selected, HIT)
}

/// Theme-relative header frost used by Home and the dedicated settings route.
pub(super) fn header_frost(app: &App, ui: &Ui, band: Rect, alpha: f32, status: Option<(f32,f32)>) {
    // One combined chrome marker, never a second dock or popup marker.
    // The status pill sits on the same genuine frosted backdrop.
    let (band, alpha) = status.map_or((band,alpha), |(top,amount)|
        (band.with_min_y(top), alpha.max(0.82 * amount)));
    if alpha <= 0.0 {
        return;
    }
    // The GPU marker samples the actual artwork and scrolled rows, rather
    // than painting the preset's darker base color over the wallpaper.
    // Keep a soft cover-tinted ramp for disabled/unsupported glass.
    let color = shell::flat_bar_color(app).unwrap_or_else(|| {
        theme::lerp_color(shell::base_color(app), accent(app), if theme::light() { 0.12 } else { 0.40 })
    });
    let mut fallback = egui::Mesh::default();
    const ROWS: usize = 12;
    for i in 0..=ROWS {
        let t = i as f32 / ROWS as f32;
        let f = ((t - 0.32) / 0.68).clamp(0.0, 1.0);
        let c = theme::with_alpha(color, 0.72 * alpha * (1.0 - f * f * (3.0 - 2.0 * f)));
        let y = band.top() + band.height() * t;
        fallback.colored_vertex(pos2(band.left(), y), c);
        fallback.colored_vertex(pos2(band.right(), y), c);
        if i > 0 {
            let at = (i * 2) as u32;
            fallback.add_triangle(at - 2, at - 1, at);
            fallback.add_triangle(at - 1, at + 1, at);
        }
    }
    if app.glass_on {
        ui.painter().add(eframe::egui_wgpu::BackdropFrost {
            radius: 0.0,
            // With no safe-area pixels above the header (edge-to-edge
            // Android), use the live theme tone rather than a stock gray.
            tint: [color.r() as f32 / 255.0, color.g() as f32 / 255.0, color.b() as f32 / 255.0, 0.0],
            fallback,
            opacity: 1.0,
            vertical_fade: Some(alpha),
            popup: false,
        }.callback(band));
    } else {
        ui.painter().add(egui::Shape::mesh(fallback));
    }
}

pub(super) fn back_button(ui: &mut Ui) -> Response {
    let (rect, response) = ui.allocate_exact_size(Vec2::splat(HIT), Sense::click());
    let response = widgets::named(response, crate::tr!("mobile-back"));
    let rect = pressed_rect(rect.shrink(2.0), press_in(ui, &response));
    let radius = rect.width() * 0.5;
    ui.painter().circle_filled(rect.center(), radius, theme::glass(
        if response.is_pointer_button_down_on() { 0.22 } else { 0.10 },
    ));
    glass_edge(ui, rect, radius);
    widgets::icon_at(ui, rect.center(), icon::CHEVRON_LEFT, 23.0, ink());
    response
}

fn button_width(ui: &mut Ui, glyph: char, label: &str, selected: bool, width: f32) -> Response {
    let (rect, response) = ui.allocate_exact_size(vec2(width, HIT), Sense::click());
    let response = widgets::named(response, label);
    let t = press_in(ui, &response);
    let rect = pressed_rect(rect, t);
    if selected || response.is_pointer_button_down_on() || response.has_focus() {
        ui.painter()
            .rect_filled(rect.shrink(3.0), 14.0, theme::glass(0.10));
    }
    widgets::icon_at(
        ui,
        rect.center(),
        glyph,
        23.0 * (1.0 - 0.04 * t),
        if selected {
            ui.ctx()
                .data(|d| d.get_temp::<Color32>(egui::Id::unique("accent")))
                .unwrap_or(theme::RED)
        } else {
            ink()
        },
    );
    response
}

/// A five-bar signature drawn in the current song color.
fn waveform(ui: &Ui, center: egui::Pos2, color: Color32) {
    waveform_at(ui, center, color, 1.0);
}

fn waveform_at(ui: &Ui, center: egui::Pos2, color: Color32, scale: f32) {
    for (i, height) in [8.0, 17.0, 25.0, 13.0, 7.0].into_iter().enumerate() {
        let bar = Rect::from_center_size(
            center + vec2((i as f32 - 2.0) * 5.0 * scale, 0.0),
            vec2(3.2, height) * scale,
        );
        ui.painter().rect_filled(bar, 2.0 * scale, color);
    }
}

// Keep a single moving lens alive if the user changes direction mid-slide.
fn lens_slot(ui: &Ui, id: &'static str, target: f32) -> f32 {
    let now = ui.input(|i| i.time);
    let duration = theme::secs(TAB_SLIDE_SECS);
    let x = ui.ctx().data_mut(|data| {
        let motion =
            data.get_temp_mut_or_insert_with(egui::Id::unique(id), || (target, target, now));
        if theme::anim_off() || duration <= f64::EPSILON {
            *motion = (target, target, now);
            return target;
        }
        let (from, to, since) = *motion;
        let t = theme::ease_out(((now - since) / duration) as f32);
        let x = if t >= 1.0 {
            to
        } else {
            egui::lerp(from..=to, t)
        };
        if target != to {
            *motion = (x, target, now);
        }
        x
    });
    if x != target {
        ui.ctx().request_repaint();
    }
    x
}

pub(super) fn destination(
    ui: &mut Ui,
    label: &str,
    accent: Color32,
    glyph: impl FnOnce(&Ui, egui::Pos2, Color32),
) -> Response {
    let (rect, response) = ui.allocate_exact_size(vec2(ui.available_width(), 56.0), Sense::click());
    let response = widgets::named(response, label);
    let t = press_in(ui, &response);
    // Whole rows only translate, so their leading text alignment stays fixed.
    let rect = rect.translate(vec2(0.0, t));
    let center = rect.left_center() + vec2(25.0, 0.0);
    if response.is_pointer_button_down_on() || response.has_focus() {
        ui.painter().rect_filled(rect, 18.0, raised());
    }
    ui.painter()
        .circle_filled(center, 18.0 * (1.0 - 0.04 * t), theme::with_alpha(accent, 0.15));
    glyph(ui, center, theme::lerp_color(ink(), accent, 0.56));
    let text = widgets::galley(
        ui,
        label,
        theme::semibold(16.0),
        ink(),
        (rect.width() - 94.0).max(1.0),
    );
    ui.painter().galley(
        pos2(rect.left() + 56.0, center.y - text.size().y * 0.5),
        text,
        ink(),
    );
    widgets::icon_at(
        ui,
        rect.right_center() - vec2(18.0, 0.0),
        icon::CHEVRON_RIGHT,
        17.0,
        secondary(),
    );
    response
}

/// Center states in the space actually visible between page chrome and dock.
pub(super) fn empty_state(ui: &mut Ui, reserve: f32, glyph: char, text: &str) {
    let room = ui.clip_rect().bottom() - reserve - ui.cursor().top();
    ui.add_space(((room - 114.0) * 0.5).max(20.0));
    let color = ui.ctx().data(|d| d.get_temp::<Color32>(egui::Id::unique("accent"))).unwrap_or(theme::RED);
    ui.vertical_centered(|ui| {
        let (rect, _) = ui.allocate_exact_size(Vec2::splat(68.0), Sense::hover());
        ui.painter().circle_filled(rect.center(), 34.0, theme::with_alpha(color, 0.13));
        ui.painter().circle_stroke(rect.center(), 33.5, egui::Stroke::new(1.0, theme::with_alpha(color, 0.22)));
        widgets::icon_at(ui, rect.center(), glyph, 32.0, theme::lerp_color(ink(), color, 0.45));
        ui.add_space(12.0);
        ui.label(RichText::new(text).font(theme::semibold(16.0)).color(secondary()));
    });
}

/// Keep visible rows while a later page loads. Only the missing rows shimmer.
pub(super) fn list_loading(ui: &mut Ui, now: f64, count: usize) {
    let look = &crate::preset::active().app.row_look;
    let queue = ui.data(|d| d.get_temp::<bool>(egui::Id::unique("in-queue"))).unwrap_or(false);
    let queue_pad = crate::preset::active().app.queue_look.pad;
    let pad = if queue { queue_pad.unwrap_or(look.pad) } else { look.pad };
    let height = widgets::row_height(ui).max(48.0);
    let thumb = look.thumb_px.min(look.height).max(1.0);
    let thumb_radius = if queue { crate::preset::active().app.queue_look.thumb_radius }
        else { None }.or(look.thumb_radius).unwrap_or_else(theme::thumb_radius);
    let title_x = thumb + 14.0;
    let room = (ui.clip_rect().bottom() - ui.cursor().top()).max(0.0);
    let count = count.min((room / height).ceil() as usize);
    let (rect, status) = ui.allocate_exact_size(vec2(ui.available_width(), height * count as f32), Sense::hover());
    status.widget_info(|| egui::WidgetInfo::labeled(egui::Role::Label, true, crate::tr!("ui-loading")));
    let painter = ui.painter_at(rect);
    for i in 0..count {
        let center = rect.left_top() + vec2(pad, i as f32 * height + look.height * 0.5);
        let base = (rect.width() - 2.0 * pad - title_x - HIT - 52.0).max(1.0);
        let width = base * [0.78, 0.56, 0.68, 0.84, 0.62][i % 5];
        let opacity = if theme::anim_off() { 0.12 } else {
            0.12 + 0.035 * (now as f32 * 4.0 - i as f32 * 0.55).sin()
        };
        for (x, y, w, h, radius, alpha) in [
            (0.0, -thumb / 2.0, thumb, thumb, thumb_radius, opacity),
            (title_x, -14.0, width, 11.0, 5.0, opacity),
            (title_x, 6.0, width * 0.62, 8.0, 4.0, opacity * 0.65),
        ] {
            painter.rect_filled(Rect::from_min_size(center + vec2(x, y), vec2(w, h)), radius, theme::with_alpha(ink(), alpha));
        }
    }
    if count > 0 && !theme::anim_off() {
        ui.ctx().request_repaint_after(std::time::Duration::from_millis(50));
    }
}

fn title(ui: &mut Ui, text: &str) {
    ui.label(RichText::new(text).font(theme::bold(29.0)).color(ink()));
    ui.add_space(14.0);
}

fn heading(ui: &mut Ui, text: &str) {
    ui.add_space(20.0);
    ui.label(RichText::new(text).font(theme::bold(22.0)).color(ink()));
    ui.add_space(10.0);
}

pub(super) fn avatar(ui: &Ui, rect: Rect, profile: &crate::native_google::Profile, color: Color32) {
    let radius = rect.width() * 0.5;
    let painter = ui.painter_at(rect);
    painter.circle_filled(rect.center(), radius, color);
    let initial = profile.display_name().trim().chars().next().unwrap_or('?');
    painter.text(rect.center(), Align2::CENTER_CENTER, initial, theme::bold(radius), theme::on_fill(color));
    if let Some(photo) = &profile.photo {
        widgets::paint_remote(ui, photo, rect, radius, Rect::from_min_max(pos2(0., 0.), pos2(1., 1.)), Color32::WHITE);
    }
    painter.circle_stroke(rect.center(), radius - 0.5, egui::Stroke::new(1.0, theme::glass_panel(0.28)));
}

fn account_button(app: &App, ui: &mut Ui) -> Response {
    let Some(profile) = crate::native_google::profile() else {
        return button(ui, icon::CIRCLE_USER, crate::tr!("settings-account"), false);
    };
    let (rect, response) = ui.allocate_exact_size(Vec2::splat(HIT), Sense::click());
    let photo = pressed_rect(rect.shrink(7.0), press_in(ui, &response));
    avatar(ui, photo, &profile, accent(app));
    widgets::named(response, profile.display_name())
}

pub(super) fn account(app: &mut App) {
    app.settings_tab = pages::SettingsTab::Account;
    app.go(Page::Settings);
    app.settings_page = true;
}

fn back(app: &mut App, ctx: &egui::Context, state: &mut State) {
    if device_library::editor_open(app) {
        device_library::close_editor(app);
        ctx.request_repaint();
        return;
    }
    if playlists::editor_open() {
        playlists::close_editor();
        ctx.request_repaint();
        return;
    }
    if app.fullscreen || app.np_open || app.settings_open {
        app.nav_back(ctx);
    } else if app.queue_open {
        app.queue_open = false;
    } else if state.tools {
        state.tools = false;
    } else if device_library::detail_open(app) {
        device_library::close_detail(app);
    } else if !device_library::device_context(app) && playlists::detail_open(app) {
        crate::native_google::select_playlist(None, ctx);
    } else if app.search_all_shown().is_some() || !app.back.is_empty() {
        app.nav_back(ctx);
    } else if state.tab != Tab::Home {
        let target = if state.tab == Tab::Search { state.search_from } else { Tab::Home };
        select(app, state, target);
    }
}

impl App {
    /// Native Vyn routes only navigate; never enqueue OpenLink or start a track.
    pub(crate) fn open_mobile_route(&mut self, ctx: &egui::Context, route: crate::native_links::Route) {
        use crate::native_links::Route;
        let (tab, page) = match route {
            Route::Home => (Tab::Home, Page::Home),
            Route::Explore => (Tab::Explore, Page::Explore),
            Route::Search => (Tab::Search, Page::Search(String::new())),
            Route::Library => (Tab::Library, Page::Library(LibTab::Playlists)),
            Route::Downloads => (Tab::Library, Page::Library(LibTab::Downloads)),
        };
        self.resume_on_open_pending = false;
        let id = navigation_id(self);
        let mut state = ctx.data_mut(|d| d.get_temp::<State>(id).unwrap_or_default());
        if state.last_page.is_none() {
            state.tab = match self.page {
                Page::Explore | Page::NewReleases | Page::Mood(_) => Tab::Explore,
                Page::Search(_) => Tab::Search,
                Page::Library(_) => Tab::Library,
                _ => Tab::Home,
            };
            state.last_page = Some(self.page.clone());
            state.search_landing = matches!(&self.page, Page::Search(q) if q.is_empty());
        }
        if self.fullscreen {
            self.set_fullscreen(ctx, false);
        }
        select(self, &mut state, tab);
        if self.page != page {
            self.go(page);
        }
        state.last_page = Some(self.page.clone());
        state.search_landing = matches!(&self.page, Page::Search(q) if q.is_empty());
        self.search_refocus = false;
        ctx.memory_mut(|m| m.surrender_focus(egui::Id::unique("mobile-search-input")));
        ctx.data_mut(|d| d.insert_temp(id, state));
        ctx.request_repaint();
    }
}

#[cfg(target_os = "android")]
impl App {
    fn back_dismisses_overlay(&self, ctx: &egui::Context) -> bool {
        device_library::editor_open(self)
            || playlists::editor_open()
            || self.dialog.is_some()
            || !self.download_confirmations.is_empty()
            || self.backup_prompt == super::BackupPrompt::Open
            || self.palette.is_open()
            || egui::Popup::is_any_open(ctx)
            || ctx.memory(|m| m.top_modal_layer()).is_some()
    }

    pub(crate) fn handles_system_back(&self, ctx: &egui::Context) -> bool {
        self.fullscreen
            || self.np_open
            || self.settings_open
            || self.queue_open
            || !self.back.is_empty()
            || self.search_all_shown().is_some()
            || self.back_dismisses_overlay(ctx)
            || ctx.data_mut(|d| {
                d.get_temp::<State>(navigation_id(self))
                    .is_some_and(|s| s.tools || s.tab != Tab::Home)
            })
    }

    pub(crate) fn route_system_back(&mut self, ctx: &egui::Context, raw: &mut egui::RawInput) {
        // API 33+ calls the Activity callback; earlier NativeActivity versions deliver a key.
        let mut requested = crate::android_back::take();
        raw.events.retain(|event| {
            if let egui::Event::Key { key: egui::Key::BrowserBack, pressed, repeat, .. } = event {
                requested |= *pressed && !*repeat;
                false
            } else {
                true
            }
        });
        if !requested {
            return;
        }
        if self.back_dismisses_overlay(ctx) {
            // The dialog/menu owns dismissal and any associated cancellation bookkeeping.
            for pressed in [true, false] {
                raw.events.push(egui::Event::Key {
                    key: egui::Key::Escape, physical_key: None, pressed, repeat: false,
                    modifiers: egui::Modifiers::NONE,
                });
            }
        } else if self.handles_system_back(ctx) {
            let id = navigation_id(self);
            let mut state = ctx.data_mut(|d| d.get_temp::<State>(id).unwrap_or_default());
            back(self, ctx, &mut state);
            ctx.data_mut(|d| d.insert_temp(id, state));
        } else {
            crate::android_back::background();
        }
    }
}

pub(super) fn player_dock_layer() -> egui::LayerId {
    egui::LayerId::new(egui::Order::Middle, egui::Id::unique("mobile-player-dock"))
}

// A pull/recovery may only refresh visible metadata, never playback or account consent.
pub(super) fn refresh_eligible(app: &App) -> bool {
    if !app.mobile_network.available() || app.mobile_network.offline()
        || app.mobile_refresh.is_some() || app.loading || app.np_open
        || app.fullscreen || app.settings_open || app.queue_open || app.dialog.is_some()
        || !app.download_confirmations.is_empty() || app.palette.is_open()
        || search_editing(app) || app.selection.on(&app.page)
        || app.page_list().is_some_and(|id| app.lists.loading(id))
    { return false; }
    match &app.page {
        Page::Home => !app.home_loading,
        Page::Explore | Page::NewReleases | Page::Mood(_) | Page::Artist(_)
        | Page::Album(_) | Page::Playlist(_) => true,
        Page::Search(q) => !q.is_empty() && app.search_all_shown().is_none(),
        Page::ListenAgain(_) => app.logged_in,
        Page::Library(LibTab::Playlists) => crate::native_google::available() && crate::native_google::profile().is_some()
            && !crate::native_google::busy() && !crate::native_google::library().loading
            && crate::native_google::library().error != Some(crate::google_playlists::Error::Access),
        Page::Library(LibTab::Songs) => crate::native_google::available() && crate::native_google::profile().is_some()
            && !crate::native_google::busy()
            && crate::native_google::rating_error() != Some(crate::google_playlists::Error::Access),
        _ => false,
    }
}

pub(super) fn request_metadata_refresh(app: &mut App, ctx: &egui::Context, reconnect: bool) -> bool {
    use crate::backend::Req;
    if !refresh_eligible(app) { return false; }
    let page = app.page.clone();
    if reconnect {
        let failed = match &page {
            Page::Home => app.mobile_home_failed
                && app.home.as_ref().is_none_or(|h| h.shelves.is_empty()),
            Page::Library(LibTab::Playlists) => {
                let l = crate::native_google::library();
                l.error == Some(crate::google_playlists::Error::Failed)
                    && (if l.selected.is_some() { l.tracks.is_none() } else { l.lists.is_none() })
            }
            Page::Library(LibTab::Songs) => crate::native_google::rating_error() == Some(crate::google_playlists::Error::Failed)
                && crate::native_google::rated_music().is_none(),
            _ => network_banner::retry_failed_catalog(false, app.load_failed, app.offline, true),
        };
        if !failed { return false; }
    }
    // Direct existing read route: unlike page_loaded this preserves input,
    // selection, scroll, history, and the currently selected Home mood.
    let req = match &page {
        Page::Home => { retry_home_filter(app); None }
        Page::Explore | Page::NewReleases => Some(Req::Explore(app.preferred_artist_ids(), app.charts_country.clone())),
        Page::Mood(p) => Some(Req::Mood(p.clone())),
        Page::Artist(id) => Some(Req::Artist(id.clone())),
        Page::Search(q) => Some(match app.scope_for(q) {
            crate::ytm::Scope::Everywhere => app.search_req(q),
            scope => Req::SearchIn { query: q.clone(), scope },
        }),
        Page::ListenAgain(params) => Some(app.listen_again_req(params.clone())),
        Page::Album(id) | Page::Playlist(id) => {
            let Some(start) = app.lists.load(id, matches!(page, Page::Album(_)), false) else { return false; };
            // The same read request, tagged only so its own error is inline
            // instead of being confused with an unrelated user action.
            Some(if start.album {
                Req::Album { id:start.id, load:start.load }
            } else {
                Req::Playlist { id:start.id, load:start.load, stream:start.stream }
            })
        }
        Page::Library(LibTab::Playlists) => {
            crate::native_google::start(crate::native_google::Operation::Refresh, ctx);
            None
        }
        Page::Library(LibTab::Songs) => {
            // The ordinary visible-Liked poll performs the authorized read
            // next frame; do not dispatch its queue directly from refresh.
            crate::native_google::retry_ratings();
            None
        }
        _ => return false,
    };
    app.load_failed = false;
    app.offline = false;
    app.online_check = None;
    // The existing page error path needs its waiting bit for missing data;
    // cached pages keep displaying their content during this metadata read.
    if !matches!(page, Page::Library(_)) && !tab_nav::cached(app) {
        app.loading = true;
    }
    if let Some(req) = req {
        app.page_load = app.next_load();
        app.backend.request_load(req, app.page_load);
    }
    let tagged = match &page {
        Page::Home => Some(app.home_load),
        Page::Library(_) => None,
        _ => Some(app.page_load),
    };
    app.mobile_refresh_error = None;
    app.mobile_refresh = Some((page, ctx.input(|i| i.time), tagged));
    ctx.request_repaint();
    true
}

// Completion follows the actual response, not a fabricated loading timer.
pub(in crate::ui) fn refresh_response(app: &mut App, reply: &crate::backend::Resp, now: f64) -> bool {
    use crate::backend::Resp;
    // A left page's explicitly requested refresh must not toast over the
    // new page. Keep just its one retired read token, never an unscoped error.
    if let Resp::LoadFailed { load, .. } = reply
        && app.mobile_network.take_retired_failure(*load) { return true; }
    let Some((page, _, tagged)) = app.mobile_refresh.as_ref() else { return false; };
    // Home carries a nested tagged error: let the recursive handler below
    // classify it, rather than discarding the matching refresh too early.
    let failed = match reply {
        Resp::LoadFailed { load, .. } => network_banner::same_refresh_load(*tagged,*load),
        _ => false,
    };
    if failed {
        if *page == app.page { app.mobile_refresh_error = Some((page.clone(), now)); }
        app.mobile_refresh = None;
        return true;
    }
    let done = match (page, reply) {
        (Page::Home, Resp::MobileHomeLoad { load, first_page: true, reply }) =>
            *load == app.home_load && !matches!(**reply, Resp::LoadFailed { .. }),
        (Page::Explore | Page::NewReleases, Resp::Explore(e)) => e.chart_country == app.charts_country && e.locale == app.locale,
        (Page::Mood(p), Resp::Mood(m)) => p == &m.params,
        (Page::Artist(id), Resp::Artist(a)) => id == &a.id,
        (Page::Search(q), Resp::Search(r) | Resp::SearchIn(r)) => q == &r.query && app.scope_for(q) == r.scope,
        (Page::ListenAgain(p), Resp::ListenAgain { params, asked, .. }) => p == params && *asked == app.listen_again_asked,
        _ => false,
    };
    if done { app.mobile_refresh = None; }
    false
}

fn refresh_pending(app: &mut App, now: f64) -> bool {
    let Some((page, started, tagged)) = app.mobile_refresh.as_ref() else { return false; };
    let abandoned = page != &app.page || now - *started >= 30.0;
    let pending = !abandoned && match page {
        Page::Home => app.home_loading,
        Page::Album(id) | Page::Playlist(id) => app.lists.loading(id),
        Page::Library(LibTab::Playlists) => crate::native_google::library().loading,
        // The normal visible-Liked poll has not yet started the requested
        // read in this frame. Keep the intent, but don't show a fake spinner.
        Page::Library(LibTab::Songs) if crate::native_google::rating_read_needed() => return false,
        Page::Library(LibTab::Songs) => crate::native_google::busy(),
        _ => true,
    };
    if !pending {
        if abandoned { app.mobile_network.retire_refresh_load(*tagged); }
        app.mobile_refresh = None;
    }
    pending
}

type StatusPaint = (network_banner::Phase, f32, bool, bool);
fn network_chrome(app: &mut App, ui: &Ui, safe: Rect, now: f64, covered: bool, refresh: bool) -> (Rect, Option<StatusPaint>) {
    use network_banner::Phase;
    let pending = refresh_pending(app, now);
    if covered {
        pull_refresh::cancel(ui.ctx());
        return (safe, None);
    }
    let (phase, fraction, next) = app.mobile_network.sample(now, theme::anim_off());
    if let Some(wait) = next {
        if wait <= 0.0 { super::pace::mobile_transition_frame(ui.ctx()); }
        else { ui.ctx().request_repaint_after(std::time::Duration::from_secs_f64(wait)); }
    }
    // Only a real outstanding refresh shows a spinner. The pull progress is
    // a preview, with the same single slot as the network status.
    let pull = if refresh && refresh_eligible(app) { pull_refresh::amount(ui.ctx()) }
        else { pull_refresh::cancel(ui.ctx()); 0.0 };
    let failure_left = app.mobile_refresh_error.as_ref()
        .filter(|(page,_)| page == &app.page)
        .map_or(0.0, |(_,at)| network_banner::refresh_failure_left(*at,now));
    let failed = refresh && failure_left > 0.0;
    if failed { ui.ctx().request_repaint_after(std::time::Duration::from_secs_f64(failure_left)); }
    else if failure_left <= 0.0 { app.mobile_refresh_error = None; }
    let target = if refresh && (pending || failed) { 1.0 } else { 0.0 };
    let refresh_t = if theme::anim_off() { target }
        else { theme::anim_bool_soft(ui.ctx(), "mobile-refresh-status", target > 0.0, 0.24) };
    if (0.001..0.999).contains(&refresh_t) { super::pace::mobile_transition_frame(ui.ctx()); }
    let amount = if phase == Phase::Hidden { refresh_t.max(pull) } else { fraction };
    let height = network_banner::reserved_height(safe.height(), amount);
    if height <= 0.01 { return (safe, None); }
    (safe.with_min_y(safe.top()+height), Some((phase, amount, pending, failed)))
}

fn network_frost_top(safe: Rect, banner: Option<StatusPaint>) -> Option<(f32,f32)> {
    banner.filter(|(phase,_,_,_)| *phase != network_banner::Phase::Hidden)
        .map(|(_,amount,_,_)| (safe.top(),amount))
}

fn paint_network_banner(app: &App, ui: &mut Ui, safe: Rect, chrome: Rect, banner: Option<StatusPaint>) {
    use network_banner::Phase;
    let Some((phase, amount, pending, failed)) = banner else { return; };
    let band = safe.with_max_y(chrome.top());
    let clip = band.intersect(ui.clip_rect());
    let rect = Rect::from_min_max(pos2(safe.left()+10.0, band.top()+3.0),
        pos2(safe.right()-10.0, band.top()+network_banner::HEIGHT-3.0));
    let paint = ui.painter_at(clip);
    let color = theme::with_alpha(theme::text(), amount);
    if phase == Phase::Hidden {
        // Native-like refresh indicator: no enclosing card, border or fake
        // spinner. Pull controls the track length; only real work rotates.
        let center = pos2(rect.center().x, band.center().y);
        if failed && !pending {
            paint.text(center, Align2::CENTER_CENTER, crate::tr!("mobile-service-unavailable"),
                theme::semibold(13.0), color);
            return;
        }
        let pull = pull_refresh::amount(ui.ctx());
        if !pending && pull <= 0.0 { return; }
        let r = 10.0;
        if pending {
            let phase = if theme::anim_off() { 0.0 } else {
                super::pace::mobile_transition_frame(ui.ctx());
                (ui.input(|i| i.time) / theme::secs(0.9)).fract() as f32
            };
            let (outer, inner) = loading_arc_angles(phase);
            for (angle, span, radius, tint) in [(outer,0.72,r,accent(app)), (inner,-0.48,r-4.0,theme::text())] {
                let arc = (0..=24).map(|i| center + Vec2::angled(angle+i as f32/24.0*std::f32::consts::TAU*span)*radius).collect();
                paint.add(egui::Shape::line(arc,egui::Stroke::new(2.0,theme::with_alpha(tint,amount))));
            }
        } else {
            let arc = (0..=24).map(|i| center+Vec2::angled(-std::f32::consts::FRAC_PI_2+i as f32/24.0*std::f32::consts::TAU*pull.clamp(0.0,1.0))*r).collect();
            paint.add(egui::Shape::line(arc,egui::Stroke::new(2.0,theme::with_alpha(accent(app),amount))));
        }
        return;
    }
    let semantic = if phase == Phase::Offline { Color32::from_rgb(232,91,94) }
        else { Color32::from_rgb(66,197,129) };
    // The shared header marker already blurred the actual scene. The pill
    // adds only a thin theme-derived material and restrained semantic wash.
    let base = theme::lerp_color(theme::surface_fill(), accent(app), 0.10);
    paint.rect_filled(rect, 14, theme::with_alpha(base, 0.11*amount));
    paint.rect_filled(rect, 14, theme::with_alpha(semantic, 0.075*amount));
    paint.rect_stroke(rect,14,egui::Stroke::new(0.7,theme::glass_panel(0.15*amount)),egui::StrokeKind::Inside);
    let mut bevel = ui.new_child(egui::UiBuilder::new().max_rect(rect));
    bevel.set_clip_rect(clip);
    bevel.set_opacity(amount);
    glass_edge(&bevel,rect,14.0);
    let text = if phase == Phase::Offline { crate::tr!("mobile-network-unavailable") }
        else { crate::tr!("mobile-network-restored") };
    let galley = paint.layout_no_wrap(text.to_owned(), theme::semibold(13.0), color);
    let x = rect.center().x - (galley.size().x+24.0)*0.5;
    let icon_center = pos2(x+8.0,rect.center().y);
    let status_color = theme::with_alpha(theme::lerp_color(semantic,theme::text(),0.28), amount);
    if phase == Phase::Offline {
        super::vector::lucide(&bevel, super::vector::WIFI_OFF, icon_center, 17.0, status_color);
    } else {
        widgets::icon_at(&bevel,icon_center,icon::CHECK,17.0,status_color);
    }
    paint.galley(pos2(x+24.0, rect.center().y-galley.size().y*0.5), galley,color);
    ui.interact(band, egui::Id::unique("mobile-network-status-hit"), Sense::click());
}

pub(super) fn show(app: &mut App, ui: &mut Ui, now: f64) {
    let ctx = ui.ctx().clone();
    device_library::poll_import(app, &ctx);
    // Resolve a horizontal release before any header or transport buttons see it.
    super::nowplaying::player_swipe(app, &ctx, now);
    crate::native_google::restore_once(&ctx);
    // Read once through the existing silent official account flow when the
    // user opens Liked or a catalog song's expanded player. Never write here.
    let visible_menu_rating = ctx.data_mut(|d| std::mem::take(
        d.get_temp_mut_or_default::<bool>(egui::Id::unique("mobile-visible-menu-rating"))));
    let rating_surface=app.page == Page::Library(LibTab::Songs)
        || (app.np_open && quick_rating_video(app).is_some()) || visible_menu_rating;
    crate::native_google::poll_ratings(&ctx,rating_surface);
    if crate::native_google::take_rating_failure() {
        app.toast(crate::tr!("mobile-rating-write-failed"));
    }
    if let Some(result) = crate::mobile_icon::poll() {
        match result {
            Ok(id) => {
                app.app_icon = id;
                app.toast(crate::tr!("mobile-icon-updated"));
            }
            Err(()) => {
                if let Some(id) = crate::mobile_icon::current() {
                    app.app_icon = id;
                }
                app.toast(crate::mobile_icon::failure_text());
            }
        }
    }
    if !app.settings_open {
        app.settings_page = false;
    }
    let settings = settings_motion(app, &ctx, now);
    let safe = ctx.content_rect();
    let covered = app.np_open || super::nowplaying::open_progress(app, &ctx) > 0.001
        || app.fullscreen || app.queue_open || app.dialog.is_some()
        || !app.download_confirmations.is_empty() || app.backup_prompt == super::BackupPrompt::Open
        || app.resume_on_open_pending || app.palette.is_open()
        || ctx.memory(|m| m.top_modal_layer()).is_some();
    let tools_open = ctx.data(|d| d.get_temp::<State>(navigation_id(app)))
        .is_some_and(|state| state.tools);
    let can_retry = !covered && !tools_open && !app.settings_open && !search_editing(app)
        && ctx.input(|i| i.viewport().occluded != Some(true));
    if app.mobile_network.take_retry(can_retry) {
        request_metadata_refresh(app, &ctx, true);
    }
    let (chrome, banner) = network_chrome(app, ui, safe, now, covered, !app.settings_open && !tools_open);
    // Settings is a dedicated mobile destination. The underlying tab state and
    // its scroll IDs stay untouched until Back leaves the settings stack.
    if app.settings_open && !app.np_open {
        search::forget_confirmation(app, &ctx, false);
        ctx.memory_mut(|m| m.surrender_focus(egui::Id::unique("mobile-search-input")));
        app.search_rect = None;
        app.search_focused = false;
        app.search_refocus = false;
        app.forget_held = false;
        app.search_menu = false;
        let bottom=pages::settings_geometry::keyboard_bottom(chrome.top(),chrome.bottom(),keyboard_top(&ctx));
        pages::mobile_settings_page(app, ui, chrome.with_max_y(bottom), settings, network_frost_top(safe,banner));
        paint_network_banner(app, ui, safe, chrome, banner);
        return;
    }
    let id = navigation_id(app);
    let mut state = ctx.data_mut(|d| d.get_temp::<State>(id).unwrap_or_default());
    if state.last_page.as_ref() != Some(&app.page) {
        if state.last_page.is_none() {
            state.tab = match app.page {
                Page::Explore | Page::NewReleases | Page::Mood(_) => Tab::Explore,
                Page::Search(_) => Tab::Search,
                Page::Library(_) => Tab::Library,
                _ => Tab::Home,
            };
        }
        state.search_landing = matches!(&app.page, Page::Search(q) if q.is_empty());
        state.tools = false;
        state.last_page = Some(app.page.clone());
    }
    let screen = ctx.content_rect();
    // The shared shell already draws the selected theme and album-art background.
    // Phone navigation must leave it visible, including animated cover transitions.

    let search_page = !state.tools && state.tab == Tab::Search
        && (state.search_landing || matches!(app.page, Page::Search(_)));
    // Search's pinned Area and Now Playing are both middle-order layers.
    // Do not move that Area above an overlay, including during its close
    // animation. Leave the query and scroll state alone while it is covered.
    let search_covered = search_page && (
        app.np_open
        || super::nowplaying::open_progress(app, &ctx) > 0.001
        || app.fullscreen
        || app.settings_open
        || app.queue_open
        || app.dialog.is_some()
        || !app.download_confirmations.is_empty()
        || app.backup_prompt == super::BackupPrompt::Open
        || app.resume_on_open_pending
        || app.palette.is_open()
        // The local-history modal is Foreground and blocks clicks itself.
        // Keep Search visible beneath its scrim, and never hide its renderer.
        || ctx.memory(|m| m.top_modal_layer()).is_some_and(|layer| layer != search::forget_modal_layer())
    );
    if !search_page || search_covered || state.last_surface.is_none_or(|(tab, _, _)| tab != Tab::Search) {
        // A text field can retain its egui focus when its layer disappears.
        // Never re-open the system keyboard simply by switching destinations.
        ctx.memory_mut(|m| m.surrender_focus(egui::Id::unique("mobile-search-input")));
    }
    if search_covered {
        app.search_rect = None;
        app.search_focused = false;
        app.search_refocus = false;
        app.forget_held = false;
        app.search_menu = false;
    }
    // Search has its own pinned title and field, not a second general app bar.
    // Measure the real header first so result scrolling and suggestion anchor
    // both use the actual text/zoom geometry, including longer translations.
    let area_id = id.with("search-header");
    // Android fullscreen can have no visible top system inset. Keep the
    // pinned Search field at least 18pt from the viewport edge, without
    // adding to a real cutout/status-bar inset. Other headers are unchanged.
    #[cfg(target_os = "android")]
    let search_top_margin = android_search_top_margin(safe.top() - ctx.viewport_rect().top());
    #[cfg(not(target_os = "android"))]
    let search_top_margin: i8 = 6;
    let head = if search_page && !search_covered {
        ctx.move_to_top(egui::LayerId::new(egui::Order::Middle, area_id));
        egui::Area::new(area_id)
            .order(egui::Order::Middle)
            .fixed_pos(chrome.min)
            .constrain(false)
            .default_width(chrome.width())
            .fade_in(false)
            .show(&ctx, |ui| {
                ui.set_width(screen.width());
                egui::Frame::NONE
                    .inner_margin(egui::Margin { left: PAD as i8, right: PAD as i8, top: search_top_margin, bottom: 0 })
                    .show(ui, |ui| search_header(app, ui, &mut state, now));
            }).response.rect
    } else if search_page {
        // The old measured height prevents changes in list geometry when
        // returning from the player; no second interactive Area is painted.
        let height = ctx.memory(|m| m.area_rect(area_id))
            .map_or(52.0 + f32::from(search_top_margin), |r| r.height());
        Rect::from_min_size(chrome.min, vec2(chrome.width(), height))
    } else {
        Rect::from_min_size(
            chrome.min + vec2(PAD - 6.0, 4.0),
            vec2(screen.width() - 2.0 * PAD + 12.0, 52.0),
        )
    };
    let expanded = app.np_open;
    let collapsed_visible = !expanded && !(search_page && !search_covered && search_editing(app));
    let presence = dock_presence(app, &ctx, now, collapsed_visible);
    let dock_h = if expanded { dock_height(app) } else { dock_motion::height(presence) };
    // Keep one reachable group of playback and navigation targets on tablets.
    let dock_w = (screen.width() - 20.0).clamp(1.0, 640.0);
    let dock_h = dock_h.min(screen.height().max(8.0));
    let dock_rect = Rect::from_center_size(
        pos2(screen.center().x, screen.bottom() - (dock_h + 8.0) / 2.0),
        vec2(dock_w, (dock_h - 8.0).max(0.0)),
    );
    // The expanded player's transport stays above its full-screen overlay.
    let landscape = (expanded && !app.fullscreen && app.current().is_some())
        .then(|| landscape_player_regions(screen)).flatten();
    let dock_rect = landscape.map_or(dock_rect, |(_, right)| right);
    if expanded {
        let layer = player_dock_layer();
        ctx.set_sublayer(super::nowplaying::layer(), layer);
        let builder = egui::UiBuilder::new().max_rect(dock_rect).layer_id(layer);
        dock(app, &mut ui.new_child(builder), dock_rect, &mut state, presence);
    }
    // Outer viewport reaches the safe-area edges; inset the scrolling content,
    // not the viewport itself, so the scrollbar doesn't consume the page gutter.
    let body_bottom = if expanded && landscape.is_none() { (dock_rect.top() - 10.0).max(screen.top()) } else { screen.bottom() };
    // All lists scroll through the real screen-width viewport beneath their
    // pinned chrome, with a matching resting top spacer.
    let body_top = chrome.top().min(body_bottom);
    let body_rect = Rect::from_min_max(
        pos2(screen.left(), body_top),
        pos2(screen.right(), body_bottom),
    );
    // The insets scroll with the page, not the floating chrome.
    app.page_insets = [
        head.bottom() + 8.0 - body_top,
        if landscape.is_some() { 0.0 } else { (body_bottom - dock_rect.top()).max(0.0) },
    ];
    app.page_scrolled = 0.0;
    let (slide, t) = begin_tab_slide(&ctx, navigation_id(app), state.tab, now);
    let leaving_settings = settings.exiting() && !search_covered;
    let (incoming, first) = if leaving_settings {
        // Shared content must not also rise/fade or duplicate a selection bar.
        ctx.data_mut(|d| d.insert_temp(egui::Id::unique("mobile-tab-sliding"), true));
        settings.body(ui, body_rect)
    } else {
        let first = paint_index(ui);
        if !search_covered {
            paint_previous_page(ui, &slide, t, body_rect);
        }
        // Move layout and interaction rectangles together; clip both pages to the fixed viewport.
        (body_rect.translate(vec2(slide.direction * body_rect.width() * (1.0 - t), 0.0)), first)
    };
    let mut body = ui.new_child(
        egui::UiBuilder::new()
            .scope_id(navigation_id(app).with(("mobile-body", state.tab as usize)))
            .max_rect(incoming),
    );
    body.set_clip_rect(body_rect.intersect(incoming));
    body.spacing_mut().interact_size.y = HIT;
    {
        let scroll = &mut body.spacing_mut().scroll;
        scroll.floating = true;
        scroll.floating_allocated_width = 0.0;
        scroll.bar_outer_margin = 0.0;
    }
    // Shared result and browse pages own their own entrance.
    let surface = (state.tab, state.tools, state.search_landing);
    if state.last_surface != Some(surface) {
        state.surface_since = if state.last_surface.is_some() {
            now
        } else {
            f64::NEG_INFINITY
        };
        state.last_surface = Some(surface);
    }
    if t >= 1.0 && !leaving_settings && !theme::anim_off()
        && (state.tools || state.search_landing || app.page == Page::Home)
    {
        let t = theme::ease_out(((now - state.surface_since) / theme::secs(0.22)) as f32);
        body.multiply_opacity(0.15 + 0.85 * t);
        if t < 1.0 {
            ctx.request_repaint();
        }
    }
    if state.tools {
        tools(app, &mut body);
    } else if search_page {
        if !search_covered {
            if state.search_landing || search_editing(app) {
                search::body(app, &mut body, &mut state, now);
            } else {
                pages::page(app, &mut body, now);
            }
        }
    } else if app.page == Page::Home {
        home(app, &mut body, now);
    } else {
        pages::page(app, &mut body, now);
    }
    if !search_covered {
        remember_tab_paint(ui, slide, first, body_rect);
    }

    // Paint above both sliding pages, but outside their cached paint snapshots.
    // At rest preserve the existing album background; bring in the fade as
    // actual content approaches the header. The gradient is theme-relative.
    {
        let alpha = (app.page_scrolled / 28.0).clamp(0.0, 1.0);
        header_frost(app, ui, chrome.with_max_y((head.bottom() + 29.0).min(screen.bottom())), alpha, network_frost_top(safe,banner));
        // An obscured list item must not receive the header's tap. Only the
        // actual bar blocks touch, not the transparent tail of the gradient.
        if !search_page {
            ui.interact(
                Rect::from_min_max(chrome.min, pos2(screen.right(), head.bottom())),
                egui::Id::unique("mobile-header-hit"),
                Sense::click(),
            );
        }
    }
    if !search_page {
        let mut header = ui.new_child(
            egui::UiBuilder::new()
                .scope_id(egui::Id::unique("mobile-header"))
                .max_rect(head)
                .layout(Layout::left_to_right(Align::Center)),
        );
        let detail = !matches!(app.page, Page::Home | Page::Explore | Page::Library(_));
        if detail || state.tools || state.search_landing || device_library::detail_open(app) || (!device_library::device_context(app) && playlists::detail_open(app)) {
            if back_button(&mut header).clicked()
            {
                back(app, &ctx, &mut state);
                ctx.request_repaint();
            }
        } else {
            header.add_space(6.0);
            let (mark, _) = header.allocate_exact_size(vec2(24.0, 28.0), Sense::hover());
            waveform(&header, mark.center(), accent(app));
            header.label(
                RichText::new(crate::tr!("mobile-app-name"))
                    .font(theme::bold(19.0))
                    .color(ink()),
            );
        }
        header.with_layout(Layout::right_to_left(Align::Center), |ui| {
            if account_button(app, ui).clicked() {
                account(app);
            }
            if button(ui, icon::SETTINGS, crate::tr!("mobile-settings"), false).clicked() {
                app.go(Page::Settings);
            }
            if button(
                ui,
                icon::ELLIPSIS_VERTICAL,
                crate::tr!("mobile-all-tools"),
                state.tools,
            )
            .clicked()
            {
                state.tools = !state.tools;
                ctx.request_repaint();
            }
        });
    }

    paint_network_banner(app, ui, safe, chrome, banner);

    // In Search's focused editing mode the suggestions replace the page;
    // never draw the dock underneath the keyboard or compete for the same
    // rounded backdrop pass. Once submitted, the usual dock returns.
    let editing_search = search_page && !search_covered && search_editing(app);
    if !expanded && !editing_search {
        // Independent, click-blocking layer: scroll underneath the glass without
        // allowing a tap on the dock to activate a hidden song or collection.
        let id = egui::Id::unique("mobile-floating-dock");
        let layer = egui::LayerId::new(egui::Order::Middle, id);
        ctx.move_to_top(layer);
        egui::Area::new(id)
            .order(egui::Order::Middle)
            .fixed_pos(dock_rect.min)
            .constrain(false)
            .default_size(dock_rect.size())
            .fade_in(false)
            .show(&ctx, |ui| {
                ui.set_min_size(dock_rect.size());
                ui.set_max_size(dock_rect.size());
                dock(app, ui, dock_rect, &mut state, presence);
            });
    }
    if state.tab != Tab::Search || state.tools
        || !(state.search_landing || matches!(app.page, Page::Search(_)))
    {
        app.search_rect = None;
        app.search_focused = false;
        app.search_menu = false;
        app.forget_held = false;
    }
    let open = app.queue_open && !app.np_open;
    let queue_t = if theme::anim_off() {
        u8::from(open) as f32
    } else {
        theme::anim_bool_soft(&ctx, "phone-queue-sheet-open", open, 0.34)
    };
    if queue_t > 0.0 && !app.np_open {
        queue_sheet(app, &ctx, screen.with_max_y(dock_rect.top() - 8.0), queue_t);
    }
    // The per-item history modal owns the foreground, even when Search's body
    // is suppressed by other overlays. Cancel it when navigation leaves Search.
    let history_dialog = search_page && !search_covered && state.tab == Tab::Search
        && !state.tools && !app.np_open && !app.settings_open && !app.queue_open;
    search::forget_confirmation(app, &ctx, history_dialog);
    ctx.data_mut(|d| d.insert_temp(id, state));
    if !resume_prompt(app, &ctx) {
        disc_tour(app, &ctx);
    }
}

/// Center over the unobscured area. The panel grows with its content and
/// falls back to one scroll view on short screens and while editing.
pub(super) fn glass_dialog<T>(
    app: &mut App, ctx: &egui::Context, id: egui::Id, width: f32,
    body: impl FnOnce(&mut App, &mut Ui) -> T,
) -> (T, bool) {
    glass_dialog_scrim(app, ctx, id, width, 0.42, body)
}

fn glass_dialog_scrim<T>(
    app: &mut App, ctx: &egui::Context, id: egui::Id, width: f32, scrim: f32,
    body: impl FnOnce(&mut App, &mut Ui) -> T,
) -> (T, bool) {
    glass_dialog_material(app,ctx,id,width,scrim,None,body)
}

/// V3 updater: real backdrop blur, no black scrim, gentle theme tint.
pub(super) fn update_glass_dialog<T>(
    app:&mut App, ctx:&egui::Context,id:egui::Id,width:f32,
    body:impl FnOnce(&mut App,&mut Ui)->T,
)->(T,bool) {
    glass_dialog_material(app,ctx,id,width,0.0,
        Some(if theme::light(){0.38}else{0.34}),body)
}

fn glass_dialog_material<T>(
    app:&mut App,ctx:&egui::Context,id:egui::Id,width:f32,scrim:f32,
    tint_override:Option<f32>, body:impl FnOnce(&mut App,&mut Ui)->T,
)->(T,bool) {
    let screen = ctx.content_rect();
    let bottom = keyboard_top(ctx).unwrap_or(screen.bottom()).min(screen.bottom());
    let bounds = screen.with_max_y(bottom).shrink(12.0);
    let modal = egui::Modal::new(id)
        .area(egui::Modal::default_area(id).constrain_to(bounds))
        .frame(egui::Frame::NONE)
        .backdrop_color(Color32::TRANSPARENT)
        .show(ctx, |ui| {
            // The dialog is keyboard-safe, but the scrim covers the full viewport.
            if scrim>0.0 { ctx.layer_painter(ui.layer_id()).rect_filled(ctx.viewport_rect(), 0, theme::shade(scrim)); }
            let bg = ui.painter().add(egui::Shape::Noop);
            let panel = egui::Frame::NONE.inner_margin(18).show(ui, |ui| {
                ui.set_width(width.min((bounds.width() - 36.0).max(1.0)));
                egui::ScrollArea::vertical()
                    .max_height((bounds.height() - 36.0).max(1.0))
                    .auto_shrink([false, true])
                    .show_native(ui, |ui| body(app, ui)).inner
            });
            let rect = panel.response.rect;
            if app.glass_on {
                if let Some(tint) = tint_override {
                    // One slot-2 marker: no separate update or button frosts.
                    ui.painter().set(bg,frost_panel_material(app,rect,26.0,true,rect,1.0,Some(tint)));
                    let mut edge=ui.new_child(egui::UiBuilder::new().max_rect(rect));
                    edge.set_opacity(0.45);
                    glass_edge(&edge,rect,26.0);
                } else {
                    ui.painter().set(bg, frost_popup(app, rect, 26.0));
                    glass_edge(ui, rect, 26.0);
                }
            } else {
                ui.painter().set(bg, egui::Shape::rect_filled(rect, 26.0, surface()));
            }
            panel.inner
        });
    let close = modal.should_close();
    (modal.inner, close)
}

/// Lyrics search and Song Info use one capped scroll body and a fixed close
/// header. In particular the body must be given its actual safe cap, rather
/// than the egui Area's small initial measured height.
pub(super) fn detail_glass_dialog(
    app:&mut App,ctx:&egui::Context,id:egui::Id,title:&str,width:f32,dim_backdrop:bool,
    body:impl FnOnce(&mut App,&mut Ui)->bool,
)->(bool,bool){
    let screen=ctx.content_rect();
    let bottom=keyboard_top(ctx).filter(|y|y.is_finite()).unwrap_or(screen.bottom()).clamp(screen.top(),screen.bottom());
    let safe=screen.with_max_y(bottom);
    let limits=detail_dialog_geometry::limits(safe.width(),safe.height(),width);
    let bounds=safe.shrink2(vec2(limits.inset_x,limits.inset_y));
    let area=egui::Modal::default_area(id).constrain_to(bounds)
        .default_size(vec2(limits.width+36.0,limits.height));
    let modal=egui::Modal::new(id).area(area).frame(egui::Frame::NONE)
        .backdrop_color(Color32::TRANSPARENT).show(ctx,|ui|{
            // Modal owns input even when its backdrop is visually transparent.
            if dim_backdrop {
                ctx.layer_painter(ui.layer_id()).rect_filled(ctx.viewport_rect(),0,theme::shade(0.42));
            }
            let bg=ui.painter().add(egui::Shape::Noop);
            let panel=egui::Frame::NONE.inner_margin(egui::Margin::symmetric(6,8)).show(ui,|ui|{
                ui.set_width(limits.width+24.0);
                let limit=(limits.height-16.0).max(1.0);
                ui.set_max_height(limit);
                let body_spacing=ui.spacing().item_spacing.y;
                ui.spacing_mut().item_spacing.y=0.0;
                let start=ui.cursor().top();
                let close=egui::Frame::NONE.inner_margin(egui::Margin::symmetric(12,0)).show(ui,|ui|{
                    ui.set_width(limits.width);
                    ui.horizontal(|ui|{
                        ui.spacing_mut().item_spacing.x=6.0;
                        let text_width=(ui.available_width()-HIT-6.0).max(1.0);
                        let g=widgets::galley_wrapped(ui,title,theme::bold(21.0),ink(),text_width,2);
                        let (r,_)=ui.allocate_exact_size(vec2(text_width,g.size().y.max(HIT)),Sense::hover());
                        ui.painter().galley(pos2(r.left(),r.center().y-g.size().y*0.5),g,ink());
                        button(ui,icon::X,crate::tr!("mobile-close"),false).clicked()
                    }).inner
                }).inner;
                ui.add_space(6.0);
                let body_cap=detail_dialog_geometry::body_cap(limit,ui.cursor().top()-start);
                if close{return (false,true);}
                // min_scrolled_height must be the full explicit cap: ScrollArea
                // otherwise uses the Area's previous tiny available rect.
                // auto_shrink still makes genuinely short content compact.
                let done=egui::ScrollArea::vertical().id_salt("detail-body")
                    .max_height(body_cap).min_scrolled_height(body_cap)
                    .auto_shrink([false,true]).show_native(ui,|ui|{
                        egui::Frame::NONE.inner_margin(egui::Margin::symmetric(12,2)).show(ui,|ui|{
                            ui.set_width(limits.width);
                            ui.spacing_mut().item_spacing.y=body_spacing;
                            body(app,ui)
                        }).inner
                    }).inner;
                (done,false)
            });
            let rect=panel.response.rect;
            if app.glass_on {
                ui.painter().set(bg,frost_popup(app,rect,26.0));
                glass_edge(ui,rect,26.0);
            }else{
                ui.painter().set(bg,egui::Shape::rect_filled(rect,26.0,surface()));
            }
            panel.inner
        });
    let (done,close)=modal.inner;
    (done,close||modal.should_close())
}

/// The editor uses a padded content viewport, with the scroll handle at the
/// glass panel's outside edge. All other mobile dialogs keep their old layout.
fn playlist_dialog_bounds(ctx: &egui::Context) -> Rect {
    let screen = ctx.content_rect();
    let bottom = keyboard_top(ctx).unwrap_or(screen.bottom()).min(screen.bottom());
    screen.with_max_y(bottom).shrink(12.0)
}

fn playlist_glass_dialog(
    app: &mut App, ctx: &egui::Context, id: egui::Id, bounds: Rect,
    progress: f32, closing: bool, tall: bool, primary: Option<&str>, primary_allowed: bool,
    body: impl FnOnce(&mut App, &mut Ui) -> bool,
) -> (bool, bool, bool) {
    let width = 320.0_f32.min((bounds.width() - 36.0).max(1.0));
    // Forms and long pickers can grow to the safe limit, but a short form
    // should never reserve empty space just because it is an editor.
    let panel_height = if tall { bounds.height().min(600.0) } else { bounds.height() };
    let mut area = egui::Modal::default_area(id)
        .anchor(egui::Align2::CENTER_CENTER, vec2(0.0, 18.0 * (1.0 - progress)))
        .constrain_to(bounds)
        .fade_in(false);
    if tall {
        area = area.default_size(vec2(width + 36.0, panel_height));
    }
    let color = accent(app);
    let modal = egui::Modal::new(id)
        .area(area)
        .frame(egui::Frame::NONE)
        .backdrop_color(Color32::TRANSPARENT)
        .show(ctx, |ui| {
            ctx.layer_painter(ui.layer_id()).rect_filled(
                ctx.viewport_rect(), 0, theme::shade(0.42 * progress));
            ui.set_opacity(progress);
            let bg = ui.painter().add(egui::Shape::Noop);
            // 6+12 points horizontally: content remains 18pt inset and the
            // floating scrollbar is outside it. Only the body scrolls.
            let panel = egui::Frame::NONE.inner_margin(egui::Margin::symmetric(6, 12)).show(ui, |ui| {
                ui.set_width(width + 24.0);
                let limit = (panel_height - 24.0).max(1.0);
                // Set only the maximum, not a minimum. Re-evaluate this cap when
                // the keyboard changes so a previously short viewport can grow.
                ui.set_max_height(limit);
                let body_spacing = ui.spacing().item_spacing.y;
                ui.spacing_mut().item_spacing.y = 0.0;
                let cancel_label = crate::tr!("ui-cancel");
                let gap = 10.0;
                let button_width = if primary.is_some() { ((width - gap) * 0.5).max(1.0) } else { width };
                let label_height = |label: &str| widgets::galley_wrapped(
                    ui, label, theme::semibold(14.0), ink(), (button_width - 20.0).max(1.0), 3,
                ).size().y;
                // Match the approved resume button geometry, including
                // wrapped translations, before reserving the footer.
                let button_height = (label_height(cancel_label).max(primary.map_or(0.0, label_height)) + 16.0).max(52.0);
                let body_footer_gap = 10.0;
                let footer_height = body_footer_gap + 1.0 + 10.0 + button_height + 2.0;
                let body_height = (limit - footer_height).max(1.0);
                let scroll = &mut ui.spacing_mut().scroll;
                scroll.floating = true;
                scroll.floating_allocated_width = 0.0;
                scroll.bar_outer_margin = 0.0;
                scroll.bar_width = scroll.bar_width.min(5.0);
                scroll.floating_width = scroll.floating_width.min(3.0);
                let enabled = egui::ScrollArea::vertical()
                    .max_height(body_height)
                    .min_scrolled_height(body_height.min(48.0))
                    .auto_shrink([false, true])
                    .show_native(ui, |ui| {
                        egui::Frame::NONE.inner_margin(egui::Margin::symmetric(12, 6)).show(ui, |ui| {
                            ui.set_width(width);
                            ui.spacing_mut().item_spacing.y = body_spacing;
                            ui.add_enabled_ui(!closing, |ui| body(app, ui)).inner
                        }).inner
                    }).inner;
                ui.add_space(body_footer_gap);
                // The footer lives outside the ScrollArea, so Create/Save/
                // Cancel remain reachable even while the keyboard is visible.
                egui::Frame::NONE.inner_margin(egui::Margin::symmetric(12, 0)).show(ui, |ui| {
                    ui.set_width(width);
                    let (rule, _) = ui.allocate_exact_size(vec2(width, 1.0), Sense::hover());
                    ui.painter().rect_filled(rule, 0.0, theme::glass_panel(0.12));
                    ui.add_space(10.0);
                    let mut yes = false;
                    let mut no = false;
                    ui.add_enabled_ui(!closing, |ui| {
                        if let Some(label) = primary {
                            ui.horizontal(|ui| {
                                ui.spacing_mut().item_spacing.x = gap;
                                no = resume_option(ui, cancel_label, button_width, button_height, false, color);
                                ui.add_enabled_ui(enabled && primary_allowed, |ui| {
                                    yes = resume_option(ui, label, button_width, button_height, true, color);
                                });
                            });
                        } else {
                            no = resume_option(ui, cancel_label, button_width, button_height, false, color);
                        }
                    });
                    ui.add_space(2.0);
                    (yes, no)
                }).inner
            });
            let rect = panel.response.rect;
            if app.glass_on {
                if progress > 0.0 {
                    ui.painter().set(bg, frost_panel_kind(app, rect, 26.0, true, rect, progress));
                    glass_edge(ui, rect, 26.0);
                }
            } else {
                ui.painter().set(bg, egui::Shape::rect_filled(rect, 26.0, surface()));
            }
            panel.inner
        });
    let closed = !closing && modal.should_close();
    let (yes, no) = modal.inner;
    (!closing && yes, !closing && no, closed)
}

// The picker is content-height on phones, capped on long lists/tablets.
// Below 220pt of keyboard-safe height only its title/close stay pinned.
fn playlist_picker_limits(width: f32, height: f32) -> (f32, f32, bool) {
    let width = width.clamp(1.0, 640.0);
    let height = height.clamp(1.0, 640.0);
    (width, height, height < 220.0)
}

fn playlist_picker_slide(measured_height: f32, max_height: f32, progress: f32) -> f32 {
    measured_height.clamp(1.0, max_height) * (1.0 - progress.clamp(0.0, 1.0))
}

/// Add-to-playlist alone is a bottom sheet. Create/Edit/confirm dialogs keep
/// their existing centered forms, lifecycle, keyboard bounds and transitions.
pub(super) fn playlist_picker_sheet(
    app: &mut App, ctx: &egui::Context, id: egui::Id, bounds: Rect,
    progress: f32, closing: bool, title: &str,
    header: impl FnOnce(&mut App, &mut Ui),
    body: impl FnOnce(&mut App, &mut Ui),
) -> bool {
    let (width, max_height, compact) = playlist_picker_limits(bounds.width(), bounds.height());
    let inner_width = (width - 36.0).max(1.0);
    let measured = ctx.memory(|m| m.area_rect(id)).map_or(max_height, |r| r.height());
    let progress = progress.clamp(0.0, 1.0);
    let offset = playlist_picker_slide(measured, max_height, progress);
    // Keep the same safe clip and bottom anchor while translating below it.
    // constrain(false) allows the slide; constrain_to sets the anchor/clip.
    let area = egui::Modal::default_area(id)
        .anchor(Align2::CENTER_BOTTOM, vec2(0.0, offset))
        .constrain_to(bounds)
        .constrain(false)
        .default_size(vec2(width, max_height))
        .fade_in(false);
    let modal = egui::Modal::new(id)
        .area(area)
        .frame(egui::Frame::NONE)
        .backdrop_color(Color32::TRANSPARENT)
        .show(ctx, |ui| {
            // Preserve the modal's outside-click / Escape ownership throughout
            // the exit; only the panel content becomes noninteractive.
            ctx.layer_painter(ui.layer_id()).rect_filled(
                ctx.viewport_rect(), 0, theme::shade(0.42 * progress));
            ui.set_opacity(progress);
            let bg = ui.painter().add(egui::Shape::Noop);
            let panel = egui::Frame::NONE.inner_margin(egui::Margin::symmetric(6, 8)).show(ui, |ui| {
                ui.set_width(inner_width + 24.0);
                let limit = (max_height - 16.0).max(1.0);
                ui.set_max_height(limit);
                let start = ui.cursor().top();
                let mut header = Some(header);

                // Fixed title and 48pt close target. Wrapped title never pushes
                // the close affordance off a narrow phone.
                let close = egui::Frame::NONE.inner_margin(egui::Margin::symmetric(12, 0)).show(ui, |ui| {
                    ui.set_width(inner_width);
                    ui.add_enabled_ui(!closing, |ui| {
                        ui.horizontal(|ui| {
                            ui.spacing_mut().item_spacing.x = 6.0;
                            let title_width = (ui.available_width() - HIT - 6.0).max(1.0);
                            let g = widgets::galley_wrapped(ui, title, theme::bold(20.0), ink(), title_width, 2);
                            let title_height = g.size().y.max(HIT);
                            let (r, _) = ui.allocate_exact_size(vec2(title_width, title_height), Sense::hover());
                            ui.painter().galley(pos2(r.left(), r.center().y - g.size().y * 0.5), g, ink());
                            let (r, response) = ui.allocate_exact_size(Vec2::splat(HIT), Sense::click());
                            let face = pressed_rect(r, press_in(ui, &response));
                            ui.painter().circle_filled(face.center(), (face.width() * 0.5 - 4.0).max(1.0), raised());
                            widgets::icon_at(ui, face.center(), icon::X, 21.0, ink());
                            widgets::named(response, crate::tr!("ui-close")).clicked()
                        }).inner
                    }).inner
                }).inner;
                ui.add_space(4.0);

                if !compact {
                    // Selected-media stays fixed above the scrolling picker.
                    egui::Frame::NONE.inner_margin(egui::Margin::symmetric(12, 0)).show(ui, |ui| {
                        ui.set_width(inner_width);
                        ui.add_enabled_ui(!closing, |ui| {
                            if let Some(header) = header.take() { header(app, ui); }
                        });
                    });
                    ui.add_space(4.0);
                }
                let body_height = (limit - (ui.cursor().top() - start)).max(1.0);
                let scroll = &mut ui.spacing_mut().scroll;
                scroll.floating = true;
                scroll.floating_allocated_width = 0.0;
                scroll.bar_outer_margin = 0.0;
                scroll.bar_width = scroll.bar_width.min(5.0);
                scroll.floating_width = scroll.floating_width.min(3.0);
                egui::ScrollArea::vertical()
                    .id_salt("playlist-picker-body")
                    .max_height(body_height)
                    .min_scrolled_height(body_height.min(48.0))
                    .auto_shrink([false, true])
                    .show_native(ui, |ui| {
                        egui::Frame::NONE.inner_margin(egui::Margin::symmetric(12, 0)).show(ui, |ui| {
                            ui.set_width(inner_width);
                            ui.add_enabled_ui(!closing, |ui| {
                                // Emergency short IME viewport: keep title/X
                                // fixed but let selected-media join the list.
                                if let Some(header) = header.take() {
                                    header(app, ui);
                                    ui.add_space(4.0);
                                }
                                body(app, ui);
                            });
                        });
                    });
                close
            });
            let rect = panel.response.rect;
            if app.glass_on {
                if progress > 0.0 {
                    ui.painter().set(bg, frost_panel_kind(app, rect, 26.0, true, rect, progress));
                    glass_edge(ui, rect, 26.0);
                }
            } else {
                ui.painter().set(bg, egui::Shape::rect_filled(rect, 26.0, surface()));
            }
            panel.inner
        });
    !closing && (modal.inner || modal.should_close())
}

#[cfg(test)]
mod picker_sheet_tests {
    use super::{playlist_picker_limits, playlist_picker_slide};

    #[test]
    fn picker_caps_width_and_height_but_keeps_phone_bounds() {
        assert_eq!(playlist_picker_limits(296.0, 700.0), (296.0, 640.0, false));
        assert_eq!(playlist_picker_limits(406.0, 500.0), (406.0, 500.0, false));
        assert_eq!(playlist_picker_limits(900.0, 1100.0), (640.0, 640.0, false));
        assert_eq!(playlist_picker_limits(296.0, 220.0), (296.0, 220.0, false));
        assert_eq!(playlist_picker_limits(296.0, 180.0), (296.0, 180.0, true));
    }

    #[test]
    fn picker_slide_uses_measured_content_height_and_safe_cap() {
        assert_eq!(playlist_picker_slide(260.0, 640.0, 0.0), 260.0);
        assert_eq!(playlist_picker_slide(260.0, 640.0, 0.5), 130.0);
        assert_eq!(playlist_picker_slide(260.0, 640.0, 1.0), 0.0);
        assert_eq!(playlist_picker_slide(650.0, 220.0, 0.5), 110.0);
    }
}

/// A fresh install sees the gesture hint once, on its first full disc.
fn disc_tour(app: &mut App, ctx: &egui::Context) {
    if app.mobile_disc_tour_seen || app.resume_on_open_pending || !app.np_open
        || app.np_tab != NpTab::Art || !app.mobile_record || app.current().is_none()
    {
        return;
    }
    let id = egui::Id::unique("mobile-disc-tour");
    let (done, closed) = glass_dialog(app, ctx, id, 300.0, |_, ui| {
            ui.vertical_centered(|ui| {
                ui.label(RichText::new(crate::tr!("mobile-disc-tour-title"))
                    .font(theme::bold(19.0)).color(ink()));
                ui.add_space(10.0);
                ui.label(RichText::new(crate::tr!("mobile-disc-tour-tap"))
                    .font(theme::regular(14.0)).color(ink()));
                ui.add_space(8.0);
                ui.label(RichText::new(crate::tr!("mobile-disc-tour-seek"))
                    .font(theme::regular(14.0)).color(ink()));
                ui.add_space(12.0);
                widgets::pill(ui, crate::tr!("mobile-disc-tour-done"), None, true).clicked()
            }).inner
        });
    if done || closed {
        app.mobile_disc_tour_seen = true;
    }
}

/// Equally sized resume actions are calm at rest and respond only to a press.
fn resume_option(ui: &mut Ui, label: &str, width: f32, height: f32, primary: bool, color: Color32) -> bool {
    let fill = if primary {
        let base = theme::over(theme::glass_panel(0.18), theme::bg());
        theme::lerp_color(base, theme::over(color, theme::bg()), 0.58)
    } else {
        theme::glass_panel(0.16)
    };
    let fg = if primary { theme::on_fill(fill) } else { ink() };
    let text = widgets::galley_wrapped(ui, label, theme::semibold(14.0), fg, (width - 20.0).max(1.0), 3);
    let (rect, response) = ui.allocate_exact_size(vec2(width, (text.size().y + 16.0).max(height)), Sense::click());
    let response = widgets::named(response, label);
    let rect = pressed_rect(rect, press_in(ui, &response));
    ui.painter().rect_filled(rect, rect.height() / 2.0, fill);
    ui.painter().galley(rect.center() - text.size() * 0.5, text, fg);
    widgets::focus_ring(ui, &response, rect, rect.height() / 2.0);
    response.clicked()
}

// The visual remains briefly after a decision, but owns no playback action or
// account state. Only metadata already shown by the prompt is retained.
#[derive(Clone)]
struct ResumeVisual {
    track:Track,
    at:std::time::Duration,
    motion:resume_motion::Motion,
}

fn resume_glass_dialog(
    app:&mut App,ctx:&egui::Context,id:egui::Id,progress:f32,closing:bool,
    body:impl FnOnce(&mut App,&mut Ui)->Option<bool>,
)->(Option<bool>,bool){
    let screen=ctx.content_rect();
    let bottom=keyboard_top(ctx).filter(|y|y.is_finite()).unwrap_or(screen.bottom()).clamp(screen.top(),screen.bottom());
    let bounds=screen.with_max_y(bottom).shrink(12.0);
    // Keep the full-screen Modal backdrop untransformed. Only the card rises
    // eight points into place; the exit reverses it at a shorter duration.
    let area=egui::Modal::default_area(id)
        .anchor(Align2::CENTER_CENTER,vec2(0.0,8.0*(1.0-progress)))
        .constrain_to(bounds).fade_in(false);
    let modal=egui::Modal::new(id).area(area).frame(egui::Frame::NONE)
        .backdrop_color(Color32::TRANSPARENT).show(ctx,|ui|{
            ctx.layer_painter(ui.layer_id()).rect_filled(ctx.viewport_rect(),0,theme::shade(0.28*progress));
            ui.set_opacity(progress);
            let bg=ui.painter().add(egui::Shape::Noop);
            let panel=egui::Frame::NONE.inner_margin(18).show(ui,|ui|{
                ui.set_width(320.0_f32.min((bounds.width()-36.0).max(1.0)));
                egui::ScrollArea::vertical().max_height((bounds.height()-36.0).max(1.0))
                    .auto_shrink([false,true]).show_native(ui,|ui|{
                        if closing {ui.disable();ui.set_opacity(progress);}
                        body(app,ui)
                    }).inner
            });
            let rect=panel.response.rect;
            if app.glass_on{
                ui.painter().set(bg,frost_panel_kind(app,rect,26.0,true,rect,progress));
                glass_edge(ui,rect,26.0);
            }else{
                // Painter opacity already belongs to this panel.
                ui.painter().set(bg,egui::Shape::rect_filled(rect,26.0,surface()));
            }
            panel.inner
        });
    if closing{(None,false)}else{(modal.inner,modal.should_close())}
}

/// Only a saved, unfinished session prompts here. A cancelled prepare or a seek
/// sets a resume position too, but does not set the one-time startup flag.
/// True means the modal still owns the foreground, including its short exit.
fn resume_prompt(app: &mut App, ctx: &egui::Context)->bool {
    let id=egui::Id::unique("mobile-resume-prompt");
    let state_id=id.with("motion");
    let now=ctx.input(|i|i.time);
    let pass=ctx.cumulative_pass_nr();
    let mut saved=ctx.data_mut(|d|{
        let saved=d.get_temp::<ResumeVisual>(state_id);
        d.remove::<ResumeVisual>(state_id);
        saved
    });
    if saved.as_mut().is_some_and(|s|!s.motion.visit(now,pass)){saved=None;}
    let mut visual=match saved {
        Some(state) if state.motion.closing()=>state,
        previous=>{
            if !app.resume_on_open_pending{return false;}
            let (Some(track),Some(at))=(app.current().cloned(),app.resume_at) else{
                app.resume_on_open_pending=false;return false;
            };
            if app.jam.active()||app.buffering||app.playing(){
                app.resume_on_open_pending=false;return false;
            }
            let motion=previous.filter(|old|old.track.id==track.id&&old.at==at)
                .map_or_else(||resume_motion::Motion::new(now,pass),|old|old.motion);
            ResumeVisual{track,at,motion}
        }
    };
    let animated=!theme::anim_off();
    let closing=visual.motion.closing();
    let Some(progress)=visual.motion.progress(now,theme::secs(0.22),theme::secs(0.14),animated) else{
        return false;
    };
    let track=&visual.track;
    let at=visual.at;
    // The centered brand, inset song preview and two balanced actions form
    // one theme-colored glass lens, like the approved reference.
    let (choice, closed) = resume_glass_dialog(app,ctx,id,progress,closing,|app, ui| {
        ui.spacing_mut().item_spacing.y = 0.0;
        let color = accent(app);
        let mut choice = None;
        let (brand, _) = ui.allocate_exact_size(vec2(ui.available_width(), HIT), Sense::hover());
        let name = ui.painter().layout_no_wrap(
            crate::tr!("mobile-app-name").to_owned(), theme::bold(18.0), ink());
        let mark_width = 24.0;
        let start = brand.center().x - (mark_width + 7.0 + name.size().x) * 0.5;
        waveform_at(ui, pos2(start + mark_width * 0.5, brand.center().y), color, 0.9);
        ui.painter().galley(pos2(start + mark_width + 7.0, brand.center().y - name.size().y * 0.5),
            name, ink());
        let close_rect = Rect::from_center_size(brand.right_center() - vec2(HIT * 0.5, 0.0),
            Vec2::splat(HIT));
        let close = widgets::named(ui.interact(close_rect, ui.next_auto_id().with("resume-close"), Sense::click()),
            crate::tr!("mobile-close"));
        let t = press_in(ui, &close);
        widgets::icon_at(ui, pressed_rect(close_rect, t).center(), icon::X, 19.0 * (1.0 - 0.04 * t), secondary());
        if close.clicked() { ui.close(); }
        ui.add_space(10.0);
        // Same thumbnail geometry regardless of title length; text expands
        // naturally, with the actual saved position and progress beneath.
        egui::Frame::NONE.fill(theme::glass_panel(0.12)).corner_radius(18)
            .inner_margin(12).show(ui, |ui| {
                let width = ui.available_width();
                ui.set_width(width);
                let side = (width * 0.285).clamp(56.0, 78.0);
                ui.horizontal_top(|ui| {
                    ui.spacing_mut().item_spacing.x = 12.0;
                    let (cover, _) = ui.allocate_exact_size(Vec2::splat(side), Sense::hover());
                    widgets::paint_cover(ui, cover, &track.thumbs, 12.0, 1.0);
                    ui.vertical(|ui| {
                        let text_w = (width - side - 12.0).max(1.0);
                        ui.set_width(text_w);
                        ui.set_max_width(text_w);
                        ui.spacing_mut().item_spacing.y = 4.0;
                        ui.add(egui::Label::new(RichText::new(&track.title)
                            .font(theme::semibold(16.0)).color(ink())).wrap());
                        let artist = track.artist_line();
                        if !artist.is_empty() {
                            ui.add(egui::Label::new(RichText::new(artist)
                                .font(theme::regular(13.5)).color(secondary())).wrap());
                        }
                        let time = super::fmt_time(at.as_secs() as u32);
                        ui.add(egui::Label::new(RichText::new(crate::tr!("mobile-resume-position", time = time.as_str()))
                            .font(theme::regular(12.5)).color(secondary())).wrap());
                    });
                });
                if let Some(duration) = track.duration.filter(|&d| d > 0) {
                    ui.add_space(9.0);
                    let (rail, _) = ui.allocate_exact_size(vec2(width, 3.0), Sense::hover());
                    let fraction = (at.as_secs_f32() / duration as f32).clamp(0.0, 1.0);
                    let _ = shell::progress_line(app, ui, rail, fraction, 1.5);
                }
            });
        ui.add_space(16.0);
        ui.vertical_centered(|ui| {
            ui.add(egui::Label::new(RichText::new(crate::tr!("mobile-resume-title"))
                .font(theme::regular(16.0)).color(ink())).wrap());
        });
        ui.add_space(14.0);
        let (rule, _) = ui.allocate_exact_size(vec2(ui.available_width(), 1.0), Sense::hover());
        ui.painter().rect_filled(rule, 0.0, theme::glass_panel(0.12));
        ui.add_space(14.0);
        let resume = crate::tr!("mobile-resume-continue");
        let restart = crate::tr!("mobile-resume-restart");
        let wide = ui.available_width();
        let gap = 10.0;
        let half = ((wide - gap) / 2.0).max(1.0);
        // At phone widths both buttons can wrap to two lines while retaining
        // identical width and height. Stack only if a translation would elide.
        let labels = [restart, resume].map(|label| widgets::galley_wrapped(ui, label,
            theme::semibold(14.0), ink(), (half - 20.0).max(1.0), 2));
        let fits = !widgets::is_elided(&labels[0], restart) && !widgets::is_elided(&labels[1], resume);
        let height = (labels[0].size().y.max(labels[1].size().y) + 16.0).max(54.0);
        if fits {
            ui.horizontal(|ui| {
                ui.spacing_mut().item_spacing.x = gap;
                if resume_option(ui, restart, half, height, false, color) { choice = Some(false); }
                if resume_option(ui, resume, half, height, true, color) { choice = Some(true); }
            });
        } else {
            if resume_option(ui, resume, wide, 54.0, true, color) { choice = Some(true); }
            ui.add_space(8.0);
            if resume_option(ui, restart, wide, 54.0, false, color) { choice = Some(false); }
        }
        ui.add_space(2.0);
        choice
    });
    if !closing && (choice.is_some()||closed) {
        if visual.motion.close(now,progress) {
            // Preserve previous one-shot behavior exactly and immediately.
            app.resume_on_open_pending=false;
            if let Some(continued)=choice{
                if !continued{
                    app.resume_at=Some(std::time::Duration::ZERO);
                    app.resume_counts=true;
                }
                app.toggle();
            }
        }
        if !animated||progress<=0.0{return false;}
        ctx.request_repaint();
    }
    if visual.motion.closing()||progress<1.0{ctx.request_repaint();}
    ctx.data_mut(|d|d.insert_temp(state_id,visual));
    true
}

fn mini_cover(top: Rect, can_close: bool) -> Rect {
    let side = if can_close && top.width() < 342.0 { 38.0 } else if top.width() < 300.0 { 46.0 } else { 52.0 };
    Rect::from_min_size(pos2(top.left(), top.center().y - side / 2.0), Vec2::splat(side))
}

pub(super) fn mini_disc_rect(app: &App, ctx: &egui::Context) -> Rect {
    let screen = ctx.content_rect();
    let width = (screen.width() - 20.0).min(640.0);
    let dock = Rect::from_center_size(pos2(screen.center().x, screen.bottom() - 78.0), vec2(width, 140.0));
    let inner = dock.shrink2(vec2(10.0, 6.0));
    mini_cover(Rect::from_min_size(inner.min, vec2(inner.width(), 56.0)), !app.jam.active())
}

/// Mandatory quick actions fit the available row: two 48pt circles and two
/// bounded text chips. Optional Comments gets a fifth slot only when enough
/// space exists; otherwise it remains reachable in the horizontal scroll.
fn quick_rating_video(app:&App)->Option<&str> {
    if app.queue.current().is_some_and(|t|super::mobile_local_library::is_imported_id(&t.id)
        ||crate::mobile_audio_cache::is_id(&t.id))
        || (!app.queue.plays_elsewhere() && matches!(app.queue_list.as_ref(),
            Some(super::queue::QueueList::Downloads|super::queue::QueueList::Offline(_)))) {
        return None;
    }
    app.playing_id().filter(|id|crate::jam::is_video_id(id))
}
const QUICK_PANEL_MIN: f32 = 72.0;

fn quick_panel_gap(content: f32, like: bool) -> f32 {
    // Give the controls 10pt breathing room wherever possible. Retain a
    // readable 72pt chip (60pt text room) and two full 48pt circles on the
    // narrowest phone; the existing horizontal rail handles smaller panes.
    let circles = if like { 2.0 } else { 1.0 };
    ((content - circles * HIT - 2.0 * QUICK_PANEL_MIN) / (circles + 1.0)).clamp(6.0, 10.0)
}

fn quick_panel_width(content:f32,gap:f32,like:bool,comments:bool)->(f32,bool) {
    let circles=if like{2}else{1};
    let comment_fit=comments && content >= circles as f32*HIT+3.0*80.0+(circles+2) as f32*gap;
    let panels=if comment_fit{3}else{2};
    (((content-circles as f32*HIT-(circles+panels-1) as f32*gap)/panels as f32).max(QUICK_PANEL_MIN),comment_fit)
}
fn dock(app: &mut App, ui: &mut Ui, rect: Rect, state: &mut State, presence: f32) {
    if !app.np_open {
        let radius = egui::lerp(34.0..=26.0, presence).min(rect.height() * 0.5);
        widgets::soft_shadow_placed(ui, rect.translate(vec2(0.0, 4.0)), radius, 14.0, 0.16);
        let painter = ui.painter();
        if !app.glass_on {
            painter.rect_filled(rect, radius, surface());
        } else {
            dock_glass(app, ui, rect, radius);
        }
    }
    let compact = app.np_open && !app.fullscreen && app.current().is_some()
        && landscape_player_regions(ui.ctx().content_rect()).is_some();
    let mut dock = ui.new_child(
        egui::UiBuilder::new()
            .scope_id(egui::Id::unique("mobile-dock"))
            .max_rect(rect.shrink2(vec2(if compact { 12.0 } else if app.np_open { PAD } else { 10.0 }, 6.0))),
    );
    dock.set_clip_rect(rect);
    dock.spacing_mut().item_spacing.y = 0.0;
    if app.np_open && app.current().is_some() {
        let light = theme::set_mode(ui.ctx(), false);
        dock.multiply_opacity(super::nowplaying::open_progress(app, ui.ctx()));
        let mut controls = |dock: &mut Ui| {
            full_transport(app, dock, compact);
            let panels = egui::ScrollArea::horizontal()
                .scroll_bar_visibility(egui::scroll_area::ScrollBarVisibility::AlwaysHidden)
                .id_salt("mobile-player-panels")
                .show(dock, |ui| {
                    ui.horizontal(|ui| {
                        let tabs=[(NpTab::UpNext,crate::tr!("ui-up-next")),(NpTab::Related,crate::tr!("player-related"))];
                        let rating=quick_rating_video(app).map(super::ratings::mobile_heart_state);
                        // The row uses the same existing glass circles/selected
                        // chips but reserves actual width for the fourth control.
                        let content = rect.width() - 2.0 * if compact { 12.0 } else { PAD };
                        let gap = quick_panel_gap(content, rating.is_some());
                        ui.spacing_mut().item_spacing.x=gap;
                        let (width,comment_fit)=quick_panel_width(
                            content,gap,rating.is_some(),app.show_comments);
                        {
                            let (r, response) = ui.allocate_exact_size(Vec2::splat(HIT), Sense::click());
                            let face = pressed_rect(r, press_in(ui, &response));
                            ui.painter().circle_filled(face.center(), face.width()/2.0, raised());
                            glass_edge(ui, face, face.width()/2.0);
                            widgets::icon_at(ui, face.center(), icon::LIST_MUSIC, 22.0, ink());
                            if widgets::named(response, crate::tr!("nav-playlists")).clicked()
                                && !super::nowplaying::horizontal_swipe_claimed(ui.ctx())
                            {
                                select(app, state, Tab::Library);
                                device_library::open_library(app);
                                ui.ctx().request_repaint();
                            }
                        }
                        for (tab, label) in tabs {
                            let selected = app.np_tab == tab;
                            let response = widgets::chip_exact(ui, label, selected, width);
                            if response.clicked() && !super::nowplaying::horizontal_swipe_claimed(ui.ctx()) {
                                app.np_tab = if selected { NpTab::Art } else { tab };
                            }
                        }
                        // Keep the catalog heart visible before the official rating arrives.
                        // A guest tap is only a sign-in notice; no navigation or OAuth.
                        if let Some(rating)=rating {
                            // One real click widget owns the slot, just like
                            // Playlist and Related; its response drives the
                            // press spring and the one release action.
                            let (r,response)=ui.allocate_exact_size(Vec2::splat(HIT),Sense::click());
                            let clicked = super::ratings::mobile_heart_response(ui,r,
                                response,rating,accent(app),true);
                            if clicked && !super::nowplaying::horizontal_swipe_claimed(ui.ctx()) {
                                let tap=rating.tap(crate::native_google::busy());
                                if let Some(msg)=tap.notice(){app.toast(msg);}
                                else if let super::ratings::MobileHeartTap::Toggle(like)=tap {
                                    if let Some(action)=app.heard_like_action(like) {app.actions.push(action);}
                                }
                                ui.ctx().request_repaint();
                            }
                        }
                        if app.show_comments {
                            let tab=NpTab::Comments;
                            let selected=app.np_tab==tab;
                            let response=if comment_fit {
                                widgets::chip_exact(ui,crate::tr!("player-comments"),selected,width)
                            }else{
                                widgets::chip_at_least(ui,crate::tr!("player-comments"),selected,80.0)
                            };
                            if response.clicked()&&!super::nowplaying::horizontal_swipe_claimed(ui.ctx()){
                                app.np_tab=if selected{NpTab::Art}else{tab};
                            }
                        }
                    });
                });
            if panels.content_size.x > panels.inner_rect.width() + 1.0 {
                super::nowplaying::exclude_player_swipe(ui.ctx(),
                    super::nowplaying::PlayerSwipeExclusion::ScrollRail, panels.inner_rect);
            }
        };
        if compact && rect.height() < 246.0 {
            // Exceptionally short split windows keep every control reachable.
            egui::ScrollArea::vertical().id_salt("landscape-transport")
                .auto_shrink([false, false]).show_native(&mut dock, |ui| controls(ui));
        } else {
            controls(&mut dock);
        }
        theme::set_mode(ui.ctx(), light);
        return;
    }
    let nav_top = dock_motion::nav_top(rect.bottom(), rect.top());
    let playback_clip = rect.with_max_y(nav_top).intersect(dock.clip_rect());
    if let Some(track) = app.current().cloned().filter(|_| presence > 0.0 && playback_clip.is_positive()) {
        let mut dock = dock.new_child(egui::UiBuilder::new()
            .scope_id(egui::Id::unique("mobile-mini-live"))
            .max_rect(rect.shrink2(vec2(10.0, 6.0))));
        dock.set_clip_rect(playback_clip);
        dock.multiply_opacity(presence);
        // The live player is only tappable once its whole 56pt control row fits.
        if playback_clip.height() < 62.0 { dock.disable(); }
        let first = paint_index(&dock);
        let top = Rect::from_min_size(dock.cursor().min, vec2(dock.available_width(), 56.0));
        // Keep previous/play/next/close reachable even on 320pt phones.
        // A room owns its playback: don't offer a local stop within a Jam.
        let can_close = !app.jam.active();
        let compact = top.width() < 342.0;
        let skip_width = if compact { 44.0 } else { HIT };
        let play_width = if compact { 44.0 } else { HIT };
        let extra = if can_close { skip_width + 2.0 } else { 0.0 };
        let controls_width = 2.0 * skip_width + play_width + 4.0 + extra;
        let controls_left = top.right() - controls_width;
        let click = widgets::named(
            dock.interact(
                top.with_max_x(controls_left - 2.0),
                dock.scope_id().with("open-player"),
                Sense::click(),
            ),
            &format!("{}: {}", crate::tr!("mobile-now-playing"), track.title),
        );
        if click.clicked() {
            app.np_tab = NpTab::Art;
            app.actions.push(Action::OpenNowPlaying(true));
        }
        let cover = mini_cover(top, can_close);
        let cover_side = cover.width();
        let screen = ui.ctx().content_rect();
        ui.ctx().data_mut(|d| d.insert_temp(egui::Id::unique("mobile-mini-disc-rect"), (screen, cover)));
        let shape = app.look().cover.shape;
        let now = ui.input(|i| i.time);
        let angle = super::nowplaying::record_angle(
            app,
            &dock,
            now,
            app.mobile_record || shape == crate::preset::Shape::Record,
        );
        if app.mobile_record {
            if !super::nowplaying::mobile_disc_morph_active(app, ui.ctx()) {
                optical_disc(
                &dock,
                cover.center(),
                cover_side / 2.0,
                &track,
                angle,
                Color32::WHITE,
                160,
                );
            }
        } else if shape == crate::preset::Shape::Rounded {
            widgets::paint_cover(&dock, cover, &track.thumbs, 14.0, 1.0);
        } else {
            widgets::paint_mobile_disc(
                &dock,
                cover.center(),
                cover_side / 2.0,
                &track,
                angle,
                Color32::WHITE,
                160,
            );
        }
        let text = pos2(cover.right() + if cover_side < 46.0 { 6.0 } else if cover_side < 52.0 { 9.0 } else { 11.0 }, top.top() + 10.0);
        let width = (controls_left - 8.0 - text.x).max(1.0);
        let artist = track.artist_line();
        let labels = track_visual::blend(&dock, "mini-caption", &track.id,
            Some((&track.title, &artist)), false);
        let title_slot = Rect::from_min_size(text, vec2(width, 0.0));
        let artist_at = text + vec2(0.0, 22.0);
        let artist_slot = Rect::from_min_size(artist_at, vec2(width, 0.0));
        let title_font = theme::semibold(15.0);
        let artist_font = theme::regular(13.0);
        let title_color = labels.label(&dock, true, &track.title, title_slot, Align::Min,
            title_font.clone(), ink());
        let artist_color = labels.label(&dock, false, &artist, artist_slot, Align::Min,
            artist_font.clone(), secondary());
        super::nowplaying::mobile_song_title(
            &dock, &track, title_slot, Align::Min, title_font, title_color, now,
        );
        widgets::text_at(&dock, artist_at, &artist, artist_font, artist_color, width);
        let mut controls = dock.new_child(
            egui::UiBuilder::new()
                .max_rect(top.with_min_x(controls_left))
                .layout(Layout::left_to_right(Align::Center)),
        );
        controls.spacing_mut().item_spacing.x = 2.0;
        if button_width(
            &mut controls,
            icon::SKIP_BACK,
            crate::tr!("mobile-previous"),
            false,
            skip_width,
        )
        .clicked()
        {
            app.user_prev();
        }
        play_button(app, &mut controls, play_width);
        if button_width(
            &mut controls,
            icon::SKIP_FORWARD,
            crate::tr!("mobile-next"),
            false,
            skip_width,
        )
        .clicked()
        {
            app.user_next();
        }
        if can_close && button_width(
            &mut controls,
            icon::X,
            crate::tr!("mobile-stop-close"),
            false,
            skip_width,
        ).clicked() {
            app.actions.push(Action::CloseMobilePlayback);
        }
        // Keep the progress rail with its track, not with the tab that sits below it.
        let line = Rect::from_min_size(
            pos2(text.x, top.bottom() + 5.0),
            vec2(top.right() - text.x - 6.0, 3.0),
        );
        progress(app, &mut dock, line);
        if !theme::anim_off() {
            let shapes = visible_page_paint(&dock, first, playback_clip);
            let origin = rect.top();
            dock.ctx().data_mut(|d| {
                if let Some(mut presentation) = d.get_temp::<DockPresentation>(dock_presentation_id()) {
                    presentation.snapshot = Some(DockPaint { shapes, origin, presence });
                    d.insert_temp(dock_presentation_id(), presentation);
                }
            });
        }
    } else if app.current().is_none() && presence > 0.0 {
        paint_mini_exit(&dock, playback_clip, rect.top(), presence);
    }
    // Always the same navigation rectangle and scope. Its hit targets do not
    // move as the glass grows/shrinks, and the removed mini row never owns input.
    let nav_rect = Rect::from_min_max(pos2(rect.left() + 10.0, nav_top),
        pos2((rect.right() - 10.0).max(rect.left() + 10.0), rect.bottom()));
    let mut dock = dock.new_child(egui::UiBuilder::new()
        .scope_id(egui::Id::unique("mobile-nav-controls"))
        .max_rect(nav_rect));
    dock.set_clip_rect(rect.intersect(nav_rect));
    dock.spacing_mut().item_spacing.y = 0.0;
    let tab_height = 54.0_f32.min(nav_rect.height());
    let width = dock.available_width() / 4.0;
    let slot = lens_slot(&dock, "phone-nav-slot", state.tab as u8 as f32);
    dock.horizontal(|ui| {
        ui.spacing_mut().item_spacing.x = 0.0;
        for (tab, glyph, label) in [
            (Tab::Home, icon::HOUSE, crate::tr!("mobile-home")),
            (Tab::Explore, icon::COMPASS, crate::tr!("mobile-explore")),
            (Tab::Search, icon::SEARCH, crate::tr!("mobile-search")),
            (
                Tab::Library,
                icon::LIBRARY,
                crate::tr!("mobile-library-tab"),
            ),
        ] {
            let (r, response) = ui.allocate_exact_size(vec2(width, tab_height), Sense::click());
            let response = widgets::named(response, label);
            let selected = state.tab == tab && !state.tools;
            response.widget_info(|| {
                egui::WidgetInfo::selected(egui::Role::Button, true, selected, label)
            });
            let emphasis = if state.tools { 0.0 } else { 1.0 - (slot - tab as u8 as f32).abs().min(1.0) };
            let color = theme::lerp_color(secondary(), ink(), emphasis);
            // Paint once behind all the fixed tap targets.
            if tab == Tab::Home && !state.tools {
                let lens = r.translate(vec2(slot * width, 0.0)).shrink2(vec2(3.0, 0.0));
                ui.painter()
                    .rect_filled(lens, 22.0, theme::with_alpha(accent(app), 0.22));
                ui.painter()
                    .rect_filled(lens, 22.0, theme::glass_panel(0.08));
                glass_edge(ui, lens, 22.0);
            }
            let t = press_in(ui, &response);
            widgets::icon_at(ui, r.center_top() + vec2(0.0, 17.0 + t), glyph, 22.0 * (1.0 - 0.04 * t), color);
            ui.painter().text(
                r.center_top() + vec2(0.0, 34.0 + t),
                Align2::CENTER_TOP,
                label,
                theme::semibold(12.0),
                color,
            );
            if response.clicked() {
                select(app, state, tab);
                ui.ctx().request_repaint();
            }
        }
    });
}

/// The print turns with playback; light on the polycarbonate stays in screen space.
pub(super) fn optical_disc(
    ui: &Ui,
    center: egui::Pos2,
    radius: f32,
    track: &Track,
    angle: f32,
    tint: Color32,
    px: u32,
) {
    if radius < 1.0
        || !ui.is_rect_visible(Rect::from_center_size(center, Vec2::splat(radius * 2.0)))
    {
        return;
    }
    widgets::paint_mobile_disc(ui, center, radius, track, angle, tint, px);

    let segments = if radius < 48.0 { 48 } else { 128 };
    let mut film = egui::Mesh::default();
    // Pressed center, frosted hub, clear diffraction ring, printed face, silver rim.
    for i in 0..=segments {
        let dir = Vec2::angled(i as f32 * std::f32::consts::TAU / segments as f32);
        let key = (-0.50 * dir.x - 0.86 * dir.y).clamp(-1.0, 1.0);
        let glint = key.abs().powi(12);
        let well = (213.0 - 19.0 * key) as u8;
        let silver = (188.0 + 56.0 * glint) as u8;
        let prism = if dir.x * dir.y > 0.0 {
            [177, 203, 252]
        } else {
            [244, 223, 163]
        };
        let fringe = Color32::from_rgba_unmultiplied(
            prism[0],
            prism[1],
            prism[2],
            (89.0 + 64.0 * glint) as u8,
        );
        let bands = [
            (0.0, Color32::from_rgb(222, 232, 237)),
            (
                0.149,
                Color32::from_rgb(well, well.saturating_add(8), well.saturating_add(14)),
            ),
            (0.161, Color32::from_rgb(204, 214, 222)),
            (0.174, Color32::from_rgb(228, 237, 241)),
            (0.306, Color32::from_rgba_unmultiplied(236, 244, 248, 248)),
            (super::mobile_disc_touch::HUB_RADIUS, Color32::from_rgba_unmultiplied(224, 233, 240, 239)),
            (0.321, fringe),
            (0.371, fringe),
            (0.374, Color32::from_white_alpha((3.0 + glint * 20.0) as u8)),
            (0.978, Color32::from_white_alpha((5.0 + glint * 25.0) as u8)),
            (0.980, Color32::from_rgba_unmultiplied(105, 111, 119, 216)),
            (
                0.989,
                Color32::from_rgb(silver, silver.saturating_add(4), silver.saturating_add(9)),
            ),
            (0.997, fringe),
        ];
        let n = bands.len() as u32;
        for (r, color) in bands {
            film.colored_vertex(center + dir * (radius * r), color);
        }
        if i > 0 {
            let start = (i - 1) * n;
            for j in start..start + n - 1 {
                film.add_triangle(j, j + 1, j + n);
                film.add_triangle(j + 1, j + n + 1, j + n);
            }
        }
    }
    ui.painter().add(egui::Shape::mesh(film));
}

pub(super) fn player_tabs(app: &mut App, ui: &mut Ui, header: Rect) {
    let width = (header.width() - 102.0).clamp(120.0, 236.0);
    let hit = Rect::from_center_size(header.center(), vec2(width, HIT));
    let frame = hit.shrink2(vec2(0.0, 2.0));
    ui.painter().rect_filled(frame, 22.0, raised());
    glass_edge(ui, frame, 22.0);
    let art = if app.mobile_record {
        crate::tr!("mobile-disc")
    } else {
        crate::tr!("mobile-art")
    };
    if matches!(app.np_tab, NpTab::Art | NpTab::Lyrics) {
        let slot = lens_slot(
            ui,
            "phone-player-slot",
            u8::from(app.np_tab == NpTab::Lyrics) as f32,
        );
        let lens = Rect::from_min_size(
            hit.min + vec2(slot * width * 0.5, 0.0),
            vec2(width * 0.5, HIT),
        )
        .shrink2(vec2(4.0, 5.0));
        ui.painter().rect_filled(lens, 19.0, theme::glass(0.18));
        glass_edge(ui, lens, 19.0);
    }
    for (i, (tab, label)) in [
        (NpTab::Art, art),
        (NpTab::Lyrics, crate::tr!("mobile-karaoke")),
    ]
    .into_iter()
    .enumerate()
    {
        let rect = Rect::from_min_size(
            hit.min + vec2(i as f32 * width * 0.5, 0.0),
            vec2(width * 0.5, HIT),
        );
        let response = ui.interact(
            rect,
            ui.scope_id().with(("phone-player-mode", i)),
            Sense::click(),
        );
        let selected = app.np_tab == tab;
        response
            .widget_info(|| egui::WidgetInfo::selected(egui::Role::Button, true, selected, label));
        let g = widgets::galley(
            ui,
            label,
            theme::semibold(15.0),
            if selected { ink() } else { secondary() },
            rect.width() - 10.0,
        );
        let t = press_in(ui, &response);
        ui.painter()
            .galley(rect.center() - g.size() * 0.5 + vec2(0.0, t), g, ink());
        if response.clicked() && !super::nowplaying::horizontal_swipe_claimed(ui.ctx()) {
            app.np_tab = tab;
        }
    }
}

fn playback_clock(app: &App) -> (f32, f32) {
    let total = app
        .audio
        .status
        .duration()
        .map(|d| d.as_secs_f32())
        .or_else(|| app.current()?.duration.map(|d| d as f32))
        .unwrap_or_default();
    let at = app
        .mobile_pending_position()
        .unwrap_or_else(|| app.audio.status.position_smooth());
    (super::playback::mobile_display_elapsed(at, total), total)
}

/// Touch screens have no secondary click on the seek bar. Mark the displayed
/// point instead, using the same loop actions as the desktop seek menu.
pub(super) fn loop_options(app: &mut App, ui: &mut Ui) {
    let (at, total) = playback_clock(app);
    if total <= 0.0 || app.jam.guest() || app.buffering {
        return;
    }
    if widgets::menu_action(ui, Some(icon::REPEAT), crate::tr!("ui-loop-start")) {
        app.actions.push(Action::LoopStart(at));
    }
    if widgets::menu_action(ui, Some(icon::REPEAT), crate::tr!("ui-loop-end")) {
        app.actions.push(Action::LoopEnd(at));
    }
    if app.ab_loop().is_some()
        && widgets::menu_action(ui, Some(icon::X), crate::tr!("ui-loop-stop"))
    {
        app.actions.push(Action::LoopClear);
    }
    widgets::menu_divider(ui);
}

fn progress(app: &App, ui: &mut Ui, rect: Rect) {
    let (at, duration) = playback_clock(app);
    let fraction = if duration > 0.0 { at / duration } else { 0.0 };
    let appearance = track_visual::blend(ui, "mini-rail", app.current_id().unwrap_or(""), None, false);
    let opacity = ui.opacity();
    ui.multiply_opacity(appearance.rail_alpha());
    shell::progress_line(app, ui, rect, fraction, 2.0);
    ui.set_opacity(opacity);
}

/// Crossfade only the digits that changed. A single fixed slot per digit keeps
/// the minute and colon motionless even in a proportional theme font.
fn elapsed(ui: &mut Ui, track: Option<&str>, seconds: u32, scrubbing: bool) {
    let id = ui.scope_id().with(("phone-elapsed", track));
    let now = ui.input(|i| i.time);
    let duration = theme::secs(0.65);
    let (old, mix) = ui.data_mut(|d| {
        let (current, previous, start) =
            d.get_temp_mut_or_insert_with(id, || (seconds, seconds, now));
        if scrubbing || theme::anim_off() {
            *previous = seconds;
            *current = seconds;
        } else if *current != seconds {
            // A seek, restart or jump across a suspended frame should snap.
            *previous = if current.checked_add(1) == Some(seconds) {
                *current
            } else {
                seconds
            };
            *current = seconds;
            *start = now;
        }
        let mix = if *previous == seconds {
            1.0
        } else {
            theme::ease_in_out(((now - *start) / duration) as f32)
        };
        (*previous, mix)
    });
    if mix < 1.0 {
        ui.ctx().request_repaint();
    }
    let text = super::fmt_time(seconds);
    let before = super::fmt_time(old);
    let font = theme::semibold(12.5);
    let digit = ui
        .painter()
        .layout_no_wrap("0".to_owned(), font.clone(), secondary())
        .size()
        .x
        .ceil();
    let width = digit * (text.len() - 1) as f32 + digit * 0.6;
    let (rect, response) = ui.allocate_exact_size(vec2(width, 16.0), Sense::hover());
    response.widget_info(|| egui::WidgetInfo::labeled(egui::Role::Label, true, &text));
    let mut x = rect.left();
    for (i, ch) in text.bytes().enumerate() {
        let advance = if ch == b':' { digit * 0.6 } else { digit };
        let center = pos2(x + advance * 0.5, rect.center().y);
        let draw = |value: u8, alpha: f32| {
            ui.painter().text(
                center,
                Align2::CENTER_CENTER,
                value as char,
                font.clone(),
                theme::with_alpha(secondary(), alpha),
            );
        };
        if mix < 1.0 && before.len() == text.len() && before.as_bytes()[i] != ch {
            draw(before.as_bytes()[i], 1.0 - mix);
            draw(ch, mix);
        } else {
            draw(ch, 1.0);
        }
        x += advance;
    }
}

fn transport_toggle(ui: &mut Ui, glyph: char, label: &str, on: bool, accent: Color32) -> Response {
    // Unlike navigation tabs, these toggles are just a glyph and a small state
    // indicator. Keep the 48pt touch target without painting a square behind it.
    let (rect, response) = ui.allocate_exact_size(Vec2::splat(HIT), Sense::click());
    let response = widgets::named(response, label);
    let press = press_in(ui, &response);
    response.widget_info(|| egui::WidgetInfo::selected(egui::Role::Button, true, on, label));
    let t = if theme::anim_off() {
        u8::from(on) as f32
    } else {
        theme::anim_bool_soft(ui.ctx(), response.id.with("dot"), on, 0.38)
    };
    let now = ui.input(|i| i.time);
    let (old, mix) = ui.data_mut(|d| {
        let (current, previous, since) = d.get_temp_mut_or_insert_with(
            response.id.with("transport-state-icon"), || (glyph, glyph, now),
        );
        if theme::anim_off() {
            *current = glyph;
            *previous = glyph;
        } else if *current != glyph {
            *previous = *current;
            *current = glyph;
            *since = now;
        }
        let mix = if *previous == glyph { 1.0 } else {
            theme::ease_in_out(((now - *since) / theme::secs(0.42)) as f32)
        };
        (*previous, mix)
    });
    if mix < 1.0 { ui.ctx().request_repaint(); }
    let color = theme::lerp_color(ink(), accent, t);
    for (icon, opacity) in [(old, 1.0 - mix), (glyph, mix)] {
        if opacity > 0.001 {
            widgets::icon_at(ui, rect.center() + vec2(0.0, press), icon,
                23.0 * (1.0 - 0.04 * press), theme::with_alpha(color, opacity));
        }
    }
    if t > 0.0 {
        ui.painter().circle_filled(
            response.rect.center() + vec2(0.0, 17.0 + press),
            2.0 * (1.0 - 0.04 * press),
            theme::with_alpha(accent, t),
        );
    }
    response
}

/// Phone shuffle uses existing queue entries only; Balanced has a distinct
/// spark mark in addition to the normal active dot.
pub(super) fn shuffle_mode_label(mode: super::queue::MobileShuffle) -> &'static str {
    use super::queue::MobileShuffle::*;
    match mode {
        Off => crate::tr!("mobile-shuffle-mode-off"),
        Random => crate::tr!("mobile-shuffle-mode-random"),
        Balanced => crate::tr!("mobile-shuffle-mode-balanced"),
    }
}

fn shuffle_toggle(app: &mut App, ui: &mut Ui) {
    use super::queue::MobileShuffle;
    let mode = app.queue.mobile_shuffle();
    let enabled = !app.jam.active();
    let color = accent(app);
    let response = ui.add_enabled_ui(enabled, |ui| {
        transport_toggle(
            ui, icon::SHUFFLE, shuffle_mode_label(mode), mode != MobileShuffle::Off, color,
        )
    }).inner.on_hover_text(if enabled {
        crate::tr!("mobile-shuffle-mode-desc")
    } else {
        crate::tr!("mobile-shuffle-jam-note")
    });
    let balanced = mode == MobileShuffle::Balanced;
    let t = if theme::anim_off() { u8::from(balanced) as f32 }
        else { theme::anim_bool_soft(ui.ctx(), response.id.with("balanced-spark"), balanced, 0.38) };
    if t > 0.001 {
        widgets::icon_at(ui, response.rect.center() + vec2(12.0, -12.0),
            icon::SPARKLES, 10.0, theme::with_alpha(color, t * if enabled { 1.0 } else { 0.4 }));
    }
    if response.clicked() && enabled && !super::nowplaying::horizontal_swipe_claimed(ui.ctx()) {
        app.toggle_shuffle();
    }
}

/// Egui can rerun a frame to resolve layout. One touch release still means one seek.
fn commit_touch_seek(app: &mut App, ui: &Ui, id: egui::Id, at: f32) {
    let frame = ui.ctx().cumulative_frame_nr();
    let repeated = ui.data_mut(|d| {
        let id = id.with("mobile-seek-commit-frame");
        let last = d.get_temp::<u64>(id);
        d.insert_temp(id, frame);
        last == Some(frame)
    });
    if !repeated {
        app.actions.push(Action::Seek(at));
    }
}

// The native platform honours its own haptic setting; no ignore-setting flag.
fn seek_lock_haptic() {
    #[cfg(target_os = "ios")]
    {
        unsafe extern "C" { fn ytm_seek_haptic(); }
        unsafe { ytm_seek_haptic(); }
    }
    #[cfg(target_os = "android")]
    {
        let _ = crate::android_insets::with_activity(|env, a| {
            env.call_method(a, "seekHaptic", "()V", &[])?;
            Ok(())
        });
    }
}

#[derive(Clone, Copy)]
struct SeekTouchFrame {
    touch: super::mobile_seek_touch::SeekTouch,
    generation: u64,
    frame: u64,
}

/// The thumb alone reacts to the already computed audio spectrum. Its outline
/// and touch position never change as the bars move.
fn seek_waveform(app: &App, ui: &Ui, center: egui::Pos2, color: Color32) {
    let live = app.audio.status.started(app.generation) && !app.buffering && !theme::anim_off();
    let spectrum = app.audio.status.spectrum();
    let time = ui.input(|i| i.time % 1000.0) as f32;
    for (i, rest) in [4.0, 8.0, 13.0, 7.0, 4.0].into_iter().enumerate() {
        let height = if live {
            // Fold all bands into five columns. A traveling crest keeps even a
            // sustained note legible at thumb size, while energy drives its reach.
            let band = &spectrum[i * spectrum.len() / 5..(i + 1) * spectrum.len() / 5];
            let energy = band.iter().copied().fold(0.0, f32::max).clamp(0.0, 1.0);
            let crest = (time * 10.0 - i as f32 * 1.45).sin() * 0.5 + 0.5;
            let range = [7.0, 11.0, 13.0, 11.0, 7.0][i];
            3.0 + range * (0.54 * crest + 0.46 * energy)
        } else { rest };
        let bar = Rect::from_center_size(center + vec2((i as f32 - 2.0) * 2.9, 0.0), vec2(1.8, height));
        ui.painter().rect_filled(bar, 1.0, color);
    }
    if live {
        ui.ctx().request_repaint_after(std::time::Duration::from_millis(33));
    }
}

fn full_transport(app: &mut App, ui: &mut Ui, compact: bool) {
    app.sync_mobile_audio_details();
    let (clock_at, total) = playback_clock(app);
    let mut at = if total > 0.0 {
        app.seek_drag.unwrap_or(clock_at).clamp(0.0, total)
    } else {
        0.0
    };
    ui.spacing_mut().item_spacing.y = 4.0;
    // Keep Slider's keyboard, accessibility and drag handling. Its native handle
    // scales with the hit box, so draw the rail and thumb independently.
    let seek = ui
        .scope(|ui| {
            ui.spacing_mut().interact_size.y = HIT;
            ui.spacing_mut().slider_width = ui.available_width();
            ui.set_opacity(0.0);
            ui.add_enabled(
                total > 0.0,
                egui::Slider::new(&mut at, 0.0..=total.max(0.1))
                    .show_value(false)
                    .smart_aim(false)
                    .handle_shape(egui::style::HandleShape::Rect { aspect_ratio: 0.0 }),
            )
            .accessible_name(crate::tr!("mobile-seek"))
        })
        .inner;
    super::nowplaying::exclude_player_swipe(ui.ctx(),
        super::nowplaying::PlayerSwipeExclusion::Seek, seek.rect);
    use super::mobile_seek_touch::{Mode, SeekTouch};
    let ctx = ui.ctx();
    let frame = ctx.cumulative_frame_nr();
    let now = ui.input(|i| i.time);
    let state_id = seek.id.with("mobile-relative-seek");
    let release_id = seek.id.with("mobile-relative-release");
    let cancelled = ui.input(|i| {
        !i.focused
            || i.key_pressed(egui::Key::Escape)
            || i.events.iter().any(|event| {
                matches!(event, egui::Event::Touch { phase: egui::TouchPhase::Cancel, .. })
            })
    });
    let held = !cancelled
        && seek.is_pointer_button_down_on()
        && ui.input(|i| i.pointer.primary_down() && i.pointer.latest_pos().is_some());
    let released = seek.drag_stopped_by(egui::PointerButton::Primary)
        || seek.clicked_by(egui::PointerButton::Primary);
    let pointer = seek.interact_pointer_pos();
    let mut state = ctx.data(|d| d.get_temp::<SeekTouchFrame>(state_id))
        .filter(|s| s.generation == app.generation && frame.saturating_sub(s.frame) <= 1);
    let native_at = at;
    let mut relative = false;
    let mut active_drag = false;
    let prior_release = ctx.data(|d| d.get_temp::<(u64, f32)>(release_id));
    if total <= 0.0 || cancelled {
        state = None;
        app.seek_drag = None;
        at = clock_at;
    } else if prior_release.is_some_and(|(f, _)| f == frame) {
        // A second layout pass must paint the committed target, not the absolute
        // native slider's under-finger value, and never commit again.
        at = prior_release.unwrap().1;
        state = None;
        app.seek_drag = None;
    } else if held && let Some(p) = pointer {
        let from = ui.input(|i| i.pointer.press_origin()).unwrap_or(p);
        let current = state.get_or_insert_with(|| SeekTouchFrame {
            touch: SeekTouch::new((from.x, from.y), clock_at, seek.rect.width(), total, now),
            generation: app.generation,
            frame,
        });
        current.frame = frame;
        let (preview, locked_now) = current.touch.held((p.x, p.y));
        relative = current.touch.mode == Mode::Relative;
        active_drag = relative;
        at = if current.touch.mode == Mode::Cancelled { clock_at } else { preview };
        app.seek_drag = (current.touch.mode != Mode::Cancelled).then_some(at);
        if locked_now {
            seek_lock_haptic();
            log::debug!("mobile seek: rail pressed");
        }
    } else if released && let Some(p) = pointer {
        let target = match state.take() {
            Some(s) => s.touch.release((p.x, p.y), native_at, now),
            None if seek.clicked_by(egui::PointerButton::Primary) => Some(native_at),
            None => None, // a cancelled/lost drag cannot commit on a later release
        };
        app.seek_drag = None;
        at = target.unwrap_or(clock_at);
        if let Some(target) = target {
            commit_touch_seek(app, ui, seek.id, target);
        }
        ctx.data_mut(|d| d.insert_temp(release_id, (frame, at)));
    } else {
        let was_gesture = state.take().is_some();
        let preview = app.seek_drag.take();
        if seek.changed() && pointer.is_none() && preview.is_none() && !was_gesture {
            // Keyboard and accessibility adjustments retain the native Slider semantics.
            commit_touch_seek(app, ui, seek.id, at);
        } else if preview.is_some() || pointer.is_some() || was_gesture {
            at = clock_at;
        }
    }
    ctx.data_mut(|d| match state {
        Some(s) => { d.insert_temp(state_id, s); }
        None => { d.remove::<SeekTouchFrame>(state_id); }
    });
    let center = seek.rect.center();
    let rail = Rect::from_center_size(
        center,
        vec2(seek.rect.width(), if relative { 7.0 } else if active_drag { 5.0 } else { 3.5 }),
    );
    let fraction = if total > 0.0 {
        (at / total).clamp(0.0, 1.0)
    } else {
        0.0
    };
    // The actual current fraction and the thumb hit target never interpolate
    // between songs. Only the paint eases in, and interaction snaps it crisp.
    let appearance = track_visual::blend(ui, "full-rail", app.current_id().unwrap_or(""), None,
        held || released || seek.changed());
    let opacity = ui.opacity();
    ui.multiply_opacity(appearance.rail_alpha());
    let (progress, knob, edge) = shell::progress_line(app, ui, rail, fraction, 3.0);
    if let Some(wave) = app.mobile_waveform(total) {
        super::mobile_audio_details::paint_waveform(ui, wave, rail, fraction, progress);
    }
    super::ab_loop::paint_loop(app, ui, rail, total, at, 3.0, theme::text());
    if total > 0.0 {
        let x = egui::lerp(rail.x_range(), fraction);
        let thumb = pos2(x, center.y);
        // A compact Vyn mark in the existing thumb, not a second touch target.
        let size = if active_drag { vec2(21.0, 28.0) } else { vec2(19.0, 26.0) };
        let capsule = Rect::from_center_size(thumb, size);
        let radius = size.x * 0.5;
        ui.painter().rect_filled(capsule, radius, knob.to_opaque());
        if let Some(stroke) = edge {
            ui.painter().rect_stroke(capsule, radius, stroke, egui::StrokeKind::Outside);
        }
        seek_waveform(app, ui, thumb, theme::on_fill(knob.to_opaque()));
        if seek.has_focus() && !held {
            ui.painter().rect_stroke(
                capsule.expand(2.0),
                radius + 2.0,
                egui::Stroke::new(1.0, ink()),
                egui::StrokeKind::Outside,
            );
        }
    }
    ui.set_opacity(opacity);
    ui.horizontal(|ui| {
        let shown_at = if total > 0.0 { at } else { clock_at };
        elapsed(
            ui,
            app.current_id(),
            shown_at as u32,
            held || seek.changed(),
        );
        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
            ui.label(
                RichText::new(super::fmt_time(total as u32))
                    .font(theme::semibold(12.5))
                    .color(secondary()),
            );
        });
    });
    let play_size = (ui.available_width() - 4.0 * HIT).clamp(HIT, if compact { 54.0 } else { 68.0 });
    ui.allocate_ui_with_layout(
        vec2(ui.available_width(), play_size),
        Layout::left_to_right(Align::Center),
        |ui| {
            ui.spacing_mut().item_spacing.x =
                ((ui.available_width() - 4.0 * HIT - play_size) / 4.0).max(0.0);
            shuffle_toggle(app, ui);
            if button(ui, icon::SKIP_BACK, crate::tr!("mobile-previous"), false).clicked()
                && !super::nowplaying::horizontal_swipe_claimed(ui.ctx())
            {
                app.user_prev();
            }
            play_button(app, ui, play_size);
            if button(ui, icon::SKIP_FORWARD, crate::tr!("mobile-next"), false).clicked()
                && !super::nowplaying::horizontal_swipe_claimed(ui.ctx())
            {
                app.user_next();
            }
            if transport_toggle(
                ui,
                if app.queue.repeat == Repeat::One {
                    icon::REPEAT_1
                } else {
                    icon::REPEAT
                },
                crate::tr!("mobile-repeat"),
                app.queue.repeat != Repeat::Off,
                accent(app),
            )
            .clicked()
                && !super::nowplaying::horizontal_swipe_claimed(ui.ctx())
                && !app.jam.guest()
            {
                app.queue.repeat = app.queue.repeat.next();
            }
        },
    );
    let (volume, _) = ui.allocate_exact_size(vec2(ui.available_width(), HIT), Sense::hover());
    let center = volume.center().y;
    for (x, glyph) in [
        (volume.left() + 16.0, icon::VOLUME_1),
        (volume.right() - 16.0, icon::VOLUME_2),
    ] {
        widgets::icon_at(ui, pos2(x, center), glyph, 20.0, ink());
    }
    let slider = volume.shrink2(vec2(42.0, 0.0));
    super::nowplaying::exclude_player_swipe(ui.ctx(),
        super::nowplaying::PlayerSwipeExclusion::Volume, slider);
    shell::volume_slider(app, ui, slider, "mobile-volume");
}

/// Widen just a full-page shelf's viewport into the page gutters. Its first
/// and last items retain the same inset, supplied as ScrollArea content margin.
/// Nested or narrower tablet layouts keep their original width.
pub(super) fn full_bleed_rail<R>(
    ui: &mut Ui,
    id: impl std::hash::Hash + std::fmt::Debug,
    add: impl FnOnce(&mut Ui, f32) -> R,
) -> R {
    let bounds = ui.available_rect_before_wrap();
    let full_width = ui.ctx().content_rect().width();
    if (bounds.width() + 2.0 * PAD - full_width).abs() > 2.0 {
        return add(ui, 0.0);
    }
    let rail = bounds.expand2(vec2(PAD, 0.0));
    let mut child = ui.new_child(
        egui::UiBuilder::new()
            .id_salt(("mobile-full-bleed", id))
            .max_rect(rail)
            .layout(Layout::top_down(Align::Min)),
    );
    // Retain the parent page's vertical clip and the active tab slide clip.
    child.set_clip_rect(ui.clip_rect());
    let result = add(&mut child, PAD);
    ui.advance_cursor_after_rect(bounds.with_max_y(child.min_rect().bottom()));
    result
}

pub(super) fn home_rail<R>(
    ui: &mut Ui,
    id: impl Copy + std::hash::Hash + std::fmt::Debug,
    add: impl FnOnce(&mut Ui) -> R,
) -> R {
    full_bleed_rail(ui, id, |ui, padding| {
        widgets::touch_home_rail(ui, id, padding, add)
    })
}

fn pick_home_filter(app: &mut App, selection: Option<(String, String)>) {
    if app.home_loading && app.mobile_home_filter == selection {
        return;
    }
    // Paint the selection on the next UI frame regardless of how long its
    // shelves take. Keep the chip bar, but never label the old mood's cards
    // as if they'd already been loaded for the new mood.
    app.mobile_home_filter = selection;
    app.home_mood = app.mobile_home_filter.is_some();
    if let Some(home) = &mut app.home {
        home.shelves.clear();
        home.picks_expanded = false;
    }
    retry_home_filter(app);
}

fn retry_home_filter(app: &mut App) {
    let params = app.mobile_home_filter.as_ref().map(|(_, params)| params.clone());
    app.request_home(params);
}

fn home_load_error(app: &mut App, ui: &mut Ui) {
    ui.add_space(24.0);
    ui.label(RichText::new(if app.mobile_network.offline() {
        crate::tr!("mobile-offline-retry")
    } else { crate::tr!("mobile-feed-error") }).color(secondary()));
    if widgets::pill(ui, crate::tr!("mobile-retry"), None, true).clicked() {
        retry_home_filter(app);
        ui.ctx().request_repaint();
    }
}

/// While Home is still coasting or springing back, let iOS present at the display's rate.
/// The native ScrollArea owns movement and requests repaint; this never requests an idle frame.
#[cfg(any(target_os = "ios", test))]
fn home_scroll_full_rate(velocity_y: f32, overscroll_y: f32) -> bool {
    velocity_y.abs() > 1.0 || overscroll_y.abs() > 0.5
}

#[cfg(test)]
#[test]
fn home_coast_needs_full_rate_only_while_moving() {
    assert!(!home_scroll_full_rate(0.0, 0.0));
    assert!(!home_scroll_full_rate(0.8, 0.4));
    assert!(home_scroll_full_rate(1200.0, 0.0));
    assert!(home_scroll_full_rate(-1200.0, 0.0));
    assert!(home_scroll_full_rate(0.0, -15.0));
    assert!(home_scroll_full_rate(0.0, 15.0));
}

/// A slightly longer iOS Home fling. Change only decay, not finger tracking or the edge spring.
#[cfg(any(target_os = "ios", test))]
fn ios_home_vertical_kinetic(mut style: egui::style::KineticScrollStyle) -> egui::style::KineticScrollStyle {
    if style.decay_time > 0.0 {
        style.decay_time = 0.65;
    }
    style
}

#[cfg(test)]
#[test]
fn ios_home_vertical_coast_keeps_edge_and_stop_style() {
    let baseline = egui::style::KineticScrollStyle::default();
    let changed = ios_home_vertical_kinetic(baseline);
    assert!((baseline.decay_time - 0.5).abs() < 0.001);
    assert!((changed.decay_time - 0.65).abs() < 0.001);
    assert_eq!(baseline.stop_distance, changed.stop_distance);
    assert_eq!(baseline.rubber_band, changed.rubber_band);
    let disabled = egui::style::KineticScrollStyle { decay_time: 0.0, rubber_band: false, ..baseline };
    assert_eq!(ios_home_vertical_kinetic(disabled).decay_time, 0.0);
    assert!(!ios_home_vertical_kinetic(disabled).rubber_band);
    // egui integrates exponential velocity decay exactly, coast = v0 × tau.
    let v = 1200.0;
    assert!((v * baseline.decay_time - 600.0).abs() < 0.01);
    assert!((v * changed.decay_time - 780.0).abs() < 0.01);
}

fn home(app: &mut App, ui: &mut Ui, now: f64) {
    let [top, reserve] = app.page_insets;
    let _native_parent = widgets::native_scroll_parent(ui, "mobile-home");
    #[cfg(target_os = "ios")]
    let original_kinetic = ui.spacing().scroll.kinetic;
    #[cfg(target_os = "ios")]
    { ui.spacing_mut().scroll.kinetic = ios_home_vertical_kinetic(original_kinetic); }
    let output = egui::ScrollArea::vertical()
        .id_salt("mobile-home")
        .content_margin(egui::Margin::symmetric(PAD as i8, 0))
        .auto_shrink(false)
        .show_native(ui, |ui| {
            // ScrollArea::begin already captured the outer vertical physics. Restore the
            // child style before any nested horizontal rails are constructed.
            #[cfg(target_os = "ios")]
            { ui.spacing_mut().scroll.kinetic = original_kinetic; }
            ui.spacing_mut().item_spacing.y = 2.0;
            ui.set_max_width(ui.available_width());
            ui.add_space(top);
            title(ui, crate::tr!("mobile-discovery-title"));
            let home = app
                .home
                .as_ref()
                .map(|h| (h.chips.clone(), h.shelves.clone()));
            if let Some((chips, mut shelves)) = home {
                home_rail(ui, "mobile-home-moods", |ui| {
                        ui.horizontal(|ui| {
                            if widgets::chip(ui, crate::tr!("mobile-for-you"), !app.home_mood)
                                .clicked()
                            {
                                pick_home_filter(app, None);
                                ui.ctx().request_repaint();
                            }
                            for chip in chips {
                                if ui.push_id(&chip.title, |ui| widgets::chip(ui, &chip.title, chip.selected)).inner.clicked() {
                                    let selection = if chip.selected {
                                        None
                                    } else {
                                        chip.params.map(|params| (chip.title, params))
                                    };
                                    pick_home_filter(app, selection);
                                    ui.ctx().request_repaint();
                                }
                            }
                        });
                    });
                // The tap itself may have cleared the old feed. Check the
                // live state, not the cloned shelves from the start of layout.
                if app.home_loading && app.home.as_ref().is_some_and(|h| h.shelves.is_empty()) {
                    home_skeleton(ui, false);
                    ui.add_space(24.0 + reserve);
                    return;
                }
                if app.mobile_home_failed && shelves.is_empty() {
                    home_load_error(app, ui);
                    ui.add_space(24.0 + reserve);
                    return;
                }
                let rows = pages::Rows::new(app, now);
                let mut shown_music = false;
                let picks = crate::model::quick_picks(&shelves, app.locale.hl);
                let mut order: Vec<_> = (0..shelves.len())
                    .filter(|&i| !app.hidden_home.contains(&shelves[i].title))
                    .collect();
                // Keep server indices for pagination, even when a song shelf moves to the front.
                if let Some(first) = order
                    .iter()
                    .position(|&i| matches!(shelves[i].kind, ShelfKind::Songs { .. }))
                {
                    order[..=first].rotate_right(1);
                }
                for i in order {
                    let shelf = &mut shelves[i];
                    let (play, seed) = match &mut shelf.kind {
                        ShelfKind::Songs {
                            tracks, episodes, ..
                        } => {
                            let seed = (picks == Some(i))
                                .then(|| tracks.last())
                                .flatten()
                                .map(|t| t.id.clone());
                            tracks.retain(|t| rows.shows(t));
                            if tracks.is_empty() {
                                continue;
                            }
                            (
                                (!*episodes && !tracks.is_empty()).then_some(tracks.as_slice()),
                                seed,
                            )
                        }
                        ShelfKind::Cards(cards) => {
                            cards.retain(
                                |c| !matches!(&c.target, Target::Song(t) if !rows.shows(t)),
                            );
                            if cards.is_empty() {
                                continue;
                            }
                            (None, None)
                        }
                    };
                    shown_music = true;
                    ui.push_id(("mobile-home-section", i, &shelf.title), |ui| {
                        home_heading(app, ui, &shelf.title, play, seed);
                    });
                    match &shelf.kind {
                        ShelfKind::Songs { tracks, .. } => {
                            let column_width = if ui.ctx().content_rect().width() >= 600.0 {
                                ui.available_width().min(440.0)
                            } else {
                                ui.available_width()
                            };
                            home_rail(ui, ("mobile-song-shelf", i), |ui| {
                                    ui.horizontal_top(|ui| {
                                        for chunk in tracks.chunks(4) {
                                            ui.allocate_ui_with_layout(
                                                vec2(column_width, 262.0),
                                                Layout::top_down(Align::Min),
                                                |ui| {
                                                    for track in chunk {
                                                        track_row(app, ui, &rows, track);
                                                    }
                                                },
                                            );
                                        }
                                    });
                                });
                        }
                        ShelfKind::Cards(cards) => {
                            if (shelf.speed_dial || shelf.own) && app.logged_in {
                                listen_again_actions(app, ui, shelf.listen_again_params.clone(), cards);
                            }
                            card_shelf(app, ui, &rows, cards, i);
                        }
                    }
                }
                if !shown_music {
                    if app.home_loading { home_skeleton(ui, false); }
                    else { empty_state(ui, reserve, icon::MUSIC, crate::tr!("nav-empty")); }
                }
            } else if app.home_loading {
                home_skeleton(ui, true);
            } else {
                home_load_error(app, ui);
            }
            ui.add_space(24.0 + reserve);
        });
    #[cfg(target_os = "ios")]
    { ui.spacing_mut().scroll.kinetic = original_kinetic; }
    app.page_scrolled = output.state.clamped_offset().y;
    #[cfg(target_os = "ios")]
    {
        app.full_rate_frame |= !app.window_hidden
            && home_scroll_full_rate(output.state.velocity().y, output.state.overscroll().y);
    }
    if pull_refresh::observe(app, ui, &output) {
        return;
    }
    let remaining =
        output.content_size.y - app.page_scrolled - output.inner_rect.height();
    if let Some(home) = &mut app.home {
        if home.loading_more.is_some_and(|at| now - at > 20.0) {
            home.loading_more = None;
        }
        if remaining < 600.0
            && !app.home_loading
            && home.loading_more.is_none()
            && let Some(token) = home.continuation.clone()
        {
            home.loading_more = Some(now);
            app.backend
                .request_load(crate::backend::Req::HomeMore(token, app.home_videos), app.home_load);
        }
    }
}

fn listen_again_actions(app: &mut App, ui: &mut Ui, params: Option<String>, cards: &[Card]) {
    ui.horizontal_wrapped(|ui| {
        if cards.iter().any(|c| matches!(c.target, Target::Song(_)))
            && widgets::pill(ui, crate::tr!("ui-shuffle"), Some(icon::SHUFFLE), false).clicked()
        {
            let songs = cards.iter().filter_map(|c| match &c.target {
                Target::Song(t) => Some(t.clone()),
                _ => None,
            }).collect();
            app.actions.push(Action::Shuffle(songs));
        }
        if widgets::pill(ui, crate::tr!("nav-history"), None, false).clicked() {
            app.actions.push(Action::Go(Page::Library(LibTab::History)));
        }
        if widgets::pill(ui, crate::tr!("nav-show-all"), None, false).clicked() {
            app.actions.push(Action::Go(Page::ListenAgain(params)));
        }
    });
    ui.add_space(8.0);
}

/// Match the first feed layout without covering the restored player or navigation.
fn home_skeleton(ui: &mut Ui, include_chips: bool) {
    let w = ui.available_width();
    let side = ((w - 12.0) / 2.12).clamp(128.0, 180.0);
    let skip = if include_chips { 0.0 } else { 58.0 };
    let (rect, response) = ui.allocate_exact_size(vec2(w, 428.0 + side - skip), Sense::hover());
    response.widget_info(|| {
        egui::WidgetInfo::labeled(egui::Role::Label, true, crate::tr!("mobile-loading"))
    });
    // A loading feed should breathe gently, not look frozen. One shared clock
    // keeps all blocks coherent, quantized to 20 fps even while other UI repaints.
    let visible = ui.is_rect_visible(rect);
    let animate = visible && !theme::anim_off();
    if animate {
        ui.ctx().request_repaint_after(std::time::Duration::from_millis(50));
    }
    let pulse = if animate {
        let now = ui.input(|i| i.time);
        let time = (now * 20.0).floor() / 20.0;
        (1.0 + 0.12 * (time * std::f64::consts::TAU / 1.6).sin()) as f32
    } else { 1.0 };
    let painter = ui.painter_at(rect);
    let block = |x, y, width, height, radius, opacity: f32| {
        painter.rect_filled(
            Rect::from_min_size(rect.min + vec2(x, y - skip), vec2(width, height)),
            radius,
            theme::with_alpha(ink(), (opacity * pulse).clamp(0.0, 1.0)),
        );
    };
    if include_chips {
        let mut x = 0.0;
        for width in [72.0, 94.0, 86.0, 98.0] {
            block(x, 7.0, width, 34.0, 17, 0.18);
            x += width + 8.0;
        }
    }
    block(0.0, 71.0, w * 0.45, 16.0, 5, 0.20);
    for (i, title_width) in [0.77, 0.54, 0.68, 0.60].into_iter().enumerate() {
        let y = 108.0 + 66.0 * i as f32;
        let width = (w - 74.0).max(0.0);
        block(0.0, y, 50.0, 50.0, 9, 0.17);
        block(62.0, y + 8.0, width * title_width, 11.0, 4, 0.18);
        block(62.0, y + 29.0, width * title_width * 0.60, 8.0, 4, 0.10);
    }
    block(0.0, 386.0, w * 0.60, 16.0, 5, 0.20);
    for i in 0..3 {
        block(i as f32 * (side + 14.0), 428.0, side, side, 13, 0.15);
    }
}

fn home_heading(
    app: &mut App,
    ui: &mut Ui,
    title: &str,
    play: Option<&[Track]>,
    seed: Option<String>,
) {
    ui.add_space(12.0);
    ui.horizontal(|ui| {
        let width = (ui.available_width() - HIT - ui.spacing().item_spacing.x).max(1.0);
        ui.allocate_ui_with_layout(vec2(width, HIT), Layout::left_to_right(Align::Center), |ui| {
            ui.set_min_size(vec2(width, HIT));
            ui.add(
                egui::Label::new(RichText::new(title).font(theme::bold(22.0)).color(ink()))
                    .truncate(),
            );
        });
        let more = button(
            ui,
            icon::ELLIPSIS_VERTICAL,
            &crate::tr!("home-section-options", title = title),
            false,
        );
        widgets::menu_popup(&more).show(|ui| {
            widgets::menu_body(ui, 200.0);
            if let Some(tracks) = play
                && widgets::menu_action(ui, Some(icon::PLAY), crate::tr!("ui-play-all"))
            {
                app.actions.push(Action::PlayAll(tracks.to_vec()));
                ui.close();
            }
            if let Some(seed) = seed
                && let Some(home) = app.home.as_mut()
                && !home.picks_loading
                && !home.picks_expanded
                && widgets::menu_action(ui, Some(icon::LIST_PLUS), crate::tr!("nav-more-songs"))
            {
                home.picks_loading = true;
                app.backend
                    .request_load(crate::backend::Req::MoreQuickPicks(seed), app.home_load);
                ui.close();
            }
            if widgets::menu_action(ui, Some(icon::X), crate::tr!("home-hide-section")) {
                app.hidden_home.push(title.to_owned());
                ui.close();
            }
        });
    });
    ui.add_space(4.0);
}

fn track_row(app: &mut App, ui: &mut Ui, rows: &pages::Rows, track: &Track) {
    let (rect, base) = ui.allocate_exact_size(vec2(ui.available_width(), 64.0), Sense::hover());
    let action_width = HIT;
    let response = widgets::named(
        ui.interact(rect.with_max_x(rect.right()-action_width), base.id.with("play"), Sense::click()),
        &format!("{} — {}", track.title, track.artist_line()),
    );
    if response.clicked() {
        app.actions.push(rows.open_song(track.clone()));
    }
    let cover = Rect::from_min_size(rect.min + vec2(0.0, 7.0), Vec2::splat(50.0));
    widgets::paint_cover(ui, cover, &track.thumbs, 9.0, 1.0);
    let width = (rect.width() - 64.0 - action_width).max(20.0);
    let playing = app.current().is_some_and(|t| t.id == track.id);
    widgets::text_at(
        ui,
        rect.min + vec2(62.0, 11.0),
        &track.title,
        theme::semibold(16.0),
        if playing { accent(app) } else { ink() },
        width,
    );
    widgets::text_at(
        ui,
        rect.min + vec2(62.0, 35.0),
        &track.artist_line(),
        theme::regular(14.0),
        secondary(),
        width,
    );
    let mut more = ui.new_child(egui::UiBuilder::new().max_rect(Rect::from_min_size(
        pos2(rect.right() - HIT, rect.top() + 8.0),
        Vec2::splat(HIT),
    )));
    let response = button(
        &mut more,
        icon::ELLIPSIS_VERTICAL,
        crate::tr!("mobile-track-actions"),
        false,
    );
    let liked = app.ratings.is_liked(&track.id, &app.liked);
    widgets::menu_popup(&response)
        .show(|ui| widgets::song_menu(ui, track, None, liked, None, None, &mut app.actions));
}

fn card_shelf(app: &mut App, ui: &mut Ui, rows: &pages::Rows, cards: &[Card], shelf: usize) {
    let side = ((ui.available_width() - 12.0) / 2.12).clamp(128.0, 180.0);
    home_rail(ui, ("mobile-cards", shelf), |ui| {
            ui.horizontal_top(|ui| {
                ui.spacing_mut().item_spacing.x = 14.0;
                for card in cards {
                    ui.allocate_ui_with_layout(
                        vec2(side, side + 65.0),
                        Layout::top_down(Align::Min),
                        |ui| {
                            let (rect, response) =
                                ui.allocate_exact_size(Vec2::splat(side), Sense::click());
                            widgets::paint_cover(
                                ui,
                                rect,
                                &card.thumbs,
                                if card.round { side / 2.0 } else { 13.0 },
                                1.0,
                            );
                            let response = widgets::named(
                                response,
                                &format!("{} — {}", card.title, card.subtitle),
                            );
                            if response.clicked() {
                                app.actions.push(match &card.target {
                                    Target::Song(t) => rows.open_song(t.clone()),
                                    target => Action::Open(target.clone()),
                                });
                            }
                            ui.add_space(6.0);
                            ui.horizontal(|ui| {
                                let text_width = (side - HIT - 4.0).max(30.0);
                                ui.allocate_ui_with_layout(
                                    vec2(text_width, HIT),
                                    Layout::top_down(Align::Min),
                                    |ui| {
                                        ui.add(
                                            egui::Label::new(
                                                RichText::new(&card.title)
                                                    .font(theme::semibold(15.0))
                                                    .color(ink()),
                                            )
                                            .truncate(),
                                        );
                                        ui.add(
                                            egui::Label::new(
                                                RichText::new(&card.subtitle)
                                                    .font(theme::regular(12.0))
                                                    .color(secondary()),
                                            )
                                            .truncate(),
                                        );
                                    },
                                );
                                let menu = button(
                                    ui,
                                    icon::ELLIPSIS_VERTICAL,
                                    crate::tr!("mobile-collection-actions"),
                                    false,
                                );
                                let liked = match &card.target {
                                    Target::Song(t) => app.ratings.is_liked(&t.id, &app.liked),
                                    _ => false,
                                };
                                widgets::menu_popup(&menu).show(|ui| {
                                    widgets::card_menu_contents(
                                        ui,
                                        card,
                                        liked,
                                        None,
                                        &mut app.actions,
                                    )
                                });
                            });
                        },
                    );
                }
            });
        });
}

pub(super) fn search_editing(app: &App) -> bool {
    app.search_focused || app.search_refocus || app.forget_held || app.search_menu
}

/// The field's controls retain their full hit target and focus semantics,
/// but only the glyph responds to a press; no hover/selected box.
fn search_action(ui: &mut Ui, glyph: char, label: &str, enabled: bool, opacity: f32) -> Response {
    let sense = if enabled { Sense::click() } else { Sense::hover() };
    let (rect, response) = ui.allocate_exact_size(Vec2::splat(HIT), sense);
    // The empty clear slot is neither a click target nor an accessibility button.
    let response = if enabled { widgets::named(response, label) } else { response };
    if !enabled && response.has_focus() {
        ui.ctx().memory_mut(|m| m.surrender_focus(response.id));
    }
    let t = press_in(ui, &response);
    let pressed = pressed_rect(rect, t);
    if opacity > 0.001 {
        widgets::icon_at(ui, pressed.center(), glyph, 23.0 * (1.0 - 0.04 * t), theme::with_alpha(ink(), opacity));
    }
    // The native focus/selection/caret are unchanged, and physical keyboard
    // navigation can still show the preset's focus ring when used.
    if enabled && ui.input(|i| i.pointer.latest_pos().is_none()) {
        widgets::focus_ring(ui, &response, rect.shrink(5.0), 20.0);
    }
    response
}

#[cfg(any(target_os = "android", test))]
fn android_search_top_margin(safe_top_inset: f32) -> i8 {
    (18.0 - safe_top_inset.max(0.0)).clamp(6.0, 18.0).ceil() as i8
}

#[test]
fn search_top_margin_respects_android_visible_system_insets() {
    for (inset, margin) in [(0.0, 18), (5.0, 13), (5.5, 13), (12.0, 6), (24.0, 6), (60.0, 6)] {
        assert_eq!(android_search_top_margin(inset), margin);
        assert!(inset + f32::from(margin) >= 18.0);
    }
}

// Reserve the touch button and a stable gap before laying out the text field.
// The two existing 48pt clear/submit slots do not move as text appears.
fn search_header_widths(width: f32) -> (f32, f32) {
    let gap = (width - HIT * 3.0 - 20.0 - 96.0).clamp(6.0, 15.0);
    ((width - HIT - gap).max(0.0), gap)
}

#[test]
fn search_header_keeps_three_disjoint_touch_slots() {
    for screen in [320.0, 390.0, 440.0, 800.0, 1024.0] {
        let width = screen - PAD * 2.0;
        let (field, gap) = search_header_widths(width);
        assert!(field - 20.0 - HIT * 2.0 >= 96.0);
        assert_eq!(gap, 15.0);
        assert!((field + gap + HIT - width).abs() < 0.01);
    }
    let (field, gap) = search_header_widths(270.0);
    assert!(field - 20.0 - HIT * 2.0 >= 96.0);
    assert!((field + gap + HIT - 270.0).abs() < 0.01);
}

fn search_header(app: &mut App, ui: &mut Ui, state: &mut State, now: f64) {
    let mut submit = false;
    let glass = app.glass_on;
    let (field_width, gap) = search_header_widths(ui.available_width());
    let (field_rect, recognize) = ui.horizontal(|ui| {
        ui.spacing_mut().item_spacing.x = gap;
        let slot = glass.then(|| ui.painter().add(egui::Shape::Noop));
        let field = egui::Frame::new()
            .fill(if glass { Color32::TRANSPARENT } else {
                theme::over(theme::with_alpha(accent(app), 0.10), theme::over(surface(), theme::bg()))
            })
            .corner_radius(26)
            .inner_margin(egui::Margin { left: 16, right: 4, top: 2, bottom: 2 })
            .show(ui, |ui| {
                ui.set_width((field_width - 20.0).max(1.0));
                ui.horizontal(|ui| {
                    ui.spacing_mut().item_spacing.x = 0.0;
                    // A real focused caret/selection still works; no preview caret
                    // or persistent colored hover border follows a resting pointer.
                    ui.visuals_mut().text_cursor.preview = false;
                    // Both icon slots stay put while the clear glyph fades; adding
                    // or deleting text cannot move the input or the submit target.
                    let width = (ui.available_width() - HIT * 2.0).max(40.0);
                    let edit = ui
                        .add_sized(
                            vec2(width, HIT),
                            egui::TextEdit::singleline(&mut app.search_text)
                                .id(egui::Id::unique("mobile-search-input"))
                                .hint_text(crate::tr!("mobile-search-placeholder"))
                                .font(theme::regular(17.0))
                                .frame(egui::Frame::NONE.inner_margin(egui::Margin::symmetric(4, 0)))
                                .align(Align2::LEFT_CENTER),
                        )
                        .accessible_name(crate::tr!("mobile-search-online-hint"));
                    app.search_focused = edit.has_focus();
                    if std::mem::take(&mut app.search_refocus) {
                        edit.request_focus();
                        app.search_focused = true;
                    }
                    if edit.changed() {
                        state.search_landing = true;
                        app.suggest_sel = None;
                        app.suggest_due = (!app.search_text.trim().is_empty()).then_some(now + 0.22);
                    }
                    submit = edit.lost_focus() && ui.input(|i| i.key_pressed(egui::Key::Enter));
                    let clear = !app.search_text.is_empty();
                    let opacity = if theme::anim_off() {
                        u8::from(clear) as f32
                    } else {
                        theme::anim_bool_soft(ui.ctx(), "mobile-search-clear-glyph", clear, 0.24).clamp(0.0, 1.0)
                    };
                    if search_action(ui, icon::X, crate::tr!("nav-clear-search"), clear, opacity).clicked() {
                        app.search_text.clear();
                        app.suggestions = Default::default();
                        app.suggest_sel = None;
                        app.suggest_due = None;
                        app.search_refocus = true;
                        state.search_landing = true;
                    }
                    if search_action(ui, icon::SEARCH, crate::tr!("mobile-search"), true, 1.0).clicked() {
                        submit = true;
                    }
                });
            });
        if let Some(slot) = slot {
            // The popup slot has a stronger tint than the floating transport:
            // words behind a scrolling field remain unreadable, while the field's
            // own text, caret and clear/search icons are drawn crisp on top.
            ui.painter().set(slot, frost_popup(app, field.response.rect, 26.0));
            glass_edge(ui, field.response.rect, 26.0);
        }
        // Recognition remains a separate explicit action; the existing permission
        // gate, live status/result card and error toast stay the owners of feedback.
        let pending = crate::microphone::pending();
        let busy = app.recognize.busy();
        let label = if busy { crate::tr!("recognize-cancel") } else { crate::tr!("recognize-song") };
        let (hit, response) = ui.allocate_exact_size(Vec2::splat(HIT),
            if pending { Sense::hover() } else { Sense::click() });
        let response = if pending { response } else { widgets::named(response, label) };
        let rect = pressed_rect(hit.shrink(1.0), press_in(ui, &response));
        let radius = rect.width() / 2.0;
        if glass {
            // The renderer has one popup backdrop slot. A second GPU marker
            // here would replace the search field's marker with its opaque
            // fallback. Tint the small button itself, leaving the original
            // search field as the sole blurred popup in this header.
            let tone = theme::over(theme::with_alpha(accent(app), 0.18),
                theme::over(surface(), theme::bg()));
            ui.painter().circle_filled(rect.center(), radius,
                theme::with_alpha(tone, if theme::light() { 0.40 } else { 0.34 }));
            glass_edge(ui, rect, radius);
        } else {
            ui.painter().circle_filled(rect.center(), radius,
                theme::over(theme::with_alpha(accent(app), 0.10), theme::over(surface(), theme::bg())));
        }
        if busy {
            ui.painter().circle_filled(rect.center(), radius, theme::with_alpha(accent(app), 0.16));
        }
        let color = theme::with_alpha(ink(), if pending { 0.45 } else { 1.0 });
        if busy {
            widgets::icon_at(ui, rect.center(), icon::X, 22.0, color);
        } else {
            super::recognize::identify_music_icon(ui, rect.center(), 22.0, color);
        }
        if !pending && response.has_focus() {
            widgets::focus_ring(ui, &response, hit.shrink(2.0), HIT / 2.0);
        }
        (field.response.rect, !pending && response.clicked())
    }).inner;
    app.search_rect = Some(field_rect);
    if recognize {
        // Keep this independent of Enter/submit and dismiss the keyboard before
        // handing off to the microphone permission prompt.
        submit = false;
        app.search_refocus = false;
        app.search_focused = false;
        ui.ctx().memory_mut(|m| m.surrender_focus(egui::Id::unique("mobile-search-input")));
        super::recognize::toggle(app);
    }
    // Idle frames stop on phones. Wake the shared request pump at the debounce
    // deadline, including when a focused empty box asks immediately for history.
    if let Some(due) = app.suggest_due {
        ui.ctx().request_repaint_after(std::time::Duration::from_secs_f64(
            (due - now).max(0.0),
        ));
    }
    if submit {
        // The software Return and the search icon share this exact submission.
        // A layout rerun or two inputs in one frame must not refresh it twice.
        let ctx = ui.ctx();
        let frame = ctx.cumulative_frame_nr();
        let first = ctx.data_mut(|d| {
            let id = egui::Id::unique("mobile-search-submit-frame");
            let last = d.get_temp::<u64>(id);
            d.insert_temp(id, frame);
            last != Some(frame)
        });
        if first {
            ctx.request_repaint();
            let query = app.search_text.trim().to_owned();
            if query.is_empty() {
                app.search_refocus = true;
            } else {
                search::submit(app, ctx, state, query);
            }
        }
    }
}

pub(super) fn keyboard_top(ctx: &egui::Context) -> Option<f32> {
    #[cfg(target_os = "ios")]
    let keyboard = crate::ios_insets::keyboard_top(ctx);
    #[cfg(target_os = "android")]
    let keyboard = crate::android_insets::keyboard_top(ctx);
    keyboard
}

fn tools(app: &mut App, ui: &mut Ui) {
    let [top, reserve] = app.page_insets;
    let output = egui::ScrollArea::vertical()
        .id_salt("mobile-tools")
        .content_margin(egui::Margin::symmetric(PAD as i8, 0))
        .auto_shrink(false)
        .show_native(ui, |ui| {
            ui.add_space(top);
            title(ui, crate::tr!("mobile-all-tools"));
            for (glyph, label, page) in [
                (icon::USERS, crate::tr!("mobile-jam"), Page::Jam),
                (
                    icon::LIST_MUSIC,
                    crate::tr!("mobile-transfer"),
                    Page::Transfer,
                ),
                (
                    icon::DOWNLOAD,
                    crate::tr!("settings-downloads"),
                    Page::Library(LibTab::Downloads),
                ),
                (
                    icon::HISTORY,
                    crate::tr!("nav-history"),
                    Page::Library(LibTab::History),
                ),
                (
                    icon::UPLOAD,
                    crate::tr!("nav-uploads"),
                    Page::Library(LibTab::Uploads),
                ),
                (
                    icon::DISC_3,
                    crate::tr!("mobile-new-releases"),
                    Page::NewReleases,
                ),
            ] {
                if destination(ui, label, accent(app), |ui, c, color| {
                    widgets::icon_at(ui, c, glyph, 20.0, color)
                })
                .clicked()
                {
                    app.go(page);
                }
            }
            heading(ui, crate::tr!("mobile-settings"));
            for tab in pages::SettingsTab::ALL.into_iter().filter(|tab| tab.visible()) {
                if destination(ui, tab.label(), accent(app), |ui, c, color| {
                    tab.paint_icon(ui, c, 20.0, color)
                })
                .clicked()
                {
                    app.settings_tab = tab;
                    app.go(Page::Settings);
                    app.settings_page = true;
                }
            }
            ui.add_space(24.0 + reserve);
        });
    app.page_scrolled = output.state.clamped_offset().y;
}

/// The drawer and the player tab operate on the same queue and selection.
pub(super) fn queue_tools(app: &mut App, ui: &mut Ui, player: bool) {
    let n = app.queue.entries.len();
    let picking = app.queue.sel.on && n > 0;
    let picked = app.queue.sel.rows.len();
    ui.horizontal(|ui| {
        ui.spacing_mut().item_spacing.x = 2.0;
        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
            if button(ui, icon::X, crate::tr!("mobile-close"), false).clicked() {
                app.queue.sel.clear();
                if player {
                    app.np_tab = NpTab::Art;
                } else {
                    app.queue_open = false;
                }
            }
            if picking {
                let all = if picked == n {
                    crate::tr!("ui-select-none")
                } else {
                    crate::tr!("ui-select-all")
                };
                if button(ui, icon::LIST_CHECKS, all, picked == n).clicked() {
                    app.queue.sel.pick_all(n);
                }
                if button(ui, icon::CHECK, crate::tr!("ui-done-selecting"), true).clicked() {
                    app.queue.sel.clear();
                }
            } else {
                if n > usize::from(app.queue.index.is_some())
                    && button(ui, icon::TRASH_2, crate::tr!("ui-clear-queue"), false).clicked()
                {
                    app.actions.push(Action::QueueClear);
                }
                if app.logged_in
                    && n > 0
                    && button(ui, icon::LIST_PLUS, crate::tr!("ui-save-queue"), false).clicked()
                {
                    app.actions
                        .push(Action::AddToPlaylist(app.queue.songs_once()));
                }
                if n > 0 && button(ui, icon::LIST_CHECKS, crate::tr!("ui-select"), false).clicked()
                {
                    app.queue.sel.start();
                }
            }
            let label = if picking {
                crate::tr!("ui-selected-count", count = picked)
            } else {
                crate::tr!("mobile-queue-title").to_owned()
            };
            ui.with_layout(Layout::left_to_right(Align::Center), |ui| {
                ui.add(
                    egui::Label::new(
                        RichText::new(label)
                            .font(theme::semibold(20.0))
                            .color(ink()),
                    )
                    .truncate(),
                );
            });
        });
    });
    // Offer navigation only for an already known source playlist and a song
    // still belonging to it; never label autoplay/inserted songs as its source.
    if !picking && !app.queue.plays_elsewhere() && !app.jam.active()
        && let Some(Target::Playlist(id)) = &app.queue_source
        && let Some(opened) = app.opened(id)
        && !opened.c.is_album
        && let Some(current) = app.current()
        && opened.c.tracks.iter().any(|t| t.id == current.id)
    {
        let id = id.clone();
        if widgets::pill(ui, crate::tr!("mobile-current-playlist"), Some(icon::LIST_MUSIC), false).clicked()
            && !super::nowplaying::horizontal_swipe_claimed(ui.ctx()) {
            app.np_open = false;
            app.queue_open = false;
            app.actions.push(Action::Go(Page::Playlist(id)));
        }
    }
    // Both the drawer and Up Next tab present the selected mode and a
    // deliberate reshuffle of eligible upcoming entries. Selection keeps
    // its own toolbar; none of these controls compete for its 48pt targets.
    if !picking && n > 0 {
        let mode = app.queue.mobile_shuffle();
        let enabled = !app.jam.active();
        let show_reshuffle = app.has_reshuffle_candidates_mobile();
        let can_reshuffle = mode != super::queue::MobileShuffle::Off;
        ui.horizontal_wrapped(|ui| {
            if ui.add_enabled_ui(enabled, |ui| {
                widgets::pill(ui, shuffle_mode_label(mode),
                    Some(if mode == super::queue::MobileShuffle::Balanced { icon::SPARKLES } else { icon::SHUFFLE }),
                    mode != super::queue::MobileShuffle::Off)
            }).inner.clicked() && !super::nowplaying::horizontal_swipe_claimed(ui.ctx()) {
                app.toggle_shuffle();
            }
            // No second chip or empty space without two movable upcoming songs.
            // With movable entries, Off still offers the explanatory tap.
            if show_reshuffle && ui.scope(|ui| {
                if !can_reshuffle { ui.set_opacity(ui.opacity() * 0.55); }
                widgets::pill(ui, crate::tr!("mobile-shuffle-reshuffle"), Some(icon::SHUFFLE), false)
            }).inner.clicked() && !super::nowplaying::horizontal_swipe_claimed(ui.ctx()) {
                app.reshuffle_mobile();
            }
        });
    }
    if !picking || picked == 0 {
        return;
    }
    ui.horizontal(|ui| {
        if picked == 1
            && !app.jam.guest()
            && let Some(&i) = app.queue.sel.rows.first()
            && Some(i) != app.queue.index
            && let Some(e) = app.queue.entries.get(i)
        {
            // Gaps are counted before the move. Moving one position down skips
            // the gap immediately after this row; the selection follows it.
            for (gap, glyph, label) in [
                (
                    i.checked_sub(1),
                    icon::CHEVRON_UP,
                    crate::tr!("mobile-queue-move-up"),
                ),
                (
                    (i + 1 < n).then_some(i + 2),
                    icon::CHEVRON_DOWN,
                    crate::tr!("mobile-queue-move-down"),
                ),
            ] {
                let resp = ui.add_enabled_ui(gap.is_some(), |ui| button(ui, glyph, label, false));
                if let Some(gap) = gap.filter(|_| resp.inner.clicked()) {
                    app.actions.push(Action::QueueMove {
                        from: i,
                        gap,
                        id: e.track.id.clone(),
                        entry: e.jam_id().map(str::to_owned),
                    });
                }
            }
        }
        if app.logged_in
            && button(ui, icon::LIST_PLUS, crate::tr!("ui-add-playlist"), false).clicked()
        {
            let tracks = app
                .queue
                .sel
                .rows
                .iter()
                .filter_map(|&i| app.queue.entries.get(i))
                .map(|e| e.track.clone())
                .collect();
            app.queue.sel.clear();
            app.actions.push(Action::AddToPlaylist(tracks));
        }
        if app
            .queue
            .sel
            .rows
            .iter()
            .any(|&i| Some(i) != app.queue.index)
            && button(ui, icon::TRASH_2, crate::tr!("ui-remove-queue"), false).clicked()
        {
            let selected = app.queue.sel.rows.iter().copied().collect();
            app.queue.sel.clear();
            app.actions.push(Action::QueueRemoveMany(selected));
        }
    });
}

fn queue_sheet(app: &mut App, ctx: &egui::Context, bounds: Rect, t: f32) {
    let rect = bounds.translate(vec2(0.0, 14.0 * (1.0 - t)));
    egui::Area::new(egui::Id::unique("mobile-queue-sheet"))
        .fade_in(false)
        .movable(false)
        .constrain(false)
        .interactable(app.queue_open)
        .order(egui::Order::Middle)
        .fixed_pos(rect.min)
        .show(ctx, |ui| {
            ui.set_clip_rect(bounds);
            ui.multiply_opacity(t);
            ui.painter().rect_filled(rect, 20.0, surface());
            let mut body = ui.new_child(egui::UiBuilder::new().max_rect(rect.shrink(16.0)));
            if !app.queue_open {
                body.disable();
            }
            shell::queue_list(app, &mut body, "drawer");
        });
}

#[cfg(test)]
#[test]
fn quick_panel_mandatory_controls_fit_320_and_landscape() {
    // Actual 320, 390, 440pt portrait dock content, plus narrow landscape.
    for content in [264.0,334.0,384.0,267.2,371.2,404.0] {
        for like in [false,true] {
            for comments in [false,true] {
                let gap=quick_panel_gap(content,like);
                let (w,fit)=quick_panel_width(content,gap,like,comments);
                let circles=if like{2}else{1};let tabs=if fit{3}else{2};
                let total=circles as f32*HIT+tabs as f32*w+(circles+tabs-1) as f32*gap;
                assert!(total<=content+0.01 && w>=QUICK_PANEL_MIN && gap>=8.0);
                if content>=334.0 { assert_eq!(gap,10.0); }
            }
        }
    }
    // On an exceptionally narrow pane, let the existing horizontal viewport
    // scroll rather than shrink either text or circles to unusable sizes.
    let gap=quick_panel_gap(208.0,true);
    let (w,fit)=quick_panel_width(208.0,gap,true,true);
    assert_eq!(gap,6.0);
    assert_eq!(w,QUICK_PANEL_MIN);
    assert!(!fit && 2.0*HIT+2.0*w+3.0*gap>208.0);
}
