import '../../../../core/network/live_ytm_client.dart';
import '../../../home/domain/entities/home_feed.dart';
import '../../../player/domain/entities/playback_state.dart';
import '../../domain/entities/discovery_entities.dart';
import '../../domain/repositories/discovery_repository.dart';
import 'authorized_local_discovery_repository.dart';

/// Live YouTube Music Discovery repository (Explore, Search, Suggestions,
/// Album, Artist, Playlist) backed by [LiveYtmClient], with clean offline
/// fallback to [AuthorizedLocalDiscoveryRepository].
class LiveYtmDiscoveryRepository implements DiscoveryRepository {
  LiveYtmDiscoveryRepository({
    required LiveYtmClient client,
    DiscoveryRepository? offlineFallback,
  }) : _client = client,
       _fallback = offlineFallback ?? const AuthorizedLocalDiscoveryRepository();

  final LiveYtmClient _client;
  final DiscoveryRepository _fallback;

  static const List<int> _paletteSeeds = <int>[
    0xFFFF3048,
    0xFF38BDF8,
    0xFFA78BFA,
    0xFF34D399,
    0xFFF59E0B,
  ];

  @override
  Future<ExploreFeedEntity> fetchExplore({
    String countryCode = 'GLOBAL',
    String? moodId,
    bool forceRefresh = false,
  }) async {
    try {
      final gl = countryCode == 'GLOBAL' ? 'US' : countryCode;
      final shelves = await _client.browseExplore(gl: gl);
      if (shelves.isEmpty) {
        return _fallback.fetchExplore(
          countryCode: countryCode,
          moodId: moodId,
          forceRefresh: forceRefresh,
        );
      }
      final allTracks = <HomeTrackItemEntity>[
        for (var s = 0; s < shelves.length; s++)
          for (var i = 0; i < shelves[s].items.length; i++)
            HomeTrackItemEntity(
              track: shelves[s].items[i].track,
              accentArgb: _paletteSeeds[(s + i) % _paletteSeeds.length],
              moodIds: const <String>['all'],
              subtitle: shelves[s].items[i].subtitle,
            ),
      ];
      final chartEntries = <ChartEntryEntity>[
        for (var i = 0; i < allTracks.length && i < 25; i++)
          ChartEntryEntity(
            rank: i + 1,
            rankDelta: 0,
            track: allTracks[i].track,
            accentArgb: allTracks[i].accentArgb,
          ),
      ];
      final local = await _fallback.fetchExplore(
        countryCode: countryCode,
        moodId: moodId,
        forceRefresh: forceRefresh,
      );
      return ExploreFeedEntity(
        countries: local.countries,
        activeCountryCode: countryCode,
        moods: local.moods,
        activeMoodId: moodId,
        charts: chartEntries,
        newReleases: local.newReleases,
        featuredPlaylists: local.featuredPlaylists,
      );
    } catch (_) {
      return _fallback.fetchExplore(
        countryCode: countryCode,
        moodId: moodId,
        forceRefresh: forceRefresh,
      );
    }
  }

  @override
  Future<List<String>> fetchSuggestions(String query) async {
    try {
      final live = await _client.fetchSearchSuggestions(query);
      if (live.isNotEmpty) return live;
    } catch (_) {
      // Fall back to local suggestions when offline.
    }
    return _fallback.fetchSuggestions(query);
  }

  @override
  Future<SearchResultEntity> search({
    required String query,
    SearchScope scope = SearchScope.all,
  }) async {
    try {
      final tracks = await _client.searchTracks(query);
      if (tracks.isEmpty) {
        return _fallback.search(query: query, scope: scope);
      }
      final songItems = <HomeTrackItemEntity>[
        for (var i = 0; i < tracks.length; i++)
          HomeTrackItemEntity(
            track: tracks[i].track,
            accentArgb: _paletteSeeds[i % _paletteSeeds.length],
            moodIds: const <String>['all'],
            subtitle: tracks[i].subtitle,
          ),
      ];
      return SearchResultEntity(
        query: query,
        scope: scope,
        songs: songItems.map((e) => e.track).toList(growable: false),
        albums: const <AlbumSummaryEntity>[],
        artists: const <ArtistSummaryEntity>[],
        playlists: const <PlaylistSummaryEntity>[],
      );
    } catch (_) {
      return _fallback.search(query: query, scope: scope);
    }
  }

  @override
  Future<AlbumDetailEntity?> fetchAlbumDetail(String albumId) async {
    if (albumId.startsWith('MPREb_') || albumId.startsWith('OLAK')) {
      try {
        final json = await _client.browseId(albumId);
        final items = LiveYtmClient.extractTracksFromJson(json);
        if (items.isNotEmpty) {
          return AlbumDetailEntity(
            summary: AlbumSummaryEntity(
              id: albumId,
              title: items.first.track.albumName ?? items.first.track.title,
              artistId: 'art_$albumId',
              artistName: items.first.track.artistLine,
              year: DateTime.now().year,
              accentArgb: _paletteSeeds[albumId.hashCode.abs() % _paletteSeeds.length],
              subtitle: 'YouTube Music Album',
              artworkUrl: items.first.artworkUrl,
            ),
            description: 'Live YouTube Music album',
            tracks: items.map((e) => e.track).toList(growable: false),
          );
        }
      } catch (_) {}
    }
    return _fallback.fetchAlbumDetail(albumId);
  }

  @override
  Future<ArtistDetailEntity?> fetchArtistDetail(String artistId) async {
    if (artistId.startsWith('UC')) {
      try {
        final json = await _client.browseId(artistId);
        final items = LiveYtmClient.extractTracksFromJson(json);
        if (items.isNotEmpty) {
          return ArtistDetailEntity(
            summary: ArtistSummaryEntity(
              id: artistId,
              name: items.first.track.artistLine,
              subtitle: 'YouTube Music Artist',
              accentArgb: _paletteSeeds[artistId.hashCode.abs() % _paletteSeeds.length],
              artworkUrl: items.first.artworkUrl,
            ),
            bio: 'Live YouTube Music artist channel',
            topTracks: items.map((e) => e.track).toList(growable: false),
            libraryTracks: const <TrackEntity>[],
            albums: const <AlbumSummaryEntity>[],
            relatedArtists: const <ArtistSummaryEntity>[],
          );
        }
      } catch (_) {}
    }
    return _fallback.fetchArtistDetail(artistId);
  }

  @override
  Future<PlaylistDetailEntity?> fetchPlaylistDetail(String playlistId) async {
    if (playlistId.startsWith('VL') ||
        playlistId.startsWith('PL') ||
        playlistId.startsWith('RD')) {
      try {
        final browse = playlistId.startsWith('VL') ? playlistId : 'VL$playlistId';
        final json = await _client.browseId(browse);
        final items = LiveYtmClient.extractTracksFromJson(json);
        if (items.isNotEmpty) {
          return PlaylistDetailEntity(
            summary: PlaylistSummaryEntity(
              id: playlistId,
              title: 'YouTube Music Playlist',
              curator: 'YouTube Music',
              accentArgb:
                  _paletteSeeds[playlistId.hashCode.abs() % _paletteSeeds.length],
              trackCount: items.length,
              isEditable: false,
              artworkUrl: items.first.artworkUrl,
            ),
            description: 'Live YouTube Music playlist',
            entries: <PlaylistTrackEntryEntity>[
              for (var i = 0; i < items.length; i++)
                PlaylistTrackEntryEntity(
                  occurrenceId: '$playlistId#$i',
                  track: items[i].track,
                  accentArgb: _paletteSeeds[i % _paletteSeeds.length],
                ),
            ],
          );
        }
      } catch (_) {}
    }
    return _fallback.fetchPlaylistDetail(playlistId);
  }
}
