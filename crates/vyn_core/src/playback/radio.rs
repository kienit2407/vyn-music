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

#[cfg(test)]
mod tests {
    use super::*;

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
}
