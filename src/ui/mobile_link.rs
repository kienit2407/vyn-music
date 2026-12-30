//! Explicit, session-only Aeri Link. Local network only; no automatic discovery or sync.
use super::{App, pages, theme, widgets};
use crate::airplay::aeri_link_client::{Client, Event, LinkError, Status};
use egui::{Context, Ui};
use std::{
    net::{IpAddr, SocketAddr},
    time::{Duration, Instant},
};
use tokio::sync::{mpsc, oneshot, watch};

#[derive(Clone, Copy)]
enum State {
    Pairing,
    WaitingStatus,
    Connected(Status),
    Failed(LinkError),
    Ended,
}
#[derive(Clone, Copy)]
enum Control {
    Pause,
    Volume(u8),
}
struct Session {
    cancel: Option<oneshot::Sender<()>>,
    command: mpsc::Sender<Control>,
    state: watch::Receiver<State>,
    waiting: Option<u64>,
    remember: Option<oneshot::Receiver<Option<String>>>,
}
#[derive(Default)]
pub(super) struct LinkUi {
    address: String,
    code: String,
    session: Option<Session>,
    last_visible: Option<Instant>,
    remembered: Option<String>,
    remember_opt_in: bool,
    vault_failed: bool,
}
fn wipe_code(code: &mut String) {
    if code.len() == 6 && code.bytes().all(|b| b.is_ascii_digit()) {
        code.replace_range(.., "000000");
    }
    code.clear();
}
fn address(raw: &str) -> Option<SocketAddr> {
    raw.trim().parse::<SocketAddr>().ok().or_else(|| {
        raw.trim()
            .parse::<IpAddr>()
            .ok()
            .map(|ip| SocketAddr::new(ip, 26541))
    })
}
impl LinkUi {
    pub(super) fn load(peer: Option<String>) -> Self {
        Self {
            remembered: peer.filter(|p| {
                p.len() == 16
                    && p.bytes()
                        .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
            }),
            ..Self::default()
        }
    }
    pub(super) fn remembered(&self) -> Option<&str> {
        self.remembered.as_deref()
    }
    fn receive_remember(&mut self) {
        if let Some(session) = self.session.as_mut() {
            if let Some(rx) = session.remember.as_mut() {
                match rx.try_recv() {
                    Ok(Some(peer)) => {
                        self.remembered = Some(peer);
                        self.vault_failed = false;
                        session.remember = None;
                    }
                    Ok(None) => {
                        self.vault_failed = true;
                        session.remember = None;
                    }
                    Err(oneshot::error::TryRecvError::Closed) => {
                        session.remember = None;
                    }
                    Err(oneshot::error::TryRecvError::Empty) => {}
                }
            }
        }
    }
    fn stop(&mut self) {
        self.receive_remember();
        if let Some(mut session) = self.session.take() {
            if let Some(c) = session.cancel.take() {
                let _ = c.send(());
            }
        }
        wipe_code(&mut self.code);
    }
    pub(super) fn poll(&mut self, ctx: &Context) {
        self.receive_remember();
        if self.session.is_some() || !self.code.is_empty() {
            if self
                .last_visible
                .is_some_and(|t| t.elapsed() > Duration::from_secs(2))
            {
                self.stop();
            } else {
                ctx.request_repaint_after(Duration::from_millis(250));
            }
        }
    }
}
fn text(ui: &mut Ui, t: &str) {
    widgets::note(ui, t, theme::regular(13.0), theme::text_dim());
}
pub(super) fn show(app: &mut App, ui: &mut Ui) {
    let link = &mut app.mobile_link;
    link.last_visible = Some(Instant::now());
    let backend = app.backend.clone();
    pages::settings_section(ui, "Aeri Link", None, None, |ui| {
        text(ui, tr!("mobile-link-explanation"));
        ui.add_space(8.0);
        let state = link.session.as_ref().map(|s| *s.state.borrow());
        match state {
            Some(State::Pairing) => {
                widgets::loader(ui);
                text(ui, tr!("mobile-link-pairing"));
                if widgets::pill(ui, tr!("mobile-link-cancel"), None, false).clicked() {
                    link.stop();
                }
            }
            Some(State::WaitingStatus) => {
                text(ui, tr!("mobile-link-waiting-status"));
                if widgets::pill(ui, tr!("mobile-link-disconnect"), None, false).clicked() {
                    link.stop();
                }
            }
            Some(State::Connected(status)) => {
                text(
                    ui,
                    if status.loading {
                        tr!("mobile-link-loading")
                    } else if status.playing {
                        tr!("mobile-link-playing")
                    } else {
                        tr!("mobile-link-paused")
                    },
                );
                if status.duration_ms > 0 {
                    ui.add(egui::ProgressBar::new(
                        (status.position_ms as f32 / status.duration_ms as f32).clamp(0.0, 1.0),
                    ));
                }
                ui.horizontal_wrapped(|ui| {
                    if let Some(session) = link.session.as_mut() {
                        if session.waiting.is_some_and(|n| status.command_ack >= n) {
                            session.waiting = None;
                        }
                        let enabled = status.playing && session.waiting.is_none();
                        let mut chosen = None;
                        if enabled
                            && widgets::pill(ui, tr!("mobile-link-pause"), None, true).clicked()
                        {
                            chosen = Some(Control::Pause);
                        }
                        if let Some(v) = status.volume_pct {
                            ui.label(format!("{} {v}%", tr!("mobile-link-volume")));
                            if enabled && v > 0 && widgets::pill(ui, "−", None, false).clicked() {
                                chosen = Some(Control::Volume(v.saturating_sub(10)));
                            }
                            if enabled && v < 100 && widgets::pill(ui, "+", None, false).clicked() {
                                chosen = Some(Control::Volume(v.saturating_add(10).min(100)));
                            }
                        }
                        if let Some(command) = chosen {
                            if session.command.try_send(command).is_ok() {
                                session.waiting = status.command_ack.checked_add(1);
                            }
                        }
                    }
                    if widgets::pill(ui, tr!("mobile-link-disconnect"), None, false).clicked() {
                        link.stop();
                    }
                });
            }
            _ => {
                if let Some(State::Failed(e)) = state {
                    text(
                        ui,
                        match e {
                            LinkError::Address => tr!("mobile-link-invalid-address"),
                            LinkError::Code | LinkError::Authentication | LinkError::Refused => {
                                tr!("mobile-link-failed-code")
                            }
                            _ => tr!("mobile-link-failed"),
                        },
                    );
                } else if matches!(state, Some(State::Ended)) {
                    text(ui, tr!("mobile-link-disconnected"));
                }
                super::dialogs::text_field_sized(
                    ui,
                    tr!("mobile-link-address"),
                    &mut link.address,
                    false,
                    "192.168.1.10",
                    48.0,
                );
                ui.add_space(8.0);
                let mut reconnect = false;
                if let Some(peer) = link.remembered.clone() {
                    ui.horizontal_wrapped(|ui| {
                        reconnect = ui
                            .add_enabled_ui(address(&link.address).is_some(), |ui| {
                                widgets::pill(ui, tr!("mobile-link-reconnect"), None, true)
                            })
                            .inner
                            .clicked()
                            && address(&link.address).is_some();
                        if widgets::pill(ui, tr!("mobile-link-forget"), None, false).clicked() {
                            if crate::link_vault::remove(&peer) {
                                link.remembered = None;
                                link.vault_failed = false;
                            } else {
                                link.vault_failed = true;
                            }
                        }
                    });
                }
                text(ui, tr!("mobile-link-code"));
                ui.add_sized(
                    [ui.available_width(),48.0],
                    egui::TextEdit::singleline(&mut link.code)
                        .password(true)
                        .hint_text("123456")
                        .desired_width(ui.available_width())
                        .char_limit(6),
                );
                if link.remembered.is_none() {
                    ui.checkbox(&mut link.remember_opt_in, tr!("mobile-link-remember"));
                } else {
                    link.remember_opt_in = false;
                    text(ui, tr!("mobile-link-existing"));
                }
                if link.vault_failed {
                    text(ui, tr!("mobile-link-vault-failed"));
                }
                let valid = link.code.len() == 6
                    && link.code.bytes().all(|b| b.is_ascii_digit())
                    && address(&link.address).is_some();
                let pair_clicked = ui
                    .add_enabled_ui(valid, |ui| {
                        widgets::pill(ui, tr!("mobile-link-connect"), None, true)
                    })
                    .inner
                    .clicked()
                    && valid;
                if reconnect || pair_clicked {
                    let addr = address(&link.address).unwrap();
                    let code = std::mem::take(&mut link.code);
                    let peer = if reconnect {
                        link.remembered.clone()
                    } else {
                        None
                    };
                    let remember =
                        pair_clicked && link.remember_opt_in && link.remembered.is_none();
                    link.remember_opt_in = false;
                    link.stop();
                    let (cancel, mut cancelled) = oneshot::channel();
                    let (command, mut commands) = mpsc::channel(1);
                    let (updates, state) = watch::channel(State::Pairing);
                    let (save_result, saved) = oneshot::channel();
                    link.session = Some(Session {
                        cancel: Some(cancel),
                        command,
                        state,
                        waiting: None,
                        remember: remember.then_some(saved),
                    });
                    let wake = backend.clone();
                    backend.spawn(async move{
                        let mut code=code;
                        let paired=tokio::select!{_=&mut cancelled=>None, result=async {
                            if let Some(peer)=peer.as_deref(){
                                Client::reconnect(addr,peer,crate::link_vault::load).await
                            }else{
                                Client::pair(addr,&code).await
                            }
                        }=>Some(result)};
                        wipe_code(&mut code);
                        let Some(paired)=paired else{return;};
                        let mut client=match paired{
                            Ok(c)=>c,
                            Err(e)=>{let _=updates.send(State::Failed(e));wake.wake();return}
                        };
                        if remember {
                            // Save only after the encrypted desktop hello succeeded. If the UI
                            // abandoned pairing before receiving its saved identity, delete it.
                            let saved=client.remember(crate::link_vault::save);
                            if let Err(Some(peer))=save_result.send(saved){let _=crate::link_vault::remove(&peer);}
                            wake.wake();
                        }
                        let mut current=Status::default();
                        let _=updates.send(State::WaitingStatus);wake.wake();
                        loop{
                            // Cancelling read_exact is only safe when dropping the whole client.
                            // Pause is drained between complete encrypted messages (host ticks while playing).
                            let event=tokio::select!{_=&mut cancelled=>{break},event=client.next()=>event};
                            match event{
                                Ok(Event::Status(status))=>{current=status;let _=updates.send(State::Connected(current));wake.wake();}
                                Ok(Event::Rejected)=>{let _=updates.send(State::Failed(LinkError::Refused));wake.wake();return;}
                                Ok(_)=>{},
                                Err(e)=>{let _=updates.send(State::Failed(e));wake.wake();return;}
                            }
                            if let Ok(command)=commands.try_recv(){
                                let result=match command {Control::Pause=>client.pause().await,Control::Volume(v)=>client.volume(v).await};
                                if let Err(e)=result{let _=updates.send(State::Failed(e));wake.wake();return;}
                            }
                        }
                        client.disconnect().await;
                        let _=updates.send(State::Ended);wake.wake();
                    });
                }
            }
        }
        ui.add_space(8.0);
        text(ui, tr!("mobile-link-revoke-note"));
    });
}
