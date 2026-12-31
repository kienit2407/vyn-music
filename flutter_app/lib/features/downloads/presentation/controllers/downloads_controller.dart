import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/domain/entities/playback_state.dart';
import '../../domain/entities/download_entities.dart';
import '../../domain/repositories/downloads_repository.dart';

enum DownloadsSectionTab { queue, smartSettings }

enum _SingleTransferOutcome { completed, failed, interrupted }

@immutable
class DownloadsUiState {
  const DownloadsUiState({
    required this.vault,
    this.activeSection = DownloadsSectionTab.queue,
    this.isProcessingQueue = false,
    this.isOnWifi = true,
    this.confirmClearCacheOpen = false,
    this.keptPlaylistIds = const <String>{},
    this.customDownloadFolder,
    this.noticeMessage,
    this.errorMessage,
  });

  final StorageVaultSnapshotEntity vault;
  final DownloadsSectionTab activeSection;
  final bool isProcessingQueue;
  final bool isOnWifi;
  final bool confirmClearCacheOpen;

  /// Upstream `#61` / `#121`: playlists kept synchronized for offline download.
  final Set<String> keptPlaylistIds;

  /// Upstream `#118`: optional user-chosen folder for saving downloaded audio files.
  final String? customDownloadFolder;
  final String? noticeMessage;
  final String? errorMessage;

  DownloadsUiState copyWith({
    StorageVaultSnapshotEntity? vault,
    DownloadsSectionTab? activeSection,
    bool? isProcessingQueue,
    bool? isOnWifi,
    bool? confirmClearCacheOpen,
    Set<String>? keptPlaylistIds,
    String? customDownloadFolder,
    bool clearCustomDownloadFolder = false,
    String? noticeMessage,
    bool clearNotice = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return DownloadsUiState(
      vault: vault ?? this.vault,
      activeSection: activeSection ?? this.activeSection,
      isProcessingQueue: isProcessingQueue ?? this.isProcessingQueue,
      isOnWifi: isOnWifi ?? this.isOnWifi,
      confirmClearCacheOpen:
          confirmClearCacheOpen ?? this.confirmClearCacheOpen,
      keptPlaylistIds: keptPlaylistIds ?? this.keptPlaylistIds,
      customDownloadFolder: clearCustomDownloadFolder
          ? null
          : (customDownloadFolder ?? this.customDownloadFolder),
      noticeMessage: clearNotice ? null : (noticeMessage ?? this.noticeMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DownloadsUiState &&
          other.vault == vault &&
          other.activeSection == activeSection &&
          other.isProcessingQueue == isProcessingQueue &&
          other.isOnWifi == isOnWifi &&
          other.confirmClearCacheOpen == confirmClearCacheOpen &&
          setEquals(other.keptPlaylistIds, keptPlaylistIds) &&
          other.customDownloadFolder == customDownloadFolder &&
          other.noticeMessage == noticeMessage &&
          other.errorMessage == errorMessage;

  @override
  int get hashCode => Object.hash(
    vault,
    activeSection,
    isProcessingQueue,
    isOnWifi,
    confirmClearCacheOpen,
    Object.hashAllUnordered(keptPlaylistIds),
    customDownloadFolder,
    noticeMessage,
    errorMessage,
  );
}

/// Manages Downloads Queue, opt-in Smart Downloads, and isolated Cached Library.
///
/// Key guarantees:
/// - **Partial-error isolation**: failure on one item transitions ONLY that item
///   to `DownloadTaskStatus.failed` while remaining queued items keep processing.
/// - **Serialized vault commits & re-entrancy guards**: interleaved mutations
///   never clobber each other; double-tapping Retry or Clear Cache is safe.
/// - **Smart Downloads opt-in**: disabled by default; `enabled`, `wifiOnly`,
///   `storageCapBytes`, lyrics TTL, and source authorization are enforced on
///   enqueue, queue processing, AND retry.
/// - **Cache isolation**: `confirmClearCache()` deletes ONLY `cachedEntries` and
///   NEVER touches `downloads` or `protectedLocalImportIds`.
class DownloadsController extends StateNotifier<DownloadsUiState> {
  DownloadsController({
    required DownloadsRepository repository,
    required StorageVaultSnapshotEntity initialVault,
    int Function()? nowEpochMs,
  }) : _repository = repository,
       _nowEpochMs =
           nowEpochMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       super(DownloadsUiState(vault: initialVault));

  final DownloadsRepository _repository;
  final int Function() _nowEpochMs;
  final Set<String> _inFlightItemIds = {};
  Future<void> _persistChain = Future<void>.value();
  bool _clearingCache = false;
  int _seq = 1;

  int get currentEpochMs => _nowEpochMs();

  Future<void> syncFromRepositoryIfUnchanged() async {
    final initial = state.vault;
    try {
      final loaded = await _repository.loadVault();
      if (!mounted) return;
      if (state.vault == initial && loaded != initial) {
        state = state.copyWith(vault: loaded);
      }
      await purgeExpiredLyrics();
    } catch (_) {
      // Keep initial vault safely.
    }
  }

  /// Purges offline lyrics whose TTL has expired without deleting audio downloads.
  Future<int> purgeExpiredLyrics() async {
    final now = _nowEpochMs();
    var purged = 0;
    final updated = [
      for (final item in state.vault.downloads)
        if (item.isLyricsExpired(now)) ...[
          (() {
            purged++;
            return item.copyWith(lyricsSaved: false, clearLyricsExpiry: true);
          })(),
        ] else
          item,
    ];
    if (purged == 0) return 0;
    final ok = await _mutateVault(
      (v) => v.copyWith(downloads: List<DownloadItemEntity>.unmodifiable(updated)),
    );
    return ok ? purged : 0;
  }

  void selectSection(DownloadsSectionTab tab) {
    if (state.activeSection == tab) return;
    state = state.copyWith(activeSection: tab, clearError: true);
  }

  void setNetworkOnWifi(bool onWifi) {
    if (state.isOnWifi == onWifi) return;
    state = state.copyWith(isOnWifi: onWifi);
  }

  void dismissNotice() {
    state = state.copyWith(clearNotice: true, clearError: true);
  }

  // ---------------------------------------------------------------------------
  // Enqueue & Queue Processing with Partial-Error Isolation
  // ---------------------------------------------------------------------------

  Future<bool> enqueueDownload({
    required TrackEntity track,
    int totalBytes = 8000000,
    int accentArgb = 0xFFFF3048,
    DownloadAuthorizationStatus authorization =
        DownloadAuthorizationStatus.authorized,
    bool fromSmartDownload = false,
  }) async {
    if (authorization != DownloadAuthorizationStatus.authorized) {
      state = state.copyWith(
        errorMessage:
            'Refused "${track.title}": only authorized media sources may be downloaded.',
      );
      return false;
    }

    final activeExists = state.vault.downloads.any(
      (d) =>
          d.track.id == track.id &&
          d.status != DownloadTaskStatus.cancelled &&
          d.status != DownloadTaskStatus.failed,
    );
    if (activeExists) {
      state = state.copyWith(
        noticeMessage: '"${track.title}" is already in your Downloads.',
      );
      return false;
    }

    final item = DownloadItemEntity(
      id: 'dl_${track.id}_${_seq++}',
      track: track,
      status: DownloadTaskStatus.queued,
      progress: 0.0,
      bytesDownloaded: 0,
      totalBytes: totalBytes > 0 ? totalBytes : 8000000,
      accentArgb: accentArgb,
      authorization: authorization,
      fromSmartDownload: fromSmartDownload,
    );

    return _mutateVault(
      (vault) {
        // Replace any stale failed/cancelled row for the same track ID to avoid duplicates.
        final pruned = vault.downloads
            .where((d) => d.track.id != track.id)
            .toList(growable: false);
        return vault.copyWith(
          downloads: List<DownloadItemEntity>.unmodifiable([item, ...pruned]),
        );
      },
      notice: 'Queued "${track.title}" for offline download.',
    );
  }

  /// Processes all currently queued items sequentially with **partial-error isolation**:
  /// an exception on item N marks ONLY item N as `failed` and continues with N+1.
  /// User-initiated Pause / Cancel / Delete mid-transfer is treated as `skipped`,
  /// NEVER misreported as a failure.
  Future<({int completed, int failed, int skipped})> processQueue() async {
    if (state.isProcessingQueue) {
      return (completed: 0, failed: 0, skipped: 0);
    }
    state = state.copyWith(
      isProcessingQueue: true,
      clearError: true,
      clearNotice: true,
    );

    var completedCount = 0;
    var failedCount = 0;
    var skippedCount = 0;

    final targetIds = state.vault.downloads
        .where((d) => d.status == DownloadTaskStatus.queued)
        .map((d) => d.id)
        .toList(growable: false);

    try {
      for (final id in targetIds) {
        if (!mounted) break;
        final current = _findItem(id);
        if (current == null || current.status != DownloadTaskStatus.queued) {
          continue;
        }
        if (_inFlightItemIds.contains(id)) {
          skippedCount++;
          continue;
        }

        final blockReason = _checkSmartDownloadBlockReason(current);
        if (blockReason != null) {
          skippedCount++;
          await _replaceItem(
            current.copyWith(
              status: DownloadTaskStatus.paused,
              errorMessage: blockReason,
            ),
          );
          continue;
        }

        final outcome = await _executeSingleItem(current);
        switch (outcome) {
          case _SingleTransferOutcome.completed:
            completedCount++;
          case _SingleTransferOutcome.failed:
            failedCount++;
          case _SingleTransferOutcome.interrupted:
            skippedCount++;
        }
      }
    } finally {
      if (mounted) {
        final summary = failedCount > 0
            ? 'Queue finished: $completedCount completed, $failedCount failed (other items unaffected).'
            : (skippedCount > 0
                  ? 'Queue finished: $completedCount completed, $skippedCount paused/skipped.'
                  : (completedCount > 0
                        ? 'Completed $completedCount download(s).'
                        : null));
        state = state.copyWith(
          isProcessingQueue: false,
          noticeMessage: (completedCount > 0 || skippedCount > 0)
              ? summary
              : null,
          errorMessage: failedCount > 0 && completedCount == 0
              ? 'Download failed ($failedCount item(s)). Tap Retry on failed entries.'
              : null,
        );
      }
    }
    return (
      completed: completedCount,
      failed: failedCount,
      skipped: skippedCount,
    );
  }

  /// Evaluates Smart Downloads policy (`enabled`, `wifiOnly`, `storageCapBytes`).
  String? _checkSmartDownloadBlockReason(DownloadItemEntity item) {
    if (!item.fromSmartDownload) return null;
    final cfg = state.vault.smartConfig;
    if (!cfg.enabled) {
      return 'Paused: Smart Downloads is turned off.';
    }
    if (cfg.wifiOnly && !state.isOnWifi) {
      return 'Paused: waiting for Wi-Fi (Wi-Fi only active).';
    }
    if (state.vault.totalDownloadedBytes + item.totalBytes >
        cfg.storageCapBytes) {
      return 'Paused: Smart Downloads storage cap (${cfg.storageCapMb} MB) reached.';
    }
    return null;
  }

  Future<_SingleTransferOutcome> _executeSingleItem(
    DownloadItemEntity item,
  ) async {
    if (!mounted || _inFlightItemIds.contains(item.id)) {
      return _SingleTransferOutcome.interrupted;
    }

    // Controller-level authorization guard (never rely solely on repository).
    if (item.authorization != DownloadAuthorizationStatus.authorized) {
      await _replaceItem(
        item.copyWith(
          status: DownloadTaskStatus.failed,
          errorMessage: 'Source is not authorized for offline download.',
        ),
      );
      return _SingleTransferOutcome.failed;
    }

    _inFlightItemIds.add(item.id);
    try {
      await _replaceItem(
        item.copyWith(
          status: DownloadTaskStatus.downloading,
          clearErrorMessage: true,
        ),
      );
      await _repository.executeDownload(item, (progress, bytes) {
        if (!mounted) return;
        final live = _findItem(item.id);
        if (live == null ||
            live.status == DownloadTaskStatus.paused ||
            live.status == DownloadTaskStatus.cancelled) {
          return;
        }
        _replaceItemSync(
          live.copyWith(
            status: DownloadTaskStatus.downloading,
            progress: progress,
            bytesDownloaded: bytes.clamp(0, live.totalBytes),
          ),
        );
      });
      if (!mounted) return _SingleTransferOutcome.interrupted;
      final latest = _findItem(item.id);
      if (latest == null ||
          latest.status == DownloadTaskStatus.paused ||
          latest.status == DownloadTaskStatus.cancelled) {
        return _SingleTransferOutcome.interrupted;
      }
      final cfg = state.vault.smartConfig;
      final saveLyrics = cfg.enabled && cfg.autoSaveLyrics;
      final lyricsExpiry = saveLyrics
          ? _nowEpochMs() + cfg.lyricsTtlDays * 86400000
          : null;
      await _replaceItem(
        latest.copyWith(
          status: DownloadTaskStatus.completed,
          progress: 1.0,
          bytesDownloaded: latest.totalBytes,
          clearErrorMessage: true,
          lyricsSaved: saveLyrics || latest.lyricsSaved,
          lyricsExpiresAtEpochMs: lyricsExpiry ?? latest.lyricsExpiresAtEpochMs,
        ),
      );
      return _SingleTransferOutcome.completed;
    } catch (err) {
      if (!mounted) return _SingleTransferOutcome.interrupted;
      final latest = _findItem(item.id);
      if (latest == null ||
          latest.status == DownloadTaskStatus.cancelled ||
          latest.status == DownloadTaskStatus.paused) {
        return _SingleTransferOutcome.interrupted;
      }
      final msg = err.toString().replaceFirst('Bad state: ', '');
      await _replaceItem(
        latest.copyWith(
          status: DownloadTaskStatus.failed,
          errorMessage: msg.isEmpty ? 'Transfer failed.' : msg,
        ),
      );
      return _SingleTransferOutcome.failed;
    } finally {
      _inFlightItemIds.remove(item.id);
    }
  }

  Future<void> pauseItem(String id) async {
    final item = _findItem(id);
    if (item == null) return;
    if (item.status != DownloadTaskStatus.queued &&
        item.status != DownloadTaskStatus.downloading) {
      return;
    }
    await _replaceItem(
      item.copyWith(status: DownloadTaskStatus.paused),
      notice: 'Paused "${item.track.title}".',
    );
  }

  Future<void> resumeItem(String id) async {
    final item = _findItem(id);
    if (item == null || item.status != DownloadTaskStatus.paused) return;
    await _replaceItem(
      item.copyWith(
        status: DownloadTaskStatus.queued,
        clearErrorMessage: true,
      ),
      notice: 'Resumed "${item.track.title}" in queue.',
    );
  }

  Future<bool> retryItem(String id) async {
    if (state.isProcessingQueue || _inFlightItemIds.contains(id)) {
      return false;
    }
    final item = _findItem(id);
    if (item == null) return false;
    if (item.status != DownloadTaskStatus.failed &&
        item.status != DownloadTaskStatus.cancelled) {
      return false;
    }

    // Enforce Smart Downloads policy on retry as well.
    final blockReason = _checkSmartDownloadBlockReason(item);
    if (blockReason != null) {
      await _replaceItem(
        item.copyWith(
          status: DownloadTaskStatus.paused,
          errorMessage: blockReason,
        ),
        notice: blockReason,
      );
      return false;
    }

    // Mark in-flight BEFORE any await to eliminate double-tap race windows.
    final reset = item.copyWith(
      status: DownloadTaskStatus.queued,
      progress: 0.0,
      bytesDownloaded: 0,
      clearErrorMessage: true,
    );
    _replaceItemSync(reset);
    final outcome = await _executeSingleItem(reset);
    return outcome == _SingleTransferOutcome.completed;
  }

  Future<void> cancelItem(String id) async {
    final item = _findItem(id);
    if (item == null || item.status == DownloadTaskStatus.completed) return;
    await _replaceItem(
      item.copyWith(
        status: DownloadTaskStatus.cancelled,
        progress: 0.0,
        bytesDownloaded: 0,
        clearErrorMessage: true,
      ),
      notice: 'Cancelled "${item.track.title}".',
    );
  }

  Future<void> deleteDownload(String id) async {
    final item = _findItem(id);
    if (item == null) return;
    await _mutateVault(
      (vault) => vault.copyWith(
        downloads: List<DownloadItemEntity>.unmodifiable(
          vault.downloads.where((d) => d.id != id),
        ),
      ),
      notice: 'Deleted offline download "${item.track.title}".',
    );
  }

  // ---------------------------------------------------------------------------
  // Opt-in Smart Downloads
  // ---------------------------------------------------------------------------

  Future<void> updateSmartConfig(SmartDownloadsConfigEntity config) async {
    await _mutateVault(
      (vault) => vault.copyWith(smartConfig: config),
      notice: config.enabled
          ? 'Smart Downloads enabled (${config.wifiOnly ? "Wi-Fi only" : "Wi-Fi & cellular"}, cap ${config.storageCapMb} MB).'
          : 'Smart Downloads turned off.',
    );
  }

  /// Evaluates liked tracks for Smart Downloads ONLY when explicitly opted in.
  Future<int> enqueueSmartDownloadsForLiked(
    List<TrackEntity> likedTracks,
  ) async {
    final cfg = state.vault.smartConfig;
    if (!cfg.enabled || !cfg.autoDownloadLikedTracks) {
      state = state.copyWith(
        noticeMessage:
            'Smart Downloads is off. Enable it explicitly to queue liked tracks.',
      );
      return 0;
    }
    if (cfg.wifiOnly && !state.isOnWifi) {
      state = state.copyWith(
        noticeMessage:
            'Smart Downloads waiting for Wi-Fi (Wi-Fi only policy active).',
      );
      return 0;
    }

    var queued = 0;
    for (final track in likedTracks) {
      final exists = state.vault.downloads.any(
        (d) =>
            d.track.id == track.id &&
            d.status != DownloadTaskStatus.cancelled &&
            d.status != DownloadTaskStatus.failed,
      );
      if (exists) continue;
      final added = await enqueueDownload(
        track: track,
        fromSmartDownload: true,
      );
      if (added) queued++;
    }
    return queued;
  }

  // ---------------------------------------------------------------------------
  // Isolated Cached Library (`Dialog::ConfirmClearCache`)
  // ---------------------------------------------------------------------------

  void requestClearCache() {
    if (state.vault.cachedEntries.isEmpty) {
      state = state.copyWith(noticeMessage: 'Audio cache is already empty.');
      return;
    }
    state = state.copyWith(confirmClearCacheOpen: true, clearError: true);
  }

  void cancelClearCache() {
    state = state.copyWith(confirmClearCacheOpen: false);
  }

  /// Clears ONLY `cachedEntries` — mathematically preserves `downloads` and
  /// `protectedLocalImportIds` (`FEATURE_PARITY.md`). Guarded against double-submit.
  Future<int> confirmClearCache() async {
    if (!state.confirmClearCacheOpen || _clearingCache) return 0;
    _clearingCache = true;
    try {
      final freedBytes = state.vault.totalCacheBytes;
      final count = state.vault.cachedEntries.length;
      final ok = await _mutateVault(
        (vault) => vault.clearCacheOnly(),
        closeConfirmClearCache: true,
        notice:
            'Cleared $count cached item(s) (${_formatBytes(freedBytes)}). Downloads and Local Imports were not affected.',
      );
      return ok ? freedBytes : 0;
    } finally {
      _clearingCache = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Helpers (serialized mutation & persistence without lost-update clobbering)
  // ---------------------------------------------------------------------------

  DownloadItemEntity? _findItem(String id) {
    for (final item in state.vault.downloads) {
      if (item.id == id) return item;
    }
    return null;
  }

  void _replaceItemSync(DownloadItemEntity updated) {
    final nextList = [
      for (final item in state.vault.downloads)
        if (item.id == updated.id) updated else item,
    ];
    state = state.copyWith(
      vault: state.vault.copyWith(
        downloads: List<DownloadItemEntity>.unmodifiable(nextList),
      ),
    );
  }

  Future<bool> _replaceItem(
    DownloadItemEntity updated, {
    String? notice,
  }) {
    return _mutateVault(
      (vault) {
        final nextList = [
          for (final item in vault.downloads)
            if (item.id == updated.id) updated else item,
        ];
        return vault.copyWith(
          downloads: List<DownloadItemEntity>.unmodifiable(nextList),
        );
      },
      notice: notice,
    );
  }

  /// Applies [transform] synchronously onto the latest `state.vault` so no
  /// interleaved progress/pause/delete update is ever overwritten, then persists
  /// sequentially through `_persistChain`.
  Future<bool> _mutateVault(
    StorageVaultSnapshotEntity Function(StorageVaultSnapshotEntity current)
    transform, {
    String? notice,
    bool closeConfirmClearCache = false,
  }) {
    if (!mounted) return Future<bool>.value(false);
    final previous = state.vault;
    final next = transform(previous);
    state = state.copyWith(
      vault: next,
      confirmClearCacheOpen: closeConfirmClearCache ? false : null,
      noticeMessage: notice,
      clearError: true,
    );

    final run = _persistChain.then((_) async {
      try {
        await _repository.saveVault(next);
        return true;
      } catch (_) {
        if (mounted) {
          // Restore only if no newer mutation succeeded on top, and always surface error.
          state = state.copyWith(
            vault: state.vault == next ? previous : state.vault,
            confirmClearCacheOpen: closeConfirmClearCache ? false : null,
            errorMessage: 'Unable to persist storage changes.',
            clearNotice: true,
          );
        }
        return false;
      }
    });
    _persistChain = run.then((_) {});
    return run;
  }

  /// Upstream `#61` / `#121`: marks or unmarks a playlist to stay downloaded
  /// offline as new tracks are added to it.
  void toggleKeepPlaylistOffline(String playlistId) {
    final trimmed = playlistId.trim();
    if (trimmed.isEmpty) return;
    final next = Set<String>.from(state.keptPlaylistIds);
    final added = next.add(trimmed);
    if (!added) {
      next.remove(trimmed);
    }
    state = state.copyWith(
      keptPlaylistIds: Set<String>.unmodifiable(next),
      noticeMessage: added
          ? 'Playlist kept offline — newly added tracks will queue automatically.'
          : 'Stopped keeping playlist synchronized offline.',
      clearError: true,
    );
  }

  /// Upstream `#61`: queues newly added tracks for a kept playlist without
  /// re-downloading tracks already present in the download vault.
  Future<int> syncKeptPlaylistTracks(
    String playlistId,
    List<TrackEntity> tracks,
  ) async {
    if (!state.keptPlaylistIds.contains(playlistId.trim())) {
      return 0;
    }
    final existingIds = state.vault.downloads.map((d) => d.track.id).toSet();
    var queued = 0;
    for (final track in tracks) {
      if (existingIds.contains(track.id)) continue;
      final ok = await enqueueDownload(track: track);
      if (ok) {
        existingIds.add(track.id);
        queued++;
      }
    }
    return queued;
  }

  /// Upstream `#118`: sets or clears a user-chosen destination folder for
  /// downloaded files (validating non-empty path without path traversal).
  bool setCustomDownloadFolder(String? folderPath) {
    if (folderPath == null || folderPath.trim().isEmpty) {
      state = state.copyWith(
        clearCustomDownloadFolder: true,
        noticeMessage: 'Downloads will be saved to Vyn app storage.',
        clearError: true,
      );
      return true;
    }
    final normalized = folderPath.trim();
    if (normalized.contains('..')) {
      state = state.copyWith(
        errorMessage: 'Invalid download folder path.',
        clearNotice: true,
      );
      return false;
    }
    state = state.copyWith(
      customDownloadFolder: normalized,
      noticeMessage: 'Custom download folder selected.',
      clearError: true,
    );
    return true;
  }

  static String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }
}
