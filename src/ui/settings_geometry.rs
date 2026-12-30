//! Mobile Settings geometry, independent of input or data.
pub(super) fn dropdown_width(preferred: f32, text_width: f32, available: f32) -> f32 {
    preferred.max(text_width + 44.0).min(available.max(1.0))
}
/// The title has priority, but the value always gets its own column.
pub(super) fn heading_widths(width: f32, title_width: f32, value_width: f32) -> (f32, f32) {
    let available = (width - 16.0).max(0.0);
    let value_min = value_width.min(available * 0.4);
    let title = title_width.min(available - value_min);
    let value = value_width.min(available - title);
    (title, value)
}
pub(crate) fn keyboard_bottom(top: f32, bottom: f32, keyboard: Option<f32>) -> f32 {
    keyboard
        .filter(|y| y.is_finite())
        .unwrap_or(bottom)
        .clamp(top, bottom)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn dropdown_fits_real_vietnamese_and_narrow_widths() {
        for width in [256.0, 326.0, 376.0, 720.0] {
            assert_eq!(dropdown_width(120.0, 81.0, width), 125.0);
            let actual = dropdown_width(210.0, 500.0, width);
            assert!(actual <= width && actual >= 48.0);
        }
    }
    #[test]
    fn headings_cannot_overlap_even_with_unbounded_names() {
        for w in [296.0, 366.0, 416.0, 760.0] {
            for (title, value) in [(82.0, 3000.0), (400.0, 200.0), (70.0, 60.0)] {
                let (t, v) = heading_widths(w, title, value);
                assert!(t + v + 16.0 <= w + 0.01);
                assert!(t <= title && v <= value);
            }
        }
    }
    #[test]
    fn keyboard_clamp_no_double_inset() {
        assert_eq!(keyboard_bottom(52.0, 810.0, None), 810.0);
        assert_eq!(keyboard_bottom(52.0, 810.0, Some(490.0)), 490.0);
        assert_eq!(keyboard_bottom(52.0, 490.0, Some(490.0)), 490.0);
        assert_eq!(keyboard_bottom(52.0, 490.0, Some(810.0)), 490.0);
    }
}
