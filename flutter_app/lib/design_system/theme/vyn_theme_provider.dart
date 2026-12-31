import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../colors/vyn_preset_registry.dart';
import '../colors/vyn_theme_preset.dart';
import '../typography/vyn_typography.dart';
import 'vyn_theme_data.dart';

/// User-controlled appearance preferences layered over OS accessibility traits.
@immutable
class VynThemePreferences {
  const VynThemePreferences({
    this.presetId = VynPresetRegistry.defaultPresetId,
    this.brightnessOverride,
    this.fontOverride,
    this.artworkAccent,
    this.reducedTransparency = false,
    this.highContrast = false,
    this.reduceMotion = false,
    this.animationSpeed = 1.0,
    this.appFontScale = 1.0,
    this.customPresets = const [],
  });

  final String presetId;
  final Brightness? brightnessOverride;
  final VynFontFamily? fontOverride;
  final Color? artworkAccent;
  final bool reducedTransparency;
  final bool highContrast;
  final bool reduceMotion;
  final double animationSpeed;
  final double appFontScale;

  /// User-imported custom theme presets preserved losslessly for selection.
  final List<VynThemePreset> customPresets;

  VynThemePreferences copyWith({
    String? presetId,
    Brightness? brightnessOverride,
    bool clearBrightnessOverride = false,
    VynFontFamily? fontOverride,
    bool clearFontOverride = false,
    Color? artworkAccent,
    bool clearArtworkAccent = false,
    bool? reducedTransparency,
    bool? highContrast,
    bool? reduceMotion,
    double? animationSpeed,
    double? appFontScale,
    List<VynThemePreset>? customPresets,
  }) {
    return VynThemePreferences(
      presetId: presetId ?? this.presetId,
      brightnessOverride: clearBrightnessOverride
          ? null
          : (brightnessOverride ?? this.brightnessOverride),
      fontOverride: clearFontOverride
          ? null
          : (fontOverride ?? this.fontOverride),
      artworkAccent: clearArtworkAccent
          ? null
          : (artworkAccent ?? this.artworkAccent),
      reducedTransparency: reducedTransparency ?? this.reducedTransparency,
      highContrast: highContrast ?? this.highContrast,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      animationSpeed: animationSpeed ?? this.animationSpeed,
      appFontScale: appFontScale ?? this.appFontScale,
      customPresets: customPresets != null
          ? List<VynThemePreset>.unmodifiable(customPresets)
          : this.customPresets,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynThemePreferences &&
          other.presetId == presetId &&
          other.brightnessOverride == brightnessOverride &&
          other.fontOverride == fontOverride &&
          other.artworkAccent == artworkAccent &&
          other.reducedTransparency == reducedTransparency &&
          other.highContrast == highContrast &&
          other.reduceMotion == reduceMotion &&
          other.animationSpeed == animationSpeed &&
          other.appFontScale == appFontScale &&
          listEquals(other.customPresets, customPresets);

  @override
  int get hashCode => Object.hash(
    presetId,
    brightnessOverride,
    fontOverride,
    artworkAccent,
    reducedTransparency,
    highContrast,
    reduceMotion,
    animationSpeed,
    appFontScale,
    Object.hashAll(customPresets),
  );
}

class VynThemePreferencesNotifier extends StateNotifier<VynThemePreferences> {
  VynThemePreferencesNotifier() : super(const VynThemePreferences());

  void selectPreset(String presetId) =>
      state = state.copyWith(presetId: presetId);

  void setBrightnessOverride(Brightness? brightness) => state = state.copyWith(
    brightnessOverride: brightness,
    clearBrightnessOverride: brightness == null,
  );

  void setFontOverride(VynFontFamily? font) => state = state.copyWith(
    fontOverride: font,
    clearFontOverride: font == null,
  );

  void setArtworkAccent(Color? accent) => state = state.copyWith(
    artworkAccent: accent,
    clearArtworkAccent: accent == null,
  );

  void setReducedTransparency(bool enabled) =>
      state = state.copyWith(reducedTransparency: enabled);

  void setHighContrast(bool enabled) =>
      state = state.copyWith(highContrast: enabled);

  void setReduceMotion(bool enabled) =>
      state = state.copyWith(reduceMotion: enabled);

  void setAnimationSpeed(double speed) => state = state.copyWith(
    animationSpeed: speed.isFinite ? speed.clamp(0.0, 2.0) : 1.0,
  );

  void setAppFontScale(double scale) => state = state.copyWith(
    appFontScale: scale.isFinite
        ? scale.clamp(
            VynTextScalePolicy.minAppPreferenceScale,
            VynTextScalePolicy.maxAppPreferenceScale,
          )
        : 1.0,
  );

  void setCustomPresets(List<VynThemePreset> presets) =>
      state = state.copyWith(customPresets: presets);

  /// Applies the full persisted Settings > Appearance snapshot atomically
  /// while preserving any live artwork accent signal.
  void applyAppearance({
    required String presetId,
    required Brightness? brightnessOverride,
    required VynFontFamily? fontOverride,
    required bool reducedTransparency,
    required bool highContrast,
    required bool reduceMotion,
    required double animationSpeed,
    required double appFontScale,
    required List<VynThemePreset> customPresets,
  }) {
    state = VynThemePreferences(
      presetId: presetId,
      brightnessOverride: brightnessOverride,
      fontOverride: fontOverride,
      artworkAccent: state.artworkAccent,
      reducedTransparency: reducedTransparency,
      highContrast: highContrast,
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
      customPresets: List<VynThemePreset>.unmodifiable(customPresets),
    );
  }
}

/// Async catalog of all 30 bundled presets loaded from `assets/themes/presets/`.
final bundledPresetsProvider = FutureProvider<List<VynThemePreset>>(
  (ref) => VynPresetRegistry.loadAll(),
);

/// Mutable appearance preferences for the active Flutter session.
final themePreferencesProvider =
    StateNotifierProvider<VynThemePreferencesNotifier, VynThemePreferences>(
      (ref) => VynThemePreferencesNotifier(),
    );

/// Canonical active theme provider (`MIGRATION_PLAN.md` §3.3).
/// Resolves immediately using [VynThemePreset.fallbackDefault] until bundled
/// presets finish loading, then reactively resolves any selected preset.
final activeThemeProvider = Provider<VynThemeData>((ref) {
  final prefs = ref.watch(themePreferencesProvider);
  final presetsAsync = ref.watch(bundledPresetsProvider);
  final bundled = presetsAsync.valueOrNull ?? [VynThemePreset.fallbackDefault];
  final bundledIds = {for (final p in bundled) p.id};
  final combined = <VynThemePreset>[
    ...bundled,
    for (final custom in prefs.customPresets)
      if (!bundledIds.contains(custom.id)) custom,
  ];
  final preset = VynPresetRegistry.resolve(prefs.presetId, combined);
  return VynThemeData.resolve(
    preset: preset,
    brightness: prefs.brightnessOverride ?? Brightness.dark,
    artworkAccent: prefs.artworkAccent,
    fontOverride: prefs.fontOverride,
    highContrast: prefs.highContrast,
    reducedTransparency: prefs.reducedTransparency,
    reduceMotion: prefs.reduceMotion,
    animationSpeed: prefs.animationSpeed,
    appFontScale: prefs.appFontScale,
  );
});
