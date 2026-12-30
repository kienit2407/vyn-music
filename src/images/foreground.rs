//! Texture aging follows real foreground time on iOS, not suspended wall time.
use std::time::{Duration, Instant};

#[derive(Default)]
pub(super) struct Clock {
    background_since: Option<Instant>,
    excluded: Duration,
}

impl Clock {
    pub(super) fn background(&mut self, background: bool, now: Instant) {
        if background {
            self.background_since.get_or_insert(now);
        } else if let Some(since) = self.background_since.take() {
            self.excluded = self
                .excluded
                .saturating_add(now.saturating_duration_since(since));
        }
    }

    pub(super) fn now(&self, wall: Instant) -> Instant {
        // Excluded time is always bounded by elapsed process time. A duplicate
        // notification is harmless, including a foreground notification at launch.
        let wall = self.background_since.unwrap_or(wall);
        wall.checked_sub(self.excluded).unwrap_or(wall)
    }
}

#[cfg(target_os = "ios")]
static CLOCK: std::sync::Mutex<Clock> = std::sync::Mutex::new(Clock {
    background_since: None,
    excluded: Duration::ZERO,
});

#[cfg(target_os = "ios")]
#[unsafe(no_mangle)]
pub extern "C" fn vyn_cover_background(background: i32) {
    let mut clock = CLOCK.lock().unwrap_or_else(|e| e.into_inner());
    clock.background(background != 0, Instant::now());
}

#[cfg(target_os = "ios")]
pub(super) fn now() -> Instant {
    let clock = CLOCK.lock().unwrap_or_else(|e| e.into_inner());
    clock.now(Instant::now())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_real_background_intervals_are_excluded() {
        let origin = Instant::now();
        let at = |s| origin + Duration::from_secs(s);
        let mut clock = Clock::default();
        clock.background(false, at(0));
        assert_eq!(clock.now(at(10)), at(10));
        // A duplicate notification must not shorten the excluded interval.
        clock.background(true, at(10));
        clock.background(true, at(12));
        assert_eq!(clock.now(at(610)), at(10));
        clock.background(false, at(730));
        clock.background(false, at(731));
        assert_eq!(clock.now(at(730)), at(10));
        assert_eq!(clock.now(at(750)), at(30));
        // Another trip to the background adds, rather than replaces, its duration.
        clock.background(true, at(750));
        clock.background(false, at(1350));
        assert_eq!(clock.now(at(1355)), at(35));
        // A fresh process starts with no excluded time or persisted textures.
        assert_eq!(Clock::default().now(at(1355)), at(1355));
    }
}
