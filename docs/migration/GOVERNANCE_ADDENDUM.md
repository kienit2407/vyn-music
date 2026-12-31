# Governance & Handoff Addendum (From Commit [11])

`MIGRATION_PLAN.md` remains byte-identical to commit `[01]` (`41d934a`) so
`docs/migration/verify_phase0.py` stays reproducible against the original approved baseline.
This addendum records owner-approved governance updates agreed on 2026-12-31 before commit `[11]`.

## Approved Decisions

1. **Agent / Model Handoff:**
   - The previous cloud session (Astra 6.2 Extra High) is paused and handed over to **Google Antigravity** (Gemini Neon / Orchestrator) starting from commit `[11]`.
   - Every milestone continues to require independent review (via fresh subagent) and reproducible test evidence before advancing.
2. **Git Branch, Backup & Release Versioning:**
   - `main` and published tag `v1.0.3` (`c4d2b3235a829e02ae1ecddc76b78ca999632435`) remain immutable as the stable rollback anchor.
   - `migration/flutter-1.1.0` is backed up on `origin` (`https://github.com/kienit2407/vyn-music.git`).
   - Final Flutter release will merge to `main` and tag **`v1.1.0`** (never moving `v1.0.3`) only after full QA acceptance and explicit release approval.
3. **Build & Storage Strategy:**
   - Pure Rust (`crates/vyn_core`, `crates/vyn_bridge`) and Flutter Dart tests/analysis run locally on Mac (Flutter 3.41.6, Xcode, Android SDK, pinned `rustc 1.100.1`), placing temporary `CARGO_TARGET_DIR` outside the repo and cleaning build caches after each run to keep Mac disk space healthy.
   - GitHub Actions CI runs fast `rust-core` + `flutter-bridge-ffi` verification on pushes; heavy `android-debug` and `ios-build` cross-compile jobs run on explicit `workflow_dispatch` (or local Mac builds).
4. **Legacy egui UI Decoupling (Phase 2D+):**
   - `crates/vyn_core` is the sole core for Flutter 1.1.0. Legacy `src/` and `mobile/` egui sources remain intact only as behavioral reference and for the 69 selected-source baseline tests; the new Playback Owner is not wired back into the legacy egui loop (`src/ui/playback.rs`).
5. **Release Artifact Naming & User-Facing Selection Notes (From `v1.1.0` onward):**
   - Tagged release artifacts must include clear bitness/OS hints plus the version suffix so end users can pick the right file at a glance:
     - Android 64-bit (recommended, Android 8.0+ / API 26+): `Vyn-Android-64bit-arm64-v1.1.0-release.apk`
     - Android 32-bit (legacy 32-bit devices such as Galaxy J7, Android 8.0+ / API 26+): `Vyn-Android-32bit-armv7-v1.1.0-release.apk`
     - iOS / iPadOS (iOS/iPadOS 17.0+, unsigned for SideStore): `Vyn-iOS-17plus-v1.1.0-unsigned.ipa`
   - GitHub Release Notes must lead with a concise compatibility & download guide (Android 8.0+ 64-bit vs 32-bit guidance, iOS/iPadOS 17.0+ requirement, SideStore note) alongside matching `SHA256SUMS.txt` and `vyn-sidestore.json`. Applied when updating `.github/workflows/release.yml` for `v1.1.0` in Phase 15; `v1.0.3` remains untouched.
