//! Reusable, hand-painted widgets. Everything custom-painted gets an accessible name
//! (`named`), so screen readers and UI Automation can see and invoke it.

use egui::{Align2, Color32, CornerRadius, Pos2, Rect, Response, Sense, Ui, Vec2, pos2, vec2};

use super::Action;
use crate::model::{Card, Link, Target, Thumb, Track, pick_thumb, sized};
use crate::theme::{self, icon};
use crate::ytm::SongRating;

/// Renderer adapter: the core owns crop geometry, egui owns texture rectangles.
pub(super) trait ThumbEguiUv {
    fn square_uv(&self) -> Rect;
}

impl ThumbEguiUv for Thumb {
    fn square_uv(&self) -> Rect {
        let uv = self.square_uv_bounds();
        Rect::from_min_max(pos2(uv.min[0], uv.min[1]), pos2(uv.max[0], uv.max[1]))
    }
}

/// The pointer is over `resp` with no other layer on top there. egui's own `contains_pointer`
/// looks past the edge of a thin target on a higher layer (the progress line's, just above
/// the player bar), so whatever's under it would light up as if pointed at.
pub fn pointer_on(resp: &Response) -> bool {
    resp.contains_pointer()
        && resp
            .ctx
            .input(|i| i.pointer.latest_pos())
            .and_then(|p| resp.ctx.layer_id_at(p))
            .is_none_or(|l| l == resp.layer_id)
}

/// A phone has a held touch, not a persistent mouse hover during scrolling.
#[cfg(any(target_os = "ios", target_os = "android"))]
fn touch_press_visual(resp: &Response) -> bool {
    resp.is_pointer_button_down_on() && resp.ctx.input(|i| {
        i.pointer.primary_down() && i.pointer.latest_pos().is_some()
            && !i.pointer.is_decidedly_dragging()
            && !i.events.iter().any(|event| matches!(event,
                egui::Event::Touch { phase: egui::TouchPhase::Cancel, .. }))
    })
}

/// Now Playing's lists scroll through a real transparent edge mask on phones.
/// The padding belongs to the content (not the viewport), so the first and
/// last rows can scroll fully beyond the faded zones. Only content paint is
/// modified; chrome, scrollbar, hit targets and the desktop path are untouched.
pub(super) fn player_list_scroll<R>(
    ui: &mut Ui, area: egui::ScrollArea, enabled: bool, contents: impl FnOnce(&mut Ui) -> R,
) -> egui::scroll_area::ScrollAreaOutput<R> {
    #[cfg(any(target_os = "ios", target_os = "android"))]
    if enabled {
        return area.show_native(ui, |ui| {
            let rect = ui.clip_rect();
            let zone = 16.0_f32.min(rect.height().max(0.0) * 0.5);
            let layer = ui.layer_id();
            ui.add_space(zone);
            let from = ui.ctx().graphics(|g| g.get(layer).map_or(egui::layers::ShapeIdx(0), |l| l.next_idx()));
            let result = contents(ui);
            ui.add_space(zone);
            super::karaoke::fade_list_content(ui.ctx(), layer, from, rect, zone);
            result
        });
    }
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    let _ = enabled;
    area.show_native(ui, contents)
}

/// Native mobile scroll indicators have no invisible input target.  The same
/// ScrollArea still owns all content, wheel, touch and kinetic scrolling.
pub(super) trait NativeScrollAreaExt {
    fn show_native<R>(self, ui: &mut Ui, add: impl FnOnce(&mut Ui) -> R)
        -> egui::scroll_area::ScrollAreaOutput<R>;
    fn show_viewport_native<R>(self, ui: &mut Ui, add: impl FnOnce(&mut Ui, Rect) -> R)
        -> egui::scroll_area::ScrollAreaOutput<R>;
}

impl NativeScrollAreaExt for egui::ScrollArea {
    fn show_native<R>(self, ui: &mut Ui, add: impl FnOnce(&mut Ui) -> R)
        -> egui::scroll_area::ScrollAreaOutput<R> {
        self.show_viewport_native(ui, |ui, _| add(ui))
    }

    fn show_viewport_native<R>(self, ui: &mut Ui, add: impl FnOnce(&mut Ui, Rect) -> R)
        -> egui::scroll_area::ScrollAreaOutput<R> {
        #[cfg(any(target_os = "ios", target_os = "android"))]
        {
            let out = self.scroll_bar_visibility(egui::scroll_area::ScrollBarVisibility::AlwaysHidden)
                .show_viewport(ui, add);
            mobile_scroll_indicator(ui, &out);
            out
        }
        #[cfg(not(any(target_os = "ios", target_os = "android")))]
        self.show_viewport(ui, add)
    }
}

#[cfg(any(target_os = "ios", target_os = "android", test))]
#[derive(Clone, Copy)]
struct ScrollIndicator {
    offset: f32,
    active_at: f64,
    frame: u64,
}
#[cfg(any(target_os = "ios", target_os = "android", test))]
impl ScrollIndicator {
    const HOLD: f64 = 0.45;
    const FADE: f64 = 0.18;

    fn update(previous: Option<Self>, offset: f32, now: f64, frame: u64) -> Self {
        let active_at = previous.filter(|p| frame.saturating_sub(p.frame) <= 1)
            .map_or(f64::NEG_INFINITY, |p| {
                if (offset - p.offset).abs() > 0.01 { now } else { p.active_at }
            });
        Self { offset, active_at, frame }
    }

    fn opacity(self, now: f64, reduced: bool) -> f32 {
        let elapsed = now - self.active_at;
        if elapsed <= Self::HOLD { 1.0 }
        else if reduced { 0.0 }
        else { (1.0 - (elapsed - Self::HOLD) / Self::FADE).clamp(0.0, 1.0) as f32 }
    }
}

#[cfg(any(target_os = "ios", target_os = "android"))]
fn mobile_scroll_indicator<R>(ui: &Ui, out: &egui::scroll_area::ScrollAreaOutput<R>) {
    let style = ui.spacing().scroll;
    let max_alpha = style.active_handle_opacity.max(style.interact_handle_opacity);
    let key = out.id.with("native-vertical-scroll-indicator");
    let view = out.inner_rect;
    let overflow = out.content_size.y - view.height();
    if overflow <= 1.0 || max_alpha <= 0.0 || crate::preset::active().app.hide_scrollbars
        || !ui.is_rect_visible(view) || view.height() < 12.0 || ui.is_sizing_pass() {
        ui.data_mut(|d| d.remove::<ScrollIndicator>(key));
        return;
    }
    let now = ui.input(|i| i.time);
    let frame = ui.ctx().cumulative_frame_nr();
    let offset = out.state.unclamped_offset().y;
    let state = ui.data_mut(|d| {
        let previous = d.get_temp(key);
        let next = ScrollIndicator::update(previous, offset, now, frame);
        d.insert_temp(key, next);
        next
    });
    let alpha = state.opacity(now, theme::anim_off());
    if alpha <= 0.0 { return; }
    let width = style.floating_width.clamp(2.0, 4.0);
    let track = view.shrink2(vec2(0.0, 3.0));
    let height = (track.height() * view.height() / out.content_size.y)
        .max(18.0).min(track.height());
    let y = track.top() + (track.height() - height)
        * (out.state.clamped_offset().y / overflow).clamp(0.0, 1.0);
    let x = track.right() - style.bar_outer_margin - width - 1.0;
    ui.painter().with_clip_rect(view.intersect(ui.clip_rect())).rect_filled(
        Rect::from_min_size(pos2(x, y), vec2(width, height)),
        width / 2.0,
        theme::with_alpha(theme::text(), max_alpha.min(0.62) * alpha),
    );
    // Native scrolling already requests frames while gliding. In the idle
    // interval only schedule the fade start; redraw just during the fade.
    let hold_end = state.active_at + ScrollIndicator::HOLD;
    if now < hold_end {
        ui.ctx().request_repaint_after(std::time::Duration::from_secs_f64((hold_end - now).max(0.001)));
    } else if !theme::anim_off() {
        ui.ctx().request_repaint();
    } else {
        ui.ctx().request_repaint_after(std::time::Duration::from_millis(1));
    }
}

#[cfg(test)]
#[test]
fn native_indicator_follows_offset_not_hover_and_fades() {
    let a = ScrollIndicator::update(None, 0.0, 0.0, 0);
    assert_eq!(a.opacity(0.0, false), 0.0);
    let b = ScrollIndicator::update(Some(a), 20.0, 0.05, 1);
    assert_eq!(b.opacity(0.05, false), 1.0);
    // Inertia keeps the handle visible without a finger.
    let c = ScrollIndicator::update(Some(b), 34.0, 0.49, 2);
    assert_eq!(c.opacity(0.8, false), 1.0);
    let d = ScrollIndicator::update(Some(c), 34.0, 0.95, 3);
    assert!(d.opacity(1.02, false) > 0.0 && d.opacity(1.02, false) < 1.0);
    assert_eq!(d.opacity(1.2, false), 0.0);
    assert_eq!(d.opacity(1.02, true), 0.0);
    assert_eq!(ScrollIndicator::update(Some(c), 70.0, 1.0, 6).opacity(1.0, false), 0.0);
}

pub fn named(resp: Response, name: &str) -> Response {
    resp.widget_info(|| egui::WidgetInfo::labeled(egui::Role::Button, true, name));
    resp
}

/// `on_hover_text`, but beside the widget, not under it: on the collapsed rail, a tip under
/// an item covers the next one.
pub fn side_tip(resp: Response, text: &str) -> Response {
    let mut tip = egui::containers::Tooltip::for_enabled(&resp);
    tip.popup = tip.popup.align(egui::RectAlign::RIGHT);
    tip.show(|ui| {
        ui.set_max_width(ui.spacing().tooltip_width);
        ui.label(text);
    });
    resp
}

/// Single-line text truncated with an ellipsis to `width`. Right-to-left text is put in
/// display order (`bidi`), and cut at its end (the left) when it doesn't fit.
pub fn galley(
    ui: &Ui,
    text: &str,
    font: egui::FontId,
    color: Color32,
    width: f32,
) -> std::sync::Arc<egui::Galley> {
    galley_based(ui, text, font, color, width, None)
}

/// The interface's own text reads its language's way, whatever a sentence starts with.
pub fn ui_base() -> Option<bool> {
    crate::i18n::rtl().then_some(true)
}

/// [`galley`], read right to left or not as `base` says (`None`: by its first letter
/// with a direction; see [`crate::bidi::job_based`]).
pub fn galley_based(
    ui: &Ui,
    text: &str,
    font: egui::FontId,
    color: Color32,
    width: f32,
    base: Option<bool>,
) -> std::sync::Arc<egui::Galley> {
    let width = width.max(10.0);
    let rtl = base.unwrap_or_else(|| crate::bidi::rtl_base(text));
    let mut job = if !crate::bidi::has_rtl(text) {
        egui::text::LayoutJob::simple_singleline(text.to_owned(), font, color)
    } else if rtl {
        crate::bidi::job_based(&rtl_fit(ui, text, &font, width), font, color, Some(true))
    } else {
        crate::bidi::job_based(text, font, color, Some(false))
    };
    job.wrap = egui::text::TextWrapping::truncate_at_width(width);
    ui.fonts_mut(|f| f.layout_job(job))
}

/// Right-to-left `text`, shortened at its logical end with "…" until it fits `width`
/// (egui would cut the right side, the start of the line).
fn rtl_fit(ui: &Ui, text: &str, font: &egui::FontId, width: f32) -> String {
    let fits = |s: &str| {
        ui.fonts_mut(|f| {
            f.layout_job(crate::bidi::job(s, font.clone(), Color32::WHITE))
                .size()
                .x
        }) <= width
    };
    if fits(text) {
        return text.to_owned();
    }
    let chars: Vec<(usize, char)> = text.char_indices().collect();
    let cut = |n: usize| {
        format!(
            "{}…",
            text[..chars.get(n).map_or(text.len(), |c| c.0)].trim_end()
        )
    };
    // The most characters that fit with the ellipsis.
    let (mut lo, mut hi) = (0, chars.len());
    while lo < hi {
        let mid = (lo + hi).div_ceil(2);
        if fits(&cut(mid)) {
            lo = mid
        } else {
            hi = mid - 1
        }
    }
    cut(lo)
}

/// A line of text at `pos` whose end, when it's cut short at `width`, fades over `fade` points.
pub fn faded_text_at(
    ui: &Ui,
    pos: Pos2,
    text: &str,
    font: egui::FontId,
    color: Color32,
    width: f32,
    fade: f32,
) -> Rect {
    let g = ui.painter().layout_no_wrap(text.to_owned(), font, color);
    let rect = Rect::from_min_size(pos, vec2(g.size().x.min(width), g.size().y));
    if g.size().x <= width || fade <= 0.0 {
        let cut = g.size().x > width;
        ui.painter()
            .with_clip_rect(rect.expand2(vec2(0.0, 2.0)))
            .galley(pos, g, color);
        if cut && color.a() >= 16 {
            tip_full_text(ui, rect, text);
        }
        return rect;
    }
    // The glyphs' own mesh, each vertex's alpha by how near the edge it is.
    let mut mesh = egui::Mesh::with_texture(egui::TextureId::default());
    let [w, h] = ui.ctx().fonts(|f| f.font_image_size());
    for row in &g.rows {
        for gl in &row.row.glyphs {
            let uv = gl.uv_rect;
            if uv.is_nothing() {
                continue;
            }
            let r = Rect::from_min_size(
                pos + row.pos.to_vec2() + gl.pos.to_vec2() + uv.offset,
                uv.size,
            );
            let a = |x: f32| ((pos.x + width - x) / fade).clamp(0.0, 1.0);
            let base = mesh.vertices.len() as u32;
            let u = |x: u16| x as f32 / w as f32;
            let v = |y: u16| y as f32 / h as f32;
            let c = |x: f32| theme::with_alpha(color, a(x));
            mesh.vertices.push(egui::epaint::Vertex {
                pos: r.left_top(),
                uv: pos2(u(uv.min[0]), v(uv.min[1])),
                color: c(r.left()),
            });
            mesh.vertices.push(egui::epaint::Vertex {
                pos: r.right_top(),
                uv: pos2(u(uv.max[0]), v(uv.min[1])),
                color: c(r.right()),
            });
            mesh.vertices.push(egui::epaint::Vertex {
                pos: r.right_bottom(),
                uv: pos2(u(uv.max[0]), v(uv.max[1])),
                color: c(r.right()),
            });
            mesh.vertices.push(egui::epaint::Vertex {
                pos: r.left_bottom(),
                uv: pos2(u(uv.min[0]), v(uv.max[1])),
                color: c(r.left()),
            });
            mesh.indices
                .extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
        }
    }
    ui.painter()
        .with_clip_rect(rect.expand2(vec2(0.0, 2.0)))
        .add(egui::Shape::mesh(mesh));
    if color.a() >= 16 {
        tip_full_text(ui, rect, text);
    }
    rect
}

/// Wrapped text, at most `rows` lines.
pub fn galley_wrapped(
    ui: &Ui,
    text: &str,
    font: egui::FontId,
    color: Color32,
    width: f32,
    rows: usize,
) -> std::sync::Arc<egui::Galley> {
    galley_wrapped_based(ui, text, font, color, width, rows, None)
}

/// [`galley_wrapped`], read right to left or not as `base` says (see [`galley_based`]).
pub fn galley_wrapped_based(
    ui: &Ui,
    text: &str,
    font: egui::FontId,
    color: Color32,
    width: f32,
    rows: usize,
    base: Option<bool>,
) -> std::sync::Arc<egui::Galley> {
    let width = width.max(10.0);
    if !crate::bidi::has_rtl(text) {
        let mut job = egui::text::LayoutJob::simple(text.to_owned(), font, color, width);
        job.wrap.max_rows = rows;
        job.wrap.break_anywhere = false;
        job.wrap.overflow_character = Some('…');
        return ui.fonts_mut(|f| f.layout_job(job));
    }
    // Wrapped in reading order, then each row put in display order on its own (ordering
    // the whole text first would start the first row with the end of the sentence). The
    // rows are worked out here by measuring: a shaped row's glyphs don't count its
    // letters (لا is two letters in one glyph), so cutting the text by them split words.
    let measure = |s: &str| {
        ui.fonts_mut(|f| {
            f.layout_no_wrap(s.to_owned(), font.clone(), Color32::WHITE)
                .size()
                .x
        })
    };
    let rows_text = wrap_rows(text, width, rows, measure);
    let rtl = base.unwrap_or_else(|| crate::bidi::rtl_base(text));
    ui.fonts_mut(|f| {
        f.layout_job(crate::bidi::job_based(
            &rows_text.join("\n"),
            font,
            color,
            Some(rtl),
        ))
    })
}

/// `text` in rows no wider than `width` by `measure`, broken between words, at most
/// `rows` of them, the last ending in "…" when there was more. A word wider than a row
/// has one to itself.
fn wrap_rows(text: &str, width: f32, rows: usize, measure: impl Fn(&str) -> f32) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    let mut more = false;
    'lines: for line in text.split('\n') {
        let mut row = String::new();
        for word in line.split(' ').filter(|w| !w.is_empty()) {
            let joined = if row.is_empty() {
                word.to_owned()
            } else {
                format!("{row} {word}")
            };
            if row.is_empty() || measure(&joined) <= width {
                row = joined;
                continue;
            }
            out.push(std::mem::replace(&mut row, word.to_owned()));
            if out.len() == rows {
                more = true;
                break 'lines;
            }
        }
        out.push(row);
        if out.len() == rows {
            more = text.split('\n').count() > rows;
            break;
        }
    }
    if more && let Some(last) = out.last_mut() {
        let mut words: Vec<&str> = last.split(' ').collect();
        while words.len() > 1 && measure(&format!("{}…", words.join(" "))) > width {
            words.pop();
        }
        *last = format!("{}…", words.join(" "));
    }
    out
}

/// A paragraph of the interface's own text across the width there is, in display
/// order when it has right-to-left letters, and from the right in a right-to-left
/// language. (egui's label would lay its words out left to right.)
pub fn note(ui: &mut Ui, text: &str, font: egui::FontId, color: Color32) -> Response {
    if !crate::bidi::has_rtl(text) {
        return ui.label(egui::RichText::new(text).font(font).color(color));
    }
    let w = ui.available_width();
    let g = galley_wrapped_based(ui, text, font, color, w, usize::MAX, ui_base());
    let (rect, resp) = ui.allocate_exact_size(vec2(w, g.size().y), Sense::hover());
    let x = if crate::i18n::rtl() {
        rect.right() - g.size().x
    } else {
        rect.left()
    };
    ui.painter().galley(pos2(x, rect.top()), g, color);
    resp
}

/// The interface's own short text as a label's or a hint's, in display order (see
/// [`note`]).
pub fn ui_text(text: &str, font: egui::FontId, color: Color32) -> egui::WidgetText {
    if !crate::bidi::has_rtl(text) {
        return egui::RichText::new(text).font(font).color(color).into();
    }
    crate::bidi::job_based(text, font, color, ui_base()).into()
}

/// Whether `g` was cut short with an ellipsis compared to `text` (covering both egui's
/// LTR wrapping and our RTL truncation helpers).
pub fn is_elided(g: &egui::Galley, text: &str) -> bool {
    if g.elided {
        return true;
    }
    let Some(last) = g.text().lines().last() else {
        return false;
    };
    let orig_last = text.lines().last().unwrap_or(text);
    (last.starts_with('…') && !orig_last.starts_with('…'))
        || (last.ends_with('…') && !orig_last.ends_with('…'))
}

/// A description's closing credit, as YouTube Music writes one under text that's
/// Wikipedia's: "From Wikipedia (https://…) under Creative Commons … (http://…)". Returns
/// the text above that line, and the line itself in pieces: each run of words with the
/// address that followed it in brackets, if one did. No pieces when there's no such line.
pub fn split_credit(text: &str) -> (&str, Vec<(&str, Option<&str>)>) {
    let text = text.trim_end();
    let start = text.rfind('\n').map_or(0, |i| i + 1);
    let line = &text[start..];
    if !line.contains("wikipedia.org/") {
        return (text, Vec::new());
    }
    let mut parts = Vec::new();
    let mut rest = line;
    while let Some(open) = ["(https://", "(http://"]
        .iter()
        .filter_map(|p| rest.find(p))
        .min()
    {
        // An article's address can have brackets of its own ("Prince_(musician)").
        let mut depth = 0usize;
        let close = rest[open..].char_indices().find_map(|(i, c)| {
            match c {
                '(' => depth += 1,
                ')' => depth -= 1,
                _ => {}
            }
            (depth == 0).then_some(open + i)
        });
        let Some(close) = close else { break };
        parts.push((rest[..open].trim(), Some(&rest[open + 1..close])));
        rest = &rest[close + 1..];
    }
    if parts.is_empty() {
        return (text, parts);
    }
    if !rest.trim().is_empty() {
        parts.push((rest.trim(), None));
    }
    (text[..start].trim_end(), parts)
}

/// [`split_credit`]'s pieces on a line of their own, small and dim: the ones with an
/// address open it when clicked.
pub fn credit_line(ui: &mut Ui, parts: &[(&str, Option<&str>)]) {
    if parts.is_empty() {
        return;
    }
    ui.add_space(8.0);
    ui.horizontal_wrapped(|ui| {
        ui.spacing_mut().item_spacing = vec2(4.0, 2.0);
        for &(words, url) in parts.iter().filter(|(w, _)| !w.is_empty()) {
            let g = galley(
                ui,
                words,
                theme::regular(12.5),
                theme::text_dim(),
                f32::INFINITY,
            );
            let Some(url) = url else {
                ui.label(g);
                continue;
            };
            let (r, resp) = ui.allocate_exact_size(g.size(), Sense::click());
            let resp = named(resp, words)
                .on_hover_cursor(egui::CursorIcon::PointingHand)
                .on_hover_text(url);
            let color = if resp.hovered() {
                theme::text()
            } else {
                theme::text_dim()
            };
            ui.painter().hline(
                r.x_range(),
                r.bottom() - 1.0,
                egui::Stroke::new(
                    1.0,
                    color.gamma_multiply(if resp.hovered() { 1.0 } else { 0.5 }),
                ),
            );
            ui.painter().galley(r.min, g, color);
            if resp.clicked() {
                ui.ctx().open_url(egui::OpenUrl::new_tab(url));
            }
        }
    });
}

/// Show `text` in a hover tooltip when `g` was truncated to fit `rect`.
/// Uses `Sense::hover()` so parent rows, cards, and buttons keep their click and hover
/// states, and works on disabled widgets too (such as disabled settings rows).
pub fn tip_if_elided(ui: &Ui, rect: Rect, g: &egui::Galley, text: &str) {
    if is_elided(g, text) {
        tip_full_text(ui, rect, text);
    }
}

/// Paints `g` at `pos`, with `text` in a hover tooltip when `g` was cut short.
pub fn galley_tipped(
    ui: &Ui,
    pos: Pos2,
    g: std::sync::Arc<egui::Galley>,
    color: Color32,
    text: &str,
) {
    ui.painter().galley(pos, g.clone(), color);
    tip_if_elided(ui, Rect::from_min_size(pos, g.size()), &g, text);
}

fn tip_full_text(ui: &Ui, rect: Rect, text: &str) {
    if text.is_empty() || ui.is_sizing_pass() {
        return;
    }
    let id = ui
        .scope_id()
        .with(("elided-tip", text, rect.left() as i32, rect.top() as i32));
    let resp = ui.interact(rect, id, Sense::hover());
    if resp.enabled() {
        resp.on_hover_text(text);
    } else {
        resp.on_disabled_hover_text(text);
    }
}

/// Paints single-line truncated text and returns its bounds and whether it was elided,
/// without registering a hover widget (for callers that place a clickable widget over it).
pub fn text_at_elided(
    ui: &Ui,
    pos: Pos2,
    text: &str,
    font: egui::FontId,
    color: Color32,
    width: f32,
) -> (Rect, bool) {
    let g = galley(ui, text, font, color, width);
    let rect = Rect::from_min_size(pos, g.size());
    let elided = is_elided(&g, text);
    ui.painter().galley(pos, g, color);
    (rect, elided)
}

pub fn text_at(
    ui: &Ui,
    pos: Pos2,
    text: &str,
    font: egui::FontId,
    color: Color32,
    width: f32,
) -> Rect {
    let (rect, elided) = text_at_elided(ui, pos, text, font, color, width);
    if elided && color.a() >= 16 {
        tip_full_text(ui, rect, text);
    }
    rect
}

/// [`title_at`], returning whether the title was elided without registering a hover widget
/// (for callers that place a clickable widget over the returned rect).
pub fn title_at_elided(
    ui: &Ui,
    pos: Pos2,
    title: &str,
    explicit: bool,
    font: egui::FontId,
    color: Color32,
    width: f32,
) -> (Rect, bool) {
    if !explicit {
        return text_at_elided(ui, pos, title, font, color, width);
    }
    let ppp = ui.ctx().pixels_per_point();
    let side = (font.size * 0.8 * ppp).round().max(9.0); // in physical pixels
    let gap = (side * 0.4).round() / ppp;
    let (r, elided) = text_at_elided(ui, pos, title, font, color, width - side / ppp - gap);
    let snap = |v: f32| (v * ppp).round() / ppp;
    let b = Rect::from_min_size(
        pos2(snap(r.right() + gap), snap(r.center().y - side / ppp / 2.0)),
        Vec2::splat(side / ppp),
    );
    // Drawn from a mask made once per size: one texel a screen pixel, so it stays sharp.
    // Only the current scale's masks are kept; a new scale drops the old ones.
    type Masks = (f32, std::collections::HashMap<usize, egui::TextureHandle>);
    let side = side as usize;
    let id = egui::Id::unique("explicit-badge");
    let cached = ui.ctx().data_mut(|d| {
        let (scale, masks) = d.get_temp_mut_or_default::<Masks>(id);
        if *scale != ppp {
            *scale = ppp;
            masks.clear();
        }
        masks.get(&side).cloned()
    });
    let tex = cached.unwrap_or_else(|| {
        let t = ui.ctx().load_texture(
            "explicit-badge",
            badge_mask(side),
            egui::TextureOptions::LINEAR,
        );
        ui.ctx().data_mut(|d| {
            d.get_temp_mut_or_default::<Masks>(id)
                .1
                .insert(side, t.clone())
        });
        t
    });
    ui.painter().image(
        tex.id(),
        b,
        Rect::from_min_max(Pos2::ZERO, pos2(1.0, 1.0)),
        color,
    );
    (r.union(b), elided)
}

/// A song's title, followed by the "E" YouTube Music marks explicit songs with: a square
/// in the title's own `color` with the E cut out of it, so whatever's behind shows through.
pub fn title_at(
    ui: &Ui,
    pos: Pos2,
    title: &str,
    explicit: bool,
    font: egui::FontId,
    color: Color32,
    width: f32,
) -> Rect {
    let (rect, elided) = title_at_elided(ui, pos, title, explicit, font, color, width);
    if elided && color.a() >= 16 {
        tip_full_text(ui, rect, title);
    }
    rect
}

/// A rounded square with an E cut out of it, `side` pixels across, as white coverage
/// (8×8 samples a pixel) for tinting: smooth edges, and the E shows what's behind.
fn badge_mask(side: usize) -> egui::ColorImage {
    let s = side as f32;
    let radius = s * 0.24;
    // The E, in fractions of the side.
    let (x0, x1, y0, y1, t, arm) = (0.34, 0.68, 0.22, 0.78, 0.12, 0.63);
    let in_e = |x: f32, y: f32| {
        (x0..x1).contains(&x)
            && (y0..y1).contains(&y)
            && (x < x0 + t || y < y0 + t || y > y1 - t || ((y - 0.5).abs() < t / 2.0 && x < arm))
    };
    let in_square = |x: f32, y: f32| {
        let dx = (radius - x).max(x - (s - radius)).max(0.0);
        let dy = (radius - y).max(y - (s - radius)).max(0.0);
        dx * dx + dy * dy <= radius * radius
    };
    const N: usize = 8;
    let pixels = (0..side * side)
        .map(|i| {
            let (px, py) = ((i % side) as f32, (i / side) as f32);
            let hits = (0..N * N)
                .filter(|j| {
                    let x = px + ((j % N) as f32 + 0.5) / N as f32;
                    let y = py + ((j / N) as f32 + 0.5) / N as f32;
                    in_square(x, y) && !in_e(x / s, y / s)
                })
                .count();
            Color32::from_white_alpha((hits * 255 / (N * N)) as u8)
        })
        .collect();
    egui::ColorImage {
        size: [side, side],
        source_size: vec2(s, s),
        pixels,
    }
}

/// What a screen reader calls a song: its title, and whether it's explicit.
pub fn song_name(title: &str, explicit: bool) -> std::borrow::Cow<'_, str> {
    if explicit {
        crate::tr!("player-song-explicit", title = title).into()
    } else {
        title.into()
    }
}

/// Single-line text whose artist names are links: underlined on hover, and a click
/// opens the artist's page. Names without a channel id stay plain text.
#[allow(clippy::too_many_arguments)]
pub fn linked_text(
    ui: &Ui,
    pos: Pos2,
    text: &str,
    links: &[Link],
    font: egui::FontId,
    color: Color32,
    width: f32,
    acts: &mut Vec<Action>,
) -> Rect {
    artist_text(ui, pos, text, links, None, font, color, width, acts)
}

#[allow(clippy::too_many_arguments)]
fn artist_text(
    ui: &Ui,
    pos: Pos2,
    text: &str,
    links: &[Link],
    video_id: Option<&str>,
    font: egui::FontId,
    color: Color32,
    width: f32,
    acts: &mut Vec<Action>,
) -> Rect {
    let g = galley(ui, text, font, color, width);
    let rect = Rect::from_min_size(pos, g.size());
    // Names are found in reading order, then followed to where they're shown: right-to-left
    // text is reordered, its names with it. A right-to-left row too long for its space
    // shows its start and "…" (see `rtl_fit`), as long as the whole.
    let shown = g.job.text.clone();
    let kept = match text.get(..shown.len().saturating_sub('…'.len_utf8())) {
        Some(start) if crate::bidi::visual(text) != shown => start.len(),
        _ => text.len(),
    };
    let spans = credit_spans(text, kept, crate::bidi::rtl_base(text), links);
    for (i, (l, span)) in links.iter().zip(spans).enumerate() {
        let Some(std::ops::Range { start, end }) = span else {
            continue;
        };
        // An unlinked credit is looked up by name, which can't tell it from a namesake in the row.
        let video_id = video_id.filter(|_| l.id.is_some() || !has_namesake(links, i));
        if l.id.is_none() && video_id.is_none() {
            continue;
        }
        let c0 = shown[..start].chars().count();
        let c1 = shown[..end].chars().count();
        let x0 = g.pos_from_cursor(egui::text::CCursor::new(c0)).min.x;
        let x1 = g.pos_from_cursor(egui::text::CCursor::new(c1)).min.x;
        if x1 - x0 < 2.0 {
            continue; // truncated away
        }
        let r = Rect::from_min_max(
            pos2(pos.x + x0, rect.top()),
            pos2(pos.x + x1, rect.bottom()),
        );
        let resp = ui.interact(
            r,
            ui.scope_id()
                .with(("artist-link", text, i, pos.x as i32, pos.y as i32)),
            Sense::click(),
        );
        let resp = named(resp, &l.name).on_hover_cursor(egui::CursorIcon::PointingHand);
        if resp.hovered() {
            ui.painter()
                .hline(r.x_range(), r.bottom() - 1.0, egui::Stroke::new(1.0, color));
        }
        if resp.clicked() {
            if let Some(id) = &l.id {
                acts.push(Action::Open(Target::Artist(id.clone())));
            } else if let Some(video_id) = video_id {
                let link = crate::link::Link::SongArtist {
                    video_id: video_id.to_owned(),
                    name: l.name.clone(),
                    ask: 0,
                };
                acts.push(Action::OpenLink(link, false));
            }
        }
    }
    ui.painter().galley(pos, g.clone(), color);
    if color.a() >= 16 {
        tip_if_elided(ui, rect, &g, text);
    }
    rect
}

/// Where each credit's name sits in `text` as displayed (read right to left if
/// `rtl_base`), in byte offsets. Only the first `kept` bytes of `text` show, then "…"
/// when that's not all of it. The names are found in reading order in the whole text,
/// each after the one before (a shorter name can also occur inside a preceding one), and
/// then followed through the reordering, so namesakes each keep their own place. A name
/// that doesn't show in full gets none: what's left of it may be just a namesake's
/// spelling (Bob of "Bobby").
fn credit_spans(
    text: &str,
    kept: usize,
    rtl_base: bool,
    links: &[Link],
) -> Vec<Option<std::ops::Range<usize>>> {
    let shown = if kept < text.len() {
        std::borrow::Cow::Owned(format!("{}…", &text[..kept]))
    } else {
        std::borrow::Cow::Borrowed(text)
    };
    let mut search_from = 0;
    links
        .iter()
        .map(|l| {
            if l.name.is_empty() {
                return None;
            }
            let start = search_from + text[search_from..].find(l.name.as_str())?;
            search_from = start + l.name.len();
            (search_from <= kept)
                .then(|| crate::bidi::visual_range(&shown, rtl_base, start..search_from))
        })
        .collect()
}

/// Whether another credit in the row has the same name as credit `i`: a name lookup
/// for it could answer with the other one's profile.
fn has_namesake(links: &[Link], i: usize) -> bool {
    let key = |l: &Link| l.name.trim().to_lowercase();
    let name = key(&links[i]);
    links
        .iter()
        .enumerate()
        .any(|(j, l)| j != i && key(l) == name)
}

pub fn icon_at(ui: &Ui, center: Pos2, glyph: char, size: f32, color: Color32) {
    // A theme's own icon for it. Most have none.
    if !crate::preset::active().app.icons.is_empty()
        && super::vector::name_of(glyph)
            .is_some_and(|name| super::vector::paint(ui, name, center, size * 1.1, color))
    {
        return;
    }
    // The same sharp heart a liked song shows, not the font's: menus show both (#505).
    if glyph == theme::icon::HEART {
        heart(ui, center, size, 0.0, color, color);
        return;
    }
    // Centred on the drawn shape: egui places these glyphs flush left in their box
    // (dropping the font's side bearing) and a little high, so box-centring is off.
    let g = ui
        .painter()
        .layout_no_wrap(glyph.to_string(), theme::icon_font(size), color);
    let ink = g.mesh_bounds;
    let pos = if ink.is_positive() {
        center - ink.center().to_vec2()
    } else {
        center - g.size() / 2.0
    };
    // Play is a triangle: centred on its box, its weight sits left. Centre its centroid.
    let pos = if glyph == theme::icon::PLAY {
        pos + vec2(0.083 * size, 0.0)
    } else {
        pos
    };
    ui.painter().galley(pos, g, color);
}

/// Heart drawn from its parametric curve: an outline, filled by `fill` (0..1). The
/// icon font only has the outline, and a liked song needs to read at a glance.
pub fn heart(ui: &Ui, center: Pos2, size: f32, fill: f32, outline: Color32, fill_color: Color32) {
    if fill > 0.0 {
        super::vector::heart(
            ui,
            center,
            size,
            true,
            theme::with_alpha(fill_color, fill * fill_color.a() as f32 / 255.0),
        );
    }
    super::vector::heart(ui, center, size, false, outline);
}

/// What shows something's on its way: a spinner, or in some themes a shape morphing.
pub fn loader(ui: &mut Ui) {
    if !crate::preset::active().app.morph_loader {
        ui.spinner();
        return;
    }
    let (rect, _) =
        ui.allocate_exact_size(Vec2::splat(ui.spacing().interact_size.y), Sense::hover());
    let t = ui.input(|i| i.time) as f32;
    let c = rect.center();
    let r = rect.width() * 0.46;
    // Lobes coming and going as it turns: 3, 5, 8, ...
    const SHAPES: [f32; 4] = [3.0, 5.0, 8.0, 12.0];
    let phase = t * 0.8;
    let (a, b) = (SHAPES[phase as usize % 4], SHAPES[(phase as usize + 1) % 4]);
    let k = theme::ease_in_out(phase.fract());
    let color = ui
        .ctx()
        .data(|d| d.get_temp::<Color32>(egui::Id::unique("accent")))
        .unwrap_or(theme::RED);
    let pts: Vec<Pos2> = (0..64)
        .map(|i| {
            let ang = i as f32 / 64.0 * std::f32::consts::TAU;
            let wave = |n: f32| (ang * n + t).cos() * 0.14;
            let rr = r * (0.82 + wave(a) * (1.0 - k) + wave(b) * k);
            c + vec2((ang + t * 0.5).cos(), (ang + t * 0.5).sin()) * rr
        })
        .collect();
    ui.painter()
        .add(egui::Shape::convex_polygon(pts, color, egui::Stroke::NONE));
    ui.ctx()
        .request_repaint_after(std::time::Duration::from_millis(33));
}

/// The theme's ring on what has keyboard focus.
pub fn focus_ring(ui: &Ui, resp: &Response, rect: Rect, radius: f32) {
    let Some(f) = crate::preset::active().app.controls.focus.as_ref() else {
        return;
    };
    if !resp.has_focus() {
        return;
    }
    let accent = ui
        .ctx()
        .data(|d| d.get_temp::<Color32>(egui::Id::unique("accent")))
        .unwrap_or(theme::RED);
    let c = crate::preset::paint(&f.color, accent);
    let outer = rect.expand(f.px + f.inner_px);
    ui.painter().rect_stroke(
        outer,
        radius + f.px + f.inner_px,
        egui::Stroke::new(f.px, c),
        egui::StrokeKind::Inside,
    );
    if f.inner_px > 0.0 {
        ui.painter().rect_stroke(
            rect.expand(f.inner_px),
            radius + f.inner_px,
            egui::Stroke::new(f.inner_px, Color32::BLACK),
            egui::StrokeKind::Inside,
        );
    }
}

/// A rounded rect in the theme's corners: a squircle where it has them.
pub fn fill_rounded(ui: &Ui, rect: Rect, radius: f32, fill: Color32) {
    if crate::preset::active().app.squircle && radius >= 4.0 {
        ui.painter().add(egui::Shape::convex_polygon(
            squircle(rect, radius),
            fill,
            egui::Stroke::NONE,
        ));
    } else {
        ui.painter().rect_filled(rect, radius, fill);
    }
}

/// The outline of `rect` with `corner-shape: superellipse(2)` corners of `r`.
pub fn squircle(rect: Rect, r: f32) -> Vec<Pos2> {
    const STEPS: usize = 10;
    let r = r.min(rect.width() / 2.0).min(rect.height() / 2.0);
    let mut pts = Vec::with_capacity((STEPS + 1) * 4);
    let corners = [
        (rect.right() - r, rect.top() + r, 1.0, -1.0, false),
        (rect.right() - r, rect.bottom() - r, 1.0, 1.0, true),
        (rect.left() + r, rect.bottom() - r, -1.0, 1.0, false),
        (rect.left() + r, rect.top() + r, -1.0, -1.0, true),
    ];
    for (cx, cy, sx, sy, flip) in corners {
        for i in 0..=STEPS {
            let a = i as f32 / STEPS as f32 * std::f32::consts::FRAC_PI_2;
            let a = if flip {
                std::f32::consts::FRAC_PI_2 - a
            } else {
                a
            };
            // |x|^4 + |y|^4 = 1: going around, x from 0 to 1 at the top right.
            // `cos` of a quarter turn comes out a hair below zero, and its root isn't a number.
            let (x, y) = (a.sin().max(0.0).sqrt(), a.cos().max(0.0).sqrt());
            pts.push(pos2(cx + sx * x * r, cy + sy * y * r));
        }
    }
    pts
}

/// Circular icon button with an animated hover halo.
pub fn icon_button(ui: &mut Ui, glyph: char, size: f32, name: &str, active: bool) -> Response {
    icon_button_turning(ui, glyph, size, name, active, None)
}

/// `icon_button` that grows and turns on hover: `[scale, degrees]`.
pub fn icon_button_turning(
    ui: &mut Ui,
    glyph: char,
    size: f32,
    name: &str,
    active: bool,
    hover: Option<[f32; 2]>,
) -> Response {
    let d = size + 16.0;
    let (rect, resp) = ui.allocate_exact_size(Vec2::splat(d), Sense::click());
    let resp = named(resp, name)
        .on_hover_text(name)
        .on_hover_cursor(egui::CursorIcon::PointingHand);
    let h = theme::anim_bool(ui.ctx(), resp.id.with("h"), resp.hovered(), 0.15);
    let c = &crate::preset::active().app.controls;
    let turned = hover.map_or(0.0, |_| {
        theme::anim_bool(ui.ctx(), resp.id.with("turn"), resp.hovered(), 0.3)
    });
    let [grow, degrees] = hover.map_or([1.0, 0.0], |[s, a]| [1.0 + (s - 1.0) * turned, a * turned]);
    if h > 0.0 {
        ui.painter()
            .circle_filled(rect.center(), d / 2.0 * grow, theme::glass(0.10 * h));
        if c.ghost_outline.max(c.hover_border) > 0.0 {
            ui.painter().circle_stroke(
                rect.center(),
                d / 2.0 * grow,
                egui::Stroke::new(1.0, theme::glass(c.ghost_outline.max(c.hover_border) * h)),
            );
        }
    }
    if c.press_fill > 0.0 && resp.is_pointer_button_down_on() {
        ui.painter()
            .circle_filled(rect.center(), d / 2.0, theme::glass(c.press_fill));
    }
    focus_ring(ui, &resp, rect, d / 2.0);
    let color = if active {
        theme::text()
    } else {
        theme::lerp_color(
            theme::with_alpha(theme::text_dim(), c.idle_alpha.clamp(0.5, 1.0)),
            theme::text(),
            h,
        )
    };
    let press = if resp.is_pointer_button_down_on() {
        c.press_scale
    } else {
        1.0 + (c.hover_scale - 1.0) * h
    };
    if degrees != 0.0 {
        icon_turned(
            ui,
            rect.center(),
            glyph,
            size * press * grow,
            color,
            degrees,
        );
    } else {
        icon_at(ui, rect.center(), glyph, size * press * grow, color);
    }
    resp
}

/// A font icon turned about its middle.
pub fn icon_turned(ui: &Ui, center: Pos2, glyph: char, size: f32, color: Color32, degrees: f32) {
    let g = ui
        .painter()
        .layout_no_wrap(glyph.to_string(), theme::icon_font(size), color);
    let ink = if g.mesh_bounds.is_positive() {
        g.mesh_bounds.center().to_vec2()
    } else {
        g.size() / 2.0
    };
    let angle = degrees.to_radians();
    // Text turns about the corner it's placed by.
    let pos = center - egui::emath::Rot2::from_angle(angle) * ink;
    ui.painter()
        .add(egui::epaint::TextShape::new(pos, g, color).with_angle(angle));
}

/// Dark or light text, whichever reads on `bg`.
pub fn contrast(bg: Color32) -> Color32 {
    let l = 0.299 * bg.r() as f32 + 0.587 * bg.g() as f32 + 0.114 * bg.b() as f32;
    if l > 150.0 {
        Color32::from_gray(20)
    } else {
        Color32::WHITE
    }
}

/// Rounded pill button. `primary` = white with dark text (YouTube Music's Play button).
pub fn pill(ui: &mut Ui, label: &str, glyph: Option<char>, primary: bool) -> Response {
    pill_button(ui, label, glyph, primary, true, None, None).0
}

/// How wide `pill` draws this label, for centering a row of them.
pub fn pill_width(ui: &Ui, label: &str, glyph: Option<char>) -> f32 {
    let text = galley(
        ui,
        label,
        theme::semibold(14.0),
        Color32::PLACEHOLDER,
        f32::INFINITY,
    );
    let content = text.size().x + if glyph.is_some() { 24.0 } else { 0.0 };
    if cfg!(any(target_os = "android", target_os = "ios")) {
        (content + 22.0).max(48.0)
    } else {
        content + 36.0
    }
}

/// Phone compact action: keep the normal pill hit target without enlarging its glyph.
#[cfg(any(target_os = "ios", target_os = "android"))]
pub(super) fn compact_action_pill(ui: &mut Ui, label: &str, glyph: char, primary: bool) -> Response {
    pill_button(ui, label, Some(glyph), primary, false, None, None).0
}

/// Bounded Artist action, preserving the full translated accessibility label.
#[cfg(any(target_os = "ios", target_os = "android"))]
pub(super) fn artist_pill(ui: &mut Ui, label: &str, glyph: Option<char>, primary: bool, width: f32) -> Response {
    pill_button(ui, label, glyph, primary, true, None, Some(width.max(48.0))).0
}

pub(super) fn unlike_pill(ui: &mut Ui, label: &str, wide: bool, target: egui::Id) -> bool {
    pill_button(ui, label, Some(icon::HEART), false, wide, Some(target), None).1
}

fn pill_button(
    ui: &mut Ui,
    label: &str,
    glyph: Option<char>,
    primary: bool,
    labelled: bool,
    unlike: Option<egui::Id>,
    max_width: Option<f32>,
) -> (Response, bool) {
    // Laid out once; the colour is given when it's painted.
    let icon_w = if glyph.is_some() { 24.0 } else { 0.0 };
    let text = galley(
        ui,
        label,
        theme::semibold(14.0),
        Color32::PLACEHOLDER,
        max_width.map_or(f32::INFINITY, |width| (width - icon_w - 22.0).max(10.0)),
    );
    let height = if cfg!(any(target_os = "android", target_os = "ios")) {
        48.0
    } else {
        38.0
    };
    let width = if labelled {
        pill_width(ui, label, glyph).min(max_width.unwrap_or(f32::INFINITY))
    } else {
        height
    };
    let (rect, resp) = ui.allocate_exact_size(vec2(width, height), Sense::click());
    let resp = named(resp, label).on_hover_cursor(egui::CursorIcon::PointingHand);
    let gesture = unlike.map(|target| super::ratings::like_gesture(ui, &resp, target, true, None));
    let h = theme::anim_bool(ui.ctx(), resp.id.with("h"), resp.hovered(), 0.15);
    let c = &crate::preset::active().app.controls;
    let accent = ui
        .ctx()
        .data(|d| d.get_temp::<Color32>(egui::Id::unique("accent")))
        .unwrap_or(theme::RED);
    let (fill, fg) = if primary && c.accent_primary {
        (
            theme::lerp_color(accent, Color32::WHITE, 0.12 * h),
            theme::on_fill(accent),
        )
    } else if primary {
        if theme::light() {
            (
                theme::lerp_color(theme::text(), Color32::BLACK, h),
                Color32::WHITE,
            )
        } else {
            (
                theme::lerp_color(Color32::from_gray(240), Color32::WHITE, h),
                Color32::from_gray(12),
            )
        }
    } else {
        (
            theme::glass(c.button_fill + c.button_hover * h),
            theme::text(),
        )
    };
    let r = rect.shrink(if resp.is_pointer_button_down_on() {
        (1.0 - c.press_scale) * 10.0
    } else {
        0.0
    });
    if let Some([y, blur, a]) = c.shadow {
        soft_shadow(ui, r.translate(vec2(0.0, y)), 19.0, blur, a);
    }
    ui.painter().rect_filled(r, 19.0, fill);
    if c.press_fill > 0.0 && !primary && resp.is_pointer_button_down_on() {
        ui.painter()
            .rect_filled(r, 19.0, theme::glass(c.press_fill));
    }
    let edge = c.ghost_outline + c.hover_border * h;
    if edge > 0.0 && !primary {
        ui.painter().rect_stroke(
            r,
            19.0,
            egui::Stroke::new(1.0, theme::glass(edge)),
            egui::StrokeKind::Inside,
        );
    }
    focus_ring(ui, &resp, r, 19.0);
    let mut x = if cfg!(any(target_os = "android", target_os = "ios")) {
        r.center().x - (text.size().x + icon_w) * 0.5
    } else {
        r.left() + 18.0
    };
    if let Some(gesture) = &gesture {
        let center = if labelled {
            pos2(x + 8.0, r.center().y)
        } else {
            r.center()
        };
        super::ratings::unlike_heart(ui, center, 17.0, 1.0, fg, fg, gesture.progress);
        if gesture.hint {
            super::ratings::unlike_hint(ui, &resp);
        }
        x += icon_w;
    } else if let Some(g) = glyph {
        let center = if !labelled && cfg!(any(target_os = "ios", target_os = "android")) {
            r.center()
        } else {
            pos2(x + 8.0, r.center().y)
        };
        icon_at(ui, center, g, 17.0, fg);
        x += icon_w;
    }
    if labelled {
        ui.painter()
            .galley(pos2(x, r.center().y - text.size().y / 2.0), text, fg);
    }
    let activated = gesture.map_or_else(|| resp.clicked(), |gesture| gesture.activate);
    (resp, activated)
}

/// A round button the height of a [`pill`], for a menu of what doesn't need a button of its own.
pub fn more_pill(ui: &mut Ui, name: &str) -> Response {
    let side = if cfg!(any(target_os = "android", target_os = "ios")) {
        48.0
    } else {
        38.0
    };
    let (rect, resp) = ui.allocate_exact_size(Vec2::splat(side), Sense::click());
    let resp = named(resp, name).on_hover_cursor(egui::CursorIcon::PointingHand);
    let open = egui::Popup::is_id_open(ui.ctx(), egui::Popup::default_response_id(&resp));
    let h = theme::anim_bool(ui.ctx(), resp.id.with("h"), resp.hovered() || open, 0.15);
    ui.painter()
        .circle_filled(rect.center(), 19.0, theme::glass(0.10 + 0.08 * h));
    icon_at(
        ui,
        rect.center(),
        icon::ELLIPSIS_VERTICAL,
        18.0,
        theme::text(),
    );
    resp
}

/// Selectable chip (home moods, library tabs).
pub fn chip(ui: &mut Ui, label: &str, selected: bool) -> Response {
    chip_impl(ui, label, selected, 0.0, cfg!(any(target_os = "android", target_os = "ios")),false)
}

/// A chip at least `width` wide, its label in the middle: a row of them sharing a width.
pub fn chip_at_least(ui: &mut Ui, label: &str, selected: bool, width: f32) -> Response {
    chip_impl(ui, label, selected, width, cfg!(any(target_os = "android", target_os = "ios")),false)
}

/// Exact mobile panel slot. Accessible full label, bounded visible label;
/// long translations cannot push the trailing Like circle off a narrow phone.
#[cfg(any(target_os = "android", target_os = "ios"))]
pub(super) fn chip_exact(ui:&mut Ui,label:&str,selected:bool,width:f32)->Response {
    chip_impl(ui,label,selected,width,true,true)
}
fn chip_impl(ui: &mut Ui, label: &str, selected: bool, width: f32, mobile: bool, exact: bool) -> Response {
    let chips = &crate::preset::active().app.chip_look;
    let weight = if mobile || selected {
        chips.selected_weight.unwrap_or(chips.weight)
    } else {
        chips.weight
    };
    let text = if exact {
        galley(ui,label,theme::weighted(weight,13.5),Color32::PLACEHOLDER,(width-12.0).max(10.0))
    } else {
        ui.painter().layout_no_wrap(label.to_owned(),theme::weighted(weight,13.5),Color32::PLACEHOLDER)
    };
    // A mobile filter keeps the same font and hit target throughout selection.
    let text_width = text.size().x;
    let (rect, resp) = ui.allocate_exact_size(
        vec2(
            if exact {
                width.max(48.0)
            } else if cfg!(any(target_os = "android", target_os = "ios")) {
                (text_width + 22.0).max(width).max(48.0)
            } else {
                (text.size().x + 28.0).max(width)
            },
            if cfg!(any(target_os = "android", target_os = "ios")) {
                chips.height.max(48.0)
            } else {
                chips.height
            },
        ),
        Sense::click(),
    );
    let resp = named(resp, label).on_hover_cursor(egui::CursorIcon::PointingHand);
    let h = theme::anim_bool(ui.ctx(), resp.id.with("h"), resp.hovered(), 0.15);
    let s = if mobile && theme::anim_off() {
        u8::from(selected) as f32
    } else if mobile {
        let s = theme::anim_bool_soft(ui.ctx(), resp.id.with("s"), selected, 0.22);
        // The state is already committed; make the first frame legible while
        // the remaining fill and foreground glide to their new colours.
        if selected { s.max(0.18) } else { s.min(0.82) }
    } else {
        theme::anim_bool(ui.ctx(), resp.id.with("s"), selected, 0.2)
    };
    use crate::preset::ChipStyle;
    let look = crate::preset::active();
    let style = look.app.chip;
    let radius = look
        .app
        .chip_radius
        .unwrap_or((look.chrome.radius * 0.55).clamp(4.0, 17.0));
    let accent = ui
        .ctx()
        .data(|d| d.get_temp::<Color32>(egui::Id::unique("accent")))
        .unwrap_or(theme::RED);
    let (on_fill, on_fg) = match style {
        ChipStyle::Accent => (accent, theme::on_fill(accent)),
        ChipStyle::Tonal => (theme::glass(0.2), accent),
        ChipStyle::Ghost => (theme::glass(0.2), theme::text()),
        _ => (theme::text(), theme::on_text()),
    };
    // A theme's own selected colours are for dark pages, and go as a pair.
    let on_fill = if chips.selected_fill.is_empty() || theme::light() {
        on_fill
    } else {
        theme::with_alpha(
            crate::preset::paint(&chips.selected_fill, accent),
            chips.selected_alpha,
        )
    };
    let on_fg = if chips.selected_text.is_empty() || theme::light() {
        on_fg
    } else {
        crate::preset::paint(&chips.selected_text, accent)
    };
    let (rest, more) = match style {
        ChipStyle::Outline => (0.0, 0.04),
        ChipStyle::Ghost => (0.1, 0.05),
        _ => (0.09, 0.06),
    };
    let off_fill = theme::glass(chips.fill.unwrap_or(rest) + chips.hover.unwrap_or(more) * h);
    let fill = theme::lerp_color(off_fill, on_fill, s);
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let rect = super::mobile::pressed_rect(rect, super::mobile::press_in(ui, &resp));
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    let rect = {
        let press = crate::preset::active().app.controls.press_chips;
        let rect = if press < 1.0 && resp.is_pointer_button_down_on() {
            Rect::from_center_size(rect.center(), rect.size() * press)
        } else { rect };
        rect.translate(vec2(0.0, -chips.hover_lift * h))
    };
    // In a segmented row the inner corners are small, the row's ends round by the gap's side.
    let radius = chips.segmented.map_or(radius, |[_, inner, _]| inner);
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let radius = if look.id == crate::preset::DEFAULT_ID {
        rect.height() / 2.0
    } else {
        radius
    };
    ui.painter().rect_filled(rect, radius, fill);
    #[cfg(any(target_os = "ios", target_os = "android"))]
    if look.id == crate::preset::DEFAULT_ID {
        super::mobile::glass_edge(ui, rect, radius);
    }
    if chips.border > 0.0 {
        ui.painter().rect_stroke(
            rect,
            radius,
            egui::Stroke::new(1.0, theme::glass(chips.border)),
            egui::StrokeKind::Inside,
        );
    }
    focus_ring(ui, &resp, rect, radius);
    match style {
        ChipStyle::Outline => {
            ui.painter().rect_stroke(
                rect,
                radius,
                egui::Stroke::new(1.0, theme::glass(0.3 * (1.0 - s))),
                egui::StrokeKind::Inside,
            );
        }
        ChipStyle::Ghost => {
            ui.painter().rect_stroke(
                rect,
                radius,
                egui::Stroke::new(1.0, theme::glass(0.2)),
                egui::StrokeKind::Inside,
            );
        }
        _ => {}
    }
    let off_fg = if chips.text_color.is_empty() || theme::light() {
        theme::text()
    } else {
        crate::preset::paint(&chips.text_color, accent)
    };
    let fg = theme::lerp_color(off_fg, on_fg, s);
    ui.painter()
        .galley(rect.center() - text.size() / 2.0, text, fg);
    resp
}

/// A selectable chip in the app's own look, whatever the theme. Now playing's tabs, always
/// drawn dark.
pub fn default_chip(ui: &mut Ui, label: &str, selected: bool) -> Response {
    let look = crate::preset::get(crate::preset::DEFAULT_ID);
    let text = ui.painter().layout_no_wrap(
        label.to_owned(),
        theme::semibold(13.5),
        Color32::PLACEHOLDER,
    );
    let (rect, resp) = ui.allocate_exact_size(vec2(text.size().x + 28.0, 34.0), Sense::click());
    let resp = named(resp, label).on_hover_cursor(egui::CursorIcon::PointingHand);
    let h = theme::anim_bool(ui.ctx(), resp.id.with("h"), resp.hovered(), 0.15);
    let s = theme::anim_bool(ui.ctx(), resp.id.with("s"), selected, 0.2);
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let rect = super::mobile::pressed_rect(rect, super::mobile::press_in(ui, &resp));
    let radius = (look.chrome.radius * 0.55).clamp(4.0, 17.0);
    let off_fill = Color32::from_white_alpha(((0.09 + 0.06 * h) * 255.0) as u8);
    ui.painter()
        .rect_filled(rect, radius, theme::lerp_color(off_fill, theme::TEXT, s));
    focus_ring(ui, &resp, rect, radius);
    let fg = theme::lerp_color(theme::TEXT, Color32::from_gray(15), s);
    ui.painter()
        .galley(rect.center() - text.size() / 2.0, text, fg);
    resp
}

/// The size to fetch an image at for `px` pixels: rounded up to a few fixed steps, so
/// resizing the window doesn't fetch a new size every frame and small covers (rows,
/// sidebar, player bar) share one download.
fn fetch_px(px: u32) -> u32 {
    const STEPS: [u32; 9] = [60, 120, 180, 240, 360, 544, 720, 960, 1200];
    STEPS.into_iter().find(|&s| s >= px).unwrap_or(1200)
}

/// The cover URL to paint at `px`: that size once it has loaded, else the size shown
/// last for the same cover. A cover that changes size (going full screen, resizing the
/// window) keeps showing instead of blanking until the new size arrives, or for good
/// if that download fails.
fn steady_url(ctx: &egui::Context, base: &str, px: u32) -> String {
    let want = sized(base, px);
    let id = egui::Id::unique(("cover-shown", base));
    let ready = matches!(
        egui::Image::new(want.as_str()).load_for_size(ctx, Vec2::splat(px as f32)),
        Ok(egui::load::TexturePoll::Ready { .. })
    );
    if ready {
        ctx.data_mut(|d| d.insert_temp(id, px));
        return want;
    }
    match ctx.data(|d| d.get_temp::<u32>(id)) {
        Some(shown) if shown != px => sized(base, shown),
        _ => want,
    }
}

/// Paint a cover image (square-cropped, CDN-resized) with a placeholder underneath.
pub fn paint_cover(ui: &Ui, rect: Rect, thumbs: &[Thumb], radius: f32, zoom: f32) {
    cover_shown(ui, rect, thumbs, radius, zoom);
}

/// The album cover tilted toward `tilt`, with `radius` corners. The flat cover is cut into
/// rings, so the perspective doesn't kink the picture across a few long triangles, and its
/// edge fades out over about a pixel, so the tilted outline stays smooth.
pub fn paint_preview_cover(
    ui: &Ui,
    rect: Rect,
    thumbs: &[Thumb],
    side: f32,
    radius: f32,
    tilt: Vec2,
) {
    use std::f32::consts::FRAC_PI_2;
    let ppp = ui.ctx().pixels_per_point();
    let px = fetch_px((side * ppp) as u32);
    let Some(thumb) = pick_thumb(thumbs, px.min(544)) else {
        return;
    };
    let url = steady_url(ui.ctx(), &thumb.url, px);
    let Ok(egui::load::TexturePoll::Ready { texture }) =
        egui::Image::new(url.as_str()).load_for_size(ui.ctx(), rect.size())
    else {
        paint_cover_px(ui, rect, thumbs, radius, 1.0, px);
        return;
    };
    let uv = thumb.square_uv();
    let half = rect.width() * 0.5;
    let (sin_x, cos_x) = tilt.y.sin_cos();
    let (sin_y, cos_y) = tilt.x.sin_cos();
    // From the flat cover (centered on zero, `half` to a side) to the screen.
    let project = |p: Vec2| {
        let (x, y) = (p.x / half, p.y / half);
        let depth = x * sin_y + y * sin_x * cos_y;
        rect.center()
            + vec2(x * cos_y - y * sin_x * sin_y, y * cos_x) * (half / (1.0 - depth * 0.36))
    };
    // Kept inside the picture: past it, a letterboxed thumbnail has its bars.
    let tex = |p: Vec2| {
        let t = (p / (2.0 * half) + Vec2::splat(0.5)).clamp(Vec2::ZERO, Vec2::splat(1.0));
        pos2(egui::lerp(uv.x_range(), t.x), egui::lerp(uv.y_range(), t.y))
    };

    // The outline, as points with their outward normals: each corner's arc, then the
    // straight side to the next corner in a few steps.
    let radius = radius.clamp(1.0, half);
    let arc = ((radius * ppp).sqrt() * 2.0).clamp(4.0, 24.0) as usize;
    const SIDE_STEPS: usize = 8;
    let corners = [
        vec2(1.0, 1.0),
        vec2(-1.0, 1.0),
        vec2(-1.0, -1.0),
        vec2(1.0, -1.0),
    ];
    let mut outline: Vec<(Vec2, Vec2)> = Vec::new();
    for (i, corner) in corners.iter().enumerate() {
        let center = *corner * (half - radius);
        let start = i as f32 * FRAC_PI_2;
        for step in 0..=arc {
            let normal = Vec2::angled(start + FRAC_PI_2 * step as f32 / arc as f32);
            outline.push((center + normal * radius, normal));
        }
        let normal = Vec2::angled(start + FRAC_PI_2);
        let (from, to) = (
            center + normal * radius,
            corners[(i + 1) % 4] * (half - radius) + normal * radius,
        );
        for step in 1..SIDE_STEPS {
            outline.push((
                from + (to - from) * (step as f32 / SIDE_STEPS as f32),
                normal,
            ));
        }
    }

    // Ring 0 is the faded edge just outside the outline, ring 1 the opaque edge just inside,
    // and the rest smaller copies of it down to the middle. Premultiplied, so the fade has no
    // dark fringe.
    const RINGS: u32 = 8;
    let feather = 1.25 / ppp;
    let mut mesh = egui::Mesh::with_texture(texture.id);
    let mut vertex = |p: Vec2, color| {
        mesh.vertices.push(egui::epaint::Vertex {
            pos: project(p),
            uv: tex(p),
            color,
        })
    };
    for &(p, normal) in &outline {
        vertex(p + normal * feather * 0.5, Color32::TRANSPARENT);
    }
    for ring in 0..RINGS {
        let scale = 1.0 - ring as f32 / RINGS as f32;
        for &(p, normal) in &outline {
            vertex((p - normal * feather * 0.5) * scale, Color32::WHITE);
        }
    }
    vertex(Vec2::ZERO, Color32::WHITE);
    let n = outline.len() as u32;
    let middle = n * (RINGS + 1);
    for ring in 0..=RINGS {
        for k in 0..n {
            let (a, b) = (ring * n + k, ring * n + (k + 1) % n);
            if ring < RINGS {
                mesh.indices.extend([a, b, a + n, a + n, b, b + n]);
            } else {
                mesh.indices.extend([a, b, middle]);
            }
        }
    }
    ui.painter().add(egui::Shape::mesh(mesh));
}

/// A cover from an existing local file beats a slow network image. Its loader reads the
/// tagged bytes asynchronously; pending stays a skeleton and an absent tag falls back.
fn downloaded_cover_shown(ui: &Ui, rect: Rect, track: &Track, radius: f32, zoom: f32) -> bool {
    if !ui.is_rect_visible(rect) { return true; }
    if !crate::downloads::is_listed(track) { return false; }
    let url = format!("{}{}", crate::images::FILE_COVER, track.id);
    let uv = match egui::Image::new(url.as_str()).load_for_size(ui.ctx(), rect.size()) {
        Ok(egui::load::TexturePoll::Ready { texture }) => {
            let size = texture.size;
            let edge = size.x.min(size.y).max(1.0);
            Rect::from_center_size(pos2(0.5, 0.5), vec2(edge / size.x.max(1.0), edge / size.y.max(1.0)) / zoom.max(1.0))
        }
        Ok(egui::load::TexturePoll::Pending { .. }) => Rect::from_min_max(Pos2::ZERO, pos2(1.0, 1.0)),
        Err(_) => return false,
    };
    ui.painter().rect_filled(rect, radius, theme::glass_panel(0.07));
    remote_shown(ui, &url, rect, radius, uv, Color32::WHITE)
}

/// [`paint_cover`], false when there's none to show: no thumbnail, or it couldn't be had.
fn cover_shown(ui: &Ui, rect: Rect, thumbs: &[Thumb], radius: f32, zoom: f32) -> bool {
    let px = (rect.width() * ui.ctx().pixels_per_point()) as u32;
    cover_px_shown(ui, rect, thumbs, radius, zoom, px)
}

/// [`paint_cover`] fetching the image at `px` rather than the drawn size. A cover that
/// animates in size must ask for one fixed size: every new size is a new download,
/// blank until it arrives.
pub fn paint_cover_px(ui: &Ui, rect: Rect, thumbs: &[Thumb], radius: f32, zoom: f32, px: u32) {
    cover_px_shown(ui, rect, thumbs, radius, zoom, px);
}

fn cover_px_shown(ui: &Ui, rect: Rect, thumbs: &[Thumb], radius: f32, zoom: f32, px: u32) -> bool {
    if !ui.is_rect_visible(rect) {
        return true;
    }
    let px = fetch_px(px);
    ui.painter()
        .rect_filled(rect, radius, theme::glass_panel(0.07));
    let Some(t) = pick_thumb(thumbs, px.min(544)) else {
        icon_at(
            ui,
            rect.center(),
            icon::MUSIC,
            rect.width() * 0.3,
            theme::text_faint(),
        );
        return false;
    };
    let mut uv = t.square_uv();
    if zoom > 1.0 {
        // Zoom by cropping the UV rect: stays inside the rounded corners.
        let c = uv.center();
        let half = uv.size() / (2.0 * zoom);
        uv = Rect::from_center_size(c, half * 2.0);
    }
    let url = steady_url(ui.ctx(), &t.url, px);
    let shown = remote_shown(ui, &url, rect, radius, uv, Color32::WHITE);
    // A video's thumbnail is listed at most 480 tall, a square of 480 from it: a bigger
    // cover gets YouTube's 720 one once it's there.
    if px > t.height
        && let Some(big) = crate::model::ytimg_max(&t.url)
    {
        // Always 16:9, whatever shape the listed one was.
        let wide = Thumb {
            url: String::new(),
            width: 1280,
            height: 720,
        }
        .square_uv();
        paint_when_ready(
            ui,
            &big,
            rect,
            radius,
            if zoom > 1.0 {
                Rect::from_center_size(wide.center(), wide.size() / zoom)
            } else {
                wide
            },
        );
    }
    shown
}

/// `url` over what's painted at `rect`, once it has loaded: nothing meanwhile, nor if it
/// fails, so what's under it shows.
pub fn paint_when_ready(ui: &Ui, url: &str, rect: Rect, radius: f32, uv: Rect) {
    if matches!(
        egui::Image::new(url).load_for_size(ui.ctx(), rect.size()),
        Ok(egui::load::TexturePoll::Ready { .. })
    ) {
        paint_remote(ui, url, rect, radius, uv, Color32::WHITE);
    }
}

/// [`paint_cover_px`] with its own corners.
pub fn paint_cover_corners(ui: &Ui, rect: Rect, thumbs: &[Thumb], corners: CornerRadius, px: u32) {
    let px = fetch_px(px);
    ui.painter().rect_filled(rect, corners, theme::glass(0.07));
    let Some(t) = pick_thumb(thumbs, px.min(544)) else {
        return;
    };
    let url = steady_url(ui.ctx(), &t.url, px);
    if let Ok(egui::load::TexturePoll::Ready { texture }) =
        egui::Image::new(url).load_for_size(ui.ctx(), rect.size())
    {
        egui::Image::from_texture(texture)
            .uv(t.square_uv())
            .corner_radius(corners)
            .paint_at(ui, rect);
    }
}

/// Paint the cover cropped to fill `rect` (any aspect), tinted, for full-bleed backdrops.
pub fn paint_cover_fill(ui: &Ui, rect: Rect, thumbs: &[Thumb], tint: Color32) {
    let ppp = ui.ctx().pixels_per_point();
    let px = fetch_px((rect.width().max(rect.height()) * ppp) as u32).clamp(200, 1200);
    let Some(t) = pick_thumb(thumbs, px) else {
        return;
    };
    let uv = t.square_uv();
    // Crop the square to the rect's aspect ratio, keeping the centre.
    let aspect = rect.width() / rect.height().max(1.0);
    let size = if aspect >= 1.0 {
        vec2(uv.width(), uv.height() / aspect)
    } else {
        vec2(uv.width() * aspect, uv.height())
    };
    let url = steady_url(ui.ctx(), &t.url, px);
    paint_remote(
        ui,
        &url,
        rect,
        0.0,
        Rect::from_center_size(uv.center(), size),
        tint,
    );
}

/// Start loading a cover at `px` without drawing it, so it's ready when it appears.
pub fn preload_cover(ctx: &egui::Context, thumbs: &[Thumb], px: u32) {
    let px = fetch_px(px);
    if let Some(t) = pick_thumb(thumbs, px.min(544)) {
        let _ = egui::Image::new(sized(&t.url, px)).load_for_size(ctx, Vec2::splat(px as f32));
    }
}

/// The cover as a disc rotated by `angle` (radians): a textured triangle fan, since
/// egui's image rotation doesn't round corners. Fetched at `px` (see [`paint_cover_px`]).
pub fn paint_disc(
    ui: &Ui,
    center: Pos2,
    r: f32,
    thumbs: &[Thumb],
    angle: f32,
    tint: Color32,
    px: u32,
) {
    ui.painter()
        .circle_filled(center, r, theme::glass_panel(0.07));
    let px = fetch_px(px);
    let Some(t) = pick_thumb(thumbs, px.min(544)) else {
        return;
    };
    let url = steady_url(ui.ctx(), &t.url, px);
    // While it loads, the loader wakes the UI once it's ready.
    let Ok(egui::load::TexturePoll::Ready { texture }) =
        egui::Image::new(url).load_for_size(ui.ctx(), Vec2::splat(r * 2.0))
    else {
        return;
    };
    paint_disc_texture(ui, center, r, texture, t.square_uv(), angle, tint);
}

fn paint_disc_texture(
    ui: &Ui, center: Pos2, r: f32, texture: egui::load::SizedTexture,
    uv: Rect, angle: f32, tint: Color32,
) {
    let (uc, uh) = (uv.center(), uv.width() / 2.0);
    let mut mesh = egui::Mesh::with_texture(texture.id);
    mesh.vertices.push(egui::epaint::Vertex {
        pos: center,
        uv: uc,
        color: tint,
    });
    let ppp = ui.ctx().pixels_per_point();
    // Enough sides that a big disc doesn't show them, and an edge that fades over about
    // a pixel: a mesh isn't antialiased, so a hard edge shows as steps.
    let n = ((r * ppp * 0.75) as u32).clamp(96, 480);
    let feather = 1.0 / ppp;
    let (inner, outer) = (|i: u32| 1 + 2 * i, |i: u32| 2 + 2 * i);
    for i in 0..=n {
        let a = i as f32 / n as f32 * std::f32::consts::TAU;
        let (s, c) = a.sin_cos();
        let (sr, cr) = (a - angle).sin_cos();
        let rim = uc + vec2(cr * uh, sr * uv.height() / 2.0);
        mesh.vertices.push(egui::epaint::Vertex {
            pos: center + vec2(c, s) * (r - feather / 2.0),
            uv: rim,
            color: tint,
        });
        mesh.vertices.push(egui::epaint::Vertex {
            pos: center + vec2(c, s) * (r + feather / 2.0),
            uv: rim,
            color: Color32::TRANSPARENT,
        });
        if i > 0 {
            let p = i - 1;
            mesh.add_triangle(0, inner(p), inner(i));
            mesh.add_triangle(inner(p), outer(p), inner(i));
            mesh.add_triangle(outer(p), outer(i), inner(i));
        }
    }
    ui.painter().add(egui::Shape::mesh(mesh));
}

/// Both the morph and settled phone disc request the same fixed physical tier,
/// using the final (unpressed) artwork width, not an animated drawn radius.
#[cfg(any(test, target_os = "ios", target_os = "android"))]
pub(super) fn mobile_disc_target_px(width: f32, ppp: f32) -> u32 {
    fetch_px(((width * ppp).ceil() as u32).max(160))
}

// The two visible disc textures are leased from the existing cache. The
// gate only owns the current target and one outgoing image, never a library.
#[cfg(any(test, target_os = "ios", target_os = "android"))]
#[derive(Clone)]
struct MobileDiscArt {
    song: String,
    uri: String,
    hint: egui::load::SizeHint,
    uv: Rect,
    px: u32,
}

#[cfg(any(test, target_os = "ios", target_os = "android"))]
#[derive(Clone)]
struct MobileDiscGate<T> {
    song: String,
    generation: u64,
    requested_px: u32,
    since: f64,
    audio_since: Option<f64>,
    committed: bool,
    shown: Option<(MobileDiscArt, T)>,
    candidate: Option<(MobileDiscArt, T)>,
    outgoing: Option<(MobileDiscArt, T)>,
    fade_at: Option<f64>,
    unpinnable: bool,
}
#[cfg(any(test, target_os = "ios", target_os = "android"))]
impl<T> Default for MobileDiscGate<T> {
    fn default() -> Self {
        Self { song: String::new(), generation: 0, requested_px: 0, since: 0.0,
            audio_since: None, committed: false, shown: None, candidate: None,
            outgoing: None, fade_at: None, unpinnable: false }
    }
}
#[cfg(any(test, target_os = "ios", target_os = "android"))]
impl<T> MobileDiscGate<T> {
    fn begin(&mut self, song: &str, generation: u64, px: u32, now: f64) {
        self.generation = generation;
        if self.song == song {
            self.requested_px = self.requested_px.max(px);
            return;
        }
        self.song = song.to_owned();
        self.requested_px = px;
        self.since = now;
        self.audio_since = None;
        self.committed = false;
        self.candidate = None;
        self.outgoing = None;
        self.fade_at = None;
        self.unpinnable = false;
        // shown is the previous artwork, held only until this request settles.
    }
    fn needs(&self, want: &MobileDiscArt) -> bool {
        want.song == self.song && ![self.shown.as_ref(), self.candidate.as_ref()]
            .into_iter().flatten().any(|(art, _)| art.song == want.song && art.px >= want.px)
    }
    fn accept(&mut self, art: MobileDiscArt, tex: T, now: f64, reduced: bool) {
        if !self.needs(&art) { return; }
        self.unpinnable = false;
        if self.committed {
            let empty = self.shown.is_none();
            self.shown = Some((art, tex));
            // A same-song sharper tier replaces the previous tier without a
            // flash. A late first cover fades in from the placeholder.
            if empty && !reduced { self.fade_at = Some(now); }
        } else {
            self.candidate = Some((art, tex));
        }
    }
    fn settle(&mut self, audio_ready: bool, color_ready: bool, failed: bool, now: f64, reduced: bool) -> bool {
        if self.committed { return false; }
        if audio_ready { self.audio_since.get_or_insert(now); }
        let deadline = (self.since + 5.0).min(self.audio_since.map_or(f64::INFINITY, |at| at + 1.5));
        if !(audio_ready && color_ready && (self.candidate.is_some() || failed)) && now < deadline {
            return false;
        }
        let old = self.shown.take();
        self.shown = self.candidate.take();
        self.committed = true;
        if self.shown.is_some() && !reduced {
            self.outgoing = old.filter(|(art, _)| art.song != self.song);
            self.fade_at = Some(now);
        } else {
            self.outgoing = None;
            self.fade_at = None;
        }
        true
    }
    fn fade(&mut self, now: f64, reduced: bool) -> f32 {
        let t = if reduced { 1.0 } else {
            self.fade_at.map_or(1.0, |start| ((now - start) / 0.38).clamp(0.0, 1.0) as f32)
        };
        if t >= 1.0 {
            self.outgoing = None;
            self.fade_at = None;
        }
        t * t * (3.0 - 2.0 * t)
    }
    // A synchronous Next/Prev can advance the queue after App::ui's gate
    // update, but before the expanded disc is painted in that same pass.
    // Paint the last presented texture/blend, and let next frame's update
    // own the new target. Never request or tier-up the mismatched track here.
    fn paint_plan(&mut self, song: &str, px: u32, now: f64, reduced: bool) -> (bool, bool, f32) {
        let matching = self.song == song;
        let upgrade = matching && px > self.requested_px;
        if upgrade { self.requested_px = px; }
        (matching, !matching || upgrade, self.fade(now, reduced))
    }
    fn deadline(&self) -> f64 {
        (self.since + 5.0).min(self.audio_since.map_or(f64::INFINITY, |at| at + 1.5))
    }
}

#[cfg(any(target_os = "ios", target_os = "android"))]
fn mobile_disc_gate_id() -> egui::Id { egui::Id::unique("mobile-disc-presentation") }

#[cfg(any(target_os = "ios", target_os = "android"))]
pub(super) fn clear_mobile_disc(ctx: &egui::Context) {
    ctx.data_mut(|d| d.remove::<MobileDiscGate<egui::TextureHandle>>(mobile_disc_gate_id()));
}

/// Once per foreground UI frame, before background/accent paint. The loader
/// asks only for the current requested cover, never a future song or audio.
#[cfg(any(target_os = "ios", target_os = "android"))]
pub(super) fn update_mobile_disc(
    ctx: &egui::Context, track: &Track, generation: u64, px: u32,
    audio_ready: bool, color_ready: bool, now: f64,
) -> (bool, bool) {
    use egui::load::{SizeHint, TexturePoll};
    let id = mobile_disc_gate_id();
    let mut state = ctx.data(|d| d.get_temp::<MobileDiscGate<egui::TextureHandle>>(id)).unwrap_or_default();
    state.begin(&track.id, generation, fetch_px(px), now);
    let px = state.requested_px;
    let desired = pick_thumb(&track.thumbs, px.min(544)).map(|t| MobileDiscArt {
        song: track.id.clone(), uri: sized(&t.url, px), px,
        hint: SizeHint::Size {width:px, height:px, maintain_aspect_ratio:true}, uv:t.square_uv(),
    });
    let mut failed = desired.is_none();
    let reduced = theme::anim_off();
    if let Some(want) = desired && state.needs(&want) {
        match ctx.try_load_texture(&want.uri, egui::TextureOptions::LINEAR, want.hint) {
            Ok(TexturePoll::Ready{..}) => {
                if let Some(handle) = crate::images::pin_ready_texture(ctx, &want.uri, want.hint, egui::TextureOptions::LINEAR) {
                    state.accept(want, handle, now, reduced);
                } else {
                    // Oversized or non-custom-loader images cannot be pinned.
                    // Draw through the ordinary cache after the gate settles.
                    state.unpinnable = true;
                    failed = true;
                }
            }
            Ok(TexturePoll::Pending{..}) => {}
            Err(_) => { failed = true; }
        }
    }
    let committed_now = state.settle(audio_ready, color_ready, failed, now, reduced);
    let _ = state.fade(now, reduced);
    let committed = state.committed;
    // No continuous repaint while waiting: loader completion wakes the UI.
    // The deadline alone guarantees stale art is released even if paused.
    if !committed && ctx.input(|i| i.focused && i.viewport().occluded != Some(true)) {
        ctx.request_repaint_after(std::time::Duration::from_secs_f64((state.deadline()-now).max(0.0)));
    }
    ctx.data_mut(|d| d.insert_temp(id, state));
    (committed, committed_now)
}

/// The mini, morph, full and returning Song pane all use one pinned image.
/// Drawing never downgrades to the mini tier or asks for a new song by itself.
#[cfg(any(target_os = "ios", target_os = "android"))]
pub(super) fn paint_mobile_disc(
    ui: &Ui, center: Pos2, r: f32, track: &Track, angle: f32, tint: Color32, px: u32,
) {
    ui.painter().circle_filled(center,r,theme::glass_panel(0.07));
    let ctx = ui.ctx();
    let id = mobile_disc_gate_id();
    let Some(mut state) = ctx.data(|d| d.get_temp::<MobileDiscGate<egui::TextureHandle>>(id)) else { return };
    let px = fetch_px(px);
    let (matching, repaint, fade) = state.paint_plan(&track.id, px, ctx.input(|i| i.time), theme::anim_off());
    if repaint && ctx.input(|i| i.focused && i.viewport().occluded != Some(true)) {
        ctx.request_repaint();
    }
    let paint = |art: &MobileDiscArt, handle: &egui::TextureHandle, tint| {
        paint_disc_texture(ui,center,r,egui::load::SizedTexture::from_handle(handle),art.uv,angle,tint);
    };
    if let Some((art, handle)) = &state.outgoing { paint(art, handle, tint); }
    if let Some((art, handle)) = &state.shown {
        paint(art,handle,tint.gamma_multiply(fade));
    } else if matching && state.committed && state.unpinnable {
        paint_disc(ui,center,r,&track.thumbs,angle,tint,px);
    }
    if fade < 1.0 { super::pace::mobile_transition_frame(ctx); }
    ctx.data_mut(|d| d.insert_temp(id,state));
}

#[cfg(test)]
mod mobile_disc_art_tests {
    use super::*;
    fn key(song:&str,px:u32)->MobileDiscArt {
        MobileDiscArt {song:song.to_owned(),uri:format!("{song}-{px}"), px,
            hint:egui::load::SizeHint::Size{width:px,height:px,maintain_aspect_ratio:true},
            uv:Rect::from_min_max(pos2(0.0,0.0),pos2(1.0,1.0))}
    }
    #[test]
    fn disc_target_is_quantized_and_uses_final_width() {
        assert_eq!(fetch_px(160),180);
        assert_eq!(mobile_disc_target_px(320.0,3.0),960);
        assert_eq!(mobile_disc_target_px(319.0,3.0),960);
        assert_eq!(mobile_disc_target_px(32.0,3.0),180);
    }
    #[test]
    fn gate_holds_old_until_audio_art_and_color_then_fades() {
        let mut g=MobileDiscGate::default();
        g.begin("a",1,960,0.0); g.accept(key("a",960),7,0.0,false);
        assert!(g.settle(true,true,false,0.0,false)); g.fade(0.3,false);
        g.begin("b",2,960,1.0); g.accept(key("b",960),11,1.1,false);
        assert!(!g.settle(false,true,false,1.1,false));
        assert!(!g.settle(true,false,false,1.2,false));
        assert_eq!(g.shown.as_ref().unwrap().1,7);
        assert!(g.settle(true,true,false,1.3,false));
        assert_eq!(g.outgoing.as_ref().unwrap().1,7);
        assert_eq!(g.shown.as_ref().unwrap().1,11);
        assert!((g.fade(1.49,false)-0.5).abs()<0.01);
        assert_eq!(g.fade(1.69,false),1.0); assert!(g.outgoing.is_none());
    }
    #[test]
    fn same_track_tier_retained_rapid_skip_and_timeout_drop_stale() {
        let mut g=MobileDiscGate::default();
        g.begin("a",1,960,0.0);g.accept(key("a",960),7,0.0,true);
        assert!(g.settle(true,true,false,0.0,true));
        g.begin("a",2,180,100.0);
        assert!(!g.needs(&key("a",180)));assert_eq!(g.requested_px,960);
        g.begin("b",3,960,101.0);g.accept(key("b",960),11,101.1,false);
        g.begin("c",4,960,101.2);
        assert!(g.candidate.is_none());assert!(!g.needs(&key("b",960)));
        assert!(!g.settle(true,false,false,101.3,false));
        assert!(g.settle(true,false,false,102.81,false));
        assert!(g.shown.is_none() && g.outgoing.is_none());
        g.accept(key("c",960),13,103.0,true);
        assert_eq!(g.shown.as_ref().unwrap().1,13);
        g.begin("d",5,960,104.0);
        assert!(g.settle(false,false,false,109.0,false));
        assert!(g.shown.is_none());
    }
    #[test]
    fn synchronous_next_paints_previous_disc_without_a_blank_frame() {
        let mut g=MobileDiscGate::default();
        g.begin("a",1,180,0.0); g.accept(key("a",180),7,0.0,true);
        assert!(g.settle(true,true,false,0.0,true));
        // App::ui ran for A; the dock advances to B before the disc paints.
        let (matching,repaint,fade) = g.paint_plan("b",960,0.1,false);
        assert!(!matching && repaint);
        assert_eq!(g.song,"a");
        assert_eq!(g.requested_px,180); // no new request from the paint pass
        assert_eq!(g.shown.as_ref().unwrap().1,7);
        assert_eq!(fade,1.0);
        // Next normal gate update for B keeps A fully opaque underneath B.
        g.begin("b",2,960,0.2); g.accept(key("b",960),11,0.2,false);
        assert!(g.settle(true,true,false,0.3,false));
        let (matching,_,fade)=g.paint_plan("b",960,0.3,false);
        assert!(matching && fade==0.0);
        assert_eq!(g.outgoing.as_ref().unwrap().1,7);
        assert_eq!(g.shown.as_ref().unwrap().1,11);
        // Another same-pass skip during the fade continues the exact blend.
        let (matching,repaint,fade)=g.paint_plan("c",960,0.49,false);
        assert!(!matching && repaint && (fade-0.5).abs()<0.01);
        assert_eq!(g.outgoing.as_ref().unwrap().1,7);
        assert_eq!(g.shown.as_ref().unwrap().1,11);
    }
    #[test]
    fn failed_image_and_reduced_motion_never_keep_old() {
        let mut g=MobileDiscGate::default();
        g.begin("a",1,180,0.0);g.accept(key("a",180),7,0.0,true);
        g.settle(true,true,false,0.0,true);
        g.begin("b",2,180,1.0);
        assert!(g.settle(true,true,true,1.0,false));assert!(g.shown.is_none());
        g.accept(key("b",180),11,1.1,true);
        assert_eq!(g.fade(1.1,true),1.0);assert!(g.outgoing.is_none());
    }
}

/// Album/playlist/artist/song card with hover zoom, scrim and a play button. `pin`: see
/// `card_menu_contents`.
pub fn card(
    ui: &mut Ui,
    c: &Card,
    width: f32,
    liked: bool,
    pin: Option<Side>,
    acts: &mut Vec<Action>,
) {
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let caption_height = {
        // Two title rows, then the entire subtitle/menu hit box. Keep a level shelf.
        let cl = &crate::preset::active().app.card_look;
        let font = theme::weighted(cl.title_weight, cl.title_px);
        let title_line = ui.fonts_mut(|f| f.row_height(&font)).ceil();
        (14.0 + 2.0 * title_line + 8.0 + 15.0).max(58.0)
    };
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    let caption_height = 58.0;
    let height = width + caption_height;
    let (rect, resp) = ui.allocate_exact_size(vec2(width, height), Sense::click());
    if !ui.is_rect_visible(rect) {
        return;
    }
    let resp = named(resp, &c.title).on_hover_cursor(egui::CursorIcon::PointingHand);
    // `pointer_on`, not hovered: the play button on top takes the hover, and the
    // card must stay "hovered" while the pointer is on it or the button would vanish.
    let h = theme::anim_bool(ui.ctx(), resp.id.with("h"), pointer_on(&resp), 0.22);
    // Keep the play affordance's existing hover logic below; only suppress
    // pointer-driven art movement and tint while a finger scrolls.
    let art_hover = if cfg!(any(target_os = "ios", target_os = "android")) { 0.0 } else { h };
    let look = &crate::preset::active().app;
    let cl = &look.card_look;
    // The whole picture lifting on hover, inside the space it's been given.
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let pressed = touch_press_visual(&resp);
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    let pressed = resp.is_pointer_button_down_on();
    let press = if pressed {
        look.controls.press_cards
    } else {
        1.0
    };
    let img = Rect::from_center_size(
        rect.min + Vec2::splat(width / 2.0) - vec2(0.0, cl.lift_px * art_hover),
        Vec2::splat(width * (1.0 + (cl.hover_scale - 1.0) * art_hover) * press),
    );
    let radius = if c.round {
        width / 2.0
    } else {
        theme::card_radius().min(width / 2.0)
    };
    if let Some([y, blur, a]) = cl.shadow.filter(|_| cl.shadow_rest || art_hover > 0.0) {
        soft_shadow(
            ui,
            img.translate(vec2(0.0, y)),
            radius,
            blur,
            if cl.shadow_rest { a } else { a * art_hover },
        );
    }
    if look.card_fill > 0.0 {
        ui.painter()
            .rect_filled(rect, radius, theme::glass(look.card_fill));
    }
    if look.card_stroke > 0.0 {
        ui.painter().rect_stroke(
            rect,
            radius,
            egui::Stroke::new(1.0, theme::glass(look.card_stroke)),
            egui::StrokeKind::Inside,
        );
    }
    paint_cover(
        ui,
        img,
        &c.thumbs,
        radius,
        1.0 + cl.image_zoom * art_hover * theme::hover_k(),
    );
    if art_hover > 0.0 && !c.round {
        ui.painter()
            .rect_filled(img, radius, theme::shade(cl.image_dim * art_hover));
    }
    if let Target::Album(id) | Target::Playlist(id) = &c.target {
        download_veil(ui, img, radius, id);
    }
    if cl.image_outline > 0.0 {
        ui.painter().rect_stroke(
            img,
            radius,
            egui::Stroke::new(1.0, theme::glass(cl.image_outline)),
            egui::StrokeKind::Inside,
        );
    }
    // Play button rises into the corner on hover; on the playing item it stays up
    // and shows pause.
    let active = active_state(ui, &c.target);
    let h = if active.is_some() || (cfg!(any(target_os = "ios", target_os = "android"))
        && width >= 88.0 && !matches!(c.target, Target::Song(_))) { 1.0 } else { h };
    let mut play_hit = false;
    if h > 0.01 {
        let center = if cl.play_center {
            img.center()
        } else {
            img.right_bottom() + vec2(-30.0, -30.0 + 8.0 * (1.0 - h))
        };
        let prect = Rect::from_center_size(center, Vec2::splat(cl.play_px.max(32.0)));
        let hit = if cfg!(any(target_os = "ios", target_os = "android")) {
            Rect::from_center_size(center, Vec2::splat(prect.width().max(44.0))).intersect(rect)
        } else { prect };
        let p = ui.interact(hit, resp.id.with("play"), Sense::click());
        let playing = active == Some(true);
        let label = if playing {
            crate::tr!("player-pause-item", title = c.title.as_str())
        } else {
            crate::tr!("player-play-item", title = c.title.as_str())
        };
        let p = named(p, &label).on_hover_cursor(egui::CursorIcon::PointingHand);
        let ph = theme::anim_bool(ui.ctx(), p.id.with("h"), p.hovered(), 0.12);
        let accent = ui
            .ctx()
            .data(|d| d.get_temp::<Color32>(egui::Id::unique("accent")))
            .unwrap_or(theme::RED);
        let rest_a = egui::lerp(
            cl.play_alpha..=cl.play_hover_alpha.unwrap_or(cl.play_alpha),
            ph,
        ) * h;
        let back = crate::preset::hex(&cl.play_color)
            .map_or(theme::shade(rest_a), |c| theme::with_alpha(c, rest_a));
        let back = if cl.play_hover_accent {
            theme::lerp_color(back, accent, ph)
        } else {
            back
        };
        if let Some(g) = look.glass.card_play {
            crate::shader::frost(
                ui.painter(),
                Rect::from_center_size(center, prect.size() + Vec2::splat(4.0 * ph)),
                crate::shader::Frost {
                    look: g,
                    radius: 999.0,
                    opacity: h,
                    fade: 0.0,
                },
            );
        }
        let play_r = (prect.width() / 2.0 + 2.0 * ph) * (1.0 + (cl.play_hover_scale - 1.0) * ph);
        if !cl.play_bare {
            ui.painter().circle_filled(center, play_r, back);
        }
        if cl.play_ring > 0.0 {
            ui.painter().circle_stroke(
                center,
                play_r - 0.5,
                egui::Stroke::new(1.0, theme::with_alpha(Color32::WHITE, cl.play_ring * h)),
            );
        }
        let glyph_c = crate::preset::hex(&cl.play_glyph_color).unwrap_or(Color32::WHITE);
        play_pause_glyph(
            ui,
            center,
            cl.play_glyph_px * (1.0 + (cl.play_hover_scale - 1.0) * ph),
            theme::with_alpha(glyph_c, h),
            playing,
        );
        play_hit = p.clicked();
    }
    let tcolor = theme::text();
    let title = galley_wrapped(
        ui,
        &c.title,
        theme::weighted(cl.title_weight, cl.title_px),
        tcolor,
        width,
        2,
    );
    let title_h = title.size().y;
    let caption_top = if cfg!(any(target_os = "ios", target_os = "android")) {
        img.bottom().min(rect.top() + width)
    } else { img.bottom() };
    let title_pos = pos2(rect.left(), caption_top + 10.0);
    galley_tipped(ui, title_pos, title, tcolor, &c.title);
    let sub_y = caption_top + 14.0 + title_h;
    // A playlist kept downloaded is marked at the start of its subtitle.
    let mark_w = if kept_downloaded(ui, &c.target) {
        DOWNLOAD_MARK_W
    } else {
        0.0
    };
    if mark_w > 0.0 {
        download_mark(ui, rect.left(), sub_y + 8.0, 1.0);
    }
    linked_text(
        ui,
        pos2(rect.left() + mark_w, sub_y),
        &c.subtitle,
        &c.links,
        theme::regular(13.0),
        theme::with_alpha(theme::text_dim(), cl.subtitle_alpha),
        width - 36.0 - mark_w,
        acts,
    );
    // On the subtitle line, whose width leaves room for it, so a two-line title never sits under it.
    let more_rect =
        Rect::from_center_size(pos2(rect.right() - 16.0, sub_y + 8.0), Vec2::splat(30.0));
    let more = more_button(
        ui,
        more_rect,
        resp.id.with("more"),
        crate::tr!("ui-options"),
    );
    let behavior = if matches!(c.target, Target::Song(_)) {
        egui::PopupCloseBehavior::CloseOnClickOutside
    } else {
        egui::PopupCloseBehavior::CloseOnClick
    };
    menu_popup(&more)
        .close_behavior(behavior)
        .show(|ui| card_menu_contents(ui, c, liked, pin, acts));
    // Right-click anywhere on the card opens the same menu, even on the play button,
    // a linked name or ⋮, which take the click themselves.
    right_click_menu(&resp)
        .close_behavior(behavior)
        .show(|ui| card_menu_contents(ui, c, liked, pin, acts));

    if play_hit {
        match &c.target {
            _ if active.is_some() => acts.push(Action::TogglePlay),
            Target::Song(t) => acts.push(Action::Open(Target::Song(t.clone()))),
            t => acts.push(Action::PlayCollection(t.clone(), false)),
        }
    } else if resp.clicked() && !more.clicked() {
        acts.push(Action::Open(c.target.clone()));
    }
}

/// Whether the playlist `target` is kept downloaded (its menu's Keep downloaded).
pub fn kept_downloaded(ui: &Ui, target: &Target) -> bool {
    let Target::Playlist(id) = target else {
        return false;
    };
    ui.ctx()
        .data(|d| d.get_temp::<std::sync::Arc<Vec<String>>>(egui::Id::unique("kept-downloaded")))
        .is_some_and(|k| k.contains(id))
}

/// Room the download mark takes at the start of a line, its gap after included.
pub const DOWNLOAD_MARK_W: f32 = 18.0;

/// The mark of a downloaded song or a playlist kept downloaded, at the start of a line
/// whose middle is `y`: an arrow down in a filled circle, as other music apps show it.
/// `alpha` fades it with the line it's on.
pub fn download_mark(ui: &Ui, x: f32, y: f32, alpha: f32) {
    let accent = ui
        .ctx()
        .data(|d| d.get_temp::<Color32>(egui::Id::unique("accent")))
        .unwrap_or(theme::RED);
    let c = pos2(x + 6.5, y);
    ui.painter()
        .circle_filled(c, 6.5, theme::with_alpha(accent, alpha));
    // Dark or white, whichever reads better on the accent.
    let ink = egui::Stroke::new(1.4, theme::with_alpha(theme::on_fill(accent), alpha));
    ui.painter()
        .line_segment([c + vec2(0.0, -3.5), c + vec2(0.0, 3.2)], ink);
    ui.painter().line(
        vec![c + vec2(-2.8, 0.6), c + vec2(0.0, 3.4), c + vec2(2.8, 0.6)],
        ink,
    );
}

/// While the album or playlist `id` downloads, its whole cover darkens, then the darkness
/// recedes from the bottom with the progress, so more and more of the picture shows in its
/// true colours. When the download ends what's left of it fades away.
pub fn download_veil(ui: &Ui, img: Rect, radius: f32, id: &str) {
    let ctx = ui.ctx();
    let runs = ctx.data(|d| {
        d.get_temp::<std::sync::Arc<Vec<(String, f32)>>>(egui::Id::unique("download-progress"))
    });
    let now = runs
        .as_ref()
        .and_then(|r| r.iter().find(|(k, _)| k == id))
        .map(|&(_, p)| p);
    // Where it got to, while it shows; not downloading and gone, there's nothing to do.
    let held = egui::Id::unique(("download-veil-held", id));
    let Some(last) = now.or_else(|| ctx.data(|d| d.get_temp::<f32>(held))) else {
        return;
    };
    let on = theme::anim_bool(ctx, ("download-veil-on", id), now.is_some(), 0.35);
    // The progress shows once the cover is fully dark; fading out, it holds where it was.
    let target = match now {
        Some(f) if on >= 0.999 => f,
        Some(_) => 0.0,
        None => last,
    };
    let p = theme::anim(ctx, ("download-veil", id), target, 0.5);
    if now.is_none() && on <= 0.001 {
        // Gone: a next download of it starts from a dark cover again.
        ctx.data_mut(|d| d.remove::<f32>(held));
        ctx.animate_value_with_time(egui::Id::unique(("download-veil", id)), 0.0, 0.0);
        return;
    }
    ctx.data_mut(|d| d.insert_temp(held, p));
    if p >= 0.999 {
        return;
    }
    let y = egui::lerp(img.bottom()..=img.top(), p);
    // The cover's own rounded shape, dimmed above the progress; the contrast is the edge.
    ui.painter()
        .with_clip_rect(Rect::from_min_max(img.min, pos2(img.right(), y)))
        .rect_filled(img, radius, theme::shade(0.62 * on));
}

/// A playlist's place in the sidebar, where its menu can change it.
#[derive(Clone, Copy, Default)]
pub struct Side {
    pub pinned: bool,
    /// Left out of the sidebar.
    pub hidden: bool,
}

/// A card's menu. `pin`: the playlist's place in the sidebar, where pinning or hiding it is offered.
pub fn card_menu_contents(
    ui: &mut Ui,
    c: &Card,
    liked: bool,
    pin: Option<Side>,
    acts: &mut Vec<Action>,
) {
    match &c.target {
        Target::Song(t) => song_menu(ui, t, c.album.as_deref(), liked, None, None, acts),
        t => {
            menu_body(ui, crate::preset::active().app.menu_look.min_px);
            if menu_action(ui, Some(icon::PLAY), crate::tr!("ui-play")) {
                acts.push(Action::PlayCollection(t.clone(), false));
            }
            if menu_action(ui, Some(icon::SHUFFLE), crate::tr!("ui-shuffle-play")) {
                acts.push(Action::PlayCollection(t.clone(), true));
            }
            if matches!(t, Target::Album(_) | Target::Playlist(_)) {
                if menu_action(ui, Some(icon::SKIP_FORWARD), crate::tr!("player-play-next")) {
                    acts.push(Action::QueueCollection(t.clone(), true));
                }
                if menu_action(ui, Some(icon::LIST_MUSIC), crate::tr!("ui-add-queue")) {
                    acts.push(Action::QueueCollection(t.clone(), false));
                }
            }
            if menu_action(ui, None, crate::tr!("settings-open")) {
                acts.push(Action::Open(t.clone()));
            }
            if let Target::Album(id) = t
                && let Some(saved) = super::saved::album(id).filter(|_| !crate::ytm::uploaded(id))
                && menu_action(
                    ui,
                    Some(icon::LIBRARY),
                    if saved {
                        crate::tr!("ui-remove-library")
                    } else {
                        crate::tr!("ui-save-library")
                    },
                )
            {
                acts.push(Action::SaveToLibrary(t.clone(), !saved));
            }
            // Only an item whose Listen again card, signed in, carried the pin toggle.
            if pin.is_none()
                && let Some(pinned) = crate::ytm::speed_dial(t)
                && menu_action(
                    ui,
                    Some(if pinned { icon::PIN_OFF } else { icon::PIN }),
                    if pinned {
                        crate::tr!("widget-unpin-speed-dial")
                    } else {
                        crate::tr!("widget-pin-speed-dial")
                    },
                )
            {
                acts.push(Action::SpeedDial(t.clone(), !pinned));
            }
            if matches!(t, Target::Album(_) | Target::Playlist(_))
                && menu_action(ui, Some(icon::DOWNLOAD), crate::tr!("settings-download"))
            {
                acts.push(Action::DownloadMany(Some(t.clone()), c.title.clone(), None));
            }
            // Its songs aren't known here: shown when they went in its own folder.
            if let Target::Album(id) | Target::Playlist(id) = t
                && crate::downloads::has_list_folder(id)
                && menu_action(
                    ui,
                    Some(icon::FOLDER_OPEN),
                    if cfg!(any(target_os = "ios", target_os = "android")) {
                        crate::tr!("settings-downloads")
                    } else {
                        crate::tr!("widget-show-in-folder")
                    },
                )
            {
                #[cfg(any(target_os = "ios", target_os = "android"))]
                acts.push(Action::Go(super::Page::Library(super::LibTab::Downloads)));
                #[cfg(not(any(target_os = "ios", target_os = "android")))]
                crate::downloads::show_list(id, &[]);
            }
            if let (Some(Side { pinned, hidden }), Target::Playlist(id)) = (pin, t) {
                if menu_action(
                    ui,
                    Some(if pinned { icon::PIN_OFF } else { icon::PIN }),
                    if pinned {
                        crate::tr!("widget-unpin-playlist")
                    } else {
                        crate::tr!("widget-pin-playlist")
                    },
                ) {
                    acts.push(Action::Pin(id.clone(), !pinned));
                }
                if menu_action(
                    ui,
                    None,
                    if hidden {
                        crate::tr!("widget-show-in-sidebar")
                    } else {
                        crate::tr!("widget-hide-from-sidebar")
                    },
                ) {
                    acts.push(Action::HideInSidebar(id.clone(), !hidden));
                }
            }
            if super::actions::shareable(t) {
                menu_divider(ui);
                if menu_action(ui, None, crate::tr!("ui-copy-link")) {
                    acts.push(Action::Share(t.clone()));
                }
            }
        }
    }
}

pub fn more_button(ui: &mut Ui, rect: Rect, id: egui::Id, label: &str) -> Response {
    let response = named(ui.interact(rect, id, Sense::click()), label)
        .on_hover_cursor(egui::CursorIcon::PointingHand);
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let highlighted = touch_press_visual(&response);
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    let highlighted = response.hovered();
    if highlighted
        || egui::Popup::is_id_open(ui.ctx(), egui::Popup::default_response_id(&response))
    {
        ui.painter()
            .rect_filled(rect, theme::corner(7.0), theme::glass(0.16));
    }
    let lit = if crate::preset::active().app.card_look.menu_hover_accent {
        ui.ctx()
            .data(|d| d.get_temp::<Color32>(egui::Id::unique("accent")))
            .unwrap_or(theme::RED)
    } else {
        theme::text()
    };
    let color = if highlighted {
        lit
    } else {
        theme::text_dim()
    };
    if crate::preset::active().app.row_look.menu_dots_across {
        for dx in [-5.5, 0.0, 5.5] {
            ui.painter()
                .circle_filled(rect.center() + vec2(dx, 0.0), 1.7, color);
        }
    } else {
        icon_at(ui, rect.center(), icon::ELLIPSIS_VERTICAL, 18.0, color);
    }
    response
}

/// Frosts behind an open popup and lets it pop in, as the theme has it.
fn popup_extras(ctx: &egui::Context, id: egui::Id, open: bool) {
    let opened = id.with("opened");
    if !open {
        ctx.data_mut(|d| d.remove::<f64>(opened));
        #[cfg(any(target_os = "ios", target_os = "android"))]
        ctx.set_transform_layer(
            egui::LayerId::new(egui::Order::Foreground, id),
            egui::emath::TSTransform::IDENTITY,
        );
        return;
    }
    #[cfg(any(target_os = "ios", target_os = "android"))]
    if crate::shader::glass_enabled() {
        // Record the start of this menu's own paint list, before its frame.
        // The real frame bounds are only known after Popup::show has laid out
        // the rows, including any changes in language, keyboard or submenu.
        let layer = egui::LayerId::new(egui::Order::Foreground, id);
        let first = ctx.graphics(|g| g.get(layer).map_or(0, |p| p.next_idx().0));
        let pass = ctx.cumulative_pass_nr();
        ctx.data_mut(|d| {
            let (nr, menus) = d.get_temp_mut_or_default::<(u64, Vec<(egui::LayerId, usize, bool)>)>(
                egui::Id::unique("mobile-frost-menus"),
            );
            if *nr != pass {
                *nr = pass;
                menus.clear();
            }
            menus.push((layer, first, theme::light()));
        });
    }
    let look = &crate::preset::active().app;
    let now = ctx.input(|i| i.time);
    let since = ctx.data_mut(|d| *d.get_temp_mut_or_insert_with(opened, || now));
    ctx.data_mut(|d| d.insert_temp(egui::Id::unique("menu-opened"), since));
    // Off: the menu is open at full size from its first frame.
    let since = if theme::anim_off() {
        f64::NEG_INFINITY
    } else {
        since
    };
    if look.menu_look.item_slide > 0.0 && now - since < theme::secs(0.2) {
        ctx.request_repaint();
    }
    let pop = look.menu_look.pop;
    // Keep each preset's animation; phones also gently open plain menus.
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let pop = pop.or(Some([0.97, 0.16]));
    let scale = match pop {
        Some([from, secs]) => {
            let t = ((now - since) as f32 / theme::secs(f64::from(secs.max(0.01))) as f32)
                .clamp(0.0, 1.0);
            if t < 1.0 {
                ctx.request_repaint();
            }
            egui::lerp(from..=1.0, theme::ease_out(t))
        }
        None => 1.0,
    };
    let Some(rect) = ctx.memory(|m| m.area_rect(id)) else {
        return;
    };
    // Set every frame, so the zoom's last frame leaves the menu at full size.
    let c = rect.center().to_vec2();
    let layer = egui::LayerId::new(egui::Order::Foreground, id);
    ctx.set_transform_layer(
        layer,
        egui::emath::TSTransform::from_translation(c)
            * egui::emath::TSTransform::from_scaling(scale)
            * egui::emath::TSTransform::from_translation(-c),
    );
    if let Some(glass) = look.glass.menu {
        // In the menu's own layer, before its frame, so it frosts all that's under the menu
        // and zooms with it. A layer of its own fell under Settings' sheet once the menu had
        // been closed, and the sheet's rows showed sharp through the menu (#727).
        let radius = ctx.global_style().visuals.menu_corner_radius.nw as f32;
        crate::shader::frost(
            &ctx.layer_painter(layer),
            rect,
            crate::shader::Frost {
                look: glass,
                radius,
                opacity: 1.0,
                fade: 0.0,
            },
        );
    }
}

/// Match only egui's real Frame::paint rectangle (or its shadow+frame group),
/// never a menu row. The invisible sizing pass has no visible fill.
#[cfg(any(target_os = "ios", target_os = "android"))]
fn popup_frame_rect(shape: &egui::Shape, area: Rect) -> Option<&egui::epaint::RectShape> {
    match shape {
        egui::Shape::Rect(r) if r.blur_width == 0.0 && r.fill.a() > 0
            && r.brush.is_none()
            && (r.rect.min - area.min).length() <= 2.0
            && (r.rect.max - area.max).length() <= 2.0 => Some(r),
        egui::Shape::Vec(shapes) => shapes.iter().find_map(|s| popup_frame_rect(s, area)),
        _ => None,
    }
}

#[cfg(any(target_os = "ios", target_os = "android"))]
fn replace_popup_fill(shape: &mut egui::Shape, frame_rect: Rect, marker: &mut Option<egui::Shape>) {
    match shape {
        egui::Shape::Rect(r) if r.rect == frame_rect && r.blur_width == 0.0 && r.fill.a() > 0 => {
            if let Some(marker) = marker.take() {
                // Preserve egui's original outline; wrapper group keeps the
                // original shadow underneath and the content rows above it.
                r.fill = Color32::TRANSPARENT;
                *shape = egui::Shape::Vec(vec![marker, egui::Shape::Rect(r.clone())]);
            }
        }
        egui::Shape::Vec(shapes) => {
            for shape in shapes {
                replace_popup_fill(shape, frame_rect, marker);
                if marker.is_none() { break; }
            }
        }
        _ => {}
    }
}

/// Insert one actual mobile popup backdrop after its layout, into the frame's
/// original paint position. Egui still owns every popup/row hit rect and animation.
#[cfg(any(target_os = "ios", target_os = "android"))]
pub(super) fn mobile_menu_frost(app: &super::App, ctx: &egui::Context) {
    let Some((pass, menus)) = ctx.data_mut(|d| {
        d.remove_temp::<(u64, Vec<(egui::LayerId, usize, bool)>)>(egui::Id::unique("mobile-frost-menus"))
    }) else { return; };
    if pass != ctx.cumulative_pass_nr() || !app.glass_on {
        return;
    }
    // The deepest visible submenu gets the lens if one is open. The parent
    // remains readable with its original frame, rather than requesting an
    // additional blur and risking ambiguous/expensive nested backdrop passes.
    for (layer, first, light) in menus.into_iter().rev() {
        let Some(area) = ctx.memory(|m| m.area_rect(layer.id)) else { continue; };
        let found = ctx.graphics(|g| {
            g.get(layer)?.all_entries().enumerate().skip(first).take(3)
                .find_map(|(i, entry)| {
                    let r = popup_frame_rect(&entry.shape, area)?;
                    (entry.clip_rect.intersects(r.rect)).then(|| (
                        egui::layers::ShapeIdx(i), r.rect, f32::from(r.corner_radius.nw)
                    ))
                })
        });
        let Some((slot, bounds, radius)) = found else { continue; };
        let transform = ctx.layer_transform_to_global(layer)
            .unwrap_or(egui::emath::TSTransform::IDENTITY);
        let previous = theme::set_mode(ctx, light);
        let mut marker = Some(super::mobile::frost_popup_transformed(app, bounds, transform, radius));
        theme::set_mode(ctx, previous);
        ctx.graphics_mut(|g| {
            if let Some(list) = g.get_mut(layer) {
                list.mutate_shape(slot, |entry| replace_popup_fill(&mut entry.shape, bounds, &mut marker));
            }
        });
        if marker.is_none() { break; }
    }
}

/// Frost behind an open dialog, and the line along its bottom if the theme has only that.
/// `id` is the dialog's `Order::Foreground` area, and this runs before the area is shown.
pub fn modal_extras(ctx: &egui::Context, id: egui::Id) {
    let look = &crate::preset::active().app;
    let Some(rect) = ctx.memory(|m| m.area_rect(id)) else {
        return;
    };
    if let Some(glass) = look.glass.dialog {
        // In the dialog's own layer, before its frame, as a menu's. A layer of its own fell
        // under Settings' sheet once the dialog had been closed, and the sheet's rows showed
        // sharp through it (#727).
        let layer = egui::LayerId::new(egui::Order::Foreground, id);
        crate::shader::frost(
            &ctx.layer_painter(layer),
            rect,
            crate::shader::Frost {
                look: glass,
                radius: theme::menu_radius() as f32,
                opacity: 1.0,
                fade: 0.0,
            },
        );
    }
    if look.dialog_bottom_line {
        let p = ctx.layer_painter(egui::LayerId::new(
            egui::Order::Tooltip,
            egui::Id::unique("dialog-line"),
        ));
        p.hline(
            rect.x_range(),
            rect.bottom(),
            egui::Stroke::new(1.0, theme::glass(look.menu_border.max(0.2))),
        );
    }
}

/// A button's menu, in the theme's look.
pub fn menu_popup<'a>(resp: &Response) -> egui::Popup<'a> {
    let id = egui::Popup::default_response_id(resp);
    popup_extras(&resp.ctx, id, egui::Popup::is_id_open(&resp.ctx, id));
    egui::Popup::menu(resp).frame(theme::menu_frame(&resp.ctx.global_style()))
}

/// A menu that a right-click anywhere on `resp` opens at the pointer, even over the
/// buttons and links inside it, which take the click themselves. Any other click on
/// it closes the menu.
pub fn right_click_menu<'a>(resp: &Response) -> egui::Popup<'a> {
    menu_popup(resp)
        .open_memory(if resp.container_secondary_clicked() {
            Some(egui::SetOpenCommand::Bool(true))
        } else if resp.container_clicked() {
            Some(egui::SetOpenCommand::Bool(false))
        } else {
            None
        })
        .at_pointer_fixed()
}

/// A right-click menu, in the theme's look.
pub fn context_popup<'a>(resp: &Response) -> egui::Popup<'a> {
    let id = egui::Popup::default_response_id(resp);
    popup_extras(&resp.ctx, id, egui::Popup::is_id_open(&resp.ctx, id));
    egui::Popup::context_menu(resp).frame(theme::menu_frame(&resp.ctx.global_style()))
}

/// Sets up a menu or dropdown: `width` wide, or as wide as its widest [`menu_action`] or
/// [`menu_choice`] needs (a translation can run longer than the English the width was
/// picked for), with a small gap between rows so two highlights (picked and hovered)
/// never run together.
#[cfg(any(target_os = "ios", target_os = "android"))]
fn mobile_menu_limit(ui: &Ui) -> egui::Vec2 {
    let safe = ui.ctx().content_rect();
    let margin = ui.spacing().menu_margin;
    let bottom = super::mobile::keyboard_top(ui.ctx()).unwrap_or(safe.bottom()).min(safe.bottom());
    // Leave room for the actual popup frame, its border and both safe edges.
    vec2((safe.width() - f32::from(margin.left) - f32::from(margin.right) - 12.0).max(1.0),
         (bottom - safe.top() - f32::from(margin.top) - f32::from(margin.bottom) - 12.0).max(1.0))
}

/// Only the mobile long song/action menus use this scroll viewport. egui's
/// existing popup owns dismissal and all actions; no second overlay or hit owner.
pub(super) fn mobile_menu_scroll<R>(ui: &mut Ui, body: impl FnOnce(&mut Ui) -> R) -> R {
    #[cfg(any(target_os = "ios", target_os = "android"))]
    {
        use egui::scroll_area::ScrollSource;
        let limit = mobile_menu_limit(ui);
        let scroll = &mut ui.spacing_mut().scroll;
        scroll.floating = true;
        scroll.floating_allocated_width = 0.0;
        return egui::ScrollArea::vertical().id_salt("mobile-action-menu")
            .max_height(limit.y).min_scrolled_height(0.0)
            .scroll_source(ScrollSource::ALL)
            .auto_shrink([false, true]).show_native(ui, body).inner;
    }
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    { body(ui) }
}

pub fn menu_body(ui: &mut Ui, width: f32) {
    // A menu's first frame is egui's invisible sizing pass: there the rows widen the menu
    // themselves, so it is placed at its full width before it shows. After that, it takes
    // the widest the rows asked for in the frame before.
    let widest = if ui.is_sizing_pass() {
        0.0
    } else {
        ui.ctx()
            .data(|d| d.get_temp::<(u64, f32)>(widest_id(ui)))
            .map_or(0.0, |(_, w)| w)
    };
    let width = width.max(widest);
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let width = width.min(mobile_menu_limit(ui).x);
    ui.set_width(width);
    ui.spacing_mut().item_spacing = vec2(0.0, 2.0);
}

/// Where a menu's rows keep the widest of them in a frame, and which frame: under the
/// menu's own layer, as each popup has one.
fn widest_id(ui: &Ui) -> egui::Id {
    ui.layer_id().id.with("menu-widest")
}

/// A thin line between groups of menu rows.
pub fn menu_divider(ui: &mut Ui) {
    ui.add_space(5.0);
    let (r, _) = ui.allocate_exact_size(vec2(ui.available_width(), 1.0), Sense::hover());
    ui.painter()
        .rect_filled(r.shrink2(vec2(8.0, 0.0)), 0.0, theme::glass_panel(0.08));
    ui.add_space(5.0);
}

pub fn menu_action(ui: &mut Ui, glyph: Option<char>, label: &str) -> bool {
    menu_row(ui, glyph, label, true, None)
}

/// A menu row for one of several choices (a Sort menu's orders), ticked when it's the one
/// on. Looks like [`menu_action`]'s rows, the tick where their icons go.
pub fn menu_choice(ui: &mut Ui, label: &str, on: bool) -> bool {
    menu_row(ui, on.then_some(icon::CHECK), label, false, None)
}

/// A menu row with only its label: no icon, and no arrow in its place.
pub fn menu_plain(ui: &mut Ui, label: &str) -> bool {
    menu_row(ui, None, label, false, None)
}

/// A menu row that opens `contents` beside the menu, on hover or click; an arrow at its
/// end says so. Looks like [`menu_action`]'s rows, and what it opens like [`menu_popup`].
pub fn menu_submenu(ui: &mut Ui, glyph: Option<char>, label: &str, contents: impl FnOnce(&mut Ui)) {
    use egui::containers::menu::{MenuConfig, SubMenu};
    let (response, _) = menu_row_at(ui, glyph, label, true, None, true);
    let id = SubMenu::id_from_widget_id(response.id);
    // The menu's own rows below this one keep the time it opened, so they don't slide in
    // again with the submenu's.
    let menu_opened = ui
        .ctx()
        .data(|d| d.get_temp::<f64>(egui::Id::unique("menu-opened")));
    popup_extras(ui.ctx(), id, submenu_open(ui, id));
    // egui frames a submenu with the window's fill; the menu's frame differs from it only there.
    let config = MenuConfig::find(ui).style(|s: &mut egui::Style| {
        egui::containers::menu::menu_style(s);
        s.visuals.window_fill = theme::menu_fill();
    });
    SubMenu::new().config(config).show(ui, &response, contents);
    if let Some(since) = menu_opened {
        ui.ctx()
            .data_mut(|d| d.insert_temp(egui::Id::unique("menu-opened"), since));
    }
}

/// Whether the submenu `id` is open: egui keeps that in the menu, not with its popups.
fn submenu_open(ui: &Ui, id: egui::Id) -> bool {
    egui::containers::menu::MenuState::from_ui(ui, |state, _| state.open_item == Some(id))
}

/// A menu row; without a glyph, an arrow in its place when `arrow`, else nothing.
fn menu_row(
    ui: &mut Ui,
    glyph: Option<char>,
    label: &str,
    arrow: bool,
    unlike: Option<&Track>,
) -> bool {
    menu_row_at(ui, glyph, label, arrow, unlike, false).1
}

/// [`menu_row`], with whether it was picked; one that `opens` a submenu stays lit while
/// that's open, has a chevron at its end, and isn't picked itself.
fn menu_row_at(
    ui: &mut Ui,
    glyph: Option<char>,
    label: &str,
    arrow: bool,
    unlike: Option<&Track>,
    opens: bool,
) -> (Response, bool) {
    let m = crate::preset::active().app.menu_look;
    let text = ui
        .painter()
        .layout_no_wrap(label.to_owned(), theme::regular(14.0), theme::text());
    // The label after its icon (or before it, on the right), with room at the end, and as
    // far as the slides below move it: what the menu must be wide enough for.
    let need = text.size().x
        + if m.icon_right { 52.0 } else { 56.0 }
        + if opens { 22.0 } else { 0.0 }
        + m.item_slide.max(0.0)
        + m.row_slide.max(0.0);
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let need = need.min(mobile_menu_limit(ui).x);
    let (id, pass) = (widest_id(ui), ui.ctx().cumulative_pass_nr());
    ui.ctx().data_mut(|d| {
        let widest = d.get_temp_mut_or_default::<(u64, f32)>(id);
        *widest = (
            pass,
            if widest.0 == pass {
                widest.1.max(need)
            } else {
                need
            },
        );
    });
    let min_height = if cfg!(any(target_os = "ios", target_os = "android")) {
        48.0
    } else {
        26.0
    };
    let width = ui.available_width().max(need);
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let width = width.min(mobile_menu_limit(ui).x);
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let text = {
        let reserved = (if m.icon_right { 52.0 } else { 56.0 })
            + if opens { 22.0 } else { 0.0 }
            + m.item_slide.max(0.0) + m.row_slide.max(0.0);
        let text_w = (width - reserved).max(1.0);
        if text.size().x > text_w {
            galley_wrapped(ui, label, theme::regular(14.0), theme::text(), text_w, usize::MAX)
        } else { text }
    };
    let height = m.row_px.max(min_height);
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let height = height.max(text.size().y + 14.0);
    let (rect, response) = ui.allocate_exact_size(vec2(width, height), Sense::click());
    let response = named(response, label).on_hover_cursor(egui::CursorIcon::PointingHand);
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let hovered = touch_press_visual(&response);
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    let hovered = response.hovered();
    let lit = hovered
        || (opens
            && submenu_open(
                ui,
                egui::containers::menu::SubMenu::id_from_widget_id(response.id),
            ));
    if lit {
        ui.painter()
            .rect_filled(rect, theme::menu_row_radius(), theme::glass(m.hover));
    }
    if m.separator > 0.0 {
        ui.painter().hline(
            rect.x_range(),
            rect.bottom() + ui.spacing().item_spacing.y / 2.0,
            egui::Stroke::new(1.0, theme::glass(m.separator)),
        );
    }
    let color = if lit {
        theme::text()
    } else {
        theme::text_dim()
    };
    // Rows slide in as the menu opens.
    let slide = if m.item_slide > 0.0 && !theme::anim_off() {
        let since = ui.ctx().input(|i| i.time)
            - ui.ctx()
                .data(|d| d.get_temp::<f64>(egui::Id::unique("menu-opened")))
                .unwrap_or(0.0);
        m.item_slide * (1.0 - theme::ease_out(since as f32 / theme::secs(0.2) as f32))
    } else {
        0.0
    };
    let slide = slide
        + if m.row_slide > 0.0 && !cfg!(any(target_os = "ios", target_os = "android")) {
            m.row_slide
                * theme::anim_bool(
                    ui.ctx(),
                    response.id.with("slide"),
                    hovered,
                    0.12,
                )
        } else {
            0.0
        };
    let (icon_x, text_x) = if m.icon_right {
        (rect.right() - 19.0 + slide, rect.left() + 12.0 + slide)
    } else {
        (rect.left() + 19.0 + slide, rect.left() + 40.0 + slide)
    };
    let gesture = unlike.map(|track| {
        super::ratings::like_gesture(ui, &response, super::ratings::rating_id(track), true, None)
    });
    if let Some(gesture) = &gesture {
        super::ratings::unlike_heart(
            ui,
            pos2(icon_x, rect.center().y),
            16.0,
            1.0,
            color,
            color,
            gesture.progress,
        );
        if gesture.hint {
            super::ratings::unlike_hint(ui, &response);
        }
    } else if let Some(glyph) = glyph {
        icon_at(ui, pos2(icon_x, rect.center().y), glyph, 16.0, color);
    } else if arrow && !(opens && m.icon_right) {
        ui.painter().text(
            pos2(icon_x, rect.center().y),
            Align2::CENTER_CENTER,
            "↗",
            theme::semibold(17.0),
            color,
        );
    }
    ui.painter().galley(
        pos2(text_x, rect.center().y - text.size().y / 2.0),
        text,
        theme::text(),
    );
    if opens {
        icon_at(
            ui,
            pos2(rect.right() - 18.0, rect.center().y),
            icon::CHEVRON_RIGHT,
            14.0,
            color,
        );
        return (response, false);
    }
    let activate = gesture.map_or_else(|| response.clicked(), |gesture| gesture.activate);
    if activate {
        ui.close();
    }
    (response, activate)
}

/// Where `Remove from playlist` in a song menu takes the song out from.
#[derive(Clone)]
pub enum PlaylistRemove {
    /// A row on the open playlist's page.
    PageRow(usize),
    /// The row a queued song was played from.
    Queued(std::sync::Arc<super::queue::Row>),
}

/// Whether the song `id` is hidden from its menu (Hide song): the queue skips it.
pub fn song_hidden(ctx: &egui::Context, id: &str) -> bool {
    hidden_content(ctx).is_some_and(|h| h.song(id))
}

fn hidden_content(ctx: &egui::Context) -> Option<std::sync::Arc<super::hidden::Hidden>> {
    ctx.data(|d| d.get_temp(egui::Id::unique("hidden-content")))
}

/// `remove`: the song's row in your own playlist, when the song can come out. `queued`:
/// where it is in the queue, for a row of the queue's own.
pub fn song_menu(
    ui: &mut Ui,
    t: &Track,
    album: Option<&str>,
    liked: bool,
    remove: Option<&PlaylistRemove>,
    queued: Option<usize>,
    acts: &mut Vec<Action>,
) {
    menu_body(ui, crate::preset::active().app.menu_look.min_px);
    mobile_menu_scroll(ui, |ui| song_actions(ui, t, album, liked, remove, queued, acts));
}

/// The song menu's items, for menus that add their own (now playing's options).
pub fn song_actions(
    ui: &mut Ui,
    t: &Track,
    album: Option<&str>,
    liked: bool,
    remove: Option<&PlaylistRemove>,
    queued: Option<usize>,
    acts: &mut Vec<Action>,
) {
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let device = super::ratings::device_row(ui.ctx(), &t.id);
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    let device = false;
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let imported = super::actions::device_id(&t.id);
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    let imported = false;
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let playlist_ref = super::mobile_local_library::is_youtube_metadata_id(&t.id);
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    let playlist_ref = true;
    #[cfg(any(target_os = "ios", target_os = "android"))]
    if device {
        use super::actions::DeviceAction;
        let liked = super::ratings::device_liked(ui.ctx(), &t.id);
        let saved = super::ratings::device_saved(ui.ctx(), &t.id);
        if menu_action(ui, Some(icon::HEART), if liked {
            crate::tr!("mobile-device-unlike-song")
        } else { crate::tr!("mobile-device-like-song") }) {
            acts.push(Action::DeviceLibrary(DeviceAction::Like(vec![t.clone()], !liked)));
        }
        if menu_action(ui, Some(icon::LIBRARY), if saved {
            crate::tr!("mobile-device-unsave-song")
        } else { crate::tr!("mobile-device-save-song") }) {
            acts.push(Action::DeviceLibrary(DeviceAction::Save(vec![t.clone()], !saved)));
        }
    }
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    {
        if menu_row(
            ui,
            Some(icon::HEART),
            if liked { crate::tr!("ui-unlike") } else { crate::tr!("ui-like-song") },
            true,
            liked.then_some(t),
        ) {
            acts.push(Action::Like(t.clone(), !liked));
        }
        if menu_action(ui, Some(icon::THUMBS_DOWN), crate::tr!("ui-dislike-song")) {
            acts.push(Action::Dislike(t.clone()));
        }
    }
    #[cfg(any(target_os = "ios", target_os = "android"))]
    if let Some(state) = super::ratings::mobile_menu_heart(ui, t) {
        let liked = matches!(state, super::ratings::MobileHeart::Known(true, _));
        if menu_action(ui, Some(icon::HEART), if liked { crate::tr!("ui-unlike") } else { crate::tr!("ui-like-song") }) {
            super::ratings::mobile_menu_like_action(t, state, acts);
        }
    }
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let _ = liked;
    let hidden = song_hidden(ui.ctx(), &t.id);
    if menu_action(
        ui,
        Some(if hidden {
            icon::LIST_PLUS
        } else {
            icon::LIST_MINUS
        }),
        if hidden {
            crate::tr!("ui-unhide-song")
        } else {
            crate::tr!("ui-hide-song")
        },
    ) {
        acts.push(Action::Hide(t.clone(), !hidden));
    }
    #[cfg(any(target_os = "ios", target_os = "android"))]
    if device && playlist_ref && menu_action(ui, Some(icon::LIST_PLUS), crate::tr!("mobile-device-add-playlist")) {
        acts.push(Action::DeviceLibrary(super::actions::DeviceAction::Add(vec![t.clone()])));
    }
    if !device && playlist_ref && menu_action(ui, Some(icon::LIST_PLUS), crate::tr!("ui-add-playlist")) {
        acts.push(Action::AddToPlaylist(vec![t.clone()]));
    }
    if let Some(remove) = remove.filter(|_| !device)
        && menu_action(ui, Some(icon::LIST_MINUS), crate::tr!("ui-remove-playlist"))
    {
        acts.push(match remove {
            PlaylistRemove::PageRow(i) => Action::RemoveFromPlaylist(vec![*i]),
            PlaylistRemove::Queued(row) => Action::RemoveQueuedFromPlaylist(row.clone()),
        });
    }
    // Only a song whose own row, signed in, carried YouTube Music's Save to library toggle:
    // an upload's, an episode's and a signed-out one's don't.
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    if let Some(saved) = crate::ytm::in_library(&t.id)
        && menu_action(
            ui,
            Some(icon::LIBRARY),
            if saved {
                crate::tr!("ui-remove-library")
            } else {
                crate::tr!("ui-save-library")
            },
        )
    {
        acts.push(Action::SaveToLibrary(Target::Song(t.clone()), !saved));
    }
    // Only a song seen on Listen again, signed in, carried YouTube Music's pin toggle: the
    // entry follows the item wherever it is listed, as Save to library does.
    if !device && !imported
        && let Some(pinned) = crate::ytm::speed_dial_song(&t.id)
        && menu_action(
            ui,
            Some(if pinned { icon::PIN_OFF } else { icon::PIN }),
            if pinned {
                crate::tr!("widget-unpin-speed-dial")
            } else {
                crate::tr!("widget-pin-speed-dial")
            },
        )
    {
        acts.push(Action::SpeedDial(Target::Song(t.clone()), !pinned));
    }
    if !imported && menu_action(ui, None, crate::tr!("ui-copy-link")) {
        acts.push(Action::Share(Target::Song(t.clone())));
    }
    match crate::downloads::file_for(t) {
        Some(path) => {
            #[cfg(any(target_os = "ios", target_os = "android"))]
            if menu_action(ui, Some(icon::DOWNLOAD), crate::tr!("mobile-save-copy")) {
                acts.push(Action::SaveDownload(path));
            }
            #[cfg(not(any(target_os = "ios", target_os = "android")))]
            if menu_action(
                ui,
                Some(icon::FOLDER_OPEN),
                crate::tr!("widget-show-in-folder"),
            ) {
                crate::downloads::show_file(&path);
            }
            // A music video's row finds its song version's file, which is kept under the song's id.
            if crate::downloads::path(&t.id).is_some()
                && menu_action(
                    ui,
                    Some(icon::TRASH_2),
                    crate::tr!("widget-delete-download"),
                )
            {
                acts.push(Action::DeleteDownload(t.clone()));
            }
        }
        None => {
            if !imported && !t.id.is_empty()
                && menu_action(ui, Some(icon::DOWNLOAD), crate::tr!("settings-download"))
            {
                acts.push(Action::Download(t.clone()));
            }
        }
    }
    menu_divider(ui);
    song_actions_rest(ui, t, album, queued, acts);
}

/// [`song_actions`]' first five as a row of icons, each named on hover, for a menu that
/// has to stay short: like (held to unlike, as the row is), dislike, add to playlist,
/// copy link, and download or show it in its folder.
pub fn song_action_icons(ui: &mut Ui, t: &Track, liked: bool, acts: &mut Vec<Action>) {
    #[cfg(any(target_os = "ios", target_os = "android"))]
    {
        let _ = liked;
        mobile_song_action_icons(ui, t, acts);
        return;
    }
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    {
    let gap = 2.0;
    let w = ((ui.available_width() - 4.0 * gap) / 5.0).floor();
    ui.horizontal(|ui| {
        ui.spacing_mut().item_spacing.x = gap;
        let cell = |ui: &mut Ui, label: &str| {
            let phone = cfg!(any(target_os = "android", target_os = "ios"));
            let (r, resp) =
                ui.allocate_exact_size(vec2(w, if phone { 48.0 } else { 36.0 }), Sense::click());
            if phone {
                ui.painter()
                    .circle_filled(r.center(), 18.0, theme::glass(0.09));
            }
            let resp = named(resp, label)
                .on_hover_text(label)
                .on_hover_cursor(egui::CursorIcon::PointingHand);
            let m = crate::preset::active().app.menu_look;
            if resp.hovered() {
                ui.painter()
                    .rect_filled(r, theme::menu_row_radius(), theme::glass(m.hover));
            }
            let color = if resp.hovered() {
                theme::text()
            } else {
                theme::text_dim()
            };
            (r, resp, color)
        };
        let label = if liked {
            crate::tr!("ui-unlike")
        } else {
            crate::tr!("ui-like-song")
        };
        let (r, resp, color) = cell(ui, label);
        let like = if liked {
            let gesture =
                super::ratings::like_gesture(ui, &resp, super::ratings::rating_id(t), true, None);
            super::ratings::unlike_heart(ui, r.center(), 16.0, 1.0, color, color, gesture.progress);
            if gesture.hint {
                super::ratings::unlike_hint(ui, &resp);
            }
            gesture.activate
        } else {
            icon_at(ui, r.center(), icon::HEART, 16.0, color);
            resp.clicked()
        };
        if like {
            acts.push(Action::Like(t.clone(), !liked));
            ui.close();
        }
        // Each closes the menu, as its row does.
        let icon = |ui: &mut Ui, glyph: char, label: &str| {
            let (r, resp, color) = cell(ui, label);
            icon_at(ui, r.center(), glyph, 16.0, color);
            if resp.clicked() {
                ui.close();
            }
            resp.clicked()
        };
        if icon(ui, icon::THUMBS_DOWN, crate::tr!("ui-dislike-song")) {
            acts.push(Action::Dislike(t.clone()));
        }
        if icon(ui, icon::LIST_PLUS, crate::tr!("ui-add-playlist")) {
            acts.push(Action::AddToPlaylist(vec![t.clone()]));
        }
        if icon(ui, icon::LINK, crate::tr!("ui-copy-link")) {
            acts.push(Action::Share(Target::Song(t.clone())));
        }
        match crate::downloads::file_for(t) {
            Some(path) => {
                #[cfg(any(target_os = "android", target_os = "ios"))]
                if icon(ui, icon::DOWNLOAD, crate::tr!("mobile-save-copy")) {
                    acts.push(Action::SaveDownload(path));
                }
                #[cfg(not(any(target_os = "android", target_os = "ios")))]
                if icon(ui, icon::FOLDER_OPEN, crate::tr!("widget-show-in-folder")) {
                    crate::downloads::show_file(&path);
                }
            }
            None => {
                if icon(ui, icon::DOWNLOAD, crate::tr!("settings-download")) {
                    acts.push(Action::Download(t.clone()));
                }
            }
        }
    });
    }
}

#[cfg(any(target_os = "ios", target_os = "android"))]
fn mobile_song_action_icons(ui: &mut Ui, t: &Track, acts: &mut Vec<Action>) {
    use super::actions::DeviceAction;
    let device = super::ratings::device_row(ui.ctx(), &t.id);
    let imported = super::actions::device_id(&t.id);
    let playlist_ref = super::mobile_local_library::is_youtube_metadata_id(&t.id);
    let liked = super::ratings::device_liked(ui.ctx(), &t.id);
    let saved = super::ratings::device_saved(ui.ctx(), &t.id);
    let file = crate::downloads::file_for(t);
    let can_download = !imported && !t.id.is_empty();
    // Every available cell has the same width, including narrower device menus.
    let account_rating = super::ratings::mobile_menu_heart(ui, t);
    let count = (usize::from(playlist_ref) + 2 * usize::from(device)
        + usize::from(account_rating.is_some())
        + usize::from(!imported) + usize::from(file.is_some() || can_download)).max(1);
    let gap = 2.0;
    let width = ui.available_width();
    let columns = (((width + gap) / (48.0 + gap)).floor().max(1.0) as usize).min(count);
    let w = ((width - (columns - 1) as f32 * gap) / columns as f32).floor();
    ui.horizontal_wrapped(|ui| {
        ui.spacing_mut().item_spacing.x = gap;
        let cell = |ui: &mut Ui, glyph: char, label: &str, active: bool| {
            let (rect, response) = ui.allocate_exact_size(vec2(w, 48.0), Sense::click());
            let response = named(response, label).on_hover_text(label);
            ui.painter().circle_filled(rect.center(), 18.0, theme::glass(if active { 0.22 } else { 0.09 }));
            let color = if active { theme::RED } else { theme::text() };
            if active && glyph == icon::HEART {
                super::ratings::unlike_heart(ui, rect.center(), 16.0, 1.0, color, color, 0.0);
            } else {
                icon_at(ui, rect.center(), glyph, 16.0, color);
            }
            if response.clicked() {
                ui.close();
            }
            response.clicked()
        };
        if let Some(state) = account_rating {
            let liked = matches!(state, super::ratings::MobileHeart::Known(true, _));
            if cell(ui, icon::HEART, if liked { crate::tr!("ui-unlike") } else { crate::tr!("ui-like-song") }, liked) {
                super::ratings::mobile_menu_like_action(t, state, acts);
            }
        }
        if device {
            if cell(ui, icon::HEART, if liked { crate::tr!("mobile-device-unlike-song") }
                else { crate::tr!("mobile-device-like-song") }, liked) {
                acts.push(Action::DeviceLibrary(DeviceAction::Like(vec![t.clone()], !liked)));
            }
            if cell(ui, icon::LIBRARY, if saved { crate::tr!("mobile-device-unsave-song") }
                else { crate::tr!("mobile-device-save-song") }, saved) {
                acts.push(Action::DeviceLibrary(DeviceAction::Save(vec![t.clone()], !saved)));
            }
            if playlist_ref && cell(ui, icon::LIST_PLUS, crate::tr!("mobile-device-add-playlist"), false) {
                acts.push(Action::DeviceLibrary(DeviceAction::Add(vec![t.clone()])));
            }
        } else if playlist_ref && cell(ui, icon::LIST_PLUS, crate::tr!("ui-add-playlist"), false) {
            acts.push(Action::AddToPlaylist(vec![t.clone()]));
        }
        if !imported && cell(ui, icon::LINK, crate::tr!("ui-copy-link"), false) {
            acts.push(Action::Share(Target::Song(t.clone())));
        }
        if let Some(path) = file {
            if cell(ui, icon::DOWNLOAD, crate::tr!("mobile-save-copy"), false) {
                acts.push(Action::SaveDownload(path));
            }
        } else if can_download && cell(ui, icon::DOWNLOAD, crate::tr!("settings-download"), false) {
            acts.push(Action::Download(t.clone()));
        }
    });
}

/// The album Go to album opens for `t`: its own, or the one `card` (a song card's) names.
/// Neither, and the menu has no Go to album.
fn go_to_album(t: &Track, card: Option<&str>) -> Option<String> {
    t.album
        .as_ref()
        .and_then(|a| a.id.clone())
        .or_else(|| card.map(str::to_owned))
}

/// The rest of [`song_actions`], past its first five: play next, queue, radio, and to
/// the album and artist. A song `queued` at that place in the queue moves up or comes
/// out instead of going in again.
pub fn song_actions_rest(
    ui: &mut Ui,
    t: &Track,
    album: Option<&str>,
    queued: Option<usize>,
    acts: &mut Vec<Action>,
) {
    if menu_action(ui, Some(icon::SKIP_FORWARD), crate::tr!("player-play-next")) {
        acts.push(match queued {
            Some(i) => Action::QueueNext(i),
            None => Action::PlayNext(t.clone()),
        });
    }
    match queued {
        Some(i) => {
            if menu_action(ui, Some(icon::LIST_MINUS), crate::tr!("ui-remove-queue")) {
                acts.push(Action::QueueRemove(i));
            }
        }
        None => {
            if menu_action(ui, Some(icon::LIST_MUSIC), crate::tr!("ui-add-queue")) {
                acts.push(Action::Enqueue(t.clone()));
            }
        }
    }
    #[cfg(any(target_os = "ios", target_os = "android"))]
    if super::actions::device_id(&t.id) {
        if menu_action(ui, Some(icon::MUSIC), crate::tr!("ui-song-info")) {
            acts.push(Action::SongInfo(t.clone()));
        }
        return;
    }
    if let Some(artist) = t.artists.iter().find(|artist| artist.id.is_some())
        && let Some(id) = &artist.id
    {
        let hidden = hidden_content(ui.ctx()).is_some_and(|h| h.artist(id));
        if menu_action(ui, None, if hidden { crate::tr!("ui-unhide-artist") } else { crate::tr!("ui-hide-artist") }) {
            acts.push(Action::HideArtist { ids: vec![id.clone()], name: artist.name.clone(), hide: !hidden });
        }
    }
    if menu_action(ui, Some(icon::RADIO), crate::tr!("player-start-radio")) {
        acts.push(Action::Radio(t.clone()));
    }
    let album = go_to_album(t, album);
    if album.is_some() || t.first_artist_id().is_some() {
        menu_divider(ui);
    }
    if let Some(id) = album
        && menu_action(ui, Some(icon::DISC_3), crate::tr!("player-go-to-album"))
    {
        acts.push(Action::Open(Target::Album(id)));
    }
    if let Some(id) = t.first_artist_id()
        && menu_action(ui, Some(icon::USER), crate::tr!("player-go-to-artist"))
    {
        acts.push(Action::Open(Target::Artist(id.to_owned())));
    }
    if crate::jam::is_video_id(&t.id)
        && menu_action(ui, Some(icon::MUSIC), crate::tr!("ui-song-info"))
    {
        acts.push(Action::SongInfo(t.clone()));
    }
    if crate::ytm::upload_entity(&t.id).is_some() {
        menu_divider(ui);
        if menu_action(ui, Some(icon::TRASH_2), crate::tr!("dialog-delete-upload")) {
            acts.push(Action::DeleteUpload(t.clone()));
        }
    }
}

/// Soft drop shadow under a rounded rect (e.g. artwork).
pub fn soft_shadow(ui: &Ui, rect: Rect, radius: f32, blur: f32, alpha: f32) {
    shadow_dropped(ui, rect, radius, blur, alpha, (blur * 0.35) as i8);
}

/// [`soft_shadow`] exactly where `rect` is, for a caller that already moved it by the theme's own offset.
pub fn soft_shadow_placed(ui: &Ui, rect: Rect, radius: f32, blur: f32, alpha: f32) {
    shadow_dropped(ui, rect, radius, blur, alpha, 0);
}

/// A soft round shadow for a disc of any size, fading out over `blur` past its edge.
pub fn disc_shadow(ui: &Ui, center: Pos2, r: f32, blur: f32, alpha: f32) {
    const RINGS: usize = 8;
    const STEPS: usize = 120;
    let mut mesh = egui::Mesh::default();
    for ring in 0..=RINGS {
        let t = ring as f32 / RINGS as f32;
        let fade = (1.0 - t) * (1.0 - t);
        for i in 0..STEPS {
            let (s, c) = (i as f32 / STEPS as f32 * std::f32::consts::TAU).sin_cos();
            mesh.colored_vertex(
                center + vec2(c, s) * (r - 4.0 + (blur + 4.0) * t),
                theme::shade(alpha * fade),
            );
        }
    }
    let at = |ring: usize, i: usize| (ring * STEPS + i % STEPS) as u32;
    for ring in 0..RINGS {
        for i in 0..STEPS {
            mesh.add_triangle(at(ring, i), at(ring, i + 1), at(ring + 1, i));
            mesh.add_triangle(at(ring, i + 1), at(ring + 1, i + 1), at(ring + 1, i));
        }
    }
    ui.painter().add(egui::Shape::mesh(mesh));
}

fn shadow_dropped(ui: &Ui, rect: Rect, radius: f32, blur: f32, alpha: f32, drop: i8) {
    let s = egui::epaint::Shadow {
        offset: [0, drop],
        blur: blur as u8,
        spread: 0,
        color: theme::shade(alpha),
    };
    ui.painter()
        .add(s.as_shape(rect, CornerRadius::same(radius as u8)));
}

/// What's playing, published by the app each frame so cards can show a pause button
/// on the item that's playing.
#[derive(Clone, Default)]
pub struct NowPlaying {
    pub song: PlayingSong,
    pub source: Option<Target>,
    pub playing: bool,
}

impl NowPlaying {
    pub fn id() -> egui::Id {
        egui::Id::unique("now-playing")
    }
}

/// The song playing, as lists light it up: the current track and, while a stand-in plays
/// for it (its song version for a music video, or the other way round), the stand-in.
#[derive(Clone, Default)]
pub struct PlayingSong(pub [Option<String>; 2]);

impl PlayingSong {
    pub fn is(&self, id: &str) -> bool {
        self.0.iter().any(|s| s.as_deref() == Some(id))
    }
}

/// `Some(playing)` when `target` is what's loaded: the current song, or the album /
/// playlist / artist the queue came from.
pub fn active_state(ui: &Ui, target: &Target) -> Option<bool> {
    let np = ui
        .ctx()
        .data(|d| d.get_temp::<NowPlaying>(NowPlaying::id()))?;
    let hit = match target {
        Target::Song(t) => np.song.is(&t.id),
        t => np.source.as_ref() == Some(t),
    };
    hit.then_some(np.playing)
}

/// Round button glyph: pause bars while `active` is playing, otherwise a play triangle.
pub fn play_pause_glyph(ui: &Ui, center: Pos2, r: f32, color: Color32, playing: bool) {
    if playing {
        for dx in [-0.45, 0.45] {
            let bar = Rect::from_center_size(center + vec2(dx * r, 0.0), vec2(r * 0.42, r * 1.7));
            ui.painter().rect_filled(bar, r * 0.1, color);
        }
    } else {
        play_triangle(ui, center, r, color);
    }
}

/// A play triangle `r` tall each way from `center`, with its centroid (not its box) there,
/// so in a round button it looks centred rather than leaning left.
pub fn play_triangle(ui: &Ui, center: Pos2, r: f32, color: Color32) {
    let pts = vec![
        center + vec2(-r * 0.6 + r / 15.0, -r),
        center + vec2(r + r / 15.0, 0.0),
        center + vec2(-r * 0.6 + r / 15.0, r),
    ];
    ui.painter()
        .add(egui::Shape::convex_polygon(pts, color, egui::Stroke::NONE));
}

pub fn pause_bars(ui: &Ui, center: Pos2, r: f32, color: Color32) {
    for dx in [-r * 0.45, r * 0.45] {
        let bar = Rect::from_center_size(center + vec2(dx, 0.0), vec2(r * 0.42, r * 1.7));
        ui.painter().rect_filled(bar, 1.5, color);
    }
}

/// The playing row's bars: three rounded bars rising and falling at their own slow
/// pace, settling low when paused. They tell the frame pacing they're on screen, so
/// they move at a steady rate instead of the page's slower one.
pub fn equalizer(ui: &Ui, rect: Rect, time: f64, playing: bool, color: Color32) {
    let ctx = ui.ctx();
    let on = theme::anim_bool(ctx, ui.scope_id().with("eq"), playing, 0.35);
    if on > 0.0 {
        let frame = ctx.cumulative_frame_nr();
        ctx.data_mut(|d| d.insert_temp(equalizer_id(), frame));
    }
    let px = ctx.pixels_per_point();
    let snap = |v: f32| (v * px).round() / px;
    let bar_w = snap((rect.width() * 0.22).max(2.0));
    let gap = snap(bar_w * 0.75);
    let total = bar_w * 3.0 + gap * 2.0;
    let left = snap(rect.center().x - total / 2.0);
    let t = time as f32;
    // Two slow waves per bar, so the motion doesn't visibly repeat.
    const WAVES: [(f32, f32, f32); 3] = [(4.1, 2.3, 0.0), (3.3, 5.2, 1.9), (4.7, 2.9, 3.7)];
    for (i, (a, b, off)) in WAVES.into_iter().enumerate() {
        let wave = 0.5 + 0.3 * (t * a + off).sin() + 0.2 * (t * b + off * 1.7).sin();
        let rest = [0.35, 0.6, 0.45][i];
        let amp = rest + (0.3 + 0.7 * wave.clamp(0.0, 1.0) - rest) * on;
        // The height stays fractional (and the rect unrounded): whole-pixel steps
        // read as stutter on bars this small.
        let h = (rect.height() * amp).max(bar_w);
        let x = left + i as f32 * (bar_w + gap);
        let bar = Rect::from_min_max(
            pos2(x, snap(rect.bottom()) - h),
            pos2(x + bar_w, snap(rect.bottom())),
        );
        ui.painter().add(
            egui::epaint::RectShape::filled(bar, bar_w / 2.0, color).with_round_to_pixels(false),
        );
    }
}

/// Last frame the playing bars were drawn on (frame pacing reads it).
pub fn equalizer_id() -> egui::Id {
    egui::Id::unique("equalizer_frame")
}

/// Whether the playing bars were on screen last frame.
pub fn equalizer_shown(ctx: &egui::Context) -> bool {
    let now = ctx.cumulative_frame_nr();
    ctx.data(|d| d.get_temp::<u64>(equalizer_id()))
        .is_some_and(|f| f + 1 >= now)
}

pub struct RowOpts {
    pub number: Option<usize>,
    pub show_album: bool,
    /// Leave room for a plays column, whether or not this song has a count: set for a
    /// whole list, so its album and plays columns line up from row to row.
    pub plays_col: bool,
    pub current: bool,
    pub playing: bool,
    pub accent: Color32,
    pub time: f64,
    pub liked: bool,
    /// In the queue: who or what added the song, as shown ("Added by Sam").
    pub added: Option<String>,
    /// Choosing a match for the Spotify transfer: a click picks the song and its cover plays it.
    pub pick: bool,
    /// Selecting songs: a checkbox leads the row; `Some(true)` when this one is picked.
    pub selected: Option<bool>,
    /// The row in your own playlist, so its menu can take it out.
    pub remove: Option<PlaylistRemove>,
    /// The row's index in the queue: on hover, an × takes the duration's place to take it out.
    pub queue_remove: Option<usize>,
    /// On an album page, the song is by the album's own artists: its artist line would
    /// repeat the header on every row, so it's left out.
    pub album_artists: bool,
    /// The song playing, in another list than the queue's: a click plays it again from this one, so on hover it shows play, not the bars.
    pub replays: bool,
    pub hidden: bool,
}

/// A song row's height with the space to the next.
pub fn row_height(ui: &Ui) -> f32 {
    crate::preset::active().app.row_look.height + ui.spacing().item_spacing.y
}

/// A long list of song rows: only the ones on screen are built; the rest is empty space
/// of the same height. `row(ui, i)` draws row `i`, under an id of its own so its hover
/// and menu state don't jump to another song as the list scrolls.
pub fn visible_rows(ui: &mut Ui, n: usize, row: impl FnMut(&mut Ui, usize)) {
    visible_rows_gap(ui, n, 0, 0.0, row);
}

/// `visible_rows`, with `gap` of space under row `after`.
pub fn visible_rows_gap(
    ui: &mut Ui,
    n: usize,
    after: usize,
    gap: f32,
    mut row: impl FnMut(&mut Ui, usize),
) {
    let h = row_height(ui);
    let top = ui.cursor().top();
    let clip = ui.clip_rect();
    let gap = if after < n { gap } else { 0.0 };
    // Rows past `after` sit `gap` lower.
    let below = (after + 1) as f32;
    let f = (clip.top() - top) / h;
    let first = if f < below {
        f.floor()
    } else {
        ((clip.top() - top - gap) / h).floor().max(below)
    };
    let first = (first.max(0.0) as usize).min(n);
    let last = ((((clip.bottom() - top) / h).ceil().max(0.0)) as usize + 1).clamp(first, n);
    // The gap is in what's skipped once its row is.
    ui.add_space(first as f32 * h + if first > after { gap } else { 0.0 });
    for i in first..last {
        ui.push_id(i, |ui| row(ui, i));
        if i == after && gap > 0.0 {
            ui.add_space(gap);
        }
    }
    ui.add_space((n - last) as f32 * h + if last <= after { gap } else { 0.0 });
}

/// Song row: cover (or index), title, artists, album, duration. Click plays.
pub fn track_row(ui: &mut Ui, t: &Track, o: &RowOpts, acts: &mut Vec<Action>) -> Response {
    track_row_with_artist_links(ui, t, o, None, None, acts)
}

pub fn track_row_with_artist_links(
    ui: &mut Ui,
    t: &Track,
    o: &RowOpts,
    video_id: Option<&str>,
    album_art: Option<&[Thumb]>,
    acts: &mut Vec<Action>,
) -> Response {
    track_row_inner(ui, t, o, video_id, album_art, acts, false, 0.0)
}

pub(super) fn queue_track_row(
    ui: &mut Ui,
    t: &Track,
    o: &RowOpts,
    acts: &mut Vec<Action>,
    trailing_grip: f32,
) -> Response {
    track_row_inner(
        ui,
        t,
        o,
        None,
        None,
        acts,
        cfg!(any(target_os = "android", target_os = "ios")),
        trailing_grip,
    )
}

#[cfg(any(target_os = "ios", target_os = "android"))]
pub(super) fn mobile_playlist_drag_row(ui:&mut Ui,t:&Track,o:&RowOpts,acts:&mut Vec<Action>,grip:f32)->Response {
    track_row_inner(ui,t,o,None,None,acts,false,grip)
}

// UI-only album cover fallback: do not mutate a Track or the playback payload.
fn album_row_thumbs<'a>(track: &'a [Thumb], album: Option<&'a [Thumb]>) -> &'a [Thumb] {
    if track.iter().any(|t| !t.url.trim().is_empty()) {
        track
    } else { album.unwrap_or(track) }
}

#[test]
fn album_row_prefers_real_song_art_then_existing_album_art() {
    let song = [Thumb { url: "song-art".into(), width: 80, height: 80 }];
    let album = [Thumb { url: "album-art".into(), width: 80, height: 80 }];
    let missing = [Thumb { url: "".into(), width: 0, height: 0 }];
    assert_eq!(album_row_thumbs(&song, Some(&album)), &song);
    assert_eq!(album_row_thumbs(&[], Some(&album)), &album);
    assert_eq!(album_row_thumbs(&missing, Some(&album)), &album);
    assert!(album_row_thumbs(&[], None).is_empty());
}

fn track_row_inner(
    ui: &mut Ui,
    t: &Track,
    o: &RowOpts,
    video_id: Option<&str>,
    album_art: Option<&[Thumb]>,
    acts: &mut Vec<Action>,
    touch_queue: bool,
    trailing_grip: f32,
) -> Response {
    let in_queue;
    let rl = match ui
        .data(|d| d.get_temp::<bool>(egui::Id::unique("in-queue")))
        .filter(|on| *on)
        .map(|_| crate::preset::active().app.queue_look)
    {
        Some(q) => {
            let base = &crate::preset::active().app.row_look;
            in_queue = crate::preset::RowLook {
                thumb_radius: q.thumb_radius.or(base.thumb_radius),
                radius: q.radius.unwrap_or(base.radius),
                pad: q.pad.unwrap_or(base.pad),
                hover_border: q.hover_border.unwrap_or(base.hover_border),
                image_zoom: q.image_zoom.unwrap_or(base.image_zoom),
                image_dim: q.image_dim.unwrap_or(base.image_dim),
                ..base.clone()
            };
            &in_queue
        }
        None => &crate::preset::active().app.row_look,
    };
    let (full_rect, base) =
        ui.allocate_exact_size(vec2(ui.available_width(), rl.height), Sense::hover());
    let rect=full_rect.with_max_x((full_rect.right()-trailing_grip).max(full_rect.left()));
    if !ui.is_rect_visible(rect) {
        return base;
    }
    // While dragging, only the drop place should show. Not from the press: the row's drag
    // grip counts as dragged from then, which hid a hover-only ⋮ before its click landed.
    let hovered = pointer_on(&base)
        && (ui.ctx().dragged_id().is_none() || !ui.input(|i| i.pointer.is_decidedly_dragging()));
    let like_on_hover = !o.pick && o.selected.is_none();
    let (rating, show_rating, dimmed) =
        super::ratings::row(ui, t, o.liked, hovered && like_on_hover);
    let rating = rating.filter(|r| show_rating && (*r != SongRating::Indifferent || like_on_hover));
    let opacity = if o.hidden {
        0.45
    } else if dimmed {
        0.58
    } else {
        1.0
    };
    let dur_w = 52.0;
    let rating_w = if show_rating { 28.0 } else { 0.0 };
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let rating_w = 0.0;
    // Visible menu has its own mobile touch slot, disjoint from play and from
    // the queue/playlist's trailing grip. Do not expand desktop geometry.
    let touch_menu = touch_queue || cfg!(any(target_os = "ios", target_os = "android"));
    // Picking: the cover (left 54 px) plays, the rest of the row picks.
    let hit_left = if o.pick && o.number.is_none() {
        rect.left() + 54.0
    } else {
        rect.left()
    };
    let hit_rect = Rect::from_min_max(
        pos2(hit_left, rect.top()),
        pos2(
            rect.right() - if touch_menu { 48.0 } else { 42.0 },
            rect.bottom(),
        ),
    );
    let mobile_album = cfg!(any(target_os = "ios", target_os = "android")) && album_art.is_some();
    let title = song_name(&t.title, t.explicit);
    let title = if let Some(n) = o.number.filter(|_| mobile_album) {
        std::borrow::Cow::Owned(format!("{n}. {title}"))
    } else { title };
    let resp = named(
        ui.interact(hit_rect, base.id.with("play"), Sense::click()),
        &title,
    )
    .on_hover_cursor(egui::CursorIcon::PointingHand);
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let h = 0.0;
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    let h = theme::anim_bool(ui.ctx(), base.id.with("h"), hovered, 0.15);
    // Genuine held press remains distinct from hover or a moving touch.
    #[cfg(any(target_os = "ios", target_os = "android"))]
    let pressed = touch_press_visual(&resp);
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    let pressed = resp.is_pointer_button_down_on();
    let press = if pressed {
        crate::preset::active().app.controls.press_rows
    } else {
        1.0
    };
    let rect = if rl.hover_scale != 1.0 || press != 1.0 {
        Rect::from_center_size(
            rect.center(),
            rect.size() * (1.0 + (rl.hover_scale - 1.0) * h) * press,
        )
    } else {
        rect
    };
    let rect = rect.translate(vec2(0.0, -rl.hover_lift * h));
    // What the title sits on, for the playing one's accent to stay readable on its fill. A
    // light page over art is the art under a white wash, gray 212 at its darkest
    // (shell::background), well below the theme's own background.
    let sum = |c: Color32| c.r() as u16 + c.g() as u16 + c.b() as u16;
    let mut row_bg = [theme::bg(), Color32::from_gray(212)]
        .into_iter()
        .min_by_key(|&c| sum(c))
        .unwrap_or_default();
    if h > 0.0 || o.current {
        let a = if o.current {
            rl.current + 0.05 * h
        } else {
            rl.hover * h
        };
        let fill = if o.current && !rl.current_color.is_empty() {
            theme::with_alpha(crate::preset::paint(&rl.current_color, o.accent), a)
        } else {
            theme::glass(a)
        };
        row_bg = theme::over(fill, row_bg);
        fill_rounded(ui, rect, rl.radius, fill);
        let outline = crate::preset::active()
            .app
            .controls
            .ghost_outline
            .max(rl.hover_border);
        if outline > 0.0 && h > 0.0 {
            ui.painter().rect_stroke(
                rect,
                rl.radius,
                egui::Stroke::new(1.0, theme::glass(outline * h)),
                egui::StrokeKind::Inside,
            );
        }
        if o.current && rl.current_bar > 0.0 {
            ui.painter().rect_filled(
                Rect::from_min_size(rect.min, vec2(rl.current_bar, rect.height())),
                rl.current_bar / 2.0,
                o.accent,
            );
        }
    }
    if rl.separator > 0.0 {
        ui.painter().hline(
            rect.x_range(),
            rect.bottom(),
            egui::Stroke::new(1.0, theme::glass(rl.separator)),
        );
    }
    // While selecting, the cover only shows the song (clicks pick) and picked rows are tinted.
    let h = if o.selected.is_some() { 0.0 } else { h };
    let bars = o.current && !(o.replays && h > 0.0);
    if o.selected == Some(true) {
        ui.painter()
            .rect_filled(rect, rl.radius, theme::with_alpha(o.accent, 0.14));
    }
    if o.pick {
        #[cfg(any(target_os = "ios", target_os = "android"))]
        let p = if pressed { 1.0 } else { 0.0 };
        #[cfg(not(any(target_os = "ios", target_os = "android")))]
        let p = theme::anim_bool(ui.ctx(), base.id.with("p"), resp.hovered(), 0.12);
        if p > 0.0 {
            ui.painter().rect_stroke(
                rect,
                rl.radius,
                egui::Stroke::new(1.5, theme::with_alpha(o.accent, p)),
                egui::StrokeKind::Inside,
            );
        }
    }
    let mut x = rect.left() + rl.pad;
    let cy = rect.center().y;
    if let Some(on) = o.selected {
        checkbox(
            ui,
            base.id.with("pick"),
            pos2(x + 10.0, cy),
            on,
            !cfg!(any(target_os = "ios", target_os = "android")) && resp.hovered(),
            pressed,
        );
        x += 30.0;
    }
    if let Some(n) = o.number.filter(|_| mobile_album && rect.width() >= 380.0 && o.selected.is_none()) {
        // Roomier phones/tablets can retain a small index beside the cover;
        // smaller phones spend this space on the readable song name instead.
        ui.painter().text(pos2(x + 9.0, cy), Align2::CENTER_CENTER, n.to_string(),
            theme::regular(12.0), theme::with_alpha(theme::text_dim(), opacity));
        x += 22.0;
    }
    if let Some(n) = o.number.filter(|_| !mobile_album) {
        let slot = Rect::from_center_size(pos2(x + 12.0, cy), vec2(24.0, 24.0));
        if bars {
            equalizer(
                ui,
                slot.shrink(4.0),
                o.time,
                o.playing,
                theme::with_alpha(o.accent, opacity),
            );
        } else if h > 0.5 {
            play_triangle(ui, slot.center(), 6.0, theme::text());
        } else {
            ui.painter().text(
                slot.center(),
                Align2::CENTER_CENTER,
                n.to_string(),
                theme::regular(14.0),
                theme::with_alpha(theme::text_dim(), opacity),
            );
        }
        x += 36.0;
    } else {
        let img = Rect::from_min_size(pos2(x, cy - rl.thumb_px / 2.0), Vec2::splat(rl.thumb_px));
        let tr = rl.thumb_radius.unwrap_or_else(theme::thumb_radius);
        let zoom = 1.0 + rl.image_zoom * h;
        let thumbs = if mobile_album { album_row_thumbs(&t.thumbs, album_art) }
            else { &t.thumbs };
        if !downloaded_cover_shown(ui, img, t, tr, zoom) {
            cover_shown(ui, img, thumbs, tr, zoom);
        }
        if dimmed {
            ui.painter()
                .rect_filled(img, tr, theme::panel(1.0 - opacity));
        }
        if o.pick {
            let play = named(
                ui.interact(img, base.id.with("cover"), Sense::click()),
                crate::tr!("ui-play"),
            )
            .on_hover_text(crate::tr!("ui-play"))
            .on_hover_cursor(egui::CursorIcon::PointingHand);
            if play.clicked() {
                acts.push(Action::Play(vec![t.clone()], 0));
            }
        }
        if bars {
            ui.painter().rect_filled(img, tr, theme::shade(0.45));
            equalizer(ui, img.shrink(10.0), o.time, o.playing, Color32::WHITE);
        } else if h > 0.0 {
            ui.painter()
                .rect_filled(img, tr, theme::shade(rl.image_dim * h));
            play_triangle(ui, img.center(), 7.0, theme::with_alpha(Color32::WHITE, h));
        }
        x += rl.thumb_px + 14.0;
    }
    let right = rect.right() - if touch_menu { 48.0 } else { 41.0 } - rl.pad;
    let dim = theme::with_alpha(theme::text_dim(), rl.byline_alpha * opacity);
    let text_right = right - dur_w - rating_w;
    let avail = text_right - x;
    let wide = avail > 520.0;
    let (title_w, plays_x, album_x) = match (wide, o.show_album, o.plays_col) {
        (true, true, true) => (avail * 0.45, Some(x + avail * 0.82), Some(x + avail * 0.5)),
        (true, true, false) => (avail * 0.55, None, Some(x + avail * 0.6)),
        (true, false, true) => (avail * 0.78, Some(x + avail * 0.82), None),
        _ => (avail, None, None),
    };
    let plays = t
        .plays
        .map(|n| crate::tr!("status-plays", count = n, shown = crate::i18n::count(n)));
    // On light pages the accent is deepened against the page, not the playing row's darker
    // fill: a pale one fell to 2:1 there.
    let title_col = if dimmed || o.hidden {
        theme::with_alpha(theme::text_dim(), opacity)
    } else if o.current {
        if theme::light() {
            theme::deepen(o.accent, row_bg, 4.5)
        } else {
            o.accent
        }
    } else {
        theme::text()
    };
    let artists = if o.album_artists {
        String::new()
    } else {
        t.artist_line()
    };
    let sub = match (&plays, plays_x) {
        (Some(p), None) if artists.is_empty() => Some(p.clone()),
        (Some(p), None) => Some(format!("{artists} \u{2022} {p}")),
        _ => (!artists.is_empty()).then_some(artists),
    };
    // Who added it first: in a narrow queue the end of the line is cut off.
    let sub = match (sub, &o.added) {
        (Some(s), Some(by)) if !s.is_empty() => Some(format!("{by} • {s}")),
        (_, Some(by)) => Some(by.clone()),
        (sub, _) => sub,
    };
    let title_y = if sub.is_some() { cy - 18.0 } else { cy - 9.0 };
    // A downloaded song is marked at the start of its second line (of its only one, with none).
    let marked = crate::downloads::is_listed(t);
    let mark_w = if marked { DOWNLOAD_MARK_W } else { 0.0 };
    let (title_x, title_room) = if sub.is_none() {
        (x + mark_w, title_w - mark_w)
    } else {
        (x, title_w)
    };
    if marked {
        download_mark(ui, x, if sub.is_some() { cy + 10.0 } else { cy }, opacity);
    }
    title_at(
        ui,
        pos2(title_x, title_y),
        &t.title,
        t.explicit,
        theme::semibold(14.5),
        title_col,
        title_room,
    );
    if let Some(sub) = &sub {
        // Left out, the artists aren't linked either: "M" would find the M of "1M plays".
        let links = if o.album_artists {
            &[][..]
        } else {
            &t.artists[..]
        };
        artist_text(
            ui,
            pos2(x + mark_w, cy + 2.0),
            sub,
            links,
            video_id,
            theme::regular(13.0),
            dim,
            title_w - mark_w,
            acts,
        );
    }
    if let (Some(px), Some(p)) = (plays_x, &plays) {
        ui.painter().text(
            pos2(px, cy),
            Align2::LEFT_CENTER,
            p,
            theme::regular(13.5),
            dim,
        );
    }
    if let (Some(ax), Some(album)) = (album_x, &t.album) {
        let w = plays_x.unwrap_or(text_right) - ax - 10.0;
        let album_color = theme::with_alpha(theme::text_dim(), opacity);
        let g = galley(ui, &album.name, theme::regular(13.5), album_color, w);
        let ar = Rect::from_min_size(pos2(ax, cy - 9.0), g.size());
        ui.painter().galley(ar.min, g.clone(), album_color);
        // Album name opens the album, like the artist names.
        if let Some(id) = &album.id {
            let r = named(
                ui.interact(ar, resp.id.with("album"), Sense::click()),
                &album.name,
            );
            let r = r.on_hover_cursor(egui::CursorIcon::PointingHand);
            if r.hovered() {
                ui.painter().hline(
                    ar.x_range(),
                    ar.bottom() - 1.0,
                    egui::Stroke::new(1.0, album_color),
                );
            }
            if r.clicked() {
                acts.push(Action::Open(Target::Album(id.clone())));
            }
        }
        tip_if_elided(ui, ar, &g, &album.name);
    }
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    if let Some(rating) = rating {
        let label = match rating {
            SongRating::Like => crate::tr!("ui-unlike"),
            SongRating::Dislike => crate::tr!("ui-remove-dislike"),
            SongRating::Indifferent => crate::tr!("ui-like-song"),
        };
        let slot = Rect::from_center_size(pos2(text_right + rating_w / 2.0, cy), Vec2::splat(26.0));
        let button = named(
            ui.interact(slot, base.id.with(("rating", label)), Sense::click()),
            label,
        )
        .on_hover_cursor(egui::CursorIcon::PointingHand);
        let gesture = super::ratings::like_gesture(
            ui,
            &button,
            super::ratings::rating_id(t),
            rating == SongRating::Like,
            None,
        );
        let highlighted = button.hovered() || button.has_focus();
        if cfg!(any(target_os = "ios", target_os = "android"))
            || rating != SongRating::Indifferent || hovered || button.has_focus() {
            if rating == SongRating::Dislike {
                if highlighted && theme::light() {
                    ui.painter()
                        .circle_filled(slot.center(), 11.0, theme::shade(0.68));
                }
                super::vector::dislike(
                    ui,
                    slot.center(),
                    14.0,
                    true,
                    if highlighted { Color32::WHITE } else { dim },
                );
            } else {
                // The heart itself shows the pointer's on it: an empty one fills grey, as a
                // ring of colour round it looked like part of the row (#505).
                let ink = if !highlighted {
                    dim
                } else if theme::light() {
                    theme::text()
                } else {
                    Color32::WHITE
                };
                let fill = if rating == SongRating::Like {
                    ink
                } else {
                    theme::text_dim()
                };
                // The pointer only: keyboard focus has its ring, and a filled heart would read as liked.
                let filled = if rating == SongRating::Like || button.hovered() {
                    1.0
                } else {
                    0.0
                };
                super::ratings::unlike_heart(
                    ui,
                    slot.center(),
                    14.0,
                    filled,
                    ink,
                    fill,
                    gesture.progress,
                );
            }
            focus_ring(ui, &button, slot, 13.0);
        }
        if gesture.hint {
            super::ratings::unlike_hint(ui, &button);
        } else if rating != SongRating::Like {
            button.clone().on_hover_text(label);
        }
        if gesture.activate {

            acts.push(match rating {
                SongRating::Like => Action::RemoveLike(super::ratings::rated_track(t)),
                SongRating::Dislike => {
                    Action::RemoveDislike(super::ratings::rating_id(t).to_owned())
                }
                SongRating::Indifferent => Action::Like(super::ratings::rated_track(t), true),
            });
        }
    }
    // Not `hovered`: the queue's drag grip counts as dragged from the press, which would hide
    // the × before the click lands. The queue leaves it out once a drag has really started.
    match o.queue_remove.filter(|_| !touch_queue && pointer_on(&base)) {
        Some(i) => {
            let x = Rect::from_center_size(pos2(right - 14.0, cy), Vec2::splat(28.0));
            let xr = named(
                ui.interact(x, base.id.with("rm"), Sense::click()),
                crate::tr!("ui-remove-queue"),
            )
            .on_hover_cursor(egui::CursorIcon::PointingHand);
            if xr.hovered() {
                ui.painter()
                    .circle_filled(x.center(), 14.0, theme::glass(0.16));
            }
            icon_at(
                ui,
                x.center(),
                icon::X,
                15.0,
                if xr.hovered() {
                    theme::text()
                } else {
                    theme::text_dim()
                },
            );
            if xr.clicked() {
                acts.push(Action::QueueRemove(i));
            }
        }
        None => {
            if let Some(d) = t.duration.filter(|_|dur_w>0.0) {
                digits_at(
                    ui,
                    pos2(right, cy),
                    &super::fmt_time(d),
                    theme::regular(13.0),
                    dim,
                );
            }
        }
    }
    let more_rect = if touch_menu {
        Rect::from_center_size(
            pos2(rect.right() - 24.0, cy),
            vec2(48.0, rect.height().min(48.0)),
        )
    } else {
        Rect::from_center_size(pos2(rect.right() - 20.0, cy), Vec2::splat(30.0))
    };
    // Hidden at rest in some themes, not gone: it's there on hover, and right click opens the same menu.
    let more_id = base.id.with("more");
    let open_id = more_id.with("open");
    if cfg!(any(target_os = "ios", target_os = "android"))
        || touch_queue
        || !rl.hover_menu
        || hovered
        || ui.data(|d| d.get_temp::<bool>(open_id).unwrap_or(false))
    {
        let more = more_button(ui, more_rect, more_id, crate::tr!("ui-song-options"));
        menu_popup(&more)
            .close_behavior(egui::PopupCloseBehavior::CloseOnClickOutside)
            .show(|ui| {
                song_menu(
                    ui,
                    t,
                    None,
                    o.liked,
                    o.remove.as_ref(),
                    o.queue_remove,
                    acts,
                )
            });
        if rl.hover_menu {
            let open = egui::Popup::is_id_open(ui.ctx(), egui::Popup::default_response_id(&more));
            ui.data_mut(|d| d.insert_temp(open_id, open));
        }
    }
    // Right-click anywhere on the row opens the same menu.
    context_popup(&resp)
        .close_behavior(egui::PopupCloseBehavior::CloseOnClickOutside)
        .show(|ui| {
            song_menu(
                ui,
                t,
                None,
                o.liked,
                o.remove.as_ref(),
                o.queue_remove,
                acts,
            )
        });
    resp
}

/// A time ending at `right`, in even-width digits when the theme has them.
pub fn digits_at(ui: &Ui, right: Pos2, s: &str, font: egui::FontId, color: Color32) -> Rect {
    if !crate::preset::active().app.tabular_digits {
        return ui
            .painter()
            .text(right, Align2::RIGHT_CENTER, s, font, color);
    }
    time_at(ui, right, Align2::RIGHT_CENTER, s, font, color)
}

/// `s` with every digit centred in a cell as wide as the widest digit, so a running time
/// keeps its width and doesn't shuffle sideways each second (egui can't ask the font for
/// its tabular figures). Everything else keeps its own width.
pub fn time_galley(
    ui: &Ui,
    s: &str,
    font: egui::FontId,
    color: Color32,
) -> std::sync::Arc<egui::Galley> {
    use egui::text::{LayoutJob, TextFormat};
    // The exact advance, not the galley's rounded-out size.
    let advance = |g: &egui::Galley| g.rows.first().map_or(0.0, |r| r.row.size.x);
    let width_of = |c: char| {
        advance(
            &ui.painter()
                .layout_no_wrap(c.to_string(), font.clone(), color),
        )
    };
    let widths: [f32; 10] = std::array::from_fn(|d| width_of(char::from(b'0' + d as u8)));
    let cell = widths.iter().copied().fold(0.0, f32::max);
    let format = TextFormat::simple(font.clone(), color);
    let mut job = LayoutJob::default();
    // The space each digit leaves after itself, given to whatever comes next.
    let mut carry = 0.0;
    // What the whole should measure: the same for every time of the same shape.
    let mut target = 0.0;
    let mut buf = [0u8; 4];
    for c in s.chars() {
        let pad = c.to_digit(10).map_or(0.0, |d| cell - widths[d as usize]);
        target += if c.is_ascii_digit() {
            cell
        } else {
            width_of(c)
        };
        job.append(c.encode_utf8(&mut buf), carry + pad / 2.0, format.clone());
        carry = pad / 2.0;
    }
    // The last digit's trailing half, so the width doesn't hang on which digit ends it.
    job.append("", carry, format);
    let g = ui.fonts_mut(|f| f.layout_job(job.clone()));
    // Glyph advances are snapped, so the sum can be a hair off: make it up at the end.
    let off = target - advance(&g);
    if off.abs() < 1e-3 {
        return g;
    }
    if let Some(last) = job.sections.last_mut() {
        last.leading_space = (last.leading_space + off).max(0.0);
    }
    ui.fonts_mut(|f| f.layout_job(job))
}

/// A running time `g` painted at `at` that's a button too (on `hit`): a click swaps the
/// song's length for the time left and back (`left`). Its own target, over the player
/// bar's click for now playing; brighter while hovered or focused.
pub fn time_toggle(
    ui: &Ui,
    hit: Rect,
    at: Pos2,
    g: std::sync::Arc<egui::Galley>,
    [rest, hover]: [Color32; 2],
    left: &mut bool,
) {
    let name = if *left {
        tr!("player-time-show-length", time = g.text())
    } else {
        tr!("player-time-show-left", time = g.text())
    };
    let resp = named(
        ui.interact(hit, ui.scope_id().with("time-toggle"), Sense::click()),
        &name,
    )
    .on_hover_cursor(egui::CursorIcon::PointingHand);
    if resp.clicked() {
        *left = !*left;
    }
    let ring = Rect::from_min_size(at, g.size()).expand(2.0);
    focus_ring(ui, &resp, ring, 4.0);
    // Themes without a focus ring still show where focus is, white text over video included.
    if resp.has_focus() && crate::preset::active().app.controls.focus.is_none() {
        ui.painter().rect_stroke(
            ring,
            4.0,
            egui::Stroke::new(1.0, hover),
            egui::StrokeKind::Outside,
        );
    }
    let lit = resp.hovered() || resp.has_focus();
    ui.painter()
        .galley_with_override_text_color(at, g, if lit { hover } else { rest });
}

/// `rect` (a seek bar's time tip) moved as needed to stay 2 px inside the window.
pub fn keep_in_window(ui: &Ui, rect: Rect) -> Rect {
    let win = ui.ctx().content_rect().shrink(2.0);
    let shift =
        (win.min - rect.min).max(egui::Vec2::ZERO) + (win.max - rect.max).min(egui::Vec2::ZERO);
    rect.translate(shift)
}

/// [`time_galley`] painted with `align` at `pos`, as `Painter::text` would.
pub fn time_at(
    ui: &Ui,
    pos: Pos2,
    align: Align2,
    s: &str,
    font: egui::FontId,
    color: Color32,
) -> Rect {
    let g = time_galley(ui, s, font, color);
    let rect = align.anchor_size(pos, g.size());
    ui.painter().galley(rect.min, g, color);
    rect
}

/// The round 20 px tick box centered on `c`: the accent with a tick when on, an outline when
/// off. `id` keys its animation; `hover` and `press` are its row's or label's.
fn checkbox(ui: &Ui, id: egui::Id, c: Pos2, on: bool, hover: bool, press: bool) {
    let ctx = ui.ctx();
    let t = theme::anim_bool_linear(ctx, id.with("on"), on, 0.3);
    let h = theme::anim_bool(ctx, id.with("h"), hover, 0.12);
    let p = theme::anim_bool(ctx, id.with("p"), press, 0.08);
    let accent = ctx
        .data(|d| d.get_temp::<Color32>(egui::Id::unique("accent")))
        .unwrap_or(theme::RED);
    // The fill comes first and the tick draws in after it; going off, the other way round.
    let fill = theme::ease_out(t / 0.6);
    let tick = theme::ease_out((t - 0.3) / 0.7);
    // Going on, it swells a little past its size; pressed, it gives.
    let pop = if on {
        0.14 * (t * std::f32::consts::PI).sin()
    } else {
        0.0
    };
    let r = 10.0 * (1.0 + pop - 0.1 * p);
    let painter = ui.painter();
    if fill < 1.0 {
        painter.circle_filled(c, r, theme::glass(0.06 * h * (1.0 - fill)));
        let line = theme::lerp_color(theme::text_dim(), theme::text(), h);
        painter.circle_stroke(
            c,
            r - 0.75,
            egui::Stroke::new(1.5, theme::with_alpha(line, 1.0 - fill)),
        );
    }
    if fill > 0.0 {
        painter.circle_filled(c, r, theme::with_alpha(accent, fill));
    }
    if tick > 0.0 {
        // On a pale accent a white tick would vanish into it.
        let ink = if theme::luma(accent) > 160.0 {
            Color32::from_gray(20)
        } else {
            Color32::WHITE
        };
        let s = r / 10.0;
        let [a, b, e] = [vec2(-4.0, 0.3), vec2(-1.3, 3.0), vec2(4.0, -3.0)].map(|v| c + v * s);
        let (l1, l2) = ((b - a).length(), (e - b).length());
        let d = tick * (l1 + l2);
        let points = if d <= l1 {
            vec![a, a + (b - a) * (d / l1)]
        } else {
            vec![a, b, b + (e - b) * ((d - l1) / l2)]
        };
        let w = 2.2 * s;
        for end in [points[0], points[points.len() - 1]] {
            painter.circle_filled(end, w / 2.0, ink);
        }
        painter.add(egui::Shape::line(points, egui::Stroke::new(w, ink)));
    }
}

/// A [`checkbox`] and its label beside it, all of it one click: Autoplay in Up next. A long
/// label wraps, the box staying by its first line.
pub fn check(ui: &mut Ui, on: &mut bool, text: &str) -> Response {
    let gap = 10.0;
    let font = egui::TextStyle::Body.resolve(ui.style());
    let galley = ui.painter().layout(
        text.to_owned(),
        font,
        Color32::PLACEHOLDER,
        (ui.available_width() - 20.0 - gap).max(40.0),
    );
    let (rect, mut resp) = ui.allocate_exact_size(
        vec2(20.0 + gap + galley.size().x, galley.size().y.max(22.0)),
        Sense::click(),
    );
    if resp.clicked() {
        *on = !*on;
        resp.mark_changed();
    }
    let value = *on;
    resp.widget_info(|| {
        egui::WidgetInfo::selected(egui::Role::CheckBox, ui.is_enabled(), value, text)
    });
    let resp = resp.on_hover_cursor(egui::CursorIcon::PointingHand);
    let first = galley
        .rows
        .first()
        .map_or(galley.size().y, |r| r.rect().height());
    let top = rect.top() + ((rect.height() - galley.size().y) / 2.0).max(0.0);
    checkbox(
        ui,
        resp.id,
        pos2(rect.left() + 10.0, top + first / 2.0),
        value,
        resp.hovered(),
        resp.is_pointer_button_down_on(),
    );
    let h = theme::anim_bool(ui.ctx(), resp.id.with("label"), resp.hovered(), 0.12);
    ui.painter().galley(
        pos2(rect.left() + 20.0 + gap, top),
        galley,
        theme::lerp_color(theme::text_dim(), theme::text(), h),
    );
    resp
}

/// Section header with optional strapline/avatar and ‹ › scroll arrows, which of them have
/// somewhere to go ([`shelf_arrows`]). One that doesn't is dimmed, so the other keeps its
/// place under the pointer; with neither, both are hidden.
/// Returns (scroll left, scroll right) clicks.
pub fn shelf_header(
    ui: &mut Ui,
    title: &str,
    strap: Option<&str>,
    strap_thumb: Option<&str>,
    arrows: Option<(bool, bool)>,
) -> (bool, bool) {
    shelf_header_menu(ui, title, strap, strap_thumb, arrows, None)
}

/// [`shelf_header`] with a ⋮ at its end when `hide` is given, whose menu hides the section
/// (sets `hide`).
pub fn shelf_header_menu(
    ui: &mut Ui,
    title: &str,
    strap: Option<&str>,
    strap_thumb: Option<&str>,
    arrows: Option<(bool, bool)>,
    hide: Option<&mut bool>,
) -> (bool, bool) {
    shelf_header_action(ui, title, strap, strap_thumb, arrows, None, hide).0
}

/// [`shelf_header`] with a labelled action at its end, such as History on the Listen again
/// shelf, and the ⋮ when `hide` is given. Returns the arrow clicks and whether the action
/// was clicked.
pub fn shelf_header_action(
    ui: &mut Ui,
    title: &str,
    strap: Option<&str>,
    strap_thumb: Option<&str>,
    arrows: Option<(bool, bool)>,
    action: Option<&str>,
    hide: Option<&mut bool>,
) -> ((bool, bool), bool) {
    let mut res = (false, false);
    let mut clicked = false;
    let look = &crate::preset::active().app;
    ui.add_space(26.0);
    ui.horizontal(|ui| {
        if let Some(url) = strap_thumb {
            let (r, _) = ui.allocate_exact_size(Vec2::splat(40.0), Sense::hover());
            ui.painter()
                .circle_filled(r.center(), 20.0, theme::glass(0.1));
            paint_remote(
                ui,
                url,
                r,
                20.0,
                Rect::from_min_max(pos2(0.0, 0.0), pos2(1.0, 1.0)),
                Color32::WHITE,
            );
            ui.add_space(4.0);
        }
        // The buttons' room is kept free, so a long title wraps before it: 34 per icon
        // button, plus the action pill's own width where there is one.
        let buttons = 2 * usize::from(arrows.is_some()) + usize::from(hide.is_some());
        let mut room = buttons as f32 * (34.0 + ui.spacing().item_spacing.x);
        if let Some(label) = action {
            room += pill_width(ui, label, None) + ui.spacing().item_spacing.x;
        }
        ui.vertical(|ui| {
            ui.set_max_width((ui.available_width() - room).max(40.0));
            if let Some(s) = strap {
                ui.label(
                    egui::RichText::new(s.to_uppercase())
                        .font(theme::semibold(12.0))
                        .color(theme::with_alpha(theme::text_dim(), look.strap_alpha)),
                );
            }
            ui.label(
                egui::RichText::new(title)
                    .font(theme::weighted(look.heading_weight, look.heading_px))
                    .extra_letter_spacing(look.heading_tracking_em * look.heading_px)
                    .color(theme::text()),
            );
        });
        if arrows.is_some() || action.is_some() || hide.is_some() {
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if let Some(hide) = hide {
                    // Keyed by the title, so a menu left open closes when a refreshed Home puts
                    // another section here, rather than hiding that one.
                    ui.push_id(("shelf-menu", title), |ui| {
                        let more = icon_button(
                            ui,
                            icon::ELLIPSIS_VERTICAL,
                            18.0,
                            &crate::tr!("home-section-options", title = title),
                            false,
                        );
                        menu_popup(&more).show(|ui| {
                            menu_body(ui, 200.0);
                            if menu_action(ui, Some(icon::X), crate::tr!("home-hide-section")) {
                                *hide = true;
                                ui.close();
                            }
                        });
                    });
                }
                if let Some((left, right)) = arrows {
                    ui.scope(|ui| {
                        if !left && !right {
                            // They keep their room, or the page would shift as they come and go.
                            ui.set_invisible();
                        }
                        let turn = crate::preset::active().app.controls.arrow_hover;
                        let mut arrow = |on, glyph, name: &str| {
                            ui.add_enabled_ui(on, |ui| {
                                icon_button_turning(ui, glyph, 18.0, name, false, turn)
                            })
                            .inner
                            .clicked()
                        };
                        res.1 = arrow(
                            right,
                            icon::CHEVRON_RIGHT,
                            &crate::tr!("ui-scroll-right", title = title),
                        );
                        res.0 = arrow(
                            left,
                            icon::CHEVRON_LEFT,
                            &crate::tr!("ui-scroll-left", title = title),
                        );
                    });
                }
                // Left of the arrows, so they and the menu line up with every other shelf's.
                if let Some(label) = action {
                    clicked = pill(ui, label, None, false).clicked();
                }
            });
        }
    });
    ui.add_space(12.0);
    (res, clicked)
}

/// Aligned starts for complete viewport pages, with a full final page.
fn shelf_page_starts(count: usize, visible: usize) -> Vec<usize> {
    let visible = visible.max(1);
    let last = count.saturating_sub(visible);
    let mut starts = vec![0];
    let mut next = visible;
    while next < last {
        starts.push(next);
        next += visible;
    }
    if last > *starts.last().unwrap() {
        starts.push(last);
    }
    starts
}

fn shelf_page_target(starts: &[usize], step: f32, from: f32, nudge: i32) -> f32 {
    let next = if nudge > 0 {
        starts
            .iter()
            .copied()
            .find(|&start| start as f32 * step > from + 0.5)
            .unwrap_or(*starts.last().unwrap())
    } else {
        starts
            .iter()
            .copied()
            .rev()
            .find(|&start| (start as f32 * step) < from - 0.5)
            .unwrap_or(starts[0])
    };
    next as f32 * step
}

fn shelf_arrows_id(id: &str) -> egui::Id {
    egui::Id::unique(("hscroll", id)).with("arrows")
}

/// Which arrows (left, right) have somewhere to go on the [`h_scroll`] of this `id`, as last
/// laid out. At its end there can be `more` to bring in, which the right one asks for.
pub fn shelf_arrows(ui: &Ui, id: &str, more: bool) -> (bool, bool) {
    let (left, right) = ui
        .ctx()
        .data(|d| d.get_temp(shelf_arrows_id(id)))
        .unwrap_or_default();
    (left, right || (more && left))
}

fn shelf_reveal_id(id: &str) -> egui::Id {
    egui::Id::unique(("hscroll", id)).with("reveal")
}

/// Has the [`h_scroll`] of this `id` glide to its item `index` when it's next laid out:
/// items added at its far end are out of sight until then.
pub fn shelf_reveal(ctx: &egui::Context, id: &str, index: usize) {
    ctx.data_mut(|d| d.insert_temp(shelf_reveal_id(id), index));
}

/// How many whole items `item_width` wide, `gap` apart, a shelf `full` wide shows at once.
pub fn shelf_visible(full: f32, item_width: f32, gap: f32) -> usize {
    // The nudge keeps a grid sized to fit exactly (Quick picks) from losing a column to rounding.
    ((full + gap) / (item_width + gap) + 1e-3).floor().max(1.0) as usize
}

/// Horizontal scroller that animates between aligned pages of cards or song columns.
pub fn h_scroll<R>(
    ui: &mut Ui,
    id: &str,
    nudge: i32,
    count: usize,
    item_width: f32,
    gap: f32,
    add: impl FnOnce(&mut Ui) -> R,
) -> (R, bool) {
    #[cfg(any(target_os = "android", target_os = "ios"))]
    {
        super::mobile::full_bleed_rail(ui, id, |ui, padding| {
            h_scroll_inner(ui, id, nudge, count, item_width, gap, padding, add)
        })
    }
    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    {
        h_scroll_inner(ui, id, nudge, count, item_width, gap, 0.0, add)
    }
}

#[allow(clippy::too_many_arguments)]
fn h_scroll_inner<R>(
    ui: &mut Ui,
    id: &str,
    nudge: i32,
    count: usize,
    item_width: f32,
    gap: f32,
    padding: f32,
    add: impl FnOnce(&mut Ui) -> R,
) -> (R, bool) {
    let sid = egui::Id::unique(("hscroll", id));
    let anim_id = sid.with("anim");
    // ScrollArea hashes its id_salt once more. Read that same ID, or left clicks
    // always appear to start from zero.
    let state_id = ui.make_persistent_id(egui::IdSalt::new(sid));
    let current =
        egui::scroll_area::State::load(ui.ctx(), state_id).map_or(0.0, |s| s.clamped_offset().x);
    let target_id = sid.with("target");
    let coast_id = sid.with("coast");
    // Calls off a glide: the arrows' and a flick's.
    let stop_glide = |ctx: &egui::Context| {
        ctx.data_mut(|d| {
            d.remove::<f32>(target_id);
            d.remove::<f32>(coast_id);
        })
    };
    let step = item_width + gap;
    let full = ui.available_width();
    let bleed = padding > 0.0;
    let visible = shelf_visible(full - 2.0 * padding, item_width, gap);
    // Desktop keeps its aligned whole-card pages; mobile can show a hint of
    // the next card and scroll it right through to the actual display edge.
    let viewport = if bleed { full } else { (visible as f32 * step - gap).min(full) };
    let starts = shelf_page_starts(count, visible);
    let last_start = *starts.last().unwrap();
    // Desktop aligns the final page; on mobile the last item ends at the inset.
    let content_width = if bleed {
        (count as f32 * step - gap).max(0.0)
    } else {
        (last_start as f32 * step + viewport).max(count as f32 * step - gap)
    };
    let max_scroll = (content_width + 2.0 * padding - viewport).max(0.0);
    let mut reached_end = false;
    // Where the arrows send it, and apart from that where a flick coasts to: the arrows
    // page on from where it is now, not from where a flick would have stopped.
    let mut target: Option<f32> = ui.ctx().data(|d| d.get_temp(target_id));
    let mut coast: Option<f32> = ui.ctx().data(|d| d.get_temp(coast_id));
    let mut go = None;
    if nudge != 0 {
        let t = shelf_page_target(&starts, step, target.unwrap_or(current), nudge).min(max_scroll);
        reached_end = nudge > 0 && count > visible && if bleed {
            (t - max_scroll).abs() < 0.5
        } else {
            (t - last_start as f32 * step).abs() < 0.5
        };
        go = Some(t);
    }
    // An item asked into view leads the shelf, or is on its last page.
    if let Some(index) = ui
        .ctx()
        .data_mut(|d| d.remove_temp::<usize>(shelf_reveal_id(id)))
    {
        go = Some((index.min(last_start) as f32 * step).min(max_scroll));
    }
    if let Some(t) = go {
        // Snap the animator to the real position, then glide to the target.
        ui.ctx().animate_value_with_time(anim_id, current, 0.0);
        (target, coast) = (Some(t), None);
        ui.ctx().data_mut(|d| {
            d.insert_temp(target_id, t);
            d.remove::<f32>(coast_id);
        });
    }
    // Mobile uses egui's own touch kinetic scroll, with vertical drags transferred
    // to the enclosing page before the shelf's ScrollArea begins. Keep desktop
    // mouse drag and discrete paging as before.
    use egui::scroll_area::{DragScroll, ScrollSource};
    let mut area = egui::ScrollArea::horizontal()
        .id_salt(sid)
        .max_width(viewport)
        .scroll_bar_visibility(egui::scroll_area::ScrollBarVisibility::AlwaysHidden)
        .scroll_source(ScrollSource {
            drag: DragScroll::Never,
            ..ScrollSource::default()
        });
    if bleed {
        area = area.content_margin(egui::Margin::symmetric(padding as i8, 0))
            .auto_shrink([false, true]);
    }
    let size_id = sid.with("size");
    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    let mut held: Option<f32> = None;
    #[cfg(any(target_os = "android", target_os = "ios"))]
    let held: Option<f32> = None;
    let cards = ui
        .ctx()
        .data(|d| d.get_temp::<Vec2>(size_id))
        .map(|size| Rect::from_min_size(ui.cursor().min, size));
    // Sideways scrolling over the shelf (touchpad, Shift+wheel) takes over from any glide,
    // or the glide would put it back.
    if cards.is_some_and(|r| ui.rect_contains_pointer(r))
        && ui.input(|i| i.smooth_scroll_delta.x != 0.0)
    {
        (target, coast) = (None, None);
        stop_glide(ui.ctx());
    }
    #[cfg(any(target_os = "android", target_os = "ios"))]
    let saved_kinetic = {
        let drag = state_id.with("area");
        let source = native_rail_drag(ui, state_id, cards.filter(|_| max_scroll > 0.5));
        area = area.scroll_source(ScrollSource { drag: source, ..ScrollSource::default() });
        let fresh_touch = cards.is_some_and(|r| ui.rect_contains_pointer(r))
            && ui.input(|i| i.pointer.primary_pressed());
        if fresh_touch || ui.ctx().dragged_id() == Some(drag) {
            (target, coast) = (None, None);
            stop_glide(ui.ctx());
        }
        native_rail_kinetic(ui, fresh_touch || target.is_some())
    };
    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    if let Some(rect) = cards {
        #[cfg(test)]
        register_native_rail(ui, sid.with("drag"), sid.with("axis"));
        let resp = ui.interact(rect, sid.with("drag"), Sense::DRAG);
        match shelf_drag(ui, &resp, sid.with("axis")) {
            ShelfDrag::Move(dx) => {
                // A drag takes over from any glide.
                (target, coast) = (None, None);
                stop_glide(ui.ctx());
                held = Some((current - dx).clamp(0.0, max_scroll));
            }
            ShelfDrag::Coast(dx) => {
                let c = (current - dx).clamp(0.0, max_scroll);
                ui.ctx().animate_value_with_time(anim_id, current, 0.0);
                coast = Some(c);
                ui.ctx().data_mut(|d| d.insert_temp(coast_id, c));
            }
            ShelfDrag::Idle => {}
        }
    }
    if let Some(x) = held {
        area = area.horizontal_scroll_offset(x);
    } else if let Some(t) = target.or(coast) {
        let v = ui
            .ctx()
            .animate_value_with_time(anim_id, t, 0.35 * theme::speed());
        area = area.horizontal_scroll_offset(v);
        if (v - t).abs() < 0.5 {
            stop_glide(ui.ctx());
        }
    }
    let out = area.show(ui, |ui| {
        ui.horizontal_top(|ui| {
            ui.set_min_width(content_width);
            add(ui)
        })
        .inner
    });
    #[cfg(any(target_os = "android", target_os = "ios"))]
    { ui.spacing_mut().scroll.kinetic = saved_kinetic; }
    ui.ctx().data_mut(|d| {
        // Not `inner_rect`'s height: that's all the room left below, over the next shelves.
        d.insert_temp(size_id, vec2(out.inner_rect.width(), out.content_size.y));
    });
    // For the header's next frame: it's drawn before the shelf.
    let at = target.unwrap_or(out.state.clamped_offset().x);
    let goes = |nudge| shelf_page_target(&starts, step, at, nudge).min(max_scroll);
    let arrows = (goes(-1) < at - 0.5, goes(1) > at + 0.5);
    let was = ui
        .ctx()
        .data_mut(|d| std::mem::replace(d.get_temp_mut_or_default(shelf_arrows_id(id)), arrows));
    if was != arrows {
        ui.ctx().request_repaint();
    }
    (out.inner, reached_end)
}

/// Home's variable-width rails use the same touch axis arbitration as the
/// shared shelves. The measured viewport/content size determines overflow.
#[cfg(any(test, target_os = "android", target_os = "ios"))]
pub(super) fn touch_home_rail<R>(
    ui: &mut Ui,
    id: impl Copy + std::hash::Hash + std::fmt::Debug,
    padding: f32,
    add: impl FnOnce(&mut Ui) -> R,
) -> R {
    use egui::scroll_area::ScrollSource;
    let sid = ui.make_persistent_id(egui::IdSalt::new(id));
    let size_id = sid.with("home-rail-size");
    let last: Option<(Vec2, f32)> = ui.ctx().data(|d| d.get_temp(size_id));
    let fresh_touch = last.is_some_and(|(size, max)| max > 0.5
        && ui.rect_contains_pointer(Rect::from_min_size(ui.cursor().min, size)))
        && ui.input(|i| i.pointer.primary_pressed());
    let rect = last.filter(|(_, max)| *max > 0.5)
        .map(|(size, _)| Rect::from_min_size(ui.cursor().min, size));
    let source = native_rail_drag(ui, sid, rect);
    let saved_kinetic = native_rail_kinetic(ui, fresh_touch);
    let out = egui::ScrollArea::horizontal()
        .id_salt(id)
        .content_margin(egui::Margin::symmetric(padding as i8, 0))
        .auto_shrink([false, true])
        .scroll_bar_visibility(egui::scroll_area::ScrollBarVisibility::AlwaysHidden)
        .scroll_source(ScrollSource {
            drag: source,
            ..ScrollSource::default()
        })
        .show(ui, add);
    ui.spacing_mut().scroll.kinetic = saved_kinetic;
    ui.ctx().data_mut(|d| {
        d.insert_temp(size_id, (
            vec2(out.inner_rect.width(), out.content_size.y),
            (out.content_size.x - out.inner_rect.width()).max(0.0),
        ));
    });
    out.inner
}

// The tested egui 0.37 ScrollArea registers its native drag target at
// scroll_area_id.with("area") before laying out the content. A rail's vertical
// touch is transferred to it there, not forwarded as an animation after draw.
#[cfg(any(test, target_os = "android", target_os = "ios"))]
type ParentScroll = (egui::Id, egui::LayerId);
#[cfg(any(test, target_os = "android", target_os = "ios"))]
fn parent_scroll_scope() -> egui::Id {
    egui::Id::unique("mobile-native-parent-scroll")
}

#[cfg(any(test, target_os = "android", target_os = "ios"))]
pub(super) struct NativeScrollParent {
    ctx: egui::Context,
    previous: Option<ParentScroll>,
}

#[cfg(any(test, target_os = "android", target_os = "ios"))]
impl Drop for NativeScrollParent {
    fn drop(&mut self) {
        self.ctx.data_mut(|d| {
            if let Some(previous) = self.previous {
                d.insert_temp(parent_scroll_scope(), previous);
            } else {
                d.remove::<ParentScroll>(parent_scroll_scope());
            }
        });
    }
}

#[cfg(any(test, target_os = "android", target_os = "ios"))]
pub(super) fn native_scroll_parent(
    ui: &Ui,
    salt: impl std::hash::Hash + std::fmt::Debug,
) -> NativeScrollParent {
    let ctx = ui.ctx().clone();
    let parent = ui.make_persistent_id(egui::IdSalt::new(salt));
    let target = parent.with("area");
    if let Some(drag) = ctx.dragged_id()
        && let Some((owner, axis_id)) = ctx.data(|d| d.get_temp::<(ParentScroll, egui::Id)>(drag.with("mobile-vertical-owner")))
        && owner == (parent, ui.layer_id())
        && ctx.read_response(target).is_some()
        && !egui::Popup::is_any_open(&ctx)
    {
        // A horizontal lock belongs to the rail until release; ignore any
        // stale lock on a new egui drag. A tap/long press never passes 6pt.
        let axis = if ctx.drag_started_id() == Some(drag) {
            None
        } else {
            ctx.data(|d| d.get_temp::<(Vec2, Option<usize>, bool)>(axis_id)).and_then(|s| s.1)
        };
        let total = ctx.input(|i| i.any_touches().then(|| i.pointer.total_drag_delta()).flatten());
        if axis.is_none()
            && let Some(delta) = total.filter(|delta| delta.length() > SHELF_DRAG_LOCK)
        {
            let axis = usize::from(delta.y.abs() >= delta.x.abs());
            // Remember the first decisive direction, independently of the native
            // scroller's offset/velocity. Re-evaluate only on a new pointer drag.
            ctx.data_mut(|d| d.insert_temp(axis_id, (delta, Some(axis), true)));
            if axis == 1 {
                ctx.set_dragged_id(target);
            }
        }
    }
    let previous = ctx.data_mut(|d| {
        let previous = d.get_temp(parent_scroll_scope());
        d.insert_temp(parent_scroll_scope(), (parent, ui.layer_id()));
        previous
    });
    NativeScrollParent { ctx, previous }
}

#[cfg(any(test, target_os = "android", target_os = "ios"))]
fn register_native_rail(ui: &Ui, drag: egui::Id, axis: egui::Id) {
    // Only register a rail inside the current parent body, never in a popup
    // or a different layer (the now-playing/queue overlays have their own UI).
    ui.ctx().data_mut(|d| {
        let owner = d.get_temp::<ParentScroll>(parent_scroll_scope());
        if let Some(owner) = owner.filter(|o| o.1 == ui.layer_id()) {
            d.insert_temp(drag.with("mobile-vertical-owner"), (owner, axis));
        } else {
            d.remove::<(ParentScroll, egui::Id)>(drag.with("mobile-vertical-owner"));
        }
    });
}

/// Register the same background drag ID as the native ScrollArea, but do not
/// start moving it until the touch passes the click threshold and locks horizontal.
/// This avoids tiny tap jitters; on release the native scroller owns velocity.
#[cfg(any(test, target_os = "android", target_os = "ios"))]
fn native_rail_drag(ui: &Ui, scroll: egui::Id, rect: Option<Rect>) -> egui::scroll_area::DragScroll {
    use egui::scroll_area::DragScroll;
    let ctx = ui.ctx();
    let drag = scroll.with("area");
    let axis_id = scroll.with("native-axis");
    register_native_rail(ui, drag, axis_id);
    let active = ctx.dragged_id() == Some(drag);
    let released = ctx.drag_stopped_id() == Some(drag);
    let mut axis = ctx.data(|d| d.get_temp::<(Vec2, Option<usize>, bool)>(axis_id)).and_then(|s| s.1);
    if active {
        let total = ctx.input(|i| i.pointer.total_drag_delta()).unwrap_or_default();
        if ctx.drag_started_id() == Some(drag) { axis = None; }
        if axis.is_none() && total.length() > SHELF_DRAG_LOCK {
            axis = Some(usize::from(total.y.abs() >= total.x.abs()));
        }
        ctx.data_mut(|d| d.insert_temp(axis_id, (total, axis, true)));
    }
    if (active || released) && axis == Some(0) {
        DragScroll::OnTouch
    } else {
        if let Some(rect) = rect {
            ui.interact(rect, drag, Sense::DRAG);
        }
        DragScroll::Never
    }
}

// Stop a native horizontal fling on touch-down, without taking the widget's
// click or moving its scroll offset. The change applies only to this rail's
// native physics for this frame.
#[cfg(any(test, target_os = "android", target_os = "ios"))]
fn native_rail_kinetic(ui: &mut Ui, stop: bool) -> egui::style::KineticScrollStyle {
    let saved = ui.spacing().scroll.kinetic;
    if stop {
        ui.spacing_mut().scroll.kinetic.decay_time = 0.0;
    }
    saved
}

const SHELF_DRAG_LOCK: f32 = 6.0;

/// What a drag on a shelf asks of it this frame: move it by, or coast it on by, points.
pub(super) enum ShelfDrag {
    Idle,
    Move(f32),
    Coast(f32),
}

/// A drag on a shelf. A finger, once it has gone a few points, scrolls only the way it
/// started for the rest of it, as phones and browsers do with a scroller inside a page:
/// the shelf sideways, the page up and down. The mouse's left button drags the shelf
/// sideways only, once it has gone too far for a click. Let go, and it coasts on.
pub(super) fn shelf_drag(ui: &Ui, resp: &Response, state_id: egui::Id) -> ShelfDrag {
    use egui::style::ScrollAnimation;
    /// How much of the speed at letting go it coasts on: points per point/second.
    const COAST: f32 = 0.3;
    let (mut moved, mut axis, mut finger): (Vec2, Option<usize>, bool) = ui
        .ctx()
        .data(|d| d.get_temp(state_id))
        .unwrap_or((Vec2::ZERO, None, false));
    if resp.drag_started() {
        // Told once: the frame a finger lifts has no touches left in it.
        (moved, axis, finger) = (Vec2::ZERO, None, ui.input(|i| i.any_touches()));
    }
    let mut out = ShelfDrag::Idle;
    if resp.dragged_by(egui::PointerButton::Primary) {
        // From the press on: the pointer's own delta would count a move made just before it.
        let delta = if resp.drag_started() {
            resp.total_drag_delta().unwrap_or_default()
        } else {
            resp.drag_delta()
        };
        moved += delta;
        let step = match axis {
            Some(_) => delta,
            // Locked now, past what still counts as a click: what it went before counts too.
            None if moved.length() > SHELF_DRAG_LOCK => {
                axis = Some(usize::from(finger && moved.y.abs() >= moved.x.abs()));
                moved
            }
            None => Vec2::ZERO,
        };
        match axis {
            Some(0) => {
                ui.ctx().set_cursor_icon(egui::CursorIcon::Grabbing);
                out = ShelfDrag::Move(step.x);
            }
            Some(_) => ui.scroll_with_delta_animation(vec2(0.0, step.y), ScrollAnimation::none()),
            None => {}
        }
    }
    if resp.drag_stopped() {
        // Not when the drag was called off (Escape).
        if resp.drag_stopped_by(egui::PointerButton::Primary)
            && let Some(a) = axis
        {
            let speed = (ui.input(|i| i.pointer.velocity())[a] * COAST).clamp(-2000.0, 2000.0);
            if a == 0 {
                // With the last move, when it came in with the letting go.
                out = ShelfDrag::Coast(speed + ui.input(|i| i.pointer.delta().x));
            } else if speed.abs() > 1.0 {
                ui.scroll_with_delta_animation(
                    vec2(0.0, speed),
                    ScrollAnimation::duration(theme::secs(0.6) as f32),
                );
            }
        }
        (moved, axis) = (Vec2::ZERO, None);
    }
    ui.ctx()
        .data_mut(|d| d.insert_temp(state_id, (moved, axis, finger)));
    out
}

/// The skeleton's light band sweeping across `r`, for anything still loading.
pub fn shimmer_band(ui: &Ui, r: Rect, radius: f32, time: f64) {
    let phase = ((time * 0.8) % 1.6) as f32 - 0.3;
    let x = r.left() + (r.width() + 400.0) * phase - 200.0;
    let band = Rect::from_min_max(
        pos2((x - 120.0).max(r.left()), r.top()),
        pos2((x + 120.0).min(r.right()), r.bottom()),
    );
    if band.width() > 0.0 {
        ui.painter()
            .rect_filled(band, radius, theme::glass_panel(0.04));
    }
}

/// Paint a remote image into `rect`: the skeleton's shimmer while it downloads (not
/// egui's spinner), then a quick fade-in. One already loaded just shows.
pub fn paint_remote(ui: &Ui, url: &str, rect: Rect, radius: f32, uv: Rect, tint: Color32) {
    remote_shown(ui, url, rect, radius, uv, tint);
}

/// [`paint_remote`], false when the image couldn't be had.
fn remote_shown(ui: &Ui, url: &str, rect: Rect, radius: f32, uv: Rect, tint: Color32) -> bool {
    let fade = 0.22 / f64::from(theme::anim_speed());
    let ctx = ui.ctx();
    let now = ctx.input(|i| i.time);
    let id = egui::Id::unique(("img-fade", url));
    match egui::Image::new(url).load_for_size(ctx, rect.size()) {
        Ok(egui::load::TexturePoll::Ready { texture }) => {
            // Fade only what was seen loading; Some(None) = waiting, Some(Some(t)) = fading since t.
            let a = match ctx.data(|d| d.get_temp::<Option<f64>>(id)) {
                Some(Some(t0)) if now - t0 < fade => ((now - t0) / fade) as f32,
                Some(None) => {
                    ctx.data_mut(|d| d.insert_temp(id, Some(now)));
                    0.0
                }
                _ => 1.0,
            };
            if a < 1.0 {
                ctx.request_repaint();
            }
            let tint = tint.gamma_multiply(theme::ease_out(a));
            if crate::preset::active().app.squircle && radius >= 6.0 {
                paint_squircle_image(ui.painter(), texture.id, rect, radius, uv, tint);
            } else {
                egui::Image::from_texture(texture)
                    .uv(uv)
                    .corner_radius(CornerRadius::same(radius as u8))
                    .tint(tint)
                    .paint_at(ui, rect);
            }
        }
        Ok(egui::load::TexturePoll::Pending { .. }) => {
            ctx.data_mut(|d| d.insert_temp::<Option<f64>>(id, None));
            shimmer_band(ui, rect, radius, now);
            ctx.request_repaint_after(std::time::Duration::from_millis(66));
        }
        // A failed image keeps its plain placeholder.
        Err(_) => return false,
    }
    true
}

/// A picture in a squircle: a fan with a soft edge.
pub fn paint_squircle_image(
    painter: &egui::Painter,
    tex: egui::TextureId,
    rect: Rect,
    radius: f32,
    uv: Rect,
    tint: Color32,
) {
    if !rect.is_positive() {
        return;
    }
    let pts = squircle(rect, radius);
    let uv_at = |p: Pos2| {
        pos2(
            egui::remap(p.x, rect.x_range(), uv.x_range()),
            egui::remap(p.y, rect.y_range(), uv.y_range()),
        )
    };
    let mut mesh = egui::Mesh::with_texture(tex);
    let c = rect.center();
    mesh.vertices.push(egui::epaint::Vertex {
        pos: c,
        uv: uv_at(c),
        color: tint,
    });
    let n = pts.len() as u32;
    let feather = 0.7 / painter.ctx().pixels_per_point();
    for p in &pts {
        mesh.vertices.push(egui::epaint::Vertex {
            pos: *p,
            uv: uv_at(*p),
            color: tint,
        });
    }
    for p in &pts {
        let out = *p + (*p - c).normalized() * feather;
        mesh.vertices.push(egui::epaint::Vertex {
            pos: out,
            uv: uv_at(*p),
            color: Color32::TRANSPARENT,
        });
    }
    for i in 0..n {
        let j = (i + 1) % n;
        mesh.add_triangle(0, 1 + i, 1 + j);
        mesh.add_triangle(1 + i, 1 + n + i, 1 + j);
        mesh.add_triangle(1 + j, 1 + n + i, 1 + n + j);
    }
    painter.add(egui::Shape::mesh(mesh));
}

/// Song rows still on their way, at the end of a list that's coming in.
pub fn skeleton_rows(ui: &mut Ui, time: f64, rows: usize) {
    for _ in 0..rows {
        let (r, _) = ui.allocate_exact_size(
            vec2(
                ui.available_width(),
                crate::preset::active().app.row_look.height,
            ),
            Sense::hover(),
        );
        if !ui.is_rect_visible(r) {
            continue;
        }
        let cy = r.center().y;
        for (b, radius) in [
            (
                Rect::from_min_size(pos2(r.left() + 10.0, cy - 20.0), Vec2::splat(40.0)),
                theme::thumb_radius(),
            ),
            (
                Rect::from_min_size(
                    pos2(r.left() + 64.0, cy - 13.0),
                    vec2((r.width() * 0.3).min(260.0), 11.0),
                ),
                4.0,
            ),
            (
                Rect::from_min_size(
                    pos2(r.left() + 64.0, cy + 4.0),
                    vec2((r.width() * 0.18).min(160.0), 9.0),
                ),
                4.0,
            ),
        ] {
            ui.painter()
                .rect_filled(b, radius, theme::glass_panel(0.06));
            shimmer_band(ui, b, radius, time);
        }
        ui.ctx()
            .request_repaint_after(std::time::Duration::from_millis(66));
    }
}

/// Shimmering placeholder blocks while a page loads.
pub fn skeleton(ui: &mut Ui, time: f64, rows: usize, card: f32) {
    let shimmer = |ui: &Ui, r: Rect, radius: f32| {
        ui.painter()
            .rect_filled(r, radius, theme::glass_panel(0.06));
        shimmer_band(ui, r, radius, time);
    };
    let top = ui.cursor().top();
    for _ in 0..rows {
        ui.add_space(26.0);
        let (t, _) = ui.allocate_exact_size(vec2(220.0, 26.0), Sense::hover());
        shimmer(ui, t, 6.0);
        ui.add_space(14.0);
        ui.horizontal(|ui| {
            for _ in 0..8 {
                let (r, _) = ui.allocate_exact_size(vec2(card, card + 50.0), Sense::hover());
                shimmer(ui, Rect::from_min_size(r.min, Vec2::splat(card)), 8.0);
                shimmer(
                    ui,
                    Rect::from_min_size(r.min + vec2(0.0, card + 12.0), vec2(card * 0.8, 12.0)),
                    4.0,
                );
                shimmer(
                    ui,
                    Rect::from_min_size(r.min + vec2(0.0, card + 32.0), vec2(card * 0.5, 10.0)),
                    4.0,
                );
            }
        });
    }
    // The shimmer needs frames only while it's on screen, and 15 fps is plenty.
    if ui.is_rect_visible(Rect::from_x_y_ranges(
        ui.max_rect().x_range(),
        top..=ui.cursor().top(),
    )) {
        ui.ctx()
            .request_repaint_after(std::time::Duration::from_millis(66));
    }
}

#[cfg(test)]
mod artist_link_tests {
    use crate::model::Link;

    #[test]
    fn an_unlinked_namesake_of_a_linked_credit_is_not_looked_up() {
        let link = |name: &str, id: Option<&str>| Link {
            name: name.into(),
            id: id.map(Into::into),
        };
        let row = [
            link("Nova", Some("UCnova")),
            link("Ash", None),
            link(" nova ", None),
        ];
        assert!(
            super::has_namesake(&row, 2),
            "the unlinked Nova would open the linked one's profile"
        );
        assert!(
            !super::has_namesake(&row, 1),
            "a name of its own is still looked up"
        );
        assert!(!super::has_namesake(&[link("Nova", None)], 0));
    }
}

#[cfg(test)]
mod shelf_scroll_tests {
    use super::{shelf_page_starts, shelf_page_target};

    #[test]
    fn a_squircle_has_only_real_points() {
        let pts = crate::ui::widgets::squircle(
            egui::Rect::from_min_size(egui::Pos2::ZERO, egui::Vec2::splat(100.0)),
            20.0,
        );
        assert!(pts.iter().all(|p| p.x.is_finite() && p.y.is_finite()));
    }

    #[test]
    fn arrows_visit_aligned_pages_in_both_directions() {
        let pages = shelf_page_starts(14, 5);
        assert_eq!(pages, [0, 5, 9]);
        let mut target = 0.0;
        for direction in [1, 1, -1] {
            target = shelf_page_target(&pages, 198.0, target, direction);
        }
        assert_eq!(target, 5.0 * 198.0);
        assert_eq!(shelf_page_target(&pages, 198.0, 0.0, -1), 0.0);
    }

    #[test]
    fn short_final_page_is_filled_without_overscrolling() {
        assert_eq!(shelf_page_starts(4, 3), [0, 1]);
        assert_eq!(shelf_page_starts(3, 3), [0]);
        assert_eq!(shelf_page_starts(1, 3), [0]);
        // The old last page is between new page starts after more picks arrive.
        assert_eq!(
            shelf_page_target(&shelf_page_starts(11, 3), 436.0, 2.0 * 436.0, 1),
            3.0 * 436.0
        );
    }
}

#[cfg(test)]
mod shelf_touch_tests {
    use egui::{
        Event, Modifiers, PointerButton, Pos2, RawInput, Rect, TouchDeviceId, TouchId, TouchPhase,
        Vec2, pos2, vec2,
    };

    /// A page that scrolls up and down with two shelves of cards in it, under a finger
    /// or a mouse.
    struct Page {
        ctx: egui::Context,
        time: f64,
        /// Room above the shelves; changing it moves them on the page.
        above: f32,
        /// The arrows' nudge for the top shelf, next frame.
        nudge: i32,
        /// How many cards the top shelf has, whether more can come in at its end, and where
        /// its arrows could go as last drawn.
        count: usize,
        more: bool,
        arrows: (bool, bool),
        /// How wide its cards are.
        card: f32,
        /// The top shelf's key: the page it's on, as `pages` gives it.
        key: String,
        /// Each shelf's first card, as last drawn, and where it started.
        cards: [Rect; 2],
        start: [Pos2; 2],
        clicks: usize,
        home: bool,
    }

    /// How far each shelf has scrolled, and the page.
    #[derive(Debug, Clone, Copy)]
    struct Seen {
        shelf: [f32; 2],
        page: f32,
    }

    #[derive(Clone, Copy)]
    enum How {
        Finger,
        Mouse(PointerButton),
    }

    const LEFT: How = How::Mouse(PointerButton::Primary);

    impl Page {
        fn new(touch_screen: bool) -> Self {
            let mut p = Self {
                ctx: egui::Context::default(),
                time: 0.0,
                above: 100.0,
                nudge: 0,
                count: 20,
                more: false,
                arrows: (false, false),
                card: 150.0,
                key: "shelf-a".into(),
                cards: [Rect::NOTHING; 2],
                start: [Pos2::ZERO; 2],
                clicks: 0,
                home: false,
            };
            if touch_screen {
                // A touch elsewhere first, so the page knows there's a touch screen.
                p.frame(vec![
                    touch(TouchPhase::Start, pos2(790.0, 590.0)),
                    touch(TouchPhase::End, pos2(790.0, 590.0)),
                ]);
            }
            p.idle(3);
            p.start = p.cards.map(|c| c.min);
            p
        }

        fn new_home(count: usize) -> Self {
            let mut p = Self::new(true);
            p.home = true;
            p.count = count;
            p.idle(3);
            p.start = p.cards.map(|c| c.min);
            p
        }

        fn frame(&mut self, events: Vec<Event>) {
            let raw = RawInput {
                screen_rect: Some(Rect::from_min_size(Pos2::ZERO, vec2(800.0, 600.0))),
                time: Some(self.time),
                predicted_dt: 1.0 / 60.0,
                events,
                ..Default::default()
            };
            self.time += 1.0 / 60.0;
            let ctx = self.ctx.clone();
            let key = self.key.clone();
            let (above, nudge, count, more, width) = (
                self.above,
                std::mem::take(&mut self.nudge),
                self.count,
                self.more,
                self.card,
            );
            let home = self.home;
            let mut arrows = (false, false);
            let mut cards = [Rect::NOTHING; 2];
            let mut clicks = 0;
            let mut out = ctx.run_ui(raw, |ui| {
                let _native_parent = home.then(|| super::native_scroll_parent(ui, "page"));
                egui::ScrollArea::vertical()
                    .id_salt("page")
                    .auto_shrink(false)
                    .show(ui, |ui| {
                        ui.add_space(above);
                        for (s, card) in cards.iter_mut().enumerate() {
                            let (id, nudge, count, width) = if s == 0 {
                                (key.as_str(), nudge, count, width)
                            } else {
                                ("shelf-b", 0, 20, 150.0)
                            };
                            if s == 0 {
                                arrows = super::shelf_arrows(ui, id, more);
                            }
                            let add = |ui: &mut egui::Ui| {
                                for i in 0..count {
                                    let (r, resp) = ui.allocate_exact_size(
                                        vec2(width, 150.0),
                                        egui::Sense::click(),
                                    );
                                    if i == 0 {
                                        *card = r;
                                    }
                                    clicks += usize::from(resp.clicked());
                                }
                            };
                            if home {
                                super::touch_home_rail(ui, id, 18.0, |ui| ui.horizontal_top(add).inner);
                            } else {
                                super::h_scroll(ui, id, nudge, count, width, 10.0, add);
                            }
                            ui.add_space(50.0);
                        }
                        ui.add_space(2000.0);
                    });
            });
            out.textures_delta.clear();
            self.cards = cards;
            self.arrows = arrows;
            self.clicks += clicks;
        }

        fn idle(&mut self, frames: usize) {
            for _ in 0..frames {
                self.frame(vec![]);
            }
        }

        fn seen(&self) -> Seen {
            let moved = |s: usize| self.start[s] - self.cards[s].min;
            Seen {
                shelf: [moved(0).x, moved(1).x],
                page: moved(0).y,
            }
        }

        /// On shelf `s`, `x` points from the window's left.
        fn on(&self, s: usize, x: f32) -> Pos2 {
            pos2(x, self.cards[s].center().y)
        }

        /// A drag from `from` by `by` in `steps`, let go at the end; returns what had moved
        /// just before letting go.
        fn drag(&mut self, how: How, from: Pos2, by: Vec2, steps: usize) -> Seen {
            let button = match how {
                How::Finger => PointerButton::Primary,
                How::Mouse(b) => b,
            };
            let press = |pos, pressed| Event::PointerButton {
                pos,
                button,
                pressed,
                modifiers: Modifiers::NONE,
            };
            let finger = |phase, pos| match how {
                How::Finger => vec![touch(phase, pos)],
                How::Mouse(_) => vec![],
            };
            self.frame(
                [
                    finger(TouchPhase::Start, from),
                    vec![Event::PointerMoved(from), press(from, true)],
                ]
                .concat(),
            );
            let mut at = from;
            for _ in 0..steps {
                at += by / steps as f32;
                self.frame([finger(TouchPhase::Move, at), vec![Event::PointerMoved(at)]].concat());
            }
            let seen = self.seen();
            self.frame([vec![press(at, false)], finger(TouchPhase::End, at)].concat());
            seen
        }
    }

    fn touch(phase: TouchPhase, pos: Pos2) -> Event {
        Event::Touch {
            device_id: TouchDeviceId(1),
            id: TouchId(1),
            phase,
            pos,
            force: None,
        }
    }

    #[test]
    fn home_rail_vertical_frames_and_native_coast_match_the_parent_drag() {
        let trace = |inside: bool| {
            let mut p = Page::new_home(20);
            let from = if inside { p.on(0, 300.0) } else {
                pos2(300.0, p.cards[1].bottom() + 20.0)
            };
            let press = |pos, pressed| Event::PointerButton {
                pos, button: PointerButton::Primary, pressed, modifiers: Modifiers::NONE,
            };
            p.frame(vec![touch(TouchPhase::Start, from), Event::PointerMoved(from), press(from, true)]);
            let mut at = from;
            let mut trace = Vec::new();
            for delta in [3.0, 5.0, 12.0, 19.0, 23.0, 21.0, 17.0, 13.0, 15.0, 22.0, 18.0, 7.0] {
                at.y -= delta;
                p.frame(vec![touch(TouchPhase::Move, at), Event::PointerMoved(at)]);
                trace.push(p.seen());
            }
            p.frame(vec![press(at, false), touch(TouchPhase::End, at)]);
            for _ in 0..12 {
                p.idle(1);
                trace.push(p.seen());
            }
            assert_eq!(p.clicks, 0);
            trace
        };
        let outside = trace(false);
        let inside = trace(true);
        // The first 6pt gesture arbitration can account for a tiny offset,
        // not an extra delayed frame or a different release motion.
        for (native, rail) in outside.iter().zip(&inside) {
            assert!((native.page - rail.page).abs() <= 6.0, "{native:?} vs {rail:?}");
            assert_eq!(rail.shelf, [0.0, 0.0]);
        }
        let coast = |t: &[Seen]| t.last().unwrap().page - t[11].page;
        assert!((coast(&outside) - coast(&inside)).abs() <= 2.0);
    }

    #[test]
    fn home_rail_horizontal_lock_survives_later_vertical_motion() {
        let mut p = Page::new_home(20);
        let start = p.on(0, 400.0);
        p.frame(vec![touch(TouchPhase::Start, start), Event::PointerMoved(start), Event::PointerButton {
            pos: start, button: PointerButton::Primary, pressed: true, modifiers: Modifiers::NONE,
        }]);
        let mut at = start - vec2(25.0, 0.0);
        p.frame(vec![touch(TouchPhase::Move, at), Event::PointerMoved(at)]);
        for _ in 0..8 {
            at.y -= 18.0;
            p.frame(vec![touch(TouchPhase::Move, at), Event::PointerMoved(at)]);
        }
        assert_eq!(p.seen().page, 0.0);
        assert!(p.seen().shelf[0] > 10.0);
        p.frame(vec![Event::PointerButton { pos: at, button: PointerButton::Primary, pressed: false, modifiers: Modifiers::NONE }, touch(TouchPhase::End, at)]);
        assert_eq!(p.clicks, 0);
    }

    #[test]
    fn home_rail_vertical_swipe_and_momentum_belong_to_the_page() {
        let mut p = Page::new_home(20);
        let held = p.drag(How::Finger, p.on(0, 300.0), vec2(-8.0, -170.0), 10);
        assert!(held.page > 120.0, "{held:?}");
        assert_eq!(held.shelf, [0.0, 0.0]);
        p.idle(60);
        assert!(p.seen().page > held.page + 30.0);
        assert_eq!(p.seen().shelf, [0.0, 0.0]);
        assert_eq!(p.clicks, 0);
    }

    #[test]
    fn home_rail_horizontal_swipe_does_not_move_the_page() {
        let mut p = Page::new_home(20);
        let held = p.drag(How::Finger, p.on(0, 400.0), vec2(-180.0, -7.0), 10);
        assert!(held.shelf[0] > 120.0, "{held:?}");
        assert_eq!(held.page, 0.0);
        assert_eq!(held.shelf[1], 0.0);
        assert_eq!(p.clicks, 0);
    }

    #[test]
    fn home_rail_edges_spring_back_only_when_enabled() {
        for elastic in [true, false] {
            let mut p = Page::new_home(20);
            p.ctx.global_style_mut(|s| s.spacing.scroll.kinetic.rubber_band = elastic);
            let held = p.drag(How::Finger, p.on(0, 80.0), vec2(120.0, 0.0), 10);
            if elastic {
                assert!((-90.0..-15.0).contains(&held.shelf[0]), "{held:?}");
            } else {
                assert!(held.shelf[0].abs() < 1.0, "{held:?}");
            }
            p.idle(90);
            assert!(p.seen().shelf[0].abs() < 1.0);
            assert!(p.seen().page.abs() < 1.0);
            assert_eq!(p.clicks, 0);
        }
    }

    #[test]
    fn home_rail_vertical_swipe_interrupts_horizontal_fling() {
        let mut p = Page::new_home(20);
        p.drag(How::Finger, p.on(0, 400.0), vec2(-180.0, 0.0), 10);
        p.idle(5);
        let from = p.on(0, 400.0);
        p.frame(vec![touch(TouchPhase::Start, from), Event::PointerMoved(from), Event::PointerButton {
            pos: from, button: PointerButton::Primary, pressed: true, modifiers: Modifiers::NONE,
        }]);
        let before = p.seen();
        let mut at = from;
        for _ in 0..10 {
            at.y -= 18.0;
            p.frame(vec![touch(TouchPhase::Move, at), Event::PointerMoved(at)]);
        }
        let after = p.seen();
        assert!((after.shelf[0] - before.shelf[0]).abs() < 1.0, "{before:?} {after:?}");
        assert!(after.page - before.page > 100.0);
        assert_eq!(p.clicks, 0);
    }

    #[test]
    fn short_home_rail_does_not_claim_the_vertical_drag() {
        let mut p = Page::new_home(1);
        let held = p.drag(How::Finger, p.on(0, 70.0), vec2(0.0, -160.0), 10);
        assert!(held.page > 100.0, "{held:?}");
        assert_eq!(held.shelf, [0.0, 0.0]);
        assert_eq!(p.clicks, 0);
    }

    #[test]
    fn home_rail_wobbly_tap_still_activates_one_card() {
        let mut p = Page::new_home(20);
        p.drag(How::Finger, p.on(0, 70.0), vec2(-3.0, 1.0), 2);
        p.idle(3);
        assert_eq!(p.clicks, 1);
        assert_eq!(p.seen().page, 0.0);
        assert_eq!(p.seen().shelf, [0.0, 0.0]);
    }

    #[test]
    fn swiping_up_on_the_cards_scrolls_the_page() {
        let mut p = Page::new(true);
        let seen = p.drag(How::Finger, p.on(0, 300.0), vec2(4.0, -150.0), 10);
        assert!(seen.page > 100.0, "the page didn't scroll: {seen:?}");
        assert_eq!(seen.shelf, [0.0, 0.0], "a shelf moved: {seen:?}");
    }

    #[test]
    fn swiping_sideways_on_the_cards_scrolls_the_shelf() {
        let mut p = Page::new(true);
        let seen = p.drag(How::Finger, p.on(0, 400.0), vec2(-150.0, 4.0), 10);
        assert!(seen.shelf[0] > 100.0, "the shelf didn't scroll: {seen:?}");
        assert_eq!(seen.page, 0.0, "the page moved: {seen:?}");
    }

    #[test]
    fn a_finger_lifted_after_swiping_up_leaves_the_shelf_and_the_page_coasts_on() {
        let mut p = Page::new(true);
        let held = p.drag(How::Finger, p.on(0, 400.0), vec2(-40.0, -200.0), 10);
        p.idle(60);
        let after = p.seen();
        assert_eq!(after.shelf, [0.0, 0.0], "a shelf moved: {after:?}");
        assert!(
            after.page > held.page + 50.0,
            "the page didn't coast on: {held:?} then {after:?}"
        );
    }

    #[test]
    fn a_finger_on_the_lower_shelf_after_the_shelves_moved_scrolls_only_it() {
        let mut p = Page::new(true);
        // The shelves move up the page, and a finger lands on the lower one where it is now.
        p.above = 0.0;
        p.idle(1);
        let seen = p.drag(How::Finger, p.on(1, 400.0), vec2(-150.0, 0.0), 10);
        assert_eq!(seen.shelf[0], 0.0, "the upper shelf moved: {seen:?}");
        assert!(
            seen.shelf[1] > 100.0,
            "the lower shelf didn't scroll: {seen:?}"
        );
    }

    #[test]
    fn the_mouse_drags_the_shelf_sideways_even_when_it_starts_down() {
        let mut p = Page::new(false);
        let seen = p.drag(LEFT, p.on(1, 400.0), vec2(-150.0, 20.0), 10);
        assert!(seen.shelf[1] > 100.0, "the shelf didn't scroll: {seen:?}");
        assert_eq!(
            (seen.shelf[0], seen.page),
            (0.0, 0.0),
            "something else moved: {seen:?}"
        );
    }

    #[test]
    fn a_wobbly_click_is_a_click_and_leaves_the_shelf() {
        let mut p = Page::new(false);
        p.drag(LEFT, p.on(0, 80.0), vec2(-4.0, 1.0), 2);
        p.idle(30);
        assert_eq!(p.clicks, 1);
        assert_eq!(p.seen().shelf, [0.0, 0.0]);
    }

    #[test]
    fn other_mouse_buttons_dont_drag_the_shelf() {
        let mut p = Page::new(false);
        for b in [PointerButton::Secondary, PointerButton::Middle] {
            p.drag(How::Mouse(b), p.on(0, 400.0), vec2(-200.0, 0.0), 10);
        }
        p.idle(30);
        assert_eq!(p.seen().shelf, [0.0, 0.0]);
    }

    #[test]
    fn swiping_back_while_it_coasts_turns_it_around() {
        let mut p = Page::new(true);
        let forward = p.drag(How::Finger, p.on(0, 400.0), vec2(-250.0, 0.0), 10);
        assert!(
            forward.shelf[0] > 100.0,
            "the shelf didn't scroll: {forward:?}"
        );
        let gone = p.seen().shelf[0];
        let back = p.drag(How::Finger, p.on(0, 100.0), vec2(250.0, 0.0), 10);
        assert!(
            back.shelf[0] < gone - 100.0,
            "the shelf didn't come back: from {gone} to {back:?}"
        );
    }

    #[test]
    fn a_click_that_moves_as_far_as_a_click_may_leaves_the_shelf() {
        let mut p = Page::new(false);
        let at = p.on(0, 300.0);
        // Moved just before the press, too: that's not part of it.
        p.frame(vec![Event::PointerMoved(at - vec2(50.0, 0.0))]);
        p.drag(LEFT, at, vec2(-6.0, 0.0), 1);
        p.idle(30);
        assert_eq!(p.clicks, 1);
        assert_eq!(p.seen().shelf, [0.0, 0.0]);
    }

    #[test]
    fn a_touchpad_swipe_back_during_a_coast_takes_over() {
        let flick = |swipe_back: bool| {
            let mut p = Page::new(false);
            p.drag(LEFT, p.on(0, 600.0), vec2(-200.0, 0.0), 4);
            if swipe_back {
                for _ in 0..5 {
                    p.frame(vec![Event::MouseWheel {
                        unit: egui::MouseWheelUnit::Point,
                        delta: vec2(26.0, 0.0),
                        phase: TouchPhase::Move,
                        modifiers: Modifiers::NONE,
                        source: egui::MouseWheelSource::Unknown,
                    }]);
                }
            }
            p.idle(90);
            p.seen().shelf[0]
        };
        let (alone, back) = (flick(false), flick(true));
        assert!(alone - back > 100.0, "the swipe back went {}", alone - back);
    }

    #[test]
    fn an_arrow_during_a_coast_goes_to_the_next_page() {
        let mut p = Page::new(false);
        p.drag(LEFT, p.on(0, 600.0), vec2(-200.0, 0.0), 4);
        p.idle(2);
        let from = p.seen().shelf[0];
        p.nudge = 1;
        p.idle(90);
        let to = p.seen().shelf[0];
        // Cards are 160 apart and four or five fit, so the next page is past `from`, within 800.
        assert!(
            to > from && to - from <= 800.0 && to % 160.0 == 0.0,
            "from {from} to {to}"
        );
    }

    #[test]
    fn arrows_go_only_where_the_shelf_has_more_to_show() {
        let mut p = Page::new(false);
        assert_eq!(p.arrows, (false, true), "at the start");
        p.nudge = 1;
        p.idle(90);
        assert_eq!(p.arrows, (true, true), "in the middle");
        for _ in 0..5 {
            p.nudge = 1;
            p.idle(90);
        }
        assert_eq!(p.arrows, (true, false), "at the end");
        // More can come in there.
        p.more = true;
        p.idle(1);
        assert_eq!(p.arrows, (true, true), "at the end, with more to come");
        // Fewer cards than fit, even left scrolled, and even with more to come.
        p.count = 3;
        p.idle(3);
        assert_eq!(p.arrows, (false, false), "all on show");
    }

    #[test]
    fn arrows_know_the_end_as_soon_as_a_click_sends_the_shelf_there() {
        let mut p = Page::new(false);
        p.count = 6;
        p.idle(3);
        assert_eq!(p.arrows, (false, true));
        p.nudge = 1;
        p.idle(2);
        assert_eq!(p.arrows, (true, false), "gliding to the end");
        p.idle(90);
        assert_eq!(p.arrows, (true, false), "there");
    }

    #[test]
    fn a_card_wider_than_the_page_dragged_aside_can_be_sent_back() {
        let mut p = Page::new(false);
        (p.count, p.card) = (1, 1000.0);
        p.idle(3);
        assert_eq!(p.arrows, (false, false));
        p.drag(LEFT, p.on(0, 600.0), vec2(-150.0, 0.0), 4);
        p.idle(90);
        assert_eq!(p.arrows, (true, false), "dragged aside");
        p.nudge = -1;
        p.idle(90);
        assert_eq!(p.arrows, (false, false), "sent back");
    }

    #[test]
    fn a_shelf_on_another_page_starts_at_its_beginning() {
        let mut p = Page::new(false);
        p.nudge = 1;
        p.idle(90);
        // Let go while it coasts, then open the next artist.
        p.drag(LEFT, p.on(0, 600.0), vec2(-300.0, 0.0), 3);
        let scrolled = p.seen().shelf[0];
        assert!(scrolled > 0.0);
        p.key = "shelf-a-next".into();
        p.idle(90);
        assert_eq!(
            (p.seen().shelf[0], p.arrows),
            (0.0, (false, true)),
            "the next page's shelf"
        );
        // It scrolls on its own, by arrow and by drag.
        p.nudge = 1;
        p.idle(90);
        assert_eq!(p.arrows, (true, true));
        p.drag(LEFT, p.on(0, 600.0), vec2(-200.0, 0.0), 4);
        p.idle(90);
        assert!(p.seen().shelf[0] > 0.0);
    }

    #[test]
    fn arrows_follow_a_drag() {
        let mut p = Page::new(false);
        p.drag(LEFT, p.on(0, 600.0), vec2(-200.0, 0.0), 4);
        p.idle(90);
        assert_eq!(p.arrows, (true, true));
        for _ in 0..3 {
            p.drag(LEFT, p.on(0, 100.0), vec2(600.0, 0.0), 4);
            p.idle(90);
        }
        assert_eq!(p.arrows, (false, true));
    }
}

#[cfg(test)]
mod wrap_tests {
    use super::wrap_rows;

    /// A letter a point: a word's width is its letter count.
    fn width(s: &str) -> f32 {
        s.chars().count() as f32
    }

    #[test]
    fn rows_break_between_whole_words() {
        // لأغنية has a two-letter ligature; a row's text is still whole words.
        let text = "يُطبَّق بدءاً من الأغنية التالية";
        let rows = wrap_rows(text, 14.0, 9, width);
        assert_eq!(rows, ["يُطبَّق بدءاً", "من الأغنية", "التالية"]);
        assert!(rows.iter().all(|r| width(r) <= 14.0));
        assert_eq!(rows.join(" "), text);
    }

    #[test]
    fn too_many_rows_end_in_an_ellipsis() {
        assert_eq!(
            wrap_rows("one two three four five", 9.0, 2, width),
            ["one two", "three…"]
        );
        assert_eq!(wrap_rows("a\nb\nc", 9.0, 2, width), ["a", "b…"]);
        assert_eq!(wrap_rows("a\nb", 9.0, 2, width), ["a", "b"]);
    }

    #[test]
    fn a_long_word_has_a_row_to_itself() {
        assert_eq!(
            wrap_rows("hi extraordinarily so", 5.0, 9, width),
            ["hi", "extraordinarily", "so"]
        );
    }
}

#[cfg(test)]
mod time_tests {
    #[test]
    fn running_times_keep_their_width() {
        let ctx = egui::Context::default();
        // Inter, the app's own font, whose figures are proportional unless asked otherwise.
        let mut fonts = egui::FontDefinitions::default();
        fonts.font_data.insert(
            "inter".into(),
            std::sync::Arc::new(egui::FontData::from_static(include_bytes!(
                "../../assets/fonts/Inter-Regular.ttf"
            ))),
        );
        fonts
            .families
            .insert(egui::FontFamily::Proportional, vec!["inter".into()]);
        ctx.set_fonts(fonts);
        // Nothing paints these frames: their texture uploads are let go on purpose.
        ctx.run_ui(egui::RawInput::default(), |_| {})
            .textures_delta
            .clear();
        let mut out = ctx.run_ui(egui::RawInput::default(), |ui| {
            let font = egui::FontId::proportional(13.0);
            let width = |s: &str| {
                super::time_galley(ui, s, font.clone(), egui::Color32::WHITE).rows[0]
                    .row
                    .size
                    .x
            };
            // Inter's 1 is narrower than its 0, so these differ as plain text.
            let plain = |s: &str| {
                ui.painter()
                    .layout_no_wrap(s.to_owned(), font.clone(), egui::Color32::WHITE)
                    .size()
                    .x
            };
            assert!((plain("1:11") - plain("0:00")).abs() > 0.5);
            for s in ["1:11", "0:00", "2:47", "9:58", "4:44 / 3:21"] {
                let base = if s.len() > 4 {
                    width("0:00 / 0:00")
                } else {
                    width("0:00")
                };
                assert!(
                    (width(s) - base).abs() < 0.01,
                    "{s}: {} vs {base}",
                    width(s)
                );
            }
        });
        out.textures_delta.clear();
    }

    #[test]
    fn elided_detects_single_and_multiline_truncation() {
        let ctx = egui::Context::default();
        ctx.run_ui(egui::RawInput::default(), |_| {})
            .textures_delta
            .clear();
        let mut out = ctx.run_ui(egui::RawInput::default(), |ui| {
            let font = egui::FontId::proportional(13.0);
            let long = "A long setting description that cannot fit in a narrow column without being cut off";
            let cut = super::galley(ui, long, font.clone(), egui::Color32::WHITE, 80.0);
            assert!(super::is_elided(&cut, long));
            let fit = super::galley(ui, "Short", font.clone(), egui::Color32::WHITE, 200.0);
            assert!(!super::is_elided(&fit, "Short"));
            let literal = super::galley(ui, "Wait…", font.clone(), egui::Color32::WHITE, 200.0);
            assert!(!super::is_elided(&literal, "Wait…"));
            let wrap_cut = super::galley_wrapped(ui, long, font.clone(), egui::Color32::WHITE, 80.0, 2);
            assert!(super::is_elided(&wrap_cut, long));
            let wrap_fit = super::galley_wrapped(ui, "Short text", font, egui::Color32::WHITE, 200.0, 2);
            assert!(!super::is_elided(&wrap_fit, "Short text"));
        });
        out.textures_delta.clear();
    }

    /// Up next in Arabic, too long for its room beside the window buttons, keeps its start.
    #[test]
    fn right_to_left_text_is_cut_at_its_end() {
        let ctx = egui::Context::default();
        ctx.run_ui(egui::RawInput::default(), |_| {})
            .textures_delta
            .clear();
        let mut out = ctx.run_ui(egui::RawInput::default(), |ui| {
            let font = egui::FontId::proportional(20.0);
            let text = "التالي في الانتظار";
            let full = ui.fonts_mut(|f| {
                f.layout_job(crate::bidi::job(text, font.clone(), egui::Color32::WHITE))
                    .size()
                    .x
            });
            let cut = super::rtl_fit(ui, text, &font, full / 2.0);
            assert!(cut.starts_with("التالي") && cut.ends_with('…'), "{cut}");
        });
        out.textures_delta.clear();
    }
}

#[cfg(test)]
mod pointer_on_tests {
    use egui::{Area, CentralPanel, Event, Order, Pos2, RawInput, Rect, Sense, pos2, vec2};

    /// A card on the page, and a thin target on a layer above along its bottom edge, as the
    /// progress line's over the page, at the bottom of the window: (egui's contains_pointer,
    /// `pointer_on`) for the card, and the target's layer's rect.
    fn card_with_pointer_at(y: f32) -> (bool, bool, Rect) {
        let ctx = egui::Context::default();
        let card = Rect::from_min_max(pos2(0.0, 400.0), pos2(200.0, 540.0));
        let strip = Rect::from_min_max(pos2(0.0, 534.0), pos2(800.0, 540.0));
        let (mut seen, mut layer) = ((false, false), Rect::NOTHING);
        for i in 0..5 {
            // Moving a little every frame: egui forgets a pointer that sends nothing.
            let events = if i == 0 {
                vec![]
            } else {
                vec![Event::PointerMoved(pos2(100.0 + i as f32 * 0.1, y))]
            };
            let raw = RawInput {
                screen_rect: Some(Rect::from_min_size(Pos2::ZERO, vec2(800.0, 560.0))),
                time: Some(f64::from(i) / 10.0),
                predicted_dt: 1.0 / 60.0,
                events,
                ..Default::default()
            };
            let mut out = ctx.run_ui(raw, |ui| {
                CentralPanel::default().show(ui, |ui| {
                    let resp = ui.interact(card, egui::Id::unique("card"), Sense::click());
                    seen = (resp.contains_pointer(), super::pointer_on(&resp));
                });
                layer = Area::new(egui::Id::unique("strip"))
                    .order(Order::Middle)
                    .constrain(false)
                    .fixed_pos(strip.min)
                    .show(ui.ctx(), |ui| {
                        ui.allocate_rect(strip, Sense::click_and_drag())
                    })
                    .response
                    .rect;
            });
            out.textures_delta.clear();
        }
        (seen.0, seen.1, layer)
    }

    #[test]
    fn a_card_under_a_thin_target_on_top_isnt_pointed_at() {
        // egui alone counts the card as pointed at through the strip.
        assert_eq!(
            card_with_pointer_at(537.0),
            (
                true,
                false,
                Rect::from_min_max(pos2(0.0, 534.0), pos2(800.0, 540.0))
            )
        );
    }

    #[test]
    fn a_card_with_nothing_on_top_is_pointed_at() {
        // Just above the strip too: its area covers only the strip, not as far up as egui
        // would have moved it to keep it on screen.
        for y in [470.0, 531.0] {
            assert!(card_with_pointer_at(y).1, "at {y}");
        }
    }
}

#[cfg(test)]
mod go_to_album_tests {
    use super::go_to_album;
    use crate::model::{Link, Track};

    #[test]
    fn a_song_naming_its_album_goes_to_it() {
        let t = Track {
            id: "aBhrEv5Z7uc".into(),
            album: Some(Link {
                name: "Odyssey".into(),
                id: Some("MPREb_83fMW9gQPxu".into()),
            }),
            ..Default::default()
        };
        assert_eq!(go_to_album(&t, None).as_deref(), Some("MPREb_83fMW9gQPxu"));
    }

    #[test]
    fn a_song_card_goes_to_the_album_its_menu_names() {
        let t = Track {
            id: "ccOWvt_7Xig".into(),
            ..Default::default()
        };
        assert_eq!(
            go_to_album(&t, Some("MPREb_ZVsoTQ0vbS4")).as_deref(),
            Some("MPREb_ZVsoTQ0vbS4")
        );
    }

    #[test]
    fn without_an_album_there_is_no_go_to_album() {
        let t = Track {
            id: "F9apex1lPEw".into(),
            video: true,
            ..Default::default()
        };
        assert_eq!(go_to_album(&t, None), None);
    }
}

#[cfg(test)]
mod menu_width_tests {
    use egui::{CentralPanel, Pos2, RawInput, Rect, vec2};

    /// A 190-wide menu with a row for each of `labels`, opened from a button in the
    /// window's top right corner. For each frame: whether the menu showed (egui's first
    /// is an invisible sizing pass), how wide its rows were, and where it was.
    fn open_menu(labels: &[&str]) -> Vec<(bool, f32, Rect)> {
        let ctx = egui::Context::default();
        let mut frames = Vec::new();
        for i in 0..4 {
            let raw = RawInput {
                screen_rect: Some(Rect::from_min_size(Pos2::ZERO, vec2(800.0, 600.0))),
                ..Default::default()
            };
            let (mut seen, mut popup) = ((false, 0.0), egui::Id::NULL);
            ctx.run_ui(raw, |ui| {
                CentralPanel::default().show(ui, |ui| {
                    ui.with_layout(egui::Layout::right_to_left(egui::Align::Min), |ui| {
                        let button = ui.button("⋮");
                        popup = egui::Popup::default_response_id(&button);
                        if i == 0 {
                            egui::Popup::open_id(ui.ctx(), popup);
                        }
                        super::menu_popup(&button).show(|ui| {
                            super::menu_body(ui, 190.0);
                            for label in labels {
                                super::menu_action(ui, None, label);
                            }
                            seen = (!ui.is_sizing_pass(), ui.min_rect().width());
                        });
                    });
                });
            })
            .textures_delta
            .clear();
            frames.push((seen.0, seen.1, ctx.memory(|m| m.area_rect(popup)).unwrap()));
        }
        frames
    }

    #[test]
    fn a_menu_grows_to_its_longest_row_from_the_first_frame_it_shows() {
        let long = "Keep this playlist downloaded on this computer";
        let frames = open_menu(&["Play next", long]);
        let ctx = egui::Context::default();
        ctx.run_ui(RawInput::default(), |_| {})
            .textures_delta
            .clear();
        let text = ctx
            .fonts_mut(|f| {
                f.layout_no_wrap(
                    long.into(),
                    crate::theme::regular(14.0),
                    egui::Color32::WHITE,
                )
            })
            .size()
            .x;
        assert!(!frames[0].0, "egui sizes a menu first, unseen");
        // Sized in that pass, so it's placed for its full width when it first shows.
        assert_eq!(frames[0].2.size(), frames[1].2.size());
        for &(shown, rows, rect) in &frames[1..] {
            assert!(shown);
            assert!(rows >= text + 56.0, "rows {rows} wide for text {text} wide");
            assert_eq!(rect, frames[1].2, "it never moves");
            assert!(rect.right() <= 800.0, "it stays in the window: {rect:?}");
        }
    }

    #[test]
    fn a_menu_whose_rows_fit_keeps_its_width() {
        for (_, rows, _) in open_menu(&["Play next", "Add to queue"]) {
            assert_eq!(rows, 190.0);
        }
    }
}

#[cfg(test)]
mod credit_tests {
    use super::*;

    fn link(name: &str, id: Option<&str>) -> Link {
        Link {
            name: name.into(),
            id: id.map(Into::into),
        }
    }

    /// The row as shown, and where each credit's name sits in it.
    fn spans(text: &str, links: &[Link]) -> (String, Vec<Option<std::ops::Range<usize>>>) {
        (
            crate::bidi::visual(text).into_owned(),
            credit_spans(text, text.len(), crate::bidi::rtl_base(text), links),
        )
    }

    #[test]
    fn a_credit_cut_short_gets_no_span() {
        // Cut to "דנה, Bob…": that Bob is the start of Bobby, not the Bob credit.
        let text = "דנה, Bobby & Bob";
        let kept = "דנה, Bob".len();
        let shown = crate::bidi::visual("דנה, Bob…").into_owned();
        let s = credit_spans(
            text,
            kept,
            true,
            &[
                link("דנה", None),
                link("Bobby", None),
                link("Bob", Some("UC1")),
            ],
        );
        let dana = s[0].clone().expect("the name that shows keeps its span");
        assert_eq!(&shown[dana], "דנה");
        assert_eq!(s[1], None, "Bobby is cut short");
        assert_eq!(s[2], None, "Bob isn't shown at all");
    }

    #[test]
    fn namesakes_in_right_to_left_credits_each_get_their_own_place() {
        // Linked first, then an unlinked namesake: shown right to left, the linked one is
        // on the right.
        let text = "דנה ודנה";
        let links = [link("דנה", Some("UC1")), link("דנה", None)];
        let (shown, s) = spans(text, &links);
        assert_eq!(shown, "ודנה דנה");
        let right = shown.rfind("דנה").unwrap();
        assert_eq!(
            s[0],
            Some(right..right + "דנה".len()),
            "linked credit must be the right-hand one"
        );
        let unlinked = s[1].clone().unwrap();
        assert_eq!(&shown[unlinked.clone()], "דנה");
        assert!(
            unlinked.end <= right,
            "unlinked credit must not overlap the linked one: {unlinked:?}"
        );

        // The other way round, the linked one is the left-hand namesake.
        let links = [link("דנה", None), link("דנה", Some("UC1"))];
        let (_, s) = spans(text, &links);
        assert_eq!(s[0], Some(right..right + "דנה".len()));
        assert!(s[1].clone().unwrap().end <= right);
    }

    #[test]
    fn identical_right_to_left_names_never_share_a_span() {
        let text = "נועה, נועה";
        for links in [
            [link("נועה", Some("UC1")), link("נועה", None)],
            [link("נועה", None), link("נועה", Some("UC1"))],
        ] {
            let (shown, s) = spans(text, &links);
            let (a, b) = (s[0].clone().unwrap(), s[1].clone().unwrap());
            assert_eq!((&shown[a.clone()], &shown[b.clone()]), ("נועה", "נועה"));
            assert!(
                a.start >= b.end,
                "first credit reads first, on the right: {a:?} {b:?}"
            );
        }
    }

    #[test]
    fn latin_namesakes_in_a_right_to_left_row_keep_their_order() {
        // The Latin names stay left to right among themselves: the first Bob is on the left.
        let text = "דנה, Bob & Bob";
        let (shown, s) = spans(
            text,
            &[
                link("דנה", None),
                link("Bob", Some("UC1")),
                link("Bob", None),
            ],
        );
        assert_eq!(shown, "Bob & Bob ,דנה");
        assert_eq!(s, vec![Some(11..17), Some(0..3), Some(6..9)]);
        let (_, s) = spans(
            text,
            &[
                link("דנה", None),
                link("Bob", None),
                link("Bob", Some("UC1")),
            ],
        );
        assert_eq!(s, vec![Some(11..17), Some(0..3), Some(6..9)]);

        // Started in Latin, the row reads left to right: the first Bob on the left.
        let text = "Bob, דנה, Bob";
        let (shown, s) = spans(
            text,
            &[
                link("Bob", Some("UC1")),
                link("דנה", None),
                link("Bob", None),
            ],
        );
        assert_eq!(shown, text);
        assert_eq!(s, vec![Some(0..3), Some(5..11), Some(13..16)]);
    }

    #[test]
    fn left_to_right_credits_come_in_order() {
        let (_, s) = spans(
            "Bobby & Bob",
            &[link("Bobby", None), link("Bob", Some("UC1"))],
        );
        assert_eq!(s, vec![Some(0..5), Some(8..11)]);
        let (_, s) = spans("Bob & Bob", &[link("Bob", Some("UC1")), link("Bob", None)]);
        assert_eq!(s, vec![Some(0..3), Some(6..9)]);
    }
}

#[cfg(test)]
mod wiki_credit_tests {
    use super::split_credit;

    #[test]
    fn wikipedia_credit_comes_off_the_end_in_pieces() {
        let d = "A singer.\nBorn in 1977.\n\nFrom Wikipedia (https://en.wikipedia.org/wiki/Shakira) under Creative Commons Attribution CC-BY-SA 3.0 (http://creativecommons.org/licenses/by-sa/3.0/legalcode)\n";
        let (body, parts) = split_credit(d);
        assert_eq!(body, "A singer.\nBorn in 1977.");
        assert_eq!(
            parts,
            vec![
                (
                    "From Wikipedia",
                    Some("https://en.wikipedia.org/wiki/Shakira")
                ),
                (
                    "under Creative Commons Attribution CC-BY-SA 3.0",
                    Some("http://creativecommons.org/licenses/by-sa/3.0/legalcode")
                ),
            ]
        );
    }

    #[test]
    fn an_address_with_brackets_stays_whole() {
        let (body, parts) = split_credit(
            "Bio\n\nFrom Wikipedia (https://en.wikipedia.org/wiki/Prince_(musician)) under CC (http://c.org/x).",
        );
        assert_eq!(body, "Bio");
        assert_eq!(
            parts[0],
            (
                "From Wikipedia",
                Some("https://en.wikipedia.org/wiki/Prince_(musician)")
            )
        );
        assert_eq!(parts[2], (".", None));
    }

    #[test]
    fn text_without_a_credit_is_left_alone() {
        assert_eq!(
            split_credit("Shaggy aka Mr. Boombastic O.D."),
            ("Shaggy aka Mr. Boombastic O.D.", Vec::new())
        );
        // A link to Wikipedia in someone's own words isn't the credit line.
        let own = "Read more at wikipedia.org/wiki/Me";
        assert_eq!(split_credit(own), (own, Vec::new()));
        // Nor is a line cut off before its address closed.
        let cut = "Bio\nFrom Wikipedia (https://en.wikipedia.org/wiki/Sh";
        assert_eq!(split_credit(cut), (cut, Vec::new()));
    }
}

#[cfg(test)]
mod hidden_song_tests {
    use std::collections::HashSet;
    use std::sync::Arc;

    use super::song_hidden;

    /// Every song menu (cards, lists, now playing) reads the same hidden songs: a hidden song's
    /// menu offers Unhide, not Hide again (which would have unhidden it).
    #[test]
    fn song_menus_know_which_songs_are_hidden() {
        let ctx = egui::Context::default();
        assert!(!song_hidden(&ctx, "a"));
        ctx.data_mut(|d| {
            d.insert_temp(
                egui::Id::unique("hidden-tracks"),
                Arc::new(HashSet::from(["a".to_owned()])),
            )
        });
        assert!(song_hidden(&ctx, "a"));
        assert!(!song_hidden(&ctx, "b"));
    }
}
