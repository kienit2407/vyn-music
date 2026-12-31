import 'package:flutter/widgets.dart';

/// Five original bundled Vyn text font families (`MIGRATION_PLAN.md` §5.1).
/// Never includes an icon font; license notices are bundled alongside the TTFs.
enum VynFontFamily {
  inter(
    familyName: 'Inter',
    displayName: 'Inter',
    licenseAssetPath: 'assets/fonts/LICENSE-inter.txt',
  ),
  dmSans(
    familyName: 'DM Sans',
    displayName: 'DM Sans',
    licenseAssetPath: 'assets/fonts/LICENSE-dmsans.txt',
  ),
  figtree(
    familyName: 'Figtree',
    displayName: 'Figtree',
    licenseAssetPath: 'assets/fonts/LICENSE-figtree.txt',
  ),
  googleSansFlex(
    familyName: 'Google Sans Flex',
    displayName: 'Google Sans Flex',
    licenseAssetPath: 'assets/fonts/LICENSE-googlesansflex.txt',
  ),
  instrumentSans(
    familyName: 'Instrument Sans',
    displayName: 'Instrument Sans',
    licenseAssetPath: 'assets/fonts/LICENSE-instrumentsans.txt',
  );

  const VynFontFamily({
    required this.familyName,
    required this.displayName,
    required this.licenseAssetPath,
  });

  final String familyName;
  final String displayName;
  final String licenseAssetPath;

  /// Resolves a preset's `app.font` string to one of Vyn's 5 bundled families.
  static VynFontFamily fromPresetKey(String? raw) {
    final normalized = (raw ?? '')
        .trim()
        .toLowerCase()
        .replaceAll('_', ' ')
        .replaceAll('-', ' ');
    if (normalized.contains('dm sans') || normalized == 'dmsans') {
      return VynFontFamily.dmSans;
    }
    if (normalized.contains('figtree')) {
      return VynFontFamily.figtree;
    }
    if (normalized.contains('google sans')) {
      return VynFontFamily.googleSansFlex;
    }
    if (normalized.contains('instrument')) {
      return VynFontFamily.instrumentSans;
    }
    // Includes 'inter', 'sf pro display', 'segoe ui', or empty fallback.
    return VynFontFamily.inter;
  }
}

/// Non-accumulating text scale policy (`RESPONSIVE_SPEC.md`).
///
/// Combines OS accessibility scaling ([systemScaler]) with an optional user app
/// preference ([appPreferenceScale]) in one pure function so repeated settings
/// edits never compound zoom, and never clamps down OS accessibility `>= 2.0x`.
abstract final class VynTextScalePolicy {
  static const double minAppPreferenceScale = 0.85;
  static const double maxAppPreferenceScale = 1.5;

  static TextScaler resolve({
    required TextScaler systemScaler,
    double appPreferenceScale = 1.0,
  }) {
    // Always unwrap any prior _VynComposedTextScaler so nested scopes or repeated
    // preference edits never compound zoom.
    final baseScaler = systemScaler is _VynComposedTextScaler
        ? systemScaler.systemScaler
        : systemScaler;
    final safeAppScale = appPreferenceScale.isFinite
        ? appPreferenceScale.clamp(minAppPreferenceScale, maxAppPreferenceScale)
        : 1.0;
    if ((safeAppScale - 1.0).abs() < 0.001) {
      return baseScaler;
    }
    return _VynComposedTextScaler(
      systemScaler: baseScaler,
      appScale: safeAppScale,
    );
  }
}

@immutable
class _VynComposedTextScaler extends TextScaler {
  const _VynComposedTextScaler({
    required this.systemScaler,
    required this.appScale,
  });

  final TextScaler systemScaler;
  final double appScale;

  @override
  double scale(double fontSize) {
    assert(fontSize >= 0 && fontSize.isFinite);
    return systemScaler.scale(fontSize * appScale);
  }

  // Required by Flutter 3.41/3.50 abstract TextScaler contract; drop when
  // TextScaler.textScaleFactor is removed in a future Flutter major version.
  @Deprecated('Use TextScaler.scale instead.')
  @override
  double get textScaleFactor => systemScaler.scale(16.0 * appScale) / 16.0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _VynComposedTextScaler &&
          other.systemScaler == systemScaler &&
          other.appScale == appScale;

  @override
  int get hashCode => Object.hash(systemScaler, appScale);
}

/// Base typography scale aligned with `docs/migration/RESPONSIVE_SPEC.md`.
///
/// Sizes are fixed logical base points (phone vs tablet) BEFORE accessibility
/// text scaling — never multiplied by viewport width.
@immutable
class VynTypographyTokens {
  const VynTypographyTokens({
    required this.fontFamily,
    required this.isTablet,
    required this.allBold,
    required this.tabularDigits,
    required this.pageTitle,
    required this.sectionTitle,
    required this.songTitle,
    required this.artist,
    required this.navigation,
    required this.body,
    required this.bodySmall,
    required this.caption,
    required this.timestamp,
  });

  final VynFontFamily fontFamily;
  final bool isTablet;
  final bool allBold;
  final bool tabularDigits;

  /// Phone 29 / Tablet 31
  final TextStyle pageTitle;

  /// Phone 22 / Tablet 23
  final TextStyle sectionTitle;

  /// Phone 16 / Tablet 16.5
  final TextStyle songTitle;

  /// Phone 14 / Tablet 14.5
  final TextStyle artist;

  /// Phone 12 / Tablet 12.5
  final TextStyle navigation;

  /// Phone 15.5 / Tablet 15.5
  final TextStyle body;

  /// Secondary readable body text
  final TextStyle bodySmall;

  /// Auxiliary metadata and counts
  final TextStyle caption;

  /// Even-width digits for durations, seek readouts, and counters
  final TextStyle timestamp;

  factory VynTypographyTokens.create({
    required VynFontFamily fontFamily,
    required Color primaryColor,
    required Color secondaryColor,
    required Color faintColor,
    bool isTablet = false,
    bool allBold = false,
    bool tabularDigits = false,
  }) {
    final family = fontFamily.familyName;
    final features = tabularDigits
        ? const [FontFeature.tabularFigures()]
        : null;
    FontWeight weight(FontWeight base) => allBold ? FontWeight.w700 : base;

    return VynTypographyTokens(
      fontFamily: fontFamily,
      isTablet: isTablet,
      allBold: allBold,
      tabularDigits: tabularDigits,
      pageTitle: TextStyle(
        fontFamily: family,
        fontSize: isTablet ? 31.0 : 29.0,
        height: 1.18,
        letterSpacing: -0.025 * (isTablet ? 31.0 : 29.0),
        fontWeight: FontWeight.w700,
        color: primaryColor,
        fontFeatures: features,
      ),
      sectionTitle: TextStyle(
        fontFamily: family,
        fontSize: isTablet ? 23.0 : 22.0,
        height: 1.24,
        letterSpacing: -0.02 * (isTablet ? 23.0 : 22.0),
        fontWeight: FontWeight.w600,
        color: primaryColor,
        fontFeatures: features,
      ),
      songTitle: TextStyle(
        fontFamily: family,
        fontSize: isTablet ? 16.5 : 16.0,
        height: 1.28,
        letterSpacing: -0.01 * (isTablet ? 16.5 : 16.0),
        fontWeight: weight(FontWeight.w600),
        color: primaryColor,
        fontFeatures: features,
      ),
      artist: TextStyle(
        fontFamily: family,
        fontSize: isTablet ? 14.5 : 14.0,
        height: 1.32,
        fontWeight: weight(FontWeight.w400),
        color: secondaryColor,
        fontFeatures: features,
      ),
      navigation: TextStyle(
        fontFamily: family,
        fontSize: isTablet ? 12.5 : 12.0,
        height: 1.2,
        fontWeight: weight(FontWeight.w500),
        color: secondaryColor,
        fontFeatures: features,
      ),
      body: TextStyle(
        fontFamily: family,
        fontSize: 15.5,
        height: 1.45,
        fontWeight: weight(FontWeight.w400),
        color: primaryColor,
        fontFeatures: features,
      ),
      bodySmall: TextStyle(
        fontFamily: family,
        fontSize: isTablet ? 14.5 : 14.0,
        height: 1.4,
        fontWeight: weight(FontWeight.w400),
        color: secondaryColor,
        fontFeatures: features,
      ),
      caption: TextStyle(
        fontFamily: family,
        fontSize: isTablet ? 12.5 : 12.0,
        height: 1.35,
        fontWeight: weight(FontWeight.w500),
        color: faintColor,
        fontFeatures: features,
      ),
      timestamp: TextStyle(
        fontFamily: family,
        fontSize: isTablet ? 13.0 : 12.5,
        height: 1.25,
        fontWeight: weight(FontWeight.w500),
        color: secondaryColor,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynTypographyTokens &&
          other.fontFamily == fontFamily &&
          other.isTablet == isTablet &&
          other.allBold == allBold &&
          other.tabularDigits == tabularDigits &&
          other.pageTitle == pageTitle &&
          other.sectionTitle == sectionTitle &&
          other.songTitle == songTitle &&
          other.artist == artist &&
          other.navigation == navigation &&
          other.body == body &&
          other.bodySmall == bodySmall &&
          other.caption == caption &&
          other.timestamp == timestamp;

  @override
  int get hashCode => Object.hash(
    fontFamily,
    isTablet,
    allBold,
    tabularDigits,
    pageTitle,
    sectionTitle,
    songTitle,
    artist,
    navigation,
    body,
    bodySmall,
    caption,
    timestamp,
  );
}
