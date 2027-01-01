import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/lifecycle/app_lifecycle_observer.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/core/errors/app_failure.dart';
import 'package:vyn_flutter/features/player/data/repositories/bridge_player_repository.dart';
import 'package:vyn_flutter/features/player/domain/usecases/player_usecases.dart';

class _RecordingGateway implements CoreGateway {
  final StreamController<CoreDomainEvent> events =
      StreamController<CoreDomainEvent>.broadcast();

  final List<int> seenCmdIds = [];
  final List<AppLifecycleSignal> lifecycleSignals = [];
  int shutdownCalls = 0;

  PlaybackEntity snapshotPlayback = const PlaybackEntity.initial();
  QueueEntity snapshotQueue = const QueueEntity.empty();
  Object? nextSnapshotError;

  CommandAckEntity _recordAck(int cmdId) {
    seenCmdIds.add(cmdId);
    return const CommandAckEntity(
      status: CommandAckStatus.accepted,
      revision: 10,
      generation: 2,
    );
  }

  @override
  Future<SessionBootstrapEntity> initializeSession({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  }) async =>
      SessionBootstrapEntity(
        apiVersion: 1,
        sessionGeneration: 1,
        alreadyInitialized: false,
        playback: snapshotPlayback,
        queue: snapshotQueue,
      );

  @override
  Future<void> initialize({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  }) async {}

  @override
  Future<CommandAckEntity> restoreSession({int cmdId = 0}) async =>
      _recordAck(cmdId);

  @override
  Future<PlaybackEntity> getPlaybackSnapshot() async {
    final err = nextSnapshotError;
    if (err != null) {
      nextSnapshotError = null;
      throw err;
    }
    return snapshotPlayback;
  }

  @override
  Future<QueueEntity> getQueueSnapshot() async => snapshotQueue;

  @override
  Future<CommandAckEntity> playTracks(
    List<TrackEntity> tracks, {
    int startIndex = 0,
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
    int? expectedRevision,
  }) async =>
      _recordAck(cmdId);

  @override
  Future<CommandAckEntity> play({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      _recordAck(cmdId);

  @override
  Future<CommandAckEntity> pause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      _recordAck(cmdId);

  @override
  Future<CommandAckEntity> togglePlayPause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      _recordAck(cmdId);

  @override
  Future<CommandAckEntity> seek(
    int positionMs, {
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      _recordAck(cmdId);

  @override
  Future<CommandAckEntity> nextTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      _recordAck(cmdId);

  @override
  Future<CommandAckEntity> previousTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      _recordAck(cmdId);

  @override
  Future<CommandAckEntity> moveTrack({
    required int from,
    required int gap,
    int cmdId = 0,
    int? expectedRevision,
  }) async =>
      _recordAck(cmdId);

  @override
  Future<CommandAckEntity> removeTrack({
    required int index,
    int cmdId = 0,
    int? expectedRevision,
  }) async =>
      _recordAck(cmdId);

  @override
  Future<CommandAckEntity> setRepeat(PlaybackRepeatMode mode, {int cmdId = 0}) async =>
      _recordAck(cmdId);

  @override
  Future<CommandAckEntity> setMobileShuffle(
    MobileShuffleMode mode, {
    required int seed,
    int cmdId = 0,
  }) async =>
      _recordAck(cmdId);

  @override
  Future<CommandAckEntity> sendLifecycle(
    AppLifecycleSignal signal, {
    int cmdId = 0,
  }) async {
    lifecycleSignals.add(signal);
    return _recordAck(cmdId);
  }

  @override
  Future<CommandAckEntity> saveSession({int cmdId = 0}) async =>
      _recordAck(cmdId);

  @override
  Future<int> observedPcmFrames() async => 0;

  @override
  Stream<CoreDomainEvent> watchEvents({int capacity = 64}) => events.stream;

  @override
  Stream<CoreSnapshot> watch() => const Stream<CoreSnapshot>.empty();

  @override
  Future<bool> shutdown() async {
    shutdownCalls++;
    return true;
  }

  Future<void> close() => events.close();

  @override
  Future<SpotifyAccountEntity> spotifyAccount() async =>
      const SpotifyAccountEntity.signedOut();

  @override
  Future<SpotifyAccountEntity> spotifySetCookie(String? cookie) async =>
      const SpotifyAccountEntity.signedOut();

  @override
  Future<TransferLookupEntity?> spotifyLookup(String link) async => null;

  @override
  Future<void> transferStart({
    required String sourceKind,
    required String sourceId,
    required String destKind,
    String? destName,
    bool resume = false,
  }) async {}

  @override
  Future<TransferJobEntity?> transferJob() async => null;

  @override
  Future<TransferResumableEntity?> transferResumable() async => null;

  @override
  Future<void> transferDecide({
    required int index,
    required String decision,
    int? pick,
  }) async {}

  @override
  Future<void> transferCancel() async {}

  @override
  Future<void> transferSetPaused(bool paused) async {}

  @override
  Future<void> transferFinishReview() async {}

  @override
  Future<void> transferDismiss() async {}

  @override
  Future<void> transferDiscard({
    required String sourceKind,
    required String sourceId,
  }) async {}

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

PlaybackEntity _playingSnap({
  required int revision,
  required int generation,
  required String title,
  int positionMs = 0,
  int durationMs = 180000,
}) =>
    PlaybackEntity(
      revision: revision,
      lifecycle: OwnerLifecycle.active,
      generation: generation,
      trackEpoch: generation,
      status: PlaybackStatus.playing,
      currentIndex: 0,
      currentTrack: TrackEntity(id: 'aaa12345678', title: title),
      variant: MediaVariant.music,
      positionMs: positionMs,
      durationMs: durationMs,
      observedMonotonicMs: 1000,
      rate: 1.5,
      volume: 1.0,
      repeat: PlaybackRepeatMode.off,
      shuffled: false,
      abLoop: null,
      artworkRevision: 1,
      artworkRef: null,
      uiAttached: true,
      lastError: null,
    );

void main() {
  group('Domain & UseCases (pure Dart)', () {
    test('position interpolation advances only while playing and clamps to duration',
        () {
      const playing = PlaybackPositionEntity(
        generation: 1,
        positionMs: 10000,
        durationMs: 12000,
        observedMonotonicMs: 500,
        rate: 1.5,
        isPlaying: true,
      );
      expect(playing.interpolatedPositionMs(1500), 11500);
      expect(playing.interpolatedPositionMs(5000), 12000);
      expect(playing.interpolatedPositionMs(400), 10000);

      const paused = PlaybackPositionEntity(
        generation: 1,
        positionMs: 10000,
        durationMs: 12000,
        observedMonotonicMs: 500,
        rate: 1.5,
        isPlaying: false,
      );
      expect(paused.interpolatedPositionMs(5000), 10000);
    });

    test('use cases reject invalid empty tracks or negative seek/indices asynchronously',
        () async {
      final gw = _RecordingGateway();
      final repo = BridgePlayerRepository(gw);
      await expectLater(
        PlayTracksUseCase(repo)(const []),
        throwsA(isA<InvalidInputFailure>()),
      );
      await expectLater(
        SeekTrackUseCase(repo)(-1),
        throwsA(isA<InvalidInputFailure>()),
      );
      await expectLater(
        ReorderQueueUseCase(repo)(from: -1, gap: 0),
        throwsA(isA<InvalidInputFailure>()),
      );
    });
  });

  group('BridgePlayerRepository & Riverpod Slices', () {
    test('allocates monotonic cmdIds and auto-resyncs snapshots on ResyncRequired',
        () async {
      final gw = _RecordingGateway();
      gw.snapshotPlayback = _playingSnap(
        revision: 9,
        generation: 3,
        title: 'Recovered Track',
        positionMs: 4200,
      );
      gw.snapshotQueue = const QueueEntity(
        revision: 9,
        currentIndex: 0,
        repeat: PlaybackRepeatMode.all,
        shuffled: true,
        items: [QueueItemEntity(index: 0, trackId: 'aaa12345678', title: 'Recovered Track')],
      );

      final repo = BridgePlayerRepository(gw);
      await repo.play();
      await repo.pause();
      await repo.seek(1234);
      expect(gw.seenCmdIds, [1, 2, 3]);

      final container = ProviderContainer(
        overrides: [coreGatewayProvider.overrideWithValue(gw)],
      );
      addTearDown(() async {
        container.dispose();
        await gw.close();
      });

      // Attach the single core event stream binding.
      container.read(coreEventStreamBindingProvider);

      // Push ResyncRequired -> repository fetches canonical playback & queue snapshots.
      gw.events.add(const ResyncRequiredEvent(revision: 9));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(container.read(coreSessionProvider).resyncCount, 1);
      expect(container.read(currentTrackProvider)?.title, 'Recovered Track');
      expect(container.read(queueProvider).items.length, 1);
      expect(container.read(playbackPositionProvider).positionMs, 4200);

      // Progress ticks from stale generation 2 are dropped; generation 3 updates ONLY position.
      var playbackRebuildCount = 0;
      container.listen(playbackProvider, (prev, next) {
        playbackRebuildCount++;
      });

      gw.events.add(
        const ProgressEvent(
          revision: 9,
          generation: 2,
          positionMs: 99999,
          durationMs: 180000,
          observedMonotonicMs: 2000,
        ),
      );
      gw.events.add(
        const ProgressEvent(
          revision: 9,
          generation: 3,
          positionMs: 5500,
          durationMs: 180000,
          observedMonotonicMs: 2100,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(container.read(playbackPositionProvider).positionMs, 5500);
      expect(
        playbackRebuildCount,
        0,
        reason: 'Progress ticks must never rebuild playbackProvider listeners',
      );

      // Out-of-order stale PlaybackSnapshot revision 5 is ignored.
      gw.events.add(
        PlaybackEvent(_playingSnap(revision: 5, generation: 1, title: 'Stale')),
      );
      // Out-of-order stale QueueSnapshot revision 4 is ignored.
      gw.events.add(
        const QueueEvent(
          QueueEntity(
            revision: 4,
            currentIndex: null,
            repeat: PlaybackRepeatMode.off,
            shuffled: false,
            items: [],
          ),
        ),
      );
      // Out-of-order stale ProgressEvent (same generation 3, older revision 8) is ignored.
      gw.events.add(
        const ProgressEvent(
          revision: 8,
          generation: 3,
          positionMs: 111,
          durationMs: 180000,
          observedMonotonicMs: 2200,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(currentTrackProvider)?.title, 'Recovered Track');
      expect(container.read(queueProvider).items.length, 1);
      expect(container.read(playbackPositionProvider).positionMs, 5500);
    });

    test('handles ResyncRequired fetch failures and recovers connected state on healthy events',
        () async {
      final gw = _RecordingGateway();
      final container = ProviderContainer(
        overrides: [coreGatewayProvider.overrideWithValue(gw)],
      );
      addTearDown(() async {
        container.dispose();
        await gw.close();
      });

      container.read(coreEventStreamBindingProvider);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(coreSessionProvider).connected, isTrue);

      // Transient resync failure marks session disconnected with typed AppFailure.
      gw.nextSnapshotError = const StorageFailure(
        recoverable: true,
        message: 'temporary read error',
      );
      gw.events.add(const ResyncRequiredEvent(revision: 12));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(container.read(coreSessionProvider).connected, isFalse);
      expect(container.read(coreSessionProvider).lastError, isA<StorageFailure>());

      // Subsequent healthy event automatically restores connected=true & clears error.
      gw.events.add(
        PlaybackEvent(_playingSnap(revision: 13, generation: 4, title: 'Healthy Again')),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(container.read(coreSessionProvider).connected, isTrue);
      expect(container.read(coreSessionProvider).lastError, isNull);
      expect(container.read(currentTrackProvider)?.title, 'Healthy Again');

      // SessionClosedFailure during resync degrades cleanly to disconnected without error.
      gw.nextSnapshotError = const SessionClosedFailure();
      gw.events.add(const ResyncRequiredEvent(revision: 14));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(container.read(coreSessionProvider).connected, isFalse);
      expect(container.read(coreSessionProvider).lastError, isNull);
    });
  });

  group('GoRouter Navigation & AppLifecycleBridge', () {
    test('normalizes vyn:// deep links accurately', () {
      expect(AppRoutes.normalizeDeepLink(Uri.parse('vyn://home')), '/home');
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://explore')),
        '/explore',
      );
      expect(AppRoutes.normalizeDeepLink(Uri.parse('vyn://search')), '/search');
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://library')),
        '/library',
      );
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://unknown')),
        '/home',
      );
    });

    testWidgets(
      'preserves stateful tab state, deduplicates background lifecycle, and sends uiDetached on dispose',
      (tester) async {
        final gw = _RecordingGateway();
        addTearDown(gw.close);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [coreGatewayProvider.overrideWithValue(gw)],
            child: const VynApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Starts on Home tab and notified Rust uiAttached.
        expect(find.byKey(const Key('tab-home')), findsOneWidget);
        expect(gw.lifecycleSignals, [AppLifecycleSignal.uiAttached]);

        // Mutate real Home tab mood chip state -> switch Explore -> Search -> Library -> Home.
        await tester.tap(find.byKey(const Key('home-chip-focus')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Semantics>(
                find.descendant(
                  of: find.byKey(const Key('home-chip-focus')),
                  matching: find.byType(Semantics),
                ).first,
              )
              .properties
              .selected,
          isTrue,
        );

        await tester.tap(find.byKey(const Key('nav-explore')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tab-explore')), findsOneWidget);

        await tester.tap(find.byKey(const Key('nav-search')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tab-search')), findsOneWidget);

        await tester.tap(find.byKey(const Key('nav-library')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tab-library')), findsOneWidget);

        await tester.tap(find.byKey(const Key('nav-home')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Semantics>(
                find.descendant(
                  of: find.byKey(const Key('home-chip-focus')),
                  matching: find.byType(Semantics),
                ).first,
              )
              .properties
              .selected,
          isTrue,
        );

        // Flutter 3.x emits inactive -> hidden -> paused -> hidden -> inactive -> resumed.
        // Deduplication must emit ONLY ONE background signal and ONE foreground signal.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();

        expect(gw.lifecycleSignals, [
          AppLifecycleSignal.uiAttached,
          AppLifecycleSignal.background,
          AppLifecycleSignal.foreground,
        ]);
        expect(gw.shutdownCalls, 0);

        // Disposing VynApp emits uiDetached so Rust never thinks UI is still attached.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(gw.lifecycleSignals.last, AppLifecycleSignal.uiDetached);
        expect(gw.shutdownCalls, 0);
        expect(
          mapFlutterLifecycle(AppLifecycleState.detached),
          AppLifecycleSignal.uiDetached,
        );
      },
    );

    testWidgets(
      'binds core event stream on non-shell cold start (/now-playing) and handles unknown routes & vyn:// deep links',
      (tester) async {
        final gw = _RecordingGateway();
        final router = createAppRouter(initialLocation: AppRoutes.nowPlaying);
        addTearDown(() async {
          router.dispose();
          await gw.close();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreGatewayProvider.overrideWithValue(gw),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const VynApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('screen-now-playing')), findsOneWidget);

        // Even outside _AppShellScaffold, VynApp bound coreEventStreamBindingProvider.
        gw.events.add(
          PlaybackEvent(
            _playingSnap(revision: 2, generation: 1, title: 'Direct Launch Track'),
          ),
        );
        await tester.pump();

        // Simulate a real OS deep link (`vyn://explore`) through GoRouter's platform
        // route provider -> VynDeepLinkRouteInformationParser -> rendered Explore tab.
        await router.routeInformationProvider.didPushRouteInformation(
          RouteInformation(uri: Uri.parse('vyn://explore')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tab-explore')), findsOneWidget);

        // Navigating to an unknown path renders the safe fallback with Return Home action.
        router.go('/does-not-exist');
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('route-error')), findsOneWidget);

        await tester.tap(find.byKey(const Key('route-error-home')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tab-home')), findsOneWidget);
        expect(
          find.textContaining('Direct Launch Track'),
          findsOneWidget,
        );
      },
    );
  });
}
