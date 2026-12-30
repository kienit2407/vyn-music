//! Observe a deliberate downward touch at the real top of the page.
//! ScrollArea keeps all gesture/kinetic ownership; refreshing never feeds its offsets.
use egui::{Context, Event, Id, TouchPhase, Ui};

const LOCK: f32 = 8.0;
const TRIGGER: f32 = 72.0;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Owner { Parent, None, Other }
#[derive(Clone, Copy, PartialEq, Eq)]
enum Axis { Pending, Down, Rejected }
#[derive(Clone, Copy)]
struct Pull {
    token: (u64,u64),
    x: f32,
    y: f32,
    axis: Axis,
    distance: f32,
    owned: bool,
}
impl Pull {
    fn new(token:(u64,u64), x:f32, y:f32) -> Self {
        Self { token,x,y,axis:Axis::Pending,distance:0.0,owned:false }
    }
    fn movement(&mut self,x:f32,y:f32,owner:Owner,short:bool) {
        let (dx,dy)=((x-self.x).abs(), y-self.y);
        if self.axis==Axis::Pending && dx.max(dy.abs())>LOCK {
            self.axis=if dy>0.0 && dy>=1.25*dx {Axis::Down}else{Axis::Rejected};
        }
        if self.axis==Axis::Down {
            if owner==Owner::Other {self.axis=Axis::Rejected;self.distance=0.0;return;}
            self.owned |= owner==Owner::Parent || short && owner==Owner::None;
            self.distance=dy.max(0.0);
        }
    }
    fn amount(self)->f32 {
        if self.axis==Axis::Down && self.owned {(self.distance/TRIGGER).clamp(0.0,1.0)}else{0.0}
    }
    fn armed(self)->bool {self.amount()>=1.0}
}

#[derive(Clone, Default)]
struct State {
    page: Option<Id>,
    frame:u64,
    top:bool,
    short:bool,
    pull:Option<Pull>,
}
fn key()->Id { Id::unique("mobile-pull-refresh-touch") }
fn snapshot(ctx:&Context)->Option<Pull> {
    let frame=ctx.cumulative_frame_nr();
    ctx.data(|d|d.get_temp::<State>(key())).filter(|s|frame.saturating_sub(s.frame)<=1).and_then(|s|s.pull)
}
pub(super) fn amount(ctx:&Context)->f32 {snapshot(ctx).map_or(0.0,Pull::amount)}
pub(super) fn armed(ctx:&Context)->bool {snapshot(ctx).is_some_and(Pull::armed)}

/// Drop a held pull when its route is covered or no longer eligible.
pub(super) fn cancel(ctx:&Context) {
    ctx.data_mut(|d|d.remove::<State>(key()));
}

/// Called only by an actual top-level catalog ScrollArea, after native gesture
/// arbitration and before pagination. Returns true while pulling/accepted so
/// the same frame cannot dispatch an unrelated pagination request.
pub(in crate::ui) fn observe<R>(
    app:&mut super::App,ui:&Ui,out:&egui::scroll_area::ScrollAreaOutput<R>,
)->bool {
    let ctx=ui.ctx();
    if !super::refresh_eligible(app) || !ui.is_enabled() || super::tab_slide_active(ctx)
        || egui::Popup::is_any_open(ctx) || ctx.memory(|m|m.top_modal_layer()).is_some()
        || !ctx.input(|i|i.focused && i.viewport().occluded!=Some(true) && i.multi_touch().is_none())
    {
        cancel(ctx);
        return false;
    }
    let frame=ctx.cumulative_frame_nr();
    let parent=out.id.with("area");
    let owner=if ctx.dragged_id()==Some(parent) || ctx.drag_stopped_id()==Some(parent) {
        Owner::Parent
    }else if ctx.dragged_id().is_some() || ctx.drag_stopped_id().is_some(){
        Owner::Other
    }else{Owner::None};
    // The real viewport extends under pinned chrome. Only start on the
    // visible page, not the search/header or bottom transport touch targets.
    let visible=out.inner_rect.intersect(ui.clip_rect());
    if !visible.is_positive() { cancel(ctx); return false; }
    let start_area=visible.with_min_y((out.inner_rect.top()+app.page_insets[0]).clamp(visible.top(),visible.bottom()))
        .with_max_y((out.inner_rect.bottom()-app.page_insets[1]).clamp(visible.top(),visible.bottom()));
    let top=out.state.clamped_offset().y<=1.0
        && out.state.overscroll().y.abs()<=1.0
        && out.state.velocity().y.abs()<=1.0;
    let short=out.content_size.y<=out.inner_rect.height()+1.0;
    let (touch_events,pointer_cancel,primary_down)=ctx.input(|i|(
        i.events.iter().filter_map(|e|if let Event::Touch {device_id,id,phase,pos,..}=e {
            Some(((device_id.0,id.0),*phase,*pos))
        }else{None}).collect::<Vec<_>>(),
        i.key_pressed(egui::Key::Escape),i.pointer.primary_down(),
    ));
    let (accepted,visible_pull,changed)=ctx.data_mut(|d|{
        let mut state=d.get_temp::<State>(key()).unwrap_or_default();
        if state.page==Some(out.id) && state.frame==frame {
            return (false,state.pull.is_some_and(|p|p.amount()>0.0),false);
        }
        let before=state.pull.map_or(0.0,Pull::amount);
        let continuous=state.page==Some(out.id)&&frame.saturating_sub(state.frame)<=1;
        if !continuous {state.pull=None;}
        let start_top=continuous&&state.top;
        let was_short=continuous&&state.short;
        let mut accepted=false;
        if pointer_cancel {state.pull=None;}
        else {
            for (token,phase,pos) in touch_events {
                match phase {
                    TouchPhase::Start=>{
                        // A second finger never turns a pan into a refresh.
                        if state.pull.is_some(){state.pull=None;continue;}
                        if start_top && start_area.is_positive() && start_area.contains(pos) {
                            state.pull=Some(Pull::new(token,pos.x,pos.y));
                        }
                    }
                    TouchPhase::Move=>{
                        if let Some(p)=state.pull.as_mut().filter(|p|p.token==token) {
                            p.movement(pos.x,pos.y,owner,was_short||short);
                        }
                    }
                    TouchPhase::End=>{
                        if let Some(mut p)=state.pull.take().filter(|p|p.token==token) {
                            p.movement(pos.x,pos.y,owner,was_short||short);
                            accepted |= p.armed();
                        }
                    }
                    TouchPhase::Cancel=>{state.pull=None;accepted=false;}
                }
            }
        }
        if !primary_down {state.pull=None;}
        state.page=Some(out.id);state.frame=frame;state.top=top;state.short=short;
        let after=state.pull.map_or(0.0,Pull::amount);
        d.insert_temp(key(),state);
        (accepted,after>0.0,(after-before).abs()>0.001)
    });
    if changed || accepted { ctx.request_repaint(); }
    if accepted {
        return super::request_metadata_refresh(app,ctx,false);
    }
    visible_pull
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn down_threshold_release_and_reverse() {
        let mut p=Pull::new((1,1),10.,20.);
        p.movement(11.,27.,Owner::None,false);assert_eq!(p.amount(),0.0);
        p.movement(12.,65.,Owner::Parent,false);assert!(p.amount()>0.0&&!p.armed());
        p.movement(13.,93.,Owner::Parent,false);assert!(p.armed());
        p.movement(13.,60.,Owner::Parent,false);assert!(!p.armed());
        p.movement(13.,100.,Owner::Parent,false);assert!(p.armed());
    }
    #[test] fn horizontal_diagonal_up_or_other_owner_never_arm() {
        for (x,y,owner) in [(30.,9.,Owner::Parent),(20.,20.,Owner::Parent),
            (0.,-20.,Owner::Parent),(0.,25.,Owner::Other)] {
            let mut p=Pull::new((1,1),0.,0.);p.movement(x,y,owner,false);
            p.movement(0.,120.,Owner::Parent,false);assert!(!p.armed());
        }
    }
    #[test] fn a_short_empty_page_can_pull_but_long_list_requires_parent() {
        for short in [false,true] {
            let mut p=Pull::new((1,1),0.,0.);p.movement(0.,80.,Owner::None,short);
            assert_eq!(p.armed(),short);
        }
    }
}
