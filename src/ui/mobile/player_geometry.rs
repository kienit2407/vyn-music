//! Bounded mobile player geometry in logical safe-area points.
pub(in crate::ui) fn split(width: f32, height: f32) -> Option<([f32; 4], [f32; 4])> {
    if width <= height || height >= 550.0 || height <= 100.0 || width <= 100.0 {
        return None;
    }
    let room = width - 40.0;
    if room <= 0.0 { return None; }
    let max_right = (room * 0.76).min(460.0);
    let controls = (room * 0.52).clamp(288.0_f32.min(max_right), max_right);
    let right = [width - 12.0 - controls, 72.0, width - 12.0, height - 8.0];
    let left = [12.0, 72.0, right[0] - 16.0, height - 8.0];
    Some((left, right))
}

/// Reserve the measured text block unless it would make the disc unusable.
/// The 4-point inset absorbs the press animation even at the edges.
pub(in crate::ui) fn fit(width: f32, height: f32, requested: f32, caption: f32) -> (f32, f32) {
    let usable_w = (width - 8.0).max(0.0);
    let usable_h = (height - 8.0).max(0.0);
    let reserve = if usable_h - caption >= 32.0 { caption.max(0.0) } else { 0.0 };
    (requested.max(0.0).min(usable_w).min(usable_h - reserve).max(0.0), reserve)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn short_portrait_and_landscape_never_enter_transport() {
        for (w, h) in [(320., 500.), (411., 500.), (440., 900.), (800., 360.), (1024., 360.), (600., 360.)] {
            let (left, dock) = split(w, h).unwrap_or(([18., 72., w - 18., h - 284.], [10., h - 268., w - 10., h - 8.]));
            let (d, caption) = fit(left[2] - left[0], left[3] - left[1], 160., 68.);
            assert!(d > 0.0 && d + caption + 8.0 <= left[3] - left[1] + 1e-6);
            assert!(left[2] <= dock[0] || left[3] <= dock[1]);
            if h == 500.0 { assert!(d < 160.0 && caption == 68.0); }
            if h == 900.0 { assert_eq!(d, 160.0); }
        }
        assert!(split(320., 500.).is_none());
        assert!(split(440., 900.).is_none());
    }
    #[test]
    fn exceptionally_short_body_collapses_caption_without_negative_bounds() {
        assert_eq!(fit(80., 75., 160., 68.), (67., 0.));
        assert_eq!(fit(80., 3., 160., 68.), (0., 0.));
        assert_eq!(fit(2., 100., 160., 68.).0, 0.);
    }
}
