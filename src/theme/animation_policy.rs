//! OS Reduce Motion overrides the effective speed, not the saved app preference.
pub(super) fn effective(user: f32, system_reduce: bool, off: f32) -> f32 {
    if system_reduce { off } else { user }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn system_reduce_overrides_and_restores_saved_speed() {
        let saved = 2.5;
        assert_eq!(effective(saved, false, 1000.0), 2.5);
        assert_eq!(effective(saved, true, 1000.0), 1000.0);
        assert_eq!(effective(saved, false, 1000.0), 2.5);
        assert_eq!(saved, 2.5);
    }
    #[test]
    fn app_off_is_never_overridden_by_system_on_or_off() {
        assert_eq!(effective(1000.0, true, 1000.0), 1000.0);
        assert_eq!(effective(1000.0, false, 1000.0), 1000.0);
    }
}
