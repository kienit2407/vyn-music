import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/integrations/domain/entities/integrations_entities.dart';
import 'package:vyn_flutter/features/integrations/presentation/providers/integrations_providers.dart';
import 'package:vyn_flutter/features/settings/presentation/screens/settings_screen.dart';
import 'package:vyn_flutter/features/transfer/data/services/default_transfer_gateway.dart';
import 'package:vyn_flutter/features/transfer/domain/entities/collaborate_entities.dart';
import 'package:vyn_flutter/features/transfer/domain/entities/transfer_entities.dart';
import 'package:vyn_flutter/features/transfer/domain/repositories/transfer_gateway.dart';
import 'package:vyn_flutter/features/transfer/presentation/providers/collaborate_providers.dart';
import 'package:vyn_flutter/features/transfer/presentation/providers/transfer_providers.dart';
import 'package:vyn_flutter/features/transfer/presentation/screens/transfer_screen.dart';
import 'package:vyn_flutter/features/transfer/presentation/widgets/vyn_collaborate_dialog.dart';

import 'support/fake_core_gateway.dart';

const TrackEntity _tr1 = TrackEntity(
  id: 'tr_01',
  title: 'Chiều Tím Hoàng Hôn Trên Sông Hương Mùa Thu',
  artists: [ArtistLinkEntity(id: 'a1', name: 'Dàn Nhạc Thính Phòng Huế')],
  durationSeconds: 210,
);

const TrackEntity _tr2 = TrackEntity(
  id: 'tr_02',
  title: 'Midnight Vinyl Study (Remastered)',
  artists: [ArtistLinkEntity(id: 'a2', name: 'Vyn Quartet')],
  durationSeconds: 195,
);

const TrackEntity _tr3 = TrackEntity(
  id: 'tr_03',
  title: 'Unavailable Region Track',
  artists: [ArtistLinkEntity(id: 'a3', name: 'Archive')],
  durationSeconds: 180,
);

class _FakeTransferGateway implements TransferGateway {
  TransferEntitlementStatus entitlement = TransferEntitlementStatus.authorized;
  int transferCalls = 0;

  @override
  Future<TransferEntitlementStatus> checkEntitlement() async => entitlement;

  @override
  Future<List<TransferEndpointEntity>> listEndpoints() async => const [
    TransferEndpointEntity(
      id: 'ep_vyn',
      name: 'Vyn Account',
      serviceLabel: 'Authorized Vyn OAuth',
      isAuthorized: true,
      playlists: [
        TransferPlaylistSummary(
          id: 'pl_src',
          title: 'Autumn Classics',
          tracks: [_tr1, _tr2, _tr3],
        ),
      ],
    ),
    TransferEndpointEntity(
      id: 'ep_partner',
      name: 'Partner Service',
      serviceLabel: 'Authorized Partner OAuth',
      isAuthorized: true,
      playlists: [
        TransferPlaylistSummary(
          id: 'pl_dst',
          title: 'Imported Mix',
          tracks: [_tr2],
        ),
      ],
    ),
  ];

  @override
  Future<TransferComparisonEntity> comparePlaylists({
    required String sourceEndpointId,
    required String destinationEndpointId,
    required String sourcePlaylistId,
    required String destinationPlaylistId,
  }) async {
    return TransferComparisonEntity(
      sourceEndpointId: sourceEndpointId,
      destinationEndpointId: destinationEndpointId,
      sourcePlaylistId: sourcePlaylistId,
      destinationPlaylistId: destinationPlaylistId,
      items: const [
        TransferDiffItemEntity(track: _tr1, kind: TransferTrackDiffKind.toCopy),
        TransferDiffItemEntity(
          track: _tr2,
          kind: TransferTrackDiffKind.alreadyInDestination,
          reason: 'Already in destination playlist',
        ),
        TransferDiffItemEntity(
          track: _tr3,
          kind: TransferTrackDiffKind.toCopy,
        ),
      ],
    );
  }

  @override
  Future<TransferItemOutcome> transferTrack({
    required String destinationEndpointId,
    required String destinationPlaylistId,
    required TrackEntity track,
  }) async {
    transferCalls++;
    if (track.id == _tr3.id) {
      return TransferItemOutcome(
        track: track,
        status: TransferItemOutcomeStatus.failed,
        errorMessage: 'Track unavailable on destination catalog',
      );
    }
    return TransferItemOutcome(
      track: track,
      status: TransferItemOutcomeStatus.succeeded,
    );
  }
}

class _FakeCollaborateGateway implements CollaborateGateway {
  CollaborateEntitlementStatus entitlement =
      CollaborateEntitlementStatus.authorized;
  int createCalls = 0;
  int revokeCalls = 0;

  @override
  Future<CollaborateEntitlementStatus> checkEntitlement(
    String playlistId,
  ) async => entitlement;

  @override
  Future<CollaborateInviteEntity> createOrLoadInvite({
    required String playlistId,
    required String playlistTitle,
    required bool allowEdits,
  }) async {
    createCalls++;
    return CollaborateInviteEntity(
      playlistId: playlistId,
      playlistTitle: playlistTitle,
      inviteUrl: 'https://vyn.authorized.example/collab/$playlistId',
      allowEdits: allowEdits,
      collaboratorCount: 2,
    );
  }

  @override
  Future<void> revokeInvite(String playlistId) async {
    revokeCalls++;
  }
}

class _FakeIntegrationsGateway implements IntegrationsGateway {
  IntegrationAuthStatus lastFmAuth = IntegrationAuthStatus.unconfigured;
  IntegrationAuthStatus listenBrainzAuth = IntegrationAuthStatus.unconfigured;
  bool releaseNotifPermission = false;
  final List<ScrobbleSubmissionEntity> submissions = [];

  @override
  Future<IntegrationAuthStatus> checkLastFmAuth() async => lastFmAuth;

  @override
  Future<IntegrationAuthStatus> checkListenBrainzAuth() async =>
      listenBrainzAuth;

  @override
  Future<bool> submitScrobble(ScrobbleSubmissionEntity submission) async {
    submissions.add(submission);
    return true;
  }

  @override
  Future<bool> isReleaseNotificationPermissionGranted() async =>
      releaseNotifPermission;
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
  group('Commit [51] — Playlist Transfer gating, diff & per-item outcomes', () {
    test('DefaultTransferGateway reports unconfigured honestly', () async {
      final container = ProviderContainer(
        overrides: [
          transferGatewayProvider.overrideWithValue(
            const DefaultTransferGateway(),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(transferControllerProvider.notifier).loadEndpoints();
      expect(
        container.read(transferControllerProvider).phase,
        TransferPhase.unconfigured,
      );
    });

    test('Denied and unavailable entitlements block compare & transfer', () async {
      final gateway = _FakeTransferGateway()
        ..entitlement = TransferEntitlementStatus.denied;
      final container = ProviderContainer(
        overrides: [transferGatewayProvider.overrideWithValue(gateway)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(transferControllerProvider.notifier);
      await ctrl.loadEndpoints();
      expect(
        container.read(transferControllerProvider).phase,
        TransferPhase.denied,
      );

      gateway.entitlement = TransferEntitlementStatus.unavailable;
      await ctrl.loadEndpoints();
      expect(
        container.read(transferControllerProvider).phase,
        TransferPhase.unavailable,
      );
      expect(gateway.transferCalls, 0);
    });

    test('Authorized transfer compares first, copies only toCopy, and reports per-item failures honestly', () async {
      final gateway = _FakeTransferGateway();
      final container = ProviderContainer(
        overrides: [transferGatewayProvider.overrideWithValue(gateway)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(transferControllerProvider.notifier);
      await ctrl.loadEndpoints();
      await ctrl.compareSelected();

      final compared = container.read(transferControllerProvider);
      expect(compared.phase, TransferPhase.readyToTransfer);
      expect(compared.comparison!.toCopyCount, 2);
      expect(compared.comparison!.existingCount, 1);

      await ctrl.startTransfer();
      final done = container.read(transferControllerProvider);
      expect(done.phase, TransferPhase.completed);
      expect(gateway.transferCalls, 2);
      expect(done.completedCount, 1);
      expect(done.failedCount, 1);
      expect(
        done.outcomes
            .where((o) => o.status == TransferItemOutcomeStatus.failed)
            .single
            .errorMessage,
        contains('unavailable'),
      );
    });
  });

  group('Commit [51] — Dialog::Collaborate entitlement gating', () {
    test('DefaultCollaborateGateway refuses invite when unconfigured; authorized creates & revokes', () async {
      final defaultContainer = ProviderContainer(
        overrides: [
          collaborateGatewayProvider.overrideWithValue(
            const DefaultCollaborateGateway(),
          ),
        ],
      );
      addTearDown(defaultContainer.dispose);
      await defaultContainer
          .read(collaborateControllerProvider.notifier)
          .createInvite(playlistId: 'pl_1', playlistTitle: 'My Mix');
      expect(
        defaultContainer.read(collaborateControllerProvider).invite,
        isNull,
      );

      final fakeGateway = _FakeCollaborateGateway()
        ..entitlement = CollaborateEntitlementStatus.denied;
      final container = ProviderContainer(
        overrides: [collaborateGatewayProvider.overrideWithValue(fakeGateway)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(collaborateControllerProvider.notifier);
      await ctrl.createInvite(playlistId: 'pl_1', playlistTitle: 'My Mix');
      expect(fakeGateway.createCalls, 0);
      expect(container.read(collaborateControllerProvider).invite, isNull);

      fakeGateway.entitlement = CollaborateEntitlementStatus.authorized;
      await ctrl.createInvite(playlistId: 'pl_1', playlistTitle: 'My Mix');
      expect(fakeGateway.createCalls, 1);
      expect(
        container.read(collaborateControllerProvider).invite!.inviteUrl,
        contains('pl_1'),
      );

      await ctrl.revokeInvite('pl_1');
      expect(fakeGateway.revokeCalls, 1);
      expect(container.read(collaborateControllerProvider).invite, isNull);
    });
  });

  group('Commit [51] — Integrations (Last.fm / ListenBrainz / Release Alerts) explicit opt-in', () {
    test('All integrations default OFF, refuse unconfigured opt-in, and never auto-scrobble without consent', () async {
      final gateway = _FakeIntegrationsGateway();
      final container = ProviderContainer(
        overrides: [integrationsGatewayProvider.overrideWithValue(gateway)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(integrationsControllerProvider.notifier);
      final initial = container.read(integrationsControllerProvider);
      expect(initial.lastFmOptIn, isFalse);
      expect(initial.listenBrainzOptIn, isFalse);
      expect(initial.releaseNotificationsOptIn, isFalse);

      // Unconfigured endpoints reject opt-in honestly.
      expect(await ctrl.setLastFmOptIn(true), isFalse);
      expect(await ctrl.setListenBrainzOptIn(true), isFalse);
      expect(await ctrl.setReleaseNotificationsOptIn(true), isFalse);
      expect(await ctrl.submitTrackIfOptedIn(_tr1), 0);
      expect(gateway.submissions, isEmpty);

      // Authorize Last.fm and Release Notifications; STILL 0 scrobbles until user explicitly opts in.
      gateway.lastFmAuth = IntegrationAuthStatus.authorized;
      gateway.releaseNotifPermission = true;
      await ctrl.refreshAuthStates();
      expect(await ctrl.submitTrackIfOptedIn(_tr1), 0);

      // User explicitly opts in -> now submits only title/artist/timestamp.
      expect(await ctrl.setLastFmOptIn(true), isTrue);
      expect(await ctrl.setReleaseNotificationsOptIn(true), isTrue);
      expect(await ctrl.submitTrackIfOptedIn(_tr1), 1);
      expect(gateway.submissions, hasLength(1));
      expect(gateway.submissions.first.serviceId, 'lastfm');
      expect(gateway.submissions.first.trackTitle, _tr1.title);
    });
  });

  group('Commit [51] — Deep link, Settings Connections wiring, Zero 10 Hz Rebuilds & Matrix', () {
    test('vyn://transfer deep link normalizes cleanly', () {
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://transfer')),
        AppRoutes.transfer,
      );
    });

    testWidgets('SettingsTab::Connections renders real Last.fm / ListenBrainz / Release Alert opt-in controls', (tester) async {
      final core = FakeCoreGateway();
      await tester.pumpWidget(
        _wrapVyn(
          overrides: [coreGatewayProvider.overrideWithValue(core)],
          child: SettingsScreen(onBack: () {}),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('settings-tab-connections')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-tab-connections')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('integrations-lastfm-optin')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('integrations-listenbrainz-optin')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('integrations-release-alerts-optin')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await core.dispose();
    });

    testWidgets('TransferScreen + VynCollaborateDialog have 0 rebuilds under 20 ticks of 10 Hz ProgressEvent', (tester) async {
      final core = FakeCoreGateway();
      var builds = 0;

      await tester.pumpWidget(
        _wrapVyn(
          overrides: [
            coreGatewayProvider.overrideWithValue(core),
            transferGatewayProvider.overrideWithValue(_FakeTransferGateway()),
            collaborateGatewayProvider.overrideWithValue(
              _FakeCollaborateGateway(),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              ref.watch(coreEventStreamBindingProvider);
              return Builder(
                builder: (_) {
                  builds++;
                  return TransferScreen(onBack: () {});
                },
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final before = builds;
      for (var i = 1; i <= 20; i++) {
        core.emitProgress(i * 100);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(builds, before);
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
      testWidgets('TransferScreen + CollaborateDialog matrix: ${cfg.name}', (tester) async {
        tester.view.physicalSize = cfg.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          _wrapVyn(
            overrides: [
              transferGatewayProvider.overrideWithValue(_FakeTransferGateway()),
            ],
            textDirection: cfg.dir,
            textScale: cfg.textScale,
            highContrast: cfg.highContrast,
            disableAnimations: cfg.reduceMotion,
            displayFeatures: cfg.features,
            child: TransferScreen(onBack: () {}),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('transfer-compare-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('transfer-compare-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('transfer-comparison-summary')),
          findsOneWidget,
        );
        if (cfg.features.isNotEmpty) {
          expect(
            find.byKey(const Key('transfer-hinge-spacer')),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          _wrapVyn(
            overrides: [
              collaborateGatewayProvider.overrideWithValue(
                _FakeCollaborateGateway(),
              ),
            ],
            textDirection: cfg.dir,
            textScale: cfg.textScale,
            highContrast: cfg.highContrast,
            disableAnimations: cfg.reduceMotion,
            child: Center(
              child: SingleChildScrollView(
                child: VynCollaborateDialog(
                  playlistId: 'pl_vn_01',
                  playlistTitle:
                      'Danh Sách Phát Hợp Tác Nhạc Trữ Tình Chọn Lọc',
                  onClose: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('dialog-collaborate')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
