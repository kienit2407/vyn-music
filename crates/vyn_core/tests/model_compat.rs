use serde_json::{Value, json};
use vyn_core::model::{Link, Target, Thumb, Track, UvBounds, pick, pick_thumb, square_crop_px};

// Synthetic payloads model the 1.0.3 serde wire shape, not real user or catalog data.
const LEGACY_MINIMAL: &str = r#"{"id":"fixture","title":"Synthetic","artists":[],"album":null,"duration":null,"thumbs":[],"track_nr":null,"plays":null}"#;

fn legacy_full() -> Value {
    json!({
        "id": "fixture-2",
        "title": "Âm thanh kiểm thử",
        "artists": [{"name": "A", "id": null}, {"name": "B", "id": "artist-b"}],
        "album": {"name": "Fixture collection", "id": "album-c"},
        "duration": 90,
        "thumbs": [{"url": "fixture://cover", "width":1280,"height":720}],
        "track_nr": 2,
        "plays": 123456789012_u64,
        "music_video": true,
        "video": true,
        "explicit": true,
        "stands_for": "fixture-alias"
    })
}

#[test]
fn minimal_legacy_wire_shape_preserves_nulls_and_omits_optional_flags() {
    let t: Track = serde_json::from_str(LEGACY_MINIMAL).unwrap();
    assert_eq!(t.id, "fixture");
    assert_eq!(t.title, "Synthetic");
    assert!(t.artists.is_empty() && t.thumbs.is_empty());
    assert!(!t.has_video() && !t.explicit && t.stands_for.is_none());
    assert_eq!(t.artist_line(), "");
    assert_eq!(t.first_artist_id(), None);
    assert_eq!(serde_json::to_string(&t).unwrap(), LEGACY_MINIMAL);
}

#[test]
fn full_legacy_wire_shape_preserves_fields_and_artist_order() {
    let fixture = legacy_full();
    let t: Track = serde_json::from_value(fixture.clone()).unwrap();
    assert!(t.has_video() && t.video && t.music_video && t.explicit);
    assert_eq!(t.artist_line(), "A, B");
    assert_eq!(t.first_artist_id(), Some("artist-b"));
    assert_eq!(t.duration, Some(90));
    assert_eq!(t.plays, Some(123456789012));
    assert_eq!(t.stands_for.as_deref(), Some("fixture-alias"));
    assert_eq!(serde_json::to_value(t).unwrap(), fixture);
}

#[test]
fn old_music_video_flag_without_video_flag_still_enables_video() {
    let mut fixture = legacy_full();
    fixture.as_object_mut().unwrap().remove("video");
    let t: Track = serde_json::from_value(fixture.clone()).unwrap();
    assert!(t.music_video && !t.video && t.has_video());
    assert_eq!(serde_json::to_value(t).unwrap(), fixture);
    let flag_only = Track {
        video: true,
        ..Default::default()
    };
    assert!(flag_only.has_video());
}

#[test]
fn wire_missing_optional_fields_still_decode_and_unknown_ones_are_ignored() {
    let t: Track = serde_json::from_value(json!({
        "id":"fixture", "title":"Synthetic", "artists":[], "thumbs":[],
        "future_field":"unknown"
    }))
    .unwrap();
    assert_eq!(serde_json::to_string(&t).unwrap(), LEGACY_MINIMAL);
}

#[test]
fn invalid_required_fields_are_rejected_instead_of_inventing_data() {
    let good: Value = serde_json::from_str(LEGACY_MINIMAL).unwrap();
    for key in ["id", "title", "artists", "thumbs"] {
        let mut fixture = good.clone();
        fixture.as_object_mut().unwrap().remove(key);
        assert!(serde_json::from_value::<Track>(fixture).is_err(), "{key}");
    }
    let mut fixture = good;
    fixture["duration"] = json!(-1);
    assert!(serde_json::from_value::<Track>(fixture).is_err());
}

#[test]
fn target_variants_and_nested_link_encoding_stay_external_tagged() {
    let full = legacy_full();
    let track: Track = serde_json::from_value(full.clone()).unwrap();
    let fixtures = [
        (Target::Song(track), json!({"Song": full})),
        (Target::Album("a".into()), json!({"Album":"a"})),
        (Target::Playlist("p".into()), json!({"Playlist":"p"})),
        (Target::Artist("r".into()), json!({"Artist":"r"})),
    ];
    for (target, wire) in fixtures {
        assert_eq!(serde_json::to_value(&target).unwrap(), wire);
        assert_eq!(serde_json::from_value::<Target>(wire).unwrap(), target);
    }
    let link: Link = serde_json::from_value(json!({"name":"Fixture"})).unwrap();
    assert_eq!(
        serde_json::to_value(link).unwrap(),
        json!({"name":"Fixture","id":null})
    );
}

fn thumb(w: u32, h: u32, id: &str) -> Thumb {
    Thumb {
        width: w,
        height: h,
        url: id.into(),
    }
}

#[test]
fn uv_and_pixel_crop_preserve_square_landscape_letterbox_thresholds_and_zero_size() {
    let cases = [
        (
            500,
            500,
            UvBounds {
                min: [0.0, 0.0],
                max: [1.0, 1.0],
            },
            None,
        ),
        (
            1280,
            720,
            UvBounds {
                min: [0.21875, 0.0],
                max: [0.78125, 1.0],
            },
            Some((280, 0, 720)),
        ),
        (
            400,
            300,
            UvBounds {
                min: [0.21875, 0.125],
                max: [0.78125, 0.875],
            },
            Some((87, 37, 225)),
        ),
        (
            120,
            100,
            UvBounds {
                min: [0.0, 0.0],
                max: [1.0, 1.0],
            },
            None,
        ),
        (
            160,
            100,
            UvBounds {
                min: [0.265625, 0.125],
                max: [0.734375, 0.875],
            },
            Some((42, 12, 75)),
        ),
        (
            200,
            100,
            UvBounds {
                min: [0.25, 0.0],
                max: [0.75, 1.0],
            },
            Some((50, 0, 100)),
        ),
        (
            100,
            200,
            UvBounds {
                min: [0.0, 0.0],
                max: [1.0, 1.0],
            },
            None,
        ),
        (
            100,
            0,
            UvBounds {
                min: [0.0, 0.0],
                max: [1.0, 1.0],
            },
            None,
        ),
        (
            0,
            0,
            UvBounds {
                min: [0.0, 0.0],
                max: [1.0, 1.0],
            },
            None,
        ),
    ];
    for (w, h, expected_uv, expected_pixels) in cases {
        let actual = thumb(w, h, "crop").square_uv_bounds();
        for (a, b) in actual
            .min
            .into_iter()
            .chain(actual.max)
            .zip(expected_uv.min.into_iter().chain(expected_uv.max))
        {
            assert!((a - b).abs() < 1.0e-6, "UV {w}x{h}: {actual:?}");
        }
        assert_eq!(square_crop_px(w, h), expected_pixels, "{w}x{h}");
    }
}

#[test]
fn choose_smallest_effective_crop_then_largest_and_handle_empty() {
    let thumbs = [
        thumb(1280, 720, "wide"),
        thumb(600, 450, "letterbox"),
        thumb(480, 480, "square"),
    ];
    assert_eq!(pick(&thumbs, 300), Some("letterbox"));
    assert_eq!(pick(&thumbs, 400), Some("square"));
    assert_eq!(pick(&thumbs, 600), Some("wide"));
    assert_eq!(pick(&thumbs, 10000), Some("wide"));
    assert_eq!(pick_thumb(&[], 200), None);
    assert_eq!(pick(&[], 200), None);
    // The original min/max iterator tie behavior matters when media metadata is repeated.
    let ties = [thumb(300, 300, "first"), thumb(300, 300, "last")];
    assert_eq!(pick(&ties, 300), Some("first"));
    assert_eq!(pick(&ties, 301), Some("last"));
}
