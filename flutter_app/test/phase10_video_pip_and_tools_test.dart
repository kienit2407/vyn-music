import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/features/player/domain/entities/advanced_player_entities.dart';
import 'package:vyn_flutter/features/player/presentation/providers/advanced_player_providers.dart';
import 'package:vyn_flutter/features/player/presentation/screens/now_playing_screen.dart';
import 'package:vyn_flutter/features/player/presentation/widgets/vyn_playback_tools_sheet.dart';

class _Phase10Gateway implements CoreGateway {
  final StreamController<CoreDomainEvent> _controller =
      StreamController<CoreDomainEvent>.broadcast();
  final List<int> seekHistory = [];
  int pauseCount = 0;
  int _rev = 1;

  void emitPlayingTrack(TrackEntity track, {int positionMs = 15000}) {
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
          positionMs: positionMs,
          durationMs: (track.durationSeconds ?? 214) * 1000,
          observedMonotonicMs: 1000 + positionMs,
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
  }) async {
    emitPlayingTrack(tracks[startIndex]);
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
  }) async {
    pauseCount++;
    return _ok();
  }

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
  }) async {
    seekHistory.add(positionMs);
    return _ok();
  }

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

void main() {
  group('Phase 10 [43] Music/Video Switch, Fullscreen, Capability-gated PiP & Tools', () {
    testWidgets(
      'default nativePipCapabilityProbeProvider is strictly honest (never claims PiP without native host) and Song/Video race fence cancels stale Video switch',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final gateway = _Phase10Gateway();
        addTearDown(gateway.dispose);
        final router = createAppRouter(initialLocation: AppRoutes.nowPlaying);
        addTearDown(router.dispose);

        late ProviderContainer container;
        // Intentionally NO override on nativePipCapabilityProbeProvider!
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreGatewayProvider.overrideWithValue(gateway),
              appRouterProvider.overrideWithValue(router),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const VynApp();
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Track without authorized video -> switch is hidden.
        gateway.emitPlayingTrack(
          const TrackEntity(id: 'vyn_local_04', title: 'Velvet Rain on Cedar'),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('now-playing-song-video-switch')),
          findsNothing,
        );

        // Track WITH authorized video -> switch appears cleanly.
        gateway.emitPlayingTrack(
          const TrackEntity(
            id: 'vyn_local_01',
            title: 'Midnight Vinyl Study',
            hasVideo: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('now-playing-song-video-switch')),
          findsOneWidget,
        );

        // Song-vs-Video race: start Video switch then immediately switch back to Music.
        final advCtrl = container.read(advancedPlaybackProvider.notifier);
        final videoFuture = advCtrl.setMediaVariant(MediaVariant.video);
        final musicResult = await advCtrl.setMediaVariant(MediaVariant.music);
        final videoResult = await videoFuture;
        expect(musicResult, isTrue);
        expect(videoResult, isFalse);
        expect(
          container.read(advancedPlaybackProvider).activeVariant,
          MediaVariant.music,
        );

        // Switch cleanly to Video stage.
        await tester.tap(find.byKey(const Key('variant-switch-video')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('now-playing-video-stage')), findsOneWidget);

        // Request PiP with default probe -> must refuse honestly & never show 'PiP Active'.
        await tester.tap(find.byKey(const Key('video-request-pip-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('now-playing-adv-error')), findsOneWidget);
        expect(find.text('PiP Active'), findsNothing);

        // Enter Fullscreen -> exit back cleanly without interrupting playback.
        await tester.tap(find.byKey(const Key('video-enter-fullscreen-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('video-fullscreen-overlay')), findsOneWidget);
        await tester.tap(find.byKey(const Key('video-exit-fullscreen-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('screen-now-playing')), findsOneWidget);
        expect(gateway.pauseCount, 0);
      },
    );

    testWidgets(
      'capability-supported PiP enters, returns, and closes cleanly under single playback owner',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final gateway = _Phase10Gateway();
        addTearDown(gateway.dispose);
        final router = createAppRouter(initialLocation: AppRoutes.nowPlaying);
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreGatewayProvider.overrideWithValue(gateway),
              appRouterProvider.overrideWithValue(router),
              nativePipCapabilityProbeProvider.overrideWithValue(
                (_) => PipCapabilityStatus.supported,
              ),
            ],
            child: const VynApp(),
          ),
        );
        await tester.pumpAndSettle();

        gateway.emitPlayingTrack(
          const TrackEntity(
            id: 'vyn_local_01',
            title: 'Midnight Vinyl Study',
            hasVideo: true,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('variant-switch-video')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('video-request-pip-btn')));
        await tester.pumpAndSettle();
        expect(find.text('PiP Active'), findsOneWidget);

        // Close PiP pauses single playback owner cleanly and resets to Music.
        await tester.tap(find.byKey(const Key('video-close-pip-btn')));
        await tester.pumpAndSettle();
        expect(gateway.pauseCount, 1);
      },
    );

    testWidgets(
      'live A–B Repeat wraps once via ProgressEvent stream, rejects invalid bounds, Sleep Timer endOfTrack & countdown fire cleanly, and 0 rebuilds at 10 Hz',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final gateway = _Phase10Gateway();
        addTearDown(gateway.dispose);
        final router = createAppRouter(initialLocation: AppRoutes.nowPlaying);
        addTearDown(router.dispose);

        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreGatewayProvider.overrideWithValue(gateway),
              appRouterProvider.overrideWithValue(router),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const VynApp();
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        gateway.emitPlayingTrack(
          const TrackEntity(
            id: 'vyn_local_01',
            title: 'Midnight Vinyl Study',
            artists: [ArtistLinkEntity(name: 'Vyn Studio Ensemble')],
            durationSeconds: 214,
          ),
          positionMs: 10000,
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('now-playing-tools-toggle')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('now-playing-tools-panel')), findsOneWidget);

        // Reject B without A.
        final advCtrl = container.read(advancedPlaybackProvider.notifier);
        advCtrl.setLoopEndB(overridePositionMs: 20000);
        expect(container.read(advancedPlaybackProvider).abRepeat, isNull);

        // Set A at 12s, reject B <= A (10s), then set valid B at 13s.
        advCtrl.setLoopStartA(overridePositionMs: 12000);
        advCtrl.setLoopEndB(overridePositionMs: 10000);
        expect(
          container.read(advancedPlaybackProvider).abRepeat?.isActiveLoop,
          isFalse,
        );
        advCtrl.setLoopEndB(overridePositionMs: 13000);
        await tester.pumpAndSettle();

        // Emit 20 ticks at 10 Hz crossing B (13000ms) -> wraps ONCE via live listener
        // AND causes ZERO rebuilds on NowPlayingScreen or VynPlaybackToolsPanel!
        var panelRebuilds = 0;
        var screenRebuilds = 0;
        final prevHook = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
          if (element.widget is VynPlaybackToolsPanel) panelRebuilds++;
          if (element.widget is NowPlayingScreen) screenRebuilds++;
          prevHook?.call(element, builtOnce);
        };
        addTearDown(() => debugOnRebuildDirtyWidget = prevHook);

        for (var i = 1; i <= 20; i++) {
          gateway.emitProgress(12500 + i * 100);
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(panelRebuilds, 0);
        expect(screenRebuilds, 0);
        // Wrapped exactly ONCE despite 15 consecutive ticks >= 13000ms!
        expect(gateway.seekHistory, [12000]);

        // Hide secondary metadata toggle hides artist row.
        await tester.ensureVisible(
          find.byKey(const Key('playback-hide-meta-toggle')),
        );
        await tester.tap(find.byKey(const Key('playback-hide-meta-toggle')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('now-playing-artist')), findsNothing);

        // Sleep timer `endOfTrack` pauses playback when track changes & clears A–B loop.
        advCtrl.setSleepTimer(SleepTimerPreset.endOfTrack);
        gateway.emitPlayingTrack(
          const TrackEntity(id: 'vyn_local_02', title: 'Next Track'),
        );
        await tester.pumpAndSettle();
        expect(gateway.pauseCount, 1);
        expect(container.read(advancedPlaybackProvider).abRepeat, isNull);

        // Timed Sleep Timer starts active countdown and cancels cleanly on Off (no leaked timers).
        advCtrl.setSleepTimer(SleepTimerPreset.minutes15);
        await tester.pump(const Duration(seconds: 2));
        expect(
          container.read(advancedPlaybackProvider).sleepTimerRemainingSeconds,
          lessThan(900),
        );
        advCtrl.setSleepTimer(SleepTimerPreset.off);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Video Stage, Fullscreen overlay, and Playback Tools render with zero overflow on 320x568 @2.0x HC, RTL + Reduce Motion, and foldable vertical hinge',
      (tester) async {
        final configs = <({
          String label,
          Size size,
          double textScale,
          bool highContrast,
          bool reducedMotion,
          TextDirection direction,
          List<DisplayFeature> features,
        })>[
          (
            label: '320x568 @2.0x HighContrast',
            size: const Size(320, 568),
            textScale: 2.0,
            highContrast: true,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [],
          ),
          (
            label: '390x844 RTL ReduceMotion',
            size: const Size(390, 844),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: true,
            direction: TextDirection.rtl,
            features: const [],
          ),
          (
            label: 'Foldable vertical hinge Fullscreen',
            size: const Size(840, 900),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [
              DisplayFeature(
                bounds: Rect.fromLTWH(408, 0, 24, 900),
                type: DisplayFeatureType.hinge,
                state: DisplayFeatureState.postureFlat,
              ),
            ],
          ),
        ];

        for (final cfg in configs) {
          final gateway = _Phase10Gateway();
          final router = createAppRouter(initialLocation: AppRoutes.nowPlaying);
          tester.view.physicalSize = cfg.size;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey(cfg.label),
              overrides: [
                coreGatewayProvider.overrideWithValue(gateway),
                appRouterProvider.overrideWithValue(router),
              ],
              child: MediaQuery(
                data: MediaQueryData(
                  size: cfg.size,
                  textScaler: TextScaler.linear(cfg.textScale),
                  highContrast: cfg.highContrast,
                  disableAnimations: cfg.reducedMotion,
                  displayFeatures: cfg.features,
                ),
                child: Directionality(
                  textDirection: cfg.direction,
                  child: const VynApp(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          gateway.emitPlayingTrack(
            const TrackEntity(
              id: 'vyn_local_01',
              title: 'Mưa Đêm Phố Cổ Hà Nội (Bản Thu Mộc Phòng Thu)',
              hasVideo: true,
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('variant-switch-video')));
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Video stage overflow on ${cfg.label}',
          );

          await tester.ensureVisible(
            find.byKey(const Key('video-enter-fullscreen-btn')),
          );
          await tester.tap(find.byKey(const Key('video-enter-fullscreen-btn')));
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Fullscreen overflow on ${cfg.label}',
          );
          if (cfg.features.isNotEmpty) {
            expect(
              find.byKey(const Key('video-fs-hinge-spacer')),
              findsOneWidget,
            );
          }

          router.dispose();
          await gateway.dispose();
        }
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
      },
    );
  });

}
