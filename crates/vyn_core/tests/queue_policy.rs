//! Compile and exercise the public core API as a downstream host, not with cfg(test)
//! on the library itself. Run once with and once without mobile-queue.
use vyn_core::{
    hidden::Hidden,
    model::{Target, Track},
    queue::{Entry, Queue, QueueList, Repeat, pauses_in},
};

fn track(id: &str) -> Track {
    Track {
        id: id.into(),
        title: format!("Fixture {id}"),
        ..Default::default()
    }
}

fn ids(q: &Queue) -> Vec<&str> {
    q.entries
        .iter()
        .map(|entry| entry.track.id.as_str())
        .collect()
}

#[test]
fn public_repeat_list_and_selection_contract() {
    assert!(Repeat::Off.next() == Repeat::All);
    assert!(Repeat::All.next() == Repeat::One);
    assert!(Repeat::One.next() == Repeat::Off);
    let album = QueueList::of(&Target::Album("fixture-album".into())).unwrap();
    assert_eq!(album, QueueList::Album("fixture-album".into()));
    assert!(pauses_in(Some(&album), Some(&album), false));
    assert!(!pauses_in(Some(&album), Some(&album), true));
    assert!(QueueList::of(&Target::Song(track("song"))).is_none());
}

#[test]
fn host_preserves_playlist_row_identity_and_undo_after_occurrence_removal() {
    let mut q = Queue::new(Repeat::Off);
    let rows = vec![
        Entry::listed(track("current"), "fixture-list", Some("r0".into())),
        Entry::listed(track("duplicate"), "fixture-list", Some("r1".into())),
        Entry::listed(track("duplicate"), "fixture-list", Some("r2".into())),
    ];
    assert!(q.replace(rows, 0, None));
    let remaining = q.entries[2].row.clone().unwrap();
    let removed = q.remove(1).unwrap();
    assert_eq!(ids(&q), ["current", "duplicate"]);
    assert!(std::sync::Arc::ptr_eq(
        q.entries[1].row.as_ref().unwrap(),
        &remaining
    ));
    assert_eq!(q.restore(removed, |id| id == "current"), Some(false));
    assert_eq!(ids(&q), ["current", "duplicate", "duplicate"]);
    assert_eq!(q.entries[1].row.as_ref().unwrap().set_id, "r1");
    assert!(std::sync::Arc::ptr_eq(
        q.entries[2].row.as_ref().unwrap(),
        &remaining
    ));
    assert_eq!(q.index, Some(0));
}

#[test]
fn public_saved_window_and_duplicate_provenance_roundtrip() {
    let mut q = Queue::new(Repeat::Off);
    let tracks: Vec<_> = (0..400).map(|i| track(&format!("fixture-{i}"))).collect();
    assert!(q.replace(tracks, 150, None));
    let (saved, position) = q.saved().unwrap();
    assert_eq!(saved.len(), 200);
    assert_eq!(position, 50);
    assert_eq!(saved[0].id, "fixture-100");
    assert_eq!(saved[199].id, "fixture-299");

    assert!(q.replace(vec![track("a"), track("b")], 0, None));
    q.add_radio("b", vec![track("duplicate"), track("another")]);
    q.enqueue(track("duplicate"));
    assert_eq!(ids(&q), ["a", "b", "duplicate", "duplicate", "another"]);
    let (tracks, idx) = q.saved().unwrap();
    let mut restored = Queue::new(Repeat::Off);
    restored.adopt_session(
        tracks,
        idx,
        q.saved_order(),
        q.saved_radio(),
        q.saved_queued(),
        q.saved_joined(),
    );
    assert_eq!(restored.saved_queued(), vec![2]);
    assert_eq!(restored.saved_radio(), vec![3, 4]);
    restored.enqueue(track("manual"));
    assert_eq!(
        ids(&restored),
        ["a", "b", "duplicate", "manual", "duplicate", "another"]
    );
}

#[cfg(feature = "mobile-queue")]
#[test]
fn real_mobile_feature_enables_local_provenance_and_nonmutating_navigation() {
    let wire = serde_json::to_string(&QueueList::MobileFiles).unwrap();
    assert_eq!(wire, r#""MobileFiles""#);
    assert_eq!(
        serde_json::from_str::<QueueList>(&wire).unwrap(),
        QueueList::MobileFiles
    );
    let mut q = Queue::new(Repeat::All);
    let hidden = Hidden {
        songs: ["hidden".to_owned()].into_iter().collect(),
        ..Default::default()
    };
    q.replace(
        vec![track("first"), track("hidden"), track("last")],
        0,
        None,
    );
    assert_eq!(q.offline_step(&hidden, true), Some(2));
    assert_eq!(q.index, Some(0));
    assert_eq!(q.offline_step(&hidden, false), None);
    q.index = Some(2);
    assert_eq!(q.offline_step(&hidden, true), Some(0));
    assert_eq!(q.offline_step(&hidden, false), Some(0));
    assert_eq!(q.current().unwrap().id, "last");
}

#[cfg(not(feature = "mobile-queue"))]
#[test]
fn default_host_does_not_decode_mobile_only_source_marker() {
    assert!(serde_json::from_str::<QueueList>(r#""MobileFiles""#).is_err());
}

#[cfg(feature = "mobile-queue")]
#[test]
fn feature_enabled_shuffle_and_radio_fence_preserve_current_and_chosen_rows() {
    use vyn_core::queue::MobileShuffle;
    let mut q = Queue::new(Repeat::Off);
    q.replace(
        vec![
            track("current"),
            track("a"),
            track("b"),
            track("c"),
            track("d"),
        ],
        0,
        None,
    );
    q.add_radio("d", vec![track("radio-1"), track("radio-2")]);
    q.play_next(track("manual"));
    let snapshot = q.radio_snapshot();
    assert!(snapshot == q.radio_snapshot());
    assert_eq!(MobileShuffle::Off.next(), MobileShuffle::Random);
    assert_eq!(MobileShuffle::Random.next(), MobileShuffle::Balanced);
    assert_eq!(MobileShuffle::Balanced.next(), MobileShuffle::Off);
    assert!(q.set_mobile_shuffle(MobileShuffle::Random, false, 42));
    assert!(snapshot != q.radio_snapshot());
    assert_eq!(q.index, Some(0));
    assert_eq!(ids(&q)[..2], ["current", "manual"]);
    assert!(q.reshuffle_mobile(false, 91));
    assert_eq!(ids(&q)[..2], ["current", "manual"]);
    assert!(q.set_mobile_shuffle(MobileShuffle::Off, false, 0));
    assert_eq!(ids(&q)[..2], ["current", "manual"]);
}

#[test]
fn public_hidden_artist_policy_can_allow_artist_own_list_without_unhiding() {
    let mut hidden = Hidden::default();
    hidden.set_artist(&["artist".into()], "Fixture artist", true);
    let mut own = track("own");
    own.artists.push(vyn_core::model::Link {
        name: "Fixture artist".into(),
        id: Some("artist".into()),
    });
    let mut q = Queue::new(Repeat::Off);
    q.replace(vec![track("current"), own], 0, None);
    assert!(hidden.by_artist(&q.entries[1].track));
    q.set_hidden_artist_list(true);
    assert!(q.advance_past(&hidden));
    assert_eq!(q.current().unwrap().id, "own");
    assert!(hidden.artist("artist"));
}
