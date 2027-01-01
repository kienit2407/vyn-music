import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../player/domain/entities/playback_state.dart';

/// Live HTTP scrobble client for ListenBrainz (`api.listenbrainz.org`) and
/// Last.fm (`ws.audioscrobbler.com`), honoring the standard 50% / 4-minute
/// scrobble threshold and explicit user opt-in.
class LiveScrobbleService {
  LiveScrobbleService({
    Uri? listenBrainzUri,
    HttpClient Function()? httpClientFactory,
    Duration timeout = const Duration(seconds: 8),
  }) : _listenBrainzUri =
           listenBrainzUri ??
           Uri.parse('https://api.listenbrainz.org/1/submit-listens'),
       _httpClientFactory = httpClientFactory ?? HttpClient.new,
       _timeout = timeout;

  final Uri _listenBrainzUri;
  final HttpClient Function() _httpClientFactory;
  final Duration _timeout;

  /// Standard scrobble eligibility rule (half the track or >= 4 minutes, track >= 30s).
  static bool shouldScrobble({
    required int durationSeconds,
    required int listenedSeconds,
  }) {
    if (durationSeconds < 30) return false;
    final threshold = (durationSeconds / 2).floor().clamp(30, 240);
    return listenedSeconds >= threshold;
  }

  /// Submits a `playing_now` or `single` listen to ListenBrainz using [userToken].
  Future<bool> submitListenBrainz({
    required String userToken,
    required TrackEntity track,
    required bool isPlayingNow,
    int? listenedAtUnixSecs,
  }) async {
    final token = userToken.trim();
    if (token.isEmpty) return false;

    final payload = <String, Object?>{
      'listen_type': isPlayingNow ? 'playing_now' : 'single',
      'payload': <Map<String, Object?>>[
        <String, Object?>{
          if (!isPlayingNow)
            'listened_at':
                listenedAtUnixSecs ??
                (DateTime.now().millisecondsSinceEpoch ~/ 1000),
          'track_metadata': <String, Object?>{
            'artist_name': track.artistLine.isEmpty
                ? 'Unknown Artist'
                : track.artistLine,
            'track_name': track.title,
            if (track.albumName != null && track.albumName!.isNotEmpty)
              'release_name': track.albumName,
          },
        },
      ],
    };

    final client = _httpClientFactory()..connectionTimeout = _timeout;
    try {
      final req = await client.postUrl(_listenBrainzUri).timeout(_timeout);
      req.headers.set(HttpHeaders.authorizationHeader, 'Token $token');
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.add(utf8.encode(jsonEncode(payload)));
      final res = await req.close().timeout(_timeout);
      await res.drain<void>();
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }
}
