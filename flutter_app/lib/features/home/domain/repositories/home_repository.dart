import '../entities/home_feed.dart';

/// Pure-Dart repository contract for Home discovery shelves (`MIGRATION_PLAN.md` §3.2).
///
/// Implementations supply only authorized local/user/permitted sources — never
/// scraping or bypassing DRM/provider restrictions (`MIGRATION_PLAN.md` §2.5).
abstract interface class HomeFeedRepository {
  Future<HomeFeedEntity> fetchHome({
    String? moodChipId,
    bool forceRefresh = false,
  });
}
