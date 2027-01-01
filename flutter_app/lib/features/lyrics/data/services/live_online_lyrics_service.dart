import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../player/domain/entities/playback_state.dart';
import '../../domain/entities/lyrics_document.dart';

/// Live online lyrics fetcher backed by LRCLib (`https://lrclib.net/api`)
/// with in-memory per-track caching and zero third-party packages.
class LiveOnlineLyricsService {
  LiveOnlineLyricsService({
    Uri? baseUri,
    HttpClient Function()? httpClientFactory,
    Duration timeout = const Duration(seconds: 8),
  }) : _baseUri = baseUri ?? Uri.parse('https://lrclib.net/api'),
       _httpClientFactory = httpClientFactory ?? HttpClient.new,
       _timeout = timeout;

  final Uri _baseUri;
  final HttpClient Function() _httpClientFactory;
  final Duration _timeout;
  final Map<String, LyricsDocumentEntity?> _cache =
      <String, LyricsDocumentEntity?>{};

  Future<LyricsDocumentEntity?> fetchForTrack(TrackEntity track) async {
    if (_cache.containsKey(track.id)) return _cache[track.id];

    final params = <String, String>{
      'track_name': track.title,
      if (track.artistLine.isNotEmpty) 'artist_name': track.artistLine,
      if (track.albumName != null && track.albumName!.isNotEmpty)
        'album_name': track.albumName!,
      if (track.durationSeconds != null && track.durationSeconds! > 0)
        'duration': '${track.durationSeconds}',
    };
    final uri = Uri.parse('${_baseUri.toString()}/get').replace(
      queryParameters: params,
    );

    final client = _httpClientFactory()..connectionTimeout = _timeout;
    try {
      final req = await client.getUrl(uri).timeout(_timeout);
      req.headers.set(HttpHeaders.userAgentHeader, 'VynMobile/1.1.0');
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(_timeout);
      if (res.statusCode != 200) {
        _cache[track.id] = null;
        return null;
      }
      final body = await res.transform(utf8.decoder).join().timeout(_timeout);
      final json = jsonDecode(body);
      if (json is! Map<String, dynamic>) return null;

      final synced = json['syncedLyrics'];
      final plain = json['plainLyrics'];
      final raw = (synced is String && synced.trim().isNotEmpty)
          ? synced
          : (plain is String && plain.trim().isNotEmpty ? plain : null);
      if (raw == null) {
        _cache[track.id] = null;
        return null;
      }
      final doc = LrcParser.parse(raw, trackId: track.id);
      _cache[track.id] = doc.isUsable ? doc : null;
      return _cache[track.id];
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
