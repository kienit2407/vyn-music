import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/design_system/colors/vyn_theme_preset.dart';
import 'package:vyn_flutter/design_system/icons/vyn_animated_icon.dart';
import 'package:vyn_flutter/design_system/icons/vyn_icon.dart';
import 'package:vyn_flutter/design_system/icons/vyn_icon_data.dart';
import 'package:vyn_flutter/design_system/icons/vyn_icon_id.dart';
import 'package:vyn_flutter/design_system/icons/vyn_icon_registry.dart';
import 'package:vyn_flutter/design_system/theme/vyn_theme_data.dart';

void main() {
  group('65 Custom Vyn Vector Icons Inventory & Geometry', () {
    test('covers all 65 canonical ICON_INVENTORY.md IDs with zero duplicates', () {
      expect(VynIconId.values.length, 65);

      final ids = VynIconId.values.map((e) => e.assetId).toSet();
      expect(ids.length, 65);
      for (final icon in VynIconId.values) {
        expect(icon.assetId, startsWith('vyn.'));
        expect(icon.defaultSemanticLabel, isNotEmpty);
        expect(VynIconId.fromAssetId(icon.assetId), equals(icon));
      }

      // Cross-check directly against docs/migration/ICON_INVENTORY.md when present.
      final inventoryFile = File('../docs/migration/ICON_INVENTORY.md');
      if (inventoryFile.existsSync()) {
        final content = inventoryFile.readAsStringSync();
        final matches = RegExp(r'`(vyn\.[a-z0-9.\-]+)`')
            .allMatches(content)
            .map((m) => m.group(1)!)
            .toSet();
        expect(matches.length, 65);
        expect(ids, equals(matches));
      }
    });

    test('zero Material/Cupertino/Lucide/third-party icon usage in lib/', () {
      final libDir = Directory('lib');
      final dartFiles = libDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .where((f) => !f.path.contains('generated'));

      final forbidden = [
        RegExp(r'\bIcons\.'),
        RegExp(r'\bCupertinoIcons\.'),
        RegExp(r'package:lucide'),
        RegExp(r'package:phosphor'),
        RegExp(r'package:font_awesome'),
      ];

      for (final file in dartFiles) {
        final source = file.readAsStringSync();
        for (final pattern in forbidden) {
          expect(
            pattern.hasMatch(source),
            isFalse,
            reason: 'Forbidden icon reference ${pattern.pattern} in ${file.path}',
          );
        }
      }
    });

    test('all 65 icons x 3 variants have valid 24x24 optical bounds and stable caching',
        () {
      VynIconRegistry.clearCacheForTesting();

      for (final id in VynIconId.values) {
        for (final variant in VynIconVariant.values) {
          final first = VynIconRegistry.resolve(id, variant: variant);
          final second = VynIconRegistry.resolve(id, variant: variant);
          expect(identical(first, second), isTrue, reason: 'must cache $id/$variant');
          expect(first.isEmpty, isFalse, reason: '$id/$variant must not be empty');

          final bounds = first.computeBounds();
          expect(bounds.isEmpty, isFalse, reason: '$id/$variant empty bounds');
          expect(bounds.left, greaterThanOrEqualTo(0.0), reason: '$id left');
          expect(bounds.top, greaterThanOrEqualTo(0.0), reason: '$id top');
          expect(bounds.right, lessThanOrEqualTo(24.0), reason: '$id right');
          expect(bounds.bottom, lessThanOrEqualTo(24.0), reason: '$id bottom');
        }
      }
    });

    test('active states are geometrically distinct and RTL directional policy is consistent',
        () {
      final shuffleOut = VynIconRegistry.resolve(
        VynIconId.shuffle,
        variant: VynIconVariant.outline,
      );
      final shuffleSel = VynIconRegistry.resolve(
        VynIconId.shuffle,
        variant: VynIconVariant.selected,
      );
      expect(shuffleOut.fillPath, isNull);
      expect(shuffleSel.fillPath, isNotNull);
      expect(shuffleSel.strokeWeightMultiplier, greaterThan(1.0));

      final repeatOut = VynIconRegistry.resolve(
        VynIconId.repeat,
        variant: VynIconVariant.outline,
      );
      final repeatSel = VynIconRegistry.resolve(
        VynIconId.repeat,
        variant: VynIconVariant.selected,
      );
      expect(repeatOut.fillPath, isNull);
      expect(repeatSel.fillPath, isNotNull);

      final repeat1Out = VynIconRegistry.resolve(
        VynIconId.repeat1,
        variant: VynIconVariant.outline,
      );
      final repeat1Sel = VynIconRegistry.resolve(
        VynIconId.repeat1,
        variant: VynIconVariant.selected,
      );
      expect(repeat1Out.secondaryFillPath, isNull);
      expect(repeat1Sel.secondaryFillPath, isNotNull);

      final heartOut = VynIconRegistry.resolve(
        VynIconId.heart,
        variant: VynIconVariant.outline,
      );
      final heartFilled = VynIconRegistry.resolve(
        VynIconId.heart,
        variant: VynIconVariant.filled,
      );
      expect(heartOut.strokePath, isNotNull);
      expect(heartOut.fillPath, isNull);
      expect(heartFilled.fillPath, isNotNull);
      expect(heartFilled.strokePath, isNull);

      // Media transport & checkmarks stay non-mirrored in RTL; navigation chevrons mirror.
      expect(VynIconId.skipBack.isDirectional, isFalse);
      expect(VynIconId.skipForward.isDirectional, isFalse);
      expect(VynIconId.play.isDirectional, isFalse);
      expect(VynIconId.listChecks.isDirectional, isFalse);
      expect(VynIconId.chevronLeft.isDirectional, isTrue);
      expect(VynIconId.chevronRight.isDirectional, isTrue);

      // Optical size stroke calibration decreases gently from 16 -> 20 -> 24 -> 32.
      final s16 = VynOpticalSize.strokeWidthFor(16);
      final s20 = VynOpticalSize.strokeWidthFor(20);
      final s24 = VynOpticalSize.strokeWidthFor(24);
      final s32 = VynOpticalSize.strokeWidthFor(32);
      expect(s16, greaterThan(s20));
      expect(s20, greaterThan(s24));
      expect(s24, greaterThan(s32));
    });
  });

  group('VynIcon & VynAnimatedIcon Widget Rendering, Theme & Accessibility', () {
    testWidgets('paints all 65 icons across 16/20/24/32, light/dark, and RTL without errors',
        (tester) async {
      final darkTheme = VynThemeData.resolve(
        preset: VynThemePreset.fallbackDefault,
        brightness: Brightness.dark,
      );
      final lightTheme = VynThemeData.resolve(
        preset: VynThemePreset.fallbackDefault,
        brightness: Brightness.light,
      );

      for (final (theme, direction) in [
        (darkTheme, TextDirection.ltr),
        (lightTheme, TextDirection.rtl),
      ]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: direction,
            child: VynTheme(
              data: theme,
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < VynIconId.values.length; i++)
                      VynIcon.id(
                        VynIconId.values[i],
                        variant: VynIconVariant.values[i % 3],
                        size: VynOpticalSize.values[i % 4].logicalPx,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(VynIcon), findsNWidgets(65));
      }
    });

    testWidgets('applies theme iconScale/iconAlpha, preserves disabled contrast, and sets semantics',
        (tester) async {
      final scaledPreset = VynThemePreset.tryParseJsonString('''
      {
        "id": "scaled-test",
        "name": "Scaled",
        "chrome": {"icon_scale": 1.25, "icon_alpha": 0.8}
      }
      ''')!;
      final theme = VynThemeData.resolve(
        preset: scaledPreset,
        brightness: Brightness.dark,
      );

      // Theme iconScale scales 24 -> 30 without double-dimming disabled foreground.
      expect(VynIcon.resolveScaledSize(24.0, theme), closeTo(30.0, 0.001));
      final disabledColor = VynIcon.resolveColor(
        theme: theme,
        enabled: false,
        isSelected: false,
      );
      expect(disabledColor, equals(theme.colors.disabledForeground));
      expect(disabledColor.a, equals(1.0));

      final enabledColor = VynIcon.resolveColor(
        theme: theme,
        enabled: true,
        isSelected: false,
      );
      expect(enabledColor.a, closeTo(0.8, 0.001));

      final semanticsHandle = tester.ensureSemantics();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: VynTheme(
            data: theme,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                VynIcon.id(
                  VynIconId.shuffle,
                  key: const Key('selected-icon'),
                  variant: VynIconVariant.selected,
                  semanticLabel: 'Shuffle enabled',
                ),
                VynIcon.id(
                  VynIconId.download,
                  key: const Key('disabled-icon'),
                  enabled: false,
                ),
                VynIcon.id(
                  VynIconId.house,
                  key: const Key('excluded-icon'),
                  excludeFromSemantics: true,
                ),
              ],
            ),
          ),
        ),
      );

      expect(tester.getSize(find.byKey(const Key('selected-icon'))).width, 30.0);
      expect(
        tester.getSemantics(find.byKey(const Key('selected-icon'))),
        matchesSemantics(
          label: 'Shuffle enabled',
          hasSelectedState: true,
          isSelected: true,
          hasEnabledState: true,
          isEnabled: true,
          isImage: true,
        ),
      );
      expect(
        tester.getSemantics(find.byKey(const Key('disabled-icon'))),
        matchesSemantics(
          label: 'Download offline',
          hasSelectedState: true,
          isSelected: false,
          hasEnabledState: true,
          isEnabled: false,
          isImage: true,
        ),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('excluded-icon')),
          matching: find.byType(ExcludeSemantics),
        ),
        findsOneWidget,
      );

      semanticsHandle.dispose();
    });

    testWidgets('VynAnimatedIcon handles morphs, mid-flight Reduce Motion, kind/repeatOne/duration updates',
        (tester) async {
      VynThemeData makeTheme({
        bool reduceMotion = false,
        double animationSpeed = 1.0,
      }) =>
          VynThemeData.resolve(
            preset: VynThemePreset.fallbackDefault,
            brightness: Brightness.dark,
            reduceMotion: reduceMotion,
            animationSpeed: animationSpeed,
          );

      Widget buildHost({
        required VynAnimatedIconKind kind,
        required bool active,
        bool repeatOne = false,
        bool disableAnimations = false,
        bool themeReduceMotion = false,
        double animationSpeed = 1.0,
        Duration? duration,
      }) {
        return MediaQuery(
          data: MediaQueryData(disableAnimations: disableAnimations),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: VynTheme(
              data: makeTheme(
                reduceMotion: themeReduceMotion,
                animationSpeed: animationSpeed,
              ),
              child: VynAnimatedIcon(
                kind: kind,
                active: active,
                repeatOne: repeatOne,
                duration: duration,
              ),
            ),
          ),
        );
      }

      // 1. Play/Pause morph forward, sample mid-flight, reverse, settle cleanly.
      await tester.pumpWidget(
        buildHost(kind: VynAnimatedIconKind.playPause, active: false),
      );
      await tester.pumpWidget(
        buildHost(kind: VynAnimatedIconKind.playPause, active: true),
      );
      await tester.pump(const Duration(milliseconds: 90));
      await tester.pumpWidget(
        buildHost(kind: VynAnimatedIconKind.playPause, active: false),
      );
      await tester.pumpAndSettle();

      // 2. Toggling OS Reduce Motion ON mid-flight settles immediately on next pump.
      await tester.pumpWidget(
        buildHost(kind: VynAnimatedIconKind.heartFavorite, active: false),
      );
      await tester.pumpWidget(
        buildHost(kind: VynAnimatedIconKind.heartFavorite, active: true),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpWidget(
        buildHost(
          kind: VynAnimatedIconKind.heartFavorite,
          active: true,
          disableAnimations: true,
        ),
      );
      expect(await tester.pumpAndSettle(), 1);

      // 3. Theme reduceMotion, animationSpeed == 0, and Duration.zero settle immediately.
      await tester.pumpWidget(
        buildHost(
          kind: VynAnimatedIconKind.shuffleState,
          active: false,
          themeReduceMotion: true,
        ),
      );
      await tester.pumpWidget(
        buildHost(
          kind: VynAnimatedIconKind.shuffleState,
          active: true,
          themeReduceMotion: true,
        ),
      );
      expect(await tester.pumpAndSettle(), 1);

      await tester.pumpWidget(
        buildHost(
          kind: VynAnimatedIconKind.expandShrink,
          active: false,
          animationSpeed: 0.0,
        ),
      );
      await tester.pumpWidget(
        buildHost(
          kind: VynAnimatedIconKind.expandShrink,
          active: true,
          animationSpeed: 0.0,
        ),
      );
      expect(await tester.pumpAndSettle(), 1);

      await tester.pumpWidget(
        buildHost(
          kind: VynAnimatedIconKind.playPause,
          active: false,
          duration: Duration.zero,
        ),
      );
      await tester.pumpWidget(
        buildHost(
          kind: VynAnimatedIconKind.playPause,
          active: true,
          duration: Duration.zero,
        ),
      );
      expect(await tester.pumpAndSettle(), 1);

      // 4. Repeat state semantics: inactive with repeatOne=true still announces 'Repeat'.
      final semanticsHandle = tester.ensureSemantics();
      await tester.pumpWidget(
        buildHost(
          kind: VynAnimatedIconKind.repeatState,
          active: false,
          repeatOne: true,
        ),
      );
      expect(
        tester.getSemantics(find.byType(VynAnimatedIcon)).label,
        'Repeat',
      );
      await tester.pumpWidget(
        buildHost(
          kind: VynAnimatedIconKind.repeatState,
          active: true,
          repeatOne: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.byType(VynAnimatedIcon)).label,
        'Repeat one active',
      );
      semanticsHandle.dispose();
    });
  });
}
