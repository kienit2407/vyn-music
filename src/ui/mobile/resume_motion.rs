//! Startup resume prompt motion only; the user's decision is dispatched at
//! the first press, independent of this retained noninteractive visual.
#[derive(Clone, Copy)]
pub(super) struct Motion {
    opened: f64,
    last_pass: u64,
    exit: Option<(f64, f32)>,
}
impl Motion {
    pub(super) fn new(now: f64, pass: u64) -> Self {
        Self {
            opened: now,
            last_pass: pass,
            exit: None,
        }
    }
    pub(super) fn visit(&mut self, now: f64, pass: u64) -> bool {
        if pass > self.last_pass.saturating_add(1) || now < self.opened {
            return false;
        }
        self.last_pass = pass;
        true
    }
    pub(super) fn closing(&self) -> bool {
        self.exit.is_some()
    }
    /// Progress None means the retained exit has completed (or motion is Off).
    pub(super) fn progress(&self, now: f64, enter: f64, exit: f64, animated: bool) -> Option<f32> {
        if let Some((at, from)) = self.exit {
            if !animated {
                return None;
            }
            let t = ((now - at) / exit.max(0.001)).clamp(0.0, 1.0) as f32;
            (t < 1.0 && from > 0.0).then_some(from * (1.0 - t * t * (3.0 - 2.0 * t)))
        } else {
            let t = ((now - self.opened) / enter.max(0.001)).clamp(0.0, 1.0) as f32;
            Some(if animated {
                1.0 - (1.0 - t).powi(3)
            } else {
                1.0
            })
        }
    }
    /// First dismissal wins; this never decides what playback action to run.
    pub(super) fn close(&mut self, now: f64, progress: f32) -> bool {
        if self.exit.is_some() {
            return false;
        }
        self.exit = Some((now, progress.clamp(0.0, 1.0)));
        true
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn one_decision_and_continuous_exit() {
        let mut m = Motion::new(1.0, 10);
        assert_eq!(m.progress(1.0, 0.22, 0.14, true), Some(0.0));
        let p = m.progress(1.11, 0.22, 0.14, true).unwrap();
        assert!(p > 0.0 && p < 1.0);
        assert!(m.close(1.11, p));
        assert!(!m.close(1.12, 1.0));
        assert!(m.closing());
        assert_eq!(m.progress(1.11, 0.22, 0.14, true), Some(p));
        assert!(m.progress(1.18, 0.22, 0.14, true).unwrap() < p);
        assert_eq!(m.progress(1.26, 0.22, 0.14, true), None);
    }
    #[test]
    fn motion_off_and_abandoned_visits() {
        let mut m = Motion::new(1.0, 10);
        assert_eq!(m.progress(1.0, 0.22, 0.14, false), Some(1.0));
        assert!(m.visit(1.1, 11));
        assert!(m.close(1.1, 1.0));
        assert_eq!(m.progress(1.1, 0.22, 0.14, false), None);
        assert!(!m.visit(1.2, 15));
    }
}
