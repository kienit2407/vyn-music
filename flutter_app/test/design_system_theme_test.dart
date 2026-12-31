import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/design_system/colors/vyn_color_tokens.dart';
import 'package:vyn_flutter/design_system/colors/vyn_preset_registry.dart';
import 'package:vyn_flutter/design_system/colors/vyn_theme_preset.dart';
import 'package:vyn_flutter/design_system/theme/vyn_theme_data.dart';
import 'package:vyn_flutter/design_system/theme/vyn_theme_provider.dart';
import 'package:vyn_flutter/design_system/typography/vyn_typography.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('30 Theme Presets & Lossless Round-Trip', () {
    test('loads all 30 bundled presets in canonical order and preserves raw JSON',
        () async {
      final presets = await VynPresetRegistry.loadAll();
      expect(presets.length, 30);
      expect(presets[0].id, 'ytm-rs');
      expect(presets[1].id, 'classic');

      // Synchronous fallbackDefault matches the full bundled ytm-rs preset.
      expect(VynThemePreset.fallbackDefault, equals(presets[0]));

      final seenIds = <String>{};
      for (final preset in presets) {
        expect(seenIds.add(preset.id), isTrue, reason: 'duplicate ${preset.id}');
        expect(preset.name, isNotEmpty);
        expect(preset.creators, isNotEmpty);
        expect(preset.blurb, isNotEmpty);
        expect(preset.source, isNotEmpty);

        // Lossless export round-trip matches the exact original JSON keys & values.
        final originalRaw = await rootBundle.loadString(
          VynPresetRegistry.assetPathFor(preset.id),
        );
        final originalDecoded = jsonDecode(originalRaw) as Map<String, dynamic>;
        final exportedDecoded =
            jsonDecode(preset.toExportJson()) as Map<String, dynamic>;
        expect(exportedDecoded, equals(originalDecoded));
      }

      // Unknown preset resolves safely to default ytm-rs.
      expect(VynPresetRegistry.resolve('missing-theme', presets).id, 'ytm-rs');
    });

    test('bundled flutter_app presets & 5 fonts stay byte-identical to root assets without lucide',
        () {
      final rootPresetsDir = Directory('../assets/themes/presets');
      final flutterPresetsDir = Directory('assets/themes/presets');
      if (rootPresetsDir.existsSync()) {
        for (final id in VynPresetRegistry.bundledPresetIds) {
          final rootBytes =
              File('${rootPresetsDir.path}/$id.json').readAsBytesSync();
          final flutterBytes =
              File('${flutterPresetsDir.path}/$id.json').readAsBytesSync();
          expect(flutterBytes, equals(rootBytes), reason: 'preset drift: $id');
        }
      }

      final flutterFontsDir = Directory('assets/fonts');
      expect(
        File('${flutterFontsDir.path}/lucide.ttf').existsSync(),
        isFalse,
        reason: 'Legacy Lucide icon font must never be bundled in Flutter app',
      );
      expect(
        File('${flutterFontsDir.path}/LICENSE-lucide.txt').existsSync(),
        isFalse,
      );

      for (final family in VynFontFamily.values) {
        final licenseFile = File(family.licenseAssetPath);
        expect(
          licenseFile.existsSync(),
          isTrue,
          reason: 'Missing license notice for ${family.displayName}',
        );
        expect(licenseFile.lengthSync(), greaterThan(100));
      }
    });

    test('preset equality detects deep field/rawJson edits and rejects unsafe vector overrides',
        () {
      final base = VynThemePreset.tryParseJsonString('''
      {
        "id": "custom-1",
        "name": "Custom",
        "accent": "#ff3048",
        "source": "user",
        "background": {"solid": "#0c0a0e"},
        "app": {"card_radius": 8, "icons": {"bad": {"view": [0, -5], "d": "M0 0L1 1"}}}
      }
      ''')!;
      final edited = VynThemePreset.tryParseJsonString('''
      {
        "id": "custom-1",
        "name": "Custom",
        "accent": "#ff3048",
        "source": "user",
        "background": {"solid": "#111122"},
        "app": {"card_radius": 14}
      }
      ''')!;
      final sameCopy = VynThemePreset.tryParseJsonString(base.toExportJson())!;

      expect(base, equals(sameCopy));
      expect(base.hashCode, equals(sameCopy.hashCode));
      expect(base, isNot(equals(edited)));
      expect(
        base.app.iconOverrides.containsKey('bad'),
        isFalse,
        reason: 'Non-positive vector view dimensions must be rejected',
      );
    });

    test('malformed JSON, unknown fields, and extreme numbers fail safely', () {
      expect(VynThemePreset.tryParseJsonString('not valid json'), isNull);
      expect(VynThemePreset.tryParseJsonString('[1, 2, 3]'), isNull);

      final futureTheme = VynThemePreset.tryParseJsonString('''
      {
        "id": "future-community-v2",
        "name": "Future Community",
        "unknown_top_field": {"nested": [1, true, "keep-me"]},
        "background": {"mode": "kawarp", "solid": "bad-hex", "np_dim": 999},
        "chrome": {"bar_height": -50, "icon_scale": 0.1},
        "app": {
          "bar_alpha": -2.0,
          "icons": {
            "home": {"view": [24, 24], "d": "M0 0L10 10"}
          }
        }
      }
      ''');
      expect(futureTheme, isNotNull);
      expect(futureTheme!.id, 'future-community-v2');
      expect(futureTheme.background.npDim, 1.0);
      expect(futureTheme.chrome.barHeight, 48.0);
      expect(futureTheme.chrome.iconScale, 0.75);
      expect(futureTheme.app.barAlpha, 0.0);
      expect(futureTheme.app.iconOverrides['home']?.isSafe, isTrue);
      // Unknown fields are preserved losslessly for export.
      final exported =
          jsonDecode(futureTheme.toExportJson()) as Map<String, dynamic>;
      expect(exported['unknown_top_field'], {
        'nested': [1, true, 'keep-me'],
      });
    });
  });

  group('Color Tokens, Artwork Accent, High Contrast & Reduced Transparency', () {
    test('all 30 presets meet exact WCAG contrast across ALL surfaces (bg, surface, elevated, menu, glass)',
        () async {
      final presets = await VynPresetRegistry.loadAll();
      final accents = <Color?>[
        null,
        const Color(0xFFFFF066), // very bright yellow artwork
        const Color(0xFF121640), // very dark indigo artwork
        const Color(0xFF00D68F), // saturated emerald artwork
      ];

      for (final preset in presets) {
        for (final brightness in Brightness.values) {
          for (final artwork in accents) {
            final normal = VynColorTokens.fromPreset(
              preset,
              brightness: brightness,
              artworkAccent: artwork,
            );
            final normalSurfaces = <String, Color>{
              'background': normal.background,
              'surface': normal.surface,
              'surfaceElevated': normal.surfaceElevated,
              'menuSurface': normal.menuSurface,
              'glassOverBg': VynContrastUtils.alphaBlend(
                normal.glassTint,
                normal.background,
              ),
            };
            for (final entry in normalSurfaces.entries) {
              expect(
                VynContrastUtils.contrastRatio(normal.textPrimary, entry.value),
                greaterThanOrEqualTo(4.5),
                reason: '${preset.id} $brightness $artwork primary/${entry.key}',
              );
              expect(
                VynContrastUtils.contrastRatio(normal.textSecondary, entry.value),
                greaterThanOrEqualTo(4.5),
                reason:
                    '${preset.id} $brightness $artwork secondary/${entry.key}',
              );
              expect(
                VynContrastUtils.contrastRatio(normal.textFaint, entry.value),
                greaterThanOrEqualTo(3.2),
                reason: '${preset.id} $brightness $artwork faint/${entry.key}',
              );
              expect(
                VynContrastUtils.contrastRatio(normal.accent, entry.value),
                greaterThanOrEqualTo(3.1),
                reason: '${preset.id} $brightness $artwork accent/${entry.key}',
              );
              expect(
                VynContrastUtils.contrastRatio(normal.error, entry.value),
                greaterThanOrEqualTo(4.5),
                reason: '${preset.id} $brightness $artwork error/${entry.key}',
              );
              expect(
                VynContrastUtils.contrastRatio(normal.warning, entry.value),
                greaterThanOrEqualTo(4.5),
                reason: '${preset.id} $brightness $artwork warning/${entry.key}',
              );
              expect(
                VynContrastUtils.contrastRatio(normal.success, entry.value),
                greaterThanOrEqualTo(4.5),
                reason: '${preset.id} $brightness $artwork success/${entry.key}',
              );
            }
            expect(
              VynContrastUtils.contrastRatio(normal.onAccent, normal.accent),
              greaterThanOrEqualTo(4.5),
              reason: '${preset.id} $brightness $artwork onAccent/accent',
            );

            final hc = VynColorTokens.fromPreset(
              preset,
              brightness: brightness,
              artworkAccent: artwork,
              highContrast: true,
              reducedTransparency: true,
            );
            expect(
              hc.glassTint.a,
              equals(1.0),
              reason: 'Reduced transparency must yield exact opaque fallback',
            );
            final hcSurfaces = <String, Color>{
              'background': hc.background,
              'surface': hc.surface,
              'surfaceElevated': hc.surfaceElevated,
              'menuSurface': hc.menuSurface,
              'glassOverBg': VynContrastUtils.alphaBlend(
                hc.glassTint,
                hc.background,
              ),
            };
            for (final entry in hcSurfaces.entries) {
              expect(
                VynContrastUtils.contrastRatio(hc.textPrimary, entry.value),
                greaterThanOrEqualTo(7.0),
                reason: '${preset.id} $brightness HC primary/${entry.key}',
              );
              expect(
                VynContrastUtils.contrastRatio(hc.textSecondary, entry.value),
                greaterThanOrEqualTo(7.0),
                reason: '${preset.id} $brightness HC secondary/${entry.key}',
              );
              expect(
                VynContrastUtils.contrastRatio(hc.error, entry.value),
                greaterThanOrEqualTo(7.0),
                reason: '${preset.id} $brightness HC error/${entry.key}',
              );
              expect(
                VynContrastUtils.contrastRatio(hc.accent, entry.value),
                greaterThanOrEqualTo(4.5),
                reason: '${preset.id} $brightness HC accent/${entry.key}',
              );
            }
          }
        }
      }
    });

    test('color token lerp interpolates smoothly for theme crossfade', () {
      final dark = VynColorTokens.fromPreset(
        VynThemePreset.fallbackDefault,
        brightness: Brightness.dark,
        artworkAccent: const Color(0xFFFF3048),
      );
      final light = VynColorTokens.fromPreset(
        VynThemePreset.fallbackDefault,
        brightness: Brightness.light,
        artworkAccent: const Color(0xFF2288FF),
      );

      expect(VynColorTokens.lerp(dark, light, 0.0), equals(dark));
      expect(VynColorTokens.lerp(dark, light, 1.0), equals(light));
      final mid = VynColorTokens.lerp(dark, light, 0.5);
      expect(mid.background, isNot(equals(dark.background)));
      expect(mid.background, isNot(equals(light.background)));
    });
  });

  group('Typography, 5 Fonts & Non-Accumulating Text Scaling', () {
    test('maps all 5 original families and respects RESPONSIVE_SPEC phone vs tablet sizes',
        () {
      expect(VynFontFamily.fromPresetKey('Inter'), VynFontFamily.inter);
      expect(VynFontFamily.fromPresetKey('DM Sans'), VynFontFamily.dmSans);
      expect(VynFontFamily.fromPresetKey('Figtree'), VynFontFamily.figtree);
      expect(
        VynFontFamily.fromPresetKey('Google Sans Flex'),
        VynFontFamily.googleSansFlex,
      );
      expect(
        VynFontFamily.fromPresetKey('Google Sans'),
        VynFontFamily.googleSansFlex,
      );
      expect(
        VynFontFamily.fromPresetKey('Instrument Sans'),
        VynFontFamily.instrumentSans,
      );

      final phone = VynTypographyTokens.create(
        fontFamily: VynFontFamily.dmSans,
        primaryColor: const Color(0xFFF2F0F5),
        secondaryColor: const Color(0xFFB2ACBA),
        faintColor: const Color(0xFF8C8696),
        isTablet: false,
      );
      final tablet = VynTypographyTokens.create(
        fontFamily: VynFontFamily.dmSans,
        primaryColor: const Color(0xFFF2F0F5),
        secondaryColor: const Color(0xFFB2ACBA),
        faintColor: const Color(0xFF8C8696),
        isTablet: true,
      );

      expect(phone.pageTitle.fontSize, 29.0);
      expect(tablet.pageTitle.fontSize, 31.0);
      expect(phone.sectionTitle.fontSize, 22.0);
      expect(tablet.sectionTitle.fontSize, 23.0);
      expect(phone.songTitle.fontSize, 16.0);
      expect(tablet.songTitle.fontSize, 16.5);
      expect(phone.artist.fontSize, 14.0);
      expect(tablet.artist.fontSize, 14.5);
      expect(phone.navigation.fontSize, 12.0);
      expect(tablet.navigation.fontSize, 12.5);
      expect(phone.body.fontSize, 15.5);
      expect(tablet.body.fontSize, 15.5);
      expect(
        phone.pageTitle.letterSpacing! / phone.pageTitle.fontSize!,
        greaterThanOrEqualTo(-0.04),
      );
      expect(
        phone.timestamp.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    });

    test('text scaling unwraps nested scalers, never accumulates, and preserves OS 2.0x+',
        () {
      const osTwoX = TextScaler.linear(2.0);
      const osTwoPointFiveX = TextScaler.linear(2.5);

      // Default app scale passes OS scaler straight through without clamping.
      expect(VynTextScalePolicy.resolve(systemScaler: osTwoX).scale(16.0), 32.0);
      expect(
        VynTextScalePolicy.resolve(systemScaler: osTwoPointFiveX).scale(16.0),
        40.0,
      );

      // Re-passing an already-composed scaler never compounds zoom.
      final first = VynTextScalePolicy.resolve(
        systemScaler: osTwoX,
        appPreferenceScale: 1.2,
      );
      final reapplied = VynTextScalePolicy.resolve(
        systemScaler: first,
        appPreferenceScale: 1.2,
      );
      final reset = VynTextScalePolicy.resolve(
        systemScaler: first,
        appPreferenceScale: 1.0,
      );
      expect(first.scale(16.0), closeTo(38.4, 0.001));
      expect(reapplied.scale(16.0), closeTo(38.4, 0.001));
      expect(reset, equals(osTwoX));
      expect(reset.scale(16.0), closeTo(32.0, 0.001));
    });

    test('activeThemeProvider reactively updates preset, artwork accent, and accessibility flags',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Synchronously ready before bundled presets finish async loading.
      expect(container.read(activeThemeProvider).preset.id, 'ytm-rs');

      await container.read(bundledPresetsProvider.future);
      container.read(themePreferencesProvider.notifier)
        ..selectPreset('glassy-blur')
        ..setArtworkAccent(const Color(0xFF44AAFF))
        ..setHighContrast(true)
        ..setReducedTransparency(true);

      final resolved = container.read(activeThemeProvider);
      expect(resolved.preset.id, 'glassy-blur');
      expect(resolved.highContrast, isTrue);
      expect(resolved.reducedTransparency, isTrue);
      expect(resolved.artworkAccent, const Color(0xFF44AAFF));
      expect(resolved.withTabletMetrics(true).typography.pageTitle.fontSize, 31.0);
    });

    testWidgets('VynTheme distributes resolved tokens to descendant widgets',
        (tester) async {
      final data = VynThemeData.resolve(
        preset: VynThemePreset.fallbackDefault,
        brightness: Brightness.dark,
        artworkAccent: const Color(0xFFFF3048),
      );
      late VynThemeData captured;
      await tester.pumpWidget(
        VynTheme(
          data: data,
          child: Builder(
            builder: (context) {
              captured = VynTheme.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(captured, equals(data));
    });
  });
}
