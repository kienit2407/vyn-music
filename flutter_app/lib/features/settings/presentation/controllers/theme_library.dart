import 'dart:convert';

import '../../../../design_system/colors/vyn_preset_registry.dart';
import '../../../../design_system/colors/vyn_theme_preset.dart';

/// Immutable outcome of parsing an imported theme JSON payload.
class ThemeImportValidation {
  const ThemeImportValidation.accepted({
    required this.preset,
    required this.canonicalJson,
  }) : error = null;

  const ThemeImportValidation.rejected(this.error)
    : preset = null,
      canonicalJson = null;

  final VynThemePreset? preset;

  /// Canonical JSON string preserving every decoded field and value.
  final String? canonicalJson;
  final String? error;

  bool get isAccepted => preset != null && canonicalJson != null;
}

/// Pure lookup/validation helpers for the 30 bundled presets plus custom
/// lossless theme JSON payloads.
abstract final class ThemeLibrary {
  /// Safety cap for a single imported theme JSON payload (256 KiB UTF-8).
  static const int maxThemeJsonBytes = 256 * 1024;

  /// Upper bound on stored custom theme presets to prevent unbounded bloat.
  static const int maxCustomThemes = 50;

  static final RegExp _customIdPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$');

  /// Parses persisted custom theme JSON payloads, safely skipping invalid ones.
  static List<VynThemePreset> customPresets(List<String> customThemeJson) {
    final result = <VynThemePreset>[];
    final seen = <String>{};
    for (final raw in customThemeJson) {
      final preset = VynThemePreset.tryParseJsonString(raw);
      if (preset == null) continue;
      if (VynPresetRegistry.bundledPresetIds.contains(preset.id)) continue;
      if (seen.add(preset.id)) result.add(preset);
    }
    return List<VynThemePreset>.unmodifiable(result);
  }

  /// Combines bundled presets and custom presets without duplicate IDs.
  static List<VynThemePreset> combined({
    required List<VynThemePreset> bundled,
    required List<String> customThemeJson,
  }) {
    final bundledIds = <String>{for (final p in bundled) p.id};
    final result = <VynThemePreset>[...bundled];
    for (final custom in customPresets(customThemeJson)) {
      if (!bundledIds.contains(custom.id)) result.add(custom);
    }
    return List<VynThemePreset>.unmodifiable(result);
  }

  static VynThemePreset resolve(
    String id, {
    required List<VynThemePreset> bundled,
    required List<String> customThemeJson,
  }) {
    final all = combined(bundled: bundled, customThemeJson: customThemeJson);
    return VynPresetRegistry.resolve(id, all);
  }

  /// Returns the lossless JSON for any bundled or custom preset ID.
  static String? exportJson(
    String id, {
    required List<VynThemePreset> bundled,
    required List<String> customThemeJson,
  }) {
    for (final preset in combined(
      bundled: bundled,
      customThemeJson: customThemeJson,
    )) {
      if (preset.id == id) return preset.toExportJson();
    }
    return null;
  }

  /// Validates a user-imported theme JSON payload without mutating state.
  ///
  /// Rules:
  /// - Must be a JSON object with non-empty string `id` and `name`.
  /// - `id` must match `[A-Za-z0-9][A-Za-z0-9._-]{0,63}`.
  /// - `id` must not shadow one of the 30 bundled preset IDs.
  /// - All fields (including unknown/community fields) are preserved.
  static ThemeImportValidation validateImport(
    String raw, {
    List<String>? reservedIds,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return const ThemeImportValidation.rejected(
        'Paste theme JSON before importing.',
      );
    }
    if (utf8.encode(trimmed).length > maxThemeJsonBytes) {
      return const ThemeImportValidation.rejected(
        'Theme JSON exceeds the 256 KiB size limit.',
      );
    }
    Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      return const ThemeImportValidation.rejected(
        'Invalid theme JSON: could not parse the file.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      return const ThemeImportValidation.rejected(
        'Invalid theme JSON: expected a single JSON object.',
      );
    }
    final idValue = decoded['id'];
    final nameValue = decoded['name'];
    if (idValue is! String || idValue.trim().isEmpty) {
      return const ThemeImportValidation.rejected(
        'Theme JSON must include a non-empty string "id".',
      );
    }
    if (nameValue is! String || nameValue.trim().isEmpty) {
      return const ThemeImportValidation.rejected(
        'Theme JSON must include a non-empty string "name".',
      );
    }
    final id = idValue.trim();
    if (!_customIdPattern.hasMatch(id)) {
      return const ThemeImportValidation.rejected(
        'Theme "id" may only use letters, digits, dots, dashes, and underscores.',
      );
    }
    final reserved = reservedIds ?? VynPresetRegistry.bundledPresetIds;
    if (reserved.contains(id)) {
      return const ThemeImportValidation.rejected(
        'That ID belongs to a bundled preset. Choose a unique custom ID.',
      );
    }
    final preset = VynThemePreset.tryParseJsonString(
      trimmed,
      fallbackId: id,
    );
    if (preset == null) {
      return const ThemeImportValidation.rejected(
        'Invalid theme JSON: unsupported field structure.',
      );
    }
    // Force normalized identity while preserving every original field/value.
    final canonical = <String, dynamic>{...decoded};
    canonical['id'] = id;
    return ThemeImportValidation.accepted(
      preset: VynThemePreset.fromJson(canonical, fallbackId: id),
      canonicalJson: jsonEncode(canonical),
    );
  }
}
