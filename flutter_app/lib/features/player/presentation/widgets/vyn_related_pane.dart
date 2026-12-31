import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../../discovery/domain/entities/discovery_entities.dart';
import '../../domain/entities/playback_state.dart';
import '../controllers/now_playing_social_controller.dart';

/// Now Playing `Related` pane (`NpTab::Related`, `FEATURE_PARITY.md`).
///
/// - Vertical scroll across horizontal shelves without trapping vertical drags.
/// - Zero `playbackPositionProvider` coupling (0 rebuilds under 10 Hz ticks).
class VynRelatedPane extends ConsumerWidget {
  const VynRelatedPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shelves = ref.watch(nowPlayingRelatedProvider);
    final actions = ref.read(playbackActionsProvider.notifier);
    final theme = VynTheme.of(context);
    final colors = theme.colors;

    if (shelves.isEmpty) {
      return Center(
        key: const Key('related-empty-state'),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            'Start playing a track to see related studio songs, albums, and artists.',
            textAlign: TextAlign.center,
            style: theme.typography.bodySmall,
          ),
        ),
      );
    }

    return KeyedSubtree(
      key: const Key('related-vertical-scroll'),
      child: SingleChildScrollView(
        key: const PageStorageKey<String>('related-vertical-scroll-storage'),
        physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final shelf in shelves)
            if (!shelf.isEmpty) ...[
              Text(
                shelf.title,
                style: theme.typography.songTitle,
              ),
              const SizedBox(height: 8),
              if (shelf.tracks.isNotEmpty)
                _buildTrackShelf(
                  theme: theme,
                  colors: colors,
                  tracks: shelf.tracks,
                  onPlayTrack: (index) => unawaited(
                    actions.playTrackList(shelf.tracks, startIndex: index),
                  ),
                ),
              if (shelf.albums.isNotEmpty)
                _buildAlbumShelf(theme: theme, albums: shelf.albums),
              if (shelf.artists.isNotEmpty)
                _buildArtistShelf(theme: theme, artists: shelf.artists),
              const SizedBox(height: 14),
            ],
        ],
      ),
      ),
    );
  }

  Widget _buildTrackShelf({
    required VynThemeData theme,
    required VynColorTokens colors,
    required List<TrackEntity> tracks,
    required ValueChanged<int> onPlayTrack,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < tracks.length; i++) ...[
          DecoratedBox(
            key: Key('related-track-${tracks[i].id}'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: colors.divider,
                width: theme.highContrast ? 1.5 : 1.0,
              ),
            ),
            child: VynPressable(
              semanticLabel: 'Play related track ${tracks[i].title}',
              borderRadius: 12,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              onPressed: () => onPlayTrack(i),
              child: ExcludeSemantics(
                child: Row(
                  children: [
                    VynIcon.id(
                      VynIconId.music,
                      size: 18,
                      color: colors.accent,
                      excludeFromSemantics: true,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tracks[i].title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.songTitle,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            tracks[i].artistLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.artist,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
        ],
      ],
    );
  }

  Widget _buildAlbumShelf({
    required VynThemeData theme,
    required List<AlbumSummaryEntity> albums,
  }) {
    final colors = theme.colors;
    return KeyedSubtree(
      key: const Key('related-albums-horizontal-shelf'),
      child: SingleChildScrollView(
        key: const PageStorageKey<String>('related-albums-scroll-storage'),
        scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final album in albums) ...[
            SizedBox(
              width: 164,
              child: DecoratedBox(
                key: Key('related-album-${album.id}'),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: colors.divider,
                    width: theme.highContrast ? 1.5 : 1.0,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(album.accentArgb),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Center(
                            child: VynIcon.id(
                              VynIconId.disc3,
                              size: 20,
                              color: VynContrastUtils.onColorFor(
                                Color(album.accentArgb),
                                highContrast: theme.highContrast,
                              ),
                              excludeFromSemantics: true,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        album.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.songTitle,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${album.artistName} · ${album.year}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
      ),
    );
  }

  Widget _buildArtistShelf({
    required VynThemeData theme,
    required List<ArtistSummaryEntity> artists,
  }) {
    final colors = theme.colors;
    return KeyedSubtree(
      key: const Key('related-artists-horizontal-shelf'),
      child: SingleChildScrollView(
        key: const PageStorageKey<String>('related-artists-scroll-storage'),
        scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final artist in artists) ...[
            SizedBox(
              width: 156,
              child: DecoratedBox(
                key: Key('related-artist-${artist.id}'),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: colors.divider,
                    width: theme.highContrast ? 1.5 : 1.0,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      VynIcon.id(
                        VynIconId.user,
                        size: 20,
                        color: colors.accent,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        artist.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.songTitle,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        artist.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
      ),
    );
  }
}
