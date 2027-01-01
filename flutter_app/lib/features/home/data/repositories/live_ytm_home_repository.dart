import '../../../../core/network/live_ytm_client.dart';
import '../../domain/entities/home_feed.dart';
import '../../domain/repositories/home_repository.dart';
import 'authorized_local_home_repository.dart';

/// Live YouTube Music Home feed repository backed by [LiveYtmClient], with
/// graceful offline fallback to [AuthorizedLocalHomeRepository].
class LiveYtmHomeRepository implements HomeFeedRepository {
  LiveYtmHomeRepository({
    required LiveYtmClient client,
    HomeFeedRepository? offlineFallback,
  }) : _client = client,
       _fallback = offlineFallback ?? const AuthorizedLocalHomeRepository();

  final LiveYtmClient _client;
  final HomeFeedRepository _fallback;

  static const List<int> _paletteSeeds = <int>[
    0xFFFF3048,
    0xFF38BDF8,
    0xFFA78BFA,
    0xFF34D399,
    0xFFF59E0B,
    0xFFEC4899,
  ];

  @override
  Future<HomeFeedEntity> fetchHome({
    String? moodChipId,
    bool forceRefresh = false,
  }) async {
    try {
      final rawShelves = await _client.browseHome();
      if (rawShelves.isEmpty) {
        return _fallback.fetchHome(
          moodChipId: moodChipId,
          forceRefresh: forceRefresh,
        );
      }
      final shelves = <HomeShelfEntity>[];
      for (var s = 0; s < rawShelves.length; s++) {
        final raw = rawShelves[s];
        final items = <HomeTrackItemEntity>[
          for (var i = 0; i < raw.items.length; i++)
            HomeTrackItemEntity(
              track: raw.items[i].track,
              accentArgb: _paletteSeeds[(s + i) % _paletteSeeds.length],
              moodIds: const <String>['all'],
              subtitle: raw.items[i].subtitle,
            ),
        ];
        if (items.isEmpty) continue;
        shelves.add(
          HomeShelfEntity(
            id: raw.id,
            title: raw.title,
            layout: s.isEven
                ? HomeShelfLayout.horizontalCovers
                : HomeShelfLayout.verticalTrackList,
            items: items,
          ),
        );
      }
      if (shelves.isEmpty) {
        return _fallback.fetchHome(
          moodChipId: moodChipId,
          forceRefresh: forceRefresh,
        );
      }
      return HomeFeedEntity(
        chips: const <HomeMoodChipEntity>[
          HomeMoodChipEntity(id: 'all', label: 'All'),
          HomeMoodChipEntity(id: 'focus', label: 'Focus'),
          HomeMoodChipEntity(id: 'chill', label: 'Chill'),
          HomeMoodChipEntity(id: 'workout', label: 'Energy'),
        ],
        shelves: shelves,
        activeChipId: moodChipId ?? 'all',
        isOfflineCache: false,
      );
    } catch (_) {
      final local = await _fallback.fetchHome(
        moodChipId: moodChipId,
        forceRefresh: forceRefresh,
      );
      return HomeFeedEntity(
        chips: local.chips,
        shelves: local.shelves,
        activeChipId: local.activeChipId,
        isOfflineCache: true,
      );
    }
  }
}
