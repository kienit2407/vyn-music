/// Pure-Dart M3U / CSV / Apple XML playlist import & export codec
/// (`MIGRATION_PLAN.md` §10.4).
///
/// Security & safety invariants:
/// - Processes metadata and authorized `vyn://track/<id>` / safe track IDs only.
/// - NEVER auto-opens, fetches, or plays media files on import.
/// - Enforces strict input byte cap, track count cap, field length cap, control-
///   character stripping, XXE (`<!DOCTYPE` / `<!ENTITY`) rejection, and unsafe
///   URI scheme (`javascript:`, `data:`, `file:`, `http:`, `https:`, traversal)
///   filtering.
library;

import 'dart:convert';

import '../../../player/domain/entities/playback_state.dart';
import '../entities/library_entities.dart';

/// Supported portable playlist metadata interchange formats.
enum PlaylistExchangeFormat {
  m3u('M3U', '.m3u8'),
  csv('CSV', '.csv'),
  appleXml('Apple XML', '.xml');

  const PlaylistExchangeFormat(this.label, this.fileExtension);

  final String label;
  final String fileExtension;
}

/// Result of importing a playlist metadata document.
class PlaylistImportResult {
  const PlaylistImportResult({
    required this.format,
    required this.playlistTitle,
    required this.tracks,
    required this.skippedLines,
    this.warnings = const [],
    this.errorMessage,
  });

  const PlaylistImportResult.failure({
    required this.format,
    required String error,
  }) : playlistTitle = '',
       tracks = const [],
       skippedLines = 0,
       warnings = const [],
       errorMessage = error;

  final PlaylistExchangeFormat format;
  final String playlistTitle;
  final List<TrackEntity> tracks;
  final int skippedLines;
  final List<String> warnings;
  final String? errorMessage;

  bool get isSuccess => errorMessage == null;
}

/// Pure-Dart encoder & hardened parser for M3U, CSV, and Apple Plist XML.
abstract final class PlaylistCodec {
  static const int maxInputBytes = 512 * 1024; // 512 KiB
  static const int maxTracks = 2000;
  static const int maxFieldLength = 240;

  static final RegExp _controlChars = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]');
  static final RegExp _safeTrackId = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_\-]{0,79}$');
  static final RegExp _vynTrackUri = RegExp(
    r'^vyn://track/([a-zA-Z0-9][a-zA-Z0-9_\-]{0,79})$',
  );
  static final RegExp _unsafeScheme = RegExp(
    r'^[a-zA-Z][a-zA-Z0-9+\-.]*:',
  );
  static final RegExp _xxeDecl = RegExp(
    r'<!\s*(DOCTYPE|ENTITY)\b',
    caseSensitive: false,
  );
  static final RegExp _formulaLeading = RegExp(r'^[=+\-@]');

  /// Exports [playlist] as portable metadata in [format].
  static String exportPlaylist(
    LibraryPlaylistEntity playlist, {
    required PlaylistExchangeFormat format,
  }) {
    return switch (format) {
      PlaylistExchangeFormat.m3u => _exportM3u(playlist),
      PlaylistExchangeFormat.csv => _exportCsv(playlist),
      PlaylistExchangeFormat.appleXml => _exportAppleXml(playlist),
    };
  }

  /// Parses & sanitizes [rawPayload] into metadata-only [TrackEntity] records.
  /// Never invokes playback or resolves external media URLs.
  static PlaylistImportResult importPlaylist({
    required PlaylistExchangeFormat format,
    required String rawPayload,
    String fallbackTitle = 'Imported Playlist',
  }) {
    final byteLen = utf8.encode(rawPayload).length;
    if (byteLen == 0 || rawPayload.trim().isEmpty) {
      return PlaylistImportResult.failure(
        format: format,
        error: 'Import payload is empty.',
      );
    }
    if (byteLen > maxInputBytes) {
      return PlaylistImportResult.failure(
        format: format,
        error:
            'Import exceeds the ${maxInputBytes ~/ 1024} KB safety limit ($byteLen bytes).',
      );
    }
    // Strip standard UTF-8 BOM emitted by Excel/Apple exports.
    final normalizedPayload = rawPayload.startsWith('\uFEFF')
        ? rawPayload.substring(1)
        : rawPayload;
    return switch (format) {
      PlaylistExchangeFormat.m3u => _importM3u(
        normalizedPayload,
        fallbackTitle,
      ),
      PlaylistExchangeFormat.csv => _importCsv(
        normalizedPayload,
        fallbackTitle,
      ),
      PlaylistExchangeFormat.appleXml => _importAppleXml(
        normalizedPayload,
        fallbackTitle,
      ),
    };
  }

  // ---------------------------------------------------------------------------
  // M3U
  // ---------------------------------------------------------------------------

  static String _exportM3u(LibraryPlaylistEntity playlist) {
    final buf = StringBuffer()
      ..writeln('#EXTM3U')
      ..writeln('#PLAYLIST:${_cleanSingleLine(playlist.title)}');
    for (final entry in playlist.entries) {
      final t = entry.track;
      final secs = t.durationSeconds ?? -1;
      final artist = _cleanSingleLine(t.artistLine);
      final title = _cleanSingleLine(t.title);
      final display = artist.isEmpty ? title : '$artist - $title';
      buf
        ..writeln('#EXTINF:$secs,$display')
        ..writeln('vyn://track/${_safeIdOrHash(t.id, title)}');
    }
    return buf.toString();
  }

  static PlaylistImportResult _importM3u(String raw, String fallbackTitle) {
    final lines = const LineSplitter().convert(raw);
    final tracks = <TrackEntity>[];
    final warnings = <String>[];
    var skipped = 0;
    var capWarned = false;
    var title = _cleanSingleLine(fallbackTitle);

    String? pendingTitle;
    String? pendingArtist;
    int? pendingDuration;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line == '#EXTM3U') continue;
      if (line.startsWith('#PLAYLIST:')) {
        final parsed = _cleanSingleLine(line.substring('#PLAYLIST:'.length));
        if (parsed.isNotEmpty) title = parsed;
        continue;
      }
      if (line.startsWith('#EXTINF:')) {
        final body = line.substring('#EXTINF:'.length);
        final commaIdx = body.indexOf(',');
        if (commaIdx > 0) {
          final dur = int.tryParse(body.substring(0, commaIdx).trim());
          pendingDuration = (dur != null && dur > 0 && dur <= 86400)
              ? dur
              : null;
          final label = _cleanSingleLine(body.substring(commaIdx + 1));
          final dashIdx = label.indexOf(' - ');
          if (dashIdx > 0) {
            pendingArtist = _cleanSingleLine(label.substring(0, dashIdx));
            pendingTitle = _cleanSingleLine(label.substring(dashIdx + 3));
          } else {
            pendingArtist = null;
            pendingTitle = label;
          }
        }
        continue;
      }
      if (line.startsWith('#')) {
        continue;
      }

      if (tracks.length >= maxTracks) {
        skipped++;
        if (!capWarned) {
          capWarned = true;
          warnings.add('Track count capped at $maxTracks entries.');
        }
        continue;
      }

      final safeId = _validateSourceRef(line);
      if (safeId == null) {
        skipped++;
        warnings.add('Skipped unauthorized or unsafe source reference.');
        pendingTitle = null;
        pendingArtist = null;
        pendingDuration = null;
        continue;
      }

      final resolvedTitle = (pendingTitle != null && pendingTitle.isNotEmpty)
          ? pendingTitle
          : safeId;
      tracks.add(
        TrackEntity(
          id: safeId,
          title: resolvedTitle,
          artists: (pendingArtist != null && pendingArtist.isNotEmpty)
              ? [ArtistLinkEntity(name: pendingArtist)]
              : const [],
          durationSeconds: pendingDuration,
        ),
      );
      pendingTitle = null;
      pendingArtist = null;
      pendingDuration = null;
    }

    if (tracks.isEmpty) {
      return const PlaylistImportResult.failure(
        format: PlaylistExchangeFormat.m3u,
        error: 'No valid authorized track entries found in M3U file.',
      );
    }
    return PlaylistImportResult(
      format: PlaylistExchangeFormat.m3u,
      playlistTitle: title,
      tracks: List<TrackEntity>.unmodifiable(tracks),
      skippedLines: skipped,
      warnings: List<String>.unmodifiable(warnings.take(5)),
    );
  }

  // ---------------------------------------------------------------------------
  // CSV (RFC 4180)
  // ---------------------------------------------------------------------------

  static String _exportCsv(LibraryPlaylistEntity playlist) {
    final buf = StringBuffer()
      ..writeln('title,artist,album,duration_sec,track_id');
    for (final entry in playlist.entries) {
      final t = entry.track;
      buf.writeln(
        [
          _csvEscape(_neutralizeFormula(_cleanSingleLine(t.title))),
          _csvEscape(_neutralizeFormula(_cleanSingleLine(t.artistLine))),
          _csvEscape(_neutralizeFormula(_cleanSingleLine(t.albumName ?? ''))),
          t.durationSeconds?.toString() ?? '',
          _csvEscape(_neutralizeFormula(_safeIdOrHash(t.id, t.title))),
        ].join(','),
      );
    }
    return buf.toString();
  }

  static PlaylistImportResult _importCsv(String raw, String fallbackTitle) {
    final rows = _parseCsvRows(raw);
    if (rows.isEmpty) {
      return const PlaylistImportResult.failure(
        format: PlaylistExchangeFormat.csv,
        error: 'Malformed or empty CSV payload.',
      );
    }

    final header = rows.first.map((c) => c.trim().toLowerCase()).toList();
    final titleIdx = header.indexOf('title');
    if (titleIdx < 0) {
      return const PlaylistImportResult.failure(
        format: PlaylistExchangeFormat.csv,
        error: 'CSV header must contain a "title" column.',
      );
    }
    final artistIdx = header.indexOf('artist');
    final albumIdx = header.indexOf('album');
    final durIdx = header.indexOf('duration_sec');
    final idIdx = header.indexOf('track_id');

    final tracks = <TrackEntity>[];
    final warnings = <String>[];
    var skipped = 0;
    var capWarned = false;

    for (var i = 1; i < rows.length; i++) {
      final row = rows[i];
      if (row.every((cell) => cell.trim().isEmpty)) continue;
      if (tracks.length >= maxTracks) {
        skipped++;
        if (!capWarned) {
          capWarned = true;
          warnings.add('Track count capped at $maxTracks entries.');
        }
        continue;
      }

      String cell(int idx) =>
          (idx >= 0 && idx < row.length) ? _cleanSingleLine(row[idx]) : '';

      final title = cell(titleIdx);
      if (title.isEmpty) {
        skipped++;
        continue;
      }
      final artist = cell(artistIdx);
      final album = cell(albumIdx);
      final rawDur = cell(durIdx);
      final durVal = int.tryParse(rawDur);
      final duration = (durVal != null && durVal > 0 && durVal <= 86400)
          ? durVal
          : null;

      final rawId = cell(idIdx);
      String resolvedId;
      if (rawId.isEmpty) {
        resolvedId = _syntheticMetadataId(title, artist, i);
      } else {
        final validated = _validateSourceRef(rawId);
        if (validated == null) {
          skipped++;
          warnings.add('Skipped row ${i + 1} with unsafe track_id.');
          continue;
        }
        resolvedId = validated;
      }

      tracks.add(
        TrackEntity(
          id: resolvedId,
          title: title,
          artists: artist.isEmpty ? const [] : [ArtistLinkEntity(name: artist)],
          albumName: album.isEmpty ? null : album,
          durationSeconds: duration,
        ),
      );
    }

    if (tracks.isEmpty) {
      return const PlaylistImportResult.failure(
        format: PlaylistExchangeFormat.csv,
        error: 'No valid track rows found in CSV payload.',
      );
    }
    return PlaylistImportResult(
      format: PlaylistExchangeFormat.csv,
      playlistTitle: _cleanSingleLine(fallbackTitle),
      tracks: List<TrackEntity>.unmodifiable(tracks),
      skippedLines: skipped,
      warnings: List<String>.unmodifiable(warnings.take(5)),
    );
  }

  static List<List<String>> _parseCsvRows(String input) {
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          cell.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == ',') {
          row.add(cell.toString());
          cell.clear();
        } else if (ch == '\r' || ch == '\n') {
          if (ch == '\r' && i + 1 < input.length && input[i + 1] == '\n') {
            i++;
          }
          row.add(cell.toString());
          cell.clear();
          rows.add(row);
          row = <String>[];
        } else {
          cell.write(ch);
        }
      }
    }
    if (inQuotes) {
      // Unterminated quote -> reject malformed CSV.
      return const [];
    }
    if (cell.isNotEmpty || row.isNotEmpty) {
      row.add(cell.toString());
      rows.add(row);
    }
    return rows;
  }

  // ---------------------------------------------------------------------------
  // Apple Music / iTunes Plist XML
  // ---------------------------------------------------------------------------

  static String _exportAppleXml(LibraryPlaylistEntity playlist) {
    final buf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<plist version="1.0">')
      ..writeln('<dict>')
      ..writeln('  <key>Playlist Name</key>')
      ..writeln('  <string>${_xmlEscape(_cleanSingleLine(playlist.title))}</string>')
      ..writeln('  <key>Tracks</key>')
      ..writeln('  <dict>');

    for (var i = 0; i < playlist.entries.length; i++) {
      final t = playlist.entries[i].track;
      final keyNum = i + 1;
      buf
        ..writeln('    <key>$keyNum</key>')
        ..writeln('    <dict>')
        ..writeln('      <key>Persistent ID</key>')
        ..writeln('      <string>${_xmlEscape(_safeIdOrHash(t.id, t.title))}</string>')
        ..writeln('      <key>Name</key>')
        ..writeln('      <string>${_xmlEscape(_cleanSingleLine(t.title))}</string>');
      if (t.artistLine.isNotEmpty) {
        buf
          ..writeln('      <key>Artist</key>')
          ..writeln(
            '      <string>${_xmlEscape(_cleanSingleLine(t.artistLine))}</string>',
          );
      }
      if (t.albumName != null && t.albumName!.trim().isNotEmpty) {
        buf
          ..writeln('      <key>Album</key>')
          ..writeln(
            '      <string>${_xmlEscape(_cleanSingleLine(t.albumName!))}</string>',
          );
      }
      if (t.durationSeconds != null && t.durationSeconds! > 0) {
        buf
          ..writeln('      <key>Total Time</key>')
          ..writeln('      <integer>${t.durationSeconds! * 1000}</integer>');
      }
      buf.writeln('    </dict>');
    }

    buf
      ..writeln('  </dict>')
      ..writeln('</dict>')
      ..writeln('</plist>');
    return buf.toString();
  }

  static PlaylistImportResult _importAppleXml(
    String raw,
    String fallbackTitle,
  ) {
    if (_xxeDecl.hasMatch(raw)) {
      return const PlaylistImportResult.failure(
        format: PlaylistExchangeFormat.appleXml,
        error: 'XML DOCTYPE/ENTITY declarations are rejected for security.',
      );
    }
    if (!raw.contains('<plist') || !raw.contains('</plist>')) {
      return const PlaylistImportResult.failure(
        format: PlaylistExchangeFormat.appleXml,
        error: 'Invalid Apple XML plist structure.',
      );
    }

    final playlistNameMatch = RegExp(
      r'<key>\s*Playlist Name\s*</key>\s*<string>([^<]*)</string>',
    ).firstMatch(raw);
    final playlistTitle = playlistNameMatch != null
        ? _cleanSingleLine(_xmlUnescape(playlistNameMatch.group(1)!))
        : _cleanSingleLine(fallbackTitle);

    final tracks = <TrackEntity>[];
    final warnings = <String>[];
    var skipped = 0;
    var capWarned = false;

    // Linear O(N) scan over `<key><digits></key>...<dict>...</dict>` blocks to
    // prevent quadratic ReDoS backtracking on adversarial unclosed `<dict>` inputs.
    final kvRegex = RegExp(
      r'<key>([^<]+)</key>\s*<(string|integer)>([^<]*)</\2>',
    );
    final digitsOnly = RegExp(r'^\d+$');

    var cursor = 0;
    var index = 0;
    var cachedCloseDict = -1;
    var cachedNextDict = -1;
    while (cursor < raw.length) {
      final keyStart = raw.indexOf('<key>', cursor);
      if (keyStart < 0) break;
      final keyEnd = raw.indexOf('</key>', keyStart + 5);
      if (keyEnd < 0) break;

      final keyText = raw.substring(keyStart + 5, keyEnd).trim();
      cursor = keyEnd + 6;
      if (!digitsOnly.hasMatch(keyText)) continue;

      // Advance past whitespace and verify the immediately following tag is `<dict>`.
      var ws = cursor;
      while (ws < raw.length &&
          (raw.codeUnitAt(ws) == 0x20 ||
              raw.codeUnitAt(ws) == 0x09 ||
              raw.codeUnitAt(ws) == 0x0A ||
              raw.codeUnitAt(ws) == 0x0D)) {
        ws++;
      }
      if (!raw.startsWith('<dict>', ws)) continue;

      final bodyStart = ws + 6;
      // Amortized O(N) forward pointers: never re-scan already-traversed regions.
      if (cachedCloseDict < bodyStart) {
        cachedCloseDict = raw.indexOf('</dict>', bodyStart);
      }
      if (cachedCloseDict < 0) {
        break;
      }
      if (cachedNextDict < bodyStart) {
        cachedNextDict = raw.indexOf('<dict>', bodyStart);
      }
      if (cachedNextDict >= 0 && cachedNextDict < cachedCloseDict) {
        skipped++;
        cursor = cachedNextDict;
        continue;
      }

      final closeIdx = cachedCloseDict;
      cursor = closeIdx + 7;
      index++;
      if (tracks.length >= maxTracks) {
        skipped++;
        if (!capWarned) {
          capWarned = true;
          warnings.add('Track count capped at $maxTracks entries.');
        }
        continue;
      }

      final body = raw.substring(bodyStart, closeIdx);
      final fields = <String, String>{};
      for (final kv in kvRegex.allMatches(body)) {
        final k = _xmlUnescape(kv.group(1)!).trim();
        final v = _xmlUnescape(kv.group(3)!).trim();
        fields[k] = v;
      }

      final name = _cleanSingleLine(fields['Name'] ?? '');
      if (name.isEmpty) {
        skipped++;
        continue;
      }
      final artist = _cleanSingleLine(fields['Artist'] ?? '');
      final album = _cleanSingleLine(fields['Album'] ?? '');
      final totalMs = int.tryParse(fields['Total Time'] ?? '');
      final durationSec =
          (totalMs != null && totalMs >= 1000 && totalMs <= 86400000)
          ? (totalMs / 1000).round()
          : null;

      final rawId = _cleanSingleLine(fields['Persistent ID'] ?? '');
      String resolvedId;
      if (rawId.isEmpty) {
        resolvedId = _syntheticMetadataId(name, artist, index);
      } else {
        final validated = _validateSourceRef(rawId);
        if (validated == null) {
          skipped++;
          warnings.add('Skipped Apple XML track #$index with unsafe ID.');
          continue;
        }
        resolvedId = validated;
      }

      tracks.add(
        TrackEntity(
          id: resolvedId,
          title: name,
          artists: artist.isEmpty ? const [] : [ArtistLinkEntity(name: artist)],
          albumName: album.isEmpty ? null : album,
          durationSeconds: durationSec,
        ),
      );
    }

    if (tracks.isEmpty) {
      return const PlaylistImportResult.failure(
        format: PlaylistExchangeFormat.appleXml,
        error: 'No valid tracks found inside Apple XML plist.',
      );
    }

    return PlaylistImportResult(
      format: PlaylistExchangeFormat.appleXml,
      playlistTitle: playlistTitle.isEmpty
          ? _cleanSingleLine(fallbackTitle)
          : playlistTitle,
      tracks: List<TrackEntity>.unmodifiable(tracks),
      skippedLines: skipped,
      warnings: List<String>.unmodifiable(warnings.take(5)),
    );
  }

  // ---------------------------------------------------------------------------
  // Sanitization helpers
  // ---------------------------------------------------------------------------

  static String _cleanSingleLine(String raw) {
    final cleaned = raw
        .replaceAll(_controlChars, '')
        .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
        .trim();
    if (cleaned.length <= maxFieldLength) return cleaned;
    return cleaned.substring(0, maxFieldLength);
  }

  static String? _validateSourceRef(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > 160) return null;
    if (trimmed.contains('..') || trimmed.contains('\\')) return null;

    final vynMatch = _vynTrackUri.firstMatch(trimmed);
    if (vynMatch != null) {
      return vynMatch.group(1);
    }
    if (_unsafeScheme.hasMatch(trimmed)) {
      return null;
    }
    if (_safeTrackId.hasMatch(trimmed)) {
      return trimmed;
    }
    return null;
  }

  static String _safeIdOrHash(String id, String title) {
    if (_safeTrackId.hasMatch(id)) return id;
    return _syntheticMetadataId(title, id, 0);
  }

  static String _syntheticMetadataId(String title, String artist, int salt) {
    var hash = 2166136261;
    for (final code in '$title|$artist|$salt'.codeUnits) {
      hash ^= code;
      hash = (hash * 16777619) & 0x7FFFFFFF;
    }
    return 'meta_${hash.toRadixString(16)}';
  }

  static String _neutralizeFormula(String value) {
    if (_formulaLeading.hasMatch(value)) {
      return "'$value";
    }
    return value;
  }

  static String _csvEscape(String value) {
    if (value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  static String _xmlEscape(String value) {
    return value
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static String _xmlUnescape(String value) {
    return value
        .replaceAll('&apos;', "'")
        .replaceAll('&quot;', '"')
        .replaceAll('&gt;', '>')
        .replaceAll('&lt;', '<')
        .replaceAll('&amp;', '&');
  }
}
