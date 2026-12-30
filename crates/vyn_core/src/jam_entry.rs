//! Identity of one room queue occurrence. No relay, transport or service access.

use serde::{Deserialize, Serialize};

/// An added occurrence of a song in the room's queue.
#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct QueueEntry {
    pub id: String,
    pub owner: String,
    pub by: Option<String>,
}

impl QueueEntry {
    pub fn new(owner: String, by: Option<String>) -> Self {
        Self {
            id: uuid::Uuid::new_v4().to_string(),
            owner,
            by,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::QueueEntry;
    use serde_json::json;

    #[test]
    fn new_preserves_owner_and_attribution_and_creates_distinct_v4_occurrences() {
        let first = QueueEntry::new("member".into(), Some("Fixture artist".into()));
        let second = QueueEntry::new("member".into(), Some("Fixture artist".into()));
        for id in [&first.id, &second.id] {
            let uuid = uuid::Uuid::parse_str(id).unwrap();
            assert_eq!(uuid.get_version_num(), 4);
        }
        assert_ne!(first.id, second.id);
        assert_eq!(first.owner, second.owner);
        assert_eq!(first.by, second.by);
    }

    #[test]
    fn legacy_occurrence_wire_shape_and_optional_attribution() {
        let fixture = json!({"id":"fixture-row","owner":"fixture-member","by":null});
        let parsed: QueueEntry = serde_json::from_value(fixture.clone()).unwrap();
        assert_eq!(serde_json::to_value(&parsed).unwrap(), fixture);
        let omitted: QueueEntry = serde_json::from_value(json!({
            "id":"fixture-row","owner":"fixture-member"
        }))
        .unwrap();
        assert_eq!(omitted, parsed);
    }
}
