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
   - Pure Rust (`crates/vyn_core`) compiles and tests locally with pinned `rustc 1.100.1`, placing temporary `CARGO_TARGET_DIR` outside the repo and cleaning after each run to protect limited Mac disk space.
   - Flutter + Android/iOS builds (Phase 4+) will run via GitHub Actions CI rather than requiring local mobile SDK installation on this Mac.
4. **Legacy egui UI Decoupling (Phase 2D+):**
   - `crates/vyn_core` is the sole core for Flutter 1.1.0. Legacy `src/` and `mobile/` egui sources remain intact only as behavioral reference and for the 69 selected-source baseline tests; the new Playback Owner is not wired back into the legacy egui loop (`src/ui/playback.rs`).
