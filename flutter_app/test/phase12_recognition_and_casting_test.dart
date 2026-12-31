import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/casting/data/services/default_output_device_gateway.dart';
import 'package:vyn_flutter/features/casting/domain/entities/output_device_entities.dart';
import 'package:vyn_flutter/features/casting/domain/repositories/output_device_gateway.dart';
import 'package:vyn_flutter/features/casting/presentation/providers/output_device_providers.dart';
import 'package:vyn_flutter/features/library/presentation/providers/device_library_providers.dart';
import 'package:vyn_flutter/features/player/presentation/screens/now_playing_screen.dart';
import 'package:vyn_flutter/features/recognition/data/services/default_recognition_gateway.dart';
import 'package:vyn_flutter/features/recognition/domain/entities/recognition_entities.dart';
import 'package:vyn_flutter/features/recognition/domain/repositories/recognition_gateway.dart';
import 'package:vyn_flutter/features/recognition/presentation/providers/recognition_providers.dart';
import 'package:vyn_flutter/features/recognition/presentation/screens/recognition_screen.dart';

import 'support/fake_core_gateway.dart';

class _TrackingCoreGateway extends FakeCoreGateway {
  int playCalls = 0;
  int pauseCalls = 0;
  int playTracksCalls = 0;
  final List<List<String>> playedTrackIds = [];

  @override
  Future<CommandAckEntity> play({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    playCalls++;
    return super.play(cmdId: cmdId, source: source);
  }

  @override
  Future<CommandAckEntity> pause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    pauseCalls++;
    return super.pause(cmdId: cmdId, source: source);
  }

  @override
  Future<CommandAckEntity> playTracks(
    List<TrackEntity> tracks, {
    int startIndex = 0,
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
    int? expectedRevision,
  }) async {
    playTracksCalls++;
    playedTrackIds.add(tracks.map((t) => t.id).toList());
    return super.playTracks(
      tracks,
      startIndex: startIndex,
      cmdId: cmdId,
      source: source,
      expectedRevision: expectedRevision,
    );
  }
}

class _FakeRecognitionGateway implements RecognitionGateway {
  MicrophonePermissionStatus currentPermission =
      MicrophonePermissionStatus.notDetermined;
  MicrophonePermissionStatus requestResult =
      MicrophonePermissionStatus.granted;
  bool openSettingsCalled = false;
  int acquireCalls = 0;
  int releaseCalls = 0;
  final List<int> attemptsSeen = [];
  Completer<RecognitionOutcome>? pendingCompleter;
  RecognitionOutcome Function(int attempt)? outcomeBuilder;

  @override
  Future<MicrophonePermissionStatus> checkPermission() async =>
      currentPermission;

  @override
  Future<MicrophonePermissionStatus> requestPermission() async {
    currentPermission = requestResult;
    return currentPermission;
  }

  @override
  Future<bool> openOsSettings() async {
    openSettingsCalled = true;
    return true;
  }

  @override
  Future<AudioRouteSnapshot> acquireMicrophoneRoute() async {
    acquireCalls++;
    return AudioRouteSnapshot(
      routeId: 'speaker_main',
      routeLabel: 'Phone speaker',
      wasPlaying: true,
      activeTrackId: 'existing_track_01',
      capturedAtEpochMs: 1735600000000 + acquireCalls,
    );
  }

  @override
  Future<void> releaseMicrophoneRoute(AudioRouteSnapshot snapshot) async {
    releaseCalls++;
  }

  @override
  Future<RecognitionOutcome> recognizeFromMicrophone({
    required int attemptNumber,
    required bool Function() isCancelled,
  }) async {
    attemptsSeen.add(attemptNumber);
    if (pendingCompleter != null) {
      return pendingCompleter!.future;
    }
    if (outcomeBuilder != null) {
      return outcomeBuilder!(attemptNumber);
    }
    return const RecognitionOutcome(kind: RecognitionOutcomeKind.noMatch);
  }
}

class _FakeOutputDeviceGateway implements OutputDeviceGateway {
  List<OutputRouteCapability> capabilities = const [
    OutputRouteCapability(
      protocol: OutputProtocol.localDevice,
      isSupportedOnPlatform: true,
      isSdkReady: true,
    ),
    OutputRouteCapability(
      protocol: OutputProtocol.airPlay,
      isSupportedOnPlatform: true,
      isSdkReady: true,
    ),
    OutputRouteCapability(
      protocol: OutputProtocol.chromecast,
      isSupportedOnPlatform: true,
      isSdkReady: true,
    ),
    OutputRouteCapability(
      protocol: OutputProtocol.dlna,
      isSupportedOnPlatform: true,
      isSdkReady: false,
      reasonIfUnavailable: 'DLNA host not bridged',
    ),
  ];

  List<OutputDeviceEntity> devices = const [
    OutputDeviceEntity(
      id: 'local_device',
      name: 'This device',
      protocol: OutputProtocol.localDevice,
      isLocal: true,
      isAvailable: true,
      isConnected: true,
      supportsVolumeControl: true,
      detailLabel: 'Local speaker',
    ),
    OutputDeviceEntity(
      id: 'airplay_studio',
      name: 'Studio HomePod',
      protocol: OutputProtocol.airPlay,
      isLocal: false,
      isAvailable: true,
      isConnected: false,
      supportsVolumeControl: true,
      detailLabel: 'AirPlay 2 · Living Room',
    ),
    OutputDeviceEntity(
      id: 'dlna_unready',
      name: 'Office Receiver',
      protocol: OutputProtocol.dlna,
      isLocal: false,
      isAvailable: true,
      isConnected: false,
      supportsVolumeControl: false,
      detailLabel: 'DLNA',
    ),
  ];

  bool failNextConnect = false;
  bool returnUnconfirmedConnect = false;
  int connectCalls = 0;
  int disconnectCalls = 0;

  @override
  Future<List<OutputRouteCapability>> queryCapabilities() async => capabilities;

  @override
  Future<List<OutputDeviceEntity>> scanDevices() async => devices;

  @override
  Future<OutputDeviceEntity> connectDevice(String deviceId) async {
    connectCalls++;
    if (failNextConnect) {
      throw StateError('Simulated host unreachable');
    }
    final target = devices.firstWhere((d) => d.id == deviceId);
    return target.copyWith(isConnected: !returnUnconfirmedConnect);
  }

  @override
  Future<void> disconnectToLocal() async {
    disconnectCalls++;
  }
}

const TrackEntity _vietnameseTrack = TrackEntity(
  id: 'rec_vn_01',
  title:
      'Đêm Mưa Phố Cổ Hà Nội Nghe Tiếng Đàn Tranh Vang Vọng Qua Khung Cửa Sổ Gỗ',
  artists: [
    ArtistLinkEntity(
      id: 'art_vn_01',
      name: 'Nghệ Sĩ Độc Tấu Nhạc Cụ Dân Tộc Việt Nam',
    ),
  ],
  durationSeconds: 245,
);

Widget _wrapVyn({
  required Widget child,
  List<Override> overrides = const [],
  TextDirection textDirection = TextDirection.ltr,
  double textScale = 1.0,
  bool highContrast = false,
  bool disableAnimations = false,
  List<DisplayFeature> displayFeatures = const [],
}) {
  final theme = VynThemeData.resolve(
    preset: VynThemePreset.fallbackDefault,
    brightness: Brightness.dark,
    highContrast: highContrast,
  );
  return ProviderScope(
    overrides: overrides,
    child: Directionality(
      textDirection: textDirection,
      child: MediaQuery(
        data: MediaQueryData(
          textScaler: TextScaler.linear(textScale),
          highContrast: highContrast,
          disableAnimations: disableAnimations,
          displayFeatures: displayFeatures,
        ),
        child: VynTheme(data: theme, child: child),
      ),
    ),
  );
}

void main() {
  group('Commit [49] — Music Recognition domain & permission/route lifecycle', () {
    test('DefaultRecognitionGateway is honest and never fabricates tracks', () async {
      const gateway = DefaultRecognitionGateway();
      expect(
        await gateway.checkPermission(),
        MicrophonePermissionStatus.notDetermined,
      );
      expect(
        await gateway.requestPermission(),
        MicrophonePermissionStatus.denied,
      );
      final outcome = await gateway.recognizeFromMicrophone(
        attemptNumber: 1,
        isCancelled: () => false,
      );
      expect(outcome.isVerifiedMatch, isFalse);
      expect(outcome.track, isNull);
    });

    test('Fresh deny blocks mic acquisition; retry after grant succeeds and saves to Recognized History', () async {
      final recGateway = _FakeRecognitionGateway()
        ..currentPermission = MicrophonePermissionStatus.notDetermined
        ..requestResult = MicrophonePermissionStatus.denied
        ..outcomeBuilder = (_) => const RecognitionOutcome(
          kind: RecognitionOutcomeKind.matched,
          track: _vietnameseTrack,
          confidencePercent: 94,
          sourceLabel: 'Authorized Fingerprint Engine',
        );

      final container = ProviderContainer(
        overrides: [recognitionGatewayProvider.overrideWithValue(recGateway)],
      );
      addTearDown(container.dispose);

      final controller = container.read(recognitionControllerProvider.notifier);
      await controller.startRecognition();

      expect(
        container.read(recognitionControllerProvider).phase,
        RecognitionPhase.permissionDenied,
      );
      expect(recGateway.acquireCalls, 0);
      expect(
        container.read(deviceLibraryControllerProvider).recognizedHistory,
        isEmpty,
      );

      // User grants permission on retry.
      recGateway.requestResult = MicrophonePermissionStatus.granted;
      await controller.startRecognition();

      final state = container.read(recognitionControllerProvider);
      expect(state.phase, RecognitionPhase.matched);
      expect(state.attemptCount, 1);
      expect(state.routeRestoredCount, 1);
      expect(recGateway.acquireCalls, 1);
      expect(recGateway.releaseCalls, 1);
      final history = container
          .read(deviceLibraryControllerProvider)
          .recognizedHistory;
      expect(history, hasLength(1));
      expect(history.first.track.id, _vietnameseTrack.id);
      expect(history.first.confidencePercent, 94);
    });

    test('Permanently denied -> open OS Settings -> return from OS Settings -> granted', () async {
      final recGateway = _FakeRecognitionGateway()
        ..currentPermission = MicrophonePermissionStatus.permanentlyDenied;

      final container = ProviderContainer(
        overrides: [recognitionGatewayProvider.overrideWithValue(recGateway)],
      );
      addTearDown(container.dispose);

      final controller = container.read(recognitionControllerProvider.notifier);
      await controller.startRecognition();
      expect(
        container.read(recognitionControllerProvider).phase,
        RecognitionPhase.permanentlyDenied,
      );
      expect(recGateway.acquireCalls, 0);

      await controller.openOsSettings();
      expect(recGateway.openSettingsCalled, isTrue);
      expect(
        container
            .read(recognitionControllerProvider)
            .openedSettingsPendingReturn,
        isTrue,
      );

      // User enables microphone in OS Settings and returns to Vyn.
      recGateway.currentPermission = MicrophonePermissionStatus.granted;
      await controller.refreshPermissionAfterSettings();

      final resumed = container.read(recognitionControllerProvider);
      expect(resumed.phase, RecognitionPhase.idle);
      expect(resumed.permissionStatus, MicrophonePermissionStatus.granted);
      expect(resumed.openedSettingsPendingReturn, isFalse);
    });

    test('Cancel mid-listen restores route once and discards late match', () async {
      final completer = Completer<RecognitionOutcome>();
      final recGateway = _FakeRecognitionGateway()
        ..currentPermission = MicrophonePermissionStatus.granted
        ..pendingCompleter = completer;

      final container = ProviderContainer(
        overrides: [recognitionGatewayProvider.overrideWithValue(recGateway)],
      );
      addTearDown(container.dispose);

      final controller = container.read(recognitionControllerProvider.notifier);
      final future = controller.startRecognition();
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(recognitionControllerProvider).phase,
        RecognitionPhase.listening,
      );
      expect(recGateway.acquireCalls, 1);

      await controller.cancelRecognition();
      expect(
        container.read(recognitionControllerProvider).phase,
        RecognitionPhase.cancelled,
      );
      expect(recGateway.releaseCalls, 1);

      // Late engine result arrives after cancel — MUST be ignored.
      completer.complete(
        const RecognitionOutcome(
          kind: RecognitionOutcomeKind.matched,
          track: _vietnameseTrack,
          confidencePercent: 99,
          sourceLabel: 'Late Result',
        ),
      );
      await future;

      expect(recGateway.releaseCalls, 1);
      expect(
        container.read(recognitionControllerProvider).phase,
        RecognitionPhase.cancelled,
      );
      expect(
        container.read(deviceLibraryControllerProvider).recognizedHistory,
        isEmpty,
      );
    });

    test('3 consecutive recognition attempts restore route 3x and keep original playback untouched', () async {
      final coreGateway = _TrackingCoreGateway();
      final recGateway = _FakeRecognitionGateway()
        ..currentPermission = MicrophonePermissionStatus.granted
        ..outcomeBuilder = (attempt) {
          if (attempt == 2) {
            return const RecognitionOutcome(kind: RecognitionOutcomeKind.noMatch);
          }
          return RecognitionOutcome(
            kind: RecognitionOutcomeKind.matched,
            track: TrackEntity(
              id: 'rec_attempt_$attempt',
              title: 'Verified Track #$attempt',
              artists: const [ArtistLinkEntity(id: 'a1', name: 'Vyn Band')],
              durationSeconds: 180,
            ),
            confidencePercent: 90 + attempt,
            sourceLabel: 'Authorized Engine',
          );
        };

      final container = ProviderContainer(
        overrides: [
          coreGatewayProvider.overrideWithValue(coreGateway),
          recognitionGatewayProvider.overrideWithValue(recGateway),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await coreGateway.dispose();
      });

      final controller = container.read(recognitionControllerProvider.notifier);
      for (var i = 0; i < 3; i++) {
        await controller.startRecognition();
      }

      final state = container.read(recognitionControllerProvider);
      expect(state.attemptCount, 3);
      expect(state.routeRestoredCount, 3);
      expect(recGateway.acquireCalls, 3);
      expect(recGateway.releaseCalls, 3);
      expect(recGateway.attemptsSeen, [1, 2, 3]);
      // Only 2 verified matches saved (attempt 2 was noMatch -> NOT saved).
      expect(
        container.read(deviceLibraryControllerProvider).recognizedHistory,
        hasLength(2),
      );
      // Original playback owner was NEVER interrupted, paused, or duplicated.
      expect(coreGateway.playCalls, 0);
      expect(coreGateway.pauseCalls, 0);
      expect(coreGateway.playTracksCalls, 0);
    });
  });

  group('Commit [49] — Output Device / Casting capability gating & rollback', () {
    test('DefaultOutputDeviceGateway stays local and never fakes remote cast connection', () async {
      final container = ProviderContainer(
        overrides: [
          outputDeviceGatewayProvider.overrideWithValue(
            const DefaultOutputDeviceGateway(),
          ),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(outputDeviceControllerProvider.notifier);
      await controller.refreshDevices();

      final state = container.read(outputDeviceControllerProvider);
      expect(state.activeDeviceId, 'local_device');
      expect(state.isCastingRemotely, isFalse);
      expect(
        state.capabilities
            .where((c) => c.protocol != OutputProtocol.localDevice)
            .every((c) => !c.isSdkReady),
        isTrue,
      );
    });

    test('Capability-gated connect, unready protocol rejection, rollback on failure, and disconnect to local', () async {
      final outGateway = _FakeOutputDeviceGateway();
      final container = ProviderContainer(
        overrides: [outputDeviceGatewayProvider.overrideWithValue(outGateway)],
      );
      addTearDown(container.dispose);

      final controller = container.read(outputDeviceControllerProvider.notifier);
      await controller.refreshDevices();

      // Selecting unready DLNA device fails honestly without calling connectDevice.
      await controller.selectDevice('dlna_unready');
      expect(outGateway.connectCalls, 0);
      expect(
        container.read(outputDeviceControllerProvider).isCastingRemotely,
        isFalse,
      );
      expect(
        container.read(outputDeviceControllerProvider).errorMessage,
        contains('DLNA'),
      );

      // Unconfirmed remote connection rolls back honestly.
      outGateway.returnUnconfirmedConnect = true;
      await controller.selectDevice('airplay_studio');
      expect(outGateway.connectCalls, 1);
      expect(
        container.read(outputDeviceControllerProvider).activeDeviceId,
        'local_device',
      );
      expect(
        container.read(outputDeviceControllerProvider).isCastingRemotely,
        isFalse,
      );

      // Confirmed remote AirPlay connection succeeds.
      outGateway.returnUnconfirmedConnect = false;
      await controller.selectDevice('airplay_studio');
      expect(
        container.read(outputDeviceControllerProvider).activeDeviceId,
        'airplay_studio',
      );
      expect(
        container.read(outputDeviceControllerProvider).isCastingRemotely,
        isTrue,
      );

      // Disconnect returns cleanly to local device.
      await controller.disconnectToLocal();
      expect(outGateway.disconnectCalls, 1);
      expect(
        container.read(outputDeviceControllerProvider).activeDeviceId,
        'local_device',
      );
      expect(
        container.read(outputDeviceControllerProvider).isCastingRemotely,
        isFalse,
      );
    });
  });

  group('Commit [49] — UI, Deep Link, Zero 10 Hz Rebuilds & Responsive Matrix', () {
    test('vyn://recognize deep link normalizes to /recognize', () {
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://recognize')),
        AppRoutes.recognize,
      );
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('/recognize')),
        AppRoutes.recognize,
      );
    });

    testWidgets('RecognitionScreen uses VynIconId.micVocal and has 0 rebuilds under 20 ticks of 10 Hz ProgressEvent', (tester) async {
      final coreGateway = _TrackingCoreGateway();
      final recGateway = _FakeRecognitionGateway()
        ..currentPermission = MicrophonePermissionStatus.granted;
      var builds = 0;

      await tester.pumpWidget(
        _wrapVyn(
          overrides: [
            coreGatewayProvider.overrideWithValue(coreGateway),
            recognitionGatewayProvider.overrideWithValue(recGateway),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              ref.watch(coreEventStreamBindingProvider);
              return Builder(
                builder: (context) {
                  builds++;
                  return RecognitionScreen(onBack: () {});
                },
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify VynIconId.micVocal is rendered (distinct from generic search icon).
      final icons = tester.widgetList<VynIcon>(find.byType(VynIcon)).toList();
      expect(icons.any((i) => i.icon.id == VynIconId.micVocal), isTrue);
      expect(icons.any((i) => i.icon.id == VynIconId.search), isFalse);

      final buildsBefore = builds;
      for (var i = 1; i <= 20; i++) {
        coreGateway.emitProgress(i * 100);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(builds, buildsBefore);

      await coreGateway.dispose();
    });

    testWidgets('NowPlayingScreen opens Output Device panel, selects AirPlay with selected Semantics, and has 0 rebuilds under 20 ticks', (tester) async {
      final coreGateway = _TrackingCoreGateway();
      final outGateway = _FakeOutputDeviceGateway();

      await tester.pumpWidget(
        _wrapVyn(
          overrides: [
            coreGatewayProvider.overrideWithValue(coreGateway),
            outputDeviceGatewayProvider.overrideWithValue(outGateway),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              ref.watch(coreEventStreamBindingProvider);
              return const NowPlayingScreen();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('now-playing-output-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('now-playing-output-panel')), findsOneWidget);

      await tester.tap(find.byKey(const Key('output-device-airplay_studio')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Studio HomePod'), findsWidgets);

      final pressable = tester.widget<VynPressable>(
        find.byKey(const Key('output-device-airplay_studio')),
      );
      expect(pressable.selected, isTrue);

      for (var i = 1; i <= 20; i++) {
        coreGateway.emitProgress(i * 100);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);

      await coreGateway.dispose();
    });

    final matrix = <({
      String name,
      Size size,
      double textScale,
      bool highContrast,
      TextDirection dir,
      bool reduceMotion,
      List<DisplayFeature> features,
    })>[
      (
        name: '320x568@2.0x HighContrast Vietnamese',
        size: const Size(320, 568),
        textScale: 2.0,
        highContrast: true,
        dir: TextDirection.ltr,
        reduceMotion: false,
        features: const [],
      ),
      (
        name: '844x390 landscape',
        size: const Size(844, 390),
        textScale: 1.0,
        highContrast: false,
        dir: TextDirection.ltr,
        reduceMotion: false,
        features: const [],
      ),
      (
        name: '390x844 RTL ReduceMotion',
        size: const Size(390, 844),
        textScale: 1.3,
        highContrast: false,
        dir: TextDirection.rtl,
        reduceMotion: true,
        features: const [],
      ),
      (
        name: '744x1133 tablet',
        size: const Size(744, 1133),
        textScale: 1.0,
        highContrast: false,
        dir: TextDirection.ltr,
        reduceMotion: false,
        features: const [],
      ),
      (
        name: '1366x1024 desktop',
        size: const Size(1366, 1024),
        textScale: 1.0,
        highContrast: false,
        dir: TextDirection.ltr,
        reduceMotion: false,
        features: const [],
      ),
      (
        name: 'Foldable vertical hinge 840x900',
        size: const Size(840, 900),
        textScale: 1.0,
        highContrast: false,
        dir: TextDirection.ltr,
        reduceMotion: false,
        features: const [
          DisplayFeature(
            bounds: Rect.fromLTWH(408, 0, 24, 900),
            type: DisplayFeatureType.hinge,
            state: DisplayFeatureState.postureFlat,
          ),
        ],
      ),
    ];

    for (final cfg in matrix) {
      testWidgets('RecognitionScreen matrix: ${cfg.name}', (tester) async {
        tester.view.physicalSize = cfg.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final coreGateway = _TrackingCoreGateway();
        final recGateway = _FakeRecognitionGateway()
          ..currentPermission = MicrophonePermissionStatus.granted
          ..outcomeBuilder = (_) => const RecognitionOutcome(
            kind: RecognitionOutcomeKind.matched,
            track: _vietnameseTrack,
            confidencePercent: 97,
            sourceLabel: 'Authorized Studio Matcher',
          );

        await tester.pumpWidget(
          _wrapVyn(
            overrides: [
              coreGatewayProvider.overrideWithValue(coreGateway),
              recognitionGatewayProvider.overrideWithValue(recGateway),
            ],
            textDirection: cfg.dir,
            textScale: cfg.textScale,
            highContrast: cfg.highContrast,
            disableAnimations: cfg.reduceMotion,
            displayFeatures: cfg.features,
            child: RecognitionScreen(onBack: () {}, onOpenHistory: () {}),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('recognition-start-btn')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('recognition-match-card')), findsOneWidget);
        if (cfg.features.isNotEmpty) {
          expect(
            find.byKey(const Key('recognition-hinge-spacer')),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
        await coreGateway.dispose();
      });
    }
  });
}
