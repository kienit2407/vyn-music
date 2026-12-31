import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/link/data/services/default_link_gateway.dart';
import 'package:vyn_flutter/features/link/domain/entities/link_entities.dart';
import 'package:vyn_flutter/features/link/domain/repositories/link_gateway.dart';
import 'package:vyn_flutter/features/link/presentation/providers/link_providers.dart';
import 'package:vyn_flutter/features/link/presentation/screens/link_screen.dart';

import 'support/fake_core_gateway.dart';

class _FakeLinkGateway implements LinkGateway {
  bool configured = true;
  int cancelCalls = 0;
  int forgetCalls = 0;
  LinkConnectionState nextRefreshedState = LinkConnectionState.stale;
  final List<Map<String, Object?>> syncedPayloads = [];

  @override
  Future<bool> isServiceConfigured() async => configured;

  @override
  Future<String> generatePairingCode() async => 'LINK-9042';

  @override
  Future<PairedLinkDeviceEntity> pairWithCode(String code) async {
    return const PairedLinkDeviceEntity(
      deviceId: 'dev_mac_01',
      deviceName: 'MacBook Studio Vyn',
      platformLabel: 'macOS · Metadata & Safe Settings',
      connectionState: LinkConnectionState.connected,
      pairedAtEpochMs: 1735600000000,
      lastSeenEpochMs: 1735600005000,
      capabilities: ['metadata-control', 'safe-settings-sync'],
    );
  }

  @override
  Future<void> cancelPairing() async {
    cancelCalls++;
  }

  @override
  Future<void> forgetDevice(String deviceId) async {
    forgetCalls++;
  }

  @override
  Future<PairedLinkDeviceEntity> refreshDeviceStatus(String deviceId) async {
    return PairedLinkDeviceEntity(
      deviceId: deviceId,
      deviceName: 'MacBook Studio Vyn',
      platformLabel: 'macOS · Metadata & Safe Settings',
      connectionState: nextRefreshedState,
      pairedAtEpochMs: 1735600000000,
      lastSeenEpochMs: 1735600005000,
      capabilities: const ['metadata-control', 'safe-settings-sync'],
    );
  }

  @override
  Future<void> syncSafeSettings({
    required String deviceId,
    required Map<String, Object?> payload,
  }) async {
    syncedPayloads.add(Map<String, Object?>.from(payload));
  }
}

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
    key: UniqueKey(),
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
  group('Mobile Jam removal policy & Aeri Link pairing/sync', () {
    test('vyn://jam falls back safely to /home (Jam removed on mobile per PO decision)', () {
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://jam')),
        AppRoutes.home,
      );
      expect(AppRoutes.normalizeDeepLink(Uri.parse('/jam')), AppRoutes.home);
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://link')),
        AppRoutes.link,
      );
    });

    test('DefaultLinkGateway reports unconfigured honestly', () async {
      final container = ProviderContainer(
        overrides: [
          linkGatewayProvider.overrideWithValue(const DefaultLinkGateway()),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(linkControllerProvider.notifier);
      await ctrl.startPairing();
      expect(
        container.read(linkControllerProvider).connectionState,
        LinkConnectionState.unconfigured,
      );
    });

    test('Pairing, cancel, stale/disconnected honesty, secret-stripping sync, and forget', () async {
      final gateway = _FakeLinkGateway();
      final container = ProviderContainer(
        overrides: [linkGatewayProvider.overrideWithValue(gateway)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(linkControllerProvider.notifier);
      await ctrl.startPairing();
      expect(
        container.read(linkControllerProvider).activePairingCode,
        'LINK-9042',
      );

      await ctrl.cancelPairing();
      expect(gateway.cancelCalls, 1);
      expect(container.read(linkControllerProvider).activePairingCode, isNull);

      await ctrl.pairWithCode('LINK-9042');
      expect(container.read(linkControllerProvider).pairedDevices, hasLength(1));

      final ok = await ctrl.syncSafeSettings(
        deviceId: 'dev_mac_01',
        rawSettings: const {
          'themePresetId': 'ytm-rs',
          'highContrast': true,
          'oauthToken': 'secret-bearer-xyz',
          'sessionCookie': 'SID=123',
          'localDataPath': '/Users/kinit/private',
          'apiKey': 'sk-live-999',
        },
      );
      expect(ok, isTrue);
      expect(gateway.syncedPayloads, hasLength(1));
      expect(gateway.syncedPayloads.first, {
        'themePresetId': 'ytm-rs',
        'highContrast': true,
      });
      expect(container.read(linkControllerProvider).strippedSecretCount, 4);

      gateway.nextRefreshedState = LinkConnectionState.stale;
      await ctrl.refreshDeviceStatus('dev_mac_01');
      expect(
        container.read(linkControllerProvider).connectionState,
        LinkConnectionState.stale,
      );
      final staleSync = await ctrl.syncSafeSettings(
        deviceId: 'dev_mac_01',
        rawSettings: const {'themePresetId': 'classic'},
      );
      expect(staleSync, isFalse);

      gateway.nextRefreshedState = LinkConnectionState.disconnected;
      await ctrl.refreshDeviceStatus('dev_mac_01');
      expect(
        container.read(linkControllerProvider).connectionState,
        LinkConnectionState.disconnected,
      );

      await ctrl.forgetDevice('dev_mac_01');
      expect(gateway.forgetCalls, 1);
      expect(container.read(linkControllerProvider).pairedDevices, isEmpty);
    });

    testWidgets('LinkScreen has 0 rebuilds under 20 ticks of 10 Hz ProgressEvent', (tester) async {
      final core = FakeCoreGateway();
      var linkBuilds = 0;

      await tester.pumpWidget(
        _wrapVyn(
          overrides: [
            coreGatewayProvider.overrideWithValue(core),
            linkGatewayProvider.overrideWithValue(_FakeLinkGateway()),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              ref.watch(coreEventStreamBindingProvider);
              return Builder(
                builder: (_) {
                  linkBuilds++;
                  return LinkScreen(onBack: () {});
                },
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final linkBefore = linkBuilds;
      for (var i = 1; i <= 20; i++) {
        core.emitProgress(i * 100);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(linkBuilds, linkBefore);

      await core.dispose();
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
        name: '320x568@2.0x HighContrast',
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
      testWidgets('LinkScreen matrix: ${cfg.name}', (tester) async {
        tester.view.physicalSize = cfg.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final core = FakeCoreGateway();
        await tester.pumpWidget(
          _wrapVyn(
            overrides: [
              coreGatewayProvider.overrideWithValue(core),
              linkGatewayProvider.overrideWithValue(_FakeLinkGateway()),
            ],
            textDirection: cfg.dir,
            textScale: cfg.textScale,
            highContrast: cfg.highContrast,
            disableAnimations: cfg.reduceMotion,
            displayFeatures: cfg.features,
            child: LinkScreen(onBack: () {}),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('link-generate-code-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('link-generate-code-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('link-active-code-box')), findsOneWidget);
        if (cfg.features.isNotEmpty) {
          expect(find.byKey(const Key('link-hinge-spacer')), findsOneWidget);
        }
        expect(tester.takeException(), isNull);

        await core.dispose();
      });
    }
  });
}
