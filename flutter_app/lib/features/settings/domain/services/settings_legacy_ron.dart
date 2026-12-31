/// Adapter for the legacy eframe `app.ron` settings file (`src/main.rs`
/// `persistence_path: data_dir().join("app.ron")`, keys written by
/// `src/ui/mod.rs` via `storage.set_string`).
///
/// Produces an honest per-category [LegacyRonMigrationReport] covering:
/// - Theme & Font
/// - Playback & Content
/// - Equalizer / Audio
/// - Lyrics
/// - Playlists & History
/// - Account Session (explicitly requires signing in again via official OAuth
///   whenever legacy session/auth/cookie keys are present; never transfers
///   cookies or tokens across sandboxes per `MIGRATION_PLAN.md` §11.1).
library;

import '../entities/settings_appearance.dart';
import '../entities/settings_preferences.dart';

/// Per-category outcome reported transparently after inspecting `app.ron`.
enum LegacyMigrationItemStatus {
  migrated,
  notPresent,
  requiresManualImport,
  requiresSignInAgain,
}

extension LegacyMigrationItemStatusLabel on LegacyMigrationItemStatus {
  String get label => switch (this) {
    LegacyMigrationItemStatus.migrated => 'Migrated',
    LegacyMigrationItemStatus.notPresent => 'Not in file',
    LegacyMigrationItemStatus.requiresManualImport => 'Separate import',
    LegacyMigrationItemStatus.requiresSignInAgain => 'Sign in required',
  };
}

class LegacyMigrationItemReport {
  const LegacyMigrationItemReport({
    required this.category,
    required this.status,
    required this.detail,
  });

  final String category;
  final LegacyMigrationItemStatus status;
  final String detail;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LegacyMigrationItemReport &&
          other.category == category &&
          other.status == status &&
          other.detail == detail;

  @override
  int get hashCode => Object.hash(category, status, detail);
}

class LegacyRonMigrationReport {
  const LegacyRonMigrationReport({
    required this.snapshot,
    required this.items,
    required this.requiresSignInAgain,
    required this.migratedKeyCount,
    required this.ignoredKeyCount,
  });

  final SettingsSnapshotEntity snapshot;
  final List<LegacyMigrationItemReport> items;
  final bool requiresSignInAgain;
  final int migratedKeyCount;
  final int ignoredKeyCount;

  String get summaryMessage {
    final base = 'Imported legacy app.ron ($migratedKeyCount preference(s) migrated).';
    if (requiresSignInAgain) {
      return '$base Legacy account session could not be transferred — please sign in again.';
    }
    return base;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LegacyRonMigrationReport &&
          other.snapshot == snapshot &&
          other.requiresSignInAgain == requiresSignInAgain &&
          other.migratedKeyCount == migratedKeyCount &&
          other.ignoredKeyCount == ignoredKeyCount &&
          _itemsEqual(other.items, items);

  @override
  int get hashCode => Object.hash(
    snapshot,
    requiresSignInAgain,
    migratedKeyCount,
    ignoredKeyCount,
    Object.hashAll(items),
  );
}

bool _itemsEqual(
  List<LegacyMigrationItemReport> a,
  List<LegacyMigrationItemReport> b,
) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

abstract final class SettingsLegacyRonAdapter {
  static final RegExp _legacySessionKeyPattern = RegExp(
    r'(session|auth|oauth|cookie|token|account|user_id|email)',
    caseSensitive: false,
  );
  static final RegExp _legacyEqKeyPattern = RegExp(
    r'(^eq_|equalizer|audio_dsp|reverb|normalization)',
    caseSensitive: false,
  );
  static final RegExp _legacyLyricsKeyPattern = RegExp(
    r'(lyric|karaoke|romaniz|translat)',
    caseSensitive: false,
  );
  static final RegExp _legacyLibraryKeyPattern = RegExp(
    r'(playlist|history|listen_again|liked)',
    caseSensitive: false,
  );

  /// Parses legacy `app.ron` content into a [SettingsSnapshotEntity], or
  /// `null` when the content holds no recognizable settings.
  static SettingsSnapshotEntity? convert(String ronSource) =>
      migrate(ronSource)?.snapshot;

  /// Parses legacy `app.ron` and returns a full per-category migration report,
  /// or `null` when the input holds no recognizable Vyn keys.
  static LegacyRonMigrationReport? migrate(String ronSource) {
    final pairs = _parsePairs(ronSource);
    if (pairs.isEmpty) return null;

    var snapshot = const SettingsSnapshotEntity();
    var mapped = 0;
    final recognizedKeys = <String>{};
    final themeNotes = <String>[];
    final playbackNotes = <String>[];

    String? value(String key) => pairs[key];
    bool flag(String key) => value(key) == '1';

    final theme = value('theme');
    if (theme != null && theme.isNotEmpty) {
      mapped++;
      recognizedKeys.add('theme');
      themeNotes.add('theme=$theme');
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
        recognizedKeys.add('font');
        themeNotes.add('font=${match.displayName}');
        snapshot = snapshot.copyWith(
          appearance: snapshot.appearance.copyWith(fontOverride: match),
        );
      }
    }

    final appearance = value('appearance');
    if (appearance == 'light' || appearance == 'dark') {
      mapped++;
      recognizedKeys.add('appearance');
      themeNotes.add('mode=$appearance');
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
      recognizedKeys.add('language');
      snapshot = snapshot.copyWith(
        general: snapshot.general.copyWith(languageCode: language),
      );
    }

    if (pairs.containsKey('gapless')) {
      mapped++;
      recognizedKeys.add('gapless');
      playbackNotes.add('gapless=${flag('gapless') ? 'on' : 'off'}');
      snapshot = snapshot.copyWith(
        playback: snapshot.playback.copyWith(gaplessPlayback: flag('gapless')),
      );
    }
    final crossfadeSecs = value('crossfade_secs');
    if (crossfadeSecs != null) {
      final secs = int.tryParse(crossfadeSecs);
      if (secs != null) {
        mapped++;
        recognizedKeys.add('crossfade_secs');
        final clamped = secs.clamp(0, PlaybackSettingsEntity.maxCrossfadeSeconds);
        playbackNotes.add('crossfade=${clamped}s');
        snapshot = snapshot.copyWith(
          playback: snapshot.playback.copyWith(crossfadeSeconds: clamped),
        );
      }
    }
    if (pairs.containsKey('skip_silence')) {
      mapped++;
      recognizedKeys.add('skip_silence');
      playbackNotes.add('skip_silence=${flag('skip_silence') ? 'on' : 'off'}');
      snapshot = snapshot.copyWith(
        playback: snapshot.playback.copyWith(skipSilence: flag('skip_silence')),
      );
    }
    if (pairs.containsKey('keep_screen_on')) {
      mapped++;
      recognizedKeys.add('keep_screen_on');
      playbackNotes.add(
        'keep_screen_on=${flag('keep_screen_on') ? 'on' : 'off'}',
      );
      snapshot = snapshot.copyWith(
        playback: snapshot.playback.copyWith(keepScreenOn: flag('keep_screen_on')),
      );
    }
    if (pairs.containsKey('hide_explicit')) {
      mapped++;
      recognizedKeys.add('hide_explicit');
      playbackNotes.add('hide_explicit=${flag('hide_explicit') ? 'on' : 'off'}');
      snapshot = snapshot.copyWith(
        content: snapshot.content.copyWith(
          hideExplicitContent: flag('hide_explicit'),
        ),
      );
    }

    // Detect legacy non-settings categories for honest per-item reporting.
    final eqKeys = pairs.keys
        .where((k) => !recognizedKeys.contains(k) && _legacyEqKeyPattern.hasMatch(k))
        .toList();
    final lyricsKeys = pairs.keys
        .where((k) => !recognizedKeys.contains(k) && _legacyLyricsKeyPattern.hasMatch(k))
        .toList();
    final libraryKeys = pairs.keys
        .where((k) => !recognizedKeys.contains(k) && _legacyLibraryKeyPattern.hasMatch(k))
        .toList();
    final sessionKeys = pairs.keys
        .where((k) => !recognizedKeys.contains(k) && _legacySessionKeyPattern.hasMatch(k))
        .toList();

    final hasAnyVynSignal =
        mapped > 0 ||
        eqKeys.isNotEmpty ||
        lyricsKeys.isNotEmpty ||
        libraryKeys.isNotEmpty ||
        sessionKeys.isNotEmpty;
    if (!hasAnyVynSignal) return null;

    final requiresSignInAgain = sessionKeys.isNotEmpty;
    final accountedKeys = <String>{
      ...recognizedKeys,
      ...eqKeys,
      ...lyricsKeys,
      ...libraryKeys,
      ...sessionKeys,
    };

    final items = List<LegacyMigrationItemReport>.unmodifiable([
      LegacyMigrationItemReport(
        category: 'Theme & Font',
        status: themeNotes.isNotEmpty
            ? LegacyMigrationItemStatus.migrated
            : LegacyMigrationItemStatus.notPresent,
        detail: themeNotes.isNotEmpty
            ? themeNotes.join(', ')
            : 'No theme or font keys found in app.ron.',
      ),
      LegacyMigrationItemReport(
        category: 'Playback & Content',
        status: playbackNotes.isNotEmpty || recognizedKeys.contains('language')
            ? LegacyMigrationItemStatus.migrated
            : LegacyMigrationItemStatus.notPresent,
        detail: playbackNotes.isNotEmpty
            ? playbackNotes.join(', ')
            : recognizedKeys.contains('language')
            ? 'language=$language'
            : 'No playback or content keys found in app.ron.',
      ),
      LegacyMigrationItemReport(
        category: 'Equalizer & Audio',
        status: eqKeys.isNotEmpty
            ? LegacyMigrationItemStatus.requiresManualImport
            : LegacyMigrationItemStatus.notPresent,
        detail: eqKeys.isNotEmpty
            ? 'Detected ${eqKeys.length} legacy EQ/audio key(s); review in Audio DSP (/audio).'
            : 'No legacy EQ/audio keys present.',
      ),
      LegacyMigrationItemReport(
        category: 'Lyrics',
        status: lyricsKeys.isNotEmpty
            ? LegacyMigrationItemStatus.requiresManualImport
            : LegacyMigrationItemStatus.notPresent,
        detail: lyricsKeys.isNotEmpty
            ? 'Detected ${lyricsKeys.length} legacy lyrics key(s); verify offset & sources in Lyrics settings.'
            : 'No legacy lyrics keys present.',
      ),
      LegacyMigrationItemReport(
        category: 'Playlists & History',
        status: libraryKeys.isNotEmpty
            ? LegacyMigrationItemStatus.requiresManualImport
            : LegacyMigrationItemStatus.notPresent,
        detail: libraryKeys.isNotEmpty
            ? 'Detected ${libraryKeys.length} legacy playlist/history key(s); import playlists via M3U/CSV/XML in Library.'
            : 'No playlist or history keys stored in app.ron.',
      ),
      LegacyMigrationItemReport(
        category: 'Account Session',
        status: requiresSignInAgain
            ? LegacyMigrationItemStatus.requiresSignInAgain
            : LegacyMigrationItemStatus.notPresent,
        detail: requiresSignInAgain
            ? 'Legacy session/auth keys were NOT transferred. Please sign in again with official OAuth.'
            : 'No legacy session keys present.',
      ),
    ]);

    return LegacyRonMigrationReport(
      snapshot: snapshot,
      items: items,
      requiresSignInAgain: requiresSignInAgain,
      migratedKeyCount: mapped,
      ignoredKeyCount: pairs.length - accountedKeys.length,
    );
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
