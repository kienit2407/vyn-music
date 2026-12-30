# Headless ownership / bridge contract (proposed, not implemented)

Stable anchors: `mobile/src/lib.rs:289–352` creates one audio handle, Backend and Media with direct control; `src/ui/responses.rs::pump_events` drains backend/audio/media events, `src/ui/playback.rs::restore_session` and transport functions own key transitions, `src/audio.rs::spawn` creates the worker. `src/backend.rs` exposes 78 Req / 79 Resp variants including conditional/desktop-only ones. These are **legacy implementation details**, not 157 Flutter methods.

## Boundary and ordered extraction

1. New `crates/vyn_core`, independently buildable without egui/eframe/wgpu/Flutter or network at startup. Do not add a root workspace that invalidates current mobile profiles/patches. Begin with canonical Thumb/Link/Track/Target types and pure behavior from `src/model.rs`; preserve serde defaults/omissions and stable re-exports. Change only crop projection: neutral UV bounds → egui adapter for `src/ui/widgets.rs` and `nowplaying.rs`; keep UI-only helpers/i18n outside. Snapshot old+new wire fixtures, missing fields, duplicate IDs, 1:1, 4:3, wide and zero-dimension covers.
2. Extract queue + shuffle + hidden as one behavior group, with pure Jam occurrence DTO only (not network Jam); no two queues. Maintain pin/manual/history/radio separation, offline local policy, duplicates, undo, persisted preceding/following window. Mobile `cfg(target_os)` isn't exercised by default Linux tests: explicitly expose/test mobile policy, never spoof the host target. Core and existing mobile dependency locks updated minimally. `mobile/build.rs` regenerates audio/media/airplay/hls wrappers: edit canonical source/adapters, not generated copies.
3. Assemble owner with injected storage/clock/catalog/authorized media adapter, audio/decoder and event sink. The audio thread holding a sender clone and process-global references cannot be stopped by merely dropping a Flutter widget / handle. App runtime starts only when authorized; fixture-only tests must not start full network backend. Stable output path is rodio/cpal: backend status alone is not proof of decoded or audible samples. Gate: real authorized local decode into an observed output sink, seek/end/pause/resume timing, plus physical route/keys later.
4. Attach Riverpod façade and GoRouter via flutter_rust_bridge v2 only after headless behavior contracts pass. Pure Dart domain and immutable presentation models; no widget opens files, sends legacy Req, handles OAuth material or manipulates the queue. No Bloc/GetIt/AutoRoute duplicate system. Preserve existing crate naming/native identity until packaging gate.

## Proposed language-neutral messages

IDs below are design names, **not** shipping APIs. Commands are intents, not substitutions for authoritative completion events.

| Boundary | Illustrative fields | Who owns it / invariant |
|---|---|---|
| Session handle | generation, API/schema version, capabilities | core/platform create one owner per app instance; flapping widget lifecycle never constructs another player |
| Command + Ack | cmdId, generation, expectedRevision?, kind, payload; accepted/rejected + reason | serialize mutations on owner; ack ≠ playback or persisted success; duplicate cmdId never duplicates a queue item |
| PlaybackSnapshot | revision, track/occurrence ID, state, positionMs, observedMonotonicTime, duration?, rate, buffering, route, repeat | core publishes canonical snapshot; controller interpolates while playing only, re-anchor on seek, route, interruption, stall and app foreground |
| QueueSnapshot / delta | queueRevision, occurrence IDs, current index, origins, pins, shuffle mode, stale-precondition response | only core reorders; late paginated radio results never replace newer user's queue; store IDs not entire views |
| Track/media update | generation, track epoch, title/artist, artwork reference, artwork revision, optional palette/capability | revision pairing also used by native notification/Now Playing; a late art request cannot recolor the next track |
| Library/catalog/search page | scope (device/account), query token, page cursor, results, load state, retryability | read-through cache with cancel/query identity; never copy everything over bridge every frame; honest partial/empty/error |
| Lyrics | track epoch, timed line/word IDs, time ranges, permitted local reference | timing clock from core; select UI range in Flutter; no unauthorized text fetch or sharing beyond rights |
| Effects/output | per-song/route settings, supported/unsupported reason | DSP and decoder stay native/Rust, never stream PCM through Dart; UI can display requested vs actual route |
| Video surface + callbacks | native surface handle, capability/rights, encrypted opaque source ref if needed, presentation and clock epoch | use native visual surface/texture, not RGBA frames across Dart. One audio owner in disc/inline/fullscreen/PiP. If second decoder is used for video frames, suppress its audio, synchronize to core, release on exit |
| Platform intents | transport command, mic permission result, picker grant, lifecycle/route event; generation | native route reaches owner when Flutter view detached. Permission denied routes to Settings; cancellation doesn't reuse stale grant |
| Error/state | typed domain, recoverable, action, human-safe detail | no raw service tokens/URLs/paths or protected contents in logs. File/download operations distinguish duplicate, cancel, partial and failed |

**Rate / backpressure:** subscribe once per consumer; snapshot-on-attach + bounded delta stream. Coalesce transient level/progress events (~4–10 Hz) and interpolate locally; never drop durable transport/error/playlist consequences. Enqueue coherently before emitting a revision. On overflow send resync-required + current revision, not a corrupt partial queue. Epoch checks on all late asynchronous work; native media action does not depend on rendering frames.

**Lifecycle:** create → restore from validated snapshot → subscribe → publish → handle command → on true quit mark generation Closing, reject new loads, cancel pending work, take/finalize one atomic final state, stop service/session and playback, release mic/surface, close channels, join all workers, then invalidate generation. Repeated close must succeed without double-release. Home, lock and temporary interruption are not true quit. Android Recents swipe while playing/paused/initializing must stop audio and retire the card; reopen can restore the queue but cannot unexpectedly play. iOS background/interruption and AVAudioSession reactivation verified separately; not equivalent to forcible OS termination. Replace process-global OnceLock host assumptions, not blind reuse of hard process exit in a Flutter host.

**Persistence & signing:** keep one writer with fenced versioned, lossless decode, unknown keys and preservation of untouched store categories. Legacy eframe FileStorage persists app.ron via asynchronous flush; process-kill midwrite needs backup/atomic verification. Preserve current session/queue/provenance/options and device library files separately (downloads.json, Downloads/Imported, cached audio, local/search/listen/recognition history, lyrics/theme and icon preferences). Auth and pairing remain behind official/keychain/keystore interfaces; no cleartext backup or cross-account merge. Test with consented synthetic copies, invalid/truncated snapshots, idempotent upgrade, exact recovery/downgrade path before public release. Android package, old cert and ABIs / iOS bundle ID and entitlements must match production when upgrading, but ordinary QA stays in an isolated ID and never touches the user's stable data.

**Objective tests:** deterministic hosted owner, zero GUI imports, local decoder sample count + monotonic clock, duplicate commands/revision gaps, stale art/prefetch and cancel, EOF once, simultaneous queue add/seek, recents and lock control while no view, repeated shutdown/open no extra workers, migration failure never mutates original. Fake audio tests are not device audio. CI native gate: ARMv7/ARM64 Android variants; iOS device + simulator ABI; native test fixture. No protected streams/extraction backend in bridge tests. Fullscreen/PiP/native route tests remain unverified.

## Engineering cadence

Use Astra 6.2 Extra High for every code/review worker as directed. UI additionally requires reading and applying frontend-design + impeccable with visual proof. Commit each independently validated scope, local numbered sequence e.g. `docs(migration): [01] …`; no empty milestones, fake passes or re-numbered published history. Record commit, actual command/test, OS/build ID and limitations; separate “source located”, “implemented”, “automatically tested”, “physically verified”. Keep production unchanged during migration; no stable tag move or release publication without final approval.

### Stable Req (78; lexical superset, includes cfg-specific variants)

For accountability and adapter design, **not** public endpoints or permissions. Do not rename a legacy private-provider path as an approved service. Map wants to permitted adapters or unavailable state.

`Home` (L44), `HomeMore` (L46), `MoreQuickPicks` (L47), `ListenAgain` (L48), `ListenAgainMore` (L49), `Explore` (L50), `ExploreCharts` (L51), `Mood` (L53).

`Search` (L54), `SearchSignedOut` (L56), `SearchIn` (L58), `SearchMore` (L63), `Suggest` (L70), `Link` (L75), `ForgetSearch` (L80), `Album` (L82).

`Artist` (L86), `ArtistReleases` (L87), `Playlist` (L95), `Library` (L100), `History` (L101), `Uploads` (L103), `Account` (L105), `Channels` (L107).

`SwitchChannel` (L110), `ServerQueue` (L115), `SongRating` (L116), `Upload` (L121), `Download` (L124), `DownloadMany` (L132), `ExportPlaylist` (L139), `Delete` (L145).

`KeptListed` (L151), `Lyrics` (L157), `ManualLyricsSearch` (L162), `SaveCustomLyrics` (L172), `ClearCustomLyrics` (L178), `Segments` (L183), `ArtistPicture` (L187), `LyricsExtras` (L193).

`Art` (L203), `Radio` (L213), `Comments` (L221), `Related` (L225), `CommentsPage` (L232), `CommentAction` (L238), `PlayCollection` (L244), `Play` (L252).

`VideoStream` (L262), `MusicVideo` (L267), `Canvas` (L269), `SongAlbum` (L271), `Prefetch` (L273), `StageNext` (L278), `GaplessStarted` (L287), `Like` (L291).

`UnlikeBoth` (L296), `LikeMany` (L301), `Dislike` (L306), `RemoveRating` (L310), `CreatePlaylist` (L314), `EditPlaylist` (L319), `SortPlaylist` (L327), `AddToPlaylist` (L332).

`PlaylistsWith` (L339), `RemoveFromPlaylist` (L342), `MoveInPlaylist` (L347), `DeletePlaylist` (L353), `DeleteUpload` (L355), `Credits` (L360), `Collaboration` (L362), `SetCollaboration` (L363).

`SaveToLibrary` (L368), `SpeedDial` (L373), `Subscribe` (L377), `SetCookie` (L381), `Logout` (L382), `Reachable` (L384).


### Stable Resp (79; lexical superset, includes cfg-specific variants)

For accountability and adapter design, **not** public endpoints or permissions. Do not rename a legacy private-provider path as an approved service. Map wants to permitted adapters or unavailable state.

`MobileHomeLoad` (L858), `Home` (L859), `HomeMore` (L860), `QuickPicksMore` (L861), `ListenAgain` (L865), `ListenAgainMore` (L866), `Explore` (L867), `ExploreCharts` (L868).

`Mood` (L869), `Search` (L870), `SearchIn` (L872), `SearchMore` (L874), `VideoStream` (L883), `Canvas` (L889), `SongAlbum` (L894), `Suggest` (L898).

`Collection` (L905), `CollectionMore` (L911), `Artist` (L919), `ArtistReleases` (L920), `Library` (L926), `History` (L927), `Uploads` (L928), `UploadDeleted` (L930).

`Account` (L931), `Channels` (L935), `SwitchedChannel` (L937), `ServerQueue` (L942), `Uploaded` (L944), `Downloaded` (L948), `PlaylistExported` (L953), `Deleted` (L958).

`KeptDeleted` (L964), `Downloads` (L967), `ConfirmDownload` (L970), `KeptDownloadChecked` (L978), `Lyrics` (L981), `ManualLyricsSearch` (L988), `CustomLyricsSaved` (L994), `UnisonCredit` (L1001).

`Segments` (L1005), `ArtistPicture` (L1010), `LyricsExtras` (L1015), `Art` (L1024), `Radio` (L1031), `RadioFailed` (L1039), `CommentsPage` (L1044), `Related` (L1049).

`Link` (L1055), `PlayQueue` (L1061), `Liked` (L1067), `Disliked` (L1072), `RatingRemoved` (L1077), `SongRating` (L1082), `RatingRead` (L1089), `LikeProgress` (L1094).

`LikedMany` (L1101), `Subscribed` (L1108), `PlaylistCreated` (L1114), `PlaylistChanged` (L1119), `RemoveFailed` (L1125), `DeleteFailed` (L1131), `AddedToPlaylist` (L1135), `AlreadyInPlaylist` (L1142).

`PlaylistsWith` (L1148), `PlaylistMoved` (L1153), `Credits` (L1160), `Collaboration` (L1164), `PlayError` (L1166), `PlayingAs` (L1173), `StagedSong` (L1179), `MusicVideo` (L1185).

`LoggedIn` (L1189), `SearchForgotten` (L1191), `SpeedDialChanged` (L1193), `Error` (L1196), `Offline` (L1199), `LoadFailed` (L1202), `Reachable` (L1207).
