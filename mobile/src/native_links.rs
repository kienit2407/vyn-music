//! Cold and warm native route delivery. Latest navigation wins; no link is played.
pub(crate) use crate::native_link_route::Route;
use crate::native_link_route::parse;
use std::sync::Mutex;

static PENDING: Mutex<Option<Route>> = Mutex::new(None);
static CONTEXT: Mutex<Option<egui::Context>> = Mutex::new(None);

pub(crate) fn listen(ctx: &egui::Context) {
    *CONTEXT.lock().unwrap_or_else(|e| e.into_inner()) = Some(ctx.clone());
}

pub(crate) fn take() -> Option<Route> {
    PENDING.lock().unwrap_or_else(|e| e.into_inner()).take()
}

fn receive(url: &str) -> bool {
    let Some(route) = parse(url) else {
        return false;
    };
    *PENDING.lock().unwrap_or_else(|e| e.into_inner()) = Some(route);
    let ctx = CONTEXT.lock().unwrap_or_else(|e| e.into_inner()).clone();
    if let Some(ctx) = ctx {
        ctx.request_repaint();
    }
    true
}

#[cfg(target_os = "android")]
#[unsafe(no_mangle)]
extern "system" fn Java_dev_ytmrs_mobile_PlayerActivity_routeReceived(
    mut env: jni::JNIEnv,
    _: jni::objects::JClass,
    url: jni::objects::JString,
) {
    if let Ok(value) = env.get_string(&url) {
        let value: String = value.into();
        receive(&value);
    }
}

#[cfg(target_os = "ios")]
#[unsafe(no_mangle)]
extern "C" fn vyn_receive_url(bytes: *const u8, len: usize) -> i32 {
    if bytes.is_null() || len == 0 || len > 64 {
        return 0;
    }
    // SAFETY: Bridge.m passes NSData's live byte buffer and exact length,
    // valid for this synchronous call. No pointer is retained.
    let bytes = unsafe { std::slice::from_raw_parts(bytes, len) };
    std::str::from_utf8(bytes).is_ok_and(receive) as i32
}

#[cfg(test)]
mod tests {
    use super::{Route, receive, take};
    #[test]
    fn latest_valid_native_route_wins_and_unknown_links_do_not_replace_it() {
        let _ = take();
        assert!(receive("vyn://home"));
        assert!(receive("vyn://library/downloads"));
        assert!(!receive("vyn://library/downloads?play=1"));
        assert_eq!(take(), Some(Route::Downloads));
        assert_eq!(take(), None);
    }
}
