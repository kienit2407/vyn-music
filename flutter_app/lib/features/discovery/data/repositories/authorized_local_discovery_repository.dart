import '../../../home/data/repositories/authorized_local_home_repository.dart';
import '../../../player/domain/entities/playback_state.dart';
import '../../domain/entities/discovery_entities.dart';
import '../../domain/repositories/discovery_repository.dart';

/// Authorized local/original studio discovery catalog for Phase 8
/// (`MIGRATION_PLAN.md` §9, §10.2, §12).
///
/// Zero third-party copyrighted media, zero external scraping/proxies; builds
/// cleanly on Vyn's original local tracks so Explore, Search, Album, Artist,
/// and Playlist Detail screens operate end-to-end with the single Rust owner.
class AuthorizedLocalDiscoveryRepository implements DiscoveryRepository {
  const AuthorizedLocalDiscoveryRepository();

  static const List<DiscoveryCountryEntity> countries = [
    DiscoveryCountryEntity(code: 'GLOBAL', label: 'Global'),
    DiscoveryCountryEntity(code: 'VN', label: 'Vietnam'),
    DiscoveryCountryEntity(code: 'JP', label: 'Japan'),
    DiscoveryCountryEntity(code: 'US', label: 'United States'),
  ];

  static const List<DiscoveryMoodEntity> moods = [
    DiscoveryMoodEntity(
      id: 'focus',
      title: 'Deep Focus',
      subtitle: 'Warm studio loops & minimal keys',
      accentArgb: 0xFFFF3048,
    ),
    DiscoveryMoodEntity(
      id: 'chill',
      title: 'Chill & Unwind',
      subtitle: 'Slow analog textures and calm air',
      accentArgb: 0xFF38BDF8,
    ),
    DiscoveryMoodEntity(
      id: 'late-night',
      title: 'Late Night',
      subtitle: 'After-hours acoustics and neon pulse',
      accentArgb: 0xFFA78BFA,
    ),
    DiscoveryMoodEntity(
      id: 'acoustic',
      title: 'Acoustic Rooms',
      subtitle: 'Close-mic strings and live wood resonance',
      accentArgb: 0xFF34D399,
    ),
  ];

  static final List<AlbumDetailEntity> albums = [
    AlbumDetailEntity(
      summary: const AlbumSummaryEntity(
        id: 'alb_obsidian',
        title: 'Obsidian Sessions',
        artistId: 'art_vyn_ensemble',
        artistName: 'Vyn Studio Ensemble',
        year: 2026,
        accentArgb: 0xFFFF3048,
        subtitle: 'Studio EP · Lossless Local Master',
      ),
      description:
          'Recorded live in a dry studio room with warm analog preamps and '
          'single-clock karaoke reference timing.',
      tracks: [
        AuthorizedLocalHomeRepository.catalogById['vyn_local_01']!.track,
        AuthorizedLocalHomeRepository.catalogById['vyn_local_03']!.track,
      ],
    ),
    AlbumDetailEntity(
      summary: const AlbumSummaryEntity(
        id: 'alb_pho_nho',
        title: 'Phố Nhỏ Sau Cơn Mưa',
        artistId: 'art_lan_anh',
        artistName: 'Lan Anh Acoustic',
        year: 2026,
        accentArgb: 0xFF38BDF8,
        subtitle: 'Acoustic Album · Hanoi Room Session',
      ),
      description:
          'Tuyển tập bản thu mộc guitar gỗ và bộ dây nhỏ giữa đêm mưa phố cổ Hà Nội.',
      tracks: [
        AuthorizedLocalHomeRepository.catalogById['vyn_local_02']!.track,
        AuthorizedLocalHomeRepository.catalogById['vyn_local_04']!.track,
      ],
    ),
    AlbumDetailEntity(
      summary: const AlbumSummaryEntity(
        id: 'alb_after_hours',
        title: 'After Hours Transit',
        artistId: 'art_nocturne',
        artistName: 'Nocturne Pulse',
        year: 2025,
        accentArgb: 0xFFA78BFA,
        subtitle: 'Midnight Synth Sketchbook',
      ),
      description:
          'Late-night modular sketches built for quiet rides and low-glare dark themes.',
      tracks: [
        AuthorizedLocalHomeRepository.catalogById['vyn_local_05']!.track,
        AuthorizedLocalHomeRepository.catalogById['vyn_local_03']!.track,
      ],
    ),
  ];

  static final List<ArtistDetailEntity> artists = [
    ArtistDetailEntity(
      summary: const ArtistSummaryEntity(
        id: 'art_vyn_ensemble',
        name: 'Vyn Studio Ensemble',
        subtitle: 'Local studio collective · 3 local masters',
        accentArgb: 0xFFFF3048,
      ),
      bio:
          'Original acoustic and analog test ensemble crafted for Vyn 1.1.0 '
          'playback, karaoke timing, and responsive audio engineering.',
      topTracks: [
        AuthorizedLocalHomeRepository.catalogById['vyn_local_01']!.track,
        AuthorizedLocalHomeRepository.catalogById['vyn_local_03']!.track,
        AuthorizedLocalHomeRepository.catalogById['vyn_local_05']!.track,
      ],
      libraryTracks: [
        AuthorizedLocalHomeRepository.catalogById['vyn_local_01']!.track,
      ],
      albums: [albums[0].summary],
      relatedArtists: const [
        ArtistSummaryEntity(
          id: 'art_lan_anh',
          name: 'Lan Anh Acoustic',
          subtitle: 'Hanoi chamber acoustic',
          accentArgb: 0xFF38BDF8,
        ),
        ArtistSummaryEntity(
          id: 'art_nocturne',
          name: 'Nocturne Pulse',
          subtitle: 'Midnight modular synth',
          accentArgb: 0xFFA78BFA,
        ),
      ],
    ),
    ArtistDetailEntity(
      summary: const ArtistSummaryEntity(
        id: 'art_lan_anh',
        name: 'Lan Anh Acoustic',
        subtitle: 'Acoustic room artist · Hanoi',
        accentArgb: 0xFF38BDF8,
      ),
      bio:
          'Nghệ sĩ thu âm mộc với phong cách tối giản, chú trọng không gian phòng '
          'và ca từ tiếng Việt giàu hình ảnh.',
      topTracks: [
        AuthorizedLocalHomeRepository.catalogById['vyn_local_02']!.track,
        AuthorizedLocalHomeRepository.catalogById['vyn_local_04']!.track,
      ],
      libraryTracks: [
        AuthorizedLocalHomeRepository.catalogById['vyn_local_02']!.track,
      ],
      albums: [albums[1].summary],
      relatedArtists: const [
        ArtistSummaryEntity(
          id: 'art_vyn_ensemble',
          name: 'Vyn Studio Ensemble',
          subtitle: 'Local studio collective',
          accentArgb: 0xFFFF3048,
        ),
      ],
    ),
    ArtistDetailEntity(
      summary: const ArtistSummaryEntity(
        id: 'art_nocturne',
        name: 'Nocturne Pulse',
        subtitle: 'Electronic & tape ambient',
        accentArgb: 0xFFA78BFA,
      ),
      bio: 'Analog synthesizers and tape loops engineered for late-night focus.',
      topTracks: [
        AuthorizedLocalHomeRepository.catalogById['vyn_local_05']!.track,
        AuthorizedLocalHomeRepository.catalogById['vyn_local_03']!.track,
      ],
      libraryTracks: const [],
      albums: [albums[2].summary],
      relatedArtists: const [
        ArtistSummaryEntity(
          id: 'art_vyn_ensemble',
          name: 'Vyn Studio Ensemble',
          subtitle: 'Local studio collective',
          accentArgb: 0xFFFF3048,
        ),
      ],
    ),
  ];

  static final List<PlaylistDetailEntity> playlists = [
    PlaylistDetailEntity(
      summary: const PlaylistSummaryEntity(
        id: 'pl_studio_focus',
        title: 'Studio Night Mix',
        curator: 'Your Local Library',
        accentArgb: 0xFFFF3048,
        trackCount: 4,
        isEditable: true,
      ),
      description:
          'Editable local playlist supporting search, sort, multi-select, '
          'occurrence-safe reorder, and Undo.',
      entries: [
        PlaylistTrackEntryEntity(
          occurrenceId: 'pl_studio_focus#0',
          track: AuthorizedLocalHomeRepository.catalogById['vyn_local_01']!.track,
          accentArgb: 0xFFFF3048,
        ),
        PlaylistTrackEntryEntity(
          occurrenceId: 'pl_studio_focus#1',
          track: AuthorizedLocalHomeRepository.catalogById['vyn_local_02']!.track,
          accentArgb: 0xFF38BDF8,
        ),
        PlaylistTrackEntryEntity(
          occurrenceId: 'pl_studio_focus#2',
          track: AuthorizedLocalHomeRepository.catalogById['vyn_local_03']!.track,
          accentArgb: 0xFFF59E0B,
        ),
        PlaylistTrackEntryEntity(
          occurrenceId: 'pl_studio_focus#3',
          track: AuthorizedLocalHomeRepository.catalogById['vyn_local_05']!.track,
          accentArgb: 0xFFA78BFA,
        ),
      ],
    ),
    PlaylistDetailEntity(
      summary: const PlaylistSummaryEntity(
        id: 'pl_editorial_charts',
        title: 'Vyn Editorial Essentials',
        curator: 'Vyn Curated (Read-Only)',
        accentArgb: 0xFF34D399,
        trackCount: 3,
        isEditable: false,
      ),
      description:
          'Read-only curated showcase — attempting unauthorized edits is '
          'refused cleanly without mutating state.',
      entries: [
        PlaylistTrackEntryEntity(
          occurrenceId: 'pl_editorial_charts#0',
          track: AuthorizedLocalHomeRepository.catalogById['vyn_local_04']!.track,
          accentArgb: 0xFF34D399,
        ),
        PlaylistTrackEntryEntity(
          occurrenceId: 'pl_editorial_charts#1',
          track: AuthorizedLocalHomeRepository.catalogById['vyn_local_01']!.track,
          accentArgb: 0xFFFF3048,
        ),
        PlaylistTrackEntryEntity(
          occurrenceId: 'pl_editorial_charts#2',
          track: AuthorizedLocalHomeRepository.catalogById['vyn_local_02']!.track,
          accentArgb: 0xFF38BDF8,
        ),
      ],
    ),
  ];

  static final RegExp _markdownLinkRegex = RegExp(
    r'\[([^\]]+)\]\((vyn://[a-zA-Z0-9_\-/]+)\)',
  );
  static final RegExp _rawVynLinkRegex = RegExp(
    r'(vyn://(track|album|artist|playlist)/([a-zA-Z0-9_\-]+))',
  );

  /// Detects a Markdown `[Label](vyn://...)` or bare `vyn://...` link inside a query.
  static DetectedSearchLinkEntity? detectLink(String rawQuery) {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) return null;

    String? labelOverride;
    var urlCandidate = trimmed;
    final mdMatch = _markdownLinkRegex.firstMatch(trimmed);
    if (mdMatch != null) {
      labelOverride = mdMatch.group(1)?.trim();
      urlCandidate = mdMatch.group(2) ?? trimmed;
    }

    final uriMatch = _rawVynLinkRegex.firstMatch(urlCandidate);
    if (uriMatch == null) return null;

    final rawUrl = uriMatch.group(1)!;
    final host = uriMatch.group(2)!;
    final targetId = uriMatch.group(3)!;
    final kind = switch (host) {
      'track' => DetectedLinkKind.track,
      'album' => DetectedLinkKind.album,
      'artist' => DetectedLinkKind.artist,
      'playlist' => DetectedLinkKind.playlist,
      _ => null,
    };
    if (kind == null) return null;

    final resolvedLabel =
        (labelOverride != null && labelOverride.isNotEmpty)
        ? labelOverride
        : _resolveLinkLabel(kind, targetId);
    return DetectedSearchLinkEntity(
      kind: kind,
      targetId: targetId,
      label: resolvedLabel,
      rawUrl: rawUrl,
    );
  }

  static String _resolveLinkLabel(DetectedLinkKind kind, String id) {
    return switch (kind) {
      DetectedLinkKind.track =>
        AuthorizedLocalHomeRepository.catalogById[id]?.track.title ??
            'Open track $id',
      DetectedLinkKind.album =>
        albums
            .where((a) => a.summary.id == id)
            .map((a) => a.summary.title)
            .firstOrNull ??
            'Open album $id',
      DetectedLinkKind.artist =>
        artists
            .where((a) => a.summary.id == id)
            .map((a) => a.summary.name)
            .firstOrNull ??
            'Open artist $id',
      DetectedLinkKind.playlist =>
        playlists
            .where((p) => p.summary.id == id)
            .map((p) => p.summary.title)
            .firstOrNull ??
            'Open playlist $id',
    };
  }

  static String? _albumIdForTrack(String trackId) {
    for (final album in albums) {
      if (album.tracks.any((t) => t.id == trackId)) return album.summary.id;
    }
    return null;
  }

  static String? _artistIdForTrack(String trackId) {
    for (final artist in artists) {
      if (artist.topTracks.any((t) => t.id == trackId)) {
        return artist.summary.id;
      }
    }
    return null;
  }

  @override
  Future<ExploreFeedEntity> fetchExplore({
    String countryCode = 'GLOBAL',
    String? moodId,
    bool forceRefresh = false,
  }) async {
    final orderedIds = switch (countryCode) {
      'VN' => const [
        'vyn_local_02',
        'vyn_local_04',
        'vyn_local_01',
        'vyn_local_05',
        'vyn_local_03',
      ],
      'JP' => const [
        'vyn_local_04',
        'vyn_local_05',
        'vyn_local_01',
        'vyn_local_03',
        'vyn_local_02',
      ],
      'US' => const [
        'vyn_local_03',
        'vyn_local_01',
        'vyn_local_05',
        'vyn_local_04',
        'vyn_local_02',
      ],
      _ => const [
        'vyn_local_01',
        'vyn_local_02',
        'vyn_local_03',
        'vyn_local_04',
        'vyn_local_05',
      ],
    };

    const deltas = [2, 0, 1, -1, 3];
    final charts = <ChartEntryEntity>[];
    for (var i = 0; i < orderedIds.length; i++) {
      final item = AuthorizedLocalHomeRepository.catalogById[orderedIds[i]];
      if (item == null) continue;
      if (moodId != null && !item.moodIds.contains(moodId)) continue;
      charts.add(
        ChartEntryEntity(
          rank: charts.length + 1,
          rankDelta: deltas[i % deltas.length],
          track: item.track,
          accentArgb: item.accentArgb,
          albumId: _albumIdForTrack(item.track.id),
          artistId: _artistIdForTrack(item.track.id),
        ),
      );
    }

    final filteredAlbums = moodId == null
        ? albums.map((a) => a.summary).toList(growable: false)
        : albums
              .where(
                (a) => a.tracks.any((t) {
                  final cat = AuthorizedLocalHomeRepository.catalogById[t.id];
                  return cat != null && cat.moodIds.contains(moodId);
                }),
              )
              .map((a) => a.summary)
              .toList(growable: false);

    return ExploreFeedEntity(
      countries: countries,
      activeCountryCode: countryCode,
      activeMoodId: moodId,
      charts: List<ChartEntryEntity>.unmodifiable(charts),
      moods: moods,
      newReleases: List<AlbumSummaryEntity>.unmodifiable(filteredAlbums),
      featuredPlaylists: List<PlaylistSummaryEntity>.unmodifiable(
        playlists.map((p) => p.summary),
      ),
    );
  }

  @override
  Future<List<String>> fetchSuggestions(String query) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final pool = <String>[
      for (final item in AuthorizedLocalHomeRepository.catalogItems)
        item.track.title,
      for (final album in albums) album.summary.title,
      for (final artist in artists) artist.summary.name,
      for (final playlist in playlists) playlist.summary.title,
    ];
    final seen = <String>{};
    final out = <String>[];
    for (final candidate in pool) {
      if (candidate.toLowerCase().contains(q) && seen.add(candidate)) {
        out.add(candidate);
        if (out.length >= 6) break;
      }
    }
    return List<String>.unmodifiable(out);
  }

  @override
  Future<SearchResultEntity> search({
    required String query,
    SearchScope scope = SearchScope.all,
  }) async {
    final trimmed = query.trim();
    final detectedLink = detectLink(trimmed);
    if (trimmed.isEmpty) {
      return SearchResultEntity(query: '', scope: scope);
    }

    final q = trimmed.toLowerCase();
    final matchedSongs = <TrackEntity>[
      for (final item in AuthorizedLocalHomeRepository.catalogItems)
        if (_matchesTrack(item.track, q)) item.track,
    ];
    final matchedAlbums = <AlbumSummaryEntity>[
      for (final album in albums)
        if (album.summary.title.toLowerCase().contains(q) ||
            album.summary.artistName.toLowerCase().contains(q))
          album.summary,
    ];
    final matchedArtists = <ArtistSummaryEntity>[
      for (final artist in artists)
        if (artist.summary.name.toLowerCase().contains(q) ||
            artist.summary.subtitle.toLowerCase().contains(q))
          artist.summary,
    ];
    final matchedPlaylists = <PlaylistSummaryEntity>[
      for (final pl in playlists)
        if (pl.summary.title.toLowerCase().contains(q) ||
            pl.summary.curator.toLowerCase().contains(q))
          pl.summary,
    ];

    final songs = scope == SearchScope.all || scope == SearchScope.songs
        ? matchedSongs
        : const <TrackEntity>[];
    final outAlbums = scope == SearchScope.all || scope == SearchScope.albums
        ? matchedAlbums
        : const <AlbumSummaryEntity>[];
    final outArtists = scope == SearchScope.all || scope == SearchScope.artists
        ? matchedArtists
        : const <ArtistSummaryEntity>[];
    final outPlaylists =
        scope == SearchScope.all || scope == SearchScope.playlists
        ? matchedPlaylists
        : const <PlaylistSummaryEntity>[];

    SearchTopResultEntity? topResult;
    if (scope == SearchScope.all) {
      if (outArtists.isNotEmpty &&
          outArtists.first.name.toLowerCase().startsWith(q)) {
        topResult = TopArtistResultEntity(outArtists.first);
      } else if (songs.isNotEmpty) {
        final accent =
            AuthorizedLocalHomeRepository.catalogById[songs.first.id]?.accentArgb ??
            0xFFFF3048;
        topResult = TopTrackResultEntity(songs.first, accentArgb: accent);
      } else if (outAlbums.isNotEmpty) {
        topResult = TopAlbumResultEntity(outAlbums.first);
      } else if (outArtists.isNotEmpty) {
        topResult = TopArtistResultEntity(outArtists.first);
      } else if (outPlaylists.isNotEmpty) {
        topResult = TopPlaylistResultEntity(outPlaylists.first);
      }
    }

    return SearchResultEntity(
      query: trimmed,
      scope: scope,
      topResult: topResult,
      detectedLink: detectedLink,
      songs: List<TrackEntity>.unmodifiable(songs),
      albums: List<AlbumSummaryEntity>.unmodifiable(outAlbums),
      artists: List<ArtistSummaryEntity>.unmodifiable(outArtists),
      playlists: List<PlaylistSummaryEntity>.unmodifiable(outPlaylists),
    );
  }

  static bool _matchesTrack(TrackEntity track, String q) {
    if (track.title.toLowerCase().contains(q)) return true;
    if (track.albumName != null && track.albumName!.toLowerCase().contains(q)) {
      return true;
    }
    for (final artist in track.artists) {
      if (artist.name.toLowerCase().contains(q)) return true;
    }
    return false;
  }

  @override
  Future<AlbumDetailEntity?> fetchAlbumDetail(String albumId) async {
    for (final album in albums) {
      if (album.summary.id == albumId) return album;
    }
    return null;
  }

  @override
  Future<ArtistDetailEntity?> fetchArtistDetail(String artistId) async {
    for (final artist in artists) {
      if (artist.summary.id == artistId) return artist;
    }
    return null;
  }

  @override
  Future<PlaylistDetailEntity?> fetchPlaylistDetail(String playlistId) async {
    for (final playlist in playlists) {
      if (playlist.summary.id == playlistId) return playlist;
    }
    return null;
  }
}
