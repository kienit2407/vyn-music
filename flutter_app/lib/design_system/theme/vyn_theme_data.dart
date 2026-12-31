import 'package:flutter/widgets.dart';

import '../colors/vyn_color_tokens.dart';
import '../colors/vyn_theme_preset.dart';
import '../typography/vyn_typography.dart';

/// Corner radius tokens resolved from the active [VynThemePreset].
@immutable
class VynRadiiTokens {
  const VynRadiiTokens({
    required this.card,
    required this.thumb,
    required this.panel,
    required this.menu,
    required this.search,
    required this.playerBar,
    required this.chip,
    required this.cover,
  });

  final double card;
  final double thumb;
  final double panel;
  final double menu;
  final double search;
  final double playerBar;
  final double chip;
  final double cover;

  factory VynRadiiTokens.fromPreset(VynThemePreset preset) {
    return VynRadiiTokens(
      card: preset.app.cardRadius.clamp(0.0, 48.0),
      thumb: preset.app.thumbRadius.clamp(0.0, 48.0),
      panel: preset.app.panelRadius.clamp(0.0, 48.0),
      menu: (preset.app.menuRadius ?? preset.app.panelRadius).clamp(0.0, 48.0),
      search: preset.app.searchRadius.clamp(0.0, 999.0),
      playerBar: preset.chrome.barRadius.clamp(0.0, 999.0),
      chip: (preset.app.chipRadius ?? 999.0).clamp(0.0, 999.0),
      cover: preset.cover.radius.clamp(0.0, 64.0),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynRadiiTokens &&
          other.card == card &&
          other.thumb == thumb &&
          other.panel == panel &&
          other.menu == menu &&
          other.search == search &&
          other.playerBar == playerBar &&
          other.chip == chip &&
          other.cover == cover;

  @override
  int get hashCode =>
      Object.hash(card, thumb, panel, menu, search, playerBar, chip, cover);
}

/// Consistent 4pt spacing rhythm across phones, foldables, and tablets.
@immutable
class VynSpacingTokens {
  const VynSpacingTokens({
    this.xs = 4.0,
    this.sm = 8.0,
    this.md = 12.0,
    this.lg = 16.0,
    this.xl = 24.0,
    this.xxl = 32.0,
  });

  final double xs;
  final double sm;
  final double md;
  final double lg;
  final double xl;
  final double xxl;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynSpacingTokens &&
          other.xs == xs &&
          other.sm == sm &&
          other.md == md &&
          other.lg == lg &&
          other.xl == xl &&
          other.xxl == xxl;

  @override
  int get hashCode => Object.hash(xs, sm, md, lg, xl, xxl);
}

/// Complete typed Vyn design system theme data distributed via [VynTheme].
@immutable
class VynThemeData {
  const VynThemeData({
    required this.preset,
    required this.colors,
    required this.typography,
    required this.radii,
    required this.spacing,
    required this.brightness,
    required this.highContrast,
    required this.reducedTransparency,
    required this.reduceMotion,
    required this.animationSpeed,
    required this.appFontScale,
    this.artworkAccent,
  });

  final VynThemePreset preset;
  final VynColorTokens colors;
  final VynTypographyTokens typography;
  final VynRadiiTokens radii;
  final VynSpacingTokens spacing;
  final Brightness brightness;
  final bool highContrast;
  final bool reducedTransparency;
  final bool reduceMotion;
  final double animationSpeed;
  final double appFontScale;
  final Color? artworkAccent;

  factory VynThemeData.resolve({
    required VynThemePreset preset,
    required Brightness brightness,
    bool isTablet = false,
    Color? artworkAccent,
    VynFontFamily? fontOverride,
    bool highContrast = false,
    bool reducedTransparency = false,
    bool reduceMotion = false,
    double animationSpeed = 1.0,
    double appFontScale = 1.0,
  }) {
    final colors = VynColorTokens.fromPreset(
      preset,
      brightness: brightness,
      artworkAccent: artworkAccent,
      highContrast: highContrast,
      reducedTransparency: reducedTransparency,
    );
    final family = fontOverride ?? VynFontFamily.fromPresetKey(preset.app.font);
    final typography = VynTypographyTokens.create(
      fontFamily: family,
      primaryColor: colors.textPrimary,
      secondaryColor: colors.textSecondary,
      faintColor: colors.textFaint,
      isTablet: isTablet,
      allBold: preset.app.allBold,
      tabularDigits: preset.app.tabularDigits,
    );
    return VynThemeData(
      preset: preset,
      colors: colors,
      typography: typography,
      radii: VynRadiiTokens.fromPreset(preset),
      spacing: const VynSpacingTokens(),
      brightness: brightness,
      highContrast: highContrast,
      reducedTransparency: reducedTransparency,
      reduceMotion: reduceMotion,
      animationSpeed: animationSpeed.isFinite
          ? animationSpeed.clamp(0.0, 2.0)
          : 1.0,
      appFontScale: appFontScale.isFinite
          ? appFontScale.clamp(
              VynTextScalePolicy.minAppPreferenceScale,
              VynTextScalePolicy.maxAppPreferenceScale,
            )
          : 1.0,
      artworkAccent: artworkAccent,
    );
  }

  VynThemeData withTabletMetrics(bool isTablet) {
    if (typography.isTablet == isTablet) return this;
    return VynThemeData(
      preset: preset,
      colors: colors,
      typography: VynTypographyTokens.create(
        fontFamily: typography.fontFamily,
        primaryColor: colors.textPrimary,
        secondaryColor: colors.textSecondary,
        faintColor: colors.textFaint,
        isTablet: isTablet,
        allBold: typography.allBold,
        tabularDigits: typography.tabularDigits,
      ),
      radii: radii,
      spacing: spacing,
      brightness: brightness,
      highContrast: highContrast,
      reducedTransparency: reducedTransparency,
      reduceMotion: reduceMotion,
      animationSpeed: animationSpeed,
      appFontScale: appFontScale,
      artworkAccent: artworkAccent,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynThemeData &&
          other.preset == preset &&
          other.colors == colors &&
          other.typography == typography &&
          other.radii == radii &&
          other.spacing == spacing &&
          other.brightness == brightness &&
          other.highContrast == highContrast &&
          other.reducedTransparency == reducedTransparency &&
          other.reduceMotion == reduceMotion &&
          other.animationSpeed == animationSpeed &&
          other.appFontScale == appFontScale &&
          other.artworkAccent == artworkAccent;

  @override
  int get hashCode => Object.hash(
    preset,
    colors,
    typography,
    radii,
    spacing,
    brightness,
    highContrast,
    reducedTransparency,
    reduceMotion,
    animationSpeed,
    appFontScale,
    artworkAccent,
  );
}

/// Inherited theme scope delivering [VynThemeData] throughout the widget tree.
class VynTheme extends InheritedWidget {
  const VynTheme({super.key, required this.data, required super.child});

  final VynThemeData data;

  static VynThemeData? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<VynTheme>()?.data;

  static VynThemeData of(BuildContext context) {
    final found = maybeOf(context);
    assert(found != null, 'No VynTheme found in widget tree');
    return found ??
        VynThemeData.resolve(
          preset: VynThemePreset.fallbackDefault,
          brightness: Brightness.dark,
        );
  }

  @override
  bool updateShouldNotify(VynTheme oldWidget) => data != oldWidget.data;
}
