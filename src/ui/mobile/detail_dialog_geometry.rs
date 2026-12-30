//! Explicit bounds for the two keyboard-safe detail dialogs.
pub(super) struct Limits {
    pub width: f32,
    pub height: f32,
    pub inset_x: f32,
    pub inset_y: f32,
}
pub(super) fn limits(safe_width: f32, safe_height: f32, preferred_width: f32) -> Limits {
    let inset_x = 12.0_f32.min(safe_width.max(0.0) * 0.25);
    let inset_y = 12.0_f32.min(safe_height.max(0.0) * 0.25);
    Limits {
        width: preferred_width.min((safe_width - 2.0 * inset_x - 36.0).max(1.0)),
        height: (safe_height - 2.0 * inset_y).clamp(1.0, 620.0),
        inset_x,
        inset_y,
    }
}
pub(super) fn body_cap(panel_limit: f32, header_and_gap: f32) -> f32 {
    (panel_limit - header_and_gap).max(1.0)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn portrait_body_not_tiny_and_inside_bounds() {
        for (w, h) in [(320., 640.), (390., 780.), (440., 860.)] {
            let p = limits(w, h, 400.);
            assert!(p.width + 36. + 2. * p.inset_x <= w + 0.01);
            assert!(p.height + 2. * p.inset_y <= h + 0.01);
            assert!(body_cap(p.height - 16., 54.) >= 400.);
        }
    }
    #[test]
    fn keyboard_and_landscape_cap_body_without_double_inset() {
        for (w, h) in [(320., 180.), (440., 240.), (800., 146.)] {
            let p = limits(w, h, 400.);
            let body = body_cap(p.height - 16., 54.);
            assert!(body >= 1.);
            assert!(body + 54. + 16. + 2. * p.inset_y <= h + 0.01);
            assert!(p.width + 36. + 2. * p.inset_x <= w + 0.01);
        }
    }
}
