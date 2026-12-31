/// Pure-Dart versioned backup codec for Vyn Settings snapshots
/// (`MIGRATION_PLAN.md` §11.1, Phase 11 `[48]`).
///
/// Invariants:
/// - Every backup envelope carries an explicit `schemaVersion` and a stable
///   checksum over the canonical payload, so truncated or tampered files are
///   rejected honestly instead of being partially applied.
/// - Enforces size caps (2 MiB envelope, 256 KiB per custom theme) and strict
///   numeric/enum bounds clamping on decode.
/// - Import is idempotent: restoring the same backup twice leaves the state
///   identical, and unknown future schema versions are refused (no downgrade).
/// - Strictly secret-free and sensitive-path-free: account identity, tokens,
///   cookies, auth keys, and sensitive OS home/sandbox paths are stripped from
///   every serialized field and refused/redacted on export.
/// - Connections cannot be privilege-escalated to `authorizedConnected` by a
///   restored backup file.
library;

import 'dart:convert';

import '../entities/settings_appearance.dart';
import '../entities/settings_preferences.dart';

/// Outcome of decoding a backup envelope.
sealed class SettingsBackupImport {
  const SettingsBackupImport();
}

/// A valid, checksum-verified backup ready to apply.
final class SettingsBackupAccepted extends SettingsBackupImport {
  const SettingsBackupAccepted(this.snapshot, this.schemaVersion);

  final SettingsSnapshotEntity snapshot;
  final int schemaVersion;
}

/// A backup that could not be trusted; [reason] explains why honestly.
final class SettingsBackupRejected extends SettingsBackupImport {
  const SettingsBackupRejected(this.reason);

  final String reason;
}

/// Versioned, checksummed, secret-free backup codec.
abstract final class SettingsBackupCodec {
  /// Current backup schema version. Bump only with a matching reader branch.
  static const int schemaVersion = 1;

  /// Hard upper limit on backup payload size (2 MiB UTF-8).
  static const int maxBackupBytes = 2 * 1024 * 1024;

  /// Per-custom-theme size cap aligned with `ThemeLibrary.maxThemeJsonBytes`.
  static const int maxCustomThemeBytes = 256 * 1024;

  static const int maxCustomThemeCount = 50;

  static const String _app = 'vyn settings';

  static final RegExp _forbiddenKeyPattern = RegExp(
    r'(^|[_\-\.])(token|access_token|refresh_token|cookie|cookies|secret|password|passwd|authorization|oauth|session_key|private_key|api_key|credential|credentials)($|[_\-\.])',
    caseSensitive: false,
  );

  static final RegExp _sensitivePathPattern = RegExp(
    r'(/Users/[^\s"]+|/home/[^\s"]+|/var/mobile/[^\s"]+|/data/data/[^\s"]+|/data/user/[^\s"]+|[A-Za-z]:\\Users\\[^\s"]+)',
    caseSensitive: false,
  );

  /// Encodes [snapshot] into a canonical backup envelope (pretty JSON).
  ///
  /// Strips any forbidden secret keys or sensitive OS paths that could appear
  /// inside custom theme payloads before computing the integrity checksum.
  static String encode(SettingsSnapshotEntity snapshot) {
    final payload = _canonicalPayload(snapshot);
    final envelope = <String, Object?>{
      'app': _app,
      'schemaVersion': schemaVersion,
      'checksum': _checksum(payload),
      'payload': jsonDecode(payload) as Map<String, Object?>,
    };
    return const JsonEncoder.withIndent('  ').convert(envelope);
  }

  /// Decodes a backup envelope. Rejects on oversize input, bad shape, unknown
  /// app, future schema versions, forbidden secret keys, and checksum mismatch
  /// — never partially applies.
  static SettingsBackupImport decode(String source) {
    if (utf8.encode(source).length > maxBackupBytes) {
      return const SettingsBackupRejected(
        'Backup file exceeds the 2 MiB safety limit.',
      );
    }
    final Object? parsed;
    try {
      parsed = jsonDecode(source);
    } catch (_) {
      return const SettingsBackupRejected('This file is not valid JSON.');
    }
    if (parsed is! Map<String, Object?>) {
      return const SettingsBackupRejected('This file is not a settings backup.');
    }
    if (parsed['app'] != _app) {
      return const SettingsBackupRejected(
        'This file is not a Vyn settings backup.',
      );
    }
    final version = parsed['schemaVersion'];
    if (version is! int) {
      return const SettingsBackupRejected('Backup is missing its schema version.');
    }
    if (version < 1) {
      return const SettingsBackupRejected(
        'Backup schema version must be 1 or newer.',
      );
    }
    if (version > schemaVersion) {
      return SettingsBackupRejected(
        'Backup schema v$version is newer than this app (supports v$schemaVersion). '
        'Update Vyn before restoring it.',
      );
    }
    final payload = parsed['payload'];
    if (payload is! Map<String, Object?>) {
      return const SettingsBackupRejected('Backup payload is missing.');
    }
    final checksum = parsed['checksum'];
    final canonical = jsonEncode(payload);
    if (checksum is! String || checksum != _checksum(canonical)) {
      return const SettingsBackupRejected(
        'Checksum mismatch: the backup file was truncated or modified.',
      );
    }
    if (_containsForbiddenKey(payload)) {
      return const SettingsBackupRejected(
        'Backup contains forbidden credential or secret fields and was refused.',
      );
    }
    final snapshot = _snapshotFromPayload(payload);
    if (snapshot == null) {
      return const SettingsBackupRejected('Backup payload is corrupt.');
    }
    return SettingsBackupAccepted(snapshot, version);
  }

  /// Canonical JSON of the secret-free, sensitive-path-free preference payload.
  static String _canonicalPayload(SettingsSnapshotEntity s) {
    final safeCustomThemes = <String>[
      for (final raw in s.appearance.customThemeJson.take(maxCustomThemeCount))
        ..._sanitizeCustomThemeJson(raw),
    ];

    return jsonEncode({
      'playback': {
        'crossfadeSeconds': s.playback.crossfadeSeconds.clamp(
          0,
          PlaybackSettingsEntity.maxCrossfadeSeconds,
        ),
        'gaplessPlayback': s.playback.gaplessPlayback,
        'meteredQuality': s.playback.meteredQuality.name,
        'dataSaverEnabled': s.playback.dataSaverEnabled,
        'skipSilence': s.playback.skipSilence,
        'keepScreenOn': s.playback.keepScreenOn,
      },
      'content': {
        'hideExplicitContent': s.content.hideExplicitContent,
        'hiddenTrackIds': _sanitizeStringList(s.content.hiddenTrackIds),
        'hiddenArtistIds': _sanitizeStringList(s.content.hiddenArtistIds),
      },
      'general': {
        'languageCode': _validLanguageCode(s.general.languageCode),
        'speedDialEnabled': s.general.speedDialEnabled,
        'homeSections': [
          for (final section in s.general.homeSections)
            {
              'id': section.id,
              'label': _redactSensitivePaths(section.label),
              'visible': section.visible,
            },
        ],
      },
      'connections': [
        for (final c in s.connections)
          {
            'kind': c.kind.name,
            'name': c.name,
            // Backups never export active authenticated connection sessions.
            'status': ConnectionServiceStatus.unconfiguredUnavailable.name,
            'dataDisclosure': _redactSensitivePaths(c.dataDisclosure),
            'statusReason': _redactSensitivePaths(c.statusReason),
          },
      ],
      'nowPlayingAppearance': {
        'hideSecondaryMetadata': s.nowPlayingAppearance.hideSecondaryMetadata,
        'wrapLongTitles': s.nowPlayingAppearance.wrapLongTitles,
        'showPlaybackSource': s.nowPlayingAppearance.showPlaybackSource,
        'compactDensity': s.nowPlayingAppearance.compactDensity,
      },
      'appearance': {
        'selectedThemePresetId': _redactSensitivePaths(
          s.appearance.selectedThemePresetId,
        ),
        'fontOverride': s.appearance.fontOverride?.name,
        'brightnessMode': s.appearance.brightnessMode.name,
        'reducedTransparency': s.appearance.reducedTransparency,
        'highContrast': s.appearance.highContrast,
        'reduceMotion': s.appearance.reduceMotion,
        'animationSpeed': _clampFinite(
          s.appearance.animationSpeed,
          AppearanceSettingsEntity.minAnimationSpeed,
          AppearanceSettingsEntity.maxAnimationSpeed,
          1.0,
        ),
        'appFontScale': _clampFinite(
          s.appearance.appFontScale,
          AppearanceSettingsEntity.minAppFontScale,
          AppearanceSettingsEntity.maxAppFontScale,
          1.0,
        ),
        'customThemeJson': safeCustomThemes,
      },
      'selectedAppIconId': _validAppIconAlias(s.selectedAppIconId),
      'autoWeeklyBackupEnabled': s.autoWeeklyBackupEnabled,
      'dismissedUpdateVersion': s.dismissedUpdateVersion == null
          ? null
          : _redactSensitivePaths(s.dismissedUpdateVersion!),
      'preReleaseUpdatesOptIn': s.preReleaseUpdatesOptIn,
    });
  }

  /// Stable FNV-1a 64-bit checksum over the canonical payload string.
  static String _checksum(String canonical) {
    var hash = 0xcbf29ce484222325;
    const mask = 0xFFFFFFFFFFFFFFFF;
    for (final unit in canonical.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x100000001b3) & mask;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }

  static SettingsSnapshotEntity? _snapshotFromPayload(Map<String, Object?> p) {
    try {
      final playbackJson = p['playback'] as Map<String, Object?>?;
      final contentJson = p['content'] as Map<String, Object?>?;
      final generalJson = p['general'] as Map<String, Object?>?;
      final connectionsJson = p['connections'] as List<Object?>?;
      final nowPlayingJson = p['nowPlayingAppearance'] as Map<String, Object?>?;
      final appearanceJson = p['appearance'] as Map<String, Object?>?;
      if (playbackJson == null ||
          contentJson == null ||
          generalJson == null ||
          connectionsJson == null ||
          nowPlayingJson == null ||
          appearanceJson == null) {
        return null;
      }

      final rawCrossfade = (playbackJson['crossfadeSeconds'] as num?)?.toInt() ?? 0;
      final playback = PlaybackSettingsEntity(
        crossfadeSeconds: rawCrossfade.clamp(
          0,
          PlaybackSettingsEntity.maxCrossfadeSeconds,
        ),
        gaplessPlayback: playbackJson['gaplessPlayback'] as bool? ?? true,
        meteredQuality: _enumByName(
          MeteredQualityPolicy.values,
          playbackJson['meteredQuality'] as String?,
        ),
        dataSaverEnabled: playbackJson['dataSaverEnabled'] as bool? ?? false,
        skipSilence: playbackJson['skipSilence'] as bool? ?? false,
        keepScreenOn: playbackJson['keepScreenOn'] as bool? ?? false,
      );

      final content = ContentSettingsEntity(
        hideExplicitContent: contentJson['hideExplicitContent'] as bool? ?? false,
        hiddenTrackIds: _sanitizeStringList(
          _stringList(contentJson['hiddenTrackIds']),
        ),
        hiddenArtistIds: _sanitizeStringList(
          _stringList(contentJson['hiddenArtistIds']),
        ),
      );

      final sectionsRaw = generalJson['homeSections'] as List<Object?>?;
      final homeSections = <HomeSectionPrefEntity>[
        if (sectionsRaw != null)
          for (final item in sectionsRaw)
            if (item is Map<String, Object?> && item['id'] is String)
              HomeSectionPrefEntity(
                id: item['id'] as String,
                label: _redactSensitivePaths(item['label'] as String? ?? ''),
                visible: item['visible'] as bool? ?? true,
              ),
      ];
      final general = GeneralSettingsEntity(
        languageCode: _validLanguageCode(generalJson['languageCode'] as String?),
        speedDialEnabled: generalJson['speedDialEnabled'] as bool? ?? true,
        homeSections: homeSections.isEmpty
            ? GeneralSettingsEntity.defaultHomeSections
            : homeSections,
      );

      // Never allow a backup file to escalate a connection to authorizedConnected.
      final connections = <ConnectionServiceEntity>[
        for (final item in connectionsJson)
          if (item is Map<String, Object?> && item['kind'] is String)
            ConnectionServiceEntity(
              kind: _enumByName(
                ConnectionServiceKind.values,
                item['kind'] as String?,
              ),
              name: item['name'] as String? ?? '',
              status: ConnectionServiceStatus.unconfiguredUnavailable,
              dataDisclosure: _redactSensitivePaths(
                item['dataDisclosure'] as String? ?? '',
              ),
              statusReason: _redactSensitivePaths(
                item['statusReason'] as String? ?? '',
              ),
            ),
      ];

      final nowPlaying = NowPlayingAppearancePrefsEntity(
        hideSecondaryMetadata:
            nowPlayingJson['hideSecondaryMetadata'] as bool? ?? false,
        wrapLongTitles: nowPlayingJson['wrapLongTitles'] as bool? ?? true,
        showPlaybackSource:
            nowPlayingJson['showPlaybackSource'] as bool? ?? true,
        compactDensity: nowPlayingJson['compactDensity'] as bool? ?? false,
      );

      final rawSpeed = (appearanceJson['animationSpeed'] as num?)?.toDouble();
      final rawScale = (appearanceJson['appFontScale'] as num?)?.toDouble();
      final customThemesRaw = _stringList(appearanceJson['customThemeJson']);
      final sanitizedCustomThemes = <String>[
        for (final raw in customThemesRaw.take(maxCustomThemeCount))
          ..._sanitizeCustomThemeJson(raw),
      ];

      final appearance = AppearanceSettingsEntity(
        selectedThemePresetId:
            appearanceJson['selectedThemePresetId'] as String? ??
            AppearanceSettingsEntity.defaultThemePresetId,
        fontOverride: _enumByNameOrNull(
          SettingsFontChoice.values,
          appearanceJson['fontOverride'] as String?,
        ),
        brightnessMode: _enumByName(
          SettingsBrightnessMode.values,
          appearanceJson['brightnessMode'] as String?,
        ),
        reducedTransparency:
            appearanceJson['reducedTransparency'] as bool? ?? false,
        highContrast: appearanceJson['highContrast'] as bool? ?? false,
        reduceMotion: appearanceJson['reduceMotion'] as bool? ?? false,
        animationSpeed: _clampFinite(
          rawSpeed ?? 1.0,
          AppearanceSettingsEntity.minAnimationSpeed,
          AppearanceSettingsEntity.maxAnimationSpeed,
          1.0,
        ),
        appFontScale: _clampFinite(
          rawScale ?? 1.0,
          AppearanceSettingsEntity.minAppFontScale,
          AppearanceSettingsEntity.maxAppFontScale,
          1.0,
        ),
        customThemeJson: List<String>.unmodifiable(sanitizedCustomThemes),
      );

      final rawDismissed = p['dismissedUpdateVersion'] as String?;
      final dismissed = (rawDismissed != null && rawDismissed.trim().isNotEmpty)
          ? _redactSensitivePaths(rawDismissed.trim())
          : null;

      return SettingsSnapshotEntity(
        playback: playback,
        content: content,
        general: general,
        connections: connections.isEmpty
            ? ConnectionServiceEntity.defaultCatalog
            : connections,
        nowPlayingAppearance: nowPlaying,
        appearance: appearance,
        selectedAppIconId: _validAppIconAlias(
          p['selectedAppIconId'] as String?,
        ),
        autoWeeklyBackupEnabled:
            p['autoWeeklyBackupEnabled'] as bool? ?? false,
        dismissedUpdateVersion: dismissed,
        preReleaseUpdatesOptIn:
            p['preReleaseUpdatesOptIn'] as bool? ?? false,
      );
    } catch (_) {
      return null;
    }
  }

  static double _clampFinite(
    double value,
    double min,
    double max,
    double fallback,
  ) {
    if (!value.isFinite) return fallback;
    return value.clamp(min, max).toDouble();
  }

  static String _validLanguageCode(String? code) {
    if (code != null &&
        InterfaceLanguageOption.supported.any((o) => o.code == code)) {
      return code;
    }
    return 'system';
  }

  static String _validAppIconAlias(String? rawAlias) {
    if (rawAlias == null) return '.Launcher_vyn';
    for (final option in AppIconCatalog.all) {
      if (option.androidAlias == rawAlias || option.id == rawAlias) {
        return option.androidAlias;
      }
    }
    return '.Launcher_vyn';
  }

  static List<String> _sanitizeStringList(List<String> input) {
    return List<String>.unmodifiable(
      input.map(_redactSensitivePaths).where((s) => s.isNotEmpty),
    );
  }

  static String _redactSensitivePaths(String value) {
    if (!_sensitivePathPattern.hasMatch(value)) return value;
    return value.replaceAll(_sensitivePathPattern, '<redacted-path>');
  }

  static bool _containsForbiddenKey(Object? node) {
    if (node is Map) {
      for (final entry in node.entries) {
        final key = entry.key.toString();
        if (_forbiddenKeyPattern.hasMatch(key)) return true;
        if (_containsForbiddenKey(entry.value)) return true;
      }
    } else if (node is List) {
      for (final item in node) {
        if (_containsForbiddenKey(item)) return true;
      }
    }
    return false;
  }

  static Object? _sanitizeJsonTree(Object? node) {
    if (node is Map) {
      final out = <String, Object?>{};
      for (final entry in node.entries) {
        final key = entry.key.toString();
        if (_forbiddenKeyPattern.hasMatch(key)) continue;
        out[key] = _sanitizeJsonTree(entry.value);
      }
      return out;
    }
    if (node is List) {
      return [for (final item in node) _sanitizeJsonTree(item)];
    }
    if (node is String) {
      return _redactSensitivePaths(node);
    }
    return node;
  }

  /// Validates and strips forbidden credential keys / OS paths from a stored
  /// custom theme JSON string before serialization or hydration.
  static Iterable<String> _sanitizeCustomThemeJson(String raw) sync* {
    if (utf8.encode(raw).length > maxCustomThemeBytes) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) return;
      final cleaned = _sanitizeJsonTree(decoded) as Map<String, Object?>;
      yield jsonEncode(cleaned);
    } catch (_) {
      return;
    }
  }

  static T _enumByName<T extends Enum>(List<T> values, String? name) {
    return _enumByNameOrNull(values, name) ?? values.first;
  }

  static T? _enumByNameOrNull<T extends Enum>(List<T> values, String? name) {
    if (name == null) return null;
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  static List<String> _stringList(Object? raw) {
    if (raw is! List) return const [];
    return List<String>.unmodifiable(raw.whereType<String>());
  }
}
