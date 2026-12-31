import '../../../home/data/repositories/authorized_local_home_repository.dart';
import '../../domain/entities/download_entities.dart';
import '../../domain/repositories/downloads_repository.dart';

/// Authorized local Downloads & Cached Library repository (`MIGRATION_PLAN.md`
/// §9, §10.2–10.4, §12 Phase 9).
///
/// Uses original Vyn local studio fixtures only; zero third-party media scraping
/// or network requests. Supports deterministic custom [executor] injection so
/// partial-error isolation and retry transitions can be tested reproducibly.
class AuthorizedLocalDownloadsRepository implements DownloadsRepository {
  AuthorizedLocalDownloadsRepository({
    StorageVaultSnapshotEntity? initialVault,
    DownloadItemExecutor? executor,
  }) : _vault = initialVault ?? buildDefaultVault(),
       _executor = executor;

  StorageVaultSnapshotEntity _vault;
  final DownloadItemExecutor? _executor;

  static StorageVaultSnapshotEntity buildDefaultVault({int? nowEpochMs}) {
    final now = nowEpochMs ?? DateTime.now().millisecondsSinceEpoch;
    final t1 = AuthorizedLocalHomeRepository.catalogById['vyn_local_01']!;
    final t2 = AuthorizedLocalHomeRepository.catalogById['vyn_local_02']!;
    final t3 = AuthorizedLocalHomeRepository.catalogById['vyn_local_03']!;
    final t4 = AuthorizedLocalHomeRepository.catalogById['vyn_local_04']!;
    final t5 = AuthorizedLocalHomeRepository.catalogById['vyn_local_05']!;

    return StorageVaultSnapshotEntity(
      downloads: [
        DownloadItemEntity(
          id: 'dl_vyn_local_03',
          track: t3.track,
          status: DownloadTaskStatus.completed,
          progress: 1.0,
          bytesDownloaded: 8420000,
          totalBytes: 8420000,
          accentArgb: t3.accentArgb,
          lyricsSaved: true,
          lyricsExpiresAtEpochMs: now + 14 * 86400000,
        ),
        DownloadItemEntity(
          id: 'dl_vyn_local_01',
          track: t1.track,
          status: DownloadTaskStatus.queued,
          progress: 0.0,
          bytesDownloaded: 0,
          totalBytes: 9180000,
          accentArgb: t1.accentArgb,
        ),
        DownloadItemEntity(
          id: 'dl_vyn_local_02',
          track: t2.track,
          status: DownloadTaskStatus.paused,
          progress: 0.42,
          bytesDownloaded: 4410000,
          totalBytes: 10500000,
          accentArgb: t2.accentArgb,
        ),
      ],
      cachedEntries: [
        CachedAudioEntryEntity(
          id: 'cache_vyn_local_04',
          track: t4.track,
          sizeBytes: 6250000,
          lastAccessedEpochMs: 1735648000000,
          accentArgb: t4.accentArgb,
          formatLabel: 'Opus · Cached stream',
        ),
        CachedAudioEntryEntity(
          id: 'cache_vyn_local_05',
          track: t5.track,
          sizeBytes: 4920000,
          lastAccessedEpochMs: 1735642000000,
          accentArgb: t5.accentArgb,
          formatLabel: 'Opus · Cached stream',
        ),
      ],
      protectedLocalImportIds: const {'loc_imp_01', 'loc_imp_02'},
      smartConfig: const SmartDownloadsConfigEntity(), // Opt-in OFF by default.
    );
  }

  @override
  Future<StorageVaultSnapshotEntity> loadVault() async => _vault;

  @override
  Future<StorageVaultSnapshotEntity> saveVault(
    StorageVaultSnapshotEntity snapshot,
  ) async {
    _vault = snapshot;
    return _vault;
  }

  @override
  Future<void> executeDownload(
    DownloadItemEntity item,
    void Function(double progress, int bytesDownloaded) onProgress,
  ) async {
    if (item.authorization != DownloadAuthorizationStatus.authorized) {
      throw StateError(
        'Source is not authorized for offline download.',
      );
    }
    if (_executor != null) {
      await _executor(item, onProgress);
      return;
    }
    final halfBytes = (item.totalBytes * 0.5).round();
    onProgress(0.5, halfBytes);
    await Future<void>.delayed(Duration.zero);
    onProgress(1.0, item.totalBytes);
  }
}
