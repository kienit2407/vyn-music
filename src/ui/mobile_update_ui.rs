//! Vyn-only update sheet and optional Glass prompt.
use super::{App,mobile,pages,widgets};
use crate::{mobile_update::{self,Release,Status},theme};
use egui::{Color32,RichText,Sense,Ui,Vec2,vec2};

impl App {
    pub(crate) fn mobile_update_tick(&mut self,ctx:&egui::Context,visible:bool,online:bool) {
        self.mobile_updater.tick(ctx,visible,online,self.auto_update);
    }
}
fn release(state:&Status)->Option<&Release> {
    match state {
        Status::Available(r)|Status::Downloading(r,_)|Status::Ready(r,_)
        |Status::DownloadFailed(r)|Status::PermissionRequired(r,_)|Status::InstallerOpened(r,_)=>Some(r),
        _=>None
    }
}
fn latest(state:&Status)->String {
    match state {
        Status::Current(Some(v))=>v.clone(),
        _=>release(state).map_or_else(||"—".to_owned(),|r|r.version.clone())
    }
}
fn status(state:&Status,online:bool)->String {
    match state {
        Status::Checking=>crate::tr!("mobile-update-checking").to_owned(),
        Status::Current(Some(_))=>crate::tr!("mobile-update-current").to_owned(),
        Status::Current(None)=>crate::tr!("mobile-update-no-release").to_owned(),
        Status::Available(r) if !r.usable()=>crate::tr!("mobile-update-no-asset").to_owned(),
        Status::Available(_)=>crate::tr!("mobile-update-available").to_owned(),
        Status::Downloading(_,p)=>format!("{} {}%",crate::tr!("mobile-update-downloading"),p),
        Status::Ready(..)=>crate::tr!("mobile-update-verified").to_owned(),
        Status::PermissionRequired(..)=>crate::tr!("mobile-update-permission").to_owned(),
        Status::InstallerOpened(..)=>crate::tr!("mobile-update-installer").to_owned(),
        Status::CheckFailed|Status::DownloadFailed(_)=>crate::tr!("mobile-update-failed").to_owned(),
        Status::Idle if !online=>crate::tr!("mobile-network-unavailable").to_owned(),
        _=>crate::tr!("mobile-update-not-checked").to_owned(),
    }
}
fn progress(ui:&mut Ui,state:&Status) {
    if let Status::Downloading(_,p)=state {
        ui.add(egui::ProgressBar::new(*p as f32/100.0).show_percentage());
    } else if matches!(state,Status::Checking) {widgets::loader(ui);}
}
fn notes(ui:&mut Ui,r:&Release) {
    ui.label(RichText::new(crate::tr!("settings-whats-new")).font(theme::semibold(16.0)).color(theme::text()));
    ui.add_space(4.0);
    let message=if r.notes.trim().is_empty(){crate::tr!("mobile-update-no-notes")}else{r.notes.as_str()};
    ui.add(egui::Label::new(RichText::new(message).font(theme::regular(14.0)).color(theme::text_dim())).wrap());
}
// V3 flat controls: no outline, no extra frosted popup marker, full
// 48pt touch target, normal Vyn press feedback and theme colors.
fn action(ui:&mut Ui,label:&str,primary:bool,accent:Color32,width:Option<f32>)->egui::Response {
    let available=ui.available_width().max(1.0);
    let text=ui.painter().layout_no_wrap(label.to_owned(),theme::semibold(14.0),theme::text());
    let w=width.unwrap_or((text.size().x+30.0).max(104.0)).min(available).max(1.0);
    let g=widgets::galley_wrapped(ui,label,theme::semibold(14.0),theme::text(),(w-20.0).max(1.0),2);
    let (r,response)=ui.allocate_exact_size(vec2(w,48.0f32.max(g.size().y+16.0)),Sense::click());
    let response=widgets::named(response,label);
    let pressed=mobile::press_in(ui,&response);
    let face=mobile::pressed_rect(r,pressed);
    let tint=if primary {theme::with_alpha(accent,0.33)}else{theme::glass_panel(0.10)};
    ui.painter().rect_filled(face,22.0,tint);
    ui.painter().galley(face.center()-g.size()*0.5,g,theme::text());
    widgets::focus_ring(ui,&response,face,22.0);
    response
}
fn update_button(app:&mut App,ui:&mut Ui,state:&Status,width:Option<f32>)->bool {
    let online=app.mobile_network.available();
    let Some(r)=release(state) else{
        ui.add_enabled_ui(false,|ui|action(ui,crate::tr!("mobile-update-action"),true,app.accent_color(),width));
        return false;
    };
    if !r.usable(){
        if action(ui,crate::tr!("mobile-update-release-page"),false,app.accent_color(),width).clicked(){
            let _=crate::open::url(r.page());return true;
        }
        return false;
    }
    let label=match state {
        Status::Ready(..)|Status::PermissionRequired(..)|Status::InstallerOpened(..)=>crate::tr!("mobile-update-install"),
        Status::Available(_)|Status::DownloadFailed(_)=>crate::tr!("mobile-update-action"),
        _=>return false,
    };
    let enabled=!matches!(state,Status::Available(_)|Status::DownloadFailed(_))||online;
    if !ui.add_enabled_ui(enabled,|ui|action(ui,label,true,app.accent_color(),width)).inner.clicked(){return false;}
    #[cfg(target_os="android")]
    match state {
        Status::Ready(r,p)|Status::PermissionRequired(r,p)|Status::InstallerOpened(r,p)=>
            app.mobile_updater.install(r.clone(),p.clone(),ui.ctx()),
        Status::Available(r)|Status::DownloadFailed(r)=>
            app.mobile_updater.start_download(r.clone(),ui.ctx(),online),
        _=>{}
    }
    #[cfg(target_os="ios")]
    {
        mobile_update::open_ios(r);
        app.update_seen=Some(r.version.clone());
        app.mobile_update_seen_dirty=true;
        app.mobile_updater.dismiss();
    }
    true
}
fn update_hero(app:&App,ui:&mut Ui,state:&Status) {
    let version=release(state).map_or(mobile_update::CURRENT,|r|r.version.as_str());
    let online=app.mobile_network.available();
    ui.vertical_centered(|ui|{
        let (r,_)=ui.allocate_exact_size(Vec2::splat(52.0),Sense::hover());
        widgets::icon_at(ui,r.center(),theme::icon::DOWNLOAD,32.0,app.accent_color());
        ui.add_space(6.0);
        ui.label(RichText::new(format!("Vyn {version}")).font(theme::bold(24.0)).color(theme::text()));
        ui.add_space(4.0);
        ui.add(egui::Label::new(RichText::new(status(state,online)).font(theme::regular(14.0)).color(theme::text_dim())).wrap());
    });
}
fn version_row(ui:&mut Ui,label:&str,value:&str){
    ui.horizontal_wrapped(|ui|{
        ui.label(RichText::new(label).font(theme::regular(14.0)).color(theme::text_dim()));
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center),|ui|{
            ui.label(RichText::new(value).font(theme::semibold(16.0)).color(theme::text()));
        });
    });
}
pub(super) fn settings(app:&mut App,ui:&mut Ui) {
    if !pages::filter_show(ui,crate::tr!("mobile-update-title")) {return;}
    let state=app.mobile_updater.state();
    let online=app.mobile_network.available();
    ui.add_space(16.0);
    update_hero(app,ui,&state);
    ui.add_space(28.0);
    version_row(ui,crate::tr!("mobile-update-installed"),mobile_update::CURRENT);
    ui.add_space(12.0);
    version_row(ui,crate::tr!("mobile-update-latest"),&latest(&state));
    ui.add_space(20.0);
    progress(ui,&state);
    ui.horizontal_wrapped(|ui|{
        let w=((ui.available_width()-ui.spacing().item_spacing.x)*0.5).max(1.0);
        if ui.add_enabled_ui(online&&!matches!(state,Status::Checking|Status::Downloading(..)),
            |ui|action(ui,crate::tr!("settings-check-now"),false,app.accent_color(),Some(w))).inner.clicked(){
            app.mobile_updater.check(ui.ctx(),false,online);
        }
        update_button(app,ui,&state,Some(w));
    });
    ui.add_space(18.0);
    if let Some(r)=release(&state) {notes(ui,r);}
}
pub(super) fn dialog(app:&mut App,ctx:&egui::Context) {
    // Don't cover an existing modal, native editor, or an interactive player.
    if app.window_hidden||ctx.input(|i|i.viewport().occluded==Some(true))
        ||app.dialog.is_some()||app.np_open||app.settings_open||app.queue_open
        ||!app.download_confirmations.is_empty()||app.palette.is_open()
        ||mobile::playlists::editor_open()
        ||ctx.memory(|m|m.top_modal_layer()).is_some() && !app.mobile_updater.popup {return;}
    if !app.mobile_updater.maybe_offer(app.update_seen.as_deref()){return;}
    let state=app.mobile_updater.state();
    let Some(r)=release(&state) else{app.mobile_updater.dismiss();return;};
    let version=r.version.clone();
    let (later,dismissed)=mobile::update_glass_dialog(app,ctx,egui::Id::unique("vyn-update-prompt"),320.0,|app,ui|{
        ui.vertical_centered(|ui|{
            let (r,_)=ui.allocate_exact_size(Vec2::splat(44.0),Sense::hover());
            widgets::icon_at(ui,r.center(),theme::icon::DOWNLOAD,28.0,app.accent_color());
            ui.add_space(4.0);
            ui.label(RichText::new(crate::tr!("mobile-update-available")).font(theme::bold(22.0)).color(theme::text()));
            ui.label(RichText::new(format!("{}  →  {}",mobile_update::CURRENT,version)).font(theme::semibold(16.0)).color(theme::text_dim()));
        });
        ui.add_space(18.0);
        notes(ui,r);
        ui.add_space(14.0);
        progress(ui,&state);
        if !matches!(state,Status::Available(_)) {
            ui.label(RichText::new(status(&state,app.mobile_network.available())).color(theme::text_dim()));
        }
        let mut later=false;
        ui.horizontal_wrapped(|ui|{
            let w=((ui.available_width()-ui.spacing().item_spacing.x)*0.5).max(1.0);
            later=action(ui,crate::tr!("mobile-update-later"),false,app.accent_color(),Some(w)).clicked();
            update_button(app,ui,&state,Some(w));
        });
        later
    });
    if later||dismissed{
        app.update_seen=Some(version);
        app.mobile_update_seen_dirty=true;
        app.mobile_updater.dismiss();
    }
}
