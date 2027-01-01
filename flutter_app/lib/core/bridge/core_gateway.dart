import '../../features/player/domain/entities/playback_state.dart';

export '../../features/player/domain/entities/playback_state.dart';

/// Backward-compatible compact view used by Phase 4 smoke tests.
class CoreTrack {
  const CoreTrack({
    required this.id,
    required this.title,
    this.durationSeconds,
  });

  final String id;
  final String title;
  final int? durationSeconds;

  TrackEntity toEntity() => TrackEntity(
        id: id,
        title: title,
        durationSeconds: durationSeconds,
      );
}

class CoreSnapshot {
  const CoreSnapshot({
    required this.status,
    required this.positionMs,
    required this.durationMs,
    required this.queueLength,
    this.currentTitle,
  });

  const CoreSnapshot.initial()
      : status = PlaybackStatus.idle,
        positionMs = 0,
        durationMs = 0,
        queueLength = 0,
        currentTitle = null;

  final PlaybackStatus status;
  final int positionMs;
  final int durationMs;
  final int queueLength;
  final String? currentTitle;

  CoreSnapshot copyWith({
    PlaybackStatus? status,
    int? positionMs,
    int? durationMs,
    int? queueLength,
    String? currentTitle,
  }) {
    return CoreSnapshot(
      status: status ?? this.status,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      queueLength: queueLength ?? this.queueLength,
      currentTitle: currentTitle ?? this.currentTitle,
    );
  }
}

/// Secret-free account session view returned by the Rust core.
class AccountStatusEntity {
  const AccountStatusEntity({
    required this.signedIn,
    this.displayName,
    this.handle,
    this.accountId,
  });

  const AccountStatusEntity.signedOut()
      : signedIn = false,
        displayName = null,
        handle = null,
        accountId = null;

  final bool signedIn;
  final String? displayName;
  final String? handle;
  final String? accountId;
}

/// One playlist (or Liked Songs) in the signed-in Spotify library.
class SpotifyLibraryEntity {
  const SpotifyLibraryEntity({
    required this.kind,
    required this.id,
    required this.name,
    this.owner = '',
    this.count,
    this.art,
  });

  /// `"playlist"` or `"liked"`.
  final String kind;
  final String id;
  final String name;
  final String owner;
  final int? count;
  final String? art;
}

/// The Spotify sign-in state and library, for the transfer page.
class SpotifyAccountEntity {
  const SpotifyAccountEntity({
    required this.signedIn,
    this.loading = false,
    this.failed,
    this.name,
    this.library = const [],
  });

  const SpotifyAccountEntity.signedOut()
      : signedIn = false,
        loading = false,
        failed = null,
        name = null,
        library = const [];

  final bool signedIn;
  final bool loading;
  final String? failed;
  final String? name;
  final List<SpotifyLibraryEntity> library;
}

/// One song the user has to pick for during the review.
class TransferDoubtEntity {
  const TransferDoubtEntity({
    required this.index,
    this.title = '',
    this.artists = const [],
    this.art,
    this.candidates = const [],
    this.videos = const [],
    this.decision,
    this.pick,
    this.loading = false,
  });

  final int index;
  final String title;
  final List<String> artists;
  final String? art;
  final List<TrackEntity> candidates;
  final List<bool> videos;

  /// `"keep"`, `"pick"`, or `"skip"`, once decided.
  final String? decision;
  final int? pick;
  final bool loading;
}

/// What a finished transfer did.
class TransferSummaryEntity {
  const TransferSummaryEntity({
    required this.added,
    this.duplicates = 0,
    this.already = 0,
    this.playlists = const [],
    this.elapsedSecs = 0,
  });

  final int added;
  final int duplicates;
  final int already;
  final List<String> playlists;
  final int elapsedSecs;
}

/// The running or finished transfer, for the UI to read each frame.
class TransferJobEntity {
  const TransferJobEntity({
    required this.phase,
    this.failed,
    this.name = '',
    this.sourceKind = 'playlist',
    this.sourceId = '',
    this.destKind = 'playlist',
    this.destName,
    this.readDone = 0,
    this.readTotal = 0,
    this.readSecs,
    this.etaSecs,
    this.found = 0,
    this.unsure = 0,
    this.missing = 0,
    this.skipped = 0,
    this.doubts = const [],
    this.savingDone = 0,
    this.savingTotal = 0,
    this.redoDone,
    this.redoTotal,
    this.summary,
    this.paused = false,
    this.art,
  });

  /// `reading`, `searching`, `checking`, `review`, `saving`, `done`, or `failed`.
  final String phase;
  final String? failed;
  final String name;
  final String sourceKind;
  final String sourceId;
  final String destKind;
  final String? destName;
  final int readDone;
  final int readTotal;
  final double? readSecs;
  final int? etaSecs;
  final int found;
  final int unsure;
  final int missing;
  final int skipped;
  final List<TransferDoubtEntity> doubts;
  final int savingDone;
  final int savingTotal;
  final int? redoDone;
  final int? redoTotal;
  final TransferSummaryEntity? summary;
  final bool paused;
  final String? art;

  bool get running =>
      phase == 'reading' ||
      phase == 'searching' ||
      phase == 'checking' ||
      phase == 'review' ||
      phase == 'saving';
}

/// A pasted playlist link and what it turned out to be.
class TransferLookupEntity {
  const TransferLookupEntity({
    required this.link,
    this.entry,
    this.error,
  });

  final String link;
  final SpotifyLibraryEntity? entry;
  final String? error;
}

/// A transfer that stopped part way and can be picked up again.
class TransferResumableEntity {
  const TransferResumableEntity({
    required this.sourceKind,
    required this.sourceId,
    this.name = '',
    this.destKind = 'playlist',
    this.destName,
    this.searched = 0,
    this.total = 0,
  });

  final String sourceKind;
  final String sourceId;
  final String name;
  final String destKind;
  final String? destName;
  final int searched;
  final int total;
}

/// Pure-Dart low-level port to the Rust core bridge.
/// Repositories depend on this interface; widgets NEVER call it directly.
abstract interface class CoreGateway {
  Future<SessionBootstrapEntity> initializeSession({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  });

  /// Convenience wrapper kept for Phase 4 smoke test compatibility.
  Future<void> initialize({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  });

  Future<CommandAckEntity> restoreSession({int cmdId = 0});

  Future<PlaybackEntity> getPlaybackSnapshot();

  Future<QueueEntity> getQueueSnapshot();

  Future<CommandAckEntity> playTracks(
    List<TrackEntity> tracks, {
    int startIndex = 0,
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
    int? expectedRevision,
  });

  Future<CommandAckEntity> play({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  });

  Future<CommandAckEntity> pause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  });

  Future<CommandAckEntity> togglePlayPause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  });

  Future<CommandAckEntity> seek(
    int positionMs, {
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  });

  Future<CommandAckEntity> nextTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  });

  Future<CommandAckEntity> previousTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  });

  Future<CommandAckEntity> moveTrack({
    required int from,
    required int gap,
    int cmdId = 0,
    int? expectedRevision,
  });

  Future<CommandAckEntity> removeTrack({
    required int index,
    int cmdId = 0,
    int? expectedRevision,
  });

  Future<CommandAckEntity> setRepeat(PlaybackRepeatMode mode, {int cmdId = 0});

  Future<CommandAckEntity> setMobileShuffle(
    MobileShuffleMode mode, {
    required int seed,
    int cmdId = 0,
  });

  Future<CommandAckEntity> sendLifecycle(
    AppLifecycleSignal signal, {
    int cmdId = 0,
  });

  Future<CommandAckEntity> saveSession({int cmdId = 0});

  Future<int> observedPcmFrames();

  /// Bounded stream of canonical domain events pushed by the single Rust owner.
  Stream<CoreDomainEvent> watchEvents({int capacity = 64});

  /// Signs in with a harvested/pasted Google `Cookie` header (Aeri-style).
  /// Default: no-op signed-out view, so legacy test fakes stay compiling.
  Future<AccountStatusEntity> signInWithCookie(String cookie) async =>
      const AccountStatusEntity.signedOut();

  /// Clears the persisted cookie session (idempotent).
  Future<AccountStatusEntity> signOutAccount() async =>
      const AccountStatusEntity.signedOut();

  /// Returns the persisted account session, or the signed-out view.
  Future<AccountStatusEntity> accountStatus() async =>
      const AccountStatusEntity.signedOut();

  // --- Spotify → YouTube Music transfer ---

  /// The Spotify sign-in state and library; reads the library on first call.
  Future<SpotifyAccountEntity> spotifyAccount() async =>
      const SpotifyAccountEntity.signedOut();

  /// Save (or clear, with `null`) the Spotify `sp_dc` cookie and reload the account.
  Future<SpotifyAccountEntity> spotifySetCookie(String? cookie) async =>
      const SpotifyAccountEntity.signedOut();

  /// Look up a pasted playlist link; `null` while still loading.
  Future<TransferLookupEntity?> spotifyLookup(String link) async => null;

  /// Start a transfer. `sourceKind`/`destKind` are `"playlist"` or `"liked"`.
  /// Default: no-op, so legacy test fakes stay compiling.
  Future<void> transferStart({
    required String sourceKind,
    required String sourceId,
    required String destKind,
    String? destName,
    bool resume = false,
  }) async {}

  /// The running or finished transfer, or `null` when there is none.
  Future<TransferJobEntity?> transferJob() async => null;

  /// A stopped transfer from an earlier run that can be resumed.
  Future<TransferResumableEntity?> transferResumable() async => null;

  /// Record a review decision: `"keep"`, `"pick"` (with `pick`), or `"skip"`.
  /// Default: no-op, so legacy test fakes stay compiling.
  Future<void> transferDecide({
    required int index,
    required String decision,
    int? pick,
  }) async {}

  /// Stop the transfer and forget its progress.
  /// Default: no-op, so legacy test fakes stay compiling.
  Future<void> transferCancel() async {}

  /// Pause or resume the transfer.
  /// Default: no-op, so legacy test fakes stay compiling.
  Future<void> transferSetPaused(bool paused) async {}

  /// Keep the current picks for every song not reviewed yet.
  /// Default: no-op, so legacy test fakes stay compiling.
  Future<void> transferFinishReview() async {}

  /// Close a finished or failed transfer, back to the start screen.
  /// Default: no-op, so legacy test fakes stay compiling.
  Future<void> transferDismiss() async {}

  /// Throw away a stopped transfer's saved progress.
  /// Default: no-op, so legacy test fakes stay compiling.
  Future<void> transferDiscard({
    required String sourceKind,
    required String sourceId,
  }) async {}

  /// Compact stream view kept for Phase 4 smoke test compatibility.
  Stream<CoreSnapshot> watch();

  Future<bool> shutdown();
}
