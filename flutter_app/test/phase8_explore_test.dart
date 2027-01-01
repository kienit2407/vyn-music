import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/core/errors/app_failure.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/discovery/data/repositories/authorized_local_discovery_repository.dart';
import 'package:vyn_flutter/features/discovery/domain/entities/discovery_entities.dart';
import 'package:vyn_flutter/features/discovery/domain/repositories/discovery_repository.dart';
import 'package:vyn_flutter/features/discovery/presentation/providers/discovery_providers.dart';
import 'package:vyn_flutter/features/explore/presentation/controllers/explore_controller.dart';
import 'package:vyn_flutter/features/explore/presentation/screens/explore_screen.dart';

class _ExploreTestGateway implements CoreGateway {
  final StreamController<CoreDomainEvent> _controller =
      StreamController<CoreDomainEvent>.broadcast();
  final List<List<String>> playedTrackIds = [];
  int _rev = 1;

  void emitProgress(int positionMs) {
    _controller.add(
      ProgressEvent(
        revision: _rev,
        generation: _rev,
        positionMs: positionMs,
        durationMs: 200000,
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
  }) async {
    playedTrackIds.add(tracks.map((t) => t.id).toList());
    _rev++;
    _controller.add(
      PlaybackEvent(
        PlaybackEntity(
          revision: _rev,
          lifecycle: OwnerLifecycle.active,
          generation: _rev,
          trackEpoch: _rev,
          status: PlaybackStatus.playing,
          currentIndex: startIndex,
          currentTrack: tracks[startIndex],
          variant: MediaVariant.music,
          positionMs: 0,
          durationMs: (tracks[startIndex].durationSeconds ?? 200) * 1000,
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
    return _ok();
  }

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

  @override
  Future<AccountStatusEntity> signInWithCookie(String cookie) async =>
      const AccountStatusEntity.signedOut();

  @override
  Future<AccountStatusEntity> signOutAccount() async =>
      const AccountStatusEntity.signedOut();

  @override
  Future<AccountStatusEntity> accountStatus() async =>
      const AccountStatusEntity.signedOut();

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
}

class _ControllableDiscoveryRepo extends AuthorizedLocalDiscoveryRepository {
  _ControllableDiscoveryRepo();

  final Map<String, Completer<ExploreFeedEntity>> pendingByCountry = {};
  bool failNext = false;
  bool returnEmptyForMood = false;

  @override
  Future<ExploreFeedEntity> fetchExplore({
    String countryCode = 'GLOBAL',
    String? moodId,
    bool forceRefresh = false,
  }) async {
    if (failNext) {
      failNext = false;
      throw const UnknownCoreFailure('Explore service unreachable');
    }
    if (returnEmptyForMood && moodId != null) {
      return ExploreFeedEntity(
        countries: AuthorizedLocalDiscoveryRepository.countries,
        activeCountryCode: countryCode,
        activeMoodId: moodId,
        charts: const [],
        moods: AuthorizedLocalDiscoveryRepository.moods,
        newReleases: const [],
        featuredPlaylists: const [],
      );
    }
    final completer = pendingByCountry.remove(countryCode);
    if (completer != null) {
      return completer.future;
    }
    return super.fetchExplore(
      countryCode: countryCode,
      moodId: moodId,
      forceRefresh: forceRefresh,
    );
  }
}

void main() {
  group('Phase 8 ExploreController & ExploreScreen', () {
    Future<(_ExploreTestGateway, ProviderContainer)> pumpExplore(
      WidgetTester tester, {
      DiscoveryRepository? repo,
      Size size = const Size(390, 844),
      TextScaler textScaler = TextScaler.noScaling,
      TextDirection textDirection = TextDirection.ltr,
      bool disableAnimations = false,
      bool highContrast = false,
    }) async {
      final gw = _ExploreTestGateway();
      addTearDown(gw.dispose);

      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final router = createAppRouter(initialLocation: AppRoutes.explore);
      addTearDown(router.dispose);

      final container = ProviderContainer(
        overrides: [
          coreGatewayProvider.overrideWithValue(gw),
          appRouterProvider.overrideWithValue(router),
          if (repo != null) discoveryRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: textScaler,
              disableAnimations: disableAnimations,
              highContrast: highContrast,
            ),
            child: VynApp(textDirectionOverride: textDirection),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (gw, container);
    }

    testWidgets(
      'Country switch discards stale late response, plays ranked chart track, and shows offline/error recovery',
      (tester) async {
        final repo = _ControllableDiscoveryRepo();
        final (gw, container) = await pumpExplore(tester, repo: repo);

        // Initial Global charts rendered.
        expect(find.byKey(const Key('tab-explore')), findsOneWidget);
        expect(find.text('Top charts · Global'), findsOneWidget);

        // 1. Stale country request fencing: VN stays slow, JP returns immediately.
        final slowVn = Completer<ExploreFeedEntity>();
        repo.pendingByCountry['VN'] = slowVn;
        await tester.tap(find.byKey(const Key('explore-country-VN')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('explore-country-JP')));
        await tester.pumpAndSettle();
        expect(find.text('Top charts · Japan'), findsOneWidget);

        // Complete late VN response -> MUST be discarded, JP stays active!
        slowVn.complete(
          await const AuthorizedLocalDiscoveryRepository().fetchExplore(
            countryCode: 'VN',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Top charts · Japan'), findsOneWidget);
        expect(
          container.read(exploreControllerProvider).activeCountryCode,
          'JP',
        );

        // 2. Tap chart track -> plays through single owner.
        await tester.ensureVisible(
          find.byKey(const Key('explore-chart-vyn_local_04')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('explore-chart-vyn_local_04')));
        await tester.pumpAndSettle();
        expect(gw.playedTrackIds, isNotEmpty);
        expect(gw.playedTrackIds.last.first, 'vyn_local_04');

        // 3. Offline banner pushes layout cleanly without wiping cached content.
        container.read(exploreControllerProvider.notifier).setOffline(true);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('explore-offline-banner')), findsOneWidget);
        expect(find.text('Top charts · Japan'), findsOneWidget);

        // 4. Post-cache error reverts country selection & shows inline retry banner.
        repo.failNext = true;
        await tester.ensureVisible(find.byKey(const Key('explore-country-US')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('explore-country-US')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('explore-inline-error')), findsOneWidget);
        expect(
          container.read(exploreControllerProvider).activeCountryCode,
          'JP',
        );

        // Retry clears inline error.
        await tester.tap(find.byKey(const Key('explore-inline-retry')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('explore-inline-error')), findsNothing);

        // 5. Empty mood filter -> error during clear STILL shows inline error banner -> Clear filter recovers.
        repo.returnEmptyForMood = true;
        await tester.ensureVisible(find.byKey(const Key('explore-mood-focus')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('explore-mood-focus')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('explore-empty-state')), findsOneWidget);

        repo.failNext = true;
        await tester.tap(find.byKey(const Key('explore-clear-mood-button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('explore-inline-error')), findsOneWidget);

        repo.returnEmptyForMood = false;
        await tester.tap(find.byKey(const Key('explore-clear-mood-button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('explore-empty-state')), findsNothing);
        expect(find.byKey(const Key('explore-inline-error')), findsNothing);
        expect(find.text('Top charts · Japan'), findsOneWidget);

        // 6. Verify single-announcement Semantics (no duplicate child text) & platform touch targets.
        final semHandle = tester.ensureSemantics();
        final jpSem = tester.getSemantics(
          find.byKey(const Key('explore-country-JP')),
        );
        expect(jpSem.label, 'Japan charts');
        expect(jpSem.flagsCollection.isSelected, Tristate.isTrue);

        final moodSem = tester.getSemantics(
          find.byKey(const Key('explore-mood-focus')),
        );
        expect(
          moodSem.label,
          'Deep Focus, Warm studio loops & minimal keys',
        );
        semHandle.dispose();

        final minTarget = VynTouchTarget.minLogicalSize(defaultTargetPlatform);
        for (final key in const [
          Key('explore-country-GLOBAL'),
          Key('explore-mood-focus'),
          Key('explore-chart-vyn_local_04'),
        ]) {
          final sz = tester.getSize(find.byKey(key));
          expect(sz.height, greaterThanOrEqualTo(minTarget), reason: '$key h');
          expect(sz.width, greaterThanOrEqualTo(minTarget), reason: '$key w');
        }

        // 7. 10 Hz ProgressEvent ticks trigger 0 rebuilds of ExploreScreen.
        var exploreBuilds = 0;
        final prevHook = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
          if (e.widget is ExploreScreen) exploreBuilds++;
          prevHook?.call(e, builtOnce);
        };
        try {
          for (var i = 1; i <= 15; i++) {
            gw.emitProgress(i * 100);
            await tester.pump();
          }
        } finally {
          debugOnRebuildDirtyWidget = prevHook;
        }
        expect(exploreBuilds, 0);
      },
    );

    testWidgets(
      'Explore initial error -> retry recovery and responsive matrix (320x568@2.0x High Contrast, RTL, 744x1133, 1366x1024)',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          // 1. Initial load failure -> Retry recovers.
          final failRepo = _ControllableDiscoveryRepo()..failNext = true;
          await pumpExplore(tester, repo: failRepo);
          expect(find.byKey(const Key('explore-error-state')), findsOneWidget);
          await tester.tap(find.byKey(const Key('explore-retry-button')));
          await tester.pumpAndSettle();
          expect(find.text('Top charts · Global'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 2. xCompact 320x568 + 2.0x text scale + High Contrast.
          await pumpExplore(
            tester,
            size: const Size(320, 568),
            textScaler: const TextScaler.linear(2.0),
            highContrast: true,
          );
          expect(find.byKey(const Key('tab-explore')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 3. True RTL + Reduce Motion.
          await pumpExplore(
            tester,
            size: const Size(390, 844),
            textDirection: TextDirection.rtl,
            disableAnimations: true,
          );
          expect(find.byKey(const Key('tab-explore')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 4. Tablet 744x1133 & xLarge 1366x1024.
          await pumpExplore(tester, size: const Size(744, 1133));
          expect(find.byKey(const Key('tab-explore')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          await pumpExplore(tester, size: const Size(1366, 1024));
          expect(find.byKey(const Key('tab-explore')), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  });

}
