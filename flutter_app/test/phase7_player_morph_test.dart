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
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/player/presentation/widgets/vyn_expandable_player_host.dart';
import 'package:vyn_flutter/features/player/presentation/widgets/vyn_seek_bar.dart';

class _MorphTestGateway implements CoreGateway {
  final StreamController<CoreDomainEvent> events =
      StreamController<CoreDomainEvent>.broadcast();

  final List<int> seekTargets = [];
  int toggleCalls = 0;
  int nextCalls = 0;
  int prevCalls = 0;
  int shuffleCalls = 0;
  int repeatCalls = 0;

  int _rev = 2;
  final int _gen = 1;
  int _posMs = 45000;
  final int _durMs = 200000;
  PlaybackStatus _status = PlaybackStatus.playing;
  PlaybackRepeatMode _repeat = PlaybackRepeatMode.off;
  bool _shuffled = false;

  void emitInitial({
    String title = 'Midnight Vinyl Study',
    String artist = 'Vyn Studio Ensemble',
  }) {
    _rev++;
    events.add(
      PlaybackEvent(
        PlaybackEntity(
          revision: _rev,
          lifecycle: OwnerLifecycle.active,
          generation: _gen,
          trackEpoch: _gen,
          status: _status,
          currentIndex: 0,
          currentTrack: TrackEntity(
            id: 'vyn_local_01',
            title: title,
            artists: [ArtistLinkEntity(name: artist)],
            durationSeconds: _durMs ~/ 1000,
          ),
          variant: MediaVariant.music,
          positionMs: _posMs,
          durationMs: _durMs,
          observedMonotonicMs: 1000,
          rate: 1.0,
          volume: 1.0,
          repeat: _repeat,
          shuffled: _shuffled,
          abLoop: null,
          artworkRevision: 1,
          artworkRef: null,
          uiAttached: true,
          lastError: null,
        ),
      ),
    );
  }

  void emitProgress(int positionMs) {
    _posMs = positionMs;
    events.add(
      ProgressEvent(
        revision: _rev,
        generation: _gen,
        positionMs: positionMs,
        durationMs: _durMs,
        observedMonotonicMs: 1500 + positionMs,
      ),
    );
  }

  CommandAckEntity _ok() =>
      CommandAckEntity(status: CommandAckStatus.accepted, revision: _rev);

  @override
  Future<SessionBootstrapEntity> initializeSession({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  }) async =>
      const SessionBootstrapEntity(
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
  }) async =>
      _ok();

  @override
  Future<CommandAckEntity> play({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      _ok();

  @override
  Future<CommandAckEntity> pause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      _ok();

  @override
  Future<CommandAckEntity> togglePlayPause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    toggleCalls++;
    _status = _status == PlaybackStatus.playing
        ? PlaybackStatus.paused
        : PlaybackStatus.playing;
    emitInitial();
    return _ok();
  }

  @override
  Future<CommandAckEntity> seek(
    int positionMs, {
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    seekTargets.add(positionMs);
    _posMs = positionMs;
    emitInitial();
    return _ok();
  }

  @override
  Future<CommandAckEntity> nextTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    nextCalls++;
    return _ok();
  }

  @override
  Future<CommandAckEntity> previousTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    prevCalls++;
    return _ok();
  }

  @override
  Future<CommandAckEntity> moveTrack({
    required int from,
    required int gap,
    int cmdId = 0,
    int? expectedRevision,
  }) async =>
      _ok();

  @override
  Future<CommandAckEntity> removeTrack({
    required int index,
    int cmdId = 0,
    int? expectedRevision,
  }) async =>
      _ok();

  @override
  Future<CommandAckEntity> setRepeat(
    PlaybackRepeatMode mode, {
    int cmdId = 0,
  }) async {
    repeatCalls++;
    _repeat = mode;
    emitInitial();
    return _ok();
  }

  @override
  Future<CommandAckEntity> setMobileShuffle(
    MobileShuffleMode mode, {
    required int seed,
    int cmdId = 0,
  }) async {
    shuffleCalls++;
    _shuffled = mode != MobileShuffleMode.off;
    emitInitial();
    return _ok();
  }

  @override
  Future<CommandAckEntity> sendLifecycle(
    AppLifecycleSignal signal, {
    int cmdId = 0,
  }) async =>
      _ok();

  @override
  Future<CommandAckEntity> saveSession({int cmdId = 0}) async => _ok();

  @override
  Future<int> observedPcmFrames() async => 0;

  @override
  Stream<CoreDomainEvent> watchEvents({int capacity = 64}) => events.stream;

  @override
  Stream<CoreSnapshot> watch() => const Stream<CoreSnapshot>.empty();

  @override
  Future<bool> shutdown() async => true;

  Future<void> close() => events.close();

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
  group('Mini Player <-> Now Playing Continuous Morph, System Back & Transport', () {
    Future<_MorphTestGateway> pumpApp(
      WidgetTester tester, {
      Size size = const Size(390, 844),
      TextScaler textScaler = TextScaler.noScaling,
      TextDirection textDirection = TextDirection.ltr,
      bool disableAnimations = false,
      bool highContrast = false,
      List<DisplayFeature> displayFeatures = const [],
      String title = 'Midnight Vinyl Study',
      String initialLocation = AppRoutes.home,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final gw = _MorphTestGateway();
      final router = createAppRouter(initialLocation: initialLocation);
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
      gw.emitInitial(title: title);
      await tester.pumpAndSettle();
      return gw;
    }

    testWidgets(
      'supports continuous drag morph, mid-flight reversal, drag cancel settlement, and system Back collapse',
      (tester) async {
        await pumpApp(tester);

        final hostState = tester.state<VynExpandablePlayerHostState>(
          find.byKey(const Key('vyn-expandable-player-host')),
        );
        expect(hostState.progress, 0.0);
        expect(find.byKey(const Key('screen-now-playing')), findsNothing);

        // 1. Tap Mini Player -> mid-flight reversal -> settles cleanly back to 0.0.
        await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 90));
        expect(hostState.progress, greaterThan(0.1));
        expect(hostState.progress, lessThan(0.95));

        hostState.collapse();
        await tester.pumpAndSettle();
        expect(hostState.progress, 0.0);

        // 2. Vertical drag upward past 50% settles open to 1.0.
        await tester.drag(
          find.byKey(const Key('vyn-mini-player-drag-surface')),
          const Offset(0, -450),
        );
        await tester.pumpAndSettle();
        expect(hostState.progress, 1.0);
        expect(find.byKey(const Key('screen-now-playing')), findsOneWidget);

        // 3. System Back button collapses Now Playing instead of exiting the route.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(hostState.progress, 0.0);
        expect(find.byKey(const Key('screen-now-playing')), findsNothing);
        expect(find.byKey(const Key('tab-home')), findsOneWidget);

        // 4. Drag down from Now Playing past 0.0 and reverse back up in the SAME gesture!
        await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
        await tester.pumpAndSettle();
        final headerCenter = tester.getCenter(
          find.byKey(const Key('now-playing-drag-header')),
        );
        final gesture = await tester.startGesture(headerCenter);
        await gesture.moveBy(const Offset(0, 820)); // drags down to t == 0.0
        await tester.pump();
        await gesture.moveBy(const Offset(0, -520)); // reverses back up!
        await tester.pump();
        expect(hostState.progress, greaterThan(0.5));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(hostState.progress, 1.0);

        // 5. Drag cancel mid-flight settles cleanly instead of sticking halfway.
        final cancelGesture = await tester.startGesture(
          tester.getCenter(find.byKey(const Key('now-playing-drag-header'))),
        );
        await cancelGesture.moveBy(const Offset(0, 200));
        await tester.pump();
        await cancelGesture.cancel();
        await tester.pumpAndSettle();
        expect(hostState.progress == 0.0 || hostState.progress == 1.0, isTrue);
      },
    );

    testWidgets('Reduce Motion expands and collapses Now Playing instantaneously',
        (tester) async {
      await pumpApp(tester, disableAnimations: true);
      final hostState = tester.state<VynExpandablePlayerHostState>(
        find.byKey(const Key('vyn-expandable-player-host')),
      );

      await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
      await tester.pump();
      expect(hostState.progress, 1.0);
      expect(find.byKey(const Key('screen-now-playing')), findsOneWidget);

      await tester.tap(find.byKey(const Key('now-playing-collapse')));
      await tester.pump();
      expect(hostState.progress, 0.0);
      expect(find.byKey(const Key('screen-now-playing')), findsNothing);
    });

    testWidgets(
      'Now Playing transport, 44/48px touch targets, VynSeekBar (start/center/end/drag/RTL/a11y/narrow) & isolated 10Hz ticks',
      (tester) async {
        final gw = await pumpApp(tester);

        await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
        await tester.pumpAndSettle();

        // Verify platform touch target floors on mode pills & transport buttons.
        final minTarget = VynTouchTarget.minLogicalSize(defaultTargetPlatform);
        for (final key in const [
          Key('now-playing-tab-song'),
          Key('now-playing-tab-karaoke'),
          Key('now-playing-tab-queue'),
          Key('now-playing-shuffle'),
          Key('now-playing-previous'),
          Key('now-playing-next'),
          Key('now-playing-repeat'),
          Key('now-playing-like'),
        ]) {
          final box = tester.getSize(find.byKey(key));
          expect(box.height, greaterThanOrEqualTo(minTarget), reason: '$key h');
          expect(box.width, greaterThanOrEqualTo(minTarget), reason: '$key w');
        }

        // Tap all transport + reaction controls.
        await tester.tap(find.byKey(const Key('now-playing-play-pause')));
        await tester.tap(find.byKey(const Key('now-playing-next')));
        await tester.tap(find.byKey(const Key('now-playing-previous')));
        await tester.tap(find.byKey(const Key('now-playing-shuffle')));
        await tester.tap(find.byKey(const Key('now-playing-repeat')));
        await tester.tap(find.byKey(const Key('now-playing-like')));
        await tester.pumpAndSettle();

        expect(gw.toggleCalls, 1);
        expect(gw.nextCalls, 1);
        expect(gw.prevCalls, 1);
        expect(gw.shuffleCalls, 1);
        expect(gw.repeatCalls, 1);

        // Seek bar hit test: start (~0%), center (~50%), end (~100%), and drag scrub.
        final barRect = tester.getRect(find.byKey(const Key('vyn-seek-bar')));
        await tester.tapAt(Offset(barRect.left + 2, barRect.center.dy));
        await tester.pump();
        expect(gw.seekTargets.last, closeTo(0, 4000));

        await tester.tapAt(barRect.center);
        await tester.pump();
        expect(gw.seekTargets.last, closeTo(100000, 3000));

        await tester.tapAt(Offset(barRect.right - 2, barRect.center.dy));
        await tester.pump();
        expect(gw.seekTargets.last, closeTo(200000, 4000));

        await tester.dragFrom(barRect.center, Offset(-barRect.width * 0.25, 0));
        await tester.pump();
        expect(gw.seekTargets.last, closeTo(50000, 8000));

        // 10Hz ProgressEvent updates elapsed timestamp cleanly without churning shell.
        final seekHandle = tester.ensureSemantics();
        for (var i = 1; i <= 10; i++) {
          gw.emitProgress(65000 + i * 1000);
          await tester.pump();
        }
        await tester.pump();
        expect(find.text('1:15'), findsOneWidget);

        // Accessibility slider semantics: increase (+5s) and decrease (-5s).
        final seekFinder = find.bySemanticsLabel('Playback progress');
        final seekSemanticsNode = tester.getSemantics(seekFinder);
        final owner = tester.renderObject(seekFinder).owner!.semanticsOwner!;
        owner.performAction(seekSemanticsNode.id, SemanticsAction.increase);
        await tester.pump();
        expect(gw.seekTargets.last, 80000);
        owner.performAction(seekSemanticsNode.id, SemanticsAction.decrease);
        await tester.pump();
        expect(gw.seekTargets.last, 70000);
        seekHandle.dispose();

        // Switch Song -> Karaoke -> Queue tabs cleanly.
        await tester.tap(find.byKey(const Key('now-playing-tab-karaoke')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('now-playing-karaoke-slot')), findsOneWidget);

        await tester.tap(find.byKey(const Key('now-playing-tab-queue')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('now-playing-queue-slot')), findsOneWidget);

        // RTL VynSeekBar mirrors start (right) -> end (left) + narrow 8px width does not crash.
        await tester.pumpWidget(const SizedBox.shrink());
        final rtlGw = await pumpApp(tester, textDirection: TextDirection.rtl);
        await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
        await tester.pumpAndSettle();
        final rtlBar = tester.getRect(find.byKey(const Key('vyn-seek-bar')));
        await tester.tapAt(Offset(rtlBar.left + 2, rtlBar.center.dy));
        await tester.pump();
        expect(rtlGw.seekTargets.last, closeTo(200000, 4000));

        // Narrow 8px seek bar renders safely with zero clamp ArgumentError.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [coreGatewayProvider.overrideWithValue(rtlGw)],
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: VynTheme(
                data: VynThemeData.resolve(
                  preset: VynThemePreset.fallbackDefault,
                  brightness: Brightness.dark,
                ),
                child: const Center(
                  child: SizedBox(width: 8, child: VynSeekBar()),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Now Playing renders with zero overflow at 320x568 + 2.0x, 600px Android boundary, 744x1133 tablet, wide & narrow foldable, standalone route & High Contrast',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          // 1. xCompact 320x568 + 2.0x text scale + long Vietnamese title.
          await pumpApp(
            tester,
            size: const Size(320, 568),
            textScaler: const TextScaler.linear(2.0),
            title:
                'Mưa Đêm Phố Cổ Hà Nội Phiên Bản Acoustic Phòng Thu Trực Tiếp 2026',
          );
          await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('now-playing-artwork')), findsOneWidget);
          expect(find.byKey(const Key('vyn-seek-bar')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 2. Exact 600px Android boundary (48dp touch targets) -> zero overflow.
          await pumpApp(
            tester,
            size: const Size(600, 960),
            highContrast: true,
          );
          await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('now-playing-artwork')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 3. Tablet 744x1133 uses two-pane layout (Artwork + Karaoke visible together).
          await pumpApp(tester, size: const Size(744, 1133));
          await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('now-playing-artwork')), findsOneWidget);
          expect(
            find.byKey(const Key('now-playing-karaoke-slot')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 4. Wide foldable vertical hinge (390/390 panes) keeps Artwork off hinge.
          const wideHinge = DisplayFeature(
            bounds: Rect.fromLTRB(390, 0, 422, 844),
            type: DisplayFeatureType.hinge,
            state: DisplayFeatureState.postureFlat,
          );
          await pumpApp(
            tester,
            size: const Size(812, 844),
            displayFeatures: const [wideHinge],
          );
          await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('now-playing-artwork')), findsOneWidget);
          expect(
            find.byKey(const Key('vyn-hinge-spacer')),
            findsAtLeastNWidgets(1),
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 4b. Narrow foldable (leftPaneWidth=240 < 290) falls back to single column safely.
          const narrowHinge = DisplayFeature(
            bounds: Rect.fromLTRB(240, 0, 272, 844),
            type: DisplayFeatureType.hinge,
            state: DisplayFeatureState.postureFlat,
          );
          await pumpApp(
            tester,
            size: const Size(512, 844),
            displayFeatures: const [narrowHinge],
          );
          await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('now-playing-artwork')), findsOneWidget);
          expect(
            find.byKey(const Key('now-playing-karaoke-slot')),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 5. Standalone /now-playing cold-start route renders cleanly.
          await pumpApp(
            tester,
            size: const Size(390, 844),
            initialLocation: AppRoutes.nowPlaying,
          );
          expect(find.byKey(const Key('screen-now-playing')), findsOneWidget);
          expect(find.byKey(const Key('now-playing-artwork')), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  });

}
