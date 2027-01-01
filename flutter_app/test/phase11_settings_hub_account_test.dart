import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/library/domain/entities/library_entities.dart';
import 'package:vyn_flutter/features/library/presentation/providers/library_providers.dart';
import 'package:vyn_flutter/features/player/domain/entities/advanced_player_entities.dart';
import 'package:vyn_flutter/features/player/presentation/providers/advanced_player_providers.dart';
import 'package:vyn_flutter/features/settings/data/repositories/local_settings_repository.dart';
import 'package:vyn_flutter/features/settings/domain/entities/settings_preferences.dart';
import 'package:vyn_flutter/features/settings/domain/entities/settings_tab.dart';
import 'package:vyn_flutter/features/settings/domain/repositories/settings_repository.dart';
import 'package:vyn_flutter/features/settings/presentation/providers/settings_providers.dart';
import 'package:vyn_flutter/features/settings/presentation/screens/settings_screen.dart';

import 'support/fake_core_gateway.dart';

class _FlakySettingsRepository implements SettingsRepository {
  SettingsSnapshotEntity stored = LocalSettingsRepository.buildDefaultSnapshot();
  bool shouldFailSave = false;

  @override
  Future<SettingsSnapshotEntity> loadSnapshot() async => stored;

  @override
  Future<SettingsSnapshotEntity> saveSnapshot(
    SettingsSnapshotEntity snapshot,
  ) async {
    await Future<void>.microtask(() {});
    if (shouldFailSave) throw StateError('disk full');
    stored = snapshot;
    return stored;
  }
}

ProviderContainer _container({
  AccountAuthEntitlement entitlement = AccountAuthEntitlement.unconfigured,
  SettingsRepository? repo,
}) {
  final gateway = FakeCoreGateway();
  final c = ProviderContainer(
    overrides: [
      coreGatewayProvider.overrideWithValue(gateway),
      accountOAuthEntitlementProvider.overrideWithValue(entitlement),
      if (repo != null) settingsRepositoryProvider.overrideWithValue(repo),
    ],
  );
  addTearDown(() async {
    c.dispose();
    await gateway.dispose();
  });
  return c;
}

void main() {
  group('Phase 11 [46] SettingsTab catalog (19 variants)', () {
    test('covers all 19 variants, N/A desktop policy, Videos adaptation', () {
      expect(SettingsTabKind.values.length, 19);
      expect(SettingsTabCatalog.all.length, 19);
      expect(
        {for (final s in SettingsTabCatalog.all) s.kind}.length,
        19,
      );

      for (final k in [SettingsTabKind.mini, SettingsTabKind.discord]) {
        final spec = SettingsTabCatalog.of(k);
        expect(spec.isAvailableOnMobile, isFalse);
        expect(spec.group, SettingsCategoryGroup.desktopUnavailable);
        expect(spec.mobilePolicyNote, isNotEmpty);
      }
      final videos = SettingsTabCatalog.of(SettingsTabKind.videos);
      expect(videos.isAvailableOnMobile, isTrue);
      expect(videos.isAdaptedForMobile, isTrue);
      expect(videos.mobilePolicyNote, contains('Song/Video'));
      expect(
        SettingsTabCatalog.all.where((s) => s.isAvailableOnMobile).length,
        17,
      );
    });

    test('every icon resolves and all 10 settings icons are used', () {
      final used = <VynIconId>{};
      for (final s in SettingsTabCatalog.all) {
        final id = VynIconId.fromAssetId(s.iconAssetId);
        expect(id, isNotNull, reason: s.iconAssetId);
        used.add(id!);
      }
      final settingsIcons = VynIconId.values
          .where((i) => i.assetId.startsWith('vyn.settings.'))
          .toSet();
      expect(settingsIcons.length, 10);
      expect(used.containsAll(settingsIcons), isTrue);
    });

    test('search matches category labels AND action button labels', () {
      expect(
        SettingsTabCatalog.filter('sign out').map((s) => s.kind),
        contains(SettingsTabKind.account),
      );
      expect(
        SettingsTabCatalog.filter('Open Cached Library').map((s) => s.kind),
        contains(SettingsTabKind.downloads),
      );
      expect(
        SettingsTabCatalog.filter('Dismiss once').map((s) => s.kind),
        contains(SettingsTabKind.updates),
      );
      expect(SettingsTabCatalog.filter('').length, 19);
      expect(SettingsTabCatalog.filter('zzzz-nothing'), isEmpty);
    });
  });

  group('Phase 11 [46] SettingsController', () {
    test('signed-out default; unconfigured OAuth refuses sign-in honestly',
        () async {
      final c = _container();
      final ctrl = c.read(settingsControllerProvider.notifier);
      expect(c.read(settingsControllerProvider).snapshot.account.isSignedIn,
          isFalse);
      final ok = await ctrl.signIn(
        displayName: 'X',
        handle: '@x',
        accountId: 'acc1',
      );
      expect(ok, isFalse);
      final s = c.read(settingsControllerProvider);
      expect(s.snapshot.account.isSignedIn, isFalse);
      expect(s.errorMessage, contains('not configured'));
      expect(s.snapshot.autoWeeklyBackupEnabled, isFalse);
    });

    test(
        'authorized sign-in/out only touches Account identity; Device-local saves untouched',
        () async {
      final c = _container(
        entitlement: AccountAuthEntitlement.authorizedOfficialOAuth,
      );
      final lib = c.read(libraryControllerProvider.notifier);
      final before = c.read(libraryControllerProvider).snapshot;
      final ctrl = c.read(settingsControllerProvider.notifier);

      expect(
        await ctrl.signIn(
          displayName: 'Studio',
          handle: '@studio',
          accountId: 'acc_1',
        ),
        isTrue,
      );
      var lib1 = c.read(libraryControllerProvider).snapshot;
      expect(lib1.accountIdentity.isSignedIn, isTrue);
      expect(lib1.devicePlaylists, before.devicePlaylists);
      expect(lib1.deviceSavedTracks, before.deviceSavedTracks);
      expect(lib1.accountPlaylists, before.accountPlaylists);

      lib.selectScope(LibraryIdentityScope.account);
      ctrl.requestSignOut();
      expect(c.read(settingsControllerProvider).pendingSignOutConfirmation,
          isTrue);
      // Cancel keeps session.
      ctrl.cancelSignOut();
      expect(c.read(settingsControllerProvider).snapshot.account.isSignedIn,
          isTrue);
      ctrl.requestSignOut();
      await ctrl.confirmSignOut();
      expect(c.read(settingsControllerProvider).snapshot.account.isSignedIn,
          isFalse);
      lib1 = c.read(libraryControllerProvider).snapshot;
      expect(lib1.accountIdentity.isSignedIn, isFalse);
      expect(lib1.devicePlaylists, before.devicePlaylists);
      expect(lib1.deviceSavedTracks, before.deviceSavedTracks);
      expect(c.read(libraryControllerProvider).activeScope,
          LibraryIdentityScope.deviceLocal);
    });

    test('playback prefs persist, clamp, and forward to the live controller',
        () async {
      final c = _container();
      final ctrl = c.read(settingsControllerProvider.notifier);
      await ctrl.setSkipSilence(true);
      await ctrl.setCrossfade(99);
      await ctrl.setDataSaver(true);
      await ctrl.setMeteredQuality(MeteredQualityPolicy.high);
      await ctrl.setKeepScreenOn(true);
      final p = c.read(settingsControllerProvider).snapshot.playback;
      expect(p.skipSilence, isTrue);
      expect(p.crossfadeSeconds, PlaybackSettingsEntity.maxCrossfadeSeconds);
      expect(p.keepScreenOn, isTrue);
      final adv = c.read(advancedPlaybackProvider);
      expect(adv.skipSilence, isTrue);
      expect(adv.crossfadeSeconds, 12);
      expect(adv.meteredDataSaver, isTrue);
      expect(adv.keepScreenOn, isTrue);
      expect(adv.qualityPreference, AudioQualityPreference.high);
    });

    test('consecutive save failures roll back to last persisted snapshot',
        () async {
      final repo = _FlakySettingsRepository();
      final c = _container(repo: repo);
      final ctrl = c.read(settingsControllerProvider.notifier);
      await ctrl.setHideExplicit(true);
      repo.shouldFailSave = true;
      final f1 = ctrl.setSpeedDial(false);
      final f2 = ctrl.setLanguage('vi');
      await f1;
      await f2;
      final s = c.read(settingsControllerProvider);
      expect(s.snapshot.content.hideExplicitContent, isTrue);
      expect(s.snapshot.general.speedDialEnabled, isTrue);
      expect(s.snapshot.general.languageCode, 'system');
      expect(s.errorMessage, contains('Could not save'));
    });

    test('content, general reorder and honest connections', () async {
      final c = _container();
      final ctrl = c.read(settingsControllerProvider.notifier);
      await ctrl.hideTrack('t1');
      await ctrl.hideTrack('t1');
      await ctrl.hideArtist('a1');
      var content = c.read(settingsControllerProvider).snapshot.content;
      expect(content.hiddenTrackIds, ['t1']);
      expect(content.hiddenArtistIds, ['a1']);
      await ctrl.unhideTrack('t1');
      content = c.read(settingsControllerProvider).snapshot.content;
      expect(content.hiddenTrackIds, isEmpty);

      await ctrl.moveHomeSection('moods', -1);
      final order = c
          .read(settingsControllerProvider)
          .snapshot
          .general
          .homeSections
          .map((s) => s.id)
          .toList();
      expect(order, ['listen_again', 'speed_dial', 'moods', 'quick_picks']);
      await ctrl.moveHomeSection('listen_again', -1); // out of range: no-op
      await ctrl.setLanguage('xx'); // unknown: ignored
      expect(
        c.read(settingsControllerProvider).snapshot.general.languageCode,
        'system',
      );

      ctrl.requestConnect(ConnectionServiceKind.lastFm);
      final s = c.read(settingsControllerProvider);
      expect(s.errorMessage, contains('unavailable'));
      expect(s.snapshot.connections.any((e) => e.isConnected), isFalse);

      const policy = ContentSettingsEntity(
        hideExplicitContent: true,
        hiddenTrackIds: ['hidden_track'],
        hiddenArtistIds: ['hidden_artist'],
      );
      expect(policy.hidesTrack('hidden_track'), isTrue);
      expect(policy.hidesTrack('explicit_track', isExplicit: true), isTrue);
      expect(policy.hidesTrack('clean_track'), isFalse);
      expect(policy.hidesArtist('hidden_artist'), isTrue);
      expect(policy.hidesArtist('other_artist'), isFalse);
    });
  });

  group('Phase 11 [46] SettingsScreen UI', () {
    testWidgets(
      '/settings + vyn://settings; phone list->detail; account refusal; 0 rebuilds at 10 Hz; cold-start Back',
      (tester) async {
        expect(
          AppRoutes.normalizeDeepLink(Uri.parse('vyn://settings')),
          AppRoutes.settings,
        );
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final gateway = FakeCoreGateway();
        addTearDown(gateway.dispose);
        final router = createAppRouter(initialLocation: AppRoutes.settings);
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
        expect(find.byKey(const Key('screen-settings')), findsOneWidget);
        // All 19 categories reachable by scrolling; spot-check key ones.
        expect(find.byKey(const Key('settings-tab-account')), findsOneWidget);

        gateway.emitPlayingTrack(
          const TrackEntity(id: 'vyn_local_01', title: 'Midnight Vinyl Study'),
        );
        await tester.pumpAndSettle();

        var rebuilds = 0;
        final prev = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
          if (e.widget is SettingsScreen) rebuilds++;
          prev?.call(e, builtOnce);
        };
        addTearDown(() => debugOnRebuildDirtyWidget = prev);
        for (var i = 1; i <= 20; i++) {
          gateway.emitProgress(5000 + i * 100);
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(rebuilds, 0);
        debugOnRebuildDirtyWidget = prev;

        await tester.tap(find.byKey(const Key('settings-tab-account')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('settings-mobile-back-to-list')),
          findsOneWidget,
        );
        await tester.ensureVisible(
          find.byKey(const Key('settings-account-signin-cookie')),
        );
        await tester.tap(find.byKey(const Key('settings-account-signin-cookie')));
        await tester.pumpAndSettle();
        // Cookie dialog opens; cancelling keeps the honest signed-out state.
        expect(find.text('Sign in with cookie'), findsWidgets);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Signed out'), findsOneWidget);
        expect(find.textContaining('not configured'), findsWidgets);
        expect(find.byKey(const Key('settings-account-signout')), findsNothing);

        await tester.tap(find.byKey(const Key('settings-mobile-back-to-list')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('settings-tab-account')), findsOneWidget);

        // Cold-start safe Back goes Home.
        await tester.tap(find.byKey(const Key('settings-back-button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tab-home')), findsOneWidget);
      },
    );

    testWidgets('search filters by action label and shows honest empty state',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final gateway = FakeCoreGateway();
      addTearDown(gateway.dispose);
      final router = createAppRouter(initialLocation: AppRoutes.settings);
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

      await tester.enterText(
        find.byKey(const Key('settings-search-input')),
        'Open Cached Library',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-tab-downloads')), findsOneWidget);
      expect(find.byKey(const Key('settings-tab-account')), findsNothing);

      await tester.enterText(
        find.byKey(const Key('settings-search-input')),
        'zzzz-nothing',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-search-empty')), findsOneWidget);
    });

    testWidgets(
      'responsive, High Contrast, RTL, Reduce Motion & foldable hinge matrix: zero overflow for all 19 tabs',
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
            label: '844x390 landscape',
            size: const Size(844, 390),
            textScale: 1.0,
            highContrast: false,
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
            label: '744x1133 tablet',
            size: const Size(744, 1133),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [],
          ),
          (
            label: '1366x1024 landscape tablet',
            size: const Size(1366, 1024),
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

        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final cfg in configs) {
          final gateway = FakeCoreGateway();
          final router = createAppRouter(initialLocation: AppRoutes.settings);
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
          expect(tester.takeException(), isNull, reason: cfg.label);

          final container = ProviderScope.containerOf(
            tester.element(find.byType(SettingsScreen)),
          );
          final ctrl = container.read(settingsControllerProvider.notifier);
          for (final kind in SettingsTabKind.values) {
            ctrl.selectTab(kind);
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '${cfg.label} / ${kind.name}',
            );
          }

          if (cfg.features.isNotEmpty) {
            final spacer = find.byKey(const Key('vyn-hinge-spacer'));
            expect(spacer, findsOneWidget);
            final rect = tester.getRect(spacer);
            expect(rect.left, closeTo(408, 0.5));
            expect(rect.width, closeTo(24, 0.5));
            // No settings control crosses the hinge dead-zone.
            for (final k in SettingsTabKind.values) {
              final f = find.byKey(Key('settings-tab-${k.name}'));
              if (f.evaluate().isEmpty) continue;
              final r = tester.getRect(f.first);
              expect(
                r.right <= 408.5 || r.left >= 431.5,
                isTrue,
                reason: 'tab ${k.name} crosses hinge: $r',
              );
            }
          }

          router.dispose();
          await gateway.dispose();
        }
      },
    );
  });
}
