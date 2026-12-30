//! Mobile launcher icon switches. The OS owns the actual selection.
use crate::appicon;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};

struct Job {
    id: &'static str,
    data: PathBuf,
    ctx: egui::Context,
}
static PENDING: Mutex<Option<Job>> = Mutex::new(None);
static RESULT: Mutex<Option<Result<&'static str, ()>>> = Mutex::new(None);
static INITIAL: OnceLock<()> = OnceLock::new();

pub fn catalog() -> impl Iterator<Item = &'static appicon::Variant> {
    std::iter::once(&appicon::MOBILE_PRIMARY).chain(appicon::ALL.iter()).chain(appicon::MOBILE_RETRO.iter())
}
pub fn note() -> &'static str {
    crate::tr!("mobile-icon-note")
}
pub fn failure_text() -> &'static str {
    crate::tr!("mobile-icon-change-failed")
}

pub fn busy() -> bool {
    PENDING.lock().unwrap().is_some()
}
pub fn poll() -> Option<Result<&'static str, ()>> {
    RESULT.lock().unwrap().take()
}
pub fn initial_current() -> Option<&'static str> {
    if INITIAL.set(()).is_ok() {
        current()
    } else {
        None
    }
}
pub fn current() -> Option<&'static str> {
    catalog()
        .nth(usize::try_from(native_current()).ok()?)
        .map(|v| v.id)
}
pub fn set(id: &'static str, data: &Path, ctx: &egui::Context) {
    let Some(index) = catalog().position(|v| v.id == id) else {
        return;
    };
    let mut pending = PENDING.lock().unwrap();
    if pending.is_some() {
        return;
    }
    *pending = Some(Job {
        id,
        data: data.to_owned(),
        ctx: ctx.clone(),
    });
    drop(pending);
    native_set(index as i32);
}
extern "C" fn finish(success: i32) {
    if let Some(job) = PENDING.lock().unwrap().take() {
        if success == 1 {
            appicon::save(&job.data, job.id);
        }
        *RESULT.lock().unwrap() = Some(if success == 1 { Ok(job.id) } else { Err(()) });
        job.ctx.request_repaint();
    }
}

#[cfg(target_os = "ios")]
unsafe extern "C" {
    fn ytm_current_icon() -> i32;
    fn ytm_set_icon(index: i32, callback: extern "C" fn(i32));
}
#[cfg(target_os = "ios")]
fn native_current() -> i32 {
    unsafe { ytm_current_icon() }
}
#[cfg(target_os = "ios")]
fn native_set(index: i32) {
    unsafe { ytm_set_icon(index, finish) }
}
#[cfg(target_os = "android")]
fn native_current() -> i32 {
    let mut index = -1;
    let _ = crate::android_insets::with_activity(|env, activity| {
        index = env
            .call_method(activity, "currentLauncherIcon", "()I", &[])?
            .i()?;
        Ok(())
    });
    index
}
#[cfg(target_os = "android")]
fn native_set(index: i32) {
    let mut success = false;
    let result = crate::android_insets::with_activity(|env, activity| {
        success = env
            .call_method(
                activity,
                "setLauncherIcon",
                "(I)Z",
                &[jni::objects::JValue::Int(index)],
            )?
            .z()?;
        Ok(())
    });
    finish(i32::from(result.is_ok() && success));
}
