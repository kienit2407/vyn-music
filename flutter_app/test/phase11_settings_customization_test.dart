import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/settings/data/repositories/local_settings_repository.dart';
import 'package:vyn_flutter/features/settings/data/services/app_icon_platform_bridge.dart';
import 'package:vyn_flutter/features/settings/domain/entities/settings_appearance.dart';
import 'package:vyn_flutter/features/settings/domain/entities/settings_preferences.dart';
import 'package:vyn_flutter/features/settings/domain/entities/settings_tab.dart';
import 'package:vyn_flutter/features/settings/domain/repositories/settings_repository.dart';
import 'package:vyn_flutter/features/settings/presentation/controllers/theme_library.dart';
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

class _FakeAppIconBridge implements AppIconPlatformBridge {
  _FakeAppIconBridge([this.status = AppIconApplyStatus.applied]);

  AppIconApplyStatus status;
  final List<String> applied = [];

  @override
  Future<AppIconApplyStatus> apply(AppIconOptionEntity option) async {
    applied.add(option.id);
    return status;
  }
}

ProviderContainer _container({
  SettingsRepository? repo,
  AppIconPlatformBridge? bridge,
}) {
  final gateway = FakeCoreGateway();
  final c = ProviderContainer(
    overrides: [
      coreGatewayProvider.overrideWithValue(gateway),
      if (repo != null) settingsRepositoryProvider.overrideWithValue(repo),
      if (bridge != null)
        appIconPlatformBridgeProvider.overrideWithValue(bridge),
    ],
  );
  addTearDown(() async {
    c.dispose();
    await gateway.dispose();
  });
  return c;
}

const String _customThemeJson =
    '{"id":"midnight-ember","name":"Midnight Ember",'
    '"creators":["vyn"],"blurb":"Warm ember on deep night.",'
    '"source":"community","accent":"#ff7a1a",'
    '"community":{"stars":4,"tags":["warm","dark"]},'
    '"background":{"mode":"solid","solid":"#120a04"}}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Preload the 30 bundled presets in the real async zone: setUpAll runs
  // outside the fake-async zone of testWidgets, so asset I/O completes.
  // Widget tests inject them via a bundledPresetsProvider override instead
  // of awaiting real asset loads inside FakeAsync (which would deadlock).
  late final List<VynThemePreset> bundledPresets;
  setUpAll(() async {
    bundledPresets = await VynPresetRegistry.loadAll();
  });

  group('Phase 11 [47] pure Dart appearance & theme library', () {
    test('AppearanceSettingsEntity defaults, clamps, and equality', () {
      const a = AppearanceSettingsEntity();
      expect(a.selectedThemePresetId, 'ytm-rs');
      expect(a.fontOverride, isNull);
      expect(a.brightnessMode, SettingsBrightnessMode.dark);
      expect(a.animationSpeed, 1.0);
      expect(a.appFontScale, 1.0);
      expect(a.customThemeJson, isEmpty);

      final b = a.copyWith(animationSpeed: 99, appFontScale: 0.1);
      expect(b.animationSpeed, AppearanceSettingsEntity.maxAnimationSpeed);
      expect(b.appFontScale, AppearanceSettingsEntity.minAppFontScale);
      final c = a.copyWith(animationSpeed: double.nan);
      expect(c.animationSpeed, 1.0);
      expect(a.copyWith(), equals(a));
      expect(a.hashCode, a.copyWith().hashCode);
    });

    test('AppIconCatalog covers 14 identities with stable alias naming', () {
      expect(AppIconCatalog.all.length, 14);
      expect(AppIconCatalog.all.first.id, 'vyn');
      expect(AppIconCatalog.all.first.isPrimary, isTrue);
      expect(AppIconCatalog.iosAlternates.length, 13);
      expect(AppIconCatalog.iosAlternates.every((o) => !o.isPrimary), isTrue);
      for (final option in AppIconCatalog.all) {
        expect(option.androidAlias, '.Launcher_${option.id}');
        expect(option.assetPath, 'assets/app_icons/${option.id}.png');
        expect(
          option.iosAlternateName,
          option.isPrimary ? isNull : option.id,
        );
      }
      // Normalization of persisted ids.
      expect(AppIconCatalog.byId('.Launcher_classic')?.id, 'classic');
      expect(AppIconCatalog.byId('retro_meter')?.id, 'retro_meter');
      expect(AppIconCatalog.byId('zzz'), isNull);
      expect(AppIconCatalog.resolve('zzz').id, 'vyn');
      expect(AppIconCatalog.toPersistedId('gear'), '.Launcher_gear');
    });

    test('ThemeLibrary validates imports losslessly and rejects bad input',
        () {
      final accepted = ThemeLibrary.validateImport(_customThemeJson);
      expect(accepted.isAccepted, isTrue);
      expect(accepted.preset!.id, 'midnight-ember');
      // Unknown/community fields survive the canonical round trip.
      final decoded = jsonDecode(accepted.canonicalJson!) as Map<String, dynamic>;
      expect(decoded['community'], {'stars': 4, 'tags': ['warm', 'dark']});
      expect(decoded['accent'], '#ff7a1a');

      expect(ThemeLibrary.validateImport('').isAccepted, isFalse);
      expect(ThemeLibrary.validateImport('not json').isAccepted, isFalse);
      expect(ThemeLibrary.validateImport('[1,2]').isAccepted, isFalse);
      expect(
        ThemeLibrary.validateImport('{"name":"No id"}').error,
        contains('"id"'),
      );
      expect(
        ThemeLibrary.validateImport('{"id":"x"}').error,
        contains('"name"'),
      );
      expect(
        ThemeLibrary.validateImport(
          '{"id":"classic","name":"Shadow"}',
        ).error,
        contains('bundled'),
      );
      expect(
        ThemeLibrary.validateImport(
          '{"id":"bad id!","name":"X"}',
        ).error,
        contains('letters'),
      );
    });

    test('customPresets skips invalid, bundled-shadowing, and duplicates', () {
      final presets = ThemeLibrary.customPresets([
        _customThemeJson,
        'garbage',
        '{"id":"classic","name":"Shadow"}',
        _customThemeJson,
      ]);
      expect(presets.length, 1);
      expect(presets.single.id, 'midnight-ember');

      final combined = ThemeLibrary.combined(
        bundled: [VynThemePreset.fallbackDefault],
        customThemeJson: [_customThemeJson],
      );
      expect(combined.length, 2);
      expect(
        ThemeLibrary.resolve(
          'midnight-ember',
          bundled: [VynThemePreset.fallbackDefault],
          customThemeJson: [_customThemeJson],
        ).name,
        'Midnight Ember',
      );
      expect(
        ThemeLibrary.exportJson(
          'midnight-ember',
          bundled: [VynThemePreset.fallbackDefault],
          customThemeJson: [_customThemeJson],
        ),
        isNotNull,
      );
    });
  });

  group('Phase 11 [47] SettingsController appearance & themes', () {
    test('theme preset selection persists and applies live', () async {
      final c = _container();
      final ctrl = c.read(settingsControllerProvider.notifier);
      await c.read(bundledPresetsProvider.future);
      await ctrl.setThemePreset('classic');
      expect(
        c.read(settingsControllerProvider).snapshot.appearance
            .selectedThemePresetId,
        'classic',
      );
      expect(c.read(themePreferencesProvider).presetId, 'classic');
      expect(c.read(activeThemeProvider).preset.id, 'classic');

      // Unknown id is rejected honestly without mutating state.
      await ctrl.setThemePreset('nope');
      expect(c.read(settingsControllerProvider).errorMessage, contains('nope'));
      expect(
        c.read(settingsControllerProvider).snapshot.appearance
            .selectedThemePresetId,
        'classic',
      );
    });

    test('custom theme import is lossless, editable, and deletable',
        () async {
      final c = _container();
      final ctrl = c.read(settingsControllerProvider.notifier);

      expect(await ctrl.importCustomTheme(_customThemeJson), isTrue);
      var appearance = c.read(settingsControllerProvider).snapshot.appearance;
      expect(appearance.customThemeJson.length, 1);
      expect(appearance.selectedThemePresetId, 'midnight-ember');
      // Raw payload preserved byte-for-byte including unknown fields.
      final stored =
          jsonDecode(appearance.customThemeJson.single) as Map<String, dynamic>;
      expect(stored['community'], {'stars': 4, 'tags': ['warm', 'dark']});
      // Live theme prefs receive the parsed custom preset.
      expect(c.read(themePreferencesProvider).customPresets.length, 1);
      expect(c.read(activeThemeProvider).preset.id, 'midnight-ember');

      // Editing the same custom id replaces it without duplicating.
      final edited = _customThemeJson.replaceFirst(
        '"name":"Midnight Ember"',
        '"name":"Midnight Ember XL"',
      );
      expect(await ctrl.importCustomTheme(edited), isTrue);
      appearance = c.read(settingsControllerProvider).snapshot.appearance;
      expect(appearance.customThemeJson.length, 1);
      expect(
        jsonDecode(appearance.customThemeJson.single)['name'],
        'Midnight Ember XL',
      );

      // Deleting the active custom theme falls back to ytm-rs.
      expect(await ctrl.deleteCustomTheme('midnight-ember'), isTrue);
      appearance = c.read(settingsControllerProvider).snapshot.appearance;
      expect(appearance.customThemeJson, isEmpty);
      expect(appearance.selectedThemePresetId, 'ytm-rs');
      expect(c.read(themePreferencesProvider).customPresets, isEmpty);
      expect(await ctrl.deleteCustomTheme('midnight-ember'), isFalse);
    });

    test('invalid imports and save failures never mutate appearance',
        () async {
      final repo = _FlakySettingsRepository();
      final c = _container(repo: repo);
      final ctrl = c.read(settingsControllerProvider.notifier);

      expect(await ctrl.importCustomTheme('broken{'), isFalse);
      expect(c.read(settingsControllerProvider).errorMessage, isNotNull);
      expect(
        c.read(settingsControllerProvider).snapshot.appearance.customThemeJson,
        isEmpty,
      );

      repo.shouldFailSave = true;
      expect(await ctrl.importCustomTheme(_customThemeJson), isFalse);
      expect(
        c.read(settingsControllerProvider).errorMessage,
        contains('Could not save'),
      );
      expect(
        c.read(settingsControllerProvider).snapshot.appearance.customThemeJson,
        isEmpty,
      );
      expect(c.read(themePreferencesProvider).customPresets, isEmpty);
    });

    test('fonts, brightness, toggles, speed and scale apply live', () async {
      final c = _container();
      final ctrl = c.read(settingsControllerProvider.notifier);

      await ctrl.setFontOverride(SettingsFontChoice.dmSans);
      expect(c.read(themePreferencesProvider).fontOverride,
          VynFontFamily.dmSans);
      expect(c.read(activeThemeProvider).typography.fontFamily,
          VynFontFamily.dmSans);
      await ctrl.setFontOverride(null);
      expect(c.read(themePreferencesProvider).fontOverride, isNull);

      await ctrl.setBrightnessMode(SettingsBrightnessMode.light);
      expect(c.read(themePreferencesProvider).brightnessOverride, Brightness.light);
      expect(c.read(activeThemeProvider).brightness, Brightness.light);

      await ctrl.setHighContrast(true);
      await ctrl.setReduceMotion(true);
      await ctrl.setReducedTransparency(true);
      final prefs = c.read(themePreferencesProvider);
      expect(prefs.highContrast, isTrue);
      expect(prefs.reduceMotion, isTrue);
      expect(prefs.reducedTransparency, isTrue);
      expect(c.read(activeThemeProvider).highContrast, isTrue);

      await ctrl.setAnimationSpeed(5);
      expect(c.read(themePreferencesProvider).animationSpeed, 2.0);
      await ctrl.setAppFontScale(3);
      expect(c.read(themePreferencesProvider).appFontScale, 1.5);
      await ctrl.setAppFontScale(1.15);
      expect(c.read(themePreferencesProvider).appFontScale, 1.15);
    });

    test('Now Playing appearance toggles persist', () async {
      final c = _container();
      final ctrl = c.read(settingsControllerProvider.notifier);
      await ctrl.setWrapLongTitles(false);
      await ctrl.setCompactDensity(true);
      final np = c.read(settingsControllerProvider).snapshot
          .nowPlayingAppearance;
      expect(np.wrapLongTitles, isFalse);
      expect(np.compactDensity, isTrue);
    });
  });

  group('Phase 11 [47] SettingsController app icon', () {
    test('successful apply persists the alias and notifies', () async {
      final bridge = _FakeAppIconBridge();
      final c = _container(bridge: bridge);
      final ctrl = c.read(settingsControllerProvider.notifier);
      expect(await ctrl.applyAppIcon('classic'), isTrue);
      expect(
        c.read(settingsControllerProvider).snapshot.selectedAppIconId,
        '.Launcher_classic',
      );
      expect(bridge.applied, ['classic']);
      expect(c.read(settingsControllerProvider).noticeMessage,
          contains('Home Screen icon changed'));
    });

    test('same icon is a no-op notice without touching the platform', () async {
      final bridge = _FakeAppIconBridge();
      final c = _container(bridge: bridge);
      final ctrl = c.read(settingsControllerProvider.notifier);
      expect(await ctrl.applyAppIcon('vyn'), isTrue);
      expect(bridge.applied, isEmpty);
      expect(c.read(settingsControllerProvider).noticeMessage,
          contains('already the active'));
    });

    test('unsupported host rolls the persisted selection back', () async {
      final bridge = _FakeAppIconBridge(AppIconApplyStatus.unsupported);
      final c = _container(bridge: bridge);
      final ctrl = c.read(settingsControllerProvider.notifier);
      expect(await ctrl.applyAppIcon('gear'), isFalse);
      expect(
        c.read(settingsControllerProvider).snapshot.selectedAppIconId,
        '.Launcher_vyn',
      );
      expect(c.read(settingsControllerProvider).errorMessage,
          contains('not supported'));
    });

    test('native failure rolls back and explains honestly', () async {
      final bridge = _FakeAppIconBridge(AppIconApplyStatus.failed);
      final c = _container(bridge: bridge);
      final ctrl = c.read(settingsControllerProvider.notifier);
      expect(await ctrl.applyAppIcon('retro_tape'), isFalse);
      expect(
        c.read(settingsControllerProvider).snapshot.selectedAppIconId,
        '.Launcher_vyn',
      );
      expect(c.read(settingsControllerProvider).errorMessage,
          contains('Could not change'));
    });

    test('unknown id and thrown bridge errors are handled', () async {
      final c = _container(bridge: _FakeAppIconBridge());
      final ctrl = c.read(settingsControllerProvider.notifier);
      expect(await ctrl.applyAppIcon('zzz'), isFalse);
      expect(c.read(settingsControllerProvider).errorMessage,
          contains('Unknown app icon'));

      final throwing = _ThrowingAppIconBridge();
      final c2 = _container(bridge: throwing);
      expect(
        await c2.read(settingsControllerProvider.notifier)
            .applyAppIcon('wave'),
        isFalse,
      );
      expect(
        c2.read(settingsControllerProvider).snapshot.selectedAppIconId,
        '.Launcher_vyn',
      );
    });
  });

  group('Phase 11 [47] MethodChannel bridge mapping', () {
    test('maps channel results to apply statuses', () async {
      const channel = MethodChannel('vyn/app_icon');
      const bridge = MethodChannelAppIconBridge(channel: channel);
      final binding = TestDefaultBinaryMessengerBinding.instance
          .defaultBinaryMessenger;

      binding.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'setIcon');
        final args = call.arguments as Map<Object?, Object?>;
        expect(args['id'], 'gear');
        expect(args['androidAlias'], '.Launcher_gear');
        expect(args['iosAlternateName'], 'gear');
        return true;
      });
      expect(
        await bridge.apply(AppIconCatalog.resolve('gear')),
        AppIconApplyStatus.applied,
      );

      binding.setMockMethodCallHandler(channel, (call) async => false);
      expect(
        await bridge.apply(AppIconCatalog.resolve('gear')),
        AppIconApplyStatus.failed,
      );

      binding.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'UNSUPPORTED');
      });
      expect(
        await bridge.apply(AppIconCatalog.resolve('gear')),
        AppIconApplyStatus.unsupported,
      );

      binding.setMockMethodCallHandler(channel, (call) async {
        throw MissingPluginException();
      });
      expect(
        await bridge.apply(AppIconCatalog.resolve('vyn')),
        AppIconApplyStatus.unsupported,
      );

      binding.setMockMethodCallHandler(channel, null);
    });
  });

  group('Phase 11 [47] native icon assets', () {
    test('Android manifest declares 14 aliases and mipmaps exist', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect('<activity-alias'.allMatches(manifest).length, 14);
      expect('android.intent.category.LAUNCHER'.allMatches(manifest).length, 14);
      expect(manifest, contains('android:name=".Launcher_vyn"'));
      expect(manifest, contains('android:name=".Launcher_retro_meter"'));
      // MainActivity itself no longer carries the MAIN/LAUNCHER filter.
      final mainActivity =
          manifest.substring(manifest.indexOf('<activity'), manifest.indexOf('</activity>'));
      expect(mainActivity, isNot(contains('LAUNCHER')));

      for (final density in [
        'mipmap-mdpi',
        'mipmap-hdpi',
        'mipmap-xhdpi',
        'mipmap-xxhdpi',
        'mipmap-xxxhdpi',
      ]) {
        for (final option in AppIconCatalog.all) {
          expect(
            File(
              'android/app/src/main/res/$density/ic_launcher_${option.id}.png',
            ).existsSync(),
            isTrue,
            reason: '$density/${option.id}',
          );
        }
      }
      final launcherIcons = File(
        'android/app/src/main/kotlin/dev/ytmrs/vyn_flutter/LauncherIcons.kt',
      ).readAsStringSync();
      for (final option in AppIconCatalog.all) {
        expect(launcherIcons, contains('"${option.id}"'));
      }
      final mainActivityKt = File(
        'android/app/src/main/kotlin/dev/ytmrs/vyn_flutter/MainActivity.kt',
      ).readAsStringSync();
      expect(mainActivityKt, contains('vyn/app_icon'));
    });

    test('iOS declares 13 alternate appiconsets plus primary and plist keys',
        () {
      for (final option in AppIconCatalog.iosAlternates) {
        final set = Directory('ios/Runner/Assets.xcassets/AppIcon-${option.id}.appiconset');
        expect(set.existsSync(), isTrue, reason: option.id);
        expect(File('${set.path}/icon.png').existsSync(), isTrue);
        final contents = jsonDecode(File('${set.path}/Contents.json').readAsStringSync());
        expect((contents['images'] as List).single['size'], '1024x1024');
      }
      final primary =
          File('ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json');
      expect(primary.existsSync(), isTrue);
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(plist, contains('CFBundleIcons'));
      expect(plist, contains('CFBundlePrimaryIcon'));
      for (final option in AppIconCatalog.iosAlternates) {
        expect(plist, contains('<key>${option.id}</key>'));
        expect(plist, contains('AppIcon-${option.id}'));
      }
      final appDelegate =
          File('ios/Runner/AppDelegate.swift').readAsStringSync();
      expect(appDelegate, contains('vyn/app_icon'));
      expect(appDelegate, contains('setAlternateIconName'));
      expect(appDelegate, contains('supportsAlternateIcons'));
    });

    test('UI previews and pubspec declaration exist for all 14 icons', () {
      expect(File('pubspec.yaml').readAsStringSync(), contains('assets/app_icons/'));
      for (final option in AppIconCatalog.all) {
        expect(File(option.assetPath).existsSync(), isTrue, reason: option.id);
      }
    });
  });

  group('Phase 11 [47] SettingsScreen UI', () {
    Future<FakeCoreGateway> pumpSettings(
      WidgetTester tester, {
      AppIconPlatformBridge? bridge,
      Size size = const Size(390, 844),
    }) async {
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
      // Mock the platform clipboard so export can be verified losslessly.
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
            if (bridge != null)
              appIconPlatformBridgeProvider.overrideWithValue(bridge),
          ],
          child: const VynApp(),
        ),
      );
      await tester.pumpAndSettle();
      return gateway;
    }

    testWidgets(
      'Themes pane: 30 presets, selection semantics, lossless import/export, edit & delete',
      (tester) async {
        await pumpSettings(tester);
      final semantics = tester.ensureSemantics();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      container.read(settingsControllerProvider.notifier).selectTab(
        SettingsTabKind.themes,
      );
      await tester.pump();

      // All 30 bundled presets render as selectable tiles (preloaded in
      // setUpAll and injected via the pumpSettings provider override).
      final bundled = bundledPresets;
      expect(bundled, hasLength(30));
      for (final preset in bundled) {
        expect(
          find.byKey(Key('settings-theme-preset-${preset.id}')),
          findsOneWidget,
          reason: preset.id,
        );
      }
      expect(find.textContaining('Marketplace'), findsWidgets);

      // Active preset reports selected semantics.
      final activeTile = find.byKey(const Key('settings-theme-preset-ytm-rs'));
      expect(
        tester.getSemantics(activeTile).flagsCollection.isSelected,
        Tristate.isTrue,
      );

      // Selecting another preset updates selection semantics.
      await tester.ensureVisible(
        find.byKey(const Key('settings-theme-preset-classic')),
      );
      await tester.tap(find.byKey(const Key('settings-theme-preset-classic')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester
            .getSemantics(find.byKey(const Key('settings-theme-preset-classic')))
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      expect(
        tester
            .getSemantics(find.byKey(const Key('settings-theme-preset-ytm-rs')))
            .flagsCollection
            .isSelected,
        Tristate.isFalse,
      );

      // Lossless import through the JSON editor.
      await tester.ensureVisible(
        find.byKey(const Key('settings-theme-import-field')),
      );
      await tester.enterText(
        find.byKey(const Key('settings-theme-import-field')),
        _customThemeJson,
      );
      await tester.ensureVisible(
        find.byKey(const Key('settings-theme-import-button')),
      );
      await tester.tap(find.byKey(const Key('settings-theme-import-button')));
      await tester.pump(const Duration(milliseconds: 400));
      final customTile =
          find.byKey(const Key('settings-theme-preset-midnight-ember'));
      expect(customTile, findsOneWidget);
      expect(find.text('Custom'), findsWidgets);
      expect(
        tester.getSemantics(customTile).flagsCollection.isSelected,
        Tristate.isTrue,
      );

      // Export copies the lossless JSON (unknown fields included) to clipboard.
      await tester.ensureVisible(
        find.byKey(const Key('settings-theme-export-button')),
      );
      await tester.tap(
        find.byKey(const Key('settings-theme-export-button')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      final clipboard = await Clipboard.getData('text/plain');
      final exported = jsonDecode(clipboard!.text!) as Map<String, dynamic>;
      expect(exported['id'], 'midnight-ember');
      expect(exported['community'], {'stars': 4, 'tags': ['warm', 'dark']});

      // Edit loads the custom JSON back into the editor and saves the edit.
      await tester.ensureVisible(
        find.byKey(const Key('settings-theme-edit-custom')),
      );
      await tester.tap(
        find.byKey(const Key('settings-theme-edit-custom')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(
        find.byKey(const Key('settings-theme-import-field')),
        _customThemeJson.replaceFirst('Midnight Ember', 'Ember Night'),
      );
      await tester.ensureVisible(
        find.byKey(const Key('settings-theme-import-button')),
      );
      await tester.tap(find.byKey(const Key('settings-theme-import-button')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        container.read(settingsControllerProvider).snapshot.appearance
            .customThemeJson
            .length,
        1,
      );

      // Delete removes the custom theme and falls back to ytm-rs.
      await tester.ensureVisible(
        find.byKey(const Key('settings-theme-delete-custom')),
      );
      await tester.tap(
        find.byKey(const Key('settings-theme-delete-custom')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(customTile, findsNothing);
      expect(
        container.read(settingsControllerProvider).snapshot.appearance
            .selectedThemePresetId,
        'ytm-rs',
      );
      semantics.dispose();
    });

    testWidgets('Appearance pane: fonts, brightness, toggles, speed, scale, Now Playing',
        (tester) async {
      await pumpSettings(tester);
      final semantics = tester.ensureSemantics();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      container.read(settingsControllerProvider.notifier).selectTab(
        SettingsTabKind.appearance,
      );
      await tester.pumpAndSettle();

      // Font chips apply live to the resolved theme.
      await tester.ensureVisible(find.text('DM Sans'));
      await tester.tap(find.text('DM Sans'));
      await tester.pumpAndSettle();
      expect(container.read(themePreferencesProvider).fontOverride,
          VynFontFamily.dmSans);
      expect(container.read(activeThemeProvider).typography.fontFamily,
          VynFontFamily.dmSans);
      await tester.ensureVisible(find.text('Theme font'));
      await tester.tap(find.text('Theme font'));
      await tester.pumpAndSettle();
      expect(container.read(themePreferencesProvider).fontOverride, isNull);

      // Brightness chips.
      await tester.ensureVisible(find.text('Light'));
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(container.read(themePreferencesProvider).brightnessOverride,
          Brightness.light);

      // High Contrast toggle drives AAA theme resolution.
      await tester.ensureVisible(
        find.byKey(const Key('settings-toggle-high-contrast')),
      );
      await tester.tap(
        find.byKey(const Key('settings-toggle-high-contrast')),
      );
      await tester.pumpAndSettle();
      expect(container.read(themePreferencesProvider).highContrast, isTrue);
      expect(container.read(activeThemeProvider).highContrast, isTrue);
      expect(
        tester
            .getSemantics(
              find.byKey(const Key('settings-toggle-high-contrast')),
            )
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );

      // Reduce Motion + Reduced Transparency.
      await tester.ensureVisible(
        find.byKey(const Key('settings-toggle-reduce-motion')),
      );
      await tester.tap(
        find.byKey(const Key('settings-toggle-reduce-motion')),
      );
      await tester.pumpAndSettle();
      expect(container.read(themePreferencesProvider).reduceMotion, isTrue);
      await tester.ensureVisible(
        find.byKey(const Key('settings-toggle-reduced-transparency')),
      );
      await tester.tap(
        find.byKey(const Key('settings-toggle-reduced-transparency')),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(themePreferencesProvider).reducedTransparency,
        isTrue,
      );

      // Animation speed and font scale chips (unique labels only).
      await tester.ensureVisible(find.text('1.25x'));
      await tester.tap(find.text('1.25x'));
      await tester.pumpAndSettle();
      expect(container.read(themePreferencesProvider).animationSpeed, 1.25);
      await tester.ensureVisible(find.text('1.3x'));
      await tester.tap(find.text('1.3x'));
      await tester.pumpAndSettle();
      expect(container.read(themePreferencesProvider).appFontScale, 1.3);

      // Now Playing toggles persist into the snapshot.
      await tester.ensureVisible(
        find.byKey(const Key('settings-toggle-wrap-long-titles')),
      );
      await tester.tap(
        find.byKey(const Key('settings-toggle-wrap-long-titles')),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(settingsControllerProvider).snapshot
            .nowPlayingAppearance
            .wrapLongTitles,
        isFalse,
      );
      semantics.dispose();
    });

    testWidgets('App Icon pane: 14 tiles, apply, selected semantics, unsupported rollback',
        (tester) async {
      final bridge = _FakeAppIconBridge();
      await pumpSettings(tester, bridge: bridge);
      final semantics = tester.ensureSemantics();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      container.read(settingsControllerProvider.notifier).selectTab(
        SettingsTabKind.appIcon,
      );
      await tester.pumpAndSettle();

      for (final option in AppIconCatalog.all) {
        expect(
          find.byKey(Key('settings-app-icon-${option.id}')),
          findsOneWidget,
          reason: option.id,
        );
      }
      expect(
        tester
            .getSemantics(find.byKey(const Key('settings-app-icon-vyn')))
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );

      await tester.ensureVisible(
        find.byKey(const Key('settings-app-icon-classic')),
      );
      await tester.tap(find.byKey(const Key('settings-app-icon-classic')));
      await tester.pumpAndSettle();
      expect(bridge.applied, ['classic']);
      expect(
        container.read(settingsControllerProvider).snapshot.selectedAppIconId,
        '.Launcher_classic',
      );
      expect(
        tester
            .getSemantics(
              find.byKey(const Key('settings-app-icon-classic')),
            )
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );

      // Unsupported host keeps the previous icon and explains why.
      bridge.status = AppIconApplyStatus.unsupported;
      await tester.ensureVisible(
        find.byKey(const Key('settings-app-icon-gear')),
      );
      await tester.tap(find.byKey(const Key('settings-app-icon-gear')));
      await tester.pumpAndSettle();
      expect(
        container.read(settingsControllerProvider).snapshot.selectedAppIconId,
        '.Launcher_classic',
      );
      expect(find.textContaining('not supported'), findsWidgets);
      semantics.dispose();
    });

    testWidgets(
      'responsive, High Contrast, RTL, Reduce Motion & foldable hinge matrix: zero overflow for Themes/Appearance/AppIcon',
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
                appIconPlatformBridgeProvider
                    .overrideWithValue(_FakeAppIconBridge()),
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
            SettingsTabKind.themes,
            SettingsTabKind.appearance,
            SettingsTabKind.appIcon,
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

    testWidgets('Themes pane has zero rebuilds under 20 progress ticks',
        (tester) async {
      final gateway = await pumpSettings(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      container.read(settingsControllerProvider.notifier).selectTab(
        SettingsTabKind.themes,
      );
      await tester.pumpAndSettle();

      var rebuilds = 0;
      final prev = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
        if (e.widget.key == const Key('settings-theme-preset-ytm-rs')) {
          rebuilds++;
        }
        prev?.call(e, builtOnce);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = prev);
      for (var i = 1; i <= 20; i++) {
        gateway.emitProgress(5000 + i * 100);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(rebuilds, 0);
    });

    testWidgets(
      'live-switches all 30 bundled presets and all 5 original fonts while actively playing with zero playback interruption',
      (tester) async {
        final gateway = FakeCoreGateway();
        addTearDown(gateway.dispose);
        final router = createAppRouter(initialLocation: AppRoutes.settings);
        addTearDown(router.dispose);
        expect(bundledPresets.length, 30);

        tester.view.physicalSize = const Size(744, 1133);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreGatewayProvider.overrideWithValue(gateway),
              appRouterProvider.overrideWithValue(router),
              bundledPresetsProvider.overrideWith((_) async => bundledPresets),
            ],
            child: const VynApp(),
          ),
        );
        await tester.pumpAndSettle();

        const track = TrackEntity(id: 'vyn_live_01', title: 'Live Theme Study');
        gateway.emitPlayingTrack(track);
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(SettingsScreen)),
        );
        final beforePlayback = container.read(playbackProvider);
        expect(beforePlayback.status, PlaybackStatus.playing);
        expect(beforePlayback.currentTrack?.id, track.id);

        final ctrl = container.read(settingsControllerProvider.notifier);
        for (final preset in bundledPresets) {
          await ctrl.setThemePreset(preset.id);
          await tester.pump();
          expect(container.read(activeThemeProvider).preset.id, preset.id);
        }
        for (final choice in SettingsFontChoice.values) {
          await ctrl.setFontOverride(choice);
          await tester.pump();
          expect(
            container.read(activeThemeProvider).typography.fontFamily.displayName,
            choice.displayName,
          );
        }

        final afterPlayback = container.read(playbackProvider);
        expect(afterPlayback.status, PlaybackStatus.playing);
        expect(afterPlayback.currentTrack?.id, track.id);
        expect(afterPlayback.generation, beforePlayback.generation);
      },
    );
  });

  group('Phase 11 [47] Theme JSON size cap', () {
    test('rejects theme JSON exceeding 256 KiB without mutating state', () async {
      final hugeBlurb = 'x' * (ThemeLibrary.maxThemeJsonBytes + 1024);
      final hugeJson = jsonEncode({
        'id': 'oversized-theme',
        'name': 'Oversized Theme',
        'blurb': hugeBlurb,
      });
      final validation = ThemeLibrary.validateImport(hugeJson);
      expect(validation.isAccepted, isFalse);
      expect(validation.error, contains('256 KiB'));

      final gateway = FakeCoreGateway();
      addTearDown(gateway.dispose);
      final container = ProviderContainer(
        overrides: [coreGatewayProvider.overrideWithValue(gateway)],
      );
      addTearDown(container.dispose);
      final ctrl = container.read(settingsControllerProvider.notifier);
      final before = container.read(settingsControllerProvider).snapshot;
      expect(await ctrl.importCustomTheme(hugeJson), isFalse);
      expect(container.read(settingsControllerProvider).snapshot, before);
    });
  });

  group('Phase 11 [47] source hygiene', () {
    test('new settings files are free of Material/Cupertino/Icons coupling',
        () {
      final files = [
        'lib/features/settings/domain/entities/settings_appearance.dart',
        'lib/features/settings/presentation/controllers/theme_library.dart',
        'lib/features/settings/presentation/widgets/settings_customization_panes.dart',
        'lib/features/settings/data/services/app_icon_platform_bridge.dart',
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
      // Pure-Dart entity has zero Flutter imports.
      final entity =
          File('lib/features/settings/domain/entities/settings_appearance.dart')
              .readAsStringSync();
      expect(
        RegExp(r"^import 'package:flutter/", multiLine: true).hasMatch(entity),
        isFalse,
      );
    });
  });
}

class _ThrowingAppIconBridge implements AppIconPlatformBridge {
  @override
  Future<AppIconApplyStatus> apply(AppIconOptionEntity option) async {
    throw StateError('channel crashed');
  }
}
