//! Stable-key, paint/layout-only animation for small mobile lists. State changes
//! remain synchronous; an outgoing row is just a visual, never an action target.
#[derive(Clone, Debug)]
struct Item {
    key: String,
    start: f64,
    from: f32,
    alive: bool,
}
#[derive(Clone, Debug, Default)]
pub(super) struct Motion {
    keys: Vec<String>,
    items: Vec<Item>,
    initialized: bool,
}
#[derive(Clone, Debug)]
pub(super) struct Row {
    pub(super) key: String,
    pub(super) fraction: f32,
    pub(super) alive: bool,
}
impl Item {
    fn fraction(&self, now: f64, enter: f64, exit: f64) -> f32 {
        let seconds = if self.alive { enter } else { exit };
        let t = ((now - self.start) / seconds.max(0.001)).clamp(0.0, 1.0) as f32;
        let t = t * t * (3.0 - 2.0 * t);
        self.from + ((if self.alive { 1.0 } else { 0.0 }) - self.from) * t
    }
}
impl Motion {
    pub(super) fn update(&mut self, keys: Vec<String>, now: f64, animate: bool,
        enter: f64, exit: f64, was_visible: impl Fn(&str) -> bool) -> Vec<Row>
    {
        if !self.initialized || !animate {
            self.initialized = true;
            self.items = keys.iter().map(|key| Item {
                key: key.clone(), start: now, from: 1.0, alive: true,
            }).collect();
            self.keys = keys;
        } else if self.keys != keys {
            let old = std::mem::take(&mut self.items);
            self.items = keys.iter().map(|key| match old.iter().find(|item| &item.key == key) {
                Some(item) if item.alive => item.clone(),
                Some(item) => Item { key: key.clone(), start: now,
                    from: item.fraction(now, enter, exit), alive: true },
                None => Item { key: key.clone(), start: now, from: 0.0, alive: true },
            }).collect();
            for (i, item) in old.into_iter().enumerate() {
                if !keys.contains(&item.key) && was_visible(&item.key) {
                    let item = if item.alive {
                        let from = item.fraction(now, enter, exit);
                        Item { key: item.key, start: now, from, alive: false }
                    } else { item };
                    self.items.insert(i.min(self.items.len()), item);
                }
            }
            self.keys = keys;
        }
        self.items.retain(|item| item.alive || item.fraction(now, enter, exit) > 0.0);
        self.items.iter().map(|item| Row { key: item.key.clone(),
            fraction: item.fraction(now, enter, exit).clamp(0.0, 1.0), alive: item.alive }).collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn keys(s: &[&str]) -> Vec<String> { s.iter().map(|s| s.to_string()).collect() }
    #[test]
    fn visible_delete_collapses_in_place_then_exits_and_never_hits() {
        let mut m = Motion::default();
        assert_eq!(m.update(keys(&["a","b","c"]), 1.0, true, 0.24, 0.18, |_|true)[1].fraction, 1.0);
        let rows = m.update(keys(&["a","c"]), 2.0, true, 0.24, 0.18, |_|true);
        assert_eq!(rows[1].key,"b"); assert!(!rows[1].alive);
        assert_eq!(rows[1].fraction,1.0);
        let midway = m.update(keys(&["a","c"]), 2.09, true, 0.24, 0.18, |_|true);
        assert!((midway[1].fraction-0.5).abs()<0.001);
        assert_eq!(m.update(keys(&["a","c"]), 2.20, true, 0.24, 0.18, |_|true).len(),2);
    }
    #[test]
    fn insert_reinsert_scroll_and_reduced_motion() {
        let mut m = Motion::default();
        m.update(keys(&["a"]),0.0,true,0.24,0.18, |_|true);
        let rows=m.update(keys(&["b","a"]),1.0,true,0.24,0.18, |_|true);
        assert_eq!(rows[0].fraction,0.0); assert!(rows[0].alive);
        assert_eq!(m.update(keys(&["b","a"]),2.0,true,0.24,0.18, |_|true)[0].fraction,1.0);
        let rows=m.update(keys(&["a"]),3.0,true,0.24,0.18, |_|false);
        assert_eq!(rows.len(),1); // no offscreen tombstone
        let rows=m.update(keys(&["c"]),4.0,false,0.24,0.18, |_|true);
        assert_eq!(rows.len(),1); assert_eq!(rows[0].fraction,1.0); assert!(rows[0].alive);
    }
}

// Large song lists retain their fixed virtualized geometry (and exact drag
// gaps). Only visible paint moves after a confirmed data change.
use std::collections::{HashMap,HashSet};
use egui::{Id,Rect,Ui,vec2,pos2};
use crate::{model::Track,theme};
use super::super::widgets;
const MAX_SONGS:usize=1000;
const MAX_VISIBLE:usize=40;
#[derive(Clone)]
struct SongPreview { relative:Rect,title:String,artist:String }
#[derive(Clone)]
struct SongDelta {
    at:f64,
    previous:HashMap<String,SongPreview>,
    added:HashSet<String>,
    removed:Vec<SongPreview>,
}
#[derive(Clone,Default)]
struct SongState {
    owner:Option<crate::library_sync::OwnerKey>,
    enabled:bool,
    frame:u64,
    origin:f32,
    keys:Vec<String>,
    visible:HashMap<String,SongPreview>,
    delta:Option<SongDelta>,
}
fn unique_keys(keys:&[String])->bool {
    keys.len()<=MAX_SONGS && keys.iter().collect::<HashSet<_>>().len()==keys.len()
}
fn membership_changed(old:&[String],new:&[String])->bool {
    let old:HashSet<_>=old.iter().collect();
    let new:HashSet<_>=new.iter().collect();
    old!=new && (!old.is_disjoint(&new)||new.is_empty())
}
fn remaining(elapsed:f64,duration:f64)->f32 {
    (1.0-(elapsed/duration.max(0.001)).clamp(0.0,1.0) as f32).powi(3)
}
pub(in crate::ui) struct SongPaint {
    key:Id,
    state:SongState,
    origin:f32,
    now:f64,
}
impl SongPaint {
    pub(in crate::ui) fn begin(ui:&Ui,key:Id,keys:Option<Vec<String>>,owner:Option<crate::library_sync::OwnerKey>,active:bool)->Self {
        let ctx=ui.ctx();
        let frame=ctx.cumulative_frame_nr();
        let now=ui.input(|i|i.time);
        let mut origin=ui.cursor().top();
        let animate=active && !theme::anim_off() && !super::tab_slide_active(ctx)
            && keys.as_ref().is_some_and(|keys|unique_keys(keys));
        let keys=keys.unwrap_or_default();
        let mut state=ctx.data(|d|d.get_temp::<SongState>(key))
            .filter(|state|animate && state.enabled && state.owner==owner && state.frame+1>=frame)
            .unwrap_or_else(||SongState {owner:owner.clone(),keys:keys.clone(),..Default::default()});
        if animate && membership_changed(&state.keys,&keys) {
            let old:HashSet<_>=state.keys.iter().collect();
            let new:HashSet<_>=keys.iter().collect();
            state.delta=Some(SongDelta {
                at:now,
                previous:state.visible.clone(),
                added:keys.iter().filter(|k|!old.contains(k)).cloned().collect(),
                removed:state.visible.iter().filter(|(k,_)|!new.contains(k)).map(|(_,p)|p.clone()).collect(),
            });
        } else if state.keys!=keys {state.delta=None;}
        if state.delta.as_ref().is_some_and(|d|remaining(now-d.at,theme::secs(0.24))<=0.0) {
            state.delta=None;
        }
        if keys.is_empty() && state.delta.is_some() {origin=state.origin;}
        state.keys=keys;state.frame=frame;state.owner=owner;state.origin=origin;state.enabled=animate;
        state.visible.clear();
        Self {key,state,origin,now}
    }
    pub(in crate::ui) fn moving(&self)->bool { self.state.delta.is_some() }
    pub(in crate::ui) fn row<R>(&mut self,ui:&mut Ui,key:&str,t:&Track,draw:impl FnOnce(&mut Ui)->R)->R {
        let rect=Rect::from_min_size(ui.cursor().min,vec2(ui.available_width(),widgets::row_height(ui)-ui.spacing().item_spacing.y));
        let relative=rect.translate(vec2(0.0,-self.origin));
        if self.state.visible.len()<MAX_VISIBLE && ui.is_rect_visible(rect) {
            self.state.visible.insert(key.to_owned(),SongPreview {relative,title:t.title.clone(),artist:t.artist_line()});
        }
        let Some(delta)=self.state.delta.as_ref() else{return draw(ui)};
        let left=remaining(self.now-delta.at,theme::secs(0.24));
        let added=delta.added.contains(key);
        let dy=delta.previous.get(key).map_or(if added{8.0*left}else{0.0},|old|(old.relative.top()-relative.top()).clamp(-180.0,180.0)*left);
        let opacity=if added{1.0-left}else{1.0};
        if dy.abs()<0.1 && opacity>=0.999 {return draw(ui);}
        ui.ctx().request_repaint_after(std::time::Duration::from_millis(16));
        let layer=ui.layer_id();
        let start=ui.painter().add(egui::Shape::Noop);
        let clip=ui.clip_rect();let original_opacity=ui.opacity();
        ui.set_clip_rect(clip.translate(vec2(0.0,-dy)));
        ui.multiply_opacity(opacity);
        let result=draw(ui);
        ui.set_clip_rect(clip); ui.set_opacity(original_opacity);
        if dy.abs()>0.1 {
            ui.ctx().graphics_mut(|g|{let list=g.entry(layer);let end=list.next_idx();
                list.transform_range(start,end,egui::emath::TSTransform::from_translation(vec2(0.0,dy)));});
        }
        result
    }
    pub(in crate::ui) fn finish(self,ui:&Ui) {
        if let Some(delta)=&self.state.delta {
            let left=remaining(self.now-delta.at,theme::secs(0.18));
            if left>0.0 {
                ui.ctx().request_repaint_after(std::time::Duration::from_millis(16));
                for ghost in &delta.removed {
                    let r=ghost.relative.translate(vec2(-12.0*(1.0-left),self.origin));
                    if !ui.is_rect_visible(r){continue;}
                    let p=ui.painter().with_clip_rect(ui.clip_rect().intersect(r));
                    p.rect_filled(r,12.0,theme::with_alpha(theme::panel(1.0),left*0.85));
                    let cover=r.left_center()+vec2(23.0,0.0);
                    super::super::widgets::icon_at(ui,cover,theme::icon::MUSIC,19.0,theme::with_alpha(theme::text_dim(),left));
                    let x=r.left()+48.0;
                    let w=(r.right()-x-10.0).max(10.0);
                    let fg=theme::with_alpha(theme::text(),left);
                    let dim=theme::with_alpha(theme::text_dim(),left);
                    p.galley(pos2(x,r.top()+4.0),widgets::galley(ui,&ghost.title,theme::semibold(14.0),fg,w),fg);
                    p.galley(pos2(x,r.top()+25.0),widgets::galley(ui,&ghost.artist,theme::regular(12.0),dim,w),dim);
                }
            }
        }
        ui.ctx().data_mut(|d|d.insert_temp(self.key,self.state));
    }
}
#[cfg(test)]
#[test]
fn song_membership_motion_only_on_real_unique_membership_changes() {
    let old=vec!["a".into(),"b".into(),"c".into()];
    assert!(unique_keys(&old));
    assert!(!unique_keys(&["a".into(),"a".into()]));
    assert!(membership_changed(&old,&["b".into(),"c".into()]));
    assert!(membership_changed(&old,&["a".into(),"new".into(),"b".into(),"c".into()]));
    assert!(!membership_changed(&old,&["c".into(),"b".into(),"a".into()]));
    assert!(!membership_changed(&old,&["other".into()]));
    assert!(membership_changed(&old,&[]));
    assert!(remaining(0.09,0.18)>0.0);
    assert_eq!(remaining(0.18,0.18),0.0);
}
