//! Touch seek state, separate from rendering and audio dispatch.
const MAX_TAP_SECS: f64 = 0.30;
const SLOP: f32 = 6.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Mode {
    Pending,
    Relative,
    Cancelled,
}

#[derive(Clone, Copy, Debug)]
pub(super) struct SeekTouch {
    pub(super) mode: Mode,
    origin: (f32, f32),
    anchor: f32,
    width: f32,
    total: f32,
    began: f64,
    moved: bool,
}

impl SeekTouch {
    pub(super) fn new(origin: (f32, f32), anchor: f32, width: f32, total: f32, began: f64) -> Self {
        Self {
            mode: Mode::Pending,
            origin,
            anchor: anchor.clamp(0.0, total),
            width: width.max(1.0),
            total,
            began,
            moved: false,
        }
    }

    fn relative(&self, x: f32) -> f32 {
        (self.anchor + (x - self.origin.0) / self.width * self.total).clamp(0.0, self.total)
    }

    /// Capture immediately. Even the first held frame may already contain a drag.
    pub(super) fn held(&mut self, pos: (f32, f32)) -> (f32, bool) {
        let dx = (pos.0 - self.origin.0).abs();
        let dy = (pos.1 - self.origin.1).abs();
        let first = self.mode == Mode::Pending;
        if first { self.mode = Mode::Relative; }
        if self.mode == Mode::Relative && !self.moved {
            if dy >= SLOP && dy > dx { self.mode = Mode::Cancelled; }
            else if dx >= SLOP { self.moved = true; }
        }
        let at = if self.moved { self.relative(pos.0) } else { self.anchor };
        (at, first)
    }

    /// The only commit point. A stationary long press, vertical cancellation or
    /// cancelled UI gesture has no seek; a normal short tap uses the native slider.
    pub(super) fn release(&self, pos: (f32, f32), absolute: f32, now: f64) -> Option<f32> {
        let dx = (pos.0 - self.origin.0).abs();
        let dy = (pos.1 - self.origin.1).abs();
        match self.mode {
            Mode::Cancelled => None,
            _ if !self.moved && dy >= SLOP && dy > dx => None,
            _ if self.moved || dx >= SLOP => Some(self.relative(pos.0)),
            _ if now - self.began < MAX_TAP_SECS => Some(absolute.clamp(0.0, self.total)),
            _ => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn holds_at_75_percent_then_moves_from_38_to_53_and_back_to_18() {
        let mut touch = SeekTouch::new((75.0, 20.0), 38.0, 100.0, 100.0, 0.0);
        assert_eq!(touch.held((75.0, 20.0)), (38.0, true));
        assert_eq!(touch.held((75.0, 20.0)), (38.0, false));

        assert_eq!(touch.held((75.0, 20.0)), (38.0, false));
        assert_eq!(touch.held((90.0, 20.0)), (53.0, false));
        assert_eq!(touch.held((55.0, 20.0)), (18.0, false));
        assert_eq!(touch.release((55.0, 20.0), 55.0, 0.80), Some(18.0));
    }

    #[test]
    fn ordinary_tap_and_thumb_drag_use_absolute_position() {
        let mut tap = SeekTouch::new((75.0, 20.0), 38.0, 100.0, 100.0, 0.0);
        assert_eq!(tap.held((75.0, 20.0)), (38.0, true));
        assert_eq!(tap.release((75.0, 20.0), 75.0, 0.10), Some(75.0));
        let mut drag = SeekTouch::new((38.0, 20.0), 38.0, 100.0, 100.0, 0.0);
        assert_eq!(drag.held((55.0, 20.0)), (55.0, true));
        assert_eq!(drag.held((65.0, 20.0)), (65.0, false));
        assert_eq!(drag.release((65.0, 20.0), 65.0, 0.55), Some(65.0));
    }

    #[test]
    fn stationary_hold_jitter_and_cancel_do_not_seek() {
        let mut hold = SeekTouch::new((75.0, 20.0), 38.0, 100.0, 100.0, 0.0);
        assert_eq!(hold.held((77.0, 22.0)), (38.0, true));
        assert_eq!(hold.release((77.0, 22.0), 77.0, 0.60), None);
        let mut vertical = SeekTouch::new((75.0, 20.0), 38.0, 100.0, 100.0, 0.0);
        assert_eq!(vertical.held((77.0, 31.0)), (38.0, true));
        assert_eq!(vertical.release((77.0, 31.0), 77.0, 0.60), None);
        let hold_without_frame = SeekTouch::new((75.0, 20.0), 38.0, 100.0, 100.0, 0.0);
        assert_eq!(hold_without_frame.release((75.0, 20.0), 75.0, 0.80), None);
    }

    #[test]
    fn relative_seek_clamps_and_reverses_without_sticky_edges() {
        let mut touch = SeekTouch::new((75.0, 0.0), 95.0, 100.0, 100.0, 0.0);
        touch.held((75.0, 0.0));
        assert_eq!(touch.held((100.0, 0.0)), (100.0, false));
        assert_eq!(touch.held((65.0, 0.0)).0, 85.0);
        assert_eq!(touch.held((-30.0, 0.0)).0, 0.0);
        assert_eq!(touch.release((75.0, 0.0), 75.0, 0.70), Some(95.0));
    }
}
