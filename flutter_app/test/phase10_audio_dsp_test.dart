import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/features/audio/data/repositories/authorized_local_audio_dsp_repository.dart';
import 'package:vyn_flutter/features/audio/domain/entities/audio_dsp_entities.dart';
import 'package:vyn_flutter/features/audio/domain/repositories/audio_dsp_repository.dart';
import 'package:vyn_flutter/features/audio/presentation/controllers/audio_dsp_controller.dart';
import 'package:vyn_flutter/features/audio/presentation/screens/audio_dsp_screen.dart';

class _FlakyAudioDspRepository implements AudioDspRepository {
  AudioDspSnapshotEntity stored = const AudioDspSnapshotEntity();
  bool shouldFailSave = false;

  @override
  Future<AudioDspSnapshotEntity> loadSnapshot() async => stored;

  @override
  Future<AudioDspSnapshotEntity> saveSnapshot(
    AudioDspSnapshotEntity snapshot,
  ) async {
    await Future<void>.microtask(() {});
    if (shouldFailSave) {
      throw StateError('Disk write error');
    }
    stored = snapshot;
    return stored;
  }
}

class _Phase10AudioGateway implements CoreGateway {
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
  group('Phase 10 [44] Pure-Dart Audio DSP, Profiles, Persistence & Honest Details', () {
    test(
      'enforces Per-Song > Per-Output > Global precedence, clamps 10-band EQ, survives restart, and never fabricates unmeasured bitrate',
      () async {
        // Honest unmeasured details never fabricate bitrate or lossless.
        const unmeasured = ActualAudioStreamDetailsEntity.unmeasured();
        expect(unmeasured.honestFormatSummary, contains('not yet measured'));
        expect(unmeasured.honestFormatSummary, isNot(contains('kbps')));
        expect(unmeasured.honestFormatSummary, isNot(contains('Lossless')));

        const measured = ActualAudioStreamDetailsEntity(
          codecLabel: 'FLAC',
          sampleRateHz: 48000,
          bitDepth: 24,
          measuredBitrateKbps: 1120,
          channels: 2,
          isMeasured: true,
        );
        expect(
          measured.honestFormatSummary,
          'FLAC · 48.0 kHz · 24-bit · 1120 kbps · 2ch',
        );

        final repo = AuthorizedLocalAudioDspRepository();
        const activeTrack = 'vyn_local_01';
        final ctrl = AudioDspController(
          repository: repo,
          initialSnapshot: const AudioDspSnapshotEntity(),
          readCurrentTrackId: () => activeTrack,
        );

        // 1. Global preset.
        await ctrl.applyEqPreset(EqPresetEntity.byId('warm_vinyl')!);
        expect(
          ctrl.state.snapshot.resolveEffectiveProfile(trackId: 't_other').activePresetId,
          'warm_vinyl',
        );

        // 2. Output-specific profile for Bluetooth Audio overrides Global.
        await ctrl.setActiveOutputRoute(AudioOutputRouteKind.bluetoothAudio);
        ctrl.selectEditingScope(AudioProfileScope.perOutputDevice);
        await ctrl.applyEqPreset(EqPresetEntity.byId('deep_bass')!);
        expect(
          ctrl.state.snapshot.resolveEffectiveProfile(trackId: 't_other').activePresetId,
          'deep_bass',
        );

        // 3. Per-Song profile overrides Bluetooth output profile, clamping +99, -99, and NaN.
        ctrl.selectEditingScope(AudioProfileScope.perTrack);
        await ctrl.setBandGain(0, 99.0); // Clamps strictly to +12.0 dB.
        await ctrl.setBandGain(1, -99.0); // Clamps strictly to -12.0 dB.
        await ctrl.setBandGain(2, double.nan); // NaN guarded -> 0.0 dB.
        final songEffective = ctrl.state.snapshot.resolveEffectiveProfile(
          trackId: 'vyn_local_01',
        );
        expect(songEffective.bandGainsDb[0], 12.0);
        expect(songEffective.bandGainsDb[1], -12.0);
        expect(songEffective.bandGainsDb[2], 0.0);
        expect(
          ctrl.state.snapshot.resolveActiveSourceScope(trackId: 'vyn_local_01'),
          AudioProfileScope.perTrack,
        );

        // Live measured stream details are ephemeral and MUST NOT persist across restart
        // or block repository hydration.
        ctrl.reportMeasuredStreamDetails(measured);
        await ctrl.setBandGain(3, 2.0);

        // 4. Restart simulation: new controller hydrating from same repository restores all
        //    profiles AND starts with unmeasured stream details.
        final restarted = AudioDspController(
          repository: repo,
          initialSnapshot: const AudioDspSnapshotEntity(),
          readCurrentTrackId: () => activeTrack,
        );
        // Fire telemetry BEFORE hydration completes -> must NOT discard hydrated profiles!
        restarted.reportMeasuredStreamDetails(
          const ActualAudioStreamDetailsEntity.unmeasured(),
        );
        await restarted.hydrateFromRepository();
        expect(restarted.state.streamDetails.isMeasured, isFalse);
        expect(
          restarted.state.snapshot.resolveEffectiveProfile(trackId: 'vyn_local_01').bandGainsDb.first,
          12.0,
        );
        expect(
          restarted.state.snapshot.perOutputProfiles[AudioOutputRouteKind.bluetoothAudio]?.activePresetId,
          'deep_bass',
        );

        // Clearing per-song override falls back cleanly to Per-Output profile.
        restarted.selectEditingScope(AudioProfileScope.perTrack);
        await restarted.clearCurrentScopeOverride();
        expect(
          restarted.state.snapshot.resolveActiveSourceScope(trackId: 'vyn_local_01'),
          AudioProfileScope.perOutputDevice,
        );

        // 5. Missing audio output unmasks failure AND refuses per-output profile writes.
        await restarted.setActiveOutputRoute(AudioOutputRouteKind.missingOutput);
        expect(restarted.state.isOutputMissing, isTrue);
        restarted.selectEditingScope(AudioProfileScope.perOutputDevice);
        expect(
          restarted.state.snapshot.perOutputProfiles
              .containsKey(AudioOutputRouteKind.missingOutput),
          isFalse,
        );

        // 6. Per-track scope rejected when no track is playing.
        final noTrackCtrl = AudioDspController(
          repository: AuthorizedLocalAudioDspRepository(),
          initialSnapshot: const AudioDspSnapshotEntity(),
          readCurrentTrackId: () => null,
        );
        noTrackCtrl.selectEditingScope(AudioProfileScope.perTrack);
        expect(noTrackCtrl.state.editingScope, AudioProfileScope.globalDefault);
        expect(noTrackCtrl.state.errorMessage, isNotNull);

        // 7. Consecutive save failures roll back to `_lastPersistedSnapshot` (not optimistic S1).
        final flakyRepo = _FlakyAudioDspRepository();
        final flakyCtrl = AudioDspController(
          repository: flakyRepo,
          initialSnapshot: const AudioDspSnapshotEntity(),
          readCurrentTrackId: () => activeTrack,
        );
        flakyRepo.shouldFailSave = true;
        final f1 = flakyCtrl.setBandGain(0, 4.0);
        final f2 = flakyCtrl.setBandGain(1, 6.0);
        expect(await f1, isFalse);
        expect(await f2, isFalse);
        expect(flakyCtrl.state.snapshot.globalProfile.bandGainsDb[0], 0.0);
        expect(flakyCtrl.state.snapshot.globalProfile.bandGainsDb[1], 0.0);
        expect(flakyCtrl.state.errorMessage, contains('Unable to save'));
      },
    );
  });

  group('Phase 10 [44] AudioDspScreen UI, 10 Hz Isolation & Responsive QA', () {
    testWidgets(
      'navigates /audio & vyn://audio, toggles EQ/presets/effects/missing output, and has 0 rebuilds under 10 Hz ProgressEvent ticks',
      (tester) async {
        expect(
          AppRoutes.normalizeDeepLink(Uri.parse('vyn://audio')),
          AppRoutes.audioDsp,
        );

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final gateway = _Phase10AudioGateway();
        addTearDown(gateway.dispose);
        final router = createAppRouter(initialLocation: AppRoutes.audioDsp);
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreGatewayProvider.overrideWithValue(gateway),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const VynApp(),
          ),
        );
        await tester.pumpAndSettle();

        gateway.emitPlayingTrack(
          const TrackEntity(id: 'vyn_local_01', title: 'Midnight Vinyl Study'),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('screen-audio-dsp')), findsOneWidget);
        expect(
          find.byKey(const Key('audio-honest-format-summary')),
          findsOneWidget,
        );

        // Verify 0 rebuilds under 10 Hz ProgressEvent ticks.
        var rebuilds = 0;
        final prevHook = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
          if (element.widget is AudioDspScreen) rebuilds++;
          prevHook?.call(element, builtOnce);
        };
        addTearDown(() => debugOnRebuildDirtyWidget = prevHook);

        for (var i = 1; i <= 20; i++) {
          gateway.emitProgress(5000 + i * 100);
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(rebuilds, 0);

        // Select Missing Output -> persistent missing-output banner stays visible
        // even after tapping EQ preset!
        await tester.ensureVisible(
          find.byKey(const Key('audio-route-missingOutput')),
        );
        await tester.tap(find.byKey(const Key('audio-route-missingOutput')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('audio-missing-output-banner')),
          findsOneWidget,
        );

        // Apply Warm Vinyl preset and toggle Night Mode + Loudness Normalization.
        await tester.ensureVisible(
          find.byKey(const Key('audio-eq-preset-warm_vinyl')),
        );
        await tester.tap(find.byKey(const Key('audio-eq-preset-warm_vinyl')));
        await tester.pumpAndSettle();
        expect(find.text('EQ: On'), findsOneWidget);
        // Persistent missing-output banner is NEVER masked by EQ edits.
        expect(
          find.byKey(const Key('audio-missing-output-banner')),
          findsOneWidget,
        );

        await tester.ensureVisible(
          find.byKey(const Key('audio-effect-night')),
        );
        await tester.tap(find.byKey(const Key('audio-effect-night')));
        await tester.pumpAndSettle();
        expect(find.text('Night mode: On'), findsOneWidget);

        // Cold-start safe Back lands on /now-playing.
        await tester.tap(find.byKey(const Key('audio-dsp-back-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('screen-now-playing')), findsOneWidget);
      },
    );

    testWidgets(
      'AudioDspScreen responsive, High Contrast, RTL, Reduce Motion & foldable vertical hinge matrix has zero overflow',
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
            label: '320x568 @2.0x HC',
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
            label: '744x1133 Tablet',
            size: const Size(744, 1133),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [],
          ),
          (
            label: 'Foldable vertical hinge',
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
          final gateway = _Phase10AudioGateway();
          final router = createAppRouter(initialLocation: AppRoutes.audioDsp);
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

          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow/exception on ${cfg.label}',
          );
          if (cfg.features.isNotEmpty) {
            expect(
              find.byKey(const Key('audio-dsp-hinge-spacer')),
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
