//! Slow optional theme lights, with a clock that only advances in visible playback.
pub(crate) fn drifts(amplitude: [f32; 2], period: f32) -> bool {
    period.is_finite() && period > 0.0 && amplitude.iter().all(|x| x.is_finite())
        && amplitude != [0.0; 2]
}

pub(crate) fn offset(amplitude: [f32; 2], period: f32, index: usize, elapsed: f64) -> [f32; 2] {
    if !drifts(amplitude, period) { return [0.0; 2]; }
    let cycle = elapsed / period.clamp(4.0, 300.0) as f64;
    let phase = index as f64 * 0.61803398875;
    let wave = |turns: f64| (turns.rem_euclid(1.0) * std::f64::consts::TAU).sin() as f32;
    [
        amplitude[0].clamp(-0.1, 0.1) * wave(cycle * 0.5 + phase),
        amplitude[1].clamp(-0.1, 0.1) * wave(cycle + phase),
    ]
}

pub(crate) fn tick(elapsed: f64, last: f64, now: f64, active: bool, speed: f32) -> f64 {
    let dt = now - last;
    // A hidden/suspended player or a resumed app does not catch up lost time.
    if active && dt > 0.0 && dt <= 0.15 && speed.is_finite() {
        elapsed + dt * speed.clamp(0.0, 4.0) as f64
    } else { elapsed }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn default_stays_still_and_motion_is_continuous_bounded_and_independent() {
        assert_eq!(offset([0.02, 0.04], 0.0, 1, 5.0), [0.0; 2]);
        assert_eq!(offset([0.0, 0.0], 8.0, 1, 5.0), [0.0; 2]);
        let mut old = offset([0.02, 0.04], 8.0, 0, 0.0);
        for i in 0..1600 {
            let p = offset([0.02, 0.04], 8.0, 0, i as f64 / 100.0);
            assert!(p[0].abs() <= 0.02 && p[1].abs() <= 0.04);
            assert!((p[0] - old[0]).abs() < 0.001 && (p[1] - old[1]).abs() < 0.001);
            old = p;
        }
        assert_ne!(offset([0.02, 0.04], 8.0, 0, 1.0), offset([0.02, 0.04], 8.0, 1, 1.0));
    }
    #[test]
    fn stopped_unfocused_hidden_or_resuming_does_not_advance() {
        assert_eq!(tick(1.0, 1.0, 1.0, true, 1.0), 1.0);
        assert_eq!(tick(1.0, 1.0, 1.03, false, 1.0), 1.0);
        assert_eq!(tick(1.0, 1.0, 120.0, true, 1.0), 1.0);
        assert!((tick(1.0, 1.0, 1.03, true, 1.0) - 1.03).abs() < 1e-10);
    }
}
