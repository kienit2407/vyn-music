/// Pure-Dart Local Device Library, Recognized History, and Listening Recap
/// domain entities & calculators (`MIGRATION_PLAN.md` §9, §10.4, §12 Phase 9;
/// `FEATURE_PARITY.md` Device Library / Recognized / Recap rows).
///
/// Zero `package:flutter/` or Riverpod imports. Strictly enforces:
/// 1. Local file imports deduplicate by content fingerprint & normalized path
///    (never double-counting duplicates) and report missing files honestly.
/// 2. Recognized History stores ONLY real recognition outcomes — empty by default
///    with zero fabricated entries.
/// 3. Listening Recap aggregates strictly from real listening history and exports
///    Vyn-owned token/SVG summaries with zero external scraping or third-party assets.
library;

import '../../../player/domain/entities/playback_state.dart';
import 'library_entities.dart';

/// Availability status of a user-imported local audio file.
enum LocalAudioFileStatus {
  ready,
  missingFile,
  unsupportedFormat;

  String get displayLabel => switch (this) {
    LocalAudioFileStatus.ready => 'Offline ready',
    LocalAudioFileStatus.missingFile => 'Missing file',
    LocalAudioFileStatus.unsupportedFormat => 'Unsupported format',
  };
}

/// Authorized local audio file imported by the user into Device Library.
class LocalAudioFileEntity {
  const LocalAudioFileEntity({
    required this.id,
    required this.filePath,
    required this.contentFingerprint,
    required this.track,
    required this.sizeBytes,
    required this.formatLabel,
    required this.status,
    required this.accentArgb,
    required this.importedAtEpochMs,
  });

  final String id;
  final String filePath;
  final String contentFingerprint;
  final TrackEntity track;
  final int sizeBytes;
  final String formatLabel;
  final LocalAudioFileStatus status;
  final int accentArgb;
  final int importedAtEpochMs;

  bool get canPlayOffline => status == LocalAudioFileStatus.ready;

  LocalAudioFileEntity copyWith({
    LocalAudioFileStatus? status,
    int? sizeBytes,
    String? formatLabel,
  }) {
    return LocalAudioFileEntity(
      id: id,
      filePath: filePath,
      contentFingerprint: contentFingerprint,
      track: track,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      formatLabel: formatLabel ?? this.formatLabel,
      status: status ?? this.status,
      accentArgb: accentArgb,
      importedAtEpochMs: importedAtEpochMs,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LocalAudioFileEntity &&
          other.id == id &&
          other.filePath == filePath &&
          other.contentFingerprint == contentFingerprint &&
          other.track == track &&
          other.sizeBytes == sizeBytes &&
          other.formatLabel == formatLabel &&
          other.status == status &&
          other.accentArgb == accentArgb &&
          other.importedAtEpochMs == importedAtEpochMs;

  @override
  int get hashCode => Object.hash(
    id,
    filePath,
    contentFingerprint,
    track,
    sizeBytes,
    formatLabel,
    status,
    accentArgb,
    importedAtEpochMs,
  );
}

/// Input candidate representing a user-picked local audio file for import.
class LocalImportCandidateEntity {
  const LocalImportCandidateEntity({
    required this.filePath,
    required this.contentFingerprint,
    required this.track,
    required this.sizeBytes,
    required this.formatLabel,
    required this.accentArgb,
    this.fileExists = true,
    this.isAuthorizedFormat = true,
  });

  final String filePath;
  final String contentFingerprint;
  final TrackEntity track;
  final int sizeBytes;
  final String formatLabel;
  final int accentArgb;
  final bool fileExists;
  final bool isAuthorizedFormat;
}

/// Outcome of importing a batch of local files without double-counting duplicates.
class LocalImportBatchResult {
  const LocalImportBatchResult({
    required this.importedFiles,
    required this.duplicateCount,
    required this.rejectedCount,
  });

  final List<LocalAudioFileEntity> importedFiles;
  final int duplicateCount;
  final int rejectedCount;

  int get importedCount => importedFiles.length;
}

/// Real music recognition history entry (`FEATURE_PARITY.md`: Recognized).
class RecognizedTrackEntity {
  const RecognizedTrackEntity({
    required this.id,
    required this.track,
    required this.recognizedAtEpochMs,
    required this.confidencePercent,
    required this.sourceLabel,
    required this.accentArgb,
  });

  final String id;
  final TrackEntity track;
  final int recognizedAtEpochMs;
  final int confidencePercent;
  final String sourceLabel;
  final int accentArgb;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RecognizedTrackEntity &&
          other.id == id &&
          other.track == track &&
          other.recognizedAtEpochMs == recognizedAtEpochMs &&
          other.confidencePercent == confidencePercent &&
          other.sourceLabel == sourceLabel &&
          other.accentArgb == accentArgb;

  @override
  int get hashCode => Object.hash(
    id,
    track,
    recognizedAtEpochMs,
    confidencePercent,
    sourceLabel,
    accentArgb,
  );
}

/// Ranked song entry inside a Listening Recap computed from real history.
class RecapSongRankEntity {
  const RecapSongRankEntity({
    required this.rank,
    required this.track,
    required this.playCount,
    required this.totalListenedSeconds,
    required this.accentArgb,
  });

  final int rank;
  final TrackEntity track;
  final int playCount;
  final int totalListenedSeconds;
  final int accentArgb;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RecapSongRankEntity &&
          other.rank == rank &&
          other.track == track &&
          other.playCount == playCount &&
          other.totalListenedSeconds == totalListenedSeconds &&
          other.accentArgb == accentArgb;

  @override
  int get hashCode =>
      Object.hash(rank, track, playCount, totalListenedSeconds, accentArgb);
}

/// Ranked artist entry inside a Listening Recap computed from real history.
class RecapArtistRankEntity {
  const RecapArtistRankEntity({
    required this.rank,
    required this.artistName,
    required this.playCount,
    required this.totalListenedSeconds,
    required this.accentArgb,
  });

  final int rank;
  final String artistName;
  final int playCount;
  final int totalListenedSeconds;
  final int accentArgb;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RecapArtistRankEntity &&
          other.rank == rank &&
          other.artistName == artistName &&
          other.playCount == playCount &&
          other.totalListenedSeconds == totalListenedSeconds &&
          other.accentArgb == accentArgb;

  @override
  int get hashCode => Object.hash(
    rank,
    artistName,
    playCount,
    totalListenedSeconds,
    accentArgb,
  );
}

/// Listening Recap statistics derived strictly from real local history records.
class ListeningRecapEntity {
  const ListeningRecapEntity({
    required this.periodLabel,
    required this.totalListenSeconds,
    required this.totalPlayCount,
    required this.uniqueTracksCount,
    required this.topSongs,
    required this.topArtists,
    required this.accentArgb,
  });

  final String periodLabel;
  final int totalListenSeconds;
  final int totalPlayCount;
  final int uniqueTracksCount;
  final List<RecapSongRankEntity> topSongs;
  final List<RecapArtistRankEntity> topArtists;
  final int accentArgb;

  bool get hasData => totalPlayCount > 0 && topSongs.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ListeningRecapEntity &&
          other.periodLabel == periodLabel &&
          other.totalListenSeconds == totalListenSeconds &&
          other.totalPlayCount == totalPlayCount &&
          other.uniqueTracksCount == uniqueTracksCount &&
          other.accentArgb == accentArgb &&
          _listEquals(other.topSongs, topSongs) &&
          _listEquals(other.topArtists, topArtists);

  @override
  int get hashCode => Object.hash(
    periodLabel,
    totalListenSeconds,
    totalPlayCount,
    uniqueTracksCount,
    accentArgb,
    Object.hashAll(topSongs),
    Object.hashAll(topArtists),
  );
}

/// Exportable Listening Recap payload using strictly Vyn-owned tokens & SVG geometry.
class RecapExportPayloadEntity {
  const RecapExportPayloadEntity({
    required this.summaryText,
    required this.vynCardSvg,
    required this.generatedAtEpochMs,
  });

  final String summaryText;
  final String vynCardSvg;
  final int generatedAtEpochMs;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RecapExportPayloadEntity &&
          other.summaryText == summaryText &&
          other.vynCardSvg == vynCardSvg &&
          other.generatedAtEpochMs == generatedAtEpochMs;

  @override
  int get hashCode => Object.hash(summaryText, vynCardSvg, generatedAtEpochMs);
}

/// Pure-Dart Recap aggregator and Vyn-owned SVG/summary exporter.
abstract final class ListeningRecapCalculator {
  static ListeningRecapEntity compute(
    List<LibraryHistoryEntryEntity> history, {
    String periodLabel = 'On-Device Listening Recap',
    int maxTopItems = 5,
  }) {
    final valid = history.where((h) => h.playCount > 0).toList(growable: false);
    if (valid.isEmpty) {
      return ListeningRecapEntity(
        periodLabel: periodLabel,
        totalListenSeconds: 0,
        totalPlayCount: 0,
        uniqueTracksCount: 0,
        topSongs: const [],
        topArtists: const [],
        accentArgb: 0xFFFF3048,
      );
    }

    var totalSeconds = 0;
    var totalPlays = 0;
    final uniqueTrackIds = <String>{};
    final byTrack = <String, _TrackAccum>{};
    final byArtist = <String, _ArtistAccum>{};

    for (final entry in valid) {
      final safeSecs = entry.totalListenedSeconds < 0
          ? 0
          : entry.totalListenedSeconds;
      totalSeconds += safeSecs;
      totalPlays += entry.playCount;
      uniqueTrackIds.add(entry.track.id);

      final trackAcc = byTrack.putIfAbsent(
        entry.track.id,
        () => _TrackAccum(track: entry.track, accentArgb: entry.accentArgb),
      );
      trackAcc.playCount += entry.playCount;
      trackAcc.seconds += safeSecs;

      final trimmedArtists = entry.track.artists
          .map((a) => a.name.trim())
          .where((n) => n.isNotEmpty)
          .toList();
      final artistNames = trimmedArtists.isNotEmpty
          ? trimmedArtists
          : const <String>['Unknown Artist'];
      for (final name in artistNames) {
        final artAcc = byArtist.putIfAbsent(
          name,
          () => _ArtistAccum(name: name, accentArgb: entry.accentArgb),
        );
        artAcc.playCount += entry.playCount;
        artAcc.seconds += safeSecs;
      }
    }

    final sortedTracks = byTrack.values.toList()
      ..sort((a, b) {
        final byPlays = b.playCount.compareTo(a.playCount);
        if (byPlays != 0) return byPlays;
        final bySecs = b.seconds.compareTo(a.seconds);
        if (bySecs != 0) return bySecs;
        return a.track.title.compareTo(b.track.title);
      });

    final sortedArtists = byArtist.values.toList()
      ..sort((a, b) {
        final byPlays = b.playCount.compareTo(a.playCount);
        if (byPlays != 0) return byPlays;
        final bySecs = b.seconds.compareTo(a.seconds);
        if (bySecs != 0) return bySecs;
        return a.name.compareTo(b.name);
      });

    final topSongs = [
      for (var i = 0; i < sortedTracks.length && i < maxTopItems; i++)
        RecapSongRankEntity(
          rank: i + 1,
          track: sortedTracks[i].track,
          playCount: sortedTracks[i].playCount,
          totalListenedSeconds: sortedTracks[i].seconds,
          accentArgb: sortedTracks[i].accentArgb,
        ),
    ];

    final topArtists = [
      for (var i = 0; i < sortedArtists.length && i < maxTopItems; i++)
        RecapArtistRankEntity(
          rank: i + 1,
          artistName: sortedArtists[i].name,
          playCount: sortedArtists[i].playCount,
          totalListenedSeconds: sortedArtists[i].seconds,
          accentArgb: sortedArtists[i].accentArgb,
        ),
    ];

    return ListeningRecapEntity(
      periodLabel: periodLabel,
      totalListenSeconds: totalSeconds,
      totalPlayCount: totalPlays,
      uniqueTracksCount: uniqueTrackIds.length,
      topSongs: List<RecapSongRankEntity>.unmodifiable(topSongs),
      topArtists: List<RecapArtistRankEntity>.unmodifiable(topArtists),
      accentArgb: topSongs.isNotEmpty ? topSongs.first.accentArgb : 0xFFFF3048,
    );
  }

  /// Exports a human-readable summary + self-contained Vyn SVG card using ONLY
  /// Vyn palette tokens and real recap data (zero third-party/external assets).
  static RecapExportPayloadEntity buildExportPayload(
    ListeningRecapEntity recap, {
    required int backgroundArgb,
    required int surfaceArgb,
    required int textArgb,
    required int accentArgb,
    required int generatedAtEpochMs,
  }) {
    final totalMin = (recap.totalListenSeconds / 60).round();
    final topSongLine = recap.topSongs.isNotEmpty
        ? '${recap.topSongs.first.track.title} (${recap.topSongs.first.playCount} plays)'
        : 'No plays recorded';
    final topArtistLine = recap.topArtists.isNotEmpty
        ? '${recap.topArtists.first.artistName} (${recap.topArtists.first.playCount} plays)'
        : 'No artists recorded';

    final summary = StringBuffer()
      ..writeln('Vyn — ${recap.periodLabel}')
      ..writeln('Total listening: $totalMin min · ${recap.totalPlayCount} plays · ${recap.uniqueTracksCount} unique songs')
      ..writeln('Top song: $topSongLine')
      ..writeln('Top artist: $topArtistLine');

    final bgHex = _hexRgb(backgroundArgb);
    final surfaceHex = _hexRgb(surfaceArgb);
    final textHex = _hexRgb(textArgb);
    final accentHex = _hexRgb(accentArgb);

    final svg = StringBuffer()
      ..writeln('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 600 360">')
      ..writeln('  <rect width="600" height="360" rx="28" fill="$bgHex"/>')
      ..writeln('  <rect x="24" y="24" width="552" height="312" rx="20" fill="$surfaceHex" stroke="$accentHex" stroke-width="2"/>')
      ..writeln('  <circle cx="516" cy="84" r="36" fill="$accentHex" fill-opacity="0.22"/>')
      ..writeln('  <circle cx="516" cy="84" r="14" fill="$accentHex"/>')
      ..writeln('  <text x="48" y="76" fill="$textHex" font-family="Inter, sans-serif" font-size="24" font-weight="700">Vyn · ${_xmlEscape(recap.periodLabel)}</text>')
      ..writeln('  <text x="48" y="132" fill="$textHex" font-family="Inter, sans-serif" font-size="36" font-weight="700">$totalMin min · ${recap.totalPlayCount} plays</text>')
      ..writeln('  <text x="48" y="192" fill="$textHex" font-family="Inter, sans-serif" font-size="18">Top song: ${_xmlEscape(topSongLine)}</text>')
      ..writeln('  <text x="48" y="232" fill="$textHex" font-family="Inter, sans-serif" font-size="18">Top artist: ${_xmlEscape(topArtistLine)}</text>')
      ..writeln('  <text x="48" y="302" fill="$textHex" font-family="Inter, sans-serif" font-size="14">Generated locally on device from Vyn listening history</text>')
      ..writeln('</svg>');

    return RecapExportPayloadEntity(
      summaryText: summary.toString().trim(),
      vynCardSvg: svg.toString().trim(),
      generatedAtEpochMs: generatedAtEpochMs,
    );
  }

  static String _hexRgb(int argb) =>
      '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  static String _xmlEscape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

class _TrackAccum {
  _TrackAccum({required this.track, required this.accentArgb});

  final TrackEntity track;
  final int accentArgb;
  int playCount = 0;
  int seconds = 0;
}

class _ArtistAccum {
  _ArtistAccum({required this.name, required this.accentArgb});

  final String name;
  final int accentArgb;
  int playCount = 0;
  int seconds = 0;
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
