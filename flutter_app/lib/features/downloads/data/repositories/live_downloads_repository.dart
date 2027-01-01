import 'dart:async';
import 'dart:io';

import '../../../../core/network/live_ytm_client.dart';
import '../../domain/entities/download_entities.dart';
import '../../domain/repositories/downloads_repository.dart';
import 'authorized_local_downloads_repository.dart';

/// Real disk-backed Downloads repository that resolves playable YouTube Music
/// streams via [LiveYtmClient] and writes verified audio files atomically
/// (`.part` -> rename) into [downloadsDir].
class LiveDownloadsRepository implements DownloadsRepository {
  LiveDownloadsRepository({
    required LiveYtmClient client,
    required Directory downloadsDir,
    DownloadsRepository? fallback,
    HttpClient Function()? httpClientFactory,
  }) : _client = client,
       _downloadsDir = downloadsDir,
       _fallback = fallback ?? AuthorizedLocalDownloadsRepository(),
       _httpClientFactory = httpClientFactory ?? HttpClient.new;

  final LiveYtmClient _client;
  final Directory _downloadsDir;
  final DownloadsRepository _fallback;
  final HttpClient Function() _httpClientFactory;

  @override
  Future<StorageVaultSnapshotEntity> loadVault() => _fallback.loadVault();

  @override
  Future<StorageVaultSnapshotEntity> saveVault(
    StorageVaultSnapshotEntity snapshot,
  ) => _fallback.saveVault(snapshot);

  /// Resolves a local verified audio file path if [trackId] was downloaded.
  Future<File?> findDownloadedFile(String trackId) async {
    final safeId = trackId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    for (final ext in const <String>['opus', 'm4a', 'webm', 'audio']) {
      final candidate = File('${_downloadsDir.path}/$safeId.$ext');
      if (await candidate.exists() && await candidate.length() > 0) {
        return candidate;
      }
    }
    return null;
  }

  @override
  Future<void> executeDownload(
    DownloadItemEntity item,
    void Function(double progress, int bytesDownloaded) onProgress,
  ) async {
    final resolved = await _client.resolveStream(item.track.id);
    if (resolved == null) {
      throw StateError(
        'Could not resolve a downloadable audio stream for ${item.track.title}.',
      );
    }

    if (!await _downloadsDir.exists()) {
      await _downloadsDir.create(recursive: true);
    }

    final safeId = item.track.id.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final ext = resolved.isOpus ? 'opus' : 'm4a';
    final target = File('${_downloadsDir.path}/$safeId.$ext');
    final part = File('${target.path}.part');

    final http = _httpClientFactory()
      ..connectionTimeout = const Duration(seconds: 15);
    IOSink? sink;
    try {
      final req = await http.getUrl(Uri.parse(resolved.audioUrl));
      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('Download returned HTTP ${res.statusCode}');
      }
      final total = res.contentLength > 0
          ? res.contentLength
          : item.totalBytes.clamp(1, 1 << 30);
      var downloaded = 0;
      sink = part.openWrite();

      await for (final chunk in res) {
        sink.add(chunk);
        downloaded += chunk.length;
        final frac = (downloaded / total).clamp(0.01, 0.99);
        onProgress(frac, downloaded);
      }
      await sink.flush();
      await sink.close();
      sink = null;

      if (downloaded <= 0) {
        throw StateError('Downloaded file was empty.');
      }
      if (await target.exists()) {
        await target.delete();
      }
      await part.rename(target.path);
      onProgress(1.0, downloaded);
    } catch (_) {
      await sink?.close();
      if (await part.exists()) {
        await part.delete();
      }
      rethrow;
    } finally {
      http.close(force: true);
    }
  }
}
