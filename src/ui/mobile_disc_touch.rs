//! Mobile optical disc hit geometry and tap decisions.
pub(super) const HUB_RADIUS: f32 = 0.319;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Region {
    Hub,
    Left,
    Right,
    Outside,
}

pub(super) fn region(dx: f32, dy: f32, radius: f32) -> Region {
    if radius <= 0.0 || dx * dx + dy * dy > radius * radius {
        Region::Outside
    } else if dx * dx + dy * dy <= (radius * HUB_RADIUS).powi(2) {
        Region::Hub
    } else if dx < 0.0 {
        Region::Left
    } else {
        Region::Right
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Tap {
    Toggle,
    Await,
    Seek(bool),
    Ignore,
}

pub(super) fn tap(region: Region, previous: Option<(bool, f64)>, now: f64, delay: f64) -> Tap {
    let left = match region {
        Region::Hub => return Tap::Toggle,
        Region::Left => true,
        Region::Right => false,
        Region::Outside => return Tap::Ignore,
    };
    if previous.is_some_and(|(was_left, at)| was_left == left && (0.0..=delay).contains(&(now - at))) {
        Tap::Seek(left)
    } else {
        Tap::Await
    }
}

pub(super) fn seek_target(at: f32, total: f32, left: bool, step: f32) -> f32 {
    (at + if left { -step } else { step }).clamp(0.0, total)
}

/// Only the rendered artwork compresses; hit radius and layout are unchanged.
pub(super) fn press_transform(amount: f32, reduced: bool) -> (f32, f32) {
    let amount = if reduced { 0.0 } else { amount.clamp(-0.1, 1.0) };
    (1.0 - 0.04 * amount, amount)
}

/// Full expanded-player hit surface. A finger starting on a horizontal
/// slider/scroll rail belongs to that control even after leaving its rect.
pub(super) fn player_swipe_allowed(
    point: [f32; 2],
    viewport: [f32; 4],
    excluded: impl IntoIterator<Item = [f32; 4]>,
) -> bool {
    let contains = |r: [f32; 4]| {
        point[0] >= r[0] && point[0] <= r[2] && point[1] >= r[1] && point[1] <= r[3]
    };
    contains(viewport) && !excluded.into_iter().any(contains)
}

/// Horizontal and vertical gestures are mutually exclusive for one touch.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(super) enum SwipeAxis {
    #[default]
    Pending,
    Horizontal,
    Vertical,
}

#[derive(Clone, Copy, Debug, Default)]
pub(super) struct PlayerSwipe {
    start: Option<([f32; 2], f64)>,
    pub axis: SwipeAxis,
}

impl PlayerSwipe {
    pub fn begin(&mut self, allowed: bool, point: [f32; 2], now: f64) {
        *self = Self {
            start: allowed.then_some((point, now)),
            axis: SwipeAxis::Pending,
        };
    }

    pub fn active(&self) -> bool {
        self.start.is_some()
    }

    pub fn update(&mut self, point: [f32; 2]) {
        if let Some((origin, _)) = self.start
            && self.axis == SwipeAxis::Pending
        {
            let dx = (point[0] - origin[0]).abs();
            let dy = (point[1] - origin[1]).abs();
            if dx.max(dy) >= 12.0 {
                // Ambiguous diagonal movement belongs to the scroll, not the tabs.
                self.axis = if dx >= 1.5 * dy {
                    SwipeAxis::Horizontal
                } else {
                    SwipeAxis::Vertical
                };
            }
        }
    }

    /// The visual panel position follows only a direction-locked swipe.
    /// Art is 0 and Lyrics is 1; an outward swipe never crosses an edge.
    pub fn panel_position(&self, point: [f32; 2], width: f32, from_art: bool) -> Option<f32> {
        let (origin, _) = self.start?;
        if self.axis != SwipeAxis::Horizontal || !width.is_finite() || width <= 0.0 {
            return None;
        }
        let dx = point[0] - origin[0];
        if !dx.is_finite() { return None; }
        Some(if from_art { (-dx / width).clamp(0.0, 1.0) }
            else { (1.0 - dx / width).clamp(0.0, 1.0) })
    }

    /// Left = true, right = false. Only a fast, direction-locked release commits.
    pub fn finish(&mut self, point: [f32; 2], now: f64) -> Option<bool> {
        self.update(point);
        let (origin, at) = self.start.take()?;
        let dx = point[0] - origin[0];
        let dy = point[1] - origin[1];
        (self.axis == SwipeAxis::Horizontal
            && dx.abs() >= 44.0
            && dx.abs() >= 1.5 * dy.abs()
            && (0.0..=1.2).contains(&(now - at)))
        .then_some(dx < 0.0)
    }

    pub fn cancel(&mut self) {
        *self = Self::default();
    }
}

/// Finish a held page at the chosen end, starting exactly where the finger left it.
pub(super) fn pager_settle(from: f32, to: f32, elapsed: f64, duration: f64) -> f32 {
    let t = (elapsed / duration.max(0.001)).clamp(0.0, 1.0) as f32;
    let eased = t * t * (3.0 - 2.0 * t);
    from + (to - from) * eased
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn player_swipe_region_covers_header_title_controls_and_empty_space_but_not_sliders() {
        let viewport = [0.0, 0.0, 400.0, 800.0];
        let excluded = [
            [20.0, 550.0, 380.0, 598.0], // seek touch area, including thumb
            [60.0, 700.0, 340.0, 748.0], // volume touch area
            [20.0, 752.0, 380.0, 790.0], // only if the chip rail actually overflows
        ];
        for p in [[200.0, 32.0], [200.0, 270.0], [200.0, 485.0], [200.0, 650.0],
                  [6.0, 400.0], [25.0, 724.0], [390.0, 780.0]] {
            assert!(player_swipe_allowed(p, viewport, excluded), "{p:?}");
        }
        for p in [[200.0, 577.0], [200.0, 724.0], [200.0, 765.0], [-2.0, 480.0]] {
            assert!(!player_swipe_allowed(p, viewport, excluded), "{p:?}");
        }
        // With no horizontal overflow, the bottom panel chips can start a page swipe too.
        assert!(player_swipe_allowed([200.0, 765.0], viewport, excluded[..2].iter().copied()));
    }

    #[test]
    fn player_swipes_commit_once_on_release_and_never_take_hub_taps() {
        let mut g = PlayerSwipe::default();
        g.begin(true, [100.0, 100.0], 1.0);
        g.update([90.0, 102.0]);
        assert_eq!(g.axis, SwipeAxis::Pending);
        g.update([85.0, 102.0]);
        assert_eq!(g.axis, SwipeAxis::Horizontal);
        assert_eq!(g.finish([46.0, 102.0], 1.3), Some(true));
        assert_eq!(g.finish([40.0, 102.0], 1.4), None);
        g.begin(true, [100.0, 100.0], 2.0);
        assert_eq!(g.finish([160.0, 100.0], 2.2), Some(false));
        g.begin(true, [100.0, 100.0], 3.0);
        assert_eq!(g.finish([101.0, 100.0], 3.1), None);
        assert_eq!(tap(Region::Hub, None, 3.1, 0.24), Tap::Toggle);
    }

    #[test]
    fn direction_lock_excluded_controls_cancel_and_slow_drags_cannot_switch() {
        let mut g = PlayerSwipe::default();
        g.begin(true, [100.0, 100.0], 1.0);
        g.update([103.0, 120.0]);
        assert_eq!(g.axis, SwipeAxis::Vertical);
        assert_eq!(g.finish([190.0, 121.0], 1.2), None);
        g.begin(true, [100.0, 100.0], 2.0);
        g.update([116.0, 116.0]);
        assert_eq!(g.axis, SwipeAxis::Vertical);
        assert_eq!(g.finish([180.0, 130.0], 2.3), None);
        g.begin(false, [100.0, 100.0], 3.0); // slider/header/control
        assert!(!g.active());
        assert_eq!(g.finish([180.0, 100.0], 3.2), None);
        g.begin(true, [100.0, 100.0], 4.0);
        g.update([130.0, 100.0]);
        g.cancel();
        assert_eq!(g.finish([180.0, 100.0], 4.3), None);
        g.begin(true, [100.0, 100.0], 5.0);
        assert_eq!(g.finish([143.0, 100.0], 5.2), None);
        g.begin(true, [100.0, 100.0], 6.0);
        assert_eq!(g.finish([170.0, 100.0], 7.3), None);
    }

    #[test]
    fn swipe_preview_follows_finger_and_clamps_outward_edges() {
        let mut g = PlayerSwipe::default();
        g.begin(true, [200.0, 130.0], 1.0);
        assert!(g.panel_position([190.0, 130.0], 400.0, true).is_none());
        g.update([100.0, 132.0]);
        assert_eq!(g.panel_position([100.0, 132.0], 400.0, true), Some(0.25));
        assert_eq!(g.panel_position([160.0, 132.0], 400.0, true), Some(0.1));
        assert_eq!(g.panel_position([220.0, 132.0], 400.0, true), Some(0.0));
        assert_eq!(g.panel_position([300.0, 132.0], 400.0, false), Some(0.75));
        assert_eq!(g.panel_position([100.0, 132.0], 400.0, false), Some(1.0));
        g.cancel();
        assert!(g.panel_position([0.0, 0.0], 400.0, true).is_none());
    }

    #[test]
    fn release_and_cancel_settle_from_current_position_without_a_jump() {
        assert_eq!(pager_settle(0.25, 1.0, 0.0, 0.22), 0.25);
        assert_eq!(pager_settle(0.25, 1.0, 0.11, 0.22), 0.625);
        assert_eq!(pager_settle(0.25, 1.0, 0.22, 0.22), 1.0);
        assert_eq!(pager_settle(0.25, 0.0, 0.0, 0.22), 0.25);
        assert_eq!(pager_settle(0.25, 0.0, 0.22, 0.22), 0.0);
        assert_eq!(pager_settle(0.75, 1.0, 0.22, 0.22), 1.0);
    }

    #[test]
    fn white_hub_is_circular_not_a_rectangle() {
        assert_eq!(region(0.0, 0.0, 100.0), Region::Hub);
        assert_eq!(region(0.0, 31.8, 100.0), Region::Hub);
        assert_eq!(region(0.0, 32.0, 100.0), Region::Right);
        assert_eq!(region(-40.0, 0.0, 100.0), Region::Left);
        assert_eq!(region(40.0, 0.0, 100.0), Region::Right);
        assert_eq!(region(80.0, 80.0, 100.0), Region::Outside);
        assert_eq!(region(101.0, 0.0, 100.0), Region::Outside);
    }

    #[test]
    fn outer_taps_never_toggle_only_same_side_pairs_seek() {
        assert_eq!(tap(Region::Hub, Some((false, 1.0)), 1.1, 0.24), Tap::Toggle);
        assert_eq!(tap(Region::Outside, None, 1.0, 0.24), Tap::Ignore);
        assert_eq!(tap(Region::Right, None, 1.0, 0.24), Tap::Await);
        assert_eq!(tap(Region::Right, Some((false, 1.0)), 1.1, 0.24), Tap::Seek(false));
        assert_eq!(tap(Region::Left, Some((true, 1.0)), 1.1, 0.24), Tap::Seek(true));
        assert_eq!(tap(Region::Right, Some((true, 1.0)), 1.1, 0.24), Tap::Await);
        assert_eq!(tap(Region::Right, Some((false, 1.0)), 1.3, 0.24), Tap::Await);
        // Two successive pairs should be +20 seconds, never a play/pause.
        let at = seek_target(seek_target(38.0, 100.0, false, 10.0), 100.0, false, 10.0);
        assert_eq!(at, 58.0);
    }

    #[test]
    fn seek_boundaries_and_visual_press_are_stable() {
        assert_eq!(seek_target(95.0, 100.0, false, 10.0), 100.0);
        assert_eq!(seek_target(3.0, 100.0, true, 10.0), 0.0);
        assert_eq!(seek_target(100.0, 100.0, false, 10.0), 100.0);
        assert_eq!(press_transform(0.0, false), (1.0, 0.0));
        assert_eq!(press_transform(1.0, false), (0.96, 1.0));
        assert_eq!(press_transform(1.0, true), (1.0, 0.0));
        assert!(press_transform(-0.1, false).0 > 1.0);
        assert_eq!(region(31.8, 0.0, 100.0), Region::Hub);
    }
}
