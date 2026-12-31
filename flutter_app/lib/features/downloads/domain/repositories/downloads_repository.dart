/// Pure-Dart Downloads & Cached Library repository contract.
library;

import '../entities/download_entities.dart';

/// Executes a single authorized download transfer, reporting incremental progress
/// in `(0.0..1.0]` or throwing a descriptive error for partial-error isolation.
typedef DownloadItemExecutor = Future<void> Function(
  DownloadItemEntity item,
  void Function(double progress, int bytesDownloaded) onProgress,
);

abstract class DownloadsRepository {
  Future<StorageVaultSnapshotEntity> loadVault();

  Future<StorageVaultSnapshotEntity> saveVault(
    StorageVaultSnapshotEntity snapshot,
  );

  /// Transfers a single authorized download item; throwing fails ONLY this item
  /// without aborting remaining items in the queue.
  Future<void> executeDownload(
    DownloadItemEntity item,
    void Function(double progress, int bytesDownloaded) onProgress,
  );
}
