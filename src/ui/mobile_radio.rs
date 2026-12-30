//! Identity of an explicit radio request on mobile. Never reuse feedback from an old queue.

#[derive(Clone, Debug)]
pub(super) struct Notice<S> {
    pub ask: u64,
    pub generation: u64,
    pub seed: String,
    /// Same-current radio replaces the upcoming queue only when a new list is ready.
    pub deferred: Option<S>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum QueueDecision {
    Append,
    Replace,
    Empty,
    Changed,
}

impl<S: PartialEq> Notice<S> {
    pub fn decision(&self, current: impl FnOnce() -> S, eligible: bool) -> QueueDecision {
        match &self.deferred {
            None => QueueDecision::Append,
            Some(before) if *before != current() => QueueDecision::Changed,
            Some(_) if !eligible => QueueDecision::Empty,
            Some(_) => QueueDecision::Replace,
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
        let request = Notice {
            ask: 5, generation: 9, seed: "seed".to_owned(), deferred: Some(original.clone()),
        };
        assert_eq!(request.decision(|| original.clone(), false), QueueDecision::Empty);
        assert_eq!(request.decision(|| original.clone(), true), QueueDecision::Replace);
        assert_eq!(request.decision(|| vec!["seed", "manual-b", "manual-a"], true), QueueDecision::Changed);
        assert_eq!(request.decision(|| vec!["seed", "manual-a", "manual-b", "new"], true), QueueDecision::Changed);
        assert_eq!(request.decision(|| vec!["seed"], false), QueueDecision::Changed);
        // Failure and cancellation never perform a replacement; stale results fail identity.
        assert!(!request.matches(5, None, 9, Some("seed"), None));
        assert!(!request.matches(5, Some(5), 10, Some("seed"), Some("seed")));
        // Model the actual result transaction: nothing but Replace may drop old entries.
        let mut queue = original.clone();
        if request.decision(|| queue.clone(), false) == QueueDecision::Replace {
            queue = vec!["seed", "new-result"];
        }
        assert_eq!(queue, original);
        if request.decision(|| queue.clone(), true) == QueueDecision::Replace {
            queue = vec!["seed", "new-result"];
        }
        assert_eq!(queue, vec!["seed", "new-result"]);
        let non_deferred: Notice<Vec<&str>> = Notice { deferred: None, ..request };
        assert_eq!(non_deferred.decision(|| unreachable!(), false), QueueDecision::Append);
    }

    #[test]
    fn radio_feedback_is_for_exact_request_queue_generation_and_seed() {
        let n: Notice<()> = Notice { ask: 5, generation: 9, seed: "abc123def45".to_owned(), deferred: None };
        assert!(n.matches(5, Some(5), 9, Some("abc123def45"), Some("abc123def45")));
        assert!(n.matches(5, Some(5), 9, Some("abc123def45"), None)); // failure
        assert!(!n.matches(4, Some(5), 9, Some("abc123def45"), Some("abc123def45")));
        assert!(!n.matches(5, Some(6), 9, Some("abc123def45"), Some("abc123def45")));
        assert!(!n.matches(5, None, 9, Some("abc123def45"), Some("abc123def45")));
        assert!(!n.matches(5, Some(5), 10, Some("abc123def45"), Some("abc123def45")));
        assert!(!n.matches(5, Some(5), 9, Some("different"), Some("abc123def45")));
        assert!(!n.matches(5, Some(5), 9, Some("abc123def45"), Some("different")));
        assert!(!n.matches(5, Some(5), 9, None, None));
    }
}
