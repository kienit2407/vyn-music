import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'vyn_theme_preset.dart';

/// Loads and indexes the 30 bundled Vyn theme presets from `assets/themes/presets/`.
///
/// Matches `src/preset.rs` ordering (`ytm-rs` first, `classic` second, then
/// alphabetical by preset display name) and fallback semantics.
abstract final class VynPresetRegistry {
  static const String defaultPresetId = 'ytm-rs';
  static const String classicPresetId = 'classic';

  /// Exact 30 bundled theme preset IDs enumerated in `docs/migration/ICON_INVENTORY.md`.
  static const List<String> bundledPresetIds = [
    'ad-nextgen',
    'apple-music',
    'apple-music-v3',
    'burn',
    'clarity-theme',
    'classic',
    'colorful-vocals',
    'darky',
    'dynamic-background',
    'eblp',
    'expressive',
    'fluent',
    'glassy-blur',
    'lucid',
    'lyric-glow',
    'material3',
    'minimal',
    'minimalism-music',
    'modern-player',
    'opacity-based-karaoke',
    'recover-theme',
    'spicy-for-ytm',
    'spinning-record',
    'spotifont',
    'spotlight',
    'sustain',
    'thejosueps-equal-tweaks-id',
    'wolfthee-theme-bytm',
    'youtube-tv-theme',
    'ytm-rs',
  ];

  static String assetPathFor(String id) => 'assets/themes/presets/$id.json';

  /// Loads all 30 bundled presets from [bundle] (defaults to [rootBundle]).
  /// Malformed or missing entries are safely skipped; if none load, returns
  /// `[VynThemePreset.fallbackDefault]`.
  static Future<List<VynThemePreset>> loadAll({AssetBundle? bundle}) async {
    final source = bundle ?? rootBundle;
    final loaded = <VynThemePreset>[];
    final seenIds = <String>{};

    for (final id in bundledPresetIds) {
      try {
        final raw = await source.loadString(assetPathFor(id));
        final preset = VynThemePreset.tryParseJsonString(raw, fallbackId: id);
        if (preset != null && seenIds.add(preset.id)) {
          loaded.add(preset);
        }
      } on FlutterError {
        // Safely skip missing asset in constrained test bundles.
      }
    }

    if (loaded.isEmpty) {
      return List<VynThemePreset>.unmodifiable([
        VynThemePreset.fallbackDefault,
      ]);
    }

    loaded.sort((a, b) {
      final rankDiff = _rank(a.id).compareTo(_rank(b.id));
      if (rankDiff != 0) return rankDiff;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return List<VynThemePreset>.unmodifiable(loaded);
  }

  /// Resolves a preset by [id], falling back to `ytm-rs` (or [VynThemePreset.fallbackDefault]).
  static VynThemePreset resolve(String id, List<VynThemePreset> presets) {
    for (final preset in presets) {
      if (preset.id == id) return preset;
    }
    for (final preset in presets) {
      if (preset.id == defaultPresetId) return preset;
    }
    return presets.isNotEmpty ? presets.first : VynThemePreset.fallbackDefault;
  }

  static int _rank(String id) => switch (id) {
    defaultPresetId => 0,
    classicPresetId => 1,
    _ => 2,
  };
}
