import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'vyn_theme_preset.dart';

/// Canonical Vyn palette baseline matching `src/theme.rs` while guaranteeing
/// accessible WCAG 2.1 contrast across Light, Dark, Artwork-derived, High Contrast,
/// and Reduced Transparency modes.
abstract final class VynPaletteBaseline {
  static const Color darkBackground = Color(0xFF0C0A0E);
  static const Color darkSurface = Color(0xFF1C1820);
  static const Color darkSurfaceElevated = Color(0xFF231F28);
  static const Color darkMenu = Color(0xFF26222A);
  static const Color darkText = Color(0xFFF2F0F5);
  static const Color darkTextDim = Color(0xFFB2ACBA);
  static const Color darkTextFaint = Color(0xFF8C8696);

  static const Color lightBackground = Color(0xFFF6F4F8);
  static const Color lightSurface = Color(0xFFFCFBFD);
  static const Color lightSurfaceElevated = Color(0xFFFFFFFF);
  static const Color lightMenu = Color(0xFFFFFFFF);
  static const Color lightText = Color(0xFF16141A);
  static const Color lightTextDim = Color(0xFF56525E);
  static const Color lightTextFaint = Color(0xFF6B6675);

  /// Signature Vyn warm crimson fallback when no cover accent is available.
  static const Color signatureRed = Color(0xFFFF3048);

  /// Semantic status colors tuned for legibility on dark and light surfaces.
  static const Color errorDark = Color(0xFFFF6B7A);
  static const Color errorLight = Color(0xFFC41E3A);
  static const Color warningDark = Color(0xFFFFC15E);
  static const Color warningLight = Color(0xFF9A5B00);
  static const Color successDark = Color(0xFF4ADE80);
  static const Color successLight = Color(0xFF157347);
}

/// Pure WCAG 2.1 contrast and color synthesis helpers used by [VynColorTokens].
abstract final class VynContrastUtils {
  /// Parses `#rrggbb` or `#aarrggbb` into a [Color], returning `null` on invalid input.
  static Color? parseHex(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (!trimmed.startsWith('#')) return null;
    final hex = trimmed.substring(1);
    if (hex.length == 6) {
      final value = int.tryParse(hex, radix: 16);
      if (value == null) return null;
      return Color(0xFF000000 | value);
    }
    if (hex.length == 8) {
      final value = int.tryParse(hex, radix: 16);
      if (value == null) return null;
      return Color(value);
    }
    return null;
  }

  /// Resolves a preset color token (`"accent"`, `"cover"`, `"white"`, or `#rrggbb`).
  static Color parsePresetColor(
    String? raw, {
    required Color accent,
    Color fallback = const Color(0xFFFFFFFF),
  }) {
    final value = raw?.trim().toLowerCase() ?? '';
    if (value.isEmpty || value == 'white') return fallback;
    if (value == 'accent' || value == 'cover') return accent;
    return parseHex(value) ?? fallback;
  }

  /// Matches `src/preset.rs::derived_light`: near-white carrying a trace of dark hue.
  static Color deriveLightBackground(Color dark) {
    int tint(int channel) => 243 + (channel * 9 ~/ 255);
    return Color.fromARGB(
      0xFF,
      tint(_channelInt(dark.r)),
      tint(_channelInt(dark.g)),
      tint(_channelInt(dark.b)),
    );
  }

  /// WCAG 2.1 / IEC 61966-2-1 relative luminance in `[0.0, 1.0]`.
  static double relativeLuminance(Color color) {
    double linearize(double c) {
      return c <= 0.04045
          ? c / 12.92
          : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
    }

    final r = linearize(color.r);
    final g = linearize(color.g);
    final b = linearize(color.b);
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
  }

  /// WCAG 2.1 contrast ratio in `[1.0, 21.0]`.
  static double contrastRatio(Color a, Color b) {
    final la = relativeLuminance(a);
    final lb = relativeLuminance(b);
    final lighter = math.max(la, lb);
    final darker = math.min(la, lb);
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// Selects crisp dark or light foreground ink over [background].
  static Color onColorFor(Color background, {bool highContrast = false}) {
    const darkInk = Color(0xFF0F0D12);
    const pureBlack = Color(0xFF000000);
    const lightInk = Color(0xFFFFFFFF);
    final candidateDark = highContrast ? pureBlack : darkInk;
    return contrastRatio(lightInk, background) >=
            contrastRatio(candidateDark, background)
        ? lightInk
        : candidateDark;
  }

  /// Adjusts [foreground] toward light or dark until it meets [minRatio] over [background].
  static Color ensureContrast(
    Color foreground,
    Color background, {
    double minRatio = 4.5,
  }) {
    return ensureContrastOverAll(
      foreground,
      [background],
      minRatio: minRatio,
    );
  }

  /// Adjusts [foreground] toward the highest-contrast ink polarity until it meets
  /// [minRatio] simultaneously over every surface in [backgrounds].
  static Color ensureContrastOverAll(
    Color foreground,
    List<Color> backgrounds, {
    double minRatio = 4.5,
    Brightness? preferredSurfaceBrightness,
  }) {
    assert(backgrounds.isNotEmpty);
    final opaqueFg = foreground.withValues(alpha: 1.0);
    final opaqueBgs = [
      for (final bg in backgrounds) bg.withValues(alpha: 1.0),
    ];

    bool passesAll(Color candidate) {
      for (final bg in opaqueBgs) {
        if (contrastRatio(candidate, bg) < minRatio) return false;
      }
      return true;
    }

    if (passesAll(opaqueFg)) {
      return opaqueFg;
    }

    final target = preferredSurfaceBrightness != null
        ? (preferredSurfaceBrightness == Brightness.dark
              ? const Color(0xFFFFFFFF)
              : const Color(0xFF000000))
        : onColorFor(opaqueBgs.first, highContrast: true);

    var low = 0.0;
    var high = 1.0;
    var best = target;
    for (var i = 0; i < 20; i++) {
      final mid = (low + high) / 2.0;
      final candidate = Color.lerp(opaqueFg, target, mid)!;
      if (passesAll(candidate)) {
        best = candidate;
        high = mid;
      } else {
        low = mid;
      }
    }
    return best;
  }

  /// Blends a translucent foreground over an opaque backdrop to compute effective color.
  static Color alphaBlend(Color foreground, Color background) {
    return Color.alphaBlend(foreground, background);
  }

  static int _channelInt(double normalized) =>
      (normalized * 255.0).round().clamp(0, 255);
}

/// Typed color tokens for every Vyn surface, ink, glass tint, and interactive state.
@immutable
class VynColorTokens {
  const VynColorTokens({
    required this.brightness,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.menuSurface,
    required this.glassTint,
    required this.glassBorder,
    required this.glassHighlight,
    required this.textPrimary,
    required this.textSecondary,
    required this.textFaint,
    required this.onPrimary,
    required this.accent,
    required this.accentMuted,
    required this.onAccent,
    required this.divider,
    required this.focusRing,
    required this.error,
    required this.warning,
    required this.success,
    required this.disabledSurface,
    required this.disabledForeground,
    required this.highContrast,
    required this.reducedTransparency,
  });

  final Brightness brightness;
  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color menuSurface;
  final Color glassTint;
  final Color glassBorder;
  final Color glassHighlight;
  final Color textPrimary;
  final Color textSecondary;
  final Color textFaint;
  final Color onPrimary;
  final Color accent;
  final Color accentMuted;
  final Color onAccent;
  final Color divider;
  final Color focusRing;
  final Color error;
  final Color warning;
  final Color success;
  final Color disabledSurface;
  final Color disabledForeground;
  final bool highContrast;
  final bool reducedTransparency;

  bool get isDark => brightness == Brightness.dark;
  bool get isLight => brightness == Brightness.light;

  /// Synthesizes full semantic tokens from a [VynThemePreset], runtime [brightness],
  /// optional [artworkAccent], and accessibility settings.
  factory VynColorTokens.fromPreset(
    VynThemePreset preset, {
    required Brightness brightness,
    Color? artworkAccent,
    bool highContrast = false,
    bool reducedTransparency = false,
  }) {
    final isDark = brightness == Brightness.dark;
    final darkSolid =
        VynContrastUtils.parseHex(preset.background.solid) ??
        VynPaletteBaseline.darkBackground;

    final rawBackground = isDark
        ? darkSolid
        : (VynContrastUtils.parseHex(preset.background.solidLight) ??
              VynContrastUtils.deriveLightBackground(darkSolid));

    final background = highContrast
        ? (isDark ? const Color(0xFF000000) : const Color(0xFFFFFFFF))
        : rawBackground;

    // 1. Compute all opaque & effective glass surfaces first so every ink, accent,
    //    and status token is guaranteed legible across ALL surfaces.
    final baseInkAnchor = isDark
        ? const Color(0xFFFFFFFF)
        : const Color(0xFF000000);
    final baseSurface = isDark
        ? Color.lerp(background, baseInkAnchor, highContrast ? 0.08 : 0.06)!
        : Color.lerp(background, const Color(0xFFFFFFFF), 0.72)!;
    final surface = artworkAccent != null && !highContrast
        ? Color.lerp(baseSurface, artworkAccent, isDark ? 0.05 : 0.03)!
        : baseSurface;

    final surfaceElevated = isDark
        ? Color.lerp(surface, baseInkAnchor, highContrast ? 0.08 : 0.05)!
        : Color.lerp(background, const Color(0xFFFFFFFF), 0.92)!;

    final rawMenuBase = isDark
        ? (VynContrastUtils.parseHex(preset.app.menuColor) ??
              VynPaletteBaseline.darkMenu)
        : VynPaletteBaseline.lightMenu;
    final menuSurface = highContrast
        ? (isDark ? const Color(0xFF141418) : const Color(0xFFFFFFFF))
        : Color.lerp(rawMenuBase, surfaceElevated, isDark ? 0.25 : 0.15)!;

    final rawBarColor = isDark
        ? (VynContrastUtils.parseHex(preset.chrome.barColor) ?? surfaceElevated)
        : VynPaletteBaseline.lightSurfaceElevated;
    final tintedGlassBase = artworkAccent != null && !highContrast
        ? Color.lerp(rawBarColor, artworkAccent, isDark ? 0.12 : 0.06)!
        : rawBarColor;

    // True opaque fallback (`alpha == 1.0`) when Reduce Transparency or High Contrast is on.
    final glassAlpha = (reducedTransparency || highContrast)
        ? 1.0
        : (isDark
              ? (preset.app.barAlpha * 0.62).clamp(0.42, 0.78)
              : (preset.app.barAlpha * 0.72).clamp(0.58, 0.86));

    final glassTint = tintedGlassBase.withValues(alpha: glassAlpha);
    final effectiveGlass = VynContrastUtils.alphaBlend(glassTint, background);

    final allSurfaces = <Color>[
      background,
      surface,
      surfaceElevated,
      menuSurface,
      effectiveGlass,
    ];

    // 2. Enforce WCAG AA (>= 4.5:1) / High Contrast AAA (>= 7.0:1) across ALL surfaces.
    final minPrimaryContrast = highContrast ? 7.0 : 4.5;
    final minSecondaryContrast = highContrast ? 7.0 : 4.5;
    final minFaintContrast = highContrast ? 4.5 : 3.2;
    final minAccentContrast = highContrast ? 4.5 : 3.1;

    final rawTextPrimary = isDark
        ? (VynContrastUtils.parseHex(preset.app.textColor) ??
              VynPaletteBaseline.darkText)
        : VynPaletteBaseline.lightText;
    final textPrimary = VynContrastUtils.ensureContrastOverAll(
      rawTextPrimary,
      allSurfaces,
      minRatio: minPrimaryContrast,
      preferredSurfaceBrightness: brightness,
    );

    final rawTextSecondary = isDark
        ? (VynContrastUtils.parseHex(preset.app.textDim) ??
              VynPaletteBaseline.darkTextDim)
        : VynPaletteBaseline.lightTextDim;
    final textSecondary = VynContrastUtils.ensureContrastOverAll(
      rawTextSecondary,
      allSurfaces,
      minRatio: minSecondaryContrast,
      preferredSurfaceBrightness: brightness,
    );

    final textFaint = VynContrastUtils.ensureContrastOverAll(
      isDark
          ? VynPaletteBaseline.darkTextFaint
          : VynPaletteBaseline.lightTextFaint,
      allSurfaces,
      minRatio: minFaintContrast,
      preferredSurfaceBrightness: brightness,
    );

    // 3. Resolve accent & status tokens with full cross-surface contrast protection.
    final fallbackAccent = artworkAccent ?? VynPaletteBaseline.signatureRed;
    final rawAccent = preset.resolveAccent(fallbackAccent);
    final accent = VynContrastUtils.ensureContrastOverAll(
      rawAccent,
      allSurfaces,
      minRatio: minAccentContrast,
      preferredSurfaceBrightness: brightness,
    );
    final onAccent = VynContrastUtils.onColorFor(
      accent,
      highContrast: highContrast,
    );
    final onPrimary = VynContrastUtils.onColorFor(
      textPrimary,
      highContrast: highContrast,
    );

    final accentMuted = accent.withValues(
      alpha: highContrast ? 0.28 : (isDark ? 0.18 : 0.14),
    );

    final glassBorder = highContrast
        ? textPrimary.withValues(alpha: 0.72)
        : (isDark
              ? const Color(0xFFFFFFFF).withValues(alpha: 0.14)
              : const Color(0xFF16141A).withValues(alpha: 0.12));

    final glassHighlight = highContrast
        ? const Color(0x00000000)
        : (isDark
              ? const Color(0xFFFFFFFF).withValues(alpha: 0.22)
              : const Color(0xFFFFFFFF).withValues(alpha: 0.65));

    final divider = highContrast
        ? textPrimary.withValues(alpha: 0.45)
        : textPrimary.withValues(alpha: isDark ? 0.10 : 0.11);

    final focusRing = VynContrastUtils.ensureContrastOverAll(
      preset.app.controls.focusColor != null
          ? VynContrastUtils.parsePresetColor(
              preset.app.controls.focusColor,
              accent: accent,
              fallback: accent,
            )
          : accent,
      allSurfaces,
      minRatio: highContrast ? 7.0 : 4.5,
      preferredSurfaceBrightness: brightness,
    );

    final error = VynContrastUtils.ensureContrastOverAll(
      isDark ? VynPaletteBaseline.errorDark : VynPaletteBaseline.errorLight,
      allSurfaces,
      minRatio: minPrimaryContrast,
      preferredSurfaceBrightness: brightness,
    );
    final warning = VynContrastUtils.ensureContrastOverAll(
      isDark ? VynPaletteBaseline.warningDark : VynPaletteBaseline.warningLight,
      allSurfaces,
      minRatio: minPrimaryContrast,
      preferredSurfaceBrightness: brightness,
    );
    final success = VynContrastUtils.ensureContrastOverAll(
      isDark ? VynPaletteBaseline.successDark : VynPaletteBaseline.successLight,
      allSurfaces,
      minRatio: minPrimaryContrast,
      preferredSurfaceBrightness: brightness,
    );

    final disabledSurface = isDark
        ? textPrimary.withValues(alpha: 0.06)
        : textPrimary.withValues(alpha: 0.05);
    final disabledForeground = textFaint;

    return VynColorTokens(
      brightness: brightness,
      background: background,
      surface: surface,
      surfaceElevated: surfaceElevated,
      menuSurface: menuSurface,
      glassTint: glassTint,
      glassBorder: glassBorder,
      glassHighlight: glassHighlight,
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      textFaint: textFaint,
      onPrimary: onPrimary,
      accent: accent,
      accentMuted: accentMuted,
      onAccent: onAccent,
      divider: divider,
      focusRing: focusRing,
      error: error,
      warning: warning,
      success: success,
      disabledSurface: disabledSurface,
      disabledForeground: disabledForeground,
      highContrast: highContrast,
      reducedTransparency: reducedTransparency,
    );
  }

  /// Smoothly interpolates between two token palettes for 350–500ms theme crossfades.
  static VynColorTokens lerp(VynColorTokens a, VynColorTokens b, double t) {
    if (identical(a, b) || t <= 0.0) return a;
    if (t >= 1.0) return b;
    return VynColorTokens(
      brightness: t < 0.5 ? a.brightness : b.brightness,
      background: Color.lerp(a.background, b.background, t)!,
      surface: Color.lerp(a.surface, b.surface, t)!,
      surfaceElevated: Color.lerp(a.surfaceElevated, b.surfaceElevated, t)!,
      menuSurface: Color.lerp(a.menuSurface, b.menuSurface, t)!,
      glassTint: Color.lerp(a.glassTint, b.glassTint, t)!,
      glassBorder: Color.lerp(a.glassBorder, b.glassBorder, t)!,
      glassHighlight: Color.lerp(a.glassHighlight, b.glassHighlight, t)!,
      textPrimary: Color.lerp(a.textPrimary, b.textPrimary, t)!,
      textSecondary: Color.lerp(a.textSecondary, b.textSecondary, t)!,
      textFaint: Color.lerp(a.textFaint, b.textFaint, t)!,
      onPrimary: Color.lerp(a.onPrimary, b.onPrimary, t)!,
      accent: Color.lerp(a.accent, b.accent, t)!,
      accentMuted: Color.lerp(a.accentMuted, b.accentMuted, t)!,
      onAccent: Color.lerp(a.onAccent, b.onAccent, t)!,
      divider: Color.lerp(a.divider, b.divider, t)!,
      focusRing: Color.lerp(a.focusRing, b.focusRing, t)!,
      error: Color.lerp(a.error, b.error, t)!,
      warning: Color.lerp(a.warning, b.warning, t)!,
      success: Color.lerp(a.success, b.success, t)!,
      disabledSurface: Color.lerp(a.disabledSurface, b.disabledSurface, t)!,
      disabledForeground: Color.lerp(
        a.disabledForeground,
        b.disabledForeground,
        t,
      )!,
      highContrast: t < 0.5 ? a.highContrast : b.highContrast,
      reducedTransparency: t < 0.5
          ? a.reducedTransparency
          : b.reducedTransparency,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is VynColorTokens &&
        other.brightness == brightness &&
        other.background == background &&
        other.surface == surface &&
        other.surfaceElevated == surfaceElevated &&
        other.menuSurface == menuSurface &&
        other.glassTint == glassTint &&
        other.glassBorder == glassBorder &&
        other.glassHighlight == glassHighlight &&
        other.textPrimary == textPrimary &&
        other.textSecondary == textSecondary &&
        other.textFaint == textFaint &&
        other.onPrimary == onPrimary &&
        other.accent == accent &&
        other.accentMuted == accentMuted &&
        other.onAccent == onAccent &&
        other.divider == divider &&
        other.focusRing == focusRing &&
        other.error == error &&
        other.warning == warning &&
        other.success == success &&
        other.disabledSurface == disabledSurface &&
        other.disabledForeground == disabledForeground &&
        other.highContrast == highContrast &&
        other.reducedTransparency == reducedTransparency;
  }

  @override
  int get hashCode => Object.hashAll([
    brightness,
    background,
    surface,
    surfaceElevated,
    menuSurface,
    glassTint,
    glassBorder,
    glassHighlight,
    textPrimary,
    textSecondary,
    textFaint,
    onPrimary,
    accent,
    accentMuted,
    onAccent,
    divider,
    focusRing,
    error,
    warning,
    success,
    disabledSurface,
    disabledForeground,
    highContrast,
    reducedTransparency,
  ]);
}
