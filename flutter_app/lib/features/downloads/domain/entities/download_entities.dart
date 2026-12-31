/// Pure-Dart Downloads Queue, Smart Downloads (opt-in), and Cached Library
/// domain entities (`MIGRATION_PLAN.md` §9, §10.2–10.4, §12 Phase 9;
/// `FEATURE_PARITY.md` `Dialog::ConfirmClearCache`, `Action::Download*`).
///
/// Zero `package:flutter/` or Riverpod imports. Strictly enforces:
/// 1. Partial-error isolation: one failed download item NEVER halts the queue.
/// 2. Smart Downloads is strictly opt-in (`enabled == false` by default).
/// 3. Cached Library is physically partitioned from Downloads and Local Imports:
///    cache eviction or `ConfirmClearCache` NEVER deletes Downloads or Local Imports.
library;

import '../../../player/domain/entities/playback_state.dart';

/// Lifecycle states for a single entry in the Downloads queue.
enum DownloadTaskStatus {
  queued,
  downloading,
  paused,
  completed,
  failed,
  cancelled;

  String get displayLabel => switch (this) {
    DownloadTaskStatus.queued => 'Queued',
    DownloadTaskStatus.downloading => 'Downloading',
    DownloadTaskStatus.paused => 'Paused',
    DownloadTaskStatus.completed => 'Downloaded',
    DownloadTaskStatus.failed => 'Failed',
    DownloadTaskStatus.cancelled => 'Cancelled',
  };
}

/// Source entitlement gate (`MIGRATION_PLAN.md` §2.5, §10.3).
enum DownloadAuthorizationStatus {
  authorized,
  unauthorizedSource,
}

/// Single download task item with honest progress and error provenance.
class DownloadItemEntity {
  const DownloadItemEntity({
    required this.id,
    required this.track,
    required this.status,
    required this.progress,
    required this.bytesDownloaded,
    required this.totalBytes,
    required this.accentArgb,
    this.authorization = DownloadAuthorizationStatus.authorized,
    this.errorMessage,
    this.lyricsSaved = false,
    this.lyricsExpiresAtEpochMs,
    this.fromSmartDownload = false,
  });

  final String id;
  final TrackEntity track;
  final DownloadTaskStatus status;

  /// Normalized real progress in `[0.0, 1.0]`.
  final double progress;
  final int bytesDownloaded;
  final int totalBytes;
  final int accentArgb;
  final DownloadAuthorizationStatus authorization;
  final String? errorMessage;
  final bool lyricsSaved;
  final int? lyricsExpiresAtEpochMs;
  final bool fromSmartDownload;

  /// Only completed, authorized downloads with positive bytes are offline-ready.
  bool get isOfflineReady =>
      status == DownloadTaskStatus.completed &&
      authorization == DownloadAuthorizationStatus.authorized &&
      totalBytes > 0 &&
      bytesDownloaded >= totalBytes;

  /// True only when offline lyrics are saved AND their TTL has not expired.
  bool hasValidOfflineLyrics(int nowEpochMs) =>
      lyricsSaved &&
      (lyricsExpiresAtEpochMs == null || lyricsExpiresAtEpochMs! > nowEpochMs);

  /// True when offline lyrics existed but have passed their configured TTL.
  bool isLyricsExpired(int nowEpochMs) =>
      lyricsSaved &&
      lyricsExpiresAtEpochMs != null &&
      lyricsExpiresAtEpochMs! <= nowEpochMs;

  DownloadItemEntity copyWith({
    DownloadTaskStatus? status,
    double? progress,
    int? bytesDownloaded,
    int? totalBytes,
    DownloadAuthorizationStatus? authorization,
    String? errorMessage,
    bool clearErrorMessage = false,
    bool? lyricsSaved,
    int? lyricsExpiresAtEpochMs,
    bool clearLyricsExpiry = false,
    bool? fromSmartDownload,
  }) {
    return DownloadItemEntity(
      id: id,
      track: track,
      status: status ?? this.status,
      progress: (progress ?? this.progress).clamp(0.0, 1.0),
      bytesDownloaded: bytesDownloaded ?? this.bytesDownloaded,
      totalBytes: totalBytes ?? this.totalBytes,
      accentArgb: accentArgb,
      authorization: authorization ?? this.authorization,
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
      lyricsSaved: lyricsSaved ?? this.lyricsSaved,
      lyricsExpiresAtEpochMs: clearLyricsExpiry
          ? null
          : (lyricsExpiresAtEpochMs ?? this.lyricsExpiresAtEpochMs),
      fromSmartDownload: fromSmartDownload ?? this.fromSmartDownload,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DownloadItemEntity &&
          other.id == id &&
          other.track == track &&
          other.status == status &&
          other.progress == progress &&
          other.bytesDownloaded == bytesDownloaded &&
          other.totalBytes == totalBytes &&
          other.accentArgb == accentArgb &&
          other.authorization == authorization &&
          other.errorMessage == errorMessage &&
          other.lyricsSaved == lyricsSaved &&
          other.lyricsExpiresAtEpochMs == lyricsExpiresAtEpochMs &&
          other.fromSmartDownload == fromSmartDownload;

  @override
  int get hashCode => Object.hash(
    id,
    track,
    status,
    progress,
    bytesDownloaded,
    totalBytes,
    accentArgb,
    authorization,
    errorMessage,
    lyricsSaved,
    lyricsExpiresAtEpochMs,
    fromSmartDownload,
  );
}

/// Opt-in Smart Downloads settings (`MIGRATION_PLAN.md` §10.2 & §10.4).
///
/// Strictly OFF by default (`enabled == false`); never downloads automatically
/// without explicit user opt-in and authorized media provenance.
class SmartDownloadsConfigEntity {
  const SmartDownloadsConfigEntity({
    this.enabled = false,
    this.wifiOnly = true,
    this.autoDownloadLikedTracks = false,
    this.autoSaveLyrics = false,
    this.lyricsTtlDays = 14,
    this.storageCapMb = 512,
  });

  final bool enabled;
  final bool wifiOnly;
  final bool autoDownloadLikedTracks;
  final bool autoSaveLyrics;
  final int lyricsTtlDays;
  final int storageCapMb;

  int get storageCapBytes => storageCapMb * 1024 * 1024;

  SmartDownloadsConfigEntity copyWith({
    bool? enabled,
    bool? wifiOnly,
    bool? autoDownloadLikedTracks,
    bool? autoSaveLyrics,
    int? lyricsTtlDays,
    int? storageCapMb,
  }) {
    return SmartDownloadsConfigEntity(
      enabled: enabled ?? this.enabled,
      wifiOnly: wifiOnly ?? this.wifiOnly,
      autoDownloadLikedTracks:
          autoDownloadLikedTracks ?? this.autoDownloadLikedTracks,
      autoSaveLyrics: autoSaveLyrics ?? this.autoSaveLyrics,
      lyricsTtlDays: (lyricsTtlDays ?? this.lyricsTtlDays).clamp(1, 90),
      storageCapMb: (storageCapMb ?? this.storageCapMb).clamp(128, 8192),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SmartDownloadsConfigEntity &&
          other.enabled == enabled &&
          other.wifiOnly == wifiOnly &&
          other.autoDownloadLikedTracks == autoDownloadLikedTracks &&
          other.autoSaveLyrics == autoSaveLyrics &&
          other.lyricsTtlDays == lyricsTtlDays &&
          other.storageCapMb == storageCapMb;

  @override
  int get hashCode => Object.hash(
    enabled,
    wifiOnly,
    autoDownloadLikedTracks,
    autoSaveLyrics,
    lyricsTtlDays,
    storageCapMb,
  );
}

/// Evictable cached audio entry kept completely separate from Downloads and Local Imports.
class CachedAudioEntryEntity {
  const CachedAudioEntryEntity({
    required this.id,
    required this.track,
    required this.sizeBytes,
    required this.lastAccessedEpochMs,
    required this.accentArgb,
    required this.formatLabel,
  });

  final String id;
  final TrackEntity track;
  final int sizeBytes;
  final int lastAccessedEpochMs;
  final int accentArgb;
  final String formatLabel;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CachedAudioEntryEntity &&
          other.id == id &&
          other.track == track &&
          other.sizeBytes == sizeBytes &&
          other.lastAccessedEpochMs == lastAccessedEpochMs &&
          other.accentArgb == accentArgb &&
          other.formatLabel == formatLabel;

  @override
  int get hashCode => Object.hash(
    id,
    track,
    sizeBytes,
    lastAccessedEpochMs,
    accentArgb,
    formatLabel,
  );
}

/// Storage vault snapshot keeping Downloads, Cached Library, and Local Imports
/// as three strictly isolated namespaces.
class StorageVaultSnapshotEntity {
  const StorageVaultSnapshotEntity({
    required this.downloads,
    required this.cachedEntries,
    required this.protectedLocalImportIds,
    required this.smartConfig,
  });

  final List<DownloadItemEntity> downloads;
  final List<CachedAudioEntryEntity> cachedEntries;

  /// Canonical IDs of Local Imports stored outside cache; cache eviction or
  /// `clearCacheOnly()` MUST NEVER remove any ID here or in [downloads].
  final Set<String> protectedLocalImportIds;
  final SmartDownloadsConfigEntity smartConfig;

  int get totalDownloadedBytes => downloads
      .where((d) => d.status == DownloadTaskStatus.completed)
      .fold<int>(0, (sum, d) => sum + d.bytesDownloaded);

  int get totalCacheBytes =>
      cachedEntries.fold<int>(0, (sum, c) => sum + c.sizeBytes);

  int get activeDownloadsCount => downloads
      .where(
        (d) =>
            d.status == DownloadTaskStatus.queued ||
            d.status == DownloadTaskStatus.downloading,
      )
      .length;

  /// Pure cache-eviction helper: wipes ONLY [cachedEntries] while preserving
  /// 100% of [downloads] and [protectedLocalImportIds].
  StorageVaultSnapshotEntity clearCacheOnly() {
    return copyWith(cachedEntries: const []);
  }

  StorageVaultSnapshotEntity copyWith({
    List<DownloadItemEntity>? downloads,
    List<CachedAudioEntryEntity>? cachedEntries,
    Set<String>? protectedLocalImportIds,
    SmartDownloadsConfigEntity? smartConfig,
  }) {
    return StorageVaultSnapshotEntity(
      downloads: downloads ?? this.downloads,
      cachedEntries: cachedEntries ?? this.cachedEntries,
      protectedLocalImportIds:
          protectedLocalImportIds ?? this.protectedLocalImportIds,
      smartConfig: smartConfig ?? this.smartConfig,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StorageVaultSnapshotEntity &&
          _listEquals(other.downloads, downloads) &&
          _listEquals(other.cachedEntries, cachedEntries) &&
          _setEquals(other.protectedLocalImportIds, protectedLocalImportIds) &&
          other.smartConfig == smartConfig;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(downloads),
    Object.hashAll(cachedEntries),
    Object.hashAllUnordered(protectedLocalImportIds),
    smartConfig,
  );
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _setEquals<T>(Set<T> a, Set<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  return a.containsAll(b);
}
