import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../../player/domain/entities/playback_state.dart';
import '../../domain/entities/discovery_entities.dart';
import '../controllers/playlist_detail_controller.dart';

/// Album detail screen (`MIGRATION_PLAN.md` §9, §12 Phase 8; `FEATURE_PARITY.md`).
///
/// - Preserves safe route return even on cold-start deep links (`vyn://album/:id`).
/// - Hinge-safe vertical split on foldables (`VynHingeGeometry`).
/// - Single-announcement semantics, WCAG AA/HC AAA contrast, tabular track numbers,
///   and zero `playbackPositionProvider` coupling.
class AlbumDetailScreen extends ConsumerWidget {
  const AlbumDetailScreen({
    super.key,
    required this.albumId,
    required this.onBack,
    this.onOpenArtist,
  });

  final String albumId;
  final VoidCallback onBack;
  final ValueChanged<String>? onOpenArtist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parentTheme = VynTheme.of(context);
    final albumAsync = ref.watch(albumDetailProvider(albumId));
    final currentTrackId = ref.watch(
      playbackProvider.select((p) => p.currentTrack?.id),
    );
    final isPlaying = ref.watch(
      playbackProvider.select((p) => p.status == PlaybackStatus.playing),
    );
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('screen-album-detail'),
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
                            key: const Key('album-detail-back'),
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
                              'Album',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.sectionTitle,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: albumAsync.when(
                        loading: () => const Center(
                          key: Key('album-detail-loading'),
                          child: SizedBox(width: 24, height: 24),
                        ),
                        error: (_, _) => _DetailErrorView(
                          key: const Key('album-detail-error'),
                          message: 'Unable to load album details.',
                          onRetry: () =>
                              ref.invalidate(albumDetailProvider(albumId)),
                        ),
                        data: (detail) {
                          if (detail == null) {
                            return _DetailErrorView(
                              key: const Key('album-detail-not-found'),
                              message: 'Album not found in local catalog.',
                              onRetry: onBack,
                              actionLabel: 'Go back',
                            );
                          }
                          return _buildLoadedBody(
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

  Widget _buildLoadedBody(
    BuildContext context,
    WidgetRef ref, {
    required VynThemeData theme,
    required VynHingeGeometry hinge,
    required double hPad,
    required AlbumDetailEntity detail,
    required String? currentTrackId,
    required bool isPlaying,
  }) {
    final actions = ref.read(playbackActionsProvider.notifier);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final header = _AlbumHeroHeader(
      detail: detail,
      onOpenArtist: onOpenArtist == null
          ? null
          : () => onOpenArtist!(detail.summary.artistId),
      onPlayAll: detail.tracks.isEmpty
          ? null
          : () => unawaited(actions.playTrackList(detail.tracks)),
      onShuffle: detail.tracks.isEmpty
          ? null
          : () => unawaited(actions.playTrackListShuffled(detail.tracks)),
    );

    final trackList = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < detail.tracks.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _NumberedTrackRow(
              rowKey: Key('album-track-${detail.tracks[i].id}'),
              number: i + 1,
              track: detail.tracks[i],
              isCurrent: currentTrackId == detail.tracks[i].id,
              isPlaying: currentTrackId == detail.tracks[i].id && isPlaying,
              onTap: () => unawaited(
                actions.playTrackList(detail.tracks, startIndex: i),
              ),
            ),
          ),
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
        child: trackList,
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
              const SizedBox(height: 18),
              trackList,
            ],
          ),
        ),
      ),
    );
  }
}

class _AlbumHeroHeader extends StatelessWidget {
  const _AlbumHeroHeader({
    required this.detail,
    required this.onOpenArtist,
    required this.onPlayAll,
    required this.onShuffle,
  });

  final AlbumDetailEntity detail;
  final VoidCallback? onOpenArtist;
  final VoidCallback? onPlayAll;
  final VoidCallback? onShuffle;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final seed = Color(detail.summary.accentArgb);
    final artBg = theme.highContrast
        ? theme.colors.surfaceElevated
        : Color.lerp(seed, theme.colors.surfaceElevated, 0.68)!;
    final artFg = VynContrastUtils.onColorFor(
      artBg,
      highContrast: theme.highContrast,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Center(
          child: SizedBox(
            width: 176,
            height: 176,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: artBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: theme.highContrast
                      ? theme.colors.textPrimary
                      : theme.colors.divider,
                  width: theme.highContrast ? 1.5 : 1.0,
                ),
              ),
              child: Center(
                child: VynIcon.id(
                  VynIconId.disc3,
                  size: 44.0,
                  color: artFg,
                  excludeFromSemantics: true,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              detail.summary.title,
              key: const Key('album-detail-title'),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.pageTitle,
            ),
            if (detail.summary.isExplicit)
              Semantics(
                label: 'Explicit album',
                child: DecoratedBox(
                  key: Key('album-explicit-badge-${detail.summary.id}'),
                  decoration: BoxDecoration(
                    color: theme.colors.surfaceElevated,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: theme.highContrast
                          ? theme.colors.textPrimary
                          : theme.colors.textSecondary,
                      width: theme.highContrast ? 1.5 : 1.0,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: ExcludeSemantics(
                      child: Text(
                        'E · Explicit',
                        maxLines: 1,
                        softWrap: false,
                        style: theme.typography.timestamp.copyWith(
                          color: VynContrastUtils.ensureContrast(
                            theme.colors.textPrimary,
                            theme.colors.surfaceElevated,
                            minRatio: theme.highContrast ? 7.0 : 4.5,
                          ),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        VynPressable(
          key: const Key('album-detail-artist-link'),
          semanticLabel: 'Open artist ${detail.summary.artistName}',
          borderRadius: 10.0,
          onPressed: onOpenArtist,
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      '${detail.summary.artistName} · ${detail.summary.year}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.songTitle.copyWith(
                        color: VynContrastUtils.ensureContrast(
                          theme.colors.accent,
                          theme.colors.background,
                          minRatio: theme.highContrast ? 7.0 : 4.5,
                        ),
                      ),
                    ),
                  ),
                  if (onOpenArtist != null) ...[
                    const SizedBox(width: 4),
                    VynIcon.id(
                      VynIconId.chevronRight,
                      size: 16.0,
                      color: theme.colors.textSecondary,
                      excludeFromSemantics: true,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (detail.description.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            detail.description,
            style: theme.typography.artist,
          ),
        ],
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            VynPressable(
              key: const Key('album-play-all'),
              semanticLabel: 'Play album ${detail.summary.title}',
              borderRadius: 999.0,
              onPressed: onPlayAll,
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
              key: const Key('album-shuffle'),
              semanticLabel: 'Shuffle album ${detail.summary.title}',
              borderRadius: 999.0,
              onPressed: onShuffle,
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
                        Text(
                          'Shuffle',
                          style: theme.typography.songTitle,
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
    );
  }
}

class _NumberedTrackRow extends StatelessWidget {
  const _NumberedTrackRow({
    required this.rowKey,
    required this.number,
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.onTap,
  });

  final Key rowKey;
  final int number;
  final TrackEntity track;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final artistLine = track.artists.map((a) => a.name).join(', ');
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
      semanticLabel:
          'Track $number, ${track.title}${artistLine.isNotEmpty ? ' by $artistLine' : ''}',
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
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 26),
                  child: Center(
                    child: isCurrent
                        ? VynIcon.id(
                            isPlaying ? VynIconId.pause : VynIconId.play,
                            variant: VynIconVariant.filled,
                            size: 16.0,
                            color: primaryFg,
                            excludeFromSemantics: true,
                          )
                        : Text(
                            '$number',
                            maxLines: 1,
                            softWrap: false,
                            style: theme.typography.timestamp.copyWith(
                              color: secondaryFg,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 10),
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
                      if (artistLine.isNotEmpty)
                        Text(
                          artistLine,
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

class _DetailErrorView extends StatelessWidget {
  const _DetailErrorView({
    super.key,
    required this.message,
    required this.onRetry,
    this.actionLabel = 'Retry',
  });

  final String message;
  final VoidCallback onRetry;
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
              VynIconId.disc3,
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
              onPressed: onRetry,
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
