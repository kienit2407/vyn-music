//! A-B repeat loop policy (millisecond precision, crossfade/rate margin, cooldown).
//! Ported from Vyn's `src/ui/ab_loop.rs` with zero GUI dependencies.

/// Shortest allowed loop span: 2 seconds (keeps seeks distinct from micro-jitter).
pub const AB_MIN_LEN_MS: u64 = 2_000;

/// Cooldown after issuing a loop-back seek so delayed position ticks do not double-seek.
pub const AB_LOOP_COOLDOWN_MS: u64 = 500;

/// A looping stretch of a single track/upload (`start_ms` .. `end_ms`).
/// Activates once `end_ms` is set and at least `AB_MIN_LEN_MS` after `start_ms`.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct AbLoop {
    pub track_id: String,
    pub start_ms: u64,
    pub end_ms: Option<u64>,
}

impl AbLoop {
    pub fn new(track_id: impl Into<String>) -> Self {
        Self {
            track_id: track_id.into(),
            start_ms: 0,
            end_ms: None,
        }
    }

    /// Set loop start at `at_ms`. Clears `end_ms` if it would become closer than `AB_MIN_LEN_MS`.
    pub fn set_start(&mut self, at_ms: u64) {
        self.start_ms = at_ms;
        if self.end_ms.is_some_and(|end| {
            end.checked_sub(self.start_ms)
                .is_none_or(|len| len < AB_MIN_LEN_MS)
        }) {
            self.end_ms = None;
        }
    }

    /// Set loop end at `at_ms`, clamped to `latest_allowed_ms` (crossfade + safety margin).
    /// Returns `false` (leaving state unchanged) if `at_ms` was valid after `start_ms` but
    /// clamping pushed it too close to `start_ms`.
    pub fn set_end(&mut self, at_ms: u64, latest_allowed_ms: Option<u64>) -> bool {
        let clamped = latest_allowed_ms.map_or(at_ms, |latest| at_ms.min(latest));
        let raw_fits = at_ms
            .checked_sub(self.start_ms)
            .is_some_and(|len| len >= AB_MIN_LEN_MS);
        let clamped_fits = clamped
            .checked_sub(self.start_ms)
            .is_some_and(|len| len >= AB_MIN_LEN_MS);
        if clamped < at_ms && raw_fits && !clamped_fits {
            return false;
        }
        if !clamped_fits {
            self.start_ms = 0;
        }
        self.end_ms = (clamped >= AB_MIN_LEN_MS).then_some(clamped);
        true
    }

    /// Active `(start_ms, effective_end_ms)` stretch once clamped for current crossfade/rate.
    pub fn active_stretch(&self, latest_allowed_ms: Option<u64>) -> Option<(u64, u64)> {
        let raw_end = self.end_ms?;
        let end = latest_allowed_ms.map_or(raw_end, |latest| raw_end.min(latest));
        end.checked_sub(self.start_ms)
            .filter(|&len| len >= AB_MIN_LEN_MS)
            .map(|_| (self.start_ms, end))
    }
}

/// Latest position a loop can safely end before crossfade or EOF overrun.
/// Tracks shorter than `2 * effective_fade` are not crossfaded (matches Vyn's audio engine).
pub fn loop_latest_ms(duration_ms: u64, rate: f32, crossfade_ms: u64) -> Option<u64> {
    if duration_ms == 0 {
        return None;
    }
    let safe_rate = if rate.is_finite() {
        f64::from(rate.clamp(0.25, 4.0))
    } else {
        1.0
    };
    let raw_fade = (crossfade_ms as f64 * safe_rate).round() as u64;
    let fade = if duration_ms > raw_fade.saturating_mul(2) {
        raw_fade
    } else {
        0
    };
    let safety_margin = (500.0 * safe_rate).round() as u64;
    Some(duration_ms.saturating_sub(fade.saturating_add(safety_margin)))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ab_loop_min_len_crossfade_margin_and_start_reset() {
        let mut l = AbLoop::new("t1");
        l.set_start(10_000);
        assert!(l.set_end(20_000, Some(90_000)));
        assert_eq!(l.active_stretch(Some(90_000)), Some((10_000, 20_000)));

        // Moving start past end - MIN_LEN clears end.
        l.set_start(19_000);
        assert_eq!(l.end_ms, None);
        assert_eq!(l.active_stretch(Some(90_000)), None);

        // End before start + MIN_LEN resets start to 0 if >= MIN_LEN.
        assert!(l.set_end(5_000, Some(90_000)));
        assert_eq!(l.start_ms, 0);
        assert_eq!(l.end_ms, Some(5_000));

        // Crossfade latest_ms leaves room for fade + 500ms * rate.
        assert_eq!(loop_latest_ms(60_000, 1.0, 5_000), Some(54_500));
        // Short track (<= 2 * fade) does not crossfade, only 500ms margin.
        assert_eq!(loop_latest_ms(8_000, 1.0, 5_000), Some(7_500));
    }
}
