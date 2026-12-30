//! Retain one confirmation's decision while it fades out. No action runs until
//! the card has finished, and the first decision wins.
#[derive(Clone, Copy)]
pub(super) struct Motion {
    opened: f64,
    last_pass: u64,
    closing: Option<(f64, f32, bool)>,
}
#[derive(Clone, Copy)]
pub(super) struct Frame {
    pub progress: f32,
    pub closing: bool,
    pub done: Option<bool>,
}
impl Motion {
    pub fn new(now: f64, pass: u64) -> Self {
        Self {
            opened: now,
            last_pass: pass,
            closing: None,
        }
    }
    pub fn visit(&mut self, now: f64, pass: u64) {
        if pass > self.last_pass.saturating_add(1) || now < self.opened {
            *self = Self::new(now, pass);
        }
        self.last_pass = pass;
    }
    pub fn sample(&self, now: f64, enter: f64, exit: f64, animate: bool) -> Frame {
        if let Some((at, from, answer)) = self.closing {
            let t = ((now - at) / exit.max(0.001)).clamp(0.0, 1.0) as f32;
            let done = !animate || t >= 1.0 || from <= 0.0;
            Frame {
                progress: if done {
                    0.0
                } else {
                    from * (1.0 - t * t * (3.0 - 2.0 * t))
                },
                closing: true,
                done: done.then_some(answer),
            }
        } else {
            let t = ((now - self.opened) / enter.max(0.001)).clamp(0.0, 1.0) as f32;
            Frame {
                progress: if animate {
                    1.0 - (1.0 - t).powi(3)
                } else {
                    1.0
                },
                closing: false,
                done: None,
            }
        }
    }
    pub fn close(&mut self, now: f64, progress: f32, answer: bool) {
        if self.closing.is_none() {
            self.closing = Some((now, progress.clamp(0.0, 1.0), answer));
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn entry_exit_continuity_first_answer_wins() {
        let mut m = Motion::new(1.0, 1);
        assert_eq!(m.sample(1.0, 0.18, 0.14, true).progress, 0.0);
        let p = m.sample(1.08, 0.18, 0.14, true).progress;
        assert!((0.0..1.0).contains(&p));
        m.close(1.08, p, true);
        m.close(1.09, p, false);
        let start = m.sample(1.08, 0.18, 0.14, true);
        assert_eq!(start.progress, p);
        assert!(start.closing);
        assert_eq!(start.done, None);
        let mid = m.sample(1.15, 0.18, 0.14, true);
        assert!(mid.progress < p && mid.progress > 0.0);
        assert_eq!(mid.done, None);
        let end = m.sample(1.23, 0.18, 0.14, true);
        assert_eq!(end.done, Some(true));
        assert_eq!(end.progress, 0.0);
    }
    #[test]
    fn off_and_abandoned_confirmation() {
        let mut m = Motion::new(1.0, 1);
        assert_eq!(m.sample(1.0, 0.18, 0.14, false).progress, 1.0);
        m.close(1.0, 1.0, false);
        assert_eq!(m.sample(1.0, 0.18, 0.14, false).done, Some(false));
        m.visit(2.0, 4);
        let reset = m.sample(2.0, 0.18, 0.14, true);
        assert!(!reset.closing);
        assert_eq!(reset.done, None);
    }
}
