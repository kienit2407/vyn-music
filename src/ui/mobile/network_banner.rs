//! A mobile connectivity status, independent of backend/service responses.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(super) enum Phase {
    #[default]
    Hidden,
    Offline,
    Restored,
}

const HOLD: f64 = 1.5;
const MOTION: f64 = 0.28;
pub(super) const HEIGHT: f32 = 40.0;
pub(super) fn reserved_height(safe_height: f32, amount: f32) -> f32 {
    (HEIGHT * amount.clamp(0.0,1.0)).min((safe_height - 80.0).max(0.0))
}

#[derive(Default)]
pub(in crate::ui) struct State {
    phase: Phase,
    since: f64,
    from: f32,
    retry: bool,
    available: bool,
    retired_refresh_load: Option<u64>,
}

impl State {
    pub(in crate::ui) fn offline(&self) -> bool {
        self.phase == Phase::Offline
    }

    pub(in crate::ui) fn available(&self) -> bool { self.available }

    pub(in crate::ui) fn set_available(&mut self, available: bool) {
        self.available = available;
    }

    pub(super) fn retire_refresh_load(&mut self, load: Option<u64>) {
        if load.is_some() { self.retired_refresh_load = load; }
    }
    pub(super) fn take_retired_failure(&mut self, load: u64) -> bool {
        if same_refresh_load(self.retired_refresh_load,load) {
            self.retired_refresh_load = None;
            true
        } else {
            false
        }
    }

    pub(in crate::ui) fn change(&mut self, restored: bool, now: f64) {
        if restored && !self.offline() || !restored && self.offline() {
            return;
        }
        self.from = self.fraction(now, false);
        self.phase = if restored { Phase::Restored } else { Phase::Offline };
        self.since = now;
        self.retry = restored;
    }

    fn fraction(&self, now: f64, reduced: bool) -> f32 {
        let age = (now - self.since).max(0.0);
        let ease = |x: f64| (1.0 - (1.0 - x.clamp(0.0, 1.0)).powi(3)) as f32;
        match self.phase {
            Phase::Hidden => 0.0,
            Phase::Offline if reduced => 1.0,
            Phase::Offline => self.from + (1.0 - self.from) * ease(age / MOTION),
            Phase::Restored if age < HOLD && reduced => 1.0,
            Phase::Restored if age < HOLD => self.from + (1.0 - self.from) * ease(age / MOTION),
            Phase::Restored if reduced => 0.0,
            Phase::Restored => 1.0 - ease((age - HOLD) / MOTION),
        }
    }

    pub(super) fn sample(&mut self, now: f64, reduced: bool) -> (Phase, f32, Option<f64>) {
        let age = (now - self.since).max(0.0);
        let fraction = self.fraction(now, reduced);
        let next = match self.phase {
            Phase::Offline if !reduced && age < MOTION => Some(0.0),
            Phase::Restored if !reduced && age < MOTION => Some(0.0),
            Phase::Restored if age < HOLD => Some(HOLD-age),
            Phase::Restored if !reduced && age < HOLD+MOTION => Some(0.0),
            Phase::Restored => { self.phase = Phase::Hidden; None },
            _ => None,
        };
        (self.phase, fraction, next)
    }

    pub(super) fn take_retry(&mut self, visible: bool) -> bool {
        visible && std::mem::take(&mut self.retry)
    }
}

pub(super) fn same_refresh_load(tag: Option<u64>, load: u64) -> bool {
    tag == Some(load)
}

pub(super) fn refresh_failure_left(since: f64, now: f64) -> f64 {
    (HOLD - (now-since).max(0.0)).max(0.0)
}

pub(super) fn retry_failed_catalog(pending: bool, failed: bool, service_offline: bool, eligible: bool) -> bool {
    eligible && failed && service_offline && !pending
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn startup_offline_and_flaps() {
        let mut s = State::default();
        assert_eq!(s.sample(0.0, false), (Phase::Hidden,0.0,None));
        s.change(true,1.0);
        assert!(!s.take_retry(true));
        s.change(false,2.0);
        assert!(s.offline());
        assert_eq!(s.sample(2.5,false), (Phase::Offline,1.0,None));
        s.change(true,3.0);
        assert!(!s.take_retry(false));
        assert!(s.take_retry(true));
        assert!(!s.take_retry(true));
        assert_eq!(s.sample(4.0,false).0, Phase::Restored);
        assert!(s.sample(4.6,false).1 < 1.0);
        s.change(false,4.7);
        assert!(s.offline());
        assert!(!s.take_retry(true));
        assert_eq!(s.sample(5.0,false), (Phase::Offline,1.0,None));
        s.change(true,6.0);
        assert_eq!(s.sample(7.6,false).0, Phase::Restored);
        assert_eq!(s.sample(8.0,false), (Phase::Hidden,0.0,None));
    }
    #[test]
    fn chrome_keeps_safe_top_and_dock_bounds() {
        for safe in [60.0, 80.0, 100.0, 320.0, 390.0, 440.0, 960.0] {
            for amount in [0.0,0.2,0.5,1.0] {
                let h = reserved_height(safe,amount);
                assert!(h >= 0.0 && h <= 40.0);
                assert!(safe-h >= safe.min(80.0));
                if safe >= 120.0 { assert_eq!(h,40.0*amount); }
            }
        }
    }
    #[test]
    fn only_exact_refresh_failures_are_consumed() {
        assert!(same_refresh_load(Some(7),7));
        assert!(!same_refresh_load(Some(8),7));
        assert!(!same_refresh_load(None,7));
        let mut s=State::default();
        s.retire_refresh_load(Some(7));
        assert!(!s.take_retired_failure(8));
        assert!(s.take_retired_failure(7));
        assert!(!s.take_retired_failure(7));
        s.retire_refresh_load(Some(9));
        s.retire_refresh_load(None);
        assert!(s.take_retired_failure(9));
    }
    #[test]
    fn refresh_failure_is_bounded() {
        assert_eq!(refresh_failure_left(2.0,2.0),1.5);
        assert_eq!(refresh_failure_left(2.0,3.0),0.5);
        assert_eq!(refresh_failure_left(2.0,4.0),0.0);
    }
    #[test]
    fn reduced_and_retry_guards() {
        let mut s = State::default();
        s.change(false,1.0);
        assert_eq!(s.sample(1.0,true), (Phase::Offline,1.0,None));
        s.change(true,2.0);
        assert_eq!(s.sample(2.0,true).1,1.0);
        assert_eq!(s.sample(4.0,true), (Phase::Hidden,0.0,None));
        for pending in [false,true] {
            for failed in [false,true] {
                for offline in [false,true] {
                    for eligible in [false,true] {
                        assert_eq!(retry_failed_catalog(pending,failed,offline,eligible),
                            !pending && failed && offline && eligible);
                    }
                }
            }
        }
    }
}
