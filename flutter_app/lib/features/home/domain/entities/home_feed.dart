// Pure-Dart Home discovery domain entities (zero Flutter, Riverpod, or FRB imports).

import '../../../player/domain/entities/playback_state.dart';

/// Filter chip displayed at the top of Home (`MIGRATION_PLAN.md` §7.3, §9).
class HomeMoodChipEntity {
  const HomeMoodChipEntity({
    required this.id,
    required this.label,
  });

  final String id;
  final String label;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HomeMoodChipEntity && id == other.id && label == other.label;

  @override
  int get hashCode => Object.hash(id, label);
}

/// Authorized playable track item enriched with Vyn artwork palette accent & local LRC.
class HomeTrackItemEntity {
  const HomeTrackItemEntity({
    required this.track,
    required this.accentArgb,
    required this.moodIds,
    this.subtitle,
    this.lrcLyrics,
  });

  final TrackEntity track;

  /// Artwork-derived seed color (ARGB 32-bit int; pure Dart).
  final int accentArgb;

  final List<String> moodIds;
  final String? subtitle;

  /// Optional authorized local/original timed LRC text for Karaoke synchronization.
  final String? lrcLyrics;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HomeTrackItemEntity &&
          track == other.track &&
          accentArgb == other.accentArgb &&
          _stringListEquals(moodIds, other.moodIds) &&
          subtitle == other.subtitle &&
          lrcLyrics == other.lrcLyrics;

  @override
  int get hashCode => Object.hash(
    track,
    accentArgb,
    Object.hashAll(moodIds),
    subtitle,
    lrcLyrics,
  );
}

enum HomeShelfLayout {
  horizontalCovers,
  verticalTrackList,
}

class HomeShelfEntity {
  const HomeShelfEntity({
    required this.id,
    required this.title,
    required this.layout,
    required this.items,
  });

  final String id;
  final String title;
  final HomeShelfLayout layout;
  final List<HomeTrackItemEntity> items;
}

class HomeFeedEntity {
  const HomeFeedEntity({
    required this.chips,
    required this.shelves,
    this.activeChipId,
    this.isOfflineCache = false,
  });

  const HomeFeedEntity.empty()
      : chips = const [],
        shelves = const [],
        activeChipId = null,
        isOfflineCache = false;

  final List<HomeMoodChipEntity> chips;
  final List<HomeShelfEntity> shelves;
  final String? activeChipId;
  final bool isOfflineCache;

  bool get isEmpty => shelves.every((s) => s.items.isEmpty);

  /// Lookup table of every track across all shelves by track ID.
  Map<String, HomeTrackItemEntity> buildItemsByTrackId() {
    final map = <String, HomeTrackItemEntity>{};
    for (final shelf in shelves) {
      for (final item in shelf.items) {
        map.putIfAbsent(item.track.id, () => item);
      }
    }
    return Map<String, HomeTrackItemEntity>.unmodifiable(map);
  }
}

bool _stringListEquals(List<String> a, List<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
