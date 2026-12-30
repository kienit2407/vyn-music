//! Permission is requested only by the recognition action. Don't pause playback
//! or start the recognition timeout while a system prompt is on screen.
use std::sync::atomic::{AtomicU8, Ordering};
use std::{sync::Mutex, time::{Duration, Instant}};
use egui::{Event, TouchPhase};

const SETTLE: Duration = Duration::from_millis(180);
const REQUEST_TIMEOUT: Duration = Duration::from_secs(90);
const LOST_CONTACT_TIMEOUT: Duration = Duration::from_secs(8);
const READY_GRANTED: u8 = 4;
const READY_DENIED: u8 = 5;

/// Native permission completion and gesture completion are separate events.
/// Keep the entire originating/dismissal gesture quarantined before recognition
/// resumes or denial is shown. A new physical tap after the quiet frame works.
#[derive(Default)]
struct Guard {
    requested_at: Option<Instant>,
    generation:u64,
    resolved_at: Option<Instant>,
    last_contact_event: Option<Instant>,
    last_raw_focused: Option<bool>,
    // An expired native request must finish before another recognition can
    // start; an old grant must never initiate microphone capture.
    abandoned: bool,
    pointer: bool,
    contacts: Vec<(egui::TouchDeviceId, egui::TouchId)>,
    // After quarantine, no orphan release may be interpreted as a new click.
    reject_orphan: bool,
}
static GUARD: Mutex<Guard> = Mutex::new(Guard {
    requested_at: None, generation:0, resolved_at: None, last_contact_event: None, last_raw_focused: None,
    abandoned: false, pointer: false, contacts: Vec::new(), reject_orphan: false,
});

/// UIKit foreground is authoritative on iOS. A permission alert may
/// change key-window focus without a matching focus event on its return.
fn foreground(raw_focused: bool, native_foreground: Option<bool>) -> bool {
    native_foreground.unwrap_or(raw_focused)
}
fn permission_foreground(raw_focused:bool)->bool {
    #[cfg(target_os = "ios")]
    {
        unsafe extern "C" { fn ytm_microphone_foreground()->i32; }
        foreground(raw_focused,Some(unsafe{ytm_microphone_foreground()}==1))
    }
    #[cfg(not(target_os = "ios"))]
    { foreground(raw_focused,None) }
}
fn safe_release(focused: bool, contact: bool, input: bool, settled: bool) -> bool {
    focused && !contact && !input && settled
}

fn ready_state(state: u8, focused: bool, contact: bool, input: bool, settled: bool) -> u8 {
    if safe_release(focused, contact, input, settled) {
        match state { GRANTED => READY_GRANTED, DENIED => READY_DENIED, _ => state }
    } else { state }
}

#[derive(Clone, Copy)]
enum ContactEvent { Down, Orphan, Other }
fn accepts_after_prompt(fresh: &mut bool, event: ContactEvent) -> bool {
    match event {
        ContactEvent::Down => { *fresh = true; true }
        ContactEvent::Orphan => *fresh,
        ContactEvent::Other => true,
    }
}

pub fn pending() -> bool {
    STATE.load(Ordering::Acquire) != IDLE
}

/// Called before any mobile back/seek/scroll/widget processing. During the
/// system sheet, wipe raw input, not just one widget response.
pub fn quarantine(ctx: &egui::Context, raw: &mut egui::RawInput) -> bool {
    let mut gate = GUARD.lock().unwrap();
    let mut state = STATE.load(Ordering::Acquire);
    let focused=if state==IDLE {raw.focused}else{permission_foreground(raw.focused)};
    if state == WAITING && focused
        && gate.requested_at.is_some_and(|at| at.elapsed() >= REQUEST_TIMEOUT) {
        // The permission request exceeded its bounded lifetime. Ignore its
        // eventual callback; only an explicit subsequent request may listen.
        gate.abandoned = true;
        STATE.store(DENIED, Ordering::Release);
        state = DENIED;
    }
    if state == IDLE {
        if gate.reject_orphan {
            // Winit may deliver a delayed release/cancel after the native view
            // disappears; only a new physical press starts a valid gesture.
            let mut fresh = false;
            raw.events.retain(|event| {
                accepts_after_prompt(&mut fresh, match event {
                    Event::PointerButton { pressed: true, .. }
                    | Event::Touch { phase: TouchPhase::Start, .. } => ContactEvent::Down,
                    Event::PointerButton { pressed: false, .. }
                    | Event::Touch { phase: TouchPhase::End | TouchPhase::Cancel, .. }
                    | Event::Touch { phase: TouchPhase::Move, .. } => ContactEvent::Orphan,
                    _ => ContactEvent::Other,
                })
            });
            if fresh { gate.reject_orphan = false; }
        }
        return false;
    }
    let lost_key_focus=gate.last_raw_focused==Some(true)&&!raw.focused;
    gate.last_raw_focused=Some(raw.focused);
    if !focused || lost_key_focus {
        // Native focus loss can swallow the matching Up; reset at the loss,
        // not every frame when an iOS key-window flag stays stale. Contacts
        // received while active still have to finish before the quiet frame.
        gate.pointer=false;
        gate.contacts.clear();
    }
    let mut pointer_input = false;
    for e in &raw.events {
        match e {
            Event::PointerButton { pressed, .. } => {
                gate.pointer = *pressed;
                pointer_input = true;
            }
            Event::PointerMoved(_) | Event::MouseWheel { .. } => { pointer_input = true; }
            Event::PointerGone => { gate.pointer = false; }
            Event::Touch { device_id, id, phase, .. } => {
                pointer_input = true;
                let contact = (*device_id, *id);
                match phase {
                    TouchPhase::Start => if !gate.contacts.contains(&contact) { gate.contacts.push(contact); },
                    TouchPhase::End | TouchPhase::Cancel => gate.contacts.retain(|c| *c != contact),
                    TouchPhase::Move => {},
                }
            }
            _ => {},
        }
    }
    if pointer_input { gate.last_contact_event = Some(Instant::now()); }
    if matches!(state, GRANTED | DENIED) {
        let start = *gate.resolved_at.get_or_insert_with(Instant::now);
        // A system view can take focus mid-touch and swallow Up/Cancel.
        // Recover if no contact events arrive for a long bounded interval;
        // any orphan release is still rejected after the quiet frame.
        if focused && !pointer_input
            && gate.last_contact_event.unwrap_or(start).elapsed() >= LOST_CONTACT_TIMEOUT {
            gate.pointer = false;
            gate.contacts.clear();
        }
        let ready = ready_state(state, focused, gate.pointer || !gate.contacts.is_empty(),
            pointer_input, start.elapsed() >= SETTLE);
        if ready != state {
            // This exact frame is still input-free. Only its logic pass may
            // acknowledge the native result, never a frame processing Up.
            gate.reject_orphan = true;
            let _ = STATE.compare_exchange(state, ready, Ordering::AcqRel, Ordering::Acquire);
        }
    }
    raw.events.clear();
    raw.events.push(Event::PointerGone);
    ctx.request_repaint_after(Duration::from_millis(30));
    true
}


const IDLE: u8 = 0;
const WAITING: u8 = 1;
const GRANTED: u8 = 2;
const DENIED: u8 = 3;
static STATE: AtomicU8 = AtomicU8::new(IDLE);

pub fn request() -> bool {
    #[cfg(target_os = "ios")]
    let generation;
    {
        let mut gate = GUARD.lock().unwrap();
        if gate.abandoned || STATE
            .compare_exchange(IDLE, WAITING, Ordering::AcqRel, Ordering::Acquire)
            .is_err() { return false; }
        *gate = Guard { requested_at: Some(Instant::now()), ..Guard::default() };
        #[cfg(target_os = "ios")]
        {
            static NEXT:std::sync::atomic::AtomicU64=std::sync::atomic::AtomicU64::new(0);
            generation=NEXT.fetch_add(1,Ordering::Relaxed).wrapping_add(1);
            gate.generation=generation;
        }
    }
    #[cfg(target_os = "ios")]
    {
        use std::ffi::{c_char, CString};
        unsafe extern "C" {
            fn ytm_microphone(generation:u64,done:extern "C" fn(u64,i32),
                title:*const c_char,message:*const c_char,settings:*const c_char,cancel:*const c_char);
        }
        let labels = [crate::tr!("mobile-microphone-permission-title"),
            crate::tr!("mobile-microphone-denied"), crate::tr!("mobile-settings-open"),
            crate::tr!("mobile-microphone-later")].map(|text| CString::new(text).unwrap_or_default());
        // Native copies the strings before dispatching onto the main queue.
        unsafe { ytm_microphone(generation,done_ios,labels[0].as_ptr(),labels[1].as_ptr(),
            labels[2].as_ptr(),labels[3].as_ptr()) }
    }
    #[cfg(target_os = "android")]
    if crate::android_insets::with_activity(|env, activity| {
        env.call_method(activity, "microphone", "()V", &[])?;
        Ok(())
    })
    .is_err()
    {
        done(0);
    }
    true
}

#[cfg(target_os = "ios")]
extern "C" fn done_ios(generation:u64,granted:i32){ done_if_current(Some(generation),granted); }
extern "C" fn done(granted:i32){done_if_current(None,granted);}
fn done_if_current(generation:Option<u64>,granted:i32) {
    let mut gate = GUARD.lock().unwrap();
    if generation.is_some_and(|id|id!=gate.generation){return;}
    if gate.abandoned {
        // Late result after timeout: never listen. Re-arm dismissal quarantine
        // if UI was already idle when the native sheet finally closed.
        gate.abandoned = false;
        gate.resolved_at = None;
        STATE.store(DENIED, Ordering::Release);
        return;
    }
    let _ = STATE.compare_exchange(
        WAITING,
        if granted == 1 { GRANTED } else { DENIED },
        Ordering::AcqRel,
        Ordering::Acquire,
    );
}

#[cfg(target_os = "android")]
#[unsafe(no_mangle)]
extern "system" fn Java_dev_ytmrs_mobile_PlayerActivity_microphoneDone(
    _: jni::JNIEnv,
    _: jni::objects::JClass,
    granted: i32,
) {
    done(granted);
}

pub fn take(ctx: &egui::Context) -> Option<bool> {
    match STATE.load(Ordering::Acquire) {
        WAITING | GRANTED | DENIED => {
            ctx.request_repaint_after(Duration::from_millis(30));
            None
        }
        READY_GRANTED | READY_DENIED => {
            #[cfg(target_os = "ios")]
            if !permission_foreground(true) {
                let mut gate=GUARD.lock().unwrap();
                let state=STATE.load(Ordering::Acquire);
                if matches!(state,READY_GRANTED|READY_DENIED) {
                    gate.resolved_at=None;
                    STATE.store(if state==READY_GRANTED{GRANTED}else{DENIED},Ordering::Release);
                }
                ctx.request_repaint_after(Duration::from_millis(30));
                return None;
            }
            Some(STATE.swap(IDLE, Ordering::AcqRel)==READY_GRANTED)
        },
        _ => None,
    }
}

// Switching to play-and-record can change the output route. Restore the
// playback-only category on cancellation, stream errors and normal completion.
#[cfg(target_os = "ios")]
pub struct Session(std::sync::MutexGuard<'static, ()>);
#[cfg(target_os = "ios")]
#[derive(Debug,Clone,Copy)]
pub enum SessionError {Route,Permission,Setup,Unsettled}
#[cfg(target_os = "ios")]
static RECORDING_ACTIVE:std::sync::atomic::AtomicBool=std::sync::atomic::AtomicBool::new(false);
#[cfg(target_os = "ios")]
pub fn recording_active()->bool { RECORDING_ACTIVE.load(Ordering::Acquire) }

#[cfg(target_os = "ios")]
unsafe extern "C" {
    fn ytm_recording(enabled: i32) -> i32;
    fn ytm_recording_ready()->i32;
}

#[cfg(target_os = "ios")]
impl Session {
    pub fn begin(stop:&std::sync::atomic::AtomicBool)->Result<Option<Self>,SessionError> {
        static LOCK:std::sync::Mutex<()>=std::sync::Mutex::new(());
        let guard=LOCK.lock().map_err(|_|SessionError::Setup)?;
        // A previous capture can still be restoring its route when a new tap
        // arrives. A canceled waiter must never configure or open the mic.
        if stop.load(Ordering::Acquire) {return Ok(None);}
        RECORDING_ACTIVE.store(true,Ordering::Release);
        if let Err(e)=Self::ready_result(unsafe{ytm_recording(1)}) {
            RECORDING_ACTIVE.store(false,Ordering::Release);
            return Err(e);
        }
        Ok(Some(Self(guard)))
    }
    fn ready_result(value:i32)->Result<(),SessionError>{
        match value {
            1=>Ok(()),
            -1=>Err(SessionError::Route),
            -2=>Err(SessionError::Permission),
            _=>Err(SessionError::Setup),
        }
    }
    /// Wait for a real native route quiet period, not an unbounded fixed delay.
    /// A pending route is 0; permission/setup/no-input remain distinct errors.
    pub fn wait_ready(&self,stop:&std::sync::atomic::AtomicBool)->Result<bool,SessionError>{
        let start=Instant::now();
        loop {
            if stop.load(Ordering::Acquire){return Ok(false);}
            let result=unsafe{ytm_recording_ready()};
            if result!=0 {Self::ready_result(result)?;return Ok(!stop.load(Ordering::Acquire));}
            if start.elapsed()>=Duration::from_millis(850){return Err(SessionError::Unsettled);}
            std::thread::sleep(Duration::from_millis(20));
        }
    }
}
#[cfg(target_os = "ios")]
impl Drop for Session {
    fn drop(&mut self) {
        unsafe { ytm_recording(0); }
        RECORDING_ACTIVE.store(false,Ordering::Release);
    }
}


#[cfg(test)]
#[test]
fn microphone_quarantine_requires_focus_released_contact_and_quiet_settled_frame() {
    assert!(!safe_release(false, false, false, true));
    assert!(!safe_release(true, true, false, true));
    assert!(!safe_release(true, false, true, true));
    assert!(!safe_release(true, false, false, false));
    assert!(safe_release(true, false, false, true));
    assert_eq!(ready_state(WAITING, true, false, false, true), WAITING);
    assert_eq!(ready_state(DENIED, true, false, true, true), DENIED);
    assert_eq!(ready_state(DENIED, true, false, false, true), READY_DENIED);
    assert_eq!(ready_state(GRANTED, true, true, false, true), GRANTED);
    assert_eq!(ready_state(GRANTED, true, false, false, true), READY_GRANTED);
    assert_eq!(ready_state(IDLE, true, false, false, true), IDLE);
}


#[cfg(test)]
#[test]
fn stale_up_and_move_are_dropped_but_a_new_tap_passes() {
    let mut fresh = false;
    assert!(!accepts_after_prompt(&mut fresh, ContactEvent::Orphan));
    assert!(accepts_after_prompt(&mut fresh, ContactEvent::Other));
    assert!(!accepts_after_prompt(&mut fresh, ContactEvent::Orphan));
    assert!(accepts_after_prompt(&mut fresh, ContactEvent::Down));
    assert!(accepts_after_prompt(&mut fresh, ContactEvent::Orphan));
}

#[cfg(test)]
#[test]
fn ios_permission_foreground_does_not_depend_on_stale_window_focus() {
    assert!(foreground(false,Some(true)));
    assert!(!foreground(true,Some(false)));
    assert!(foreground(true,None));
    assert!(!foreground(false,None));
    assert_eq!(ready_state(GRANTED,foreground(false,Some(true)),false,false,true),READY_GRANTED);
    assert_eq!(ready_state(GRANTED,foreground(true,Some(false)),false,false,true),GRANTED);
    assert_eq!(ready_state(GRANTED,foreground(false,Some(true)),true,false,true),GRANTED);
    assert_eq!(ready_state(DENIED,foreground(false,Some(true)),false,true,true),DENIED);
}
