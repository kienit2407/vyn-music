# Vyn Mobile 1.1.0 — Flutter + Rust Architecture

This directory is the Flutter mobile UI (`android` + `ios`) backed by Vyn's shared Rust audio/domain core via **Flutter Rust Bridge v2**.

## Repository Layout

```text
vyn-mobile-flutter-1.1.0/
├── crates/
│   ├── vyn_core/        # Pure headless Rust core (domain, queue, storage, playback, lyrics, DSP, playlist IO)
│   └── vyn_bridge/      # Safe FFI façade + optional FRB v2 bindings (`--features frb`)
├── flutter_app/
│   ├── android/         # Android host (API 26–36, arm64-v8a + armeabi-v7a)
│   ├── ios/             # iOS/iPadOS host (iOS 17.0+, background audio, staticlib FFI link)
│   ├── lib/
│   │   ├── app/         # VynApp, GoRouter 4-tab shell, AppLifecycleBridge, Riverpod providers
│   │   ├── core/        # AppFailure, CoreGateway, FrbCoreGateway (sole FRB import)
│   │   └── features/    # Clean Architecture feature modules (domain / data / presentation)
│   ├── test/            # Pure Dart, widget, architecture & live Rust FFI tests
│   └── scripts/         # QA/release host configuration (`configure_platforms.py`)
└── docs/migration/      # Approved migration plan, contracts & QA evidence
```

> Legacy `src/` and `mobile/` egui sources remain untouched on `migration/flutter-1.1.0` solely as behavioral reference and for the 69 selected-source baseline tests; they are retired at `v1.1.0` release (Phase 15).

## Local Verification Commands

```sh
# 1. Pure Rust core + bridge tests
cargo test --manifest-path crates/vyn_core/Cargo.toml --locked
cargo test --manifest-path crates/vyn_core/Cargo.toml --locked --features mobile-queue
cargo test --manifest-path crates/vyn_bridge/Cargo.toml --locked

# 2. Flutter static analysis & unit/widget/architecture tests
cd flutter_app
flutter analyze --no-pub lib/core/errors lib/core/bridge/core_gateway.dart lib/features lib/app test/core_smoke_test.dart test/phase5_architecture_test.dart
flutter test test/core_smoke_test.dart test/phase5_architecture_test.dart

# 3. Full FRB codegen + live Rust FFI test (requires flutter_rust_bridge_codegen 2.13.0)
flutter_rust_bridge_codegen generate
dart run build_runner build --delete-conflicting-outputs
cargo build --manifest-path ../crates/vyn_bridge/Cargo.toml --locked --features frb
VYN_BRIDGE_LIB_PATH=../crates/vyn_bridge/target/debug/libvyn_bridge.dylib flutter test
```
