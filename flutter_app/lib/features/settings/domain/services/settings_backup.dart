/// Pure-Dart versioned backup codec for Vyn Settings snapshots
/// (`MIGRATION_PLAN.md` §11.1, Phase 11 `[48]`).
///
/// Invariants:
/// - Every backup envelope carries an explicit `schemaVersion` and a stable
///   checksum over the canonical payload, so truncated or tampered files are
///   rejected honestly instead of being partially applied.
/// - Import is idempotent: restoring the same backup twice leaves the state
///   identical, and unknown future schema versions are refused (no downgrade).
/// - The envelope is strictly secret-free: only known preference fields of
///   [SettingsSnapshotEntity] are serialized. Account identity, tokens,
///   cookies and entitlement notes never leave the device in a backup.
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

  static const String _app = 'vyn settings';

  /// Encodes [snapshot] into a canonical backup envelope (pretty JSON).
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

  /// Decodes a backup envelope. Rejects on bad shape, unknown app, future
  /// schema versions, and checksum mismatch — never partially applies.
  static SettingsBackupImport decode(String source) {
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
    final snapshot = _snapshotFromPayload(payload);
    if (snapshot == null) {
      return const SettingsBackupRejected('Backup payload is corrupt.');
    }
    return SettingsBackupAccepted(snapshot, version);
  }

  /// Canonical JSON of the secret-free preference payload.
  static String _canonicalPayload(SettingsSnapshotEntity s) {
    return jsonEncode({
      'playback': {
        'crossfadeSeconds': s.playback.crossfadeSeconds,
        'gaplessPlayback': s.playback.gaplessPlayback,
        'meteredQuality': s.playback.meteredQuality.name,
        'dataSaverEnabled': s.playback.dataSaverEnabled,
        'skipSilence': s.playback.skipSilence,
        'keepScreenOn': s.playback.keepScreenOn,
      },
      'content': {
        'hideExplicitContent': s.content.hideExplicitContent,
        'hiddenTrackIds': s.content.hiddenTrackIds,
        'hiddenArtistIds': s.content.hiddenArtistIds,
      },
      'general': {
        'languageCode': s.general.languageCode,
        'speedDialEnabled': s.general.speedDialEnabled,
        'homeSections': [
          for (final section in s.general.homeSections)
            {'id': section.id, 'label': section.label, 'visible': section.visible},
        ],
      },
      'connections': [
        for (final c in s.connections)
          {
            'kind': c.kind.name,
            'name': c.name,
            'status': c.status.name,
            'dataDisclosure': c.dataDisclosure,
            'statusReason': c.statusReason,
          },
      ],
      'nowPlayingAppearance': {
        'hideSecondaryMetadata': s.nowPlayingAppearance.hideSecondaryMetadata,
        'wrapLongTitles': s.nowPlayingAppearance.wrapLongTitles,
        'showPlaybackSource': s.nowPlayingAppearance.showPlaybackSource,
        'compactDensity': s.nowPlayingAppearance.compactDensity,
      },
      'appearance': {
        'selectedThemePresetId': s.appearance.selectedThemePresetId,
        'fontOverride': s.appearance.fontOverride?.name,
        'brightnessMode': s.appearance.brightnessMode.name,
        'reducedTransparency': s.appearance.reducedTransparency,
        'highContrast': s.appearance.highContrast,
        'reduceMotion': s.appearance.reduceMotion,
        'animationSpeed': s.appearance.animationSpeed,
        'appFontScale': s.appearance.appFontScale,
        'customThemeJson': s.appearance.customThemeJson,
      },
      'selectedAppIconId': s.selectedAppIconId,
      'autoWeeklyBackupEnabled': s.autoWeeklyBackupEnabled,
      'dismissedUpdateVersion': s.dismissedUpdateVersion,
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

      final playback = PlaybackSettingsEntity(
        crossfadeSeconds:
            (playbackJson['crossfadeSeconds'] as num?)?.toInt() ?? 0,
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
        hiddenTrackIds: _stringList(contentJson['hiddenTrackIds']),
        hiddenArtistIds: _stringList(contentJson['hiddenArtistIds']),
      );

      final sectionsRaw = generalJson['homeSections'] as List<Object?>?;
      final homeSections = <HomeSectionPrefEntity>[
        if (sectionsRaw != null)
          for (final item in sectionsRaw)
            if (item is Map<String, Object?> && item['id'] is String)
              HomeSectionPrefEntity(
                id: item['id'] as String,
                label: item['label'] as String? ?? '',
                visible: item['visible'] as bool? ?? true,
              ),
      ];
      // Edge case: an empty homeSections/connections list in the payload is
      // restored as the default catalog rather than kept empty — the honest
      // default, since a backup never legitimately carries empty lists.
      final general = GeneralSettingsEntity(
        languageCode: generalJson['languageCode'] as String? ?? 'system',
        speedDialEnabled: generalJson['speedDialEnabled'] as bool? ?? true,
        homeSections: homeSections.isEmpty
            ? GeneralSettingsEntity.defaultHomeSections
            : homeSections,
      );

      final connections = <ConnectionServiceEntity>[
        for (final item in connectionsJson)
          if (item is Map<String, Object?> && item['kind'] is String)
            ConnectionServiceEntity(
              kind: _enumByName(
                ConnectionServiceKind.values,
                item['kind'] as String?,
              ),
              name: item['name'] as String? ?? '',
              status: _enumByName(
                ConnectionServiceStatus.values,
                item['status'] as String?,
              ),
              dataDisclosure: item['dataDisclosure'] as String? ?? '',
              statusReason: item['statusReason'] as String? ?? '',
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
        animationSpeed: (appearanceJson['animationSpeed'] as num?)?.toDouble() ?? 1.0,
        appFontScale: (appearanceJson['appFontScale'] as num?)?.toDouble() ?? 1.0,
        customThemeJson: _stringList(appearanceJson['customThemeJson']),
      );

      return SettingsSnapshotEntity(
        playback: playback,
        content: content,
        general: general,
        connections: connections.isEmpty
            ? ConnectionServiceEntity.defaultCatalog
            : connections,
        nowPlayingAppearance: nowPlaying,
        appearance: appearance,
        selectedAppIconId:
            p['selectedAppIconId'] as String? ?? '.Launcher_vyn',
        autoWeeklyBackupEnabled:
            p['autoWeeklyBackupEnabled'] as bool? ?? false,
        dismissedUpdateVersion: p['dismissedUpdateVersion'] as String?,
        preReleaseUpdatesOptIn:
            p['preReleaseUpdatesOptIn'] as bool? ?? false,
      );
    } catch (_) {
      return null;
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
    return List<String>.unmodifiable(
      raw.whereType<String>(),
    );
  }
}