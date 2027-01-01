import 'dart:async';

import 'package:vyn_flutter/core/bridge/core_gateway.dart';

class FakeCoreGateway implements CoreGateway {
  final StreamController<CoreDomainEvent> _controller =
      StreamController<CoreDomainEvent>.broadcast();
  int _rev = 1;

  void emitPlayingTrack(TrackEntity track) {
    _rev++;
    _controller.add(
      PlaybackEvent(
        PlaybackEntity(
          revision: _rev,
          lifecycle: OwnerLifecycle.active,
          generation: _rev,
          trackEpoch: _rev,
          status: PlaybackStatus.playing,
          currentIndex: 0,
          currentTrack: track,
          variant: MediaVariant.music,
          positionMs: 5000,
          durationMs: 214000,
          observedMonotonicMs: 1000,
          rate: 1.0,
          volume: 1.0,
          repeat: PlaybackRepeatMode.off,
          shuffled: false,
          abLoop: null,
          artworkRevision: _rev,
          artworkRef: null,
          uiAttached: true,
          lastError: null,
        ),
      ),
    );
  }

  void emitProgress(int positionMs) {
    _controller.add(
      ProgressEvent(
        revision: _rev,
        generation: _rev,
        positionMs: positionMs,
        durationMs: 214000,
        observedMonotonicMs: 1000 + positionMs,
      ),
    );
  }

  CommandAckEntity _ok() =>
      CommandAckEntity(status: CommandAckStatus.accepted, revision: _rev);

  @override
  Stream<CoreDomainEvent> watchEvents({int capacity = 64}) =>
      _controller.stream;

  @override
  Stream<CoreSnapshot> watch() => const Stream<CoreSnapshot>.empty();

  @override
  Future<SessionBootstrapEntity> initializeSession({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  }) async => const SessionBootstrapEntity(
    apiVersion: 1,
    sessionGeneration: 1,
    alreadyInitialized: false,
    playback: PlaybackEntity.initial(),
    queue: QueueEntity.empty(),
  );

  @override
  Future<void> initialize({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  }) async {}

  @override
  Future<CommandAckEntity> restoreSession({int cmdId = 0}) async => _ok();

  @override
  Future<PlaybackEntity> getPlaybackSnapshot() async =>
      const PlaybackEntity.initial();

  @override
  Future<QueueEntity> getQueueSnapshot() async => const QueueEntity.empty();

  @override
  Future<CommandAckEntity> playTracks(
    List<TrackEntity> tracks, {
    int startIndex = 0,
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
    int? expectedRevision,
  }) async => _ok();

  @override
  Future<CommandAckEntity> play({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async => _ok();

  @override
  Future<CommandAckEntity> pause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async => _ok();

  @override
  Future<CommandAckEntity> togglePlayPause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async => _ok();

  @override
  Future<CommandAckEntity> seek(
    int positionMs, {
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async => _ok();

  @override
  Future<CommandAckEntity> nextTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async => _ok();

  @override
  Future<CommandAckEntity> previousTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async => _ok();

  @override
  Future<CommandAckEntity> moveTrack({
    required int from,
    required int gap,
    int cmdId = 0,
    int? expectedRevision,
  }) async => _ok();

  @override
  Future<CommandAckEntity> removeTrack({
    required int index,
    int cmdId = 0,
    int? expectedRevision,
  }) async => _ok();

  @override
  Future<CommandAckEntity> setRepeat(
    PlaybackRepeatMode mode, {
    int cmdId = 0,
  }) async => _ok();

  @override
  Future<CommandAckEntity> setMobileShuffle(
    MobileShuffleMode mode, {
    required int seed,
    int cmdId = 0,
  }) async => _ok();

  @override
  Future<CommandAckEntity> sendLifecycle(
    AppLifecycleSignal signal, {
    int cmdId = 0,
  }) async => _ok();

  @override
  Future<CommandAckEntity> saveSession({int cmdId = 0}) async => _ok();

  @override
  Future<int> observedPcmFrames() async => 0;

  @override
  Future<bool> shutdown() async => true;

  Future<void> dispose() => _controller.close();

  // --- Settable Spotify & Transfer test fixtures ---
  SpotifyAccountEntity spotifyAccountState =
      const SpotifyAccountEntity.signedOut();
  List<SpotifyLibraryEntity> spotifyLibraryFixtures = const [
    SpotifyLibraryEntity(
      kind: 'liked',
      id: 'liked',
      name: 'Liked Songs',
      count: 42,
    ),
    SpotifyLibraryEntity(
      kind: 'playlist',
      id: 'pl_sp_1',
      name: 'Late Night Vinyl',
      count: 18,
    ),
  ];
  final List<String?> recordedSpotifyCookies = <String?>[];
  TransferLookupEntity? scriptedLookup;
  TransferJobEntity? scriptedTransferJob;
  TransferResumableEntity? scriptedResumable;
  bool lastTransferWasResume = false;
  String? lastTransferDestName;
  final Map<int, String> recordedReviewDecisions = <int, String>{};

  @override
  Future<SpotifyAccountEntity> spotifyAccount() async => spotifyAccountState;

  @override
  Future<SpotifyAccountEntity> spotifySetCookie(String? cookie) async {
    recordedSpotifyCookies.add(cookie);
    if (cookie == null || cookie.trim().isEmpty) {
      spotifyAccountState = const SpotifyAccountEntity.signedOut();
    } else {
      spotifyAccountState = SpotifyAccountEntity(
        signedIn: true,
        name: 'Kien Spotify',
        library: spotifyLibraryFixtures,
      );
    }
    return spotifyAccountState;
  }

  @override
  Future<TransferLookupEntity?> spotifyLookup(String link) async =>
      scriptedLookup ??
      TransferLookupEntity(
        link: link,
        entry: const SpotifyLibraryEntity(
          kind: 'playlist',
          id: 'pl_public_1',
          name: 'Public Chill Mix',
          count: 12,
        ),
      );

  @override
  Future<void> transferStart({
    required String sourceKind,
    required String sourceId,
    required String destKind,
    String? destName,
    bool resume = false,
  }) async {
    lastTransferWasResume = resume;
    lastTransferDestName = destName;
    if (resume) {
      scriptedResumable = null;
      scriptedTransferJob = TransferJobEntity(
        phase: 'done',
        name: destName ?? 'Resumed Mix',
        sourceKind: sourceKind,
        sourceId: sourceId,
        destKind: destKind,
        destName: destName,
        summary: const TransferSummaryEntity(
          added: 12,
          playlists: ['ytm_pl_resumed'],
          elapsedSecs: 4,
        ),
      );
      return;
    }
    scriptedTransferJob ??= TransferJobEntity(
      phase: 'review',
      name: destName ?? 'Late Night Vinyl',
      sourceKind: sourceKind,
      sourceId: sourceId,
      destKind: destKind,
      destName: destName,
      found: 11,
      unsure: 1,
      doubts: const [
        TransferDoubtEntity(
          index: 0,
          title: 'Midnight Groove (Remastered)',
          artists: ['Vyn Studio Ensemble'],
          candidates: [
            TrackEntity(id: 'yt_1', title: 'Midnight Groove'),
          ],
        ),
      ],
    );
  }

  @override
  Future<TransferJobEntity?> transferJob() async => scriptedTransferJob;

  @override
  Future<TransferResumableEntity?> transferResumable() async =>
      scriptedResumable;

  @override
  Future<void> transferDecide({
    required int index,
    required String decision,
    int? pick,
  }) async {
    recordedReviewDecisions[index] = decision;
    final job = scriptedTransferJob;
    if (job != null) {
      scriptedTransferJob = TransferJobEntity(
        phase: job.phase,
        name: job.name,
        sourceKind: job.sourceKind,
        sourceId: job.sourceId,
        destKind: job.destKind,
        destName: job.destName,
        found: job.found,
        unsure: job.unsure,
        doubts: [
          for (final d in job.doubts)
            if (d.index == index)
              TransferDoubtEntity(
                index: d.index,
                title: d.title,
                artists: d.artists,
                candidates: d.candidates,
                decision: decision,
                pick: pick,
              )
            else
              d,
        ],
      );
    }
  }

  @override
  Future<void> transferCancel() async {
    scriptedTransferJob = null;
  }

  @override
  Future<void> transferSetPaused(bool paused) async {
    final job = scriptedTransferJob;
    if (job != null) {
      scriptedTransferJob = TransferJobEntity(
        phase: job.phase,
        name: job.name,
        paused: paused,
      );
    }
  }

  @override
  Future<void> transferFinishReview() async {
    final job = scriptedTransferJob;
    scriptedTransferJob = TransferJobEntity(
      phase: 'done',
      name: job?.name ?? 'Transferred Playlist',
      summary: const TransferSummaryEntity(
        added: 12,
        playlists: ['ytm_pl_created_1'],
        elapsedSecs: 6,
      ),
    );
  }

  @override
  Future<void> transferDismiss() async {
    scriptedTransferJob = null;
  }

  @override
  Future<void> transferDiscard({
    required String sourceKind,
    required String sourceId,
  }) async {
    scriptedResumable = null;
  }

  @override
  Future<AccountStatusEntity> signInWithCookie(String cookie) async =>
      const AccountStatusEntity.signedOut();

  @override
  Future<AccountStatusEntity> signOutAccount() async =>
      const AccountStatusEntity.signedOut();

  @override
  Future<AccountStatusEntity> accountStatus() async =>
      const AccountStatusEntity.signedOut();
}

