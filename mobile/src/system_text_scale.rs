//! Native body text-size preference, applied as a bounded mobile UI scale.
//! This is not platform-native per-label Dynamic Type.
pub(crate) fn manual_zoom(value: f32) -> f32 {
    if value.is_finite() && value > 0.0 { value.clamp(0.75, 2.0) } else { 1.0 }
}
fn native_ratio(value: f32) -> f32 {
    if value.is_finite() && (0.5..=4.0).contains(&value) { value } else { 1.0 }
}
pub(crate) fn effective_zoom(manual: f32, ratio: f32, follow: bool, native_safe_width: f32) -> f32 {
    let manual = manual_zoom(manual);
    if !native_safe_width.is_finite() || native_safe_width <= 0.0 {
        return manual;
    }
    let factor = if follow { native_ratio(ratio).clamp(0.85, 1.6) } else { 1.0 };
    // The manual preference remains stored, but the rendered scale must leave
    // at least 320 logical points for the fixed touch targets. Very narrow
    // physical windows cannot always meet that budget; keep the 75% floor.
    // IME height does not participate in this width calculation.
    let max_total = (native_safe_width / 320.0).max(0.75);
    (manual * factor).min(max_total)
}
pub(crate) fn safe_native_width(width: f32, horizontal_insets: f32, current_zoom: f32) -> Option<f32> {
    let width = (width - horizontal_insets.max(0.0)) * current_zoom;
    (width.is_finite() && width > 0.0).then_some(width)
}

#[cfg(any(target_os="ios", target_os="android"))]
mod platform {
    use super::native_ratio;
    use std::sync::{OnceLock, atomic::{AtomicU32, Ordering}};
    static RATIO: AtomicU32 = AtomicU32::new(1.0f32.to_bits());
    static CONTEXT: OnceLock<egui::Context> = OnceLock::new();

    pub(crate) fn listen(ctx: &egui::Context) { let _ = CONTEXT.set(ctx.clone()); }
    pub(crate) fn ratio() -> f32 { f32::from_bits(RATIO.load(Ordering::Relaxed)) }
    fn receive(value: f32) {
        let new = native_ratio(value);
        let old = f32::from_bits(RATIO.swap(new.to_bits(), Ordering::Relaxed));
        if (old - new).abs() >= 0.005
            && let Some(ctx) = CONTEXT.get()
        { ctx.request_repaint(); }
    }

    #[cfg(target_os="ios")]
    #[unsafe(no_mangle)]
    extern "C" fn vyn_system_text_scale(ratio: f32) { receive(ratio); }

    #[cfg(target_os="android")]
    #[unsafe(no_mangle)]
    extern "system" fn Java_dev_ytmrs_mobile_PlayerActivity_nativeSystemTextScale(
        _: jni::JNIEnv, _: jni::objects::JClass, ratio: jni::sys::jfloat,
    ) { receive(ratio); }
}
#[cfg(any(target_os="ios", target_os="android"))]
pub(crate) use platform::{listen, ratio};

#[cfg(test)]
mod tests {
    use super::*;
    fn close(a: f32, b: f32) { assert!((a-b).abs() < 0.001, "{a} != {b}"); }

    #[test]
    fn normal_off_and_invalid_preserve_manual_when_space_allows() {
        for manual in [0.75, 1.0, 1.25, 2.0] {
            close(effective_zoom(manual,1.0,true,900.0), manual);
            close(effective_zoom(manual,1.5,false,900.0), manual);
            close(effective_zoom(manual,f32::NAN,true,900.0), manual);
            close(effective_zoom(manual,1.5,true,0.0), manual);
        }
        close(manual_zoom(f32::INFINITY),1.0);
    }
    #[test]
    fn mobile_total_zoom_preserves_safe_width_for_manual_and_system_enlargement() {
        for width in [320.0,390.0,411.0,440.0] {
            for manual in [1.5,2.0] {
                for ratio in [1.0,1.5,2.0] {
                    let effective = effective_zoom(manual,ratio,true,width);
                    assert!(width/effective >= 319.999);
                    close(effective,width/320.0);
                    close(effective_zoom(manual,ratio,false,width),width/320.0);
                }
            }
        }
        close(effective_zoom(1.0,2.0,true,390.0),390.0/320.0);
        close(effective_zoom(1.0,2.0,true,900.0),1.6);
        close(effective_zoom(1.0,0.5,true,390.0),0.85);
        close(effective_zoom(2.0,1.0,true,200.0),0.75);
    }
    #[test]
    fn stored_preference_survives_rotation_and_native_scale() {
        let manual = manual_zoom(2.0);
        close(effective_zoom(manual,1.0,true,411.0),411.0/320.0);
        close(effective_zoom(manual,1.0,true,900.0),2.0);
        close(effective_zoom(manual,1.5,true,900.0),900.0/320.0);
        close(effective_zoom(manual,1.0,true,411.0),411.0/320.0);
        close(manual,2.0);
    }
    #[test]
    fn width_budget_idempotent_across_zoom_and_rotation() {
        let physical = 390.0;
        let scale = effective_zoom(1.0,1.8,true,physical);
        close(safe_native_width(physical/scale,0.0,scale).unwrap(),physical);
        close(effective_zoom(1.0,1.8,true,safe_native_width(physical/scale,0.0,scale).unwrap()),scale);
        close(safe_native_width(900.0/scale,80.0/scale,scale).unwrap(),820.0);
        assert!(safe_native_width(0.0,0.0,scale).is_none());
    }
}
