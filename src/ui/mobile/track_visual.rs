//! Paint-only song identity transitions. Never cache or interpolate playback time.
use std::sync::Arc;
use egui::{Align, Color32, FontId, Rect, Ui, pos2};

#[derive(Clone)]
struct Labels { title: String, artist: String }

#[derive(Clone)]
struct State {
    song: String,
    current: Option<Arc<Labels>>,
    previous: Option<Arc<Labels>>,
    since: f64,
    frame: u64,
    seen_at: f64,
}
impl State {
    fn advance(&mut self, song: &str, labels: Option<(&str, &str)>, frame: u64,
        now: f64, duration: f64, snap: bool) -> f32 {
        let continuous = frame.saturating_sub(self.frame) <= 1 && now - self.seen_at <= 0.8;
        if self.song != song {
            self.previous = if continuous && !snap && !self.song.is_empty() && !song.is_empty() {
                self.current.clone()
            } else { None };
            self.since = if continuous && !snap && !self.song.is_empty() && !song.is_empty() {
                now
            } else { f64::NEG_INFINITY };
            self.song = song.to_owned();
            self.current = None;
        }
        if !continuous || snap {
            self.previous = None;
            self.since = f64::NEG_INFINITY;
        }
        if let Some((title, artist)) = labels {
            if self.current.as_ref().is_none_or(|l| l.title != title || l.artist != artist) {
                self.current = Some(Arc::new(Labels { title: title.to_owned(), artist: artist.to_owned() }));
            }
        }
        self.frame = frame;
        self.seen_at = now;
        let t = ((now - self.since) / duration.max(0.001)).clamp(0.0, 1.0) as f32;
        let mix = t * t * (3.0 - 2.0 * t);
        if mix >= 1.0 { self.previous = None; }
        mix
    }
}

pub(in crate::ui) struct Blend {
    mix: f32,
    previous: Option<Arc<Labels>>,
}
impl Blend {
    pub(in crate::ui) fn rail_alpha(&self) -> f32 { 0.60 + self.mix * 0.40 }
    /// Draw only changed outgoing text, without an old touch/accessibility target.
    /// The new text is at least 68% visible from the first frame.
    pub(in crate::ui) fn label(
        &self, ui: &Ui, title: bool, new: &str, slot: Rect,
        align: Align, font: FontId, color: Color32,
    ) -> Color32 {
        let Some(old) = self.previous.as_ref().map(|p| if title { &p.title } else { &p.artist })
            .filter(|old| old.as_str() != new) else { return color; };
        let outgoing = 0.32 * (1.0 - self.mix);
        if outgoing > 0.001 && slot.width() > 0.0 {
            let old_color = crate::theme::with_alpha(color, outgoing);
            let galley = super::super::widgets::galley(ui, old, font, old_color, slot.width());
            let x = align.align_size_within_range(galley.size().x, slot.x_range()).min;
            let clip = Rect::from_min_size(slot.min, egui::vec2(slot.width(), galley.size().y + 2.0));
            ui.painter().with_clip_rect(clip.intersect(ui.clip_rect()))
                .galley(pos2(x, slot.top()), galley, old_color);
        }
        crate::theme::with_alpha(color, 1.0 - outgoing)
    }
}

pub(in crate::ui) fn blend(
    ui: &Ui, salt: &'static str, song: &str, labels: Option<(&str, &str)>,
    snap: bool,
) -> Blend {
    let frame = ui.ctx().cumulative_frame_nr();
    let now = ui.input(|i| i.time);
    let id = ui.scope_id().with(("mobile-song-visual", salt));
    let snap = snap || crate::theme::anim_off()
        || !ui.input(|i| i.focused && i.viewport().occluded != Some(true));
    let (mix, previous) = ui.ctx().data_mut(|d| {
        let state = d.get_temp_mut_or_insert_with(id, || State {
            song: song.to_owned(), current: None, previous: None,
            since: f64::NEG_INFINITY, frame, seen_at: now,
        });
        let mix = state.advance(song, labels, frame, now, crate::theme::secs(0.42), snap);
        (mix, state.previous.clone())
    });
    if mix < 1.0 { super::super::pace::mobile_transition_frame(ui.ctx()); }
    Blend { mix, previous }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn identity_not_clock_drives_transition_and_old_label_expires() {
        let mut s = State { song:"a".into(), current:None, previous:None, since:f64::NEG_INFINITY, frame:1, seen_at:0.0 };
        assert_eq!(s.advance("a", Some(("A","Artist")), 1, 0.0, 0.42, false),1.0);
        assert_eq!(s.advance("a", Some(("A","Artist")), 2, 0.1, 0.42,false),1.0);
        assert_eq!(s.advance("b",Some(("B","Artist")),3,0.2,0.42,false),0.0);
        assert_eq!(s.previous.as_ref().unwrap().title,"A");
        let half=s.advance("b",Some(("B","Artist")),4,0.41,0.42,false);
        assert!((half-0.5).abs()<0.001);
        assert_eq!(s.advance("b",None,5,0.7,0.42,false),1.0);
        assert!(s.previous.is_none());
        // A hidden surface, or Reduce Motion, never revives old metadata.
        assert_eq!(s.advance("c",None,8,0.8,0.42,false),1.0);
        assert_eq!(s.advance("d",None,9,0.9,0.42,true),1.0);
        assert_eq!(s.advance("e",None,10,2.0,0.42,false),1.0);
    }

    #[test]
    fn rapid_next_keeps_only_immediately_previous_metadata() {
        let mut s=State { song:"a".into(), current:None,previous:None,since:f64::NEG_INFINITY,frame:1,seen_at:0.0 };
        s.advance("a",Some(("A","Artist A")),1,0.0,0.42,false);
        s.advance("b",Some(("B","Artist B")),2,0.1,0.42,false);
        assert_eq!(s.previous.as_ref().unwrap().title,"A");
        s.advance("c",Some(("C","Artist C")),3,0.15,0.42,false);
        assert_eq!(s.previous.as_ref().unwrap().title,"B");
        assert_eq!(s.current.as_ref().unwrap().title,"C");
        assert_eq!(s.advance("c",Some(("C","Artist C")),4,0.6,0.42,false),1.0);
        assert!(s.previous.is_none());
    }
}
