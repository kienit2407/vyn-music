//! iOS uses its native launch screen alone. Android retains its existing
//! branded transition. A remote feed never holds the launch screen.
use egui::{Align2, Color32, Context, Id, LayerId, Order, Stroke, Vec2, vec2};

pub const BACKGROUND: Color32 = Color32::BLACK;
const HOLD_SECONDS: f64 = 2.2;
const EXIT_SECONDS: f64 = 0.36;

fn exit_phase(elapsed: f64, reduced_motion: bool) -> f32 {
    if elapsed < HOLD_SECONDS {
        0.0
    } else if reduced_motion {
        1.0
    } else {
        ((elapsed - HOLD_SECONDS) / EXIT_SECONDS).clamp(0.0, 1.0) as f32
    }
}

pub struct LaunchSplash {
    shown_at: Option<f64>,
    done: bool,
}

impl Default for LaunchSplash {
    fn default() -> Self {
        Self {
            shown_at: None,
            // The required iOS storyboard already supplies the only launch logo.
            done: cfg!(target_os = "ios"),
        }
    }
}

impl LaunchSplash {
    pub fn initial(&self) -> bool {
        self.active() && self.shown_at.is_none()
    }

    pub fn active(&self) -> bool {
        !self.done
    }

    pub fn paint(&mut self, ctx: &Context) {
        if self.done {
            return;
        }
        let now = ctx.input(|i| i.time);
        let shown_at = *self.shown_at.get_or_insert(now);
        // Brand holds for 2.2 seconds of the first app-painted presentation,
        // regardless of feed/network readiness. Reduced motion skips only the exit.
        let elapsed = (now - shown_at).max(0.0);
        let t = exit_phase(elapsed, crate::theme::anim_off());
        if t >= 1.0 {
            self.done = true;
            return;
        }
        // Grow and dissolve the white vector mark over solid black first.
        // Only then reveal the app: a card behind the logo cannot appear to
        // be a dark square attached to the mark during the transition.
        let logo_t = (t / 0.62).clamp(0.0, 1.0);
        let reveal = ((t - 0.62) / 0.38).clamp(0.0, 1.0);
        let easing = 1.0 - (1.0 - logo_t).powi(3);
        let opacity = 1.0 - logo_t * logo_t * (3.0 - 2.0 * logo_t);
        let background_opacity = 1.0 - reveal * reveal * (3.0 - 2.0 * reveal);
        let scale = 1.0 + 0.24 * easing;
        let rect = ctx.viewport_rect();
        let layer = LayerId::new(Order::Tooltip, Id::unique("vyn-launch-splash"));
        ctx.move_to_top(layer);
        let mut painter = ctx.layer_painter(layer);
        painter.set_clip_rect(rect);
        painter.rect_filled(rect, 0.0, BACKGROUND.gamma_multiply(background_opacity));
        if opacity <= 0.0 {
            ctx.request_repaint();
            return;
        }

        // Original Vyn V/disc silhouette from mobile/assets/vyn.svg, in white.
        // A fixed mark size keeps handoff stable on phone, tablet and foldable.
        let center = rect.center();
        let size = 144.0 * scale;
        let unit = size / 1024.0;
        let point = |x: f32, y: f32| center + vec2((x - 512.0) * unit, (y - 512.0) * unit);
        let white = Color32::WHITE.gamma_multiply(opacity);
        painter.circle_stroke(center, 346.0 * unit, Stroke::new(18.0 * unit, Color32::WHITE.gamma_multiply(0.9 * opacity)));
        let a = point(317.0, 321.0);
        let b = point(512.0, 691.0);
        let c = point(707.0, 321.0);
        let weight = 112.0 * unit;
        painter.line_segment([a, b], Stroke::new(weight, white));
        painter.line_segment([b, c], Stroke::new(weight, white));
        for p in [a, b, c] {
            painter.circle_filled(p, weight / 2.0, white);
        }
        painter.circle_filled(point(512.0, 477.0), 28.0 * unit, white);
        painter.text(
            center + Vec2::new(0.0, 55.0 * scale),
            Align2::CENTER_TOP,
            crate::tr!("mobile-app-name"),
            crate::theme::bold(34.0 * scale),
            white,
        );
        painter.text(
            center + Vec2::new(0.0, 101.0 * scale),
            Align2::CENTER_TOP,
            crate::tr!("mobile-discovery-title"),
            crate::theme::regular(14.0 * scale),
            Color32::WHITE.gamma_multiply(0.86 * opacity),
        );
        if elapsed < HOLD_SECONDS {
            ctx.request_repaint_after(std::time::Duration::from_secs_f64(HOLD_SECONDS - elapsed));
        } else {
            ctx.request_repaint();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn native_only_handoff_has_no_rust_overlay_or_black_clear() {
        let splash = LaunchSplash { shown_at: None, done: true };
        assert!(!splash.active());
        assert!(!splash.initial());
        let splash = LaunchSplash::default();
        assert_eq!(splash.active(), !cfg!(target_os = "ios"));
        assert_eq!(splash.initial(), !cfg!(target_os = "ios"));
    }

    #[test]
    fn brand_holds_before_both_normal_and_reduced_motion_exit() {
        assert_eq!(exit_phase(0.0, false), 0.0);
        assert_eq!(exit_phase(2.19, false), 0.0);
        assert_eq!(exit_phase(2.19, true), 0.0);
        assert_eq!(exit_phase(2.2, true), 1.0);
        assert!((exit_phase(2.38, false) - 0.5).abs() < 0.001);
        assert_eq!(exit_phase(2.57, false), 1.0);
    }
}
