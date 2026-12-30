//! A collapsed player's presence animates its container, not its playback state.
#[derive(Clone, Copy, Debug)]
pub(super) struct Motion {
    target: bool,
    from: f32,
    since: f64,
    duration: f64,
}
impl Motion {
    pub(super) fn settled(present: bool, now: f64) -> Self {
        Self { target: present, from: if present { 1.0 } else { 0.0 }, since: now, duration: 0.0 }
    }
    pub(super) fn target(&self) -> bool { self.target }
    pub(super) fn value(&self, now: f64) -> f32 {
        let to = if self.target { 1.0 } else { 0.0 };
        if self.duration <= 0.0 { return to; }
        let t = ((now - self.since) / self.duration).clamp(0.0, 1.0) as f32;
        let eased = t * t * (3.0 - 2.0 * t);
        self.from + (to - self.from) * eased
    }
    pub(super) fn step(&mut self, present: bool, now: f64, enabled: bool, enter: f64, exit: f64) -> f32 {
        if !enabled {
            *self = Self::settled(present, now);
        } else if self.target != present {
            let from = self.value(now);
            let to = if present { 1.0 } else { 0.0 };
            *self = Self { target: present, from, since: now,
                duration: (if present { enter } else { exit }) * f64::from((to - from).abs()) };
        }
        self.value(now)
    }
    pub(super) fn running(&self, now: f64) -> bool {
        self.duration > 0.0 && now < self.since + self.duration
    }
}

/// Height includes the usual 8pt bottom safe gap; contents are always above it.
pub(super) fn height(presence: f32) -> f32 { 76.0 + 72.0 * presence.clamp(0.0, 1.0) }

/// The navigation band is independent of the moving top edge.
pub(super) fn nav_top(bottom: f32, top: f32) -> f32 { (bottom - 60.0).max(top + 6.0).min(bottom) }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn close_and_reopen_preserve_height_continuity() {
        let mut m = Motion::settled(true, 0.0);
        assert_eq!(height(m.step(false, 1.0, true, 0.24, 0.20)), 148.0);
        let half = m.step(false, 1.1, true, 0.24, 0.20);
        assert!((height(half)-112.0).abs() < 0.001);
        let reversed = m.step(true, 1.1, true, 0.24, 0.20);
        assert_eq!(half, reversed);
        assert!(m.step(true, 1.16, true, 0.24, 0.20) > reversed);
        assert_eq!(m.step(true, 1.3, true, 0.24, 0.20), 1.0);
        assert!(!m.running(1.3));
    }
    #[test]
    fn navigation_and_safe_bottom_do_not_follow_top() {
        for screen_bottom in [360., 500., 956.] {
            for presence in [0.,0.1,0.5,0.9,1.] {
                let top = screen_bottom - height(presence);
                let bottom = screen_bottom - 8.;
                let nav = nav_top(bottom, top);
                assert_eq!(nav, screen_bottom - 68.);
                assert!(nav+54. <= bottom);
                assert!(nav >= top + 6.);
            }
        }
    }
    #[test]
    fn reduced_motion_or_hidden_snaps_without_repaint() {
        let mut m = Motion::settled(true, 0.);
        assert_eq!(m.step(false,1.,false,0.24,0.20),0.);
        assert!(!m.running(1.));
        assert_eq!(m.step(true,1.1,false,0.24,0.20),1.);
        assert!(!m.running(1.1));
    }
}
