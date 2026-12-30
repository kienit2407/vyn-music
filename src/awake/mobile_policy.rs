//! A native foreground generation must receive a fresh request from the app.
//! No request while inactive; dropping the native window flag is lifecycle-owned.
#[derive(Default)]
pub(super) struct ScreenRequest {
    sent: Option<(u64, bool)>,
}
impl ScreenRequest {
    pub(super) fn next(&mut self, state: u64, selected_playing: bool) -> Option<(u64, bool)> {
        if state & 1 == 0 {
            self.sent = None;
            return None;
        }
        let next = (state >> 1, selected_playing);
        if self.sent == Some(next) {
            return None;
        }
        self.sent = Some(next);
        Some(next)
    }
    pub(super) fn retry(&mut self) {
        self.sent = None;
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn only_selected_active_playback_requests_display() {
        let mut p = ScreenRequest::default();
        assert_eq!(p.next(2, true), None); // inactive
        assert_eq!(p.next(5, false), Some((2, false))); // active idle
        assert_eq!(p.next(5, false), None);
        assert_eq!(p.next(5, true), Some((2, true)));
        assert_eq!(p.next(5, true), None);
        assert_eq!(p.next(5, false), Some((2, false))); // pause immediately
    }
    #[test]
    fn foreground_needs_fresh_request_even_if_playback_did_not_change() {
        let mut p = ScreenRequest::default();
        assert_eq!(p.next(3, true), Some((1, true)));
        assert_eq!(p.next(4, true), None);
        assert_eq!(p.next(7, true), Some((3, true)));
        // Even if the renderer skipped all background frames, generation invalidates sent.
        assert_eq!(p.next(11, true), Some((5, true)));
        p.retry();
        assert_eq!(p.next(11, true), Some((5, true)));
    }
}
