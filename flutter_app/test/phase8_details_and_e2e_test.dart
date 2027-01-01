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
import 'package:vyn_flutter/features/discovery/presentation/controllers/playlist_detail_controller.dart';
import 'package:vyn_flutter/features/discovery/presentation/screens/playlist_detail_screen.dart';

class _Phase8DetailsGateway implements CoreGateway {
  final StreamController<CoreDomainEvent> _controller =
      StreamController<CoreDomainEvent>.broadcast();
  final List<List<String>> playedTrackLists = [];
  final List<MobileShuffleMode> shuffleModes = [];
  bool _shuffled = false;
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
    playedTrackLists.add(tracks.map((t) => t.id).toList());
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
          shuffled: _shuffled,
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
  }) async {
    shuffleModes.add(mode);
    _shuffled = mode != MobileShuffleMode.off;
    return _ok();
  }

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

void main() {
  group('Phase 8 Collection Details & End-to-End Discovery Navigation', () {
    Future<(_Phase8DetailsGateway, ProviderContainer)> pumpRoute(
      WidgetTester tester, {
      required String initialLocation,
      Size size = const Size(390, 844),
      TextScaler textScaler = TextScaler.noScaling,
      TextDirection textDirection = TextDirection.ltr,
      bool disableAnimations = false,
      bool highContrast = false,
      List<DisplayFeature> displayFeatures = const [],
    }) async {
      final gw = _Phase8DetailsGateway();
      addTearDown(gw.dispose);

      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final router = createAppRouter(initialLocation: initialLocation);
      addTearDown(router.dispose);

      final container = ProviderContainer(
        overrides: [
          coreGatewayProvider.overrideWithValue(gw),
          appRouterProvider.overrideWithValue(router),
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
              displayFeatures: displayFeatures,
            ),
            child: VynApp(textDirectionOverride: textDirection),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (gw, container);
    }

    test('AppRoutes normalizes vyn://album, artist & playlist deep links', () {
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://album/alb_obsidian')),
        '/album/alb_obsidian',
      );
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://artist/art_lan_anh')),
        '/artist/art_lan_anh',
      );
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://playlist/pl_studio_focus')),
        '/playlist/pl_studio_focus',
      );
    });

    testWidgets(
      'Explore -> Album Detail -> Play/Shuffle -> Artist Detail (In your library + Related) -> Route Return',
      (tester) async {
        final (gw, _) = await pumpRoute(
          tester,
          initialLocation: AppRoutes.explore,
        );

        // 1. Open Album Detail from Explore New Releases.
        await tester.ensureVisible(
          find.byKey(const Key('explore-album-alb_pho_nho')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('explore-album-alb_pho_nho')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('screen-album-detail')), findsOneWidget);
        expect(find.text('Phố Nhỏ Sau Cơn Mưa'), findsOneWidget);

        // Play All & Shuffle dispatch cleanly.
        await tester.tap(find.byKey(const Key('album-play-all')));
        await tester.pumpAndSettle();
        expect(gw.playedTrackLists.last, ['vyn_local_02', 'vyn_local_04']);

        await tester.tap(find.byKey(const Key('album-shuffle')));
        await tester.pumpAndSettle();
        // Tapping Shuffle again when already shuffled MUST keep balanced Shuffle enabled!
        await tester.tap(find.byKey(const Key('album-shuffle')));
        await tester.pumpAndSettle();
        expect(gw.shuffleModes, [
          MobileShuffleMode.balanced,
          MobileShuffleMode.balanced,
        ]);

        // 2. Navigate to Artist Detail -> verify dedicated "In your library" section.
        await tester.tap(find.byKey(const Key('album-detail-artist-link')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('screen-artist-detail')), findsOneWidget);
        expect(find.text('Lan Anh Acoustic'), findsOneWidget);
        expect(find.byKey(const Key('artist-library-section')), findsOneWidget);
        expect(
          find.byKey(const Key('artist-library-track-vyn_local_02')),
          findsOneWidget,
        );

        // Open Related Artist.
        await tester.ensureVisible(
          find.byKey(const Key('artist-related-art_vyn_ensemble')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('artist-related-art_vyn_ensemble')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Vyn Studio Ensemble'), findsOneWidget);

        // Back pops cleanly back through Artist -> Album -> Explore!
        await tester.tap(find.byKey(const Key('artist-detail-back')));
        await tester.pumpAndSettle();
        expect(find.text('Lan Anh Acoustic'), findsOneWidget);

        await tester.tap(find.byKey(const Key('artist-detail-back')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('screen-album-detail')), findsOneWidget);

        await tester.tap(find.byKey(const Key('album-detail-back')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tab-explore')), findsOneWidget);
      },
    );

    testWidgets(
      'Playlist Detail: Find, Sort, Multi-select NEVER plays, Reorder, Remove + Undo, and Read-Only unauthorized modification refusal',
      (tester) async {
        // 1. Editable playlist `pl_studio_focus`.
        final (gw, container) = await pumpRoute(
          tester,
          initialLocation: AppRoutes.playlist('pl_studio_focus'),
        );
        final plProvider = playlistDetailControllerProvider('pl_studio_focus');
        expect(find.byKey(const Key('screen-playlist-detail')), findsOneWidget);
        expect(container.read(plProvider).entries.length, 4);

        // Find within playlist filters down & Clear restores.
        final findEditable = find.descendant(
          of: find.byKey(const Key('playlist-find-input')),
          matching: find.byType(EditableText),
        );
        await tester.tap(findEditable);
        await tester.enterText(findEditable, 'Amber');
        await tester.pumpAndSettle();
        expect(container.read(plProvider).visibleEntries.length, 1);
        await tester.tap(find.byKey(const Key('playlist-find-clear')));
        await tester.pumpAndSettle();
        expect(container.read(plProvider).visibleEntries.length, 4);

        // Sort Title A-Z -> Duration -> Custom order.
        await tester.tap(find.byKey(const Key('playlist-sort-titleAsc')));
        await tester.pumpAndSettle();
        expect(
          container.read(plProvider).visibleEntries.first.track.title,
          'Amber Tape Drift',
        );
        await tester.tap(find.byKey(const Key('playlist-sort-custom')));
        await tester.pumpAndSettle();

        final playlistScrollable = find
            .descendant(
              of: find.byKey(const Key('playlist-entries-list')),
              matching: find.byType(Scrollable),
            )
            .first;
        // Multi-select mode: tapping entries selects them and NEVER plays!
        final playsBeforeSelect = gw.playedTrackLists.length;
        await tester.tap(find.byKey(const Key('playlist-select-toggle')));
        await tester.pumpAndSettle();
        final entry0Finder = find.byKey(
          const Key('playlist-entry-pl_studio_focus#0'),
        );
        await tester.scrollUntilVisible(
          entry0Finder,
          200,
          scrollable: playlistScrollable,
        );
        await tester.pumpAndSettle();
        await tester.tap(entry0Finder);
        await tester.tap(
          find.byKey(const Key('playlist-entry-pl_studio_focus#1')),
        );
        await tester.pumpAndSettle();
        expect(find.text('2 selected'), findsOneWidget);
        expect(gw.playedTrackLists.length, playsBeforeSelect);

        // Remove selected -> Undo restores all 4 entries.
        final removeSelectedFinder = find.byKey(
          const Key('playlist-remove-selected'),
        );
        await tester.scrollUntilVisible(
          removeSelectedFinder,
          -200,
          scrollable: playlistScrollable,
        );
        await tester.pumpAndSettle();
        await tester.tap(removeSelectedFinder);
        await tester.pumpAndSettle();
        expect(container.read(plProvider).entries.length, 2);
        expect(find.byKey(const Key('playlist-undo-banner')), findsOneWidget);

        await tester.tap(find.byKey(const Key('playlist-undo-button')));
        await tester.pumpAndSettle();
        expect(container.read(plProvider).entries.length, 4);
        expect(find.byKey(const Key('playlist-undo-banner')), findsNothing);

        // Reorder occurrence 0 down -> occurrence order updates cleanly.
        final moveDownFinder = find.byKey(const Key('playlist-move-down-0'));
        if (moveDownFinder.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            moveDownFinder,
            200,
            scrollable: playlistScrollable,
          );
        }
        await tester.ensureVisible(moveDownFinder);
        await tester.pumpAndSettle();
        await tester.tap(moveDownFinder);
        await tester.pumpAndSettle();
        expect(
          container.read(plProvider).entries[1].occurrenceId,
          'pl_studio_focus#0',
        );

        // 10 Hz ticks trigger 0 rebuilds of PlaylistDetailScreen.
        var plBuilds = 0;
        final prevHook = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
          if (e.widget is PlaylistDetailScreen) plBuilds++;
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
        expect(plBuilds, 0);

        // Cold-start Back falls back safely to Home.
        await tester.tap(find.byKey(const Key('playlist-detail-back')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tab-home')), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());

        // 2. Read-only playlist `pl_editorial_charts` refuses unauthorized edits cleanly.
        final (_, roContainer) = await pumpRoute(
          tester,
          initialLocation: AppRoutes.playlist('pl_editorial_charts'),
        );
        final roProvider = playlistDetailControllerProvider(
          'pl_editorial_charts',
        );
        expect(roContainer.read(roProvider).entries.length, 3);
        await tester.ensureVisible(find.byKey(const Key('playlist-remove-0')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('playlist-remove-0')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('playlist-mutation-notice')),
          findsOneWidget,
        );
        expect(roContainer.read(roProvider).entries.length, 3);
        expect(find.byKey(const Key('playlist-undo-banner')), findsNothing);
      },
    );

    testWidgets(
      'Detail screens responsive & foldable matrix: 320x568@2.0x High Contrast, RTL + Reduce Motion, vertical foldable hinge',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          // 1. xCompact 320x568 + 2.0x text scale + High Contrast on Vietnamese Album & Playlist.
          await pumpRoute(
            tester,
            initialLocation: AppRoutes.album('alb_pho_nho'),
            size: const Size(320, 568),
            textScaler: const TextScaler.linear(2.0),
            highContrast: true,
          );
          expect(find.byKey(const Key('screen-album-detail')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          await pumpRoute(
            tester,
            initialLocation: AppRoutes.playlist('pl_studio_focus'),
            size: const Size(320, 568),
            textScaler: const TextScaler.linear(2.0),
            highContrast: true,
          );
          expect(
            find.byKey(const Key('screen-playlist-detail')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 2. True RTL + Reduce Motion on Artist Detail.
          await pumpRoute(
            tester,
            initialLocation: AppRoutes.artist('art_lan_anh'),
            size: const Size(390, 844),
            textDirection: TextDirection.rtl,
            disableAnimations: true,
          );
          expect(find.byKey(const Key('screen-artist-detail')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 3. Vertical foldable hinge (812x844, hinge 390..422) on Album, Artist & Playlist.
          const hinge = DisplayFeature(
            bounds: Rect.fromLTRB(390, 0, 422, 844),
            type: DisplayFeatureType.hinge,
            state: DisplayFeatureState.postureFlat,
          );
          for (final loc in [
            AppRoutes.album('alb_obsidian'),
            AppRoutes.artist('art_vyn_ensemble'),
            AppRoutes.playlist('pl_studio_focus'),
          ]) {
            await pumpRoute(
              tester,
              initialLocation: loc,
              size: const Size(812, 844),
              displayFeatures: const [hinge],
            );
            expect(find.byKey(const Key('vyn-hinge-spacer')), findsOneWidget);
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
          }
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  });

}
