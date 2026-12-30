//! iOS leading-edge pop. A reserved edge contact is replayed to egui for an
//! ordinary tap/vertical scroll, but a deliberate horizontal swipe owns its
//! whole sequence so no released touch can hit the destination view.
use super::{App, Page, State, Tab, back, device_library, navigation_id, playlists};
use egui::{Context, Event, Id, Pos2, RawInput, Rect, TouchDeviceId, TouchId, TouchPhase};
use std::time::Duration;

const EDGE: f32 = 24.0;
const AXIS_LOCK: f32 = 10.0;
const TAP_HOLD: f64 = 0.18;
type Contact = (TouchDeviceId, TouchId);

#[derive(Clone, PartialEq)]
enum Child {
    Settings(Option<super::pages::SettingsTab>, bool),
    Tools,
    Device(Id),
    YouTube(Id),
    SearchAll(crate::backend::SearchSection),
    History(usize, Page),
}

#[derive(Clone, PartialEq)]
struct Route {
    scope: Id,
    tab: Tab,
    page: Page,
    child: Child,
}

fn child_route(app: &App, ctx: &Context) -> Option<Route> {
    // System/overlay gestures, keyboard editing, and the expanded player have
    // their own interaction rules. Never turn them into browse navigation.
    if app.fullscreen || app.np_open || super::super::nowplaying::open_progress(app, ctx) > 0.001
        || app.queue_open || app.resume_on_open_pending || app.dialog.is_some()
        || app.notes_dialog.is_some() || !app.download_confirmations.is_empty()
        || app.backup_prompt == super::super::BackupPrompt::Open
        || app.palette.is_open() || device_library::editor_open(app) || playlists::editor_open()
        || egui::Popup::is_any_open(ctx) || ctx.memory(|m| m.top_modal_layer()).is_some()
        || super::keyboard_top(ctx).is_some() || app.search_focused
        || super::tab_slide_active(ctx)
    {
        return None;
    }

    let scope = navigation_id(app);
    let state = ctx.data(|d| d.get_temp::<State>(scope))?;
    let child = if app.settings_open {
        if ctx.data(|d| d.get_temp::<super::SettingsMotion>(scope.with("settings-route-motion")))
            .is_some_and(|m| m.t < 0.999 || m.route == super::SettingsRoute::Browse)
        {
            return None;
        }
        Child::Settings(app.settings_page.then_some(app.settings_tab), !app.settings_query.is_empty())
    } else if state.tools {
        Child::Tools
    } else if device_library::detail_open(app) {
        Child::Device(device_library::scroll_key(app))
    } else if !device_library::device_context(app) && playlists::detail_open(app) {
        Child::YouTube(device_library::scroll_key(app))
    } else if let Some(section) = app.search_all_shown() {
        Child::SearchAll(section)
    } else {
        // No fallback to another bottom-nav tab: root pages are not poppable.
        if matches!(app.page, Page::Home | Page::Explore | Page::Library(_) | Page::Settings)
            || matches!(&app.page, Page::Search(q) if q.is_empty() || state.search_landing)
        {
            return None;
        }
        Child::History(app.back.len(), app.back.last()?.clone())
    };
    Some(Route { scope, tab: state.tab, page: app.page.clone(), child })
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Axis { Pending, Right, Cancelled }

#[derive(Clone)]
struct Gesture {
    start: Pos2,
    began: f64,
    width: f32,
    axis: Axis,
}

impl Gesture {
    fn new(start: Pos2, began: f64, width: f32) -> Self {
        Self { start, began, width, axis: Axis::Pending }
    }

    fn update(&mut self, at: Pos2) {
        let d = at - self.start;
        if self.axis == Axis::Pending && d.x.abs().max(d.y.abs()) >= AXIS_LOCK {
            self.axis = if d.x >= AXIS_LOCK && d.x >= 1.5 * d.y.abs() {
                Axis::Right
            } else {
                Axis::Cancelled
            };
        } else if self.axis == Axis::Right && (d.x < -4.0 || d.y.abs() > (d.x * 0.7).max(26.0)) {
            self.axis = Axis::Cancelled;
        }
    }

    fn finish(&mut self, at: Pos2, now: f64) -> bool {
        self.update(at);
        let d = at - self.start;
        let distance = (self.width * 0.28).clamp(76.0, 120.0);
        let seconds = (now - self.began).max(0.016);
        let flick = d.x >= 48.0 && f64::from(d.x) / seconds >= 500.0;
        self.axis == Axis::Right && d.x >= 1.5 * d.y.abs() && (d.x >= distance || flick)
    }
}

fn edge_start(at: Pos2, safe: Rect, browse_dock: f32) -> bool {
    safe.is_positive() && at.x >= safe.left() && at.x <= safe.left() + EDGE
        && at.y >= safe.top() && at.y < safe.bottom() - browse_dock.max(0.0)
}

#[derive(Clone)]
struct Stream {
    contact: Contact,
    route: Route,
    viewport: Rect,
    gesture: Gesture,
    claimed: bool,
    pending: Vec<Event>,
}

#[derive(Clone, Default)]
struct Input {
    contacts: Vec<Contact>,
    stream: Option<Stream>,
    // After a claimed gesture is cancelled, swallow its remaining contacts
    // rather than synthesize a drag/press into the newly visible page.
    suppressed: bool,
}

#[derive(Clone, Copy)]
enum Flow { Pass, Hold, Drop }

fn input_id() -> Id { Id::unique("ios-edge-pop-input") }

impl App {
    pub(crate) fn route_ios_edge_back(&mut self, ctx: &Context, raw: &mut RawInput) {
        let mut input = ctx.data(|d| d.get_temp::<Input>(input_id())).unwrap_or_default();
        if !raw.focused {
            ctx.data_mut(|d| d.remove::<Input>(input_id()));
            return;
        }
        let has_touch = raw.events.iter().any(|e| matches!(e, Event::Touch { .. }));
        if !has_touch && input.stream.is_none() && input.contacts.is_empty() { return; }
        let safe = raw.screen_rect.unwrap_or_else(|| ctx.viewport_rect())
            - raw.safe_area_insets.unwrap_or_else(|| ctx.input(|i| i.safe_area_insets()));
        let now = raw.time.unwrap_or_else(|| ctx.input(|i| i.time) + f64::from(raw.predicted_dt));
        let route = child_route(self, ctx);
        let reserve = if self.settings_open { 0.0 } else { super::dock_height(self) + 8.0 };
        if input.stream.as_ref().is_some_and(|s| route.as_ref() != Some(&s.route) || safe != s.viewport) {
            input.stream = None;
            input.suppressed = !input.contacts.is_empty();
        }
        let mut out = Vec::with_capacity(raw.events.len() + 4);
        // If a finger waits at the edge, give the press back to ordinary egui
        // widgets instead of monopolizing a long press. No idle polling.
        if input.stream.as_ref().is_some_and(|s| !s.claimed && now - s.gesture.began >= TAP_HOLD)
            && !has_touch
            && let Some(mut s) = input.stream.take()
        {
            out.append(&mut s.pending);
        }
        let mut flow = if input.suppressed || input.stream.as_ref().is_some_and(|s| s.claimed) {
            Flow::Drop
        } else if input.stream.is_some() { Flow::Hold } else { Flow::Pass };
        let mut pop = None;
        for event in std::mem::take(&mut raw.events) {
            if let Event::Touch {device_id,id,phase,pos,..} = &event {
                let contact = (*device_id,*id);
                let phase = *phase;
                let at = *pos;
                flow = Flow::Pass;
                match phase {
                    TouchPhase::Start => {
                        let alone = input.contacts.is_empty();
                        if !input.contacts.contains(&contact) { input.contacts.push(contact); }
                        if input.suppressed || pop.is_some() {
                            input.suppressed = true;
                            flow = Flow::Drop;
                        } else if let Some(mut stream) = input.stream.take() {
                            // Another contact cancels the pop. Pending touches
                            // still get replayed to normal multi-touch handling.
                            if stream.claimed {
                                input.suppressed = true;
                                flow = Flow::Drop;
                            } else {
                                out.append(&mut stream.pending);
                            }
                        } else if alone && edge_start(at,safe,reserve)
                            && let Some(route) = route.clone()
                        {
                            input.stream = Some(Stream { contact,route,viewport:safe,
                                gesture:Gesture::new(at,now,safe.width()),claimed:false,pending:Vec::new() });
                            flow = Flow::Hold;
                        }
                    }
                    TouchPhase::Move => {
                        if input.suppressed {
                            flow = Flow::Drop;
                        } else if input.stream.as_ref().is_some_and(|s| s.contact == contact)
                            && let Some(mut stream) = input.stream.take()
                        {
                            stream.gesture.update(at);
                            match stream.gesture.axis {
                                Axis::Right => {
                                    stream.claimed = true;
                                    stream.pending.clear();
                                    input.stream = Some(stream);
                                    flow = Flow::Drop;
                                }
                                Axis::Pending => {
                                    input.stream = Some(stream);
                                    flow = Flow::Hold;
                                }
                                Axis::Cancelled if stream.claimed => {
                                    input.suppressed = true;
                                    flow = Flow::Drop;
                                }
                                Axis::Cancelled => out.append(&mut stream.pending),
                            }
                        }
                    }
                    TouchPhase::End | TouchPhase::Cancel => {
                        input.contacts.retain(|c| *c != contact);
                        if input.suppressed {
                            flow = Flow::Drop;
                        } else if input.stream.as_ref().is_some_and(|s| s.contact == contact)
                            && let Some(mut stream) = input.stream.take()
                        {
                            if phase == TouchPhase::Cancel {
                                // Nothing was delivered yet: no synthetic release
                                // or cancelled click is needed.
                                flow = Flow::Drop;
                            } else {
                                let finished = stream.gesture.finish(at,now);
                                if stream.claimed || stream.gesture.axis == Axis::Right {
                                    flow = Flow::Drop;
                                    if finished && input.contacts.is_empty() && pop.is_none() {
                                        pop = Some(stream.route);
                                    }
                                } else {
                                    out.append(&mut stream.pending);
                                }
                            }
                        }
                        if input.contacts.is_empty() { input.suppressed = false; }
                    }
                }
                match flow {
                    Flow::Pass => out.push(event),
                    Flow::Hold => if let Some(s) = &mut input.stream { s.pending.push(event); },
                    Flow::Drop => {}
                }
            } else if matches!(event, Event::PointerMoved(_) | Event::PointerGone
                | Event::PointerButton { button: egui::PointerButton::Primary, .. })
            {
                // egui-winit emits these immediately after the matching Touch.
                // Suppress only the edge sequence, including its final release.
                match flow {
                    Flow::Pass => out.push(event),
                    Flow::Hold => if let Some(s) = &mut input.stream { s.pending.push(event); },
                    Flow::Drop => {}
                }
            } else {
                out.push(event);
            }
            if input.stream.as_ref().is_some_and(|s| !s.claimed && s.pending.len() >= 64)
                && let Some(mut s) = input.stream.take()
            {
                out.append(&mut s.pending);
                flow = Flow::Pass;
            }
        }
        raw.events = out;
        if input.stream.as_ref().is_some_and(|s| !s.claimed) {
            ctx.request_repaint_after(Duration::from_millis(90));
        }
        ctx.data_mut(|d| d.insert_temp(input_id(), input));
        if let Some(expected) = pop && child_route(self, ctx).as_ref() == Some(&expected) {
            let mut state = ctx.data(|d| d.get_temp::<State>(expected.scope)).unwrap_or_default();
            back(self, ctx, &mut state);
            ctx.data_mut(|d| d.insert_temp(expected.scope, state));
            ctx.request_repaint();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use egui::pos2;

    #[test]
    fn only_safe_leading_edge_above_dock_qualifies() {
        let safe=Rect::from_min_max(pos2(10.0,60.0),pos2(430.0,900.0));
        assert!(edge_start(pos2(18.0,100.0),safe,148.0));
        assert!(!edge_start(pos2(35.0,100.0),safe,148.0));
        assert!(!edge_start(pos2(5.0,100.0),safe,148.0));
        assert!(!edge_start(pos2(20.0,820.0),safe,148.0));
        assert!(edge_start(pos2(20.0,820.0),safe,0.0));
    }

    #[test]
    fn rightward_flick_or_deliberate_distance_commits() {
        let mut fast=Gesture::new(pos2(12.0,150.0),0.0,430.0);
        fast.update(pos2(24.0,152.0));
        assert!(fast.finish(pos2(74.0,155.0),0.1));
        let mut slow=Gesture::new(pos2(12.0,150.0),0.0,430.0);
        slow.update(pos2(26.0,154.0));
        assert!(slow.finish(pos2(142.0,165.0),1.0));
        let mut short=Gesture::new(pos2(12.0,150.0),0.0,430.0);
        assert!(!short.finish(pos2(42.0,150.0),0.1));
    }

    #[test]
    fn vertical_left_and_diagonal_cancel_without_retry() {
        let mut vertical=Gesture::new(pos2(12.0,150.0),0.0,430.0);
        vertical.update(pos2(16.0,170.0));
        assert!(!vertical.finish(pos2(160.0,174.0),0.2));
        let mut left=Gesture::new(pos2(20.0,150.0),0.0,430.0);
        assert!(!left.finish(pos2(0.0,150.0),0.1));
        let mut diagonal=Gesture::new(pos2(12.0,150.0),0.0,430.0);
        diagonal.update(pos2(26.0,151.0));
        diagonal.update(pos2(38.0,190.0));
        assert!(!diagonal.finish(pos2(170.0,210.0),0.3));
    }
}
