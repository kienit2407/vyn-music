use serde_json::{Value, json};
use vyn_core::session::{RestoreDisposition, SESSION_KEY, Session};

const TRACK: &str = r#"{"id":"fixture-a","title":"Fixture A","artists":[],"album":null,"duration":null,"thumbs":[],"track_nr":null,"plays":null}"#;

fn minimal() -> String {
    format!(r#"{{"queue":[{TRACK}],"index":0,"position_ms":5000,"duration_ms":0}}"#)
}

#[test]
fn defaulted_fields_and_wire_order_match_old_desktop_or_mobile() {
    let session: Session = serde_json::from_str(&minimal()).unwrap();
    assert_eq!(SESSION_KEY, "session");
    assert_eq!(session.listened_at, 0);
    assert_eq!(session.queue[0].id, "fixture-a");
    assert!(session.playing_as.is_none() && session.unshuffled.is_none());
    assert!(session.mixed.is_empty() && session.queue_manual_rows.is_empty());
    assert_eq!(
        session.restore_disposition(false),
        RestoreDisposition::Paused
    );
    let actual = serde_json::to_string(&session).unwrap();
    #[cfg(not(feature = "mobile-queue"))]
    let expected = format!(
        r#"{{"queue":[{TRACK}],"index":0,"position_ms":5000,"duration_ms":0,"listened_at":0}}"#
    );
    #[cfg(feature = "mobile-queue")]
    let expected = format!(
        r#"{{"queue":[{TRACK}],"index":0,"position_ms":5000,"duration_ms":0,"mobile_closed":false,"listened_at":0,"mobile_shuffle_mode":"Off","mobile_shuffle_pins":[]}}"#
    );
    assert_eq!(actual, expected);
}

#[test]
fn full_session_keeps_occurrence_relative_flags_and_wire_order() {
    // Duplicate occurrences have separate saved radio/manual positions.
    let fields = [
        format!(r#""queue":[{TRACK},{TRACK},{TRACK}]"#),
        r#""index":1"#.into(),
        r#""position_ms":42"#.into(),
        r#""duration_ms":120000"#.into(),
        #[cfg(feature = "mobile-queue")]
        r#""mobile_closed":true"#.into(),
        r#""listened_at":7"#.into(),
        format!(r#""playing_as":{TRACK}"#),
        r#""unshuffled":["fixture-a","fixture-a","fixture-a"]"#.into(),
        #[cfg(feature = "mobile-queue")]
        r#""mobile_shuffle_mode":"Balanced""#.into(),
        #[cfg(feature = "mobile-queue")]
        r#""mobile_shuffle_pins":["fixture-a"]"#.into(),
        r#""mixed":["mixed-id"]"#.into(),
        r#""queue_radio_rows":[2]"#.into(),
        r#""queue_manual_rows":[1]"#.into(),
        r#""queue_joined_ids":["fixture-a"]"#.into(),
        r#""list":{"Playlist":"fixture-playlist"}"#.into(),
    ];
    let wire = format!("{{{}}}", fields.join(","));
    let s: Session = serde_json::from_str(&wire).unwrap();
    assert_eq!(s.index, 1);
    assert_eq!(s.position_ms, 42);
    assert_eq!(s.duration_ms, 120000);
    assert_eq!(s.queue.len(), 3);
    assert_eq!(s.queue_radio_rows, vec![2]);
    assert_eq!(s.queue_manual_rows, vec![1]);
    assert_eq!(s.queue_joined_ids, vec!["fixture-a"]);
    assert_eq!(s.playing_as.as_ref().unwrap().id, "fixture-a");
    assert_eq!(serde_json::to_string(&s).unwrap(), wire);
}

#[test]
fn malformed_or_missing_required_fields_are_not_silently_defaulted() {
    let old: Value = serde_json::from_str(&minimal()).unwrap();
    for key in ["queue", "index", "position_ms", "duration_ms"] {
        let mut v = old.clone();
        v.as_object_mut().unwrap().remove(key);
        assert!(serde_json::from_value::<Session>(v).is_err(), "{key}");
    }
    let mut invalid = old;
    invalid["duration_ms"] = json!(-1);
    assert!(serde_json::from_value::<Session>(invalid).is_err());
    assert!(serde_json::from_str::<Session>("{truncated").is_err());
}

#[test]
fn invalid_selection_and_new_explicit_filter_remain_ignored() {
    let mut session: Session = serde_json::from_str(&minimal()).unwrap();
    session.index = 99;
    assert_eq!(
        session.restore_disposition(false),
        RestoreDisposition::Ignore
    );
    session.index = 0;
    session.queue[0].explicit = true;
    assert_eq!(
        session.restore_disposition(true),
        RestoreDisposition::Ignore
    );
    assert_eq!(
        session.restore_disposition(false),
        RestoreDisposition::Paused
    );
}

#[cfg(feature = "mobile-queue")]
#[test]
fn dismissed_mobile_session_is_queue_only_never_auto_play() {
    let mut session: Session = serde_json::from_str(&minimal()).unwrap();
    assert!(!session.mobile_closed);
    session.mobile_closed = true;
    session.list = Some(vyn_core::queue::QueueList::MobileFiles);
    let wire = serde_json::to_string(&session).unwrap();
    let mut back: Session = serde_json::from_str(&wire).unwrap();
    assert!(back.mobile_closed);
    assert_eq!(
        back.restore_disposition(false),
        RestoreDisposition::QueueOnlyClosed
    );
    assert_eq!(back.queue.len(), 1);
    assert_eq!(back.position_ms, 5000);
    back.queue[0].explicit = true;
    assert_eq!(back.restore_disposition(true), RestoreDisposition::Ignore);
    back.index = 5;
    assert_eq!(back.restore_disposition(false), RestoreDisposition::Ignore);
}

#[cfg(not(feature = "mobile-queue"))]
#[test]
fn desktop_ignores_old_mobile_markers_except_unsupported_source_variant() {
    let mut v: Value = serde_json::from_str(&minimal()).unwrap();
    v["mobile_closed"] = json!(true);
    v["mobile_shuffle_mode"] = json!("Balanced");
    let session: Session = serde_json::from_value(v.clone()).unwrap();
    assert_eq!(
        session.restore_disposition(false),
        RestoreDisposition::Paused
    );
    let wire = serde_json::to_string(&session).unwrap();
    assert!(!wire.contains("mobile_"));
    v["list"] = json!("MobileFiles");
    assert!(serde_json::from_value::<Session>(v).is_err());
}
