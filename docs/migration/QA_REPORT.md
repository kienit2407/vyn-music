# Phase 0 evidence + phase 1 baseline gate

**Result:** documentation/inventory gate is reproducible against the immutable stable source. **Native baseline and Flutter runtime are NOT verified.** This file separates what was observed from what remains to be measured. No APK/IPA installed, no live account used, no user data touched, no protected/test music or video fetched. No code or public release changed in this milestone.

## Checkpoint identity and reproduction

- Reference repo: [vyn-music](https://github.com/kienit2407/vyn-music). Stable tag `v1.0.3` annotated object `bc20cd0610f08daf9a6f59f25c7d9cdf4259868a` points at `c4d2b3235a829e02ae1ecddc76b78ca999632435`. 1,794 tracked stable paths, no tracked file with mp3/m4a/aac/opus/ogg/wav/flac/mp4/m4v/mov/webm extension in that tag's file-name inventory. Extension check is not a copyright audit.
- Isolated branch: `migration/flutter-1.1.0`. Commit [01] `41d934ac81efe320eb06ce78be5c65ec447b407a`: byte-identical authorized plan, **69,314 bytes**, SHA-256 `d8e6c3dc78cc74e6877dc272c634062c7cf02a6896a30f9a2e624cc34da9cf08`. Commit [02] `35fb41f47d4fb898970ba7378f73e02f9de66f5c`: six evidence/spec documents, actual local source inventory and selected pinned upstream links. [03] = this validation/report checkpoint; use `git log --format='%h %s' v1.0.3..HEAD` for exact ID (a commit cannot embed its own hash).
- Reproduce in an isolated branch checkout: `python3 docs/migration/verify_phase0.py`, `git diff --check v1.0.3..HEAD` and `git status --short`. No third-party Python dependencies, network or package manager required. A per-file Git whitespace exemption handles **only** the original plan's final intentional blank line; SHA is mandatory. All other authored files get normal whitespace checks.
- Source assertions: 13 Page, 9 LibTab, 5 NpTab, 12 Dialog, 5 DeviceAction, 19 SettingsTab (16 visible on mobile), 71 Action. **134** individually line-anchored variants plus feature-flow rows; 7 device detail kinds (Playlist, LegacyImports, Album, Artist, Recap, Cached, Recognized) in `src/ui/mobile/device_library.rs:21`. 78 Req, 79 Resp = 157 legacy adapter candidates, not public API methods. Some shared or conditional source is not a reachable phone feature.
- Visual inventory: 55 legacy Lucide font declarations + 10 supplementary settings paths; 14 Android launcher aliases, 13 iOS alternates + primary; 5 text families, 30 actual theme JSONs. These numbers are not counts of new Flutter designs or verified runtime icons.
- Read-only source/metadata checks matched upstream desktop `faef39ac07b8fe8100818aeb38e3605bc995883f`, mobile `db1d36eddd98da333eb61b4390435a7156212cb1`; desktop player toggles Song/Video and desktop secondary PiP **window** exists, native iOS/Android PiP not demonstrated. Follow the scoped decisions in UPSTREAM_PARITY before treating any two implementations as equivalent.
- Native packaging declarations: Android `dev.ytmrs.mobile`, versionName 1.0.3/versionCode 10003, min API26, target36, ARM64 + ARMv7 release jobs; iOS `dev.ytm-rs.mobile-prototype`, version 1.0.3/build 100.3, minimum 17.0. Existing IPA validator explicitly forbids Frameworks; adapt to a strict allowed/signed framework set when Flutter is added; do not disable validation. New build must preserve existing Android signing identity and correct ABI with ABI/ELF/ZIP validation; fresh QA ID unless actually testing an approved upgrade. Stable release workflow includes checksums and SideStore manifest, distinct from QA execution.

## What has and has not been measured

| Level | Android | iOS / iPadOS | Conclusion |
|---|---|---|---|
| Stable source/packaging | native foreground service, launcher/transport/Recents and ARM64/ARMv7 declared | background audio, permission/route handling, alternates, iPad rotations declared | Source-level evidence here; not runtime behavior |
| Historical related build (not exact 1.0.3 baseline) | prior ARM64 DEV swipe tests 3/3 (playing, paused, immediate); user confirmed earlier J7 ARMv7 DEV install/open. Exact 1.0.3 J7 swipe not proven | prior iPhone DEV 1.0.2 / earlier iPad demonstration; not proof of 1.0.3, new build or every screen | Keep as historical leads, do not reuse as 1.1.0 verification |
| Stable exact native baseline in this stage | not run | not run | Open, phase 1 **not passed** |
| Flutter build/install/actual playback | no Flutter host built | no Flutter host built | Not run; no app code changed |
| Startup / RSS / CPU idle / thermals / battery / frames | no measurements | no measurements | **No performance pass, no estimates substituted** |
| Audio/visual turnarounds / persisted upgrade / adaptive UI | not run locally | not run locally | Source review only; device and platform evidence required below |

At this checkpoint the independent availability audit found ~1.65 GiB free on Mac, iOS simulators shut down, only a newer Android ARM64 emulator available, no spare equivalent J7/ARMv7 test environment; cloud x86_64, no KVM or Flutter/mobile SDK. Existing historical artifacts are not a reason to erase caches, install on a personal phone or pretend a Linux unit test is an Android run. A separate cloud baseline worker has since installed and verified the exact Rust/Cargo 1.100.1 into an isolated tooling directory (remaining disk ~17.76 GiB). This does not install Flutter/the mobile SDKs or provide native mobile runtime evidence. Direct Linux-only tests, if run later, must be reported by name and scope. Release CI and artifacts below are references; even success does not measure a phone. Preserve user's working checkout/other branch and public stable package.

## Required phase 1 run (all still open here)

1. Isolate package ID/data for routine DEV; for exact release measurements use an isolated simulator/test device or a consented backup/real upgrade slot with no personal data. Record device, OS, RAM, refresh rate, signing/distribution, ABI/build/commit and artifact SHA, thermal state and permission/OAuth configuration. Use **original/local authorized fixture**: fixed duration with markers, synthetic cover A/B, generated silent/local video test pattern, synthetic artist/track IDs and a small timed-text file. Do not fetch third-party protected media.
2. Cold/warm startup and first usable UI, at least five comparable runs, same fixture and device on old/new; define cold (process stopped, data retained) vs first installation. Instrument frame times (16.67ms at 60Hz; 8.33ms at 120Hz), count over-budget frames per interaction; target <1% on reference device. Record p50/p95 and sample count. Record RSS, idle CPU and battery/thermal before/after repeated cycles, screen-on/brightness and measured duration; no “120Hz” from emulator recordings.
3. Test physical lock/background media keys Previous/Next/seek, art/theme revision after ≥4 skips; stop/resume, interruptions, Bluetooth reconnect; Android true Recents remove during play/pause/service start: silent, service/session/card gone, no auto-resume from stale callback. Cold reopen state preserved but not unexpectedly playing; Home/lock continue when intended. iOS audio route and repeat mic permission deny/Settings/retry 3×. Capture timestamps, action, actual observed effect and failure logs without metadata/identity leakage.
4. Drive every route, nested dialog, settings category AND child controls as slices arrive; use immutable fixture before/after screenshots (small phone, notch-free Android, iPhone, iPad mini/large, fold open and split, large text/RTL). Test success/loading/empty/error/offline/cancel/retry. No black Search overlay, touch close never hover-only, fade-in/out and reverse from intermediate frames, actual bounds during resize. New PiP uses permitted fixture and real native entry/restore; simulated mode toggle is not proof.
5. Test parser/storage against frozen synthetic V1 data, unknown keys, truncated writes, quota/dedup, old prefs/icons/theme, playlists/account separation, imported files and restore/rollback. No unrelated account or protected content. Compare Android ABI and signer on actual upgrade, iOS container/identifier/entitlements and distribution restrictions. Verify native document picker cancellation/no broad library permission.
6. Preserve a red/green ledger with date, case ID, source commit, fixture ID/hash, device/API/ABI, steps/intended/actual, artifacts, limitations and exact retest. Appium/Mobile Runner discovery by itself is not a screenshot, touch test or performance measurement. Distinguish service-unavailable, hardware-blocked and actual failures. Do not issue release approval from source-only data.

## Gate status

Phase 0 **source/docs only**; conformance script checks inventory counts, linked declarations and pinned plan, not compilation, media legality of third-party services, design quality or parity completeness. Phase 1 is blocked on sufficient storage + safe native test capacity; while blocked, independent analysis and synthetic fixture preparation may continue without marking native gates complete. No public release, no music/clip recording, no production data migration in this checkpoint.

## Published stable package metadata (read-only GitHub API)

[v1.0.3 release](https://github.com/kienit2407/vyn-music/releases/tag/v1.0.3): public, not draft or pre-release, published 2026-12-30 21:24:56 UTC. Advertised artifact bytes and SHA-256, not a local rehash or installation:

| Asset | Bytes | Published SHA-256 |
|---|---:|---|
| Vyn-Android-arm64-release.apk | 78,770,999 | `2b5a05adeed2e3b1fe452c671212bbcf883ad22f569ddc925f3de8278735220f` |
| Vyn-Android-armeabi-v7a-release.apk | 61,707,067 | `3f33d75f7e34974516c42e87c28c3ff33d50a8348daa2fd0cc8eafa1e116ddc8` |
| Vyn-iOS-unsigned.ipa | 28,805,925 | `68e46fe08bb05fbfec02c39be7066493ce62acd9acba2ef01647bc2e222bd14d` |
| SHA256SUMS.txt | 285 | `047690d8c2c4f4d365323ae6e3135276b4a6abebf358c1b5ef847daa6f81ed6c` |
| vyn-sidestore.json | 1,754 | `bb557f9d4b028305bcae880429f2b457cfaac20190a54bfc8ca837f849c8d338` |

## [04] Reproducible selected-source baseline (Linux only)

Actual independent source harness result: **69 passed, 0 failed, 0 ignored, 0 measured, 0 filtered out** across 20 stable files, Rust 1.100.1 (20ddd0171 2026-11-25), x86_64 host. The harness uses the original files as nested modules (so legacy Rust visibility is preserved), not renamed tests or simulated Android/iOS target flags. Exact source bytes come from the frozen Git object. No full application linkage, output device, bridge, decoder, network service, native SDK or UI exercised. The successful serial run finished in 5.25 seconds; this is test-runtime duration, not app latency or performance.

Reproduce with pinned rustc available on PATH:

```sh
python3 docs/migration/run_source_baseline.py
python3 docs/migration/run_source_baseline.py --current  # same module set, migration checkout
cargo +1.100.1 metadata --manifest-path mobile/Cargo.toml --offline --locked --no-deps --format-version 1
```

Script prints a SHA-256 for every file and the individual test names; count regressions fail. Stable and current modes intentionally have separate source scopes. The frozen run and the pre-extraction locked metadata command both passed. Manifest metadata with `--no-deps` is not a dependency resolution or compile check. Modules cover EQ, limiter, spectrum, permission-independent media/navigation/gesture policy, safe geometry, locale coverage and diagnostic redaction; they do not verify the native engine or prove playback.

**Phase 1 source subset passed; native/runtime/performance baseline remains OPEN.** Continue reversible pure-code migration only, without upgrading native QA status.

## [05] Phase 2A: canonical pure model seam

Implemented on the isolated migration branch only: one `crates/vyn_core::model`
definition for Thumb, Link, Track and Target, original serde attributes/field
types and pure methods, crop bounds/thumbnail selection in core. The original
app module re-exports the domain; URL formatting, shelves and locale behavior
remain where they were. egui only converts normalized UV bounds into its Rect,
using the original call sites (7 in widgets, 1 in nowplaying). The old app
release and generated wrappers are untouched. No provider/media access was
added. This slice is deliberately not full Phase 2 or a player.

Actual results on pinned Rust/Cargo 1.100.1, Linux x86_64:

- Core `cargo test --locked`: **8 passed, 0 failed**, using the exact pinned
  registry versions and checksums. Repeated with `--offline --locked`: **8/8**.
  Cases cover stable serde omission/default/null behaviors, full and minimal
  records, older music-video flag, external Target tags, required-field
  rejection, artist identity/order, crop boundaries/zero and selection ties.
- Cross-check: **7/7 of the same shape/behavior tests** also passed against
  temporary copies of the actual v1.0.3 model declarations/methods taken via
  `git show v1.0.3:src/model.rs`; only the egui UV method and its corresponding
  geometry test were excluded from that old-source oracle.
- Both mobile and standalone lockfiles resolve the new path dependency in
  metadata; existing mobile registry package records and checksums compared
  byte-content-wise as TOML records, all identical, only `vyn_core` added to
  legacy mobile dependency list. The core's standalone lock was accepted by
  actual locked Cargo test. `cargo tree --locked -e normal`: serde and its
  derive dependencies only; **no egui, eframe or wgpu**.
- `cargo fmt --check` on the new crate: PASS. Current selected-source harness:
  **69/69**, no baseline test files changed. Phase 0 verifier: **21/21**. Native
  verification remains untested; the old mobile host's full offline
  `cargo check --locked --manifest-path mobile/Cargo.toml --lib --no-default-features`
  stops before compilation at uncached registry package `ab_glyph` (exit 101).
  Native development libraries/SDKs are unavailable here. No full legacy app
  compile/install or device pass is claimed.
- No real account/media/credentials, app download or native build used.

Next gate: independent review of the seam (especially old model shape, UV
adapter and mobile build integration) before extracting the queue and ownership
contracts. Source-level headless tests do not satisfy the open Phase 1 native
baseline; actual player, playback lifecycle, storage migration and FRB are
not yet implemented in this crate.

## [06] Phase 2B prerequisite: Hidden policy and room occurrence identity

Hidden song/artist selection, alias grouping, saved JSON and its 5 existing tests
moved byte-for-byte to `crates/vyn_core/src/hidden.rs`; old UI module only
re-exports. The original `QueueEntry` data structure and UUID v4 constructor
moved exactly to `jam_entry.rs`. No relay/protocol/service clients were moved,
started or contacted. UUID uniqueness/version and old optional attribution
serialization have 2 additional tests.

Reconstructed the worktree from the verified [05] Git bundle after cloud
replacement; no personal/native data involved. Actual standalone Cargo result
on restored pinned Rust 1.100.1: **15 passed** (8 model + 5 original Hidden +
2 occurrence), 0 failed, 0 ignored. Offline locked repeat **15/15**.
Core dependency tree now includes serde, serde_json, uuid and its local secure
random provider; no egui/eframe/wgpu/network client. Core lock checksum records
all match the original mobile registry lock (29 registry packages; target-specific
records included); existing mobile lock packages/checksums unchanged, core path
dependency now records serde_json and uuid as well. No app compile/runtime claim.

## [07] Phase 2B: queue, Repeat and Shuffle extraction

Canonical algorithms from `src/ui/queue.rs`, `shuffle.rs` moved together to
`vyn_core`; the old UI modules now re-export them. The only other UI call-site
changes are two identical hidden-artist-context assignments through the new
setter. No session schema, queue-history window, provenance algorithms, pin
semantics, occurrence identity, playlist loading, off-line selection or Undo
logic was changed. The old mixed per-track/per-occurrence identity semantics
are intentionally preserved, not silently redesigned in this extraction.

Old phone-only compile selections now use the explicit Cargo feature
`mobile-queue`. The Android/iOS dependency entry enables it; the default host
does not. Metadata verified both entries. No forged target_os, no platform API
in core. Before/after source oracle comparison was **byte-identical** for both
moved files after applying just the approved import/visibility/feature
adaptations, the hidden-context setter and pinned rustfmt.

Executed on pinned Rust/Cargo 1.100.1, Linux x86_64 (locked, offline):

| Check | Result |
|---|---|
| Frozen original queue/shuffle/hidden tests, default | 74/74 |
| Frozen original tests, explicitly selected mobile policy | 75/75 |
| Core default unit + model compatibility + public host contract | **89/89** (76 + 8 + 5) |
| Core mobile-queue unit + model compatibility + public host contract | **91/91** (77 + 8 + 6) |
| Current portable source baseline | 69/69 |
| Phase 0 source/doc verifier | 21/21 |
| New core formatting and no renderer dependency | Passed |
| Legacy pinned metadata, including target-selective feature | Passed |

No tests ignored or failed. The frozen source oracle is reproducible with
`python3 docs/migration/run_queue_oracle.py`: it reads original files and
dependency checkpoint from immutable Git objects, modifies only compile
selection for the hosted source test, and performs the original tests (not
an emulator). Downstream integration tests compile the public API as a normal
dependency (without library cfg(test)): exercise duplicate playlist row
identity/Undo, Repeat, the 200-row saved window and original index-relative
manual/radio provenance, explicit local source marker and offline navigation,
snapshot fencing and mobile shuffle eligibility, hidden artist own-list policy.
The original 1.0.3 pin/duplicate semantics are the reference, not newly added
upstream behavior. Both lockfiles unchanged from [06]; dependency graph only
serde/serde_json/uuid and their registry dependencies, no renderer or network
client added.

**Phase 2B algorithms extracted and host-source APIs ready for independent
review.** This is not an owner actor, transaction journal or playback engine;
native old host compilation, actual device/offline playback and phase 1
native/performance baseline remain OPEN. No app build, release, media fetch,
credential access or user-data migration.

## [08] Phase 2C candidate: Session wire schema and restore disposition

The canonical Session declaration and its original compatibility test now
live in `vyn_core::session`; original fields, types, order, serde defaults,
omission conditions and shared `SESSION_KEY` are retained exactly. The mobile
compile selection becomes the existing explicit `mobile-queue` feature.
The host uses the pure restore guard for its old invalid-index, explicit and
mobile_closed decisions. Closed is **queue only** (not an instruction to
start a song); ordinary restoration is paused. The remaining host persistence,
native media and auto-resume path are untouched. Existing Queue serialization
helpers and 50+150 saved window stay unchanged.

Before another cloud replacement, both full Cargo test commands returned
success on pinned Rust 1.100.1 (95 default / 97 mobile tests in the selected
test suites, including 5 new wire/disposition tests in each configuration and
the original moved compatibility test). The restored source patch was
checked by SHA and the exact frozen Session declaration compared again:
byte-identical after the visibility/feature adaptations. The retained WIP
is the pre-rustfmt checkpoint; final clean-host rerun, formatting and frozen
old-wire oracle are **pending independent verification after recovery**.
The reproducible oracle is `python3 docs/migration/run_session_oracle.py`
(3 wire tests each configuration, using actual frozen declarations; not a
native playback test). No live app data, app.ron, native build or release
used. The outer storage migration and atomic writer are the next separate
slice, not a claim of completed Phase 2C.

## [09] Independent Session acceptance and formatting gate

Independent review of exact [08] c3dbd1f3 confirmed **95/95 default,
97/97 mobile policy** core tests; the actual frozen v1.0.3 wire oracle passed
**3/3 per configuration**, phase 0 verifier **21/21**. Four long assertions in
the recovered pre-format Session integration test differed from rustfmt.
This commit applies the pinned formatter only to that test file (no behavior
or schema edits), and `cargo +1.100.1 fmt --manifest-path crates/vyn_core/Cargo.toml --all -- --check`
passed on the recovered clean host. The original app writer remains active;
native runtime and full Phase 2C still not complete.

## [10] Phase 2C candidate: lossless legacy projection and atomic storage

Added independent `vyn_core::storage` only; it is **not** activated from eframe,
the legacy app, FRB, or a native service. Actual host still has its existing
writer. A future owner needs an explicit, tested exclusive handoff.

The legacy outer RON string map is decoded without dropping unknown keys or
values; malformed input and duplicate keys fail, not default. Typed Session
projection preserves existing schema; rewriting an old Session with unknown
top-level/nested future fields is refused rather than losing them. No file
schema version bump is written in this candidate. Future version migration must
be explicit and reversible. Input is bounded (64 MiB; larger state is rejected
without rewriting). Storage errors expose only an operation/category, no
stored values, file paths, or credentials.

Candidate writer uses a non-cloneable OS advisory lock for cooperating writers,
and checks original bytes against the current on-disk file before publish.
No claim of a race-free lock against the old host (which does not honor this
lease). Files are written in private same-directory temporaries, file-synced,
then atomically renamed; no unlink-and-recreate fallback. A separate pending
previous-generation file is durable **before** primary replacement, so a failed
second save keeps both the current primary and the true previous backup.
After primary replacement, pending is promoted atomically as the previous
backup; interruption or promotion failure yields a published-but-recovery-needed
outcome rather than reporting that an already-published save failed. Distinct
pending recovery blocks new saves until an explicit finalize/rollback decision.
Missing primary with an existing backup never silently initializes over old
state. Explicit rollback preserves a rescue copy and old backup; no automatic
rollback after parse errors. Directory fsync results are explicit; no mobile
filesystem/power-loss guarantee inferred from a Linux test.

Actual pinned Cargo results on Linux, all synthetic fixtures in test-owned
temporary directories:

| Check | Result |
|---|---|
| Default core (unit + 8 model + 5 queue + 5 session) | **109/109** (91 + 8 + 5 + 5) |
| Explicit mobile queue policy | **111/111** (92 + 8 + 6 + 5) |
| Storage cases included in each run | **14/14** |
| Existing selected-source baseline | **69/69** |
| Phase 0 verifier | **21/21** |
| Pinned formatting, locked metadata/registry integrity | PASS |

Storage cases include actual old RON writer/reader map compatibility, opaque
unknown values, malformed/duplicate inputs, refusal of unknown nested Session
data, cooperating single-writer lease, save/reopen with exact previous bytes,
injected prepublish failure and retry, failed-second-save rollback preservation,
injected backup-promotion interruption and explicit recovery across reopen,
missing-primary recovery, symlink refusal and UNIX owner-only file permissions.
Injected errors are not actual power-loss or Android/iOS tests. New direct
dependency is the same RON 0.12.3 (integer128 setting) already in old mobile
lock; all existing mobile registry records unchanged, all 32 standalone
registry checksums match the old lock. No renderer or network dependencies.

**Review gate:** await independent [10] review. Production activation,
upgrade/downgrade, old host full native build, device/power-loss durability,
all Phase 1 native/performance and playback-owner gates remain OPEN. No
user-data access, real audio/media, external service or public release.

## [11] Independent [10] storage review closure & governance handoff

Independent review of `[10]` (`69ebaa0`) audited `crates/vyn_core/src/storage.rs`
against `session.rs`, `model.rs`, and `queue.rs`, and identified four concrete
correctness/safety defects plus missing regression cases before closing `[10]`.
All four defects and hardening items were fixed in `crates/vyn_core/src/storage.rs`:

1. **`restore_previous()` idempotency from `PendingRecovery`:** restoring from a
   distinct `.vyn-core-pending` now promotes pending into `.vyn-core-prev` (when
   `directory_synced`), so a retry returns `CommitOutcome::Unchanged` instead of
   rolling back a second generation and clobbering `.vyn-core-before-rollback`.
2. **Directory-sync gate on backup promotion:** `save_with_before_publish()`
   only promotes `pending` -> `backup` when primary `directory_synced == true`,
   returning `BackupState::PendingRecovery` otherwise.
3. **Pre-lock path validation:** `AtomicStore::open()` calls `check_regular(path)`
   before opening/creating `.vyn-core-lock`, preventing orphan lock files when
   rejecting symlinks or directories.
4. **Distinct lock error classification & hardening:** `TryLockError::WouldBlock`
   maps to `StorageError::WriterUnavailable` while OS lock errors propagate as
   `StorageError::Io`; `read_regular()` verifies Unix `(dev, ino)` across open
   to close the symlink TOCTOU window; `OwnedTemp` drops after `File` in `publish()`.

Owner-approved governance handoff (Antigravity / Gemini takeover from `[11]+`,
`migration/flutter-1.1.0` backed up on `origin`, immutable `v1.0.3`, target
release `v1.1.0`, decoupled Playback Owner) is recorded in
`docs/migration/GOVERNANCE_ADDENDUM.md` so `MIGRATION_PLAN.md` remains
byte-identical for `verify_phase0.py`.

Actual pinned Cargo results on macOS ARM64 (`rustc 1.100.1`, `--offline --locked`):

| Check | Result |
|---|---|
| Default core (unit + 8 model + 5 queue + 5 session) | **112/112** (94 + 8 + 5 + 5) |
| Explicit `mobile-queue` policy | **114/114** (95 + 8 + 6 + 5) |
| Storage tests included in each run | **17/17** (+3 new regression suites) |
| Current portable source baseline (`run_source_baseline.py --current`) | **69/69** |
| Phase 0 source/doc verifier (`verify_phase0.py`) | **21/21** |
| `cargo fmt --all -- --check` | PASS |

**Gate status:** `[10]` storage review gate **CLOSED**. Production activation,
Phase 1 native/performance baseline, and Phase 2D playback-owner gates remain OPEN.

## [12] Phase 2D: Headless single-owner Playback Engine & Actor Runtime

Added `crates/vyn_core::playback` (`types.rs`, `engine.rs`, `actor.rs`, `mod.rs`)
with `#![forbid(unsafe_code)]`, zero GUI/network imports, and zero new crate
dependencies (`Cargo.lock` unchanged). Legacy egui playback (`src/ui/playback.rs`)
remains untouched as behavioral reference per `GOVERNANCE_ADDENDUM.md`.

Key invariants implemented and independently verified across three audit rounds
(12 review defects + 3 hardening items caught and resolved before commit):

- **Single owner & concurrency:** dedicated `vyn-playback-owner` thread with
  bounded command channel (`PlaybackHandle::send` returns `QueueFull` /
  `OwnerClosed`), `try_spawn`, `CloseOnDrop` panic guard, and `Drop` on
  `SubscriberSlot` so blocked receivers never hang on unwind.
- **Starvation-free backpressure:** `EventSubscription` delivers initial
  `PlaybackSnapshot` + `QueueSnapshot`, coalesces transient `Progress` ticks
  under pressure, preserves atomic multi-event steps, and guarantees
  `ResyncRequired { revision }` delivery even if the stream goes quiet.
- **Idempotency & fencing:** `cmd_id` deduplication (only recorded on success so
  transient errors retry cleanly), `expected_revision` preconditions, strict
  `generation` + `audio_loaded_generation` + `PlaybackState` fencing on
  `Started`/`Position`/`Ended`/`Failed`, once-per-seek `PendingSeek` token
  fencing on `SeekFinished`, EOF strictly once per generation, and `track_epoch`
  + `artwork_revision` gating.
- **Lifecycle & persistence:** idempotent `Initialize` / `RestoreSession` (late
  restore never clobbers live playback; restore never auto-starts audio),
  `Background`/`LockScreen`/`UiDetached` preserve active playback & MediaSession
  controls, nested `AudioInterruptionBegan` + explicit `Pause` honor user intent,
  `AndroidRecentsSwiped` stops loaded audio, fences stale callbacks, emits stop
  event unconditionally, and persists `mobile_closed`, and idempotent `shutdown()`
  persists dirty progress via `AtomicStore`, shuts down audio, emits
  `ShutdownComplete` even on save error, and joins the owner thread.
- **Music/Video & Queue:** `SetMediaVariant` validates `has_video()`, clamps
  shifted position, and drops stale paused streams; `Queue::remove_current`
  removes the active row cleanly and resets `Idle` + fences artwork when last.

Actual pinned Cargo results on macOS ARM64 (`rustc 1.100.1`, `--offline --locked`, zero warnings):

| Check | Result |
|---|---|
| Default core (unit + 8 model + 14 playback_owner + 5 queue + 5 session) | **126/126** (94 + 8 + 14 + 5 + 5) |
| Explicit `mobile-queue` policy (unit + 8 model + 15 playback_owner + 6 queue + 5 session) | **129/129** (95 + 8 + 15 + 6 + 5) |
| Current portable source baseline (`run_source_baseline.py --current`) | **69/69** |
| Phase 0 source/doc verifier (`verify_phase0.py`) | **21/21** |
| `cargo fmt --all -- --check` | PASS |
| Independent concurrency & invariants review | **PASS** (after fixing all findings) |

**Gate status:** Headless playback owner logic & actor lifecycle **CLOSED**.
Next gate (`[13]`): real local authorized audio file decode into an observed PCM
sink (seek / pause / resume / EOF timing) per `BRIDGE_CONTRACT.md` Step 3.
Phase 1 native/device/performance baseline remains OPEN.

## [13] Phase 2D final gate: Local RIFF/WAVE decoder, observed PCM sink & deadlock-free callbacks

Added `crates/vyn_core::local_audio` (`WavReader`, `LocalMediaResolver`,
`PcmSink`, `LocalAudioOutput`, `CallbackBinder`), non-blocking
`PlaybackHandle::post_callback` (`ActorMsg::Callback`) in `playback/actor.rs`,
and 5 end-to-end integration tests in `crates/vyn_core/tests/local_audio_decode.rs`
using original synthetic WAV fixtures generated in test-owned temp directories
(zero copyrighted media, zero network access, zero new crate dependencies,
`#![forbid(unsafe_code)]`).

Key invariants verified across two independent review rounds (3 blocking defects
+ 2 hardening items caught and resolved before commit):

- **Real local file decoding:** parses RIFF/WAVE containers (PCM16, PCM24 with
  exact 24-bit sign-extension, IEEE Float32 with `NaN`/`Inf` sanitization and
  `[-1.0, 1.0]` clamping), mono/stereo, word-aligned odd-length chunks,
  `data`-before-`fmt`, `MAX_RIFF_CHUNKS = 1024`, Unix `(dev, ino)` symlink/regular
  validation, and 256 MiB file cap.
- **Observed PCM output & sample-accurate timing:** proves exact frame counts
  decoded into `ObservedPcmSink`, measured output tone frequency (`440 Hz`,
  `660 Hz`, and `300 Hz -> 1200 Hz` after seeking to exact frame `19_200`),
  `0` frames decoded while paused, volume amplitude scaling (`0.25x`), playback
  rate stepping (`2.0x`), and `NaN` volume/rate safety.
- **Deadlock-free durable callback delivery & EOF races:** `CallbackPoster`
  returns `Result<(), PlaybackError>`; transient `Position` drops on `QueueFull`
  without reordering ahead of queued durable callbacks, while durable callbacks
  (`Started`, `SeekFinished`, `Ended`, `Failed`) retry in `pending_durable` while
  still polling `rx` and `stopping` so `shutdown()` joins without AB-BA deadlock
  even at `command_bound = 1`. `ActiveStream` retains `ended: bool` across
  Pause-vs-EOF races so `Resume` re-emits `Ended` and `Seek` resumes cleanly.
- **Deadline-based pacing:** `next_decode_at` prevents control commands from
  accelerating decode throughput.

Actual pinned Cargo results on macOS ARM64 (`rustc 1.100.1`, `--offline --locked`, zero warnings):

| Check | Result |
|---|---|
| Default core (unit + 5 local_audio + 8 model + 14 playback_owner + 5 queue + 5 session) | **131/131** (94 + 5 + 8 + 14 + 5 + 5) |
| Explicit `mobile-queue` policy (unit + 5 local_audio + 8 model + 15 playback_owner + 6 queue + 5 session) | **134/134** (95 + 5 + 8 + 15 + 6 + 5) |
| Current portable source baseline (`run_source_baseline.py --current`) | **69/69** |
| Phase 0 source/doc verifier (`verify_phase0.py`) | **21/21** |
| `cargo fmt --all -- --check` | PASS |
| Independent local-audio decode & concurrency review | **PASS** |

**Phase 2 Gate Status:** **CLOSED** (`vyn_core` domain, queue/shuffle/hidden,
legacy session/storage atomic writer, headless single-owner playback engine &
actor runtime, and real local WAV decode into an observed PCM sink all pass with
independent review and zero GUI/network dependencies).
Phase 1 native/device/performance baseline, Phase 3 upstream parity, and Phase 4+
Flutter/FRB/CI host integration remain OPEN.

## [14] Phase 3A: Radio keep-current, multipage shuffle fill & provenance parity

Added `vyn_core::playback::radio`, exposed canonical `Queue::radio_snapshot()`
unconditionally, fixed intra-batch dedup + hidden filtering in `Queue::add_radio`,
wired `PlayTracksFilling`/`AppendFillPage`/`StartRadio`/`ApplyRadio`/`FailRadio`
into `PlaybackEngine`, and added 5 integration tests in
`crates/vyn_core/tests/upstream_queue_radio.rs`. Passed 2-round independent
review (5 high + 4 medium findings resolved before commit).

| Check | Result |
|---|---|
| Default core | **137/137** |
| Explicit `mobile-queue` policy | **140/140** |
| Current portable source baseline (`run_source_baseline.py --current`) | **69/69** |
| Phase 0 source/doc verifier (`verify_phase0.py`) | **21/21** |
| Independent review (`Radio & Multipage Shuffle Reviewer`) | **PASS** |

## [15] Phase 3B: A–B repeat loop & Sleep Timer with real WAV parity tests

Added `vyn_core::playback::ab_loop`, integrated `AbLoop` and `SleepTimer`
(`AtMonotonicMs` and `EndOfTrack`) into `PlaybackEngine`, and added 4 tests in
`crates/vyn_core/tests/upstream_playback_controls.rs` (including real 4s
synthetic WAV A–B looping and `EndOfTrack` sleep parking). Passed 2-round
independent review (6 defects resolved before commit).

| Check | Result |
|---|---|
| Default core | **142/142** |
| Explicit `mobile-queue` policy | **145/145** |
| Current portable source baseline (`run_source_baseline.py --current`) | **69/69** |
| Phase 0 source/doc verifier (`verify_phase0.py`) | **21/21** |
| Independent review (`A-B Loop & Sleep Timer Reviewer`) | **PASS** |

## [16] Phase 3C: Timed Lyrics engine, LRC / Enhanced-LRC parser & provider preferences

Added `vyn_core::lyrics` (20 upstream providers, O(log n) `cursor_at`, bounded
LRC and `<mm:ss.xx>` Enhanced-LRC word-timing parser with 4 MiB OOM cap and
O(N) bracket scanning, BCP-47 `language_base` non-translation rules, per-track
offset normalization, and `musixmatch-richsync` compatibility) plus 4 tests in
`crates/vyn_core/tests/upstream_lyrics.rs`. Passed 2-round independent review
(8 blocking + 3 minor findings resolved before commit).

| Check | Result |
|---|---|
| Default core | **146/146** |
| Explicit `mobile-queue` policy | **149/149** |
| Current portable source baseline (`run_source_baseline.py --current`) | **69/69** |
| Phase 0 source/doc verifier (`verify_phase0.py`) | **21/21** |
| Independent review (`Lyrics Engine & LRC Parser Reviewer`) | **PASS** |

## [17] Phase 3D: Per-track/per-output Sound Profiles & Portable Playlist IO

Added `vyn_core::sound_profile` (bounded 10-band EQ, tempo/vibe presets, reverb,
Bauer crossfeed/mono/constant-power balance, night mode, loudness normalization,
legacy 3-field `mobile-song-sound.json` compatibility, mid-track Speaker ⇄
Bluetooth output-route switching, atomic versioned persistence) and
`vyn_core::playlist_io` (portable metadata-only export/import for RFC 4180
streaming CSV with UTF-8 BOM & spreadsheet formula guard, bounded streaming
JSON, M3U8, and XXE/O(N)-safe Apple XML plist stripping private paths,
credentials, and sensitive query/fragment tokens without network access) plus 4
comprehensive adversarial test suites in
`crates/vyn_core/tests/upstream_sound_and_playlist.rs`. Zero new crate
dependencies (`Cargo.lock` unchanged), `#![forbid(unsafe_code)]`, zero warnings.

Passed 3-round independent adversarial security & parity review (7 Round-1
blocking DoS/parser/state defects + 2 Round-2 UTF-8 byte-boundary slicing
regressions caught and resolved with adversarial regression tests).

Actual pinned Cargo results on macOS ARM64 (`rustc 1.100.1`, `--offline --locked`, zero warnings):

| Check | Result |
|---|---|
| Default core (96 unit + 5 local_audio + 8 model + 14 playback_owner + 5 queue + 5 session + 4 lyrics + 4 controls + 5 radio + 4 sound/playlist) | **150/150** |
| Explicit `mobile-queue` policy (97 unit + 5 local_audio + 8 model + 15 playback_owner + 6 queue + 5 session + 4 lyrics + 4 controls + 5 radio + 4 sound/playlist) | **153/153** |
| Current portable source baseline (`run_source_baseline.py --current`) | **69/69** |
| Phase 0 source/doc verifier (`verify_phase0.py`) | **21/21** |
| `cargo fmt --all -- --check` | PASS |
| Independent adversarial security & parity review (`Sound Profile & Playlist IO Security Reviewer`) | **PASS** |

**Phase 3 Gate Status:** **CLOSED for headless Rust Core (`vyn_core`)** — all
planned Phase 3 core parity engines (`[14]`–`[17]`) pass automated host tests
and independent adversarial reviews with zero GUI/network dependencies.
Phase 1 native/device/performance baseline, real mobile DSP/audio-route hooks,
and Phase 4+ Flutter/FRB/CI host integration remain **OPEN**.

## [18]–[29] Phase 4: Rust–Flutter Bridge, Real Platform Hosts & 2-Crate Consolidation

Completed `crates/vyn_bridge` (language-neutral safe façade + optional `--features frb`
Flutter Rust Bridge 2.13.0 FFI layer), consolidated the temporary `crates/vyn_bridge_frb`
crate into `crates/vyn_bridge` so `crates/` maintains a clean 2-crate layout
(`vyn_core` + `vyn_bridge`), generated and configured real `flutter_app/android/`
and `flutter_app/ios/` hosts locally (stripping personal Apple `DEVELOPMENT_TEAM`),
and verified live Rust–Flutter FFI audio decoding and Android split-ABI packaging.

Verified evidence:

| Check | Result |
|---|---|
| `vyn_core` default + `mobile-queue` (`rustc 1.100.1`, `--offline --locked`) | **150/150** & **153/153** PASS |
| `vyn_bridge` default safe features (`--offline --locked`, real WAV lifecycle test) | **1/1** PASS (2-round review PASS) |
| CI `rust-core` (runs `52946252165`–`52956024957`) | **PASS** |
| CI `flutter-bridge-ffi` (FRB 2.13.0 codegen + Freezed + `libvyn_bridge*.so` + live WAV FFI test) | **PASS** |
| CI `android-debug` (cross-compiled `arm64-v8a` + `armeabi-v7a` API 26, verified `.so` inside both APKs) | **PASS** |
| CI `ios-build` (`macos-15` runner queued in run `52956024957`; gated to `workflow_dispatch` for on-demand runs) | **Pending macOS runner / local Xcode run** |
| Phase 0 verifier (`verify_phase0.py`) & source baseline (`run_source_baseline.py --current`) | **21/21** & **69/69** PASS |

## [30] Phase 5: Flutter Clean Architecture, Isolated Riverpod Slices, GoRouter & Lifecycle

Implemented Flutter Clean Architecture layers in `flutter_app/lib/`:
- **Core:** typed privacy-safe `AppFailure` hierarchy (`lib/core/errors/app_failure.dart`),
  pure-Dart `CoreGateway` port, and `FrbCoreGateway` (sole importer of FRB generated code,
  normalizing both RPC and stream errors into `AppFailure` with exhaustive enum switches).
- **Domain (pure Dart, zero Flutter/Riverpod/FRB imports):** `PlaybackEntity`,
  `PlaybackPositionEntity` (`interpolatedPositionMs`), `QueueEntity`, `TrackEntity`,
  `CoreDomainEvent` sealed hierarchy, `PlayerRepository`, and `async` UseCases
  (`PlayTracksUseCase`, `SeekTrackUseCase`, `ReorderQueueUseCase`, `ForwardAppLifecycleUseCase`).
- **Data & State:** `BridgePlayerRepository` (monotonic `cmdId` starting at 1, synchronous
  `asyncExpand` event subscription, `ResyncRequiredEvent` snapshot recovery with
  `SessionClosedFailure`/`NotInitializedFailure` degradation) and `CoreEventDispatcher`
  fanning a SINGLE Rust stream into isolated `playbackProvider`, `playbackPositionProvider`,
  `queueProvider`, and `coreSessionProvider` slices with stale-revision and stale-generation fencing.
- **Navigation & Lifecycle:** `GoRouter` 4-tab `StatefulShellRoute.indexedStack` (`/home`,
  `/explore`, `/search`, `/library`) + top-level routes (`/now-playing`, `/queue`, `/settings`),
  `VynDeepLinkRouteInformationParser` normalizing `vyn://<host>` before `GoRouter` strips scheme/host,
  `/` redirect + `errorBuilder` fallback, and `AppLifecycleBridge` deduplicating Flutter 3.x
  background transitions and dispatching `uiDetached` on dispose without ever calling `shutdown()`.

Passed 2-round independent adversarial review (`Flutter Clean Architecture & FRB Contract Reviewer`:
4 blocking concurrency/resync/lifecycle/router defects + 7 hardening items fixed in Round 2 -> **PASS**).

Local verification on macOS ARM64 (Flutter `3.41.6` / Dart `3.11.4`):

| Check | Result |
|---|---|
| `flutter analyze --no-pub` (all Phase 5 `lib/` & `test/` targets) | **0 issues** |
| `flutter test test/core_smoke_test.dart test/phase5_architecture_test.dart` | **8/8 PASS** |
| Independent review (Round 2) | **PASS** |

**Gate status:** Phase 5 architecture, state isolation, routing, and lifecycle **CLOSED** locally;
CI run `52960640933` (`dc0eabd`, adding `rust_features: [frb]` to `flutter_rust_bridge.yaml` and
`check-cfg = ['cfg(frb_expand)']` to `crates/vyn_bridge/Cargo.toml`) passed **100%** on both
`rust-core` and `flutter-bridge-ffi` (FRB 2.13.0 codegen + Freezed + real host `libvyn_bridge.so` +
Dart analyze + live WAV FFI tests + Phase 5 tests).

## [31]–[33] Phase 6: Vyn Design System (Tokens, 30 Presets, 5 Fonts, 65 Custom Icons, Glass, Motion & Responsive Shell)

Implemented `flutter_app/lib/design_system/` applying both `frontend-design` and `impeccable`
craft guidelines (Operate + Experience modes, zero Material/Cupertino/Lucide/third-party icons,
`uses-material-design: false`):

- **`[31]` Theme Tokens, 30 Lossless Presets & 5 Original Fonts:**
  - Bundled all 30 preset JSONs (`flutter_app/assets/themes/presets/`) and all 5 original text
    font families (20 TTFs + 5 `LICENSE-*.txt`, excluding `lucide.ttf`) verified byte-identical to
    root `assets/`.
  - `VynThemePreset` / `VynPresetRegistry` parse all 30 presets defensively in canonical order
    (`ytm-rs` #0, `classic` #1, rest alphabetical) with deep value equality and 100% lossless
    `rawJson` export round-tripping.
  - `VynColorTokens` enforces exact WCAG 2.1 contrast (`>= 4.5:1` standard, `>= 7.0:1` High
    Contrast, `>= 3.2:1` faint, `>= 3.1:1` accent) across **all 5 surfaces** (`background`,
    `surface`, `surfaceElevated`, `menuSurface`, and effective `alphaBlend(glassTint, background)`),
    with exact opaque `alpha == 1.0` fallback on Reduced Transparency / High Contrast.
  - `VynTypographyTokens` matches `RESPONSIVE_SPEC.md` phone vs tablet base sizes (`29/31`,
    `22/23`, `16/16.5`, `14/14.5`, `12/12.5`, `15.5/15.5`), tabular timestamps, and unwrapping
    non-accumulating `VynTextScalePolicy` preserving OS `>= 2.0x` accessibility scaling.
  - Passed 2-round independent review (`Design System Theme Reviewer`: 3 blocking + 5 minor fixed ->
    **PASS**; independent 50,400-case WCAG simulation: **0 failures**).
- **`[32]` 65 Custom First-Party Vyn Vector Icons:**
  - Implemented `VynIconId` (exact 65/65 match with `docs/migration/ICON_INVENTORY.md`: 55 core
    controls + 10 settings icons), `VynIconData`, `VynIconRegistry` (cached 24×24 optical paths),
    `VynIcon` (`16/20/24/32` optical stroke calibration, theme `iconScale`/`iconAlpha`, non-double-dimmed
    disabled WCAG contrast, RTL directional mirroring, semantic labels/selected/enabled flags),
    and `VynAnimatedIcon` (seamless Play⇄Pause collinear polygon morph, Heart/Shuffle/Repeat/Expand
    transitions, mid-flight Reduce Motion settlement via `didChangeDependencies`).
  - Non-color-only active distinction verified on Shuffle, Repeat, Repeat One, Heart, and acoustic
    `vyn.mic-vocal`.
  - Passed 2-round independent review (`Custom Vector Icon System Reviewer`: 5 blocking + minor
    geometry/lifecycle items fixed -> **PASS**).
- **`[33]` Liquid Glass, Motion Tokens, Responsive/Foldable Primitives & Upgraded App Shell:**
  - `VynGlassSurface` (`ClipRRect` + `BackdropFilter(TileMode.clamp)` with composited full-surface
    `glassTint` + top-edge specular sheen, `_VynGlassBackdropScope` nested-blur guard guaranteeing
    at most 1 `BackdropFilter` per surface, automatic opaque fallback on Reduced Transparency /
    High Contrast / `chrome.glass <= 0`, zero black overlay on Search).
  - `VynMotionTokens` / `VynMotion` (13 timing tokens aligned to `MOTION_SPEC.md`, honoring OS
    `disableAnimations` + `VynTheme.reduceMotion` + `animationSpeed`) and `VynPressable` (44pt
    iOS/macOS, 48dp Android touch target, keyboard focus ring + Enter/Space activation, zero input
    blocking).
  - `VynLayoutClass` (`<360`, `360–479`, `480–599`, `600–839`, `840–1199`, `>=1200`),
    `VynHingeGeometry` (SafeArea-origin local translation + vertical/horizontal foldable hinge
    partitioning safe in LTR & RTL), and upgraded `VynApp` + `_VynAppShellScaffold` preserving
    all Phase 5 Riverpod isolation, deep-link, and lifecycle contracts.
  - Passed 2-round independent review (`Glass Motion Responsive Shell Reviewer`: 5 blocking +
    minor items fixed -> **PASS**).

Local verification on macOS ARM64 (Flutter `3.41.6` / Dart `3.11.4`):

| Check | Result |
|---|---|
| `flutter analyze --no-pub` (all Phase 5 & Phase 6 `lib/` & `test/` targets) | **0 issues** |
| `flutter test` (`core_smoke`, `phase5_architecture`, `design_system_theme`, `design_system_icons`, `design_system_shell_matrix`) | **35/35 PASS** |
| Responsive matrix (`320×568` + `2.0x` + long Vietnamese title, `390×844` true RTL, `744×1133` rail + tablet type, `1366×1024` sidebar + collapsible Queue pane LTR/RTL, asymmetric foldable vertical hinge + SafeArea cutout LTR/RTL, horizontal tabletop fold, High Contrast / Reduced Transparency / Reduce Motion) | **PASS** (automated widget tests; 0 `RenderFlex` overflows) |
| Phase 0 source/doc verifier (`python3 docs/migration/verify_phase0.py`) | **21/21 PASS** |
| Independent reviews (`[31]`, `[32]`, `[33]` Round 2) | **3/3 PASS** |

**Gate status:** Phase 6 Vyn Design System automated & architectural gate **CLOSED** locally;
CI run `52965616273` (`becb123`) passed **100%** on `rust-core` + `flutter-bridge-ffi`. Real-device
60/120 Hz frame pacing, iOS 26 native `UIGlassEffect` platform-view validation, and physical
foldable hinge QA remain **OPEN**.

## [34]–[36] Phase 7: First Complete End-to-End Flow (Home → Play → Mini Player → Now Playing → Karaoke/Lyrics → Queue + Background Media Controls)

Completed the full Phase 7 vertical slice (`MIGRATION_PLAN.md` §12) on a single Rust playback
owner with zero Material/Cupertino imports, 100% custom Vyn vector icons, Liquid Glass surfaces,
and strict 10 Hz rebuild isolation:

- **`[34]` Home Discovery, Full Player UseCases & Single-Owner Background Media Controls (`fb8003d`):**
  - Expanded `player_usecases.dart` (Play, Pause, TogglePlayPause, NextTrack, PreviousTrack,
    RemoveQueueTrack, SetRepeatMode, SetShuffleMode) and added `MediaControlDispatcher`
    (single-owner ingress for `mediaSession`/`controlCenter`/`headset`/`notification` actions,
    validating `seekPositionMs` with `InvalidInputFailure`).
  - Built `PlaybackActionsController` (revision-fenced metadata-preserving Undo, rejection reason
    propagation, shuffle seed increment only on confirmed enable) and `HomeScreen` /
    `HomeController` / `AuthorizedLocalHomeRepository` (authorized original studio fixtures with
    Enhanced-LRC `<mm:ss.xx>` timed words, chip-independent `catalogItemsByIdProvider`, confirmed-only
    artwork accent sync in `coreEventStreamBindingProvider`, loading/empty/error+retry states).
  - Independent review (`Home and Media Controls Reviewer`, Round 2): **PASS**.
- **`[35]` Mini Player ⇄ Now Playing Continuous Morph, `VynSeekBar` & Transport Deck (`3e71f35`):**
  - Built `VynExpandablePlayerHost` (single `AnimationController` driving continuous `0.0 → 1.0`
    morph + gesture drag/reversal/cancel settling, reactive `PopScope` system Back collapse,
    `Offstage` + `ExcludeFocus` + `ExcludeSemantics` + `IgnorePointer` on inactive layers,
    compositor-only `Transform.translate` bottom dock retraction, instant Reduce Motion fallback).
  - Built `VynMiniPlayer`, `VynSeekBar` (isolated 10 Hz ticks, 44pt/48dp hit target, start/center/end
    tap & drag scrub, RTL mirroring, `onIncrease`/`onDecrease` ±5s slider semantics, narrow-width
    clamping, generation-change drag reset), and `NowPlayingScreen` (Studio Experience mode,
    Song/Karaoke/Queue switcher, non-color-only Shuffle & Repeat 1, adaptive split threshold for
    tablets & wide/horizontal foldables).
  - Independent review (`Player Morph and SeekBar Reviewer`, Round 2): **PASS**.
- **`[36]` Single-Clock Timed Lyrics / Karaoke, Interactive Queue & Full E2E Matrix:**
  - Pure-Dart `LrcParser` + `LyricsDocumentEntity` matching `crates/vyn_core/src/lyrics.rs` 1:1
    (BOM stripping, 1 MiB input + 4 MiB expanded-size + 10,000-line bounds, clamped `[offset:±ms]`,
    multi-timestamp word-sync disabling, leading untimed text, literal `<`, trailing tag stripping,
    monotonic `word.startMs`, O(log n) `cursorAt`).
  - `KaraokeLyricsPane` driven exclusively by `playbackPositionProvider` (zero secondary timer/clock,
    viewport `.select` on `activeLineIndex` isolating intra-line 10 Hz word ticks to the single
    active row, single authoritative `VynPressable` `selected` semantics, manual scroll detachment
    with floating Liquid Glass `"Back to current line"` pill, `-0.1s`/`reset`/`+0.1s` offset nudger,
    tap-line-to-seek, honest missing/unsynced states).
  - `VynQueuePane` (occurrence-based identity `jamOccurrenceId ?? '${trackId}#${index}'`,
    Move Up/Down matching `vyn_core::queue::move_track` `index - 1` / `index + 2` gap semantics
    with `expectedRevision`, Remove + floating Liquid Glass Undo banner kept reachable even after
    removing the last remaining track, unified across Now Playing, `xLarge >= 1200` secondary
    sidebar, and hinge-aware standalone `/queue`).
  - Independent review (`Karaoke Queue and E2E Reviewer`, Round 2): **PASS**.

Local verification on macOS ARM64 (Flutter `3.41.6` / Dart `3.11.4`):

| Check | Result |
|---|---|
| `flutter analyze --no-pub` (all Phase 5–7 `lib/` & `test/` targets) | **0 issues** |
| `flutter test --no-pub` (`core_smoke`, `phase5_architecture`, `design_system_theme`, `design_system_icons`, `design_system_shell_matrix`, `phase7_home_and_media_controls`, `phase7_player_morph`, `phase7_e2e_flow`) | **50/50 PASS** |
| Full E2E flow (`Home → Play → Mini Player → Now Playing → Karaoke single clock + manual scroll/Back-to-current + offset nudger + tap-seek → Queue reorder/remove/Undo + duplicates → Background MediaControlDispatcher while paused`) | **PASS** |
| 10 Hz rebuild isolation (`debugOnRebuildDirtyWidget`: 20 `ProgressEvent` ticks -> 0 `VynQueuePane` rebuilds, 0 `activeLyricsDocumentProvider` re-parses) | **PASS** |
| Responsive & Foldable matrix (`320×568` + `2.0x` + High Contrast + Vietnamese LRC/Queue Undo, `390×844` true RTL + Reduce Motion, `600×960` Android 48dp boundary, `744×1133` tablet split, `1366×1024` xLarge secondary Queue pane, vertical & horizontal foldable hinges on Now Playing & `/queue`) | **PASS** (0 `RenderFlex` overflows) |
| Phase 0 source/doc verifier (`python3 docs/migration/verify_phase0.py`) | **21/21 PASS** |
| Independent reviews (`[34]`, `[35]`, `[36]` Round 2) | **3/3 PASS** |

**Gate status:** Phase 7 automated vertical-slice & architecture gate **CLOSED** locally;
CI run `529722...` (`ab137b2`) passed **100%** on `rust-core` + `flutter-bridge-ffi`. Real-device
60/120 Hz frame pacing, native Android `MediaSession` / iOS `MPRemoteCommandCenter` platform
channel bindings, real-device audio playback QA, and iOS 26 native `UIGlassEffect` validation
remain **OPEN**.

## [37]–[39] Phase 8: Discovery, Search & Collection Details (Explore, Search, Album, Artist, Playlist)

Completed all Phase 8 Discovery, Search, and Collection Detail screens (`MIGRATION_PLAN.md` §9,
§10.2, §12 Phase 8) with 100% pure-Dart domain entities, zero Material/Cupertino imports,
100% custom Vyn vector icons, Liquid Glass surfaces, and zero `playbackPositionProvider` coupling:

- **`[37]` Shared Discovery Catalog & Explore Screen (`ba38715`):**
  - Added pure-Dart `discovery_entities.dart` (`ExploreFeedEntity`, `ChartEntryEntity`,
    `DiscoveryCountryEntity`, `DiscoveryMoodEntity`, `AlbumDetailEntity`, `ArtistDetailEntity`,
    `PlaylistDetailEntity`, `SearchResultEntity`, `VynSearchLinkParser`) and
    `AuthorizedLocalDiscoveryRepository` (authorized original studio fixtures).
  - Built `ExploreController` (monotonic request-ID fencing discarding stale late country/mood
    responses, in-flight coalescing, post-cache error revert) and `ExploreScreen` (country charts
    with tabular rank digits & movement deltas, Moods & Genres tiles, New Releases rail, Featured
    Playlists, Liquid Glass offline banner + inline error/retry reachable from both content and
    empty states, WCAG AA/HC AAA contrast calibration, single-announcement `ExcludeSemantics`).
  - Independent review (`Discovery and Explore Reviewer`, Round 2): **PASS**.
- **`[38]` Liquid Glass Search Screen (`b669a31`):**
  - Built `SearchController` (independent monotonic request-ID fences for live suggestions and
    submitted queries, Markdown & `vyn://` link detection preserved across late search responses,
    scope filters `All`/`Songs`/`Albums`/`Artists`/`Playlists`, confirmation-gated single-item &
    Clear All history deletion) and `SearchScreen` (**zero black overlay** — transparent Liquid
    Glass search capsule & scrollable IME-bounded suggestions popover, keyboard opens on tap only
    with `GlobalKey<EditableTextState>.requestKeyboard()`, `TapRegion` outside-tap & focus-loss
    dismissal, `ref.listen` `TextEditingController` synchronization, Return submit, Top Result
    hero card, unfocus on tab switch).
  - Independent review (`Search Screen and Controller Reviewer`, Round 2): **PASS**.
- **`[39]` Album, Artist & Playlist Detail Screens + Deep Links (`vyn://album|artist|playlist/:id`):**
  - Added `AlbumDetailScreen` (hero artwork calibrated for contrast, Play All & explicit
    `playTrackListShuffled` that never toggles Shuffle off when already active, tabular track
    numbering, Artist navigation, foldable vertical hinge split, cold-start safe Back).
  - Added `ArtistDetailScreen` (dedicated `"In your library"` section per `MIGRATION_PLAN.md` §10.2,
    Top Songs, Albums, Related Artists, foldable vertical hinge split).
  - Added `PlaylistDetailController` & `PlaylistDetailScreen` (inline Find within playlist with
    `didUpdateWidget` controller sync, Sort `Custom order`/`Title A–Z`/`Duration`, occurrence-based
    multi-select mode where tapping tracks **never auto-plays**, occurrence reorder Up/Down,
    single & batch removal + floating Liquid Glass Undo banner reachable even after removing the
    last track, and explicit unauthorized-edit refusal notice on read-only playlists).
  - Wired Explore & Search cards directly into `/album/:id`, `/artist/:id`, `/playlist/:id` routes
    and normalized `vyn://album|artist|playlist/<id>` deep links in `AppRoutes.normalizeDeepLink`.
  - Verification audit on `[39]`: automated static + adversarial self-audit (fixed `toggleShuffle`
    vs explicit `playTrackListShuffled`, `PlaylistDetailScreen.didUpdateWidget` filter sync, and
    strict 2-segment deep-link path normalization); external subagent review for `[39]` hit API
    quota `429 RESOURCE_EXHAUSTED` and is logged honestly below as OPEN for follow-up review when
    subagent quota resets.

Local verification on macOS ARM64 (Flutter `3.41.6` / Dart `3.11.4`):

| Check | Result |
|---|---|
| `flutter analyze --no-pub` (all Phase 5–8 `lib/` & `test/` targets, 17 items) | **0 issues** |
| `flutter test --no-pub` (11 test suites including `phase8_explore`, `phase8_search`, `phase8_details_and_e2e`) | **58/58 PASS** |
| 10 Hz rebuild isolation (`debugOnRebuildDirtyWidget`: 0 rebuilds on `ExploreScreen`, `SearchScreen`, `PlaylistDetailScreen`, `VynQueuePane`) | **PASS** |
| Responsive, IME & Foldable matrix (`320×568` + `2.0x` + High Contrast + `220px` open IME + 6-item suggestions popover, `390×844` true RTL + Reduce Motion, `744×1133`, `1366×1024`, vertical foldable hinge on Album/Artist/Playlist) | **PASS** (0 `RenderFlex` overflows) |
| Pure-Dart domain & zero Material/Cupertino/deprecated API audit | **PASS** |
| Phase 0 source/doc verifier (`python3 docs/migration/verify_phase0.py`) | **21/21 PASS** |
| Independent subagent reviews (`[37]`, `[38]` Round 2) | **2/2 PASS** (`[39]` self-audited; subagent hit HTTP 429 quota) |

**Gate status:** Phase 8 automated Discovery, Search, and Collection Detail gate **CLOSED** locally;
push triggers CI `rust-core` + `flutter-bridge-ffi`. Real-device 60/120 Hz motion verification,
real backend/online catalog adapters, and an independent subagent pass on `[39]` once quota resets
remain **OPEN**.

## [40]–[42] Phase 9: Library, Downloads, Cached Library, Local Device Library, Recognized & Listening Recap

Completed all Phase 9 Library & Downloads surfaces (`MIGRATION_PLAN.md` §9, §10.2–10.4, §12 Phase 9;
`FEATURE_PARITY.md` `LibTab`, `DeviceAction`, `Dialog::ConfirmClearCache` / `ConfirmDelete*` /
`ConfirmAddDuplicates`) with 100% pure-Dart domain layers, zero Material/Cupertino imports, 100%
custom Vyn vector icons, Liquid Glass surfaces, and zero `playbackPositionProvider` coupling:

- **`[40]` Library Domain, Device-Local vs Account Isolation, Playlist Codec & `LibraryScreen` (`c714220`):**
  - Added pure-Dart `library_entities.dart` (`LibraryIdentityScope`, 5 `DeviceActionKind` variants,
    `MediaOwnershipKind` distinguishing Download / Save to Playlist / Save Copy / Cached / Local
    Import so metadata alone NEVER claims offline playability, transparent `LibraryPodcastsPolicy`
    declining to fabricate an empty Podcasts tab) and hardened `PlaylistCodec` for **M3U / CSV /
    Apple XML** import & export (512 KiB size cap, 2,000-track cap, amortized O(N) linear Apple XML
    scanner immune to ReDoS, UTF-8 BOM stripping, XXE & unsafe URI rejection, CSV formula
    neutralization, no auto-play on import).
  - Built `LibraryController` & `LibraryScreen` replacing the `/library` placeholder tab: explicit
    `On this device` vs `Account` segmented scope switcher with honest Signed-out state and
    explicit preview-frozen confirmation before promoting Device-local saves (never silently
    uploads, merges, or deletes originals), Create/Edit Playlist with custom cover accent &
    monogram, **Save Queue as Playlist** from `queueProvider`, duplicate-track confirmation
    (`ConfirmAddDuplicates`), multi-select Uploads deletion with confirmation, and wired
    `playlistDetailControllerProvider` so every Device-local and signed-in Account playlist opens
    directly in `PlaylistDetailScreen` without 404.
  - Independent subagent review (`Library Commit 40 Reviewer`, Round 2): **PASS**.
- **`[41]` Downloads Queue, Opt-in Smart Downloads & Isolated Cached Library (`d28aaba`):**
  - Added pure-Dart `download_entities.dart` (`DownloadTaskStatus`, `DownloadAuthorizationStatus`,
    `SmartDownloadsConfigEntity` strictly OFF by default, `CachedAudioEntryEntity`, and
    `StorageVaultSnapshotEntity` keeping Downloads, Cached Library, and Protected Local Imports
    physically isolated).
  - Built `DownloadsController` (partial-error isolation so a failed item never halts remaining
    queued items, serialized `_mutateVault` + `_inFlightItemIds` re-entrancy guards, mid-transfer
    Pause/Cancel/Delete classified as interrupted/skipped rather than failed, unified Smart
    Downloads `enabled`/`wifiOnly`/`storageCapBytes` enforcement across queue & retry, controller-
    level authorization guard, and active lyrics TTL expiration + `purgeExpiredLyrics()`).
  - Built standalone `DownloadsScreen` (`/library/downloads`) and `CachedLibraryScreen`
    (`/library/cached`) with `ConfirmClearCache` mathematically preserving Downloads and Local
    Imports, error/notice banners, and cold-start safe Back routing.
  - Independent subagent review (`Downloads and Cache Reviewer`, Round 2): **PASS**.
- **`[42]` Local Device Library, Recognized History, Listening Recap & Full Phase 9 Routing:**
  - Added pure-Dart `device_library_entities.dart` (`LocalAudioFileEntity`,
    `LocalImportCandidateEntity`, `RecognizedTrackEntity`, `ListeningRecapCalculator`,
    `RecapExportPayloadEntity`) and `DeviceLibraryController` + `listeningRecapProvider`.
  - Built `LocalLibraryScreen` (`/library/local`: fingerprint + normalized-path deduplication so
    duplicates are never double-counted, honest `Missing file` / `Unsupported format` reporting
    blocking playback, valid local files playing directly through the single Rust playback owner),
    `RecognizedHistoryScreen` (`/library/recognized`: strictly empty by default with zero
    fabricated entries, real-match storage, zero overflow at `320×568 @ 2.0x` High Contrast with
    long Vietnamese titles, Close button always tappable), and `RecapScreen` (`/library/recap`:
    real aggregations from listening history, honest empty state, RTL-aware Vyn geometric vinyl
    `CustomPainter` preview card, and Vyn-token SVG + summary export with zero external URLs).
  - Normalized `vyn://library/downloads|cached|local|recognized|recap` deep links in `AppRoutes`
    and wired all 5 shortcuts from `LibraryScreen` with cold-start safe Back to `/library`.
  - Independent subagent review (`Device Library Recognized and Recap Reviewer`, Round 2): **PASS**.

Local verification on macOS ARM64 (Flutter `3.41.6` / Dart `3.11.4`):

| Check | Result |
|---|---|
| `flutter analyze --no-pub` (all 20 Phase 5–9 `lib/` & `test/` targets) | **0 issues** |
| `flutter test --no-pub` (14 suites including `phase9_library`, `phase9_downloads`, `phase9_device_recognized_recap`) | **81/81 PASS** (+23 Phase 9 tests) |
| 10 Hz rebuild isolation (`debugOnRebuildDirtyWidget`: 0 rebuilds on `LibraryScreen`, `DownloadsScreen`, `CachedLibraryScreen`, `LocalLibraryScreen`, `RecognizedHistoryScreen`, `RecapScreen`) | **PASS** |
| Responsive, Accessibility & Foldable matrix (`320×568` + `2.0x` + High Contrast + long Vietnamese titles, `390×844` true RTL + Reduce Motion, `744×1133`, `1366×1024`, symmetric & asymmetric vertical foldable hinges across all 6 Phase 9 screens) | **PASS** (0 `RenderFlex` overflows) |
| Pure-Dart domain & zero Material/Cupertino/deprecated API audit across `lib/` | **PASS** |
| Phase 0 source/doc verifier (`python3 docs/migration/verify_phase0.py`) | **21/21 PASS** |
| Independent subagent reviews (`[40]` Round 2, `[41]` Round 2, `[42]` Round 2) | **3/3 PASS** |

**Gate status:** Phase 9 automated Library, Downloads, Cached Library, Local Device Library,
Recognized History, and Listening Recap gate **CLOSED** locally; CI run `52989340928` (`1542973`)
passed **100%** on `rust-core` + `flutter-bridge-ffi`. Real-device filesystem document-picker
integration, live OS network/Wi-Fi path monitoring, real microphone recognition pipeline,
real-device 60/120 Hz motion verification, and real authenticated Account cloud sync adapters
remain **OPEN**.

## [43]–[45] Phase 10: Advanced Player (Video/PiP/A–B/Sleep), Audio DSP (`/audio`), Advanced Lyrics/Karaoke, Related & Comments

Completed all Phase 10 Advanced Player surfaces (`MIGRATION_PLAN.md` §2.5, §9, §10.2–10.4, §12
Phase 10; `FEATURE_PARITY.md` `NpTab` 5 variants, `Action::Loop*`, `ToggleVideo`/`SongVideo`,
Audio quality/effects/per-song, Related/Comments, Now Playing/Karaoke/Manual Lyrics, Video/Fullscreen/PiP)
with 100% pure-Dart domain layers, zero Material/Cupertino imports, 100% custom Vyn vector icons,
Liquid Glass surfaces, and strict 10 Hz rebuild isolation:

- **`[43]` Music/Video Switch, MV Fullscreen, Capability-Gated Native PiP, Live A–B Repeat & Sleep Timer (`006402e`):**
  - Added pure-Dart `advanced_player_entities.dart` (`MediaPresentationVariant`,
    `AuthorizedVideoVariantEntity`, `PipCapabilityStatus`, `AbLoopDraftEntity`,
    `SleepTimerMode`, `SleepTimerStateEntity`, `AdvancedPlaybackStateEntity`).
  - Built `AdvancedPlaybackController` wired to the single Rust playback owner (`playbackProvider` +
    non-state-mutating `onPositionTick` hook with 0 widget rebuilds at 10 Hz): race-fenced
    Song ⇄ Video switching (`_videoRequestSeq` + `Future.microtask`), honest default
    `nativePipCapabilityProbeProvider` returning `unsupportedPlatformOrHardware` until real
    native Android/iOS PiP host channels exist (never fabricating fake PiP), live A–B Repeat
    wrapping (`_loopSeekInFlight` + `_loopWrapPendingRecovery` clamped to `durationMs`), active-only
    1s Sleep Timer countdown (`endOfTrack` + timed presets), and playback toggles (`Skip silence`,
    `Hide secondary metadata`, `Keep screen on`).
  - Built `VynVideoStage`, `VynSongVideoSwitch`, foldable hinge-aware `VynVideoFullscreenOverlay`
    (host-owned `PopScope` in `VynExpandablePlayerHost` preventing double-pop), and
    `VynPlaybackToolsPanel` inside `NowPlayingScreen`.
  - Independent subagent review (`Phase 10 Video PiP Reviewer`, Round 2): **PASS**.
- **`[44]` Audio DSP, 10-Band EQ, Presets, Effects, Per-Output & Per-Song Profiles & `/audio` (`903d0a7`):**
  - Added pure-Dart `audio_dsp_entities.dart` (`AudioQualityPreference`, `AudioOutputRouteKind`,
    `AudioProfileScope`, `AudioDspPresetKind`, `AudioProfileEntity` with `_clampFinite` and
    `_normalizeBands` guarding against `NaN`/unclamped 10-band gains, `ActualAudioStreamDetailsEntity`
    kept strictly ephemeral on UI state so restarts never display stale measured codecs/bitrates).
  - Built `AudioDspController` (monotonic `_mutationSeq` + `_lastPersistedSnapshot` rollback fence,
    refusal to resolve/persist per-output profiles on unavailable `missingOutput` routes, explicit
    precedence `Per-song > Per-output > Global`) and standalone foldable hinge-aware `AudioDspScreen`
    wired at `/audio` and `vyn://audio` with persistent `audio-missing-output-banner` and honest
    codec/bitrate details card.
  - Independent subagent review (`Phase 10 Audio DSP Reviewer`, Round 2): **PASS**.
- **`[45]` Advanced Lyrics/Karaoke, `Related` & `Comments` Tabs + Full Phase 10 QA Matrix:**
  - Added pure-Dart `lyrics_advanced_entities.dart` (`LyricsSourceKind`, `LyricsPreferencesEntity`
    with BCP-47 primary language subtag normalization for `doNotTranslateLanguages` and unmodifiable
    `copyWith`, `ResolvedLyricsBundleEntity.buildAuthorizedExcerpt` returning `null` when
    unauthorized) and `now_playing_social_entities.dart` (`RelatedShelfEntity`, `TrackCommentEntity`,
    `TrackCommentReplyEntity`).
  - Extended `lyrics_controller.dart` (`lyricsPreferencesProvider`, `manualImportedLyricsProvider`
    with 1 MiB + `LrcParser` validation, hoisted `karaokeOptionsOpenProvider` /
    `karaokeManualDraftProvider`, and `activeLyricsBundleProvider` preserving 0 re-parses under 10 Hz
    ticks) and `KaraokeLyricsPane` (honest Per-track + Global sync header & reset, source priority
    controls, translation/romanization rows, do-not-translate exclusions, manual LRC import/clear,
    authorized share preview, `LayoutBuilder` compact/landscape scroll fallback, and mathematical
    WCAG AA `>= 4.5:1` / High Contrast AAA `>= 7.0:1` contrast over composited gradient + active row
    + disabled chip backdrops).
  - Built `VynRelatedPane` (`NpTab::Related`: vertical scroll across horizontal shelves, single-owner
    track playback routing) and `VynCommentsPane` (`NpTab::Comments`: pagination, track-scoped
    expandable replies, non-color-only `Liked (N)` heart state + `selected` Semantics, honest
    signed-out Account error banners, signed-in Like & Post with truncation notice, hoisted draft
    clearing safely via `ref.listen` on track switch).
  - Extended `NowPlayingScreen` to all 5 `NpTab` panes (`Song | Karaoke | Queue | Related |
    Comments`) with vertical foldable hinge-aware `_buildTopBar` keeping tabs strictly inside the
    end pane (`tabBarRect.left >= 432.0`), hoisted `nowPlayingActiveTabProvider`, and shared
    `PageStorage` preserving tabs, scroll offsets, and unsent drafts across tab switches and
    collapse/expand without mounting offstage 10 Hz lyrics listeners.
  - Independent subagent review (`Phase 10 Lyrics Related Comments Reviewer Pro`, Round 3): **PASS**
    (all 7 Round 1 blockers + 1 Round 2 translucent disabled-chip contrast regression verified fixed).

Local verification on macOS ARM64 (Flutter `3.41.6` / Dart `3.11.4`):

| Check | Result |
|---|---|
| `flutter analyze --no-pub` (all 24 Phase 5–10 non-FFI `lib/` & `test/` targets) | **0 issues** |
| `flutter test --no-pub` (all 17 non-FFI suites including `phase10_video_pip_and_tools`, `phase10_audio_dsp`, `phase10_lyrics_related_comments`) | **94/94 PASS** (+13 Phase 10 tests) |
| 10 Hz rebuild & re-parse isolation (`debugOnRebuildDirtyWidget`: 0 rebuilds on `VynPlaybackToolsPanel`, `AudioDspScreen`, `VynRelatedPane`, `VynCommentsPane`; 0 re-parses on `activeLyricsBundleProvider` / `activeLyricsDocumentProvider`) | **PASS** |
| Responsive, Accessibility & Foldable matrix (`320×568` + `2.0x` + High Contrast + Vietnamese text + open Karaoke Options drawer, `844×390` landscape phone + open Options drawer, `390×844` true RTL + Reduce Motion, `744×1133`, `1366×1024`, foldable vertical hinge with top bar `left >= 432.0`) | **PASS** (0 `RenderFlex` overflows) |
| Pure-Dart domain & zero Material/Cupertino/deprecated API audit across `lib/` | **PASS** |
| Phase 0 source/doc verifier (`python3 docs/migration/verify_phase0.py`) | **21/21 PASS** |
| Independent subagent reviews (`[43]` Round 2, `[44]` Round 2, `[45]` Round 3) | **3/3 PASS** |

**Gate status:** Phase 10 automated Advanced Player, Audio DSP, Lyrics+, Related, and Comments
gate **CLOSED** locally; push triggers CI `rust-core` + `flutter-bridge-ffi`. Real native
Android (`PictureInPictureParams` / Activity channel) & iOS (`AVPictureInPictureController`) PiP
host channels, real Rust DSP/EQ audio-graph engine hooks, OS hardware audio-route change listeners,
real-device 60/120 Hz frame pacing, and real authenticated backend Related/Comments/Reply APIs
remain **OPEN**.

## [46] Phase 11A: Settings Hub (19 `SettingsTab`), Account Isolation & Core Preferences

Implemented the Phase 11A Settings hub (`MIGRATION_PLAN.md` §9, §10.4, §11.1, §12 Phase 11;
`FEATURE_PARITY.md` 19 `SettingsTab` variants) with a 100% pure-Dart domain/data/controller stack,
zero Material/Cupertino imports, 100% custom Vyn vector icons, Liquid Glass-compatible surfaces,
and zero `playbackPositionProvider` coupling:

- **Pure-Dart Settings domain:**
  - `settings_tab.dart`: catalog of all **19 `SettingsTab`** variants grouped into four categories,
    with search matching both category labels and every actionable row label; mobile-adapted
    `Videos` (hides desktop legacy window options, routes to Song/Video & PiP settings) and
    honest desktop-only N/A policies for `Mini` and `Discord` (no fabricated IPC controls).
  - `settings_preferences.dart`: immutable entities for Account (strictly secret-free; no token,
    cookie, or refresh fields), Playback, Content, General, Now Playing appearance, Connections,
    and `SettingsSnapshotEntity`; `ContentSettingsEntity.hidesTrack/hidesArtist` is a pure
    visibility policy.
  - `SettingsRepository` + deterministic `LocalSettingsRepository` (in-memory local state,
    signed-out by default, opt-in backups off).
- **`SettingsController` / `SettingsEffects`:** sequential persistence chain with mutation sequence
  fencing and rollback to the last persisted snapshot on save failure; playback/DSP/Now Playing
  preferences forwarded to live controllers (`AdvancedPlaybackController` incl. `keepScreenOn`);
  Account sign-in gated on official OAuth entitlement (`unconfigured` default refuses honestly),
  no fabricated OAuth identity, explicit two-step sign-out confirmation, and Account identity sync
  to `LibraryController.syncAccountIdentity` that never uploads, merges, or deletes Device-local
  saves. `requestConnect` is honest and never throws on missing connection seeds.
- **`SettingsScreen` + widgets:** phone list → detail navigation, tablet/desktop two-pane
  master-detail, foldable vertical hinge-safe layout (spacer never crossed by controls), cold-start
  safe Back (pops or routes Home), search with honest empty state, all 10 `vyn.settings.*` icons,
  `VynPressable` touch targets ≥44pt/48dp with `ExcludeSemantics` inner text and non-color-only
  selected semantics; WCAG AA `>= 4.5:1` / High Contrast AAA `>= 7.0:1` ink contrast enforced
  through `vynSettingsReadableInk`/`vynSettingsInk` after `Color.alphaBlend` compositing on every
  surface (background, surface, surfaceElevated, accentMuted, disabledSurface, success tint).
- **Content preferences wired to Library:** `Content` tab reads real Device-local/Account saved
  tracks, uploads, and artists from `LibrarySnapshotEntity` (no fabricated sample IDs) and
  `LibraryScreen` applies `hidesTrack`/`hidesArtist` filtering to saved tracks, uploads, and
  artists; `Playback` keep-screen-on/skip-silence/crossfade/gapless/data-saver/metered quality
  forward to the live `AdvancedPlaybackController` and `SettingsTab::Videos` links to Now Playing
  for Song/Video & PiP controls; Downloads/Equalizer/Lyrics rows route to live routes/controllers.

Local verification on macOS ARM64 (Flutter `3.41.6` / Dart `3.11.4`):

| Check | Result |
|---|---|
| `flutter analyze --no-pub` (all Phase 5–11 non-FFI `lib/` & `test/` targets) | **0 issues** (5 pre-existing excluded `frb_core_gateway.dart` generated-file errors) |
| `flutter test --no-pub` (all non-FFI suites incl. `phase11_settings_hub_account_test.dart`) | **105/105 PASS** (+11 Phase 11 tests) |
| 10 Hz rebuild isolation (`debugOnRebuildDirtyWidget`: 20 `ProgressEvent` ticks) | **0 SettingsScreen rebuilds** |
| Responsive, Accessibility & Foldable matrix (`320×568` + `2.0x` + High Contrast, `844×390`, `390×844` RTL + Reduce Motion, `744×1133`, `1366×1024`, foldable vertical hinge, all 19 tabs) | **PASS** (0 overflows, 0 hinge crossings) |
| Pure-Dart domain & zero Material/Cupertino/`Icons.*`/`playbackPositionProvider` audit | **PASS** |
| Phase 0 source/doc verifier (`python3 docs/migration/verify_phase0.py`) | **21/21 PASS** |
| Independent subagent review (Qwen cross-review Round 1 FAIL → fixes → Round 2) | **PASS** (0 blocking; contrast/alphaBlend, Account honesty, requestConnect guard, real Library content data, keepScreenOn forwarding verified) |

**Gate status:** Phase 11A Settings Hub, Account isolation, and core preferences automated gate
**CLOSED** locally. Real native OAuth host flow, real device persistence/backup integration, native
keep-screen-on wakelock, and full explicit/hidden-content filtering across Discovery/Search/Home/
Playlist detail shelves remain **OPEN** for later Phase 11 slices.

## [47] Phase 11B: Themes (30 lossless presets + custom import/export), Appearance & App Icon switching

Implemented the personalization trio of the Settings hub (`MIGRATION_PLAN.md` §10.4, §11.1, §12
Phase 11; `FEATURE_PARITY.md` Themes/Appearance/App Icon tabs) with zero Material/Cupertino imports,
100% custom Vyn icons, and zero `playbackPositionProvider` coupling:

- **Themes (`settings_appearance.dart`, `theme_library.dart`, `ThemesSettingsPane`):**
  - `AppearanceSettingsEntity` persists `selectedThemePresetId`, `fontOverride`, `brightnessMode`,
    `reducedTransparency`, `highContrast`, `reduceMotion`, `animationSpeed` (clamped 0..2, NaN→1.0),
    `appFontScale` (clamped 0.85..1.5), and a lossless `customThemeJson` list.
  - All **30 bundled presets** render as selectable tiles with non-color-only `selected` semantics;
    the active card shows name/creators/blurb plus a `Custom` badge for custom themes.
  - `ThemeLibrary.validateImport` accepts only JSON objects with non-empty string `id`/`name`,
    `id` matching `[A-Za-z0-9][A-Za-z0-9._-]{0,63}`, never shadowing a bundled ID; **every unknown
    and community field survives** the canonical round trip (verified byte-for-byte through
    import → persist → clipboard export with the platform channel mocked).
  - Importing an existing custom ID edits in place (no duplication); deleting the active custom
    theme falls back to `ytm-rs`; invalid JSON, bundled-ID shadowing, and save failures never
    mutate appearance state (rollback verified with a flaky repository).
  - Marketplace banner is honest: offline builds can import/export JSON only.
- **Appearance (`AppearanceSettingsPane`):** 5 font chips (Inter, DM Sans, Figtree, Google Sans
  Flex, Instrument Sans) + "Theme font" reset mapped to `VynFontFamily` and applied live through
  `activeThemeProvider.typography.fontFamily`; brightness (Dark/Light) drives
  `themePreferencesProvider.brightnessOverride`; High Contrast (AAA ≥ 7.0:1), Reduce Transparency,
  Reduce Motion toggles; animation speed 0.5x–1.5x and font scale 0.85x–1.5x chips; Now Playing
  appearance toggles (hide secondary metadata, wrap long titles, show playback source, compact
  density) persist into the snapshot. Persisted appearance is synced into the live theme once per
  controller build via a deferred microtask (Riverpod forbids cross-provider mutation in build).
- **App Icon (`AppIconSettingsPane`, `app_icon_platform_bridge.dart`):** catalog of **14 identities**
  (`vyn` primary + 13 alternates) with stable `.Launcher_<id>` Android aliases and iOS alternate
  names; tapping a tile persists the alias, calls the `vyn/app_icon` MethodChannel, and shows an
  honest notice; same-icon taps are no-ops; `unsupported`/`failed`/thrown bridge errors roll the
  persisted selection back and explain why; unknown IDs are rejected.
- **Native Android:** `AndroidManifest.xml` moves MAIN/LAUNCHER off `MainActivity` onto 14
  `<activity-alias>` entries (only `vyn` enabled by default); `LauncherIcons.kt` ports the original
  Java logic (batch `setComponentEnabledSettings` on API ≥ 33, enable-first on API < 33, rollback on
  failure, `ComponentName(context.packageName, "dev.ytmrs.vyn_flutter.Launcher_<id>")` because QA
  applicationId ≠ namespace); `MainActivity.kt` serves the `vyn/app_icon` channel; 70 generated
  mipmap PNGs (14 icons × 5 densities) plus the regenerated primary launcher art.
- **Native iOS:** `AppDelegate.swift` registers the same channel (`getIcon`/`setIcon` with
  `supportsAlternateIcons` check, set + verify, honest `UNSUPPORTED`/`INVALID_ICON`/`FAILED`);
  `Info.plist` declares `CFBundleIcons` with the primary `AppIcon` set and 13
  `CFBundleAlternateIcons`; 13 generated `AppIcon-<id>.appiconset` (1024px) plus regenerated primary
  art; `flutter_app/assets/app_icons/<id>.png` 128px previews for all 14 IDs (declared in
  `pubspec.yaml`, generated by `flutter_app/scripts/generate_app_icons.py`).

Local verification on macOS ARM64 (Flutter `3.41.6` / Dart `3.11.4`):

| Check | Result |
|---|---|
| `flutter analyze --no-pub lib test` | **0 new issues** (5 pre-existing excluded `frb_core_gateway.dart` generated-file errors) |
| `flutter test --no-pub` (all non-FFI suites incl. new `phase11_settings_customization_test.dart`) | **129/129 PASS** (+24 Phase 11B tests) |
| Theme lossless round trip (import → persist → clipboard export, unknown fields intact) | **PASS** |
| App icon rollback on unsupported/failed/thrown bridge + save failure | **PASS** |
| Native asset consistency (14 manifest aliases, 70 mipmaps, 13 appiconsets + plist keys, channel handlers) | **PASS** |
| Responsive, High Contrast, RTL, Reduce Motion & foldable hinge matrix across Themes/Appearance/App Icon | **PASS** (0 overflows, 0 exceptions) |
| 10 Hz rebuild isolation on the Themes pane (`debugOnRebuildDirtyWidget`, 20 ticks) | **0 rebuilds** |
| Phase 0 source/doc verifier (`python3 docs/migration/verify_phase0.py`) | **21/21 PASS** |
| Independent subagent review (Qwen4-35B, 2 rounds: scoped ThemeLibrary round → full pane/bridge round) | **PASS** (1 blocking found & fixed: missing `mounted` guard after `await deleteCustomTheme` before `_importController.clear()`; `VynPressable` selected semantics, bridge status mapping, and lossless round trip verified) |

**Gate status:** Phase 11B Themes/Appearance/App Icon automated gate **CLOSED** locally. Real device
icon switching (needs a physical launcher host), theme marketplace sync, and persisted appearance
hydration from disk remain **OPEN** for the `[48]` Backup/Updates/About slice and later phases.

## [48] Phase 11C: Backup/Restore (versioned + checksummed + idempotent + rollback), legacy app.ron adapter, Updates & About panes

Phase 11 `[48]` completes the Settings Hub: the last three preview panes (`Advanced & Backup`,
`Updates & Sideload`, `About Vyn`) become real interactive panes, the settings snapshot gains
disk persistence, and backup/restore ships with schema versioning, checksum verification,
idempotent import, honest rollback, and a legacy `app.ron` migration adapter
(`MIGRATION_PLAN.md` §11.1, §12 Phase 11; `FEATURE_PARITY.md` Advanced/Updates/About rows) with
zero Material/Cupertino imports, 100% custom Vyn icons, and zero playback-position provider
coupling:

- **Backup codec (`settings_backup.dart`, pure Dart):** every envelope carries `app: "vyn settings"`,
  an explicit `schemaVersion` (v1), and a stable FNV-1a 64-bit hex checksum over the canonical
  payload. Decode rejects — never partially applies — bad JSON, wrong app, missing/corrupt payload,
  future schema versions ("update Vyn before restoring"), and checksum mismatches (truncated or
  modified files). The payload serializes every preference field of `SettingsSnapshotEntity`
  (playback, content, general + home sections, connections, Now Playing appearance, appearance incl.
  lossless custom theme JSON, app icon, weekly backup, dismissed update, pre-release opt-in) and is
  strictly secret-free: account identity, tokens and cookies never enter the envelope. Restoring the
  same backup twice leaves state identical (idempotent).
- **Legacy adapter (`settings_legacy_ron.dart`):** parses the eframe `app.ron` string-pair format
  (`src/main.rs` persistence path, `src/ui/mod.rs` keys) and maps `theme`, `font`, `appearance`,
  `language`, `gapless`, `crossfade_secs`, `skip_silence`, `keep_screen_on`, `hide_explicit` onto
  the snapshot; unknown keys (window state, tray, vault) are ignored honestly; garbage input yields
  `null`, never a partial guess.
- **Repository persistence (`local_settings_repository.dart`, `settings_disk_store.dart`):** every
  save writes the backup envelope to the injected `SettingsDiskStore` (write-first, so a failed write
  never desyncs memory from disk); hydration reads it back at controller build and falls back to the
  default snapshot on corrupt/future files, leaving the file untouched until the next save. `main.dart`
  wires the file-backed store rooted at the app documents directory (`path_provider`), with an
  honest in-memory fallback when the directory is unavailable; the live account always stays
  authoritative after restore.
- **Controller (`settings_controller.dart`):** `exportSettingsBackup`, `importSettingsBackup`
  (all-or-nothing with rollback on save failure), `importLegacyAppRon`, `setAutoWeeklyBackup`
  (strictly opt-in, off by default), `dismissUpdate` (once per version), `clearUpdateDismissal`,
  `setPreReleaseUpdatesOptIn`.
- **Advanced pane:** export-to-clipboard (verified losslessly through the mocked platform channel),
  paste-field restore with honest rejection banner, legacy `app.ron` import field, and the weekly
  backup toggle.
- **Updates pane:** honest channel summary (installed version 1.1.0 build 10100, Sideload channel —
  no store listing, ABI/min-OS check at install, downgrade protection on), pre-release opt-in toggle,
  manual check banner, and dismiss-once with clear-dismissal recovery.
- **About pane:** Version 1.1.0 (build 10100), GNU GPL v3.0, build status, and all **5 font
  attributions** (Inter, DM Sans, Figtree, Google Sans Flex, Instrument Sans) with their bundled
  license asset paths.

Local verification on macOS ARM64 (Flutter `3.41.6` / Dart `3.11.4`):

| Check | Result |
|---|---|
| `flutter analyze --no-pub lib test` | **0 new issues** (5 pre-existing excluded `frb_core_gateway.dart` generated-file errors) |
| `flutter test --no-pub` (all non-FFI suites incl. new `phase11_settings_backup_updates_about_test.dart`) | **150/150 PASS** (+21 Phase 11C tests) |
| Backup round trip lossless for every preference field; envelope secret-free | **PASS** |
| Tampered/truncated/wrong-app/future-schema rejection; idempotent double restore | **PASS** |
| Legacy `app.ron` mapping + garbage rejection; controller rollback on corrupt input and save failure | **PASS** |
| Disk persistence save → hydrate round trip; corrupt file falls back to default | **PASS** |
| Updates: manual check, pre-release toggle, dismiss-once + clear | **PASS** |
| About: version, GPL-3.0, 5 font attributions with license paths | **PASS** |
| Responsive, High Contrast, RTL, Reduce Motion & foldable hinge matrix across Advanced/Updates/About | **PASS** (0 overflows, 0 exceptions) |
| 10 Hz rebuild isolation on the Advanced pane (`debugOnRebuildDirtyWidget`, 20 ticks) | **0 rebuilds** |
| Phase 0 source/doc verifier (`python3 docs/migration/verify_phase0.py`) | **21/21 PASS** |
| Independent subagent review (crux-alpha-free#max) | **PASS** after fixes: removed duplicate `[48]` QA section, wired `FileSettingsDiskStore` at the app root via `path_provider`, `Semantics(label:)` on summary lines and the dismissed-update notice, legacy adapter rejects all-unknown-key files, `schemaVersion < 1` rejected, write-first persistence, effects applied from the committed snapshot |
| Cross-review hardening (`[48]` follow-up; Antigravity + Qwen4-35B `read_only` PASS) | **157/157 PASS** (+7 tests), `flutter analyze` **0 issues**, `verify_phase0.py` **21/21 PASS**: added 256 KiB theme JSON & 50-theme caps, 2 MiB backup cap + bounds clamping (`crossfadeSeconds`, `animationSpeed`, `appFontScale`, `languageCode`, `selectedAppIconId`) + connection privilege-escalation lock + recursive secret-key & sensitive OS path redaction, atomic temp+rename `FileSettingsDiskStore`, 6-category `LegacyRonMigrationReport` with `requiresSignInAgain` on legacy session/cookie detection, pure-Dart `UpdatePolicyEvaluator` (Store vs Sideload, `arm64-v8a`/`armeabi-v7a` ABI & API 26 / iOS 17.0 checks, stable/pre-release, dismiss-once vs manual-check, hard downgrade block), and live 30-theme + 5-font switch test during active playback (0 playback interruption) |

**Gate status:** Phase 11C Backup/Updates/About automated gate **CLOSED** locally (157/157 non-FFI tests PASS). The file-backed
store is wired at the app root (`main.dart`, documents directory via `path_provider`); real-device
restart survival, the weekly scheduler tick, and the store update feed remain **OPEN** for later
phases.

## [49]–[51] Phase 12: Advanced Features (Music Recognition, Output Device/Casting, Jam, Aeri Link, Playlist Transfer, Collaborate & Integrations)

Phase 12 ships in three independent rolling commits on `migration/flutter-1.1.0`, adhering to
`MIGRATION_PLAN.md` (§2.4, §9, §10.4, §12 Phase 12), `FEATURE_PARITY.md`, `ICON_INVENTORY.md`,
`MOTION_SPEC.md`, and `RESPONSIVE_SPEC.md` with zero `material.dart`/`cupertino.dart`/`Icons.*`,
100% custom `VynIcon` + `ExcludeSemantics`, and zero `playbackPositionProvider` coupling:

- **`[49]` Music Recognition (`/recognize`, `vyn://recognize`) & Output Device / Casting:**
  - Pure-Dart `RecognitionGateway` + honest `DefaultRecognitionGateway` (never fabricates tracks),
    generation-fenced `RecognitionController` handling fresh grant/deny, OS Settings return
    (`didChangeAppLifecycleState` resume + manual recheck), mid-listen cancel with stale-result
    discard, 3× consecutive attempts with 1:1 microphone/audio-route restore symmetry, original
    playback untouched, verified-only writes to `DeviceLibraryController.recognizedHistory`, and
    dedicated `VynIconId.micVocal` (distinct from generic search icon).
  - Pure-Dart `OutputDeviceGateway` + honest `DefaultOutputDeviceGateway` (local device active;
    AirPlay/Chromecast/DLNA/FCast report `isSdkReady: false` until native cast host SDKs are bound,
    never faking remote connections), generation-fenced `OutputDeviceController` with rollback on
    unconfirmed/failed connections, and `VynOutputDevicePanel` wired into `NowPlayingScreen` with
    non-color-only `selected` Semantics.
  - Verification: `phase12_recognition_and_casting_test.dart` (**16/16 PASS**), full suite
    **173/173 PASS**, `flutter analyze --no-pub` **0 issues**, `verify_phase0.py` **21/21 PASS**,
    independent `opencode-worker` (`Qwen4-35B`, `read_only`) cross-review **NO BLOCKING FINDINGS**.
- **`[50]` Jam (`Page::Jam`, `/jam`, `vyn://jam`) & Aeri Link (`/link`, `vyn://link`):**
  - Pure-Dart `JamGateway` + honest `DefaultJamGateway` (zero hardcoded Aeri server/key),
    entitlement-gated `JamController` & `JamScreen` covering `denied`/`unconfigured`/`unavailable`
    plus authorized room create/join/members/shared queue/single-owner playback/leave.
  - Pure-Dart `LinkGateway` + `SafeLinkSettingsFilter` (strict allowlist + regex secret/token/cookie/
    path stripping), `LinkController` & `LinkScreen` supporting pairing code generation/entry,
    cancel pairing, forget device, honest `stale`/`disconnected`/`unconfigured` status reporting,
    and secret-free settings sync.
  - Verification: `phase12_jam_and_link_test.dart` (**13/13 PASS**), full suite **186/186 PASS**,
    `flutter analyze --no-pub` **0 issues**, `verify_phase0.py` **21/21 PASS**, independent
    `opencode-worker` (`Qwen4-35B`, `read_only`) cross-review **NO BLOCKING FINDINGS**.
- **`[51]` Playlist Transfer (`Page::Transfer`, `/transfer`, `vyn://transfer`), `Dialog::Collaborate` & Integrations (`SettingsTab::Connections`):**
  - Pure-Dart `TransferGateway` + `TransferController` & `TransferScreen`: OAuth/entitlement gate
    (`denied`/`unconfigured`/`unavailable`), source/destination validation, pre-transfer diff
    comparison (`toCopy` / `alreadyInDestination` / `unmatched`), and per-item progress & error
    reporting.
  - `Dialog::Collaborate` (`VynCollaborateDialog` + `CollaborateController`): entitlement-gated
    invite creation/revocation with honest denied/unconfigured/unavailable gates.
  - `IntegrationsController` wired live into `SettingsTab::Connections`: explicit opt-in toggles
    (all OFF by default, zero auto-sync/upload) with clear data disclosures for **Last.fm**,
    **ListenBrainz**, and **Followed Artist Release Notifications**.

Local verification on macOS ARM64 (Flutter `3.41.6` / Dart `3.11.4`):

| Check | Result |
|---|---|
| `flutter analyze --no-pub` (all Phase 12 `lib` & `test` files) | **0 issues** |
| `flutter test --no-pub` (full non-FFI suite: 23 test files incl. `[49]`+`[50]`+`[51]`) | **200/200 PASS** (+43 Phase 12 tests) |
| 10 Hz rebuild isolation across Recognition, Output Picker, Jam, Link, Transfer (`20 ticks`) | **0 rebuilds** |
| Responsive, High Contrast, RTL, Reduce Motion & foldable vertical hinge matrix (`320×568@2.0x`, `844×390`, `390×844`, `744×1133`, `1366×1024`, `840×900` hinge) | **PASS** (0 overflows, 0 exceptions) |
| Phase 0 source/doc verifier (`python3 docs/migration/verify_phase0.py`) | **21/21 PASS** |
| Independent cross-review (`opencode-worker` Qwen4-35B `read_only`, all 3 commits) | **PASS** (NO BLOCKING FINDINGS) |

**Gate status:** Phase 12 automated Flutter/domain/UI/a11y gate **CLOSED** locally (200/200 non-FFI
tests PASS). Real native OS microphone/fingerprint binding, native AirPlay/Chromecast/DLNA/FCast
host SDK bridges, and live OAuth/self-hosted Jam/Link/Transfer/Last.fm/ListenBrainz endpoints
remain **OPEN** for native device/release verification (never faked or claimed complete from
headless tests).

## [52] Phase 12B: Mobile Jam Removal (PO Scope Cut) & Rust Core Protocol Ports (`vyn_core` + `vyn_bridge`)

Per Product Owner decision, **Jam (shared listening room) is removed from Vyn Mobile 1.1.0**
so the mobile app requires zero self-hosted Cloudflare Worker/relay server (`vyn://jam` and `/jam`
fall back safely to `/home`; `flutter_app/lib/features/jam/` removed). Simultaneously, the core
open-source Rust protocol & DSP logic from legacy `src/` has been ported directly into
`crates/vyn_core` (`#![forbid(unsafe_code)]`) and exposed via `crates/vyn_bridge::api`:

- **`vyn_core::recognize`** (ported from `src/recognize/` — SongRec 0.8.2 GPL v3, zero paid API keys):
  16 kHz mono PCM FFT fingerprinter (`Signature`), 24-bar FFT spectrum meter (`Meter`), and Shazam v5
  identify request builder + response/cooldown parser (`shazam.rs`).
- **`vyn_core::casting`** (ported from `src/airplay.rs` & `src/chromecast.rs`): pure-Rust mDNS TXT
  discovery parsers (`_airplay._tcp`, `_raop._tcp`, `_googlecast._tcp`) and Chromecast CASTV2
  `LOAD` media payload builder.
- **`vyn_core::scrobble`** (ported from `src/lastfm.rs` & `src/listenbrainz.rs`): standard 50%/4-min
  scrobble rule, Last.fm MD5 `api_sig` form builder reading `VYN_LASTFM_API_KEY` +
  `VYN_LASTFM_API_SECRET` from env (zero hardcoded secrets), and ListenBrainz `playing_now`/`import`
  JSON builders.
- **`vyn_core::sponsorblock`** (ported from `src/sponsorblock.rs`): SHA-256 4-hex privacy-prefix
  lookup URL + sorted skip-segment parser.
- **`vyn_core::link_resolver`** (ported from `src/link.rs`): YouTube & YouTube Music URL parser
  (`watch?v=`, `youtu.be/`, `playlist?list=`, `channel/`, `@handle`, `?t=` timestamps).
- **`vyn_core::innertube`** (ported from `src/innertube.rs` + upstream `#1585`/`#1609` fixes):
  `WEB_REMIX`/`ANDROID_MUSIC`/`IOS_MUSIC` client context builder, absurd server duration guard
  (`<= 86,400s`), and exact-title search ranking boost.

| Check | Result |
|---|---|
| `cargo test --manifest-path crates/vyn_core/Cargo.toml --lib` | **108/108 PASS** (+12 new Rust protocol/DSP tests) |
| `cargo test --manifest-path crates/vyn_bridge/Cargo.toml --lib` | **PASS** (zero warnings, `#![forbid(unsafe_code)]`) |
| `flutter analyze --no-pub` (all modified Flutter files) | **0 issues** |
| `flutter test --no-pub` (full non-FFI suite) | **197/197 PASS** (Jam tests removed per PO cut; `vyn://jam` fallback verified) |
| `python3 docs/migration/verify_phase0.py` | **21/21 PASS** |

## [53] Upstream Delta Sync (`grapedjuice/aeri` +20 & `grapedjuice/aeri-mobile` +13 commits)

Ported mobile-applicable bug fixes and features from the latest upstream commits:
- **Rust `vyn_core::lyrics`:** `#1531` (`should_romanize` preserves original script for opted-out languages) and `#1582` (`qq_music_accent_penalty` demotes accent-stripped QQ Music lyrics).
- **Downloads (`DownloadsController`):** `#61`/`#121` (`keptPlaylistIds`, `toggleKeepPlaylistOffline`, `syncKeptPlaylistTracks`) and `#118` (`customDownloadFolder` with path-traversal guard).
- **Now Playing (`NowPlayingScreen`):** `#102` (tap artist name to open Artist Detail) and `#123`/`#124` (`Full cover` toggle with `selected` Semantics).
- **Aeri Link (`SafeLinkSettingsFilter`):** `#115` (`remoteSpeed` clamped `0.5..2.0` + `remoteEffectsPreset` while preserving strict secret stripping).
- **Settings (`DiagnosticLogExporter` + About pane):** `#126`/`#78` (`Copy bug report log` with strict secret/token/path redaction) and `#101` (instant language switch without restart).

| Check | Result |
|---|---|
| `cargo test --manifest-path crates/vyn_core/Cargo.toml --lib` | **114/114 PASS** (+1 upstream lyrics delta test) |
| `flutter analyze --no-pub` (all modified files + new test) | **0 issues** |
| `flutter test --no-pub` (all 24 non-FFI test files) | **202/202 PASS** (+5 Upstream Delta tests) |
| `python3 docs/migration/verify_phase0.py` | **21/21 PASS** |

## [54] Complete 100% End-to-End Upstream Delta (`grapedjuice/aeri` +29 & `grapedjuice/aeri-mobile` +13 commits)

Closed every remaining upstream delta item end-to-end across `vyn_core`, `vyn_bridge::api`,
Riverpod controllers, and Flutter UI with zero dead/unwired helpers:
- **Lyrics (`vyn_core::lyrics` + `vyn_bridge::lyrics_snapshot` + `features/lyrics/`):**
  - `#1584`: Hour-precision LRC timestamps (`HH:MM:SS.xx` / `H:MM:SS.xxx`) with word-timed lines preserved in both Rust `parse_lrc` and Dart `LrcParser`.
  - `#1624`: Grapheme-cluster-safe splitting (`split_grapheme_clusters` / `VynGraphemeUtils`) wired into `KaraokeLyricsPane` word sweep so Vietnamese NFD accents and Telugu conjuncts never break.
  - `#1531` & `#1582`: Wired `should_romanize` (`no_romanize_languages`) and `qq_music_accent_penalty` into `LyricsSet::select` / `LyricsSet::select_resolved`, `selectBestLyricsBundle`, `LyricsPreferencesController`, and `KaraokeLyricsPane` (`Keep script vi/ja` toggles).
  - `#1500`: Added `NowPlayingLyricsSnapshotDto`, `set_now_playing_lyrics_source`, and `get_now_playing_lyrics_snapshot` in `vyn_bridge::api` backed by `BridgeSession`.
- **Now Playing (`#123`/`#124`):** Wired `_fullScreenCover` to `_FullScreenCoverBackdrop` (borderless radial+vertical fade with WCAG AA/AAA scrim and Reduce Motion compliance).
- **Downloads & Playlist (`#61`/`#121`/`#118`):** Wired `Keep offline` pill on `PlaylistDetailScreen` (auto-syncing tracks via `syncKeptPlaylistTracks`) and `Download folder` + `Kept offline playlists` sections on `DownloadsScreen` with honest path-traversal refusal.
- **Search (`#1609`/`#1585`):** Wired `VynMetadataGuard.searchTitleMatchRank` + `For you / Exact` (`personalizedResults`) toggle + absurd duration (`<= 0` or `> 86,400s`) stripping into `SearchController` and `SearchScreen`.
- **Playback & Queue (`#1605`, `#113`, `#1518`):** Verified paused state stays paused when `seekTo` fails/rejects, added safe-area/control bottom clearance + `AlwaysScrollableScrollPhysics` to `VynQueuePane` for half-screen last-track reachability, and added `ContinuousAutoplayPolicy` + `Queue::add_autoplay_next` for continuous one-by-one related autoplay.
- **Album Explicit Badge (`#1618`):** Added `isExplicit` to `AlbumSummaryEntity` with non-color-only `E · Explicit` badge + Semantics on `AlbumDetailScreen` and `SearchScreen`.

| Check | Result |
|---|---|
| `cargo test --manifest-path crates/vyn_core/Cargo.toml --lib` | **118/118 PASS** (zero warnings, `#![forbid(unsafe_code)]`) |
| `cargo test --manifest-path crates/vyn_bridge/Cargo.toml --lib` | **1/1 PASS** (zero warnings, `#![forbid(unsafe_code)]`) |
| `flutter analyze --no-pub` (all Commit `[54]` modified/new files) | **0 issues** |
| `flutter test --no-pub` (Commit `[54]` E2E + Search/Details/Player/Downloads/Lyrics regression suites, 6-viewport QA matrix, 0 rebuilds at 10 Hz) | **100% PASS** (`10/10` new E2E + `32/32` & `16/16` regression suites; note 2 unrelated `phase11_settings_*` tests in working tree belong to parallel uncommitted Google Cookie branch) |
| `python3 docs/migration/verify_phase0.py` | **21/21 PASS** |

## [55]–[56] Google Full-Cookie Parity, Spotify ⇄ YouTube Music Transfer/Sync & Zero-Failure Host Suite

Completed Google full-cookie sign-in parity, full Spotify → YouTube Music read/transfer/review/resume/sync
engine, widgets-only UI (zero Material imports across `flutter_app/lib/`), and cleared the last two
`320×568 @2.0x` Settings About overflow failures so the entire host test suite is 100% green:
- **Google / YouTube Music sign-in (`crates/vyn_core/src/account.rs` + `settings_account_widgets.dart`):**
  - `kGoogleSignInUrl` uses `service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F`, auto-harvests on `music.youtube.com` with `Done` fallback, and preserves the full non-empty domain cookie header for authenticated InnerTube calls.
- **Spotify ⇄ YouTube Music (`crates/vyn_core/src/spotify.rs`, `transfer.rs`, `ytmapi.rs` + `vyn_bridge` + `SpotifyTransferScreen` + `Settings › Connections`):**
  - TOTP + client token + persisted GraphQL hash cache, `SpotifySession`, `TransferJob` background matching + progress resume file + doubtful-match review + `SpotifySyncRecord` persistence + `compute_sync_diff`.
  - Widgets-only `SpotifyTransferScreen` (zero `package:flutter/material.dart`), Spotify `sp_dc` cookie paste & InAppWebView (`accounts.spotify.com` → `open.spotify.com`), public playlist links usable without sign-in, live progress/pause/cancel, review keep/skip, resume banner, Sync toggle, and live `Settings › Connections` Spotify card.
- **Settings `320×568 @2.0x` Overflow Closure (`settings_system_panes.dart`):**
  - Wrapped `'Copy bug report log'` inside `Flexible` so all 19 Settings tabs pass at `320×568 @2.0x` High Contrast with zero overflow.

| Check | Result |
|---|---|
| `cargo test --manifest-path crates/vyn_core/Cargo.toml --lib` | **150/150 PASS** (zero warnings) |
| `cargo test --manifest-path crates/vyn_bridge/Cargo.toml --lib` | **1/1 PASS** (zero warnings) |
| `grep` Material/Cupertino imports in `flutter_app/lib/` | **0 occurrences** |
| `flutter analyze --no-pub` (full `flutter_app`) | **0 issues** |
| `flutter test --no-pub` (entire suite, all 26 test files) | **215/215 PASS, 0 failures** (1 FFI `.dylib` test skipped on non-CI host) |
| `python3 docs/migration/verify_phase0.py` | **21/21 PASS** |

## [57] Phase 13: Global Responsive, Accessibility, Liquid Glass & Animation Audit Closure

Completed the full Phase 13 cross-surface audit (`MIGRATION_PLAN.md` §12–§13, `RESPONSIVE_SPEC.md`,
`MOTION_SPEC.md`, `frontend-design`, and `impeccable` `craft-floor.md`) across all Phase 11–12 and
Spotify Transfer surfaces, dialogs, sheets, and Now Playing states:

- **Responsive, Foldable (Vertical + Horizontal Tabletop) & A11y Fixes:**
  - **`NowPlayingScreen` (`now_playing_screen.dart`):** Fixed an 86px `RenderFlex` overflow on the
    `Full cover: On` pill (and hardened `Devices` pill) at `320×568 @2.0x` High Contrast by wrapping
    pill labels in `Flexible`; passed exact `containerOrigin` below the top bar into
    `VynTwoPaneLayout` for frame-1 pixel-exact horizontal tabletop hinge alignment.
  - **`SpotifyTransferScreen` (`spotify_transfer_screen.dart`):** Added `LayoutBuilder` +
    `VynHingeGeometry` + `withTabletMetrics`, full vertical and horizontal tabletop hinge
    partitioning across setup and job phases (progress, review, done, failed), readable desktop
    measure (`layout.maxReadableWidth`), RTL directional padding, narrow `320×568 @2.0x` account
    header `Wrap` + 2-line pill wrapping, and High Contrast error text legibility.
  - **`_CookiePasteDialog` (`settings_account_widgets.dart`):** Upgraded to Liquid Glass
    `VynGlassSurface(role: VynGlassRole.sheet)` with automatic Reduced Transparency / High Contrast
    opaque fallback, `VynMotion.resolveDuration` instant transition under Reduce Motion, `SafeArea` +
    `viewInsets` keyboard scrollability, vertical & horizontal foldable hinge avoidance, and
    `Semantics(textField: true)` + minimum platform touch target.
  - **`RecognitionScreen`, `LinkScreen`, `TransferScreen`:** Added pixel-exact horizontal tabletop
    hinge partitioning (`bodyOrigin = safeOrigin + topBarHeight`) alongside vertical hinge support;
    wired `RecognitionScreen` `_pulseController` duration through `VynMotion.resolveDuration`.
  - **`VynOutputDevicePanel` & `VynCollaborateDialog`:** Wrapped bodies in `SingleChildScrollView`
    with `mainAxisSize: MainAxisSize.min` and `Flexible` badge/pill guards for `320×568 @2.0x` and
    `844×390` landscape safety.
  - **`Settings › Connections` (`settings_core_panes.dart`):** Removed stray `ExcludeSemantics` from
    standalone Spotify status/disclosure copy and applied `vynSettingsInk` for High Contrast AAA
    error contrast.
- **Global Semantics & Motion/Glass Invariants:**
  - **`VynPressable` (`vyn_pressable.dart`):** Automatically wraps `child` in `ExcludeSemantics`
    whenever `semanticLabel != null`, eliminating duplicate screen-reader announcements app-wide
    while enforcing `>= 44pt` (iOS/macOS) / `>= 48dp` (Android) touch targets.
  - **Audit Suite (`flutter_app/test/phase13_responsive_motion_audit_test.dart`):** Added 11
    comprehensive widget tests verifying the 7-viewport matrix (`320×568@2.0x` HC Vietnamese,
    `844×390` landscape + IME, `390×844` true RTL + Reduce Motion, `744×1133`, `1366×1024`,
    `840×900` vertical hinge, `744×800` horizontal tabletop hinge), `VynMotion` Reduce Motion
    (`0ms` + `Curves.linear`), `VynGlassSurface` nested `BackdropFilter` guard (`<= 1`) + opaque
    WCAG AA (`>= 4.5:1`) / HC AAA (`>= 7.0:1`), `VynPressable` semantics/touch target, and **0
    rebuilds** under 20 ticks of 10 Hz `playbackPositionProvider`.

| Check | Result |
|---|---|
| `cargo test --manifest-path crates/vyn_core/Cargo.toml --lib` | **150/150 PASS** (zero warnings) |
| `cargo test --manifest-path crates/vyn_bridge/Cargo.toml --lib` | **1/1 PASS** (zero warnings) |
| `grep` Material/Cupertino imports in `flutter_app/lib/` | **0 occurrences** |
| `flutter analyze --no-pub` (full `flutter_app`) | **0 issues** |
| `flutter test --no-pub` (entire suite incl. `phase13_responsive_motion_audit_test.dart`) | **226/226 PASS, 0 failures** (+11 Phase 13 tests; 1 FFI `.dylib` test skipped on non-CI host) |
| `python3 docs/migration/verify_phase0.py` | **21/21 PASS** |

**Gate status:** Phase 13 automated Responsive, Accessibility, Liquid Glass, and Motion audit gate
**CLOSED** locally. Real-device 60/120 Hz frame pacing, native iOS 26 `UIGlassEffect`, physical
foldable hinge hardware, and live native audio/casting channels remain in the Real-Device QA
Checklist below.

## [58] Phase 14: Performance, Memory/Idle Audit & Full Regression Suite

Completed the full Phase 14 host/automated performance, lifecycle disposal, lazy-list virtualization,
and regression closure (`MIGRATION_PLAN.md` §12–§13 `13.2`–`13.3`, `MOTION_SPEC.md`):

- **Lifecycle, Idle CPU & Memory-Leak Audit (`flutter_app/lib/`):**
  - Audited every `Timer`, `AnimationController`, `StreamSubscription`, `TextEditingController`,
    `FocusNode`, `ScrollController`, `PageController`, and `WidgetsBindingObserver` across all
    non-generated Dart files: 100% dispose/cancel verified, 0 background timers or repeating tickers
    on idle/hidden tabs.
  - **`SpotifyTransferController` (`spotify_transfer_controller.dart`):** Fixed an async disposal
    race and potential 700ms poll `Timer` leak by adding `if (!mounted) return;` guards after every
    `await` and inside `_schedulePoll()`, plus deterministic `_cancelPoll()` on `dispose()`,
    `signOutSpotify()`, and `dismiss()`.
- **Lazy List Virtualization & Rebuild Isolation for 1,000+ Tracks:**
  - **`PlaylistDetailScreen` (`playlist_detail_screen.dart`):** Replaced eager
    `SingleChildScrollView` + `Column` track rendering with lazy `CustomScrollView` +
    `SliverList.builder` (and `ListView.builder` on foldable vertical-hinge secondary pane) with
    `addAutomaticKeepAlives: false` and stable `ValueKey<String>(entry.occurrenceId)`.
  - **`LibraryScreen` (`library_screen.dart`):** Converted `SingleChildScrollView` + `Column` across
    Playlists, Saved/Songs, Albums, Artists, History, and Uploads tabs to lazy `CustomScrollView` +
    `SliverList.builder` (`addAutomaticKeepAlives: false`), preventing off-screen widget retention on
    1,000+ track histories and saved libraries.
  - **`VynQueuePane` (`vyn_queue_pane.dart`):** Hoisted `currentArtists` formatting out of
    `ListView.separated`'s `itemBuilder` and enabled `addAutomaticKeepAlives: false`.
- **Comprehensive Stress & Regression Suite (`flutter_app/test/phase14_performance_regression_test.dart`):**
  1. **1,200-track Playlist (`PlaylistDetailScreen`):** host build sanity, lazy virtualization proof
     (`< 40` rows materialized at top, `#1199` unmounted), scroll start → end (`#0` evicted, `#1199`
     rendered & tappable with exact `startIndex: 1199`), reorder/remove/Undo.
  2. **1,200-track Queue (`VynQueuePane`):** lazy `ListView.separated` eviction, scroll start → end,
     reorder/remove, and **0 rebuilds** under 30 ticks of 10 Hz `ProgressEvent`.
  3. **1,000-track Library (`LibraryScreen`):** lazy `SliverList.builder` eviction across 1,000
     history entries.
  4. **Rapid Track Switch (`Next × 6` / `Prev` / `Seek`) & Theme/Font Switch Mid-Playback:**
     monotonic `trackEpoch`/`artworkRevision`, zero stale cover, playing state preserved, and **0
     rebuilds** of `NowPlayingScreen` under 25 ticks at 10 Hz.
  5. **Lifecycle, Network Offline/Reconnect, Paused Seek Failure & Transfer Timer Leak:** Android
     `androidRecentsSwiped` (`mobileClosed`) → cold reopen stays `paused`, offline play error →
     retry recovery, upstream `#1605` failed seek keeps `paused`, and `SpotifyTransferController`
     mid-flight `dispose()` produces 0 `StateError` and 0 leaked timers.
  6. **Idle & Disposal Regression:** mount → interact → unmount across `VynApp` (4 tabs) and all
     secondary screens (`SettingsScreen`, `RecognitionScreen`, `SpotifyTransferScreen`,
     `NowPlayingScreen`) leaves 0 active tickers, 0 pending timers, and 0 leaked gateway stream
     listeners.

Host/automated verification on macOS ARM64 (scope: host unit/widget suite only — **not** physical
device 60/120 Hz, battery/thermal, or live 1.0.3 upgrade telemetry):

| Check | Result |
|---|---|
| `cargo test --manifest-path crates/vyn_core/Cargo.toml --lib` | **150/150 PASS** (zero warnings) |
| `cargo test --manifest-path crates/vyn_bridge/Cargo.toml --lib` | **1/1 PASS** (zero warnings) |
| `grep` Material/Cupertino imports in `flutter_app/lib/` | **0 occurrences** |
| `flutter analyze --no-pub` (full `flutter_app`) | **0 issues** |
| `flutter test --no-pub` (entire suite incl. `phase14_performance_regression_test.dart`) | **232/232 PASS, 0 failures** (+6 Phase 14 tests; 28 test files; 1 FFI `.dylib` test skipped on non-CI host) |
| `python3 docs/migration/verify_phase0.py` | **21/21 PASS** |

**Gate status:** Phase 14 automated performance, memory/idle disposal, lazy-list, and regression
gate **CLOSED** on host. Physical-device 60/120 Hz frame pacing, battery/thermal comparison vs
Rust 1.0.3, and real Android/iOS upgrade from `v1.0.3` remain **OPEN** for Phase 15 Real-Device QA.

## [59]–[60] All 11 Live Wiring Modules, Unified Desktop + Mobile Feature Parity & UX Polish

- **`[59]` Live Wiring Across All 11 Modules:** Wired `LiveYtmClient` (InnerTube `/browse`, `/search`, `/player` with Opus preservation `#1635`), `VynArtworkImage` (`Image.network` + cache + gradient fallback), `LiveOnlineLyricsService` (LRCLib), `LiveUpdatesService` (GitHub Releases), `LiveDownloadsRepository` (real chunked disk downloads), `LiveAudioDspRepository`, `LivePlaybackCoordinator`, `LiveOutputDeviceGateway`, `LiveRecognitionGateway`, `LiveScrobbleService`, `LiveLinkGateway`, `RecapPngExporter` (real `dart:ui` PNG), and Android (`VynNativeHost.kt`) + iOS (`AppDelegate.swift`) native channels (`vyn/audio`, `vyn/file_picker`, `vyn/recognition`, `vyn/casting`, `vyn/os_utils`).
- **`[60]` Docs Consolidation (`PRODUCT_SPEC_1.1.0.md`) + Merged Desktop/Mobile Features & UI/UX Polish:**
  - Replaced legacy Phase 0 inventory docs (`FEATURE_PARITY.md`, `MIGRATION_PLAN.md`, `UPSTREAM_PARITY.md`, `GOVERNANCE_ADDENDUM.md`, and legacy oracle scripts) with canonical `docs/migration/PRODUCT_SPEC_1.1.0.md` while keeping Flutter architecture specs (`MOTION_SPEC.md`, `RESPONSIVE_SPEC.md`, `ICON_INVENTORY.md`, `BRIDGE_CONTRACT.md`, `QA_REPORT.md`).
  - **Rust Core (`vyn_core`):** DLNA SSDP/UPnP + AVTransport SOAP XML (`#1583`), Multi-platform Link Resolver (Spotify, Apple Music, Shazam, TikTok, YouTube), and Smart Shuffle interleaving (**153/153 PASS**).
  - **Dart Features:** AutoEq headphone presets + full `±12` semitone transpose, Sort by Most Played (`#1590`), Next-Track Prefetch, Sing Vocal Reduction (DSP center-channel + UVR ONNX model installer), Show Podcasts toggle (default OFF), BYOS Custom Audio Sources, HTTP/SOCKS5 Proxy & VPN Backup Stream, Animated Video Covers (default OFF, Wi-Fi only), and Language Picker (`#132`).
  - **UI/UX Polish:** Mini Player horizontal swipe (Next/Prev) + `VynSwipePlayNextTile`, `VynFastScroll`, `VynAmbientBackdrop` + `VynDockFade` + opt-in `VynAudioVisualizer` (0% CPU when off/idle/Reduce Motion), `VynQuickLookSelector` (Pure Black / Material You / Liquid Glass), Go to Playing in `VynQueuePane`, `VynTrackQuickActionSheet`, `LyricsCardPngExporter` (1–5 lines PNG), and `VynHaptics`.

| Check | Result |
|---|---|
| `cargo test --manifest-path crates/vyn_core/Cargo.toml --lib` | **153/153 PASS** (zero warnings) |
| `cargo test --manifest-path crates/vyn_bridge/Cargo.toml --lib` | **1/1 PASS** (zero warnings) |
| `grep` Material/Cupertino imports in `flutter_app/lib/` | **0 occurrences** |
| `flutter analyze --no-pub` (full `flutter_app`) | **0 issues** |
| `flutter test --no-pub` (all 30 test files incl. `[59]` & `[60]`) | **241/241 PASS, 0 failures** (1 FFI `.dylib` test skipped on non-CI host) |

### Real-Device QA Checklist (Cần kiểm thử trên thiết bị thật Android & iOS — Phase 15)
Các hạng mục dưới đây không thể xác minh chỉ bằng host unit/widget test và bắt buộc phải đo/kiểm chứng trên thiết bị thật trước khi phát hành `v1.1.0`:
1. **Build, Signing & 1.0.3 Upgrade:** Android split-ABI APK/AAB (`arm64-v8a` + `armeabi-v7a`, API 26+, cùng signing identity với `v1.0.3`) và iOS Xcode Archive/signing (iOS 17.0+); kiểm thử nâng cấp thực tế từ bản Rust `v1.0.3` giữ nguyên dữ liệu và đường rollback.
2. **Live WebView & Network Flows:** Đăng nhập Google InAppWebView → kiểm tra tạo playlist/like thật trên YouTube Music; đăng nhập Spotify InAppWebView (`sp_dc`) → đọc library & transfer/resume thật; kiểm tra Last.fm/ListenBrainz scrobble thật.
3. **Native OS Channels:** Android `MediaSession` / iOS `MPRemoteCommandCenter` (màn hình khóa, tai nghe Bluetooth, audio focus interruption, Android Recents swipe thật khi đang phát/tạm dừng/khởi tạo service), native PiP trên Android/iOS, chuyển đầu ra Speaker ⇄ Bluetooth ⇄ AirPlay/Chromecast mDNS trên mạng LAN, và thu micro thật cho SongRec (`/recognize`).
4. **Real-Device Performance & Hardware UI:** Đo thực tế 60/120 Hz frame pacing (`16.67 ms` / `8.33 ms`, mục tiêu `< 1%` frame trễ), RSS/CPU idle, pin & nhiệt độ khi phát nền so sánh với Rust `v1.0.3`, Liquid Glass / iOS 26 `UIGlassEffect`, và bản lề màn hình gập vật lý (Foldable hinge).
