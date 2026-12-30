# Vyn Core (migration slice A)

A standalone Rust domain crate for the Flutter migration. The original egui
mobile application consumes the same types through compatibility re-exports.
This crate does not construct playback or start network services.

Current ownership: media identity models (Thumb, Link, Track, Target), their
stable serde schemas and deterministic thumbnail selection/crop geometry;
hidden song/artist policy; room queue occurrence identity; the complete legacy
queue, Repeat and shuffle algorithms (including provenance, history, selection,
Undo and saved-window helpers). Room transport and playback I/O are still
outside the crate. Renderer-specific rectangles, provider-specific URL
formatting, remaining shelf/catalog types and their current locale policy stay
in the compatibility application until later reviewed slices.

The `mobile-queue` feature selects the existing Android/iOS queue behavior
explicitly, without any host OS detection in the core. The current mobile
Cargo manifest enables it on those two target families. Default builds preserve
the desktop selection; Linux can test both independently. The feature does not
start the engine or create a simulated mobile device.

Run the pinned test set from repository root:

```sh
cargo +1.100.1 test --locked --manifest-path crates/vyn_core/Cargo.toml
cargo +1.100.1 test --locked --manifest-path crates/vyn_core/Cargo.toml --features mobile-queue
python3 docs/migration/run_queue_oracle.py
cargo +1.100.1 tree --locked --manifest-path crates/vyn_core/Cargo.toml -e normal
cargo +1.100.1 fmt --manifest-path crates/vyn_core/Cargo.toml --all -- --check
```

The tests use synthetic data only. Dependency versions/checksums match the
legacy mobile lock; no Flutter or renderer dependency is present. This is not
yet a standalone playback engine, native service, FRB interface or app build.
See the repository migration documents and QA report for the outstanding gates.
