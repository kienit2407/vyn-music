import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../features/player/domain/entities/playback_state.dart';

/// Resolved media stream from YouTube Music InnerTube `/player`.
class ResolvedStreamEntity {
  const ResolvedStreamEntity({
    required this.videoId,
    required this.audioUrl,
    required this.mimeType,
    required this.bitrateBps,
    required this.isOpus,
    this.videoUrl,
    this.durationMs,
    this.artworkUrl,
    this.headers = const <String, String>{},
  });

  final String videoId;
  final String audioUrl;
  final String? videoUrl;
  final String mimeType;
  final int bitrateBps;
  final bool isOpus;
  final int? durationMs;
  final String? artworkUrl;
  final Map<String, String> headers;
}

/// Parsed track metadata returned by live InnerTube responses (with artwork URL).
class LiveYtmTrackItem {
  const LiveYtmTrackItem({
    required this.track,
    this.artworkUrl,
    this.subtitle,
  });

  final TrackEntity track;
  final String? artworkUrl;
  final String? subtitle;
}

/// Parsed shelf returned by live `FEmusic_home` / `FEmusic_explore` / `browse`.
class LiveYtmShelf {
  const LiveYtmShelf({
    required this.id,
    required this.title,
    required this.items,
  });

  final String id;
  final String title;
  final List<LiveYtmTrackItem> items;
}

/// Live YouTube Music InnerTube HTTP client (`WEB_REMIX` + `ANDROID_MUSIC` +
/// `IOS_MUSIC`) built on `dart:io HttpClient` with zero third-party deps.
///
/// Supports:
/// - Anonymous browsing (`SOCS=CAISAiAD`) and authenticated cookie sessions.
/// - Upstream `#1635`: keeps Opus audio stream selection even when YouTube
///   refuses or omits `visitorData`.
/// - Upstream `#1585`: rejects absurd server durations (`<= 0` or `> 86,400s`).
class LiveYtmClient {
  LiveYtmClient({
    Uri? baseUri,
    Future<String?> Function()? cookieProvider,
    HttpClient Function()? httpClientFactory,
    Duration timeout = const Duration(seconds: 12),
  }) : _baseUri = baseUri ?? Uri.parse('https://music.youtube.com/youtubei/v1'),
       _cookieProvider = cookieProvider,
       _httpClientFactory = httpClientFactory ?? HttpClient.new,
       _timeout = timeout;

  static const String _webOrigin = 'https://music.youtube.com';
  static const String _webVersion = '1.20261006.10.00';
  static const String _androidMusicVersion = '7.29.52';
  static const String _iosMusicVersion = '7.29.2';
  static const String _consentCookie = 'SOCS=CAISAiAD';
  static const String _webUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36';
  static const String _androidUa =
      'com.google.android.apps.youtube.music/7.29.52 (Linux; U; Android 14) gzip';
  static const int _maxValidDurationSecs = 86400;

  final Uri _baseUri;
  final Future<String?> Function()? _cookieProvider;
  final HttpClient Function() _httpClientFactory;
  final Duration _timeout;

  String? _cachedVisitorData;

  /// Low-level InnerTube POST call. Never logs or embeds cookie values in errors.
  Future<Map<String, dynamic>> postJson(
    String endpoint,
    Map<String, dynamic> body, {
    String clientName = 'WEB_REMIX',
    String clientVersion = _webVersion,
    String hl = 'en',
    String gl = 'US',
    bool sendCookie = true,
  }) async {
    final uri = Uri.parse('${_baseUri.toString()}/$endpoint?prettyPrint=false');
    final payload = <String, dynamic>{
      'context': <String, dynamic>{
        'client': <String, dynamic>{
          'clientName': clientName,
          'clientVersion': clientVersion,
          'hl': hl,
          'gl': gl,
          if (_cachedVisitorData != null && _cachedVisitorData!.isNotEmpty)
            'visitorData': _cachedVisitorData,
        },
      },
      ...body,
    };

    final client = _httpClientFactory()..connectionTimeout = _timeout;
    try {
      final request = await client.postUrl(uri).timeout(_timeout);
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.headers.set(
        HttpHeaders.userAgentHeader,
        clientName == 'ANDROID_MUSIC' ? _androidUa : _webUa,
      );
      request.headers.set('Origin', _webOrigin);
      request.headers.set('Referer', '$_webOrigin/');
      request.headers.set('X-Origin', _webOrigin);
      if (_cachedVisitorData != null && _cachedVisitorData!.isNotEmpty) {
        request.headers.set('X-Goog-Visitor-Id', _cachedVisitorData!);
      }

      String? cookie;
      if (sendCookie && _cookieProvider != null) {
        try {
          cookie = await _cookieProvider();
        } catch (_) {
          cookie = null;
        }
      }
      if (cookie != null && cookie.trim().isNotEmpty) {
        request.headers.set(HttpHeaders.cookieHeader, cookie.trim());
      } else {
        request.headers.set(HttpHeaders.cookieHeader, _consentCookie);
      }

      request.add(utf8.encode(jsonEncode(payload)));
      final response = await request.close().timeout(_timeout);
      final raw = await response.transform(utf8.decoder).join().timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'InnerTube $endpoint returned HTTP ${response.statusCode}',
        );
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Unexpected InnerTube JSON shape');
      }
      final responseContext = decoded['responseContext'];
      if (responseContext is Map<String, dynamic>) {
        final vd = responseContext['visitorData'];
        if (vd is String && vd.isNotEmpty) {
          _cachedVisitorData = vd;
        }
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  /// Resolves a live playable audio (and optional video) stream URL via `/player`.
  ///
  /// Upstream `#1635`: tries `ANDROID_MUSIC` first (which returns direct Opus
  /// `itag 251/250/249` even when YouTube refuses a visitor ID), then falls
  /// back to `IOS_MUSIC` / `WEB_REMIX` while still preferring Opus over lower
  /// bitrate formats.
  Future<ResolvedStreamEntity?> resolveStream(
    String videoId, {
    bool preferVideo = false,
    bool preferHighQuality = true,
  }) async {
    if (videoId.trim().isEmpty) return null;
    final clients = <(String, String)>[
      ('ANDROID_MUSIC', _androidMusicVersion),
      ('IOS_MUSIC', _iosMusicVersion),
      ('WEB_REMIX', _webVersion),
    ];

    for (final (name, version) in clients) {
      try {
        final json = await postJson(
          'player',
          <String, dynamic>{
            'videoId': videoId,
            'contentCheckOk': true,
            'racyCheckOk': true,
          },
          clientName: name,
          clientVersion: version,
          sendCookie: name == 'WEB_REMIX',
        );
        final resolved = parsePlayerStream(
          videoId,
          json,
          preferVideo: preferVideo,
          preferHighQuality: preferHighQuality,
        );
        if (resolved != null) return resolved;
      } catch (_) {
        // Try next client profile cleanly.
      }
    }
    return null;
  }

  /// Parses an InnerTube `/player` JSON payload into a [ResolvedStreamEntity].
  static ResolvedStreamEntity? parsePlayerStream(
    String videoId,
    Map<String, dynamic> json, {
    bool preferVideo = false,
    bool preferHighQuality = true,
  }) {
    final streamingData = json['streamingData'];
    if (streamingData is! Map<String, dynamic>) return null;

    final formats = <Map<String, dynamic>>[
      if (streamingData['adaptiveFormats'] is List)
        for (final f in streamingData['adaptiveFormats'] as List)
          if (f is Map<String, dynamic>) f,
      if (streamingData['formats'] is List)
        for (final f in streamingData['formats'] as List)
          if (f is Map<String, dynamic>) f,
    ];

    final audioCandidates = <Map<String, dynamic>>[];
    final videoCandidates = <Map<String, dynamic>>[];

    for (final f in formats) {
      final url = f['url'];
      final mime = f['mimeType'];
      if (url is! String || url.isEmpty || mime is! String) continue;
      if (mime.startsWith('audio/')) {
        audioCandidates.add(f);
      } else if (mime.startsWith('video/')) {
        videoCandidates.add(f);
      }
    }

    if (audioCandidates.isEmpty && videoCandidates.isEmpty) return null;

    int scoreAudio(Map<String, dynamic> f) {
      final mime = (f['mimeType'] as String? ?? '').toLowerCase();
      final bitrate = (f['bitrate'] as num?)?.toInt() ?? 0;
      final isOpus = mime.contains('opus') || mime.contains('webm');
      // Upstream #1635: always prefer Opus when available.
      final codecBonus = isOpus ? 10000000 : 0;
      return preferHighQuality ? (codecBonus + bitrate) : (codecBonus - bitrate);
    }

    audioCandidates.sort((a, b) => scoreAudio(b).compareTo(scoreAudio(a)));
    videoCandidates.sort(
      (a, b) => ((b['bitrate'] as num?)?.toInt() ?? 0).compareTo(
        (a['bitrate'] as num?)?.toInt() ?? 0,
      ),
    );

    final pickedAudio = audioCandidates.isNotEmpty
        ? audioCandidates.first
        : videoCandidates.first;
    final pickedVideo = preferVideo && videoCandidates.isNotEmpty
        ? videoCandidates.first
        : (videoCandidates.isNotEmpty ? videoCandidates.first : null);

    final videoDetails = json['videoDetails'];
    int? durationMs;
    String? artworkUrl;
    if (videoDetails is Map<String, dynamic>) {
      final rawLen = int.tryParse('${videoDetails['lengthSeconds'] ?? ''}');
      if (rawLen != null && rawLen > 0 && rawLen <= _maxValidDurationSecs) {
        durationMs = rawLen * 1000;
      }
      artworkUrl = extractBestThumbnail(videoDetails['thumbnail']);
    }
    durationMs ??= int.tryParse('${pickedAudio['approxDurationMs'] ?? ''}');

    final mime = pickedAudio['mimeType'] as String? ?? 'audio/webm; codecs="opus"';
    return ResolvedStreamEntity(
      videoId: videoId,
      audioUrl: pickedAudio['url'] as String,
      videoUrl: pickedVideo?['url'] as String?,
      mimeType: mime,
      bitrateBps: (pickedAudio['bitrate'] as num?)?.toInt() ?? 128000,
      isOpus: mime.toLowerCase().contains('opus'),
      durationMs: durationMs,
      artworkUrl: artworkUrl,
    );
  }

  /// Fetches live Home shelves (`FEmusic_home`).
  Future<List<LiveYtmShelf>> browseHome({String? params}) async {
    final json = await postJson('browse', <String, dynamic>{
      'browseId': 'FEmusic_home',
      if (params != null && params.isNotEmpty) 'params': params,
    });
    return parseShelvesFromBrowse(json);
  }

  /// Fetches live Explore shelves (`FEmusic_explore`).
  Future<List<LiveYtmShelf>> browseExplore({String gl = 'US'}) async {
    final json = await postJson(
      'browse',
      const <String, dynamic>{'browseId': 'FEmusic_explore'},
      gl: gl,
    );
    return parseShelvesFromBrowse(json);
  }

  /// Fetches live search autocomplete suggestions.
  Future<List<String>> fetchSearchSuggestions(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const <String>[];
    final json = await postJson('music/get_search_suggestions', <String, dynamic>{
      'input': q,
    });
    final out = <String>[];
    _walkJson(json, (map) {
      final renderer = map['searchSuggestionRenderer'];
      if (renderer is Map<String, dynamic>) {
        final text = _extractRunsText(renderer['suggestion']);
        if (text.isNotEmpty && !out.contains(text)) {
          out.add(text);
        }
      }
    });
    return out;
  }

  /// Fetches live search tracks for [query].
  Future<List<LiveYtmTrackItem>> searchTracks(
    String query, {
    String? params,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const <LiveYtmTrackItem>[];
    final json = await postJson('search', <String, dynamic>{
      'query': q,
      if (params != null && params.isNotEmpty) 'params': params,
    });
    return extractTracksFromJson(json);
  }

  /// Fetches live Album, Artist, or Playlist page via `browse`.
  Future<Map<String, dynamic>> browseId(String browseId) {
    return postJson('browse', <String, dynamic>{'browseId': browseId});
  }

  /// Fetches related tracks / watch next queue for [videoId] via `/next`.
  Future<List<LiveYtmTrackItem>> fetchRelatedTracks(String videoId) async {
    final json = await postJson('next', <String, dynamic>{
      'videoId': videoId,
      'isAudioOnly': true,
    });
    return extractTracksFromJson(json);
  }

  /// Extracts shelves and their playable track items from any InnerTube browse JSON.
  static List<LiveYtmShelf> parseShelvesFromBrowse(Map<String, dynamic> json) {
    final shelves = <LiveYtmShelf>[];
    var shelfIdx = 0;

    _walkJson(json, (map) {
      final carousel = map['musicCarouselShelfRenderer'];
      final shelf = map['musicShelfRenderer'];
      final container = carousel is Map<String, dynamic>
          ? carousel
          : (shelf is Map<String, dynamic> ? shelf : null);
      if (container == null) return;

      final header = container['header'];
      var title = '';
      if (header is Map<String, dynamic>) {
        final basic = header['musicCarouselShelfBasicHeaderRenderer'];
        if (basic is Map<String, dynamic>) {
          title = _extractRunsText(basic['title']);
        }
      }
      if (title.isEmpty) {
        title = _extractRunsText(container['title']);
      }
      if (title.isEmpty) title = 'Recommended';

      final items = extractTracksFromJson(container);
      if (items.isNotEmpty) {
        shelves.add(
          LiveYtmShelf(
            id: 'ytm_shelf_${shelfIdx++}',
            title: title,
            items: items,
          ),
        );
      }
    });
    return shelves;
  }

  /// Recursively extracts deduplicated [LiveYtmTrackItem] entries from InnerTube JSON.
  static List<LiveYtmTrackItem> extractTracksFromJson(Object? root) {
    final items = <LiveYtmTrackItem>[];
    final seenIds = <String>{};

    _walkJson(root, (map) {
      final responsive = map['musicResponsiveListItemRenderer'];
      if (responsive is Map<String, dynamic>) {
        final item = _parseResponsiveItem(responsive);
        if (item != null && seenIds.add(item.track.id)) {
          items.add(item);
        }
        return;
      }
      final twoRow = map['musicTwoRowItemRenderer'];
      if (twoRow is Map<String, dynamic>) {
        final item = _parseTwoRowItem(twoRow);
        if (item != null && seenIds.add(item.track.id)) {
          items.add(item);
        }
      }
    });
    return items;
  }

  static LiveYtmTrackItem? _parseResponsiveItem(Map<String, dynamic> map) {
    final videoId = _findVideoId(map);
    if (videoId == null || videoId.isEmpty) return null;

    final columns = map['flexColumns'];
    var title = '';
    var artistName = 'YouTube Music';
    int? durationSecs;

    if (columns is List) {
      if (columns.isNotEmpty && columns[0] is Map<String, dynamic>) {
        final col0 =
            (columns[0] as Map<String, dynamic>)['musicResponsiveListItemFlexColumnRenderer'];
        if (col0 is Map<String, dynamic>) {
          title = _extractRunsText(col0['text']);
        }
      }
      if (columns.length > 1 && columns[1] is Map<String, dynamic>) {
        final col1 =
            (columns[1] as Map<String, dynamic>)['musicResponsiveListItemFlexColumnRenderer'];
        if (col1 is Map<String, dynamic>) {
          final text = _extractRunsText(col1['text']);
          final parts = text.split('•').map((s) => s.trim()).toList();
          if (parts.isNotEmpty && parts.first.isNotEmpty) {
            artistName = parts.first;
          }
          for (final part in parts) {
            final parsed = _parseDurationText(part);
            if (parsed != null) durationSecs = parsed;
          }
        }
      }
    }

    if (title.isEmpty) return null;
    final art = extractBestThumbnail(map['thumbnail']);
    return LiveYtmTrackItem(
      track: TrackEntity(
        id: videoId,
        title: title,
        artists: <ArtistLinkEntity>[ArtistLinkEntity(name: artistName)],
        durationSeconds: durationSecs,
        artworkUrl: art,
      ),
      artworkUrl: art,
      subtitle: artistName,
    );
  }

  static LiveYtmTrackItem? _parseTwoRowItem(Map<String, dynamic> map) {
    final videoId = _findVideoId(map);
    if (videoId == null || videoId.isEmpty) return null;
    final title = _extractRunsText(map['title']);
    if (title.isEmpty) return null;
    final subtitle = _extractRunsText(map['subtitle']);
    final artistName = subtitle.split('•').first.trim();
    final art = extractBestThumbnail(map['thumbnailRenderer']);
    return LiveYtmTrackItem(
      track: TrackEntity(
        id: videoId,
        title: title,
        artists: <ArtistLinkEntity>[
          ArtistLinkEntity(
            name: artistName.isEmpty ? 'YouTube Music' : artistName,
          ),
        ],
        artworkUrl: art,
      ),
      artworkUrl: art,
      subtitle: subtitle.isEmpty ? null : subtitle,
    );
  }

  static String? _findVideoId(Map<String, dynamic> map) {
    String? found;
    _walkJson(map, (node) {
      if (found != null) return;
      final watch = node['watchEndpoint'];
      if (watch is Map<String, dynamic> && watch['videoId'] is String) {
        found = watch['videoId'] as String;
        return;
      }
      final pvd = node['playlistItemData'];
      if (pvd is Map<String, dynamic> && pvd['videoId'] is String) {
        found = pvd['videoId'] as String;
      }
    });
    return found;
  }

  static String? extractBestThumbnail(Object? node) {
    String? bestUrl;
    var bestWidth = -1;
    _walkJson(node, (map) {
      final thumbs = map['thumbnails'];
      if (thumbs is List) {
        for (final t in thumbs) {
          if (t is Map<String, dynamic> && t['url'] is String) {
            final url = t['url'] as String;
            final w = (t['width'] as num?)?.toInt() ?? 0;
            if (url.startsWith('http') && w >= bestWidth) {
              bestWidth = w;
              bestUrl = url;
            }
          }
        }
      }
    });
    return bestUrl;
  }

  static String _extractRunsText(Object? node) {
    if (node is! Map<String, dynamic>) return '';
    if (node['simpleText'] is String) return node['simpleText'] as String;
    final runs = node['runs'];
    if (runs is List) {
      final buf = StringBuffer();
      for (final r in runs) {
        if (r is Map<String, dynamic> && r['text'] is String) {
          buf.write(r['text']);
        }
      }
      return buf.toString().trim();
    }
    return '';
  }

  static int? _parseDurationText(String text) {
    final parts = text.split(':');
    if (parts.length < 2 || parts.length > 3) return null;
    final nums = parts.map(int.tryParse).toList();
    if (nums.any((n) => n == null || n < 0)) return null;
    final secs = parts.length == 2
        ? nums[0]! * 60 + nums[1]!
        : nums[0]! * 3600 + nums[1]! * 60 + nums[2]!;
    if (secs <= 0 || secs > _maxValidDurationSecs) return null;
    return secs;
  }

  static void _walkJson(Object? node, void Function(Map<String, dynamic>) visit) {
    if (node is Map<String, dynamic>) {
      visit(node);
      for (final v in node.values) {
        _walkJson(v, visit);
      }
    } else if (node is List) {
      for (final item in node) {
        _walkJson(item, visit);
      }
    }
  }
}
