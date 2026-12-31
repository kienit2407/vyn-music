/// Pure-Dart repository contract for Explore, Search, and Collection Detail views
/// (`MIGRATION_PLAN.md` §3.2, §12 Phase 8).
library;

import '../entities/discovery_entities.dart';

abstract interface class DiscoveryRepository {
  Future<ExploreFeedEntity> fetchExplore({
    String countryCode = 'GLOBAL',
    String? moodId,
    bool forceRefresh = false,
  });

  Future<List<String>> fetchSuggestions(String query);

  Future<SearchResultEntity> search({
    required String query,
    SearchScope scope = SearchScope.all,
  });

  Future<AlbumDetailEntity?> fetchAlbumDetail(String albumId);

  Future<ArtistDetailEntity?> fetchArtistDetail(String artistId);

  Future<PlaylistDetailEntity?> fetchPlaylistDetail(String playlistId);
}
