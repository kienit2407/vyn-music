import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../../player/domain/entities/playback_state.dart';
import '../../domain/entities/discovery_entities.dart';
import '../controllers/playlist_detail_controller.dart';

/// Artist detail screen (`MIGRATION_PLAN.md` §9, §10.2, §12 Phase 8).
///
/// Includes a dedicated `"In your library"` section showing the artist's tracks
/// already saved in the local library, plus Top Songs, Albums, and Related Artists.
class ArtistDetailScreen extends ConsumerWidget {
  const ArtistDetailScreen({
    super.key,
    required this.artistId,
    required this.onBack,
    this.onOpenAlbum,
    this.onOpenArtist,
  });

  final String artistId;
  final VoidCallback onBack;
  final ValueChanged<String>? onOpenAlbum;
  final ValueChanged<String>? onOpenArtist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parentTheme = VynTheme.of(context);
    final artistAsync = ref.watch(artistDetailProvider(artistId));
    final currentTrackId = ref.watch(
      playbackProvider.select((p) => p.currentTrack?.id),
    );
    final isPlaying = ref.watch(
      playbackProvider.select((p) => p.status == PlaybackStatus.playing),
    );
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('screen-artist-detail'),
      color: parentTheme.colors.background,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hinge = VynHingeGeometry.fromContext(
              context,
              constraints,
              containerOrigin: safeOrigin,
            );
            final layout = hinge.layoutClass;
            final theme = parentTheme.withTabletMetrics(layout.isTablet);
            final hPad = layout.horizontalPadding;

            return VynTheme(
              data: theme,
              child: DefaultTextStyle(
                style: theme.typography.body,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        hPad,
                        8,
                        hPad,
                        8,
                      ),
                      child: Row(
                        children: [
                          VynPressable(
                            key: const Key('artist-detail-back'),
                            semanticLabel: 'Back',
                            borderRadius: 999.0,
                            onPressed: onBack,
                            child: VynIcon.id(
                              VynIconId.chevronLeft,
                              size: 22.0,
                              color: theme.colors.textPrimary,
                              excludeFromSemantics: true,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Artist',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.sectionTitle,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: artistAsync.when(
                        loading: () => const Center(
                          key: Key('artist-detail-loading'),
                          child: SizedBox(width: 24, height: 24),
                        ),
                        error: (_, _) => _ArtistErrorView(
                          key: const Key('artist-detail-error'),
                          message: 'Unable to load artist profile.',
                          onAction: () =>
                              ref.invalidate(artistDetailProvider(artistId)),
                          actionLabel: 'Retry',
                        ),
                        data: (detail) {
                          if (detail == null) {
                            return _ArtistErrorView(
                              key: const Key('artist-detail-not-found'),
                              message: 'Artist not found in local catalog.',
                              onAction: onBack,
                              actionLabel: 'Go back',
                            );
                          }
                          return _buildBody(
                            context,
                            ref,
                            theme: theme,
                            hinge: hinge,
                            hPad: hPad,
                            detail: detail,
                            currentTrackId: currentTrackId,
                            isPlaying: isPlaying,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    WidgetRef ref, {
    required VynThemeData theme,
    required VynHingeGeometry hinge,
    required double hPad,
    required ArtistDetailEntity detail,
    required String? currentTrackId,
    required bool isPlaying,
  }) {
    final actions = ref.read(playbackActionsProvider.notifier);
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          detail.summary.name,
          key: const Key('artist-detail-title'),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: theme.typography.pageTitle,
        ),
        const SizedBox(height: 6),
        Text(
          detail.summary.subtitle,
          style: theme.typography.artist,
        ),
        if (detail.bio.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(detail.bio, style: theme.typography.bodySmall),
        ],
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            VynPressable(
              key: const Key('artist-play-top'),
              semanticLabel: 'Play top songs by ${detail.summary.name}',
              borderRadius: 999.0,
              onPressed: detail.topTracks.isEmpty
                  ? null
                  : () => unawaited(actions.playTrackList(detail.topTracks)),
              child: ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colors.accent,
                    borderRadius: BorderRadius.circular(999.0),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 11,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        VynIcon.id(
                          VynIconId.play,
                          variant: VynIconVariant.filled,
                          size: 18.0,
                          color: theme.colors.onAccent,
                          excludeFromSemantics: true,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Play',
                          style: theme.typography.songTitle.copyWith(
                            color: theme.colors.onAccent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            VynPressable(
              key: const Key('artist-shuffle'),
              semanticLabel: 'Shuffle ${detail.summary.name}',
              borderRadius: 999.0,
              onPressed: detail.topTracks.isEmpty
                  ? null
                  : () => unawaited(
                      actions.playTrackListShuffled(detail.topTracks),
                    ),
              child: ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colors.surfaceElevated,
                    borderRadius: BorderRadius.circular(999.0),
                    border: Border.all(
                      color: theme.colors.divider,
                      width: theme.highContrast ? 1.5 : 1.0,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 11,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        VynIcon.id(
                          VynIconId.shuffle,
                          size: 18.0,
                          color: theme.colors.textPrimary,
                          excludeFromSemantics: true,
                        ),
                        const SizedBox(width: 8),
                        Text('Shuffle', style: theme.typography.songTitle),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );

    final sections = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Dedicated "In your library" section (`MIGRATION_PLAN.md` §10.2).
        if (detail.libraryTracks.isNotEmpty) ...[
          Row(
            key: const Key('artist-library-section'),
            children: [
              VynIcon.id(
                VynIconId.library,
                variant: VynIconVariant.selected,
                size: 18.0,
                color: theme.colors.accent,
                excludeFromSemantics: true,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'In your library',
                  style: theme.typography.sectionTitle,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < detail.libraryTracks.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _ArtistTrackTile(
                rowKey: Key('artist-library-track-${detail.libraryTracks[i].id}'),
                track: detail.libraryTracks[i],
                isCurrent: currentTrackId == detail.libraryTracks[i].id,
                isPlaying:
                    currentTrackId == detail.libraryTracks[i].id && isPlaying,
                onTap: () => unawaited(
                  actions.playTrackList(detail.libraryTracks, startIndex: i),
                ),
              ),
            ),
          const SizedBox(height: 16),
        ],

        if (detail.topTracks.isNotEmpty) ...[
          Text('Top songs', style: theme.typography.sectionTitle),
          const SizedBox(height: 8),
          for (var i = 0; i < detail.topTracks.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _ArtistTrackTile(
                rowKey: Key('artist-top-track-${detail.topTracks[i].id}'),
                track: detail.topTracks[i],
                isCurrent: currentTrackId == detail.topTracks[i].id,
                isPlaying:
                    currentTrackId == detail.topTracks[i].id && isPlaying,
                onTap: () => unawaited(
                  actions.playTrackList(detail.topTracks, startIndex: i),
                ),
              ),
            ),
          const SizedBox(height: 16),
        ],

        if (detail.albums.isNotEmpty) ...[
          Text('Albums', style: theme.typography.sectionTitle),
          const SizedBox(height: 8),
          for (final album in detail.albums)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: VynPressable(
                key: Key('artist-album-${album.id}'),
                semanticLabel: 'Open album ${album.title}, ${album.year}',
                borderRadius: 14.0,
                onPressed: onOpenAlbum == null
                    ? null
                    : () => onOpenAlbum!(album.id),
                child: ExcludeSemantics(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colors.surfaceElevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: theme.colors.divider,
                        width: theme.highContrast ? 1.5 : 1.0,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          VynIcon.id(
                            VynIconId.disc3,
                            size: 20.0,
                            color: theme.colors.accent,
                            excludeFromSemantics: true,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  album.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.typography.songTitle,
                                ),
                                Text(
                                  '${album.year}${album.subtitle.isNotEmpty ? ' · ${album.subtitle}' : ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.typography.artist,
                                ),
                              ],
                            ),
                          ),
                          VynIcon.id(
                            VynIconId.chevronRight,
                            size: 18.0,
                            color: theme.colors.textSecondary,
                            excludeFromSemantics: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 16),
        ],

        if (detail.relatedArtists.isNotEmpty) ...[
          Text('Related artists', style: theme.typography.sectionTitle),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final related in detail.relatedArtists)
                VynPressable(
                  key: Key('artist-related-${related.id}'),
                  semanticLabel: 'Open related artist ${related.name}',
                  borderRadius: 999.0,
                  onPressed: onOpenArtist == null
                      ? null
                      : () => onOpenArtist!(related.id),
                  child: ExcludeSemantics(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: theme.colors.surfaceElevated,
                        borderRadius: BorderRadius.circular(999.0),
                        border: Border.all(
                          color: theme.colors.divider,
                          width: theme.highContrast ? 1.5 : 1.0,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            VynIcon.id(
                              VynIconId.user,
                              size: 16.0,
                              color: theme.colors.textPrimary,
                              excludeFromSemantics: true,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                related.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.typography.bodySmall.copyWith(
                                  color: theme.colors.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );

    final useVerticalHinge =
        hinge.hasVerticalSplit &&
        hinge.leftPaneWidth >= 240.0 &&
        hinge.rightPaneWidth >= 240.0;
    if (useVerticalHinge) {
      final startPane = SingleChildScrollView(
        padding: EdgeInsets.all(hPad),
        child: header,
      );
      final endPane = SingleChildScrollView(
        padding: EdgeInsets.all(hPad),
        child: sections,
      );
      return Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: hinge.leftPaneWidth,
            child: isRtl ? endPane : startPane,
          ),
          SizedBox(
            key: const Key('vyn-hinge-spacer'),
            width: hinge.hingeWidth,
          ),
          SizedBox(
            width: hinge.rightPaneWidth,
            child: isRtl ? startPane : endPane,
          ),
        ],
      );
    }

    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 24),
      child: Align(
        alignment: AlignmentDirectional.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: hinge.layoutClass.maxReadableWidth,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              const SizedBox(height: 20),
              sections,
            ],
          ),
        ),
      ),
    );
  }
}

class _ArtistTrackTile extends StatelessWidget {
  const _ArtistTrackTile({
    required this.rowKey,
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.onTap,
  });

  final Key rowKey;
  final TrackEntity track;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final tileFill = isCurrent
        ? theme.colors.accent.withValues(
            alpha: theme.highContrast ? 0.22 : 0.12,
          )
        : theme.colors.surfaceElevated;
    final effectiveBg = VynContrastUtils.alphaBlend(
      tileFill,
      theme.colors.background,
    );
    final minRatio = theme.highContrast ? 7.0 : 4.5;
    final primaryFg = isCurrent
        ? VynContrastUtils.ensureContrast(
            theme.colors.accent,
            effectiveBg,
            minRatio: minRatio,
          )
        : VynContrastUtils.ensureContrast(
            theme.colors.textPrimary,
            effectiveBg,
            minRatio: minRatio,
          );
    final secondaryFg = VynContrastUtils.ensureContrast(
      theme.colors.textSecondary,
      effectiveBg,
      minRatio: minRatio,
    );

    return VynPressable(
      key: rowKey,
      selected: isCurrent,
      semanticLabel: 'Play ${track.title}',
      borderRadius: 14.0,
      onPressed: onTap,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tileFill,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isCurrent ? theme.colors.accent : theme.colors.divider,
              width: theme.highContrast ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                VynIcon.id(
                  isPlaying ? VynIconId.pause : VynIconId.play,
                  variant: isCurrent
                      ? VynIconVariant.filled
                      : VynIconVariant.outline,
                  size: 18.0,
                  color: isCurrent ? primaryFg : secondaryFg,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.songTitle.copyWith(
                          color: primaryFg,
                        ),
                      ),
                      if (track.albumName != null &&
                          track.albumName!.isNotEmpty)
                        Text(
                          track.albumName!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.artist.copyWith(
                            color: secondaryFg,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ArtistErrorView extends StatelessWidget {
  const _ArtistErrorView({
    super.key,
    required this.message,
    required this.onAction,
    required this.actionLabel,
  });

  final String message;
  final VoidCallback onAction;
  final String actionLabel;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            VynIcon.id(
              VynIconId.user,
              size: 32.0,
              color: theme.colors.textSecondary,
              excludeFromSemantics: true,
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.typography.body,
            ),
            const SizedBox(height: 14),
            VynPressable(
              semanticLabel: actionLabel,
              borderRadius: 999.0,
              onPressed: onAction,
              child: ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colors.accent,
                    borderRadius: BorderRadius.circular(999.0),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    child: Text(
                      actionLabel,
                      style: theme.typography.songTitle.copyWith(
                        color: theme.colors.onAccent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
