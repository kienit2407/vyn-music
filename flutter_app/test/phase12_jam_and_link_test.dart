import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/jam/data/services/default_jam_gateway.dart';
import 'package:vyn_flutter/features/jam/domain/entities/jam_entities.dart';
import 'package:vyn_flutter/features/jam/domain/repositories/jam_gateway.dart';
import 'package:vyn_flutter/features/jam/presentation/providers/jam_providers.dart';
import 'package:vyn_flutter/features/jam/presentation/screens/jam_screen.dart';
import 'package:vyn_flutter/features/link/data/services/default_link_gateway.dart';
import 'package:vyn_flutter/features/link/domain/entities/link_entities.dart';
import 'package:vyn_flutter/features/link/domain/repositories/link_gateway.dart';
import 'package:vyn_flutter/features/link/presentation/providers/link_providers.dart';
import 'package:vyn_flutter/features/link/presentation/screens/link_screen.dart';

import 'support/fake_core_gateway.dart';

const TrackEntity _vnJamTrack = TrackEntity(
  id: 'jam_vn_01',
  title: 'Bản Hòa Tấu Acoustic Đêm Khuya Dành Cho Phòng Nghe Chung Vyn',
  artists: [
    ArtistLinkEntity(id: 'art_j1', name: 'Nhóm Nhạc Phòng Trà Sài Gòn'),
  ],
  durationSeconds: 218,
);

class _FakeJamGateway implements JamGateway {
  JamEntitlementStatus entitlement = JamEntitlementStatus.authorized;
  int createCalls = 0;
  int joinCalls = 0;
  int leaveCalls = 0;
  JamRoomEntity? _room;

  @override
  Future<JamEntitlementStatus> checkEntitlement() async => entitlement;

  @override
  Future<JamRoomEntity> createRoom({required String displayName}) async {
    createCalls++;
    _room = JamRoomEntity(
      roomCode: 'VYN-4821',
      hostName: displayName,
      members: [
        JamMemberEntity(
          id: 'm_host',
          displayName: displayName,
          role: JamMemberRole.host,
          isCurrentUser: true,
          isConnected: true,
        ),
      ],
      queue: const [
        JamQueueEntryEntity(
          id: 'jq_1',
          track: _vnJamTrack,
          addedByMemberId: 'm_host',
          addedByName: 'Host',
        ),
      ],
      revision: 1,
      isPlaying: false,
      activeTrackId: _vnJamTrack.id,
      endpointLabel: 'Authorized Self-Hosted Jam',
    );
    return _room!;
  }

  @override
  Future<JamRoomEntity> joinRoom({
    required String roomCode,
    required String displayName,
  }) async {
    joinCalls++;
    _room = JamRoomEntity(
      roomCode: roomCode.trim().toUpperCase(),
      hostName: 'Studio Host',
      members: [
        const JamMemberEntity(
          id: 'm_host',
          displayName: 'Studio Host',
          role: JamMemberRole.host,
          isCurrentUser: false,
          isConnected: true,
        ),
        JamMemberEntity(
          id: 'm_guest',
          displayName: displayName,
          role: JamMemberRole.guest,
          isCurrentUser: true,
          isConnected: true,
        ),
      ],
      queue: const [
        JamQueueEntryEntity(
          id: 'jq_1',
          track: _vnJamTrack,
          addedByMemberId: 'm_host',
          addedByName: 'Studio Host',
        ),
      ],
      revision: 2,
      isPlaying: true,
      activeTrackId: _vnJamTrack.id,
      endpointLabel: 'Authorized Self-Hosted Jam',
    );
    return _room!;
  }

  @override
  Future<JamRoomEntity> enqueueTrack({
    required String roomCode,
    required TrackEntity track,
  }) async {
    final current = _room!;
    _room = current.copyWith(
      revision: current.revision + 1,
      queue: [
        ...current.queue,
        JamQueueEntryEntity(
          id: 'jq_${current.queue.length + 1}',
          track: track,
          addedByMemberId: 'm_host',
          addedByName: current.hostName,
        ),
      ],
    );
    return _room!;
  }

  @override
  Future<JamRoomEntity> syncPlaybackIntent({
    required String roomCode,
    required bool isPlaying,
    String? activeTrackId,
  }) async {
    final current = _room!;
    _room = current.copyWith(
      revision: current.revision + 1,
      isPlaying: isPlaying,
      activeTrackId: activeTrackId ?? current.activeTrackId,
    );
    return _room!;
  }

  @override
  Future<void> leaveRoom(String roomCode) async {
    leaveCalls++;
    _room = null;
  }
}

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
  group('Commit [50] — Jam entitlement gating & room lifecycle', () {
    test('DefaultJamGateway reports unconfigured and refuses room creation', () async {
      final container = ProviderContainer(
        overrides: [
          jamGatewayProvider.overrideWithValue(const DefaultJamGateway()),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(jamControllerProvider.notifier);
      await ctrl.createRoom();

      final state = container.read(jamControllerProvider);
      expect(state.phase, JamSessionPhase.unconfigured);
      expect(state.activeRoom, isNull);
    });

    test('Denied and unavailable entitlements block create/join honestly', () async {
      final gateway = _FakeJamGateway()
        ..entitlement = JamEntitlementStatus.denied;
      final container = ProviderContainer(
        overrides: [jamGatewayProvider.overrideWithValue(gateway)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(jamControllerProvider.notifier);
      await ctrl.createRoom();
      expect(container.read(jamControllerProvider).phase, JamSessionPhase.denied);
      expect(gateway.createCalls, 0);

      gateway.entitlement = JamEntitlementStatus.unavailable;
      await ctrl.joinRoom(roomCode: 'VYN-1234');
      expect(
        container.read(jamControllerProvider).phase,
        JamSessionPhase.unavailable,
      );
      expect(gateway.joinCalls, 0);
    });

    test('Authorized Jam flow: create, enqueue, toggle playback, and leave', () async {
      final gateway = _FakeJamGateway();
      final container = ProviderContainer(
        overrides: [jamGatewayProvider.overrideWithValue(gateway)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(jamControllerProvider.notifier);
      await ctrl.createRoom(displayName: 'Kien');
      expect(container.read(jamControllerProvider).phase, JamSessionPhase.active);
      expect(
        container.read(jamControllerProvider).activeRoom!.roomCode,
        'VYN-4821',
      );

      await ctrl.enqueueTrack(_vnJamTrack);
      expect(
        container.read(jamControllerProvider).activeRoom!.queue,
        hasLength(2),
      );

      await ctrl.togglePlayback();
      expect(
        container.read(jamControllerProvider).activeRoom!.isPlaying,
        isTrue,
      );

      await ctrl.leaveRoom();
      expect(gateway.leaveCalls, 1);
      expect(container.read(jamControllerProvider).activeRoom, isNull);
      expect(container.read(jamControllerProvider).phase, JamSessionPhase.idle);
    });
  });

  group('Commit [50] — Aeri Link pairing, stale/disconnected & secret-free sync', () {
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

      // Safe settings sync MUST strip secrets/tokens/cookies/paths.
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

      // Refresh device status -> stale honestly blocks sync.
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

      // Disconnected state surfaced honestly.
      gateway.nextRefreshedState = LinkConnectionState.disconnected;
      await ctrl.refreshDeviceStatus('dev_mac_01');
      expect(
        container.read(linkControllerProvider).connectionState,
        LinkConnectionState.disconnected,
      );

      // Forget device removes it cleanly.
      await ctrl.forgetDevice('dev_mac_01');
      expect(gateway.forgetCalls, 1);
      expect(container.read(linkControllerProvider).pairedDevices, isEmpty);
    });
  });

  group('Commit [50] — Deep links, Zero 10 Hz Rebuilds & Responsive Matrix', () {
    test('vyn://jam and vyn://link deep links normalize cleanly', () {
      expect(AppRoutes.normalizeDeepLink(Uri.parse('vyn://jam')), AppRoutes.jam);
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://link')),
        AppRoutes.link,
      );
    });

    testWidgets('JamScreen and LinkScreen have 0 rebuilds under 20 ticks of 10 Hz ProgressEvent', (tester) async {
      final core = FakeCoreGateway();
      var jamBuilds = 0;
      var linkBuilds = 0;

      await tester.pumpWidget(
        _wrapVyn(
          overrides: [
            coreGatewayProvider.overrideWithValue(core),
            jamGatewayProvider.overrideWithValue(_FakeJamGateway()),
            linkGatewayProvider.overrideWithValue(_FakeLinkGateway()),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              ref.watch(coreEventStreamBindingProvider);
              return Column(
                children: [
                  Expanded(
                    child: Builder(
                      builder: (_) {
                        jamBuilds++;
                        return JamScreen(onBack: () {});
                      },
                    ),
                  ),
                  Expanded(
                    child: Builder(
                      builder: (_) {
                        linkBuilds++;
                        return LinkScreen(onBack: () {});
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final jamBefore = jamBuilds;
      final linkBefore = linkBuilds;
      for (var i = 1; i <= 20; i++) {
        core.emitProgress(i * 100);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(jamBuilds, jamBefore);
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
      testWidgets('JamScreen + LinkScreen matrix: ${cfg.name}', (tester) async {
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
              jamGatewayProvider.overrideWithValue(_FakeJamGateway()),
            ],
            textDirection: cfg.dir,
            textScale: cfg.textScale,
            highContrast: cfg.highContrast,
            disableAnimations: cfg.reduceMotion,
            displayFeatures: cfg.features,
            child: JamScreen(onBack: () {}),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('jam-create-room-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('jam-create-room-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('jam-active-room-card')), findsOneWidget);
        if (cfg.features.isNotEmpty) {
          expect(find.byKey(const Key('jam-hinge-spacer')), findsOneWidget);
        }
        expect(tester.takeException(), isNull);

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
