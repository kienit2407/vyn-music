//! Android system Back is routed through the UI thread. No callback is registered at root.
use std::sync::{Mutex, atomic::{AtomicBool, Ordering}};

use egui::Context;
use jni::objects::JValue;

static CONTEXT: Mutex<Option<Context>> = Mutex::new(None);
static REQUESTED: AtomicBool = AtomicBool::new(false);

pub fn listen(ctx: &Context, enabled: bool) {
    let mut current = CONTEXT.lock().unwrap_or_else(|e| e.into_inner());
    if current.as_ref() == enabled.then_some(ctx) {
        return;
    }
    let result = crate::android_insets::with_activity(|env, a| {
        env.call_method(a, "listenForBack", "(Z)V", &[JValue::Bool(enabled.into())])?;
        Ok(())
    });
    if result.is_ok() {
        *current = enabled.then(|| ctx.clone());
    }
}

pub fn clear() {
    REQUESTED.store(false, Ordering::Relaxed);
    CONTEXT.lock().unwrap_or_else(|e| e.into_inner()).take();
}

pub fn take() -> bool {
    REQUESTED.swap(false, Ordering::Relaxed)
}

pub fn background() {
    // Legacy winit consumes the hardware BACK even at root. Keep the task and playback alive.
    let _ = crate::android_insets::with_activity(|env, a| {
        env.call_method(a, "moveTaskToBack", "(Z)Z", &[JValue::Bool(true.into())])?;
        Ok(())
    });
}

#[unsafe(no_mangle)]
extern "system" fn Java_dev_ytmrs_mobile_PlayerActivity_backRequested(
    _: jni::JNIEnv,
    _: jni::objects::JClass,
) {
    let ctx = CONTEXT.lock().unwrap_or_else(|e| e.into_inner()).clone();
    if let Some(ctx) = ctx {
        REQUESTED.store(true, Ordering::Relaxed);
        ctx.request_repaint();
    }
}
