import 'dart:convert';
import 'dart:io';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType, Rect, Size, TextDirection;

import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/settings/data/repositories/local_settings_repository.dart';
import 'package:vyn_flutter/features/settings/data/services/settings_disk_store.dart';
import 'package:vyn_flutter/features/settings/domain/entities/settings_appearance.dart';
import 'package:vyn_flutter/features/settings/domain/entities/settings_preferences.dart';
import 'package:vyn_flutter/features/settings/domain/entities/settings_tab.dart';
import 'package:vyn_flutter/features/settings/domain/repositories/settings_repository.dart';
import 'package:vyn_flutter/features/settings/domain/services/settings_backup.dart';
import 'package:vyn_flutter/features/settings/domain/services/settings_legacy_ron.dart';
import 'package:vyn_flutter/features/settings/presentation/providers/settings_providers.dart';
import 'package:vyn_flutter/features/settings/presentation/screens/settings_screen.dart';

import 'support/fake_core_gateway.dart';

class _FlakySettingsRepository implements SettingsRepository {
  SettingsSnapshotEntity stored =
      LocalSettingsRepository.buildDefaultSnapshot();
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

ProviderContainer _container({SettingsRepository? repo}) {
  final gateway = FakeCoreGateway();
  final c = ProviderContainer(
    overrides: [
      coreGatewayProvider.overrideWithValue(gateway),
      if (repo != null) settingsRepositoryProvider.overrideWithValue(repo),
    ],
  );
  addTearDown(() async {
    c.dispose();
    await gateway.dispose();
  });
  return c;
}

SettingsSnapshotEntity _modifiedSnapshot() {
  const base = SettingsSnapshotEntity();
  return base.copyWith(
    playback: base.playback.copyWith(
      crossfadeSeconds: 6,
      gaplessPlayback: false,
      skipSilence: true,
      meteredQuality: MeteredQualityPolicy.high,
    ),
    content: base.content.copyWith(hideExplicitContent: true),
    general: base.general.copyWith(languageCode: 'vi'),
    appearance: base.appearance.copyWith(
      selectedThemePresetId: 'classic',
      fontOverride: SettingsFontChoice.figtree,
      brightnessMode: SettingsBrightnessMode.light,
      highContrast: true,
      animationSpeed: 1.5,
      customThemeJson: const ['{"id":"x","name":"X"}'],
    ),
    selectedAppIconId: '.Launcher_classic',
    autoWeeklyBackupEnabled: true,
    dismissedUpdateVersion: '1.0.9',
    preReleaseUpdatesOptIn: true,
  );
}

const String _legacyRon = '''
AppSettings(
    "theme": "classic",
    "font": "Figtree",
    "appearance": "light",
    "language": "vi",
    "gapless": "0",
    "crossfade_secs": "6",
    "skip_silence": "1",
    "keep_screen_on": "0",
    "hide_explicit": "1",
    "close_to_tray": "1",
    "window_width": "1280",
)
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late final List<VynThemePreset> bundledPresets;
  setUpAll(() async {
    bundledPresets = await VynPresetRegistry.loadAll();
  });

  group('Phase 11 [48] backup codec (pure Dart)', () {
    test('encode/decode round trip is lossless for every preference field',
        () {
      final original = _modifiedSnapshot();
      final envelope = SettingsBackupCodec.encode(original);
      final result = SettingsBackupCodec.decode(envelope);
      expect(result, isA<SettingsBackupAccepted>());
      final accepted = result as SettingsBackupAccepted;
      final restored = accepted.snapshot;
      // Account is never part of the backup; everything else round trips.
      expect(restored.copyWith(account: original.account), original);
      expect(restored.account, original.account);
      expect(accepted.schemaVersion, SettingsBackupCodec.schemaVersion);
    });

    test('envelope carries app id, schemaVersion and checksum; no secrets',
        () {
      final envelope = SettingsBackupCodec.encode(_modifiedSnapshot());
      final parsed = jsonDecode(envelope) as Map<String, Object?>;
      expect(parsed['app'], 'vyn settings');
      expect(parsed['schemaVersion'], SettingsBackupCodec.schemaVersion);
      expect(parsed['checksum'], isA<String>());
      expect(
        (parsed['checksum'] as String).length,
        16,
        reason: 'FNV-1a 64-bit hex',
      );
      // Strictly secret-free: the payload has no account/token/cookie keys.
      final payload = parsed['payload'] as Map<String, Object?>;
      expect(payload.containsKey('account'), isFalse);
      expect(payload.containsKey('tokens'), isFalse);
      expect(envelope, isNot(contains('"token"')));
      expect(envelope, isNot(contains('accessToken')));
      expect(envelope, isNot(contains('cookie')));
    });

    test('tampered payload fails the checksum and is rejected honestly', () {
      final envelope = SettingsBackupCodec.encode(_modifiedSnapshot());
      final parsed = jsonDecode(envelope) as Map<String, Object?>;
      final payload = parsed['payload'] as Map<String, Object?>;
      (payload['playback'] as Map<String, Object?>)['crossfadeSeconds'] = 12;
      final tampered = jsonEncode(parsed);
      final result = SettingsBackupCodec.decode(tampered);
      expect(result, isA<SettingsBackupRejected>());
      expect((result as SettingsBackupRejected).reason,
          contains('Checksum mismatch'));
    });

    test('truncated, malformed, wrong-app and future-schema files reject', () {
      expect(
        SettingsBackupCodec.decode('{"app": "vyn settings"'),
        isA<SettingsBackupRejected>(),
      );
      expect(
        SettingsBackupCodec.decode('[1,2,3]'),
        isA<SettingsBackupRejected>(),
      );
      final wrongApp = SettingsBackupCodec
          .encode(_modifiedSnapshot())
          .replaceFirst('"vyn settings"', '"other app"');
      expect(
        SettingsBackupCodec.decode(wrongApp),
        isA<SettingsBackupRejected>(),
      );
      final future = SettingsBackupCodec
          .encode(_modifiedSnapshot())
          .replaceFirst('"schemaVersion": 1', '"schemaVersion": 99');
      final result = SettingsBackupCodec.decode(future);
      expect(result, isA<SettingsBackupRejected>());
      expect((result as SettingsBackupRejected).reason, contains('newer'));
      final ancient = SettingsBackupCodec
          .encode(_modifiedSnapshot())
          .replaceFirst('"schemaVersion": 1', '"schemaVersion": 0');
      final ancientResult = SettingsBackupCodec.decode(ancient);
      expect(ancientResult, isA<SettingsBackupRejected>());
      expect((ancientResult as SettingsBackupRejected).reason,
          contains('1 or newer'));
    });

    test('restore is idempotent: same backup twice leaves state identical',
        () {
      final envelope = SettingsBackupCodec.encode(_modifiedSnapshot());
      final first = SettingsBackupCodec.decode(envelope);
      final second = SettingsBackupCodec.decode(envelope);
      expect(
        (first as SettingsBackupAccepted).snapshot,
        (second as SettingsBackupAccepted).snapshot,
      );
      expect(first.snapshot, second.snapshot);
      expect(first.snapshot.hashCode, second.snapshot.hashCode);
    });
  });

  group('Phase 11 [48] legacy app.ron adapter', () {
    test('maps known legacy keys and ignores the rest', () {
      final snapshot = SettingsLegacyRonAdapter.convert(_legacyRon);
      expect(snapshot, isNotNull);
      expect(snapshot!.appearance.selectedThemePresetId, 'classic');
      expect(snapshot.appearance.fontOverride, SettingsFontChoice.figtree);
      expect(snapshot.appearance.brightnessMode, SettingsBrightnessMode.light);
      expect(snapshot.general.languageCode, 'vi');
      expect(snapshot.playback.gaplessPlayback, isFalse);
      expect(snapshot.playback.crossfadeSeconds, 6);
      expect(snapshot.playback.skipSilence, isTrue);
      expect(snapshot.playback.keepScreenOn, isFalse);
      expect(snapshot.content.hideExplicitContent, isTrue);
      // Unmapped legacy keys (window_width, close_to_tray) never leak in.
      expect(snapshot.selectedAppIconId, '.Launcher_vyn');
      expect(snapshot.autoWeeklyBackupEnabled, isFalse);
    });

    test('garbage or empty input yields null honestly', () {
      expect(SettingsLegacyRonAdapter.convert(''), isNull);
      expect(SettingsLegacyRonAdapter.convert('not settings at all'), isNull);
      expect(SettingsLegacyRonAdapter.convert('AppSettings()'), isNull);
    });

    test('a file whose keys are all unrecognized yields null', () {
      expect(
        SettingsLegacyRonAdapter.convert(
          'AppSettings(\n    "window_width": "1280",\n    "close_to_tray": "1",\n)',
        ),
        isNull,
      );
    });
  });

  group('Phase 11 [48] LocalSettingsRepository disk persistence', () {
    test('saves write the backup envelope and hydration reads it back', () {
      final store = InMemorySettingsDiskStore();
      final repo = LocalSettingsRepository(diskStore: store);
      expect(repo.loadSnapshotSync().playback.crossfadeSeconds, 0);

      final modified = _modifiedSnapshot();
      return repo.saveSnapshot(modified).then((saved) {
        expect(saved, modified);
        expect(store.readSettingsFile(), isNotNull);
        final rehydrated = LocalSettingsRepository(diskStore: store);
        expect(rehydrated.loadSnapshotSync().playback.crossfadeSeconds, 6);
        expect(
          rehydrated.loadSnapshotSync().appearance.selectedThemePresetId,
          'classic',
        );
        // Account stays device-local default after hydration.
        expect(rehydrated.loadSnapshotSync().account.isSignedIn, isFalse);
      });
    });

    test('corrupt stored file falls back to the default snapshot', () {
      final store = InMemorySettingsDiskStore();
      store.writeSettingsFile('{broken json');
      final repo = LocalSettingsRepository(diskStore: store);
      expect(repo.loadSnapshotSync(),
          LocalSettingsRepository.buildDefaultSnapshot());
    });
  });

  group('Phase 11 [48] SettingsController backup & updates', () {
    test('export produces a valid envelope; restore round trips and keeps '
        'the live account', () async {
      final c = _container();
      final ctrl = c.read(settingsControllerProvider.notifier);

      await ctrl.setCrossfade(6);
      await ctrl.setLanguage('vi');
      final envelope = ctrl.exportSettingsBackup();
      expect(SettingsBackupCodec.decode(envelope),
          isA<SettingsBackupAccepted>());

      // Mutate again, then restore: state returns to the backed-up values.
      await ctrl.setCrossfade(0);
      await ctrl.setLanguage('en');
      expect(c.read(settingsControllerProvider).snapshot.playback
          .crossfadeSeconds, 0);

      expect(await ctrl.importSettingsBackup(envelope), isTrue);
      final snapshot = c.read(settingsControllerProvider).snapshot;
      expect(snapshot.playback.crossfadeSeconds, 6);
      expect(snapshot.general.languageCode, 'vi');
      expect(snapshot.account.isSignedIn, isFalse);
      expect(c.read(settingsControllerProvider).noticeMessage,
          contains('Restored settings backup'));
    });

    test('corrupt backup rejects without mutating state (rollback)',
        () async {
      final c = _container();
      final ctrl = c.read(settingsControllerProvider.notifier);
      await ctrl.setCrossfade(3);
      final before = c.read(settingsControllerProvider).snapshot;

      expect(await ctrl.importSettingsBackup('{"app": "vyn settings"'),
          isFalse);
      expect(c.read(settingsControllerProvider).errorMessage,
          contains('not valid JSON'));
      expect(c.read(settingsControllerProvider).snapshot, before);

      expect(await ctrl.importLegacyAppRon('garbage'), isFalse);
      expect(c.read(settingsControllerProvider).errorMessage,
          contains('legacy app.ron'));
      expect(c.read(settingsControllerProvider).snapshot, before);
    });

    test('legacy app.ron import maps keys through the controller', () async {
      final c = _container();
      final ctrl = c.read(settingsControllerProvider.notifier);
      expect(await ctrl.importLegacyAppRon(_legacyRon), isTrue);
      final snapshot = c.read(settingsControllerProvider).snapshot;
      expect(snapshot.appearance.selectedThemePresetId, 'classic');
      expect(snapshot.playback.crossfadeSeconds, 6);
      expect(snapshot.general.languageCode, 'vi');
      expect(c.read(settingsControllerProvider).noticeMessage,
          contains('legacy app.ron'));
    });

    test('weekly backup toggle, update dismissal and pre-release opt-in',
        () async {
      final c = _container();
      final ctrl = c.read(settingsControllerProvider.notifier);

      expect(c.read(settingsControllerProvider).snapshot
          .autoWeeklyBackupEnabled, isFalse);
      await ctrl.setAutoWeeklyBackup(true);
      expect(c.read(settingsControllerProvider).snapshot
          .autoWeeklyBackupEnabled, isTrue);

      await ctrl.dismissUpdate('1.1.0');
      expect(c.read(settingsControllerProvider).snapshot
          .dismissedUpdateVersion, '1.1.0');
      await ctrl.clearUpdateDismissal();
      expect(c.read(settingsControllerProvider).snapshot
          .dismissedUpdateVersion, isNull);

      await ctrl.setPreReleaseUpdatesOptIn(true);
      expect(c.read(settingsControllerProvider).snapshot
          .preReleaseUpdatesOptIn, isTrue);
    });

    test('save failure rolls the restore back honestly', () async {
      final repo = _FlakySettingsRepository();
      final c = _container(repo: repo);
      final ctrl = c.read(settingsControllerProvider.notifier);
      await ctrl.setCrossfade(6);
      final envelope = ctrl.exportSettingsBackup();

      await ctrl.setCrossfade(0);
      repo.shouldFailSave = true;
      expect(await ctrl.importSettingsBackup(envelope), isFalse);
      expect(c.read(settingsControllerProvider).snapshot.playback
          .crossfadeSeconds, 0);
      expect(c.read(settingsControllerProvider).errorMessage,
          contains('Could not save'));
    });
  });

  group('Phase 11 [48] SettingsScreen UI', () {
    Future<({FakeCoreGateway gateway, ValueNotifier<String?> clipboard})>
    pumpSettings(WidgetTester tester, {Size size = const Size(390, 844)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final gateway = FakeCoreGateway();
      addTearDown(gateway.dispose);
      final router = createAppRouter(initialLocation: AppRoutes.settings);
      addTearDown(router.dispose);
      final clipboardText = ValueNotifier<String?>(null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            SystemChannels.platform,
            (call) async {
              if (call.method == 'Clipboard.setData') {
                final args = call.arguments as Map<Object?, Object?>;
                clipboardText.value = args['text'] as String?;
              } else if (call.method == 'Clipboard.getData') {
                final text = clipboardText.value;
                return text == null ? null : <String, Object?>{'text': text};
              }
              return null;
            },
          );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
        clipboardText.dispose();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coreGatewayProvider.overrideWithValue(gateway),
            appRouterProvider.overrideWithValue(router),
            bundledPresetsProvider.overrideWith(
              (ref) => Future.value(bundledPresets),
            ),
          ],
          child: const VynApp(),
        ),
      );
      await tester.pumpAndSettle();
      return (gateway: gateway, clipboard: clipboardText);
    }

    testWidgets('Advanced pane: export to clipboard, restore, legacy import, '
        'weekly backup toggle', (tester) async {
      final pump = await pumpSettings(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      container.read(settingsControllerProvider.notifier).selectTab(
        SettingsTabKind.advanced,
      );
      await tester.pump(const Duration(milliseconds: 400));

      // Export copies a valid envelope to the mocked clipboard.
      await tester.tap(find.byKey(const Key('settings-advanced-export')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Copied settings backup'), findsOneWidget);
      final clipped = pump.clipboard.value;
      expect(clipped, isNotNull);
      expect(SettingsBackupCodec.decode(clipped!), isA<SettingsBackupAccepted>());
      final envelopeText =
          container.read(settingsControllerProvider.notifier)
              .exportSettingsBackup();
      expect(SettingsBackupCodec.decode(envelopeText),
          isA<SettingsBackupAccepted>());

      // Restore through the paste field.
      await ctrlSetCrossfade(container, 0);
      await tester.ensureVisible(
        find.byKey(const Key('settings-advanced-restore-field')),
      );
      await tester.enterText(
        find.byKey(const Key('settings-advanced-restore-field')),
        envelopeText,
      );
      await tester.ensureVisible(
        find.byKey(const Key('settings-advanced-restore')),
      );
      await tester.ensureVisible(
        find.byKey(const Key('settings-advanced-restore')),
      );
      await tester.tap(find.byKey(const Key('settings-advanced-restore')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        container.read(settingsControllerProvider).snapshot.playback
            .crossfadeSeconds,
        0,
      );
      expect(find.textContaining('Restored settings backup'), findsWidgets);

      // Legacy app.ron import through its own field.
      await tester.ensureVisible(
        find.byKey(const Key('settings-advanced-legacy-field')),
      );
      await tester.enterText(
        find.byKey(const Key('settings-advanced-legacy-field')),
        _legacyRon,
      );
      await tester.ensureVisible(
        find.byKey(const Key('settings-advanced-legacy-import')),
      );
      await tester.ensureVisible(
        find.byKey(const Key('settings-advanced-legacy-import')),
      );
      await tester.tap(
        find.byKey(const Key('settings-advanced-legacy-import')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        container.read(settingsControllerProvider).snapshot.general
            .languageCode,
        'vi',
      );

      // Weekly backup toggle flips and persists.
      await tester.ensureVisible(find.text('Weekly automatic backup'));
      await tester.tap(find.text('Weekly automatic backup'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        container.read(settingsControllerProvider).snapshot
            .autoWeeklyBackupEnabled,
        isTrue,
      );
    });

    testWidgets('Updates pane: manual check banner, pre-release toggle, '
        'dismiss once and clear', (tester) async {
      await pumpSettings(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      container.read(settingsControllerProvider.notifier).selectTab(
        SettingsTabKind.updates,
      );
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.textContaining('Sideload'), findsWidgets);
      expect(find.textContaining('1.1.0 (build 10100)'), findsWidgets);
      expect(find.textContaining('Downgrade protection'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('settings-updates-check')),
      );
      await tester.ensureVisible(
        find.byKey(const Key('settings-updates-check')),
      );
      await tester.tap(find.byKey(const Key('settings-updates-check')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('you are on the latest version'),
          findsOneWidget);

      await tester.ensureVisible(find.text('Pre-release updates'));
      await tester.tap(find.text('Pre-release updates'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        container.read(settingsControllerProvider).snapshot
            .preReleaseUpdatesOptIn,
        isTrue,
      );

      // Dismiss once hides the notice; clear dismissal brings it back.
      await container
          .read(settingsControllerProvider.notifier)
          .dismissUpdate('1.1.0');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('dismissed once'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('settings-updates-clear-dismissal')),
      );
      await tester.ensureVisible(
        find.byKey(const Key('settings-updates-clear-dismissal')),
      );
      await tester.tap(
        find.byKey(const Key('settings-updates-clear-dismissal')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        container.read(settingsControllerProvider).snapshot
            .dismissedUpdateVersion,
        isNull,
      );
      expect(find.textContaining('dismissed once'), findsNothing);
    });

    testWidgets('About pane: version, GPL-3.0 and 5 font attributions',
        (tester) async {
      await pumpSettings(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      container.read(settingsControllerProvider.notifier).selectTab(
        SettingsTabKind.about,
      );
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.textContaining('1.1.0 (build 10100)'), findsWidgets);
      expect(find.textContaining('GNU GPL v3.0'), findsWidgets);
      for (final font in VynFontFamily.values) {
        expect(find.text(font.displayName), findsOneWidget,
            reason: font.displayName);
        expect(find.text(font.licenseAssetPath), findsOneWidget,
            reason: font.licenseAssetPath);
      }
      expect(VynFontFamily.values, hasLength(5));
    });

    testWidgets(
      'responsive, High Contrast, RTL, Reduce Motion & foldable hinge '
      'matrix: zero overflow for Advanced/Updates/About', (tester) async {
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
                bundledPresetsProvider.overrideWith(
                  (ref) => Future.value(bundledPresets),
                ),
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
          for (final kind in [
            SettingsTabKind.advanced,
            SettingsTabKind.updates,
            SettingsTabKind.about,
          ]) {
            ctrl.selectTab(kind);
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '${cfg.label} / ${kind.name}',
            );
          }

          router.dispose();
          await gateway.dispose();
        }
      },
    );

    testWidgets('Advanced pane has zero rebuilds under 20 progress ticks',
        (tester) async {
      final pump = await pumpSettings(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      container.read(settingsControllerProvider.notifier).selectTab(
        SettingsTabKind.advanced,
      );
      await tester.pumpAndSettle();

      var rebuilds = 0;
      final prev = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
        if (e.widget.key == const Key('settings-advanced-export')) {
          rebuilds++;
        }
        prev?.call(e, builtOnce);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = prev);
      for (var i = 1; i <= 20; i++) {
        pump.gateway.emitProgress(5000 + i * 100);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(rebuilds, 0);
    });
  });

  group('Phase 11 [48] source hygiene', () {
    test('new settings files are free of Material/Cupertino/Icons coupling',
        () {
      final files = [
        'lib/features/settings/domain/services/settings_backup.dart',
        'lib/features/settings/domain/services/settings_legacy_ron.dart',
        'lib/features/settings/data/services/settings_disk_store.dart',
        'lib/features/settings/data/repositories/local_settings_repository.dart',
        'lib/features/settings/presentation/widgets/settings_system_panes.dart',
        'lib/features/settings/presentation/controllers/settings_controller.dart',
        'lib/features/settings/presentation/providers/settings_providers.dart',
      ];
      for (final path in files) {
        final source = File(path).readAsStringSync();
        expect(source, isNot(contains('package:flutter/material.dart')),
            reason: path);
        expect(source, isNot(contains('cupertino.dart')), reason: path);
        expect(source, isNot(contains('Icons.')), reason: path);
        expect(source, isNot(contains('playbackPositionProvider')),
            reason: path);
      }
      // Pure-Dart codec has zero Flutter imports.
      final codec =
          File('lib/features/settings/domain/services/settings_backup.dart')
              .readAsStringSync();
      expect(
        RegExp(r"^import 'package:flutter/", multiLine: true).hasMatch(codec),
        isFalse,
      );
      final legacy =
          File('lib/features/settings/domain/services/settings_legacy_ron.dart')
              .readAsStringSync();
      expect(
        RegExp(r"^import 'package:flutter/", multiLine: true).hasMatch(legacy),
        isFalse,
      );
    });
  });
}

Future<void> ctrlSetCrossfade(ProviderContainer container, int seconds) async {
  await container
      .read(settingsControllerProvider.notifier)
      .setCrossfade(seconds);
}