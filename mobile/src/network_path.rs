//! Native default-network path status, not an Internet/service probe.
//! Latest snapshot wins. Only the visible UI announces stable changes.
use std::time::{Duration, Instant};

const SETTLE: Duration = Duration::from_millis(650);

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
enum PathStatus {
    #[default]
    Unknown,
    Unavailable,
    Available,
}

impl PathStatus {
    fn from_native(status: i32) -> Self {
        match status {
            1 => Self::Unavailable,
            2 => Self::Available,
            _ => Self::Unknown,
        }
    }
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
struct Signal {
    status: PathStatus,
    revision: u64,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Notice {
    Offline,
    Restored,
}

#[derive(Debug, Default, PartialEq, Eq)]
pub(super) struct Update {
    pub notice: Option<Notice>,
    pub wait: Option<Duration>,
}

#[derive(Default)]
pub(super) struct Debouncer {
    candidate: Option<(Signal, Instant)>,
    // Last status actually acknowledged by the visible app. Never replay a
    // sequence of changes that happened behind another app or the splash.
    delivered: Option<PathStatus>,
}

impl Debouncer {
    fn observe(&mut self, signal: Signal, now: Instant, visible: bool) -> Update {
        if signal.status == PathStatus::Unknown {
            self.candidate = None;
            return Update::default();
        }
        // Revision also catches a brief Unknown/other path between UI frames.
        if self.candidate.is_none_or(|(old, _)| old != signal) {
            self.candidate = Some((signal, now));
        }
        if !visible || self.delivered == Some(signal.status) {
            return Update::default();
        }
        let since = self.candidate.unwrap().1;
        let left = SETTLE.saturating_sub(now.saturating_duration_since(since));
        if !left.is_zero() {
            return Update {
                notice: None,
                wait: Some(left),
            };
        }
        let notice = match (self.delivered, signal.status) {
            (_, PathStatus::Unavailable) => Some(Notice::Offline),
            (Some(PathStatus::Unavailable), PathStatus::Available) => Some(Notice::Restored),
            _ => None, // Initial known available is a silent baseline.
        };
        self.delivered = Some(signal.status);
        Update { notice, wait: None }
    }

    // Unknown/resume and transient loss never authorize a gesture request.
    fn available_at(&self, now: Instant) -> bool {
        self.delivered == Some(PathStatus::Available)
            && self.candidate.is_some_and(|(signal, since)| signal.status == PathStatus::Available
                && now.saturating_duration_since(since) >= SETTLE)
    }

    pub(super) fn available(&self) -> bool {
        self.available_at(Instant::now())
    }

    #[cfg(any(target_os = "android", target_os = "ios"))]
    pub(super) fn poll(&mut self, visible: bool) -> Update {
        let signal = *LATEST.lock().unwrap_or_else(|e| e.into_inner());
        let now = Instant::now();
        let mut update = self.observe(signal, now, visible);
        // A resumed path can be the same as the last delivered baseline;
        // wait for its fresh stable sample before enabling pull-to-refresh.
        if visible && update.wait.is_none() && signal.status == PathStatus::Available
            && !self.available_at(now)
            && let Some((_, since)) = self.candidate
        {
            let left = SETTLE.saturating_sub(now.saturating_duration_since(since));
            if !left.is_zero() { update.wait = Some(left); }
        }
        update
    }
}

#[cfg(any(target_os = "android", target_os = "ios"))]
use std::sync::Mutex;

#[cfg(any(target_os = "android", target_os = "ios"))]
static LATEST: Mutex<Signal> = Mutex::new(Signal {
    status: PathStatus::Unknown,
    revision: 0,
});
#[cfg(any(target_os = "android", target_os = "ios"))]
static CONTEXT: Mutex<Option<egui::Context>> = Mutex::new(None);
// Audio's one-shot handoff gate must not take a lock or depend on the banner's debounce.
#[cfg(any(target_os = "android", target_os = "ios"))]
static RAW_OFFLINE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
#[cfg(any(target_os = "android", target_os = "ios"))]
pub(crate) fn offline_now()->bool {RAW_OFFLINE.load(std::sync::atomic::Ordering::Acquire)}

#[cfg(any(target_os = "android", target_os = "ios"))]
pub(super) fn listen(ctx: &egui::Context) {
    *CONTEXT.lock().unwrap_or_else(|e| e.into_inner()) = Some(ctx.clone());
}

#[cfg(any(target_os = "android", target_os = "ios"))]
fn receive(raw: i32) {
    let status = PathStatus::from_native(raw);
    {
        RAW_OFFLINE.store(status==PathStatus::Unavailable,std::sync::atomic::Ordering::Release);
        let mut latest = LATEST.lock().unwrap_or_else(|e| e.into_inner());
        // Wi-Fi/cellular handoff with the same reachable path is not a transition.
        if latest.status == status {
            return;
        }
        latest.status = status;
        latest.revision = latest.revision.wrapping_add(1);
    }
    let ctx = CONTEXT.lock().unwrap_or_else(|e| e.into_inner()).clone();
    if let Some(ctx) = ctx {
        ctx.request_repaint();
    }
}

#[cfg(target_os = "ios")]
#[unsafe(no_mangle)]
extern "C" fn vyn_network_path(status: i32) {
    receive(status);
}

#[cfg(target_os = "android")]
#[unsafe(no_mangle)]
extern "system" fn Java_dev_ytmrs_mobile_PlayerActivity_nativeNetworkPath(
    _: jni::JNIEnv,
    _: jni::objects::JClass,
    status: jni::sys::jint,
) {
    receive(status);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sig(status: PathStatus, revision: u64) -> Signal {
        Signal { status, revision }
    }

    #[test]
    fn initial_online_silent_then_loss_and_recovery_once() {
        let mut d = Debouncer::default();
        let start = Instant::now();
        let at = |ms| start + Duration::from_millis(ms);
        let on = sig(PathStatus::Available, 1);
        let off = sig(PathStatus::Unavailable, 2);
        assert_eq!(d.observe(on, at(0), true).wait, Some(SETTLE));
        assert_eq!(d.observe(on, at(650), true), Update::default());
        assert_eq!(d.observe(off, at(700), true).wait, Some(SETTLE));
        assert_eq!(d.observe(off, at(1349), true).notice, None);
        assert_eq!(d.observe(off, at(1350), true).notice, Some(Notice::Offline));
        assert_eq!(d.observe(off, at(3000), true), Update::default());
        let on = sig(PathStatus::Available, 3);
        assert_eq!(d.observe(on, at(3100), true).wait, Some(SETTLE));
        assert_eq!(d.observe(on, at(3750), true).notice, Some(Notice::Restored));
        assert_eq!(d.observe(on, at(5000), true), Update::default());
    }

    #[test]
    fn short_flaps_and_unknown_do_not_announce_or_reconnect() {
        let mut d = Debouncer::default();
        let start = Instant::now();
        let at = |ms| start + Duration::from_millis(ms);
        let on = sig(PathStatus::Available, 1);
        let _ = d.observe(on, at(0), true);
        let _ = d.observe(on, at(650), true);
        let _ = d.observe(sig(PathStatus::Unavailable, 2), at(700), true);
        assert_eq!(
            d.observe(sig(PathStatus::Available, 3), at(1000), true),
            Update::default()
        );
        let off = sig(PathStatus::Unavailable, 4);
        let _ = d.observe(off, at(1100), true);
        assert_eq!(
            d.observe(sig(PathStatus::Unknown, 5), at(1600), true),
            Update::default()
        );
        let off = sig(PathStatus::Unavailable, 6);
        assert_eq!(d.observe(off, at(1800), true).wait, Some(SETTLE));
        assert_eq!(d.observe(off, at(2450), true).notice, Some(Notice::Offline));
        assert_eq!(
            d.observe(sig(PathStatus::Unknown, 7), at(9000), true)
                .notice,
            None
        );
        assert_eq!(d.observe(off, at(10000), true), Update::default());
        assert_eq!(PathStatus::from_native(-1), PathStatus::Unknown);
    }

    #[test]
    fn initial_offline_is_deferred_until_splash_or_background_has_ended() {
        let mut d = Debouncer::default();
        let start = Instant::now();
        let at = |ms| start + Duration::from_millis(ms);
        let unknown = sig(PathStatus::Unknown, 0);
        let off = sig(PathStatus::Unavailable, 1);
        assert_eq!(d.observe(unknown, at(0), true), Update::default());
        assert_eq!(d.observe(off, at(5), false), Update::default());
        assert_eq!(d.observe(off, at(3000), false), Update::default());
        assert_eq!(d.observe(off, at(3100), true).notice, Some(Notice::Offline));
        assert_eq!(d.observe(off, at(4000), true), Update::default());
    }

    #[test]
    fn resume_coalesces_previous_changes_and_resets_on_fresh_snapshot() {
        let mut d = Debouncer::default();
        let start = Instant::now();
        let at = |ms| start + Duration::from_millis(ms);
        let on = sig(PathStatus::Available, 1);
        let _ = d.observe(on, at(0), true);
        let _ = d.observe(on, at(650), true);
        // A whole offline/online cycle outside the visible app is not replayed.
        let _ = d.observe(sig(PathStatus::Unavailable, 2), at(1000), false);
        let _ = d.observe(sig(PathStatus::Available, 3), at(3000), false);
        let _ = d.observe(sig(PathStatus::Unknown, 4), at(3500), false);
        assert_eq!(
            d.observe(sig(PathStatus::Available, 5), at(4000), true),
            Update::default()
        );
        // A path changed while suspended and the resumed snapshot is fresh.
        let off = sig(PathStatus::Unavailable, 6);
        let _ = d.observe(off, at(5000), false);
        let off = sig(PathStatus::Unavailable, 8); // missed Unknown revision 7
        assert_eq!(d.observe(off, at(10000), true).wait, Some(SETTLE));
        assert_eq!(
            d.observe(off, at(10650), true).notice,
            Some(Notice::Offline)
        );
        let _ = d.observe(sig(PathStatus::Unknown, 9), at(11000), false);
        let on = sig(PathStatus::Available, 10);
        assert_eq!(d.observe(on, at(20000), true).wait, Some(SETTLE));
        assert_eq!(
            d.observe(on, at(20650), true).notice,
            Some(Notice::Restored)
        );
    }
}
