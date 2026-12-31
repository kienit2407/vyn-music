//! Identity and deferred-replacement policy for explicit radio requests.
//! Ported from Vyn's `mobile_radio.rs` for headless core parity (upstream `db1d36eddd`).

/// Tracks an in-flight radio request so stale, cancelled, or superseded responses
/// can never overwrite a newer queue or restart the currently playing song.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RadioNotice<S> {
    pub ask: u64,
    pub generation: u64,
    pub seed: String,
    /// Same-current radio defers replacing the upcoming queue until an eligible result arrives.
    pub deferred: Option<S>,
}

/// How an incoming radio result should be applied to the queue.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RadioQueueDecision {
    Append,
    Replace,
    Empty,
    Changed,
}

impl<S: PartialEq> RadioNotice<S> {
    pub fn decision(&self, current: impl FnOnce() -> S, eligible: bool) -> RadioQueueDecision {
        match &self.deferred {
            None => RadioQueueDecision::Append,
            Some(before) if *before != current() => RadioQueueDecision::Changed,
            Some(_) if !eligible => RadioQueueDecision::Empty,
            Some(_) => RadioQueueDecision::Replace,
        }
    }

    pub fn matches(
        &self,
        ask: u64,
        pending: Option<u64>,
        generation: u64,
        current: Option<&str>,
        returned_seed: Option<&str>,
    ) -> bool {
        self.ask == ask
            && pending == Some(ask)
            && self.generation == generation
            && current == Some(self.seed.as_str())
            && returned_seed.is_none_or(|seed| seed == self.seed)
    }
}

/// Upstream `#1518`: continuous one-by-one related-track autoplay policy.
/// Instead of flooding the queue with a full radio batch, fetches and appends
/// one eligible related track whenever the listener reaches the tail of the queue.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ContinuousAutoplayPolicy {
    pub enabled: bool,
}

impl Default for ContinuousAutoplayPolicy {
    fn default() -> Self {
        Self { enabled: true }
    }
}

impl ContinuousAutoplayPolicy {
    /// Returns `true` when playback is on the final track with `Repeat::Off`
    /// and a single next related track should be queued.
    pub fn should_fetch_next(
        self,
        current_index: Option<usize>,
        queue_len: usize,
        repeat_off: bool,
    ) -> bool {
        if !self.enabled || !repeat_off || queue_len == 0 {
            return false;
        }
        let Some(idx) = current_index else {
            return false;
        };
        idx + 1 >= queue_len
    }

    /// Selects the first eligible related track that is not the current seed,
    /// not already present in the queue, and not in the recently played set.
    pub fn pick_next_related<'a>(
        self,
        seed_id: &str,
        candidates: &'a [crate::model::Track],
        already_queued_ids: &std::collections::HashSet<String>,
        recently_played_ids: &std::collections::HashSet<String>,
    ) -> Option<&'a crate::model::Track> {
        if !self.enabled {
            return None;
        }
        candidates.iter().find(|track| {
            track.id != seed_id
                && !already_queued_ids.contains(&track.id)
                && !recently_played_ids.contains(&track.id)
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::Track;
    use std::collections::HashSet;

    #[test]
    fn same_current_radio_only_replaces_unchanged_queue_on_eligible_result() {
        let original = vec!["seed", "manual-a", "manual-b"];
        let request = RadioNotice {
            ask: 5,
            generation: 9,
            seed: "seed".to_owned(),
            deferred: Some(original.clone()),
        };
        assert_eq!(
            request.decision(|| original.clone(), false),
            RadioQueueDecision::Empty
        );
        assert_eq!(
            request.decision(|| original.clone(), true),
            RadioQueueDecision::Replace
        );
        assert_eq!(
            request.decision(|| vec!["seed", "manual-b", "manual-a"], true),
            RadioQueueDecision::Changed
        );
        assert!(!request.matches(5, None, 9, Some("seed"), None));
        assert!(!request.matches(5, Some(5), 10, Some("seed"), Some("seed")));
        let non_deferred: RadioNotice<Vec<&str>> = RadioNotice {
            deferred: None,
            ..request
        };
        assert_eq!(
            non_deferred.decision(|| unreachable!(), false),
            RadioQueueDecision::Append
        );
    }

    #[test]
    fn continuous_autoplay_picks_one_related_track_at_tail_1518() {
        let policy = ContinuousAutoplayPolicy { enabled: true };
        assert!(!policy.should_fetch_next(Some(0), 3, true));
        assert!(!policy.should_fetch_next(Some(2), 3, false));
        assert!(policy.should_fetch_next(Some(2), 3, true));

        let make_track = |id: &str, title: &str| Track {
            id: id.to_owned(),
            title: title.to_owned(),
            ..Track::default()
        };
        let candidates = vec![
            make_track("seed", "Seed"),
            make_track("queued", "Already Queued"),
            make_track("recent", "Recently Played"),
            make_track("fresh_1", "Fresh Related 1"),
            make_track("fresh_2", "Fresh Related 2"),
        ];
        let queued = HashSet::from(["queued".to_owned()]);
        let recent = HashSet::from(["recent".to_owned()]);
        let picked = policy
            .pick_next_related("seed", &candidates, &queued, &recent)
            .expect("should pick first fresh related track");
        assert_eq!(picked.id, "fresh_1");
    }
}
