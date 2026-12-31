/// Adapter for the legacy eframe `app.ron` settings file (`src/main.rs`
/// `persistence_path: data_dir().join("app.ron")`, keys written by
/// `src/ui/mod.rs` via `storage.set_string`).
///
/// The legacy file is a RON map of string pairs, e.g.
/// `AppSettings(\n    "theme": "midnight",\n    "gapless": "1",\n)`.
/// Booleans are stored as "1"/"0", numbers as decimal strings.
///
/// This adapter reads only the keys that map onto the Flutter snapshot and
/// ignores everything else (window state, audio device, vault entries).
/// Unknown or malformed input yields `null` honestly — never a partial guess.
library;

import '../entities/settings_appearance.dart';
import '../entities/settings_preferences.dart';

abstract final class SettingsLegacyRonAdapter {
  /// Parses legacy `app.ron` content into a [SettingsSnapshotEntity], or
  /// `null` when the content holds no recognizable settings.
  static SettingsSnapshotEntity? convert(String ronSource) {
    final pairs = _parsePairs(ronSource);
    if (pairs.isEmpty) return null;

    var snapshot = const SettingsSnapshotEntity();
    var mapped = 0;

    String? value(String key) => pairs[key];
    bool flag(String key) => value(key) == '1';

    final theme = value('theme');
    if (theme != null && theme.isNotEmpty) {
      mapped++;
      snapshot = snapshot.copyWith(
        appearance: snapshot.appearance.copyWith(
          selectedThemePresetId: theme,
        ),
      );
    }

    final font = value('font');
    if (font != null && font.isNotEmpty) {
      final match = _fontChoice(font);
      if (match != null) {
        mapped++;
        snapshot = snapshot.copyWith(
          appearance: snapshot.appearance.copyWith(fontOverride: match),
        );
      }
    }

    final appearance = value('appearance');
    if (appearance == 'light' || appearance == 'dark') {
      mapped++;
      snapshot = snapshot.copyWith(
        appearance: snapshot.appearance.copyWith(
          brightnessMode: appearance == 'light'
              ? SettingsBrightnessMode.light
              : SettingsBrightnessMode.dark,
        ),
      );
    }

    final language = value('language');
    if (language != null && language.isNotEmpty) {
      mapped++;
      snapshot = snapshot.copyWith(
        general: snapshot.general.copyWith(languageCode: language),
      );
    }

    if (pairs.containsKey('gapless')) {
      mapped++;
      snapshot = snapshot.copyWith(
        playback: snapshot.playback.copyWith(gaplessPlayback: flag('gapless')),
      );
    }
    final crossfadeSecs = value('crossfade_secs');
    if (crossfadeSecs != null) {
      final secs = int.tryParse(crossfadeSecs);
      if (secs != null) {
        mapped++;
        snapshot = snapshot.copyWith(
          playback: snapshot.playback.copyWith(crossfadeSeconds: secs),
        );
      }
    }
    if (pairs.containsKey('skip_silence')) {
      mapped++;
      snapshot = snapshot.copyWith(
        playback: snapshot.playback.copyWith(skipSilence: flag('skip_silence')),
      );
    }
    if (pairs.containsKey('keep_screen_on')) {
      mapped++;
      snapshot = snapshot.copyWith(
        playback: snapshot.playback.copyWith(keepScreenOn: flag('keep_screen_on')),
      );
    }
    if (pairs.containsKey('hide_explicit')) {
      mapped++;
      snapshot = snapshot.copyWith(
        content: snapshot.content.copyWith(hideExplicitContent: flag('hide_explicit')),
      );
    }

    // A file whose keys are all unrecognized holds no recognizable settings.
    return mapped == 0 ? null : snapshot;
  }

  static SettingsFontChoice? _fontChoice(String name) {
    for (final choice in SettingsFontChoice.values) {
      if (choice.displayName.toLowerCase() == name.toLowerCase()) {
        return choice;
      }
    }
    return null;
  }

  /// Extracts `"key": "value"` (or `"key":"value"`) pairs, tolerating RON
  /// wrappers, trailing commas and whitespace.
  static Map<String, String> _parsePairs(String source) {
    final out = <String, String>{};
    final pattern = RegExp(r'"((?:[^"\\]|\\.)*)"\s*:\s*"((?:[^"\\]|\\.)*)"');
    for (final match in pattern.allMatches(source)) {
      final key = _unescape(match.group(1)!);
      final value = _unescape(match.group(2)!);
      out[key] = value;
    }
    return out;
  }

  static String _unescape(String raw) =>
      raw.replaceAll(r'\"', '"').replaceAll(r'\\', r'\');
}