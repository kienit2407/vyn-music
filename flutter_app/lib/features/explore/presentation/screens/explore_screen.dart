import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../../discovery/domain/entities/discovery_entities.dart';
import '../../../discovery/domain/repositories/discovery_repository.dart';
import '../../../discovery/presentation/providers/discovery_providers.dart';
import '../../../player/domain/entities/playback_state.dart';
import '../../../player/presentation/controllers/playback_actions_controller.dart';
import '../controllers/explore_controller.dart';

/// Explore browse screen (`MIGRATION_PLAN.md` §9, §12 Phase 8; `FEATURE_PARITY.md`).
///
/// Design craft (`frontend-design` + `impeccable` Operate mode):
/// - Stable `Explore` header that never pulses on country or mood transitions.
/// - Country selector chips with non-color-only active indicator and stale-request
///   fencing in [ExploreController].
/// - Liquid Glass offline banner (`AnimatedSize` pushing layout cleanly) + inline
///   post-cache error/retry recovery.
/// - Moods & Genres browse tiles, ranked Top Charts with tabular rank indices &
///   movement deltas, New Releases rail, and Featured Playlists rail.
class ExploreScreen extends ConsumerWidget {
  const ExploreScreen({
    super.key,
    this.onOpenAlbum,
    this.onOpenPlaylist,
  });

  final ValueChanged<String>? onOpenAlbum;
  final ValueChanged<String>? onOpenPlaylist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final exploreState = ref.watch(exploreControllerProvider);
    final currentTrackId = ref.watch(
      playbackProvider.select((p) => p.currentTrack?.id),
    );
    final isPlaying = ref.watch(
      playbackProvider.select((p) => p.status == PlaybackStatus.playing),
    );
    final controller = ref.read(exploreControllerProvider.notifier);

    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = VynLayoutClass.fromWidth(constraints.maxWidth);
        final hPad = layout.horizontalPadding;
        final animDur = VynMotion.resolveDuration(
          context,
          VynMotionTokens.contentCrossfade,
        );
        final curve = VynMotion.resolveCurve(context, VynCurves.standard);
        final feed = exploreState.feed;
        final countries =
            feed?.countries ??
            const [
              DiscoveryCountryEntity(code: 'GLOBAL', label: 'Global'),
              DiscoveryCountryEntity(code: 'VN', label: 'Vietnam'),
              DiscoveryCountryEntity(code: 'JP', label: 'Japan'),
              DiscoveryCountryEntity(code: 'US', label: 'United States'),
            ];

        return ColoredBox(
          color: theme.colors.background,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Glass offline banner pushes layout cleanly regardless of scroll position.
              AnimatedSize(
                duration: animDur,
                curve: curve,
                alignment: Alignment.topCenter,
                child: exploreState.isOffline
                    ? Padding(
                        padding: EdgeInsetsDirectional.fromSTEB(
                          hPad,
                          10,
                          hPad,
                          4,
                        ),
                        child: VynGlassSurface(
                          key: const Key('explore-offline-banner'),
                          role: VynGlassRole.networkBanner,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              VynIcon.id(
                                VynIconId.download,
                                size: 18.0,
                                color: theme.colors.warning,
                                excludeFromSemantics: true,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Offline — showing cached charts and local releases',
                                  style: theme.typography.bodySmall.copyWith(
                                    color: theme.colors.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),

              // Post-cache inline error banner with retry (visible from content OR empty state).
              AnimatedSize(
                duration: animDur,
                curve: curve,
                alignment: Alignment.topCenter,
                child: exploreState.status != ExploreLoadStatus.error &&
                        exploreState.failure != null
                    ? Padding(
                        padding: EdgeInsetsDirectional.fromSTEB(
                          hPad,
                          8,
                          hPad,
                          4,
                        ),
                        child: _ExploreInlineErrorBanner(
                          message: exploreState.failure!.message,
                          onRetry: () => unawaited(controller.refresh()),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),

              Expanded(
                child: SingleChildScrollView(
                  key: const PageStorageKey<String>('explore-scroll-view'),
                  padding: const EdgeInsets.only(bottom: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Stable header.
                      Padding(
                        padding: EdgeInsetsDirectional.fromSTEB(
                          hPad,
                          16,
                          hPad,
                          12,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Explore',
                                key: const Key('tab-explore'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.typography.pageTitle,
                              ),
                            ),
                            VynPressable(
                              key: const Key('explore-refresh-button'),
                              semanticLabel: 'Refresh explore',
                              borderRadius: 999.0,
                              onPressed: () => unawaited(controller.refresh()),
                              child: VynIcon.id(
                                VynIconId.history,
                                size: 20.0,
                                color: exploreState.isRefreshing
                                    ? theme.colors.accent
                                    : theme.colors.textSecondary,
                                excludeFromSemantics: true,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Country chart switcher chips.
                      Padding(
                        padding: EdgeInsetsDirectional.fromSTEB(
                          hPad,
                          0,
                          hPad,
                          14,
                        ),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final country in countries)
                              _ExploreCountryChip(
                                country: country,
                                selected:
                                    exploreState.activeCountryCode ==
                                    country.code,
                                onTap: () => unawaited(
                                  controller.selectCountry(country.code),
                                ),
                              ),
                          ],
                        ),
                      ),

                      // Crossfaded state body anchored top-start so short states never jump.
                      AnimatedSwitcher(
                        duration: animDur,
                        switchInCurve: curve,
                        switchOutCurve: curve,
                        layoutBuilder: (currentChild, previousChildren) {
                          return Stack(
                            alignment: AlignmentDirectional.topStart,
                            children: [
                              ...previousChildren,
                              if (currentChild != null) currentChild,
                            ],
                          );
                        },
                        child: _buildBody(
                          context,
                          ref,
                          theme: theme,
                          layout: layout,
                          hPad: hPad,
                          availableWidth: math.max(
                            0.0,
                            constraints.maxWidth - hPad * 2,
                          ),
                          exploreState: exploreState,
                          currentTrackId: currentTrackId,
                          isPlaying: isPlaying,
                          controller: controller,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    WidgetRef ref, {
    required VynThemeData theme,
    required VynLayoutClass layout,
    required double hPad,
    required double availableWidth,
    required ExploreUiState exploreState,
    required String? currentTrackId,
    required bool isPlaying,
    required ExploreController controller,
  }) {
    return switch (exploreState.status) {
      ExploreLoadStatus.loading => _ExploreLoadingState(
        key: const ValueKey<String>('explore-loading'),
        hPad: hPad,
      ),
      ExploreLoadStatus.error => _ExploreErrorState(
        key: const ValueKey<String>('explore-error'),
        hPad: hPad,
        message:
            exploreState.failure?.message ?? 'Unable to load Explore right now',
        onRetry: () => unawaited(controller.refresh()),
      ),
      ExploreLoadStatus.empty => _ExploreEmptyState(
        key: const ValueKey<String>('explore-empty'),
        hPad: hPad,
        hasMoodFilter: exploreState.activeMoodId != null,
        onClearFilter: () => unawaited(controller.clearMoodFilter()),
      ),
      ExploreLoadStatus.content => _ExploreContentBody(
        key: ValueKey<String>(
          'explore-content-${exploreState.feed!.activeCountryCode}-${exploreState.feed!.activeMoodId ?? 'all'}',
        ),
        feed: exploreState.feed!,
        hPad: hPad,
        availableWidth: availableWidth,
        layout: layout,
        currentTrackId: currentTrackId,
        isPlaying: isPlaying,
        onToggleMood: (moodId) => unawaited(controller.toggleMood(moodId)),
        onPlayChartTrack: (index) {
          final tracks = exploreState.feed!.charts
              .map((c) => c.track)
              .toList(growable: false);
          unawaited(
            ref
                .read(playbackActionsProvider.notifier)
                .playTrackList(tracks, startIndex: index),
          );
        },
        onTapAlbum: (album) {
          if (onOpenAlbum != null) {
            onOpenAlbum!(album.id);
          } else {
            final repo = ref.read(discoveryRepositoryProvider);
            final actions = ref.read(playbackActionsProvider.notifier);
            unawaited(_playAlbumFallback(repo, actions, album.id));
          }
        },
        onTapPlaylist: (playlist) {
          if (onOpenPlaylist != null) {
            onOpenPlaylist!(playlist.id);
          } else {
            final repo = ref.read(discoveryRepositoryProvider);
            final actions = ref.read(playbackActionsProvider.notifier);
            unawaited(_playPlaylistFallback(repo, actions, playlist.id));
          }
        },
      ),
    };
  }

  Future<void> _playAlbumFallback(
    DiscoveryRepository repo,
    PlaybackActionsController actions,
    String albumId,
  ) async {
    try {
      final detail = await repo.fetchAlbumDetail(albumId);
      if (detail != null && detail.tracks.isNotEmpty) {
        await actions.playTrackList(detail.tracks);
      }
    } catch (_) {
      // Errors are contained safely without throwing across an unmounted WidgetRef.
    }
  }

  Future<void> _playPlaylistFallback(
    DiscoveryRepository repo,
    PlaybackActionsController actions,
    String playlistId,
  ) async {
    try {
      final detail = await repo.fetchPlaylistDetail(playlistId);
      if (detail != null && detail.entries.isNotEmpty) {
        await actions.playTrackList(
          detail.entries.map((e) => e.track).toList(growable: false),
        );
      }
    } catch (_) {
      // Errors are contained safely without throwing across an unmounted WidgetRef.
    }
  }
}

class _ExploreCountryChip extends StatelessWidget {
  const _ExploreCountryChip({
    required this.country,
    required this.selected,
    required this.onTap,
  });

  final DiscoveryCountryEntity country;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final dur = VynMotion.resolveDuration(context, VynMotionTokens.chipToggle);
    final bg = selected ? theme.colors.accent : theme.colors.surfaceElevated;
    final fg = selected ? theme.colors.onAccent : theme.colors.textPrimary;

    return VynPressable(
      key: Key('explore-country-${country.code}'),
      selected: selected,
      semanticLabel: '${country.label} charts',
      borderRadius: 999.0,
      onPressed: onTap,
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: dur,
          curve: VynMotion.resolveCurve(context, VynCurves.standard),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999.0),
            border: Border.all(
              color: selected ? theme.colors.accent : theme.colors.divider,
              width: theme.highContrast ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                VynIcon.id(
                  VynIconId.check,
                  size: 14.0,
                  color: fg,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  country.label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.bodySmall.copyWith(
                    color: fg,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExploreContentBody extends StatelessWidget {
  const _ExploreContentBody({
    super.key,
    required this.feed,
    required this.hPad,
    required this.availableWidth,
    required this.layout,
    required this.currentTrackId,
    required this.isPlaying,
    required this.onToggleMood,
    required this.onPlayChartTrack,
    required this.onTapAlbum,
    required this.onTapPlaylist,
  });

  final ExploreFeedEntity feed;
  final double hPad;
  final double availableWidth;
  final VynLayoutClass layout;
  final String? currentTrackId;
  final bool isPlaying;
  final ValueChanged<String> onToggleMood;
  final ValueChanged<int> onPlayChartTrack;
  final ValueChanged<AlbumSummaryEntity> onTapAlbum;
  final ValueChanged<PlaylistSummaryEntity> onTapPlaylist;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final activeCountryLabel = feed.countries
        .where((c) => c.code == feed.activeCountryCode)
        .map((c) => c.label)
        .firstOrNull ??
        feed.activeCountryCode;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Moods & Genres section.
        if (feed.moods.isNotEmpty) ...[
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(hPad, 4, hPad, 10),
            child: Text(
              'Moods & genres',
              style: theme.typography.sectionTitle,
            ),
          ),
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(hPad, 0, hPad, 20),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final mood in feed.moods)
                  _MoodTile(
                    mood: mood,
                    maxWidth: math.min(availableWidth, 260.0),
                    selected: feed.activeMoodId == mood.id,
                    onTap: () => onToggleMood(mood.id),
                  ),
              ],
            ),
          ),
        ],

        // 2. Top Charts section for selected country.
        if (feed.charts.isNotEmpty) ...[
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(hPad, 0, hPad, 10),
            child: Row(
              children: [
                VynIcon.id(
                  VynIconId.crown,
                  variant: VynIconVariant.selected,
                  size: 18.0,
                  color: theme.colors.accent,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Top charts · $activeCountryLabel',
                    key: const Key('explore-charts-heading'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.sectionTitle,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(hPad, 0, hPad, 22),
            child: Column(
              children: [
                for (var i = 0; i < feed.charts.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _ChartTrackRow(
                      entry: feed.charts[i],
                      isCurrent: currentTrackId == feed.charts[i].track.id,
                      isPlaying:
                          currentTrackId == feed.charts[i].track.id &&
                          isPlaying,
                      onTap: () => onPlayChartTrack(i),
                    ),
                  ),
              ],
            ),
          ),
        ],

        // 3. New Releases horizontal rail.
        if (feed.newReleases.isNotEmpty) ...[
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(hPad, 0, hPad, 10),
            child: Text(
              'New releases',
              style: theme.typography.sectionTitle,
            ),
          ),
          SingleChildScrollView(
            key: const PageStorageKey<String>('explore-releases-rail'),
            scrollDirection: Axis.horizontal,
            padding: EdgeInsetsDirectional.fromSTEB(hPad, 0, hPad, 22),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < feed.newReleases.length; i++) ...[
                  if (i > 0) const SizedBox(width: 12),
                  _ReleaseAlbumCard(
                    album: feed.newReleases[i],
                    cardWidth: layout == VynLayoutClass.xCompact ? 148.0 : 172.0,
                    onTap: () => onTapAlbum(feed.newReleases[i]),
                  ),
                ],
              ],
            ),
          ),
        ],

        // 4. Featured Playlists section.
        if (feed.featuredPlaylists.isNotEmpty) ...[
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(hPad, 0, hPad, 10),
            child: Text(
              'Featured playlists',
              style: theme.typography.sectionTitle,
            ),
          ),
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(hPad, 0, hPad, 8),
            child: Column(
              children: [
                for (final pl in feed.featuredPlaylists)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _FeaturedPlaylistRow(
                      playlist: pl,
                      onTap: () => onTapPlaylist(pl),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _MoodTile extends StatelessWidget {
  const _MoodTile({
    required this.mood,
    required this.maxWidth,
    required this.selected,
    required this.onTap,
  });

  final DiscoveryMoodEntity mood;
  final double maxWidth;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final seed = Color(mood.accentArgb);
    final tileFill = selected
        ? theme.colors.accent.withValues(
            alpha: theme.highContrast ? 0.24 : 0.14,
          )
        : theme.colors.surfaceElevated;
    final effectiveTileBg = VynContrastUtils.alphaBlend(
      tileFill,
      theme.colors.background,
    );
    final textMinRatio = theme.highContrast ? 7.0 : 4.5;
    final accentStripe = VynContrastUtils.ensureContrast(
      theme.highContrast ? theme.colors.accent : seed,
      effectiveTileBg,
      minRatio: theme.highContrast ? 4.5 : 3.0,
    );
    final titleColor = selected
        ? VynContrastUtils.ensureContrast(
            theme.colors.accent,
            effectiveTileBg,
            minRatio: textMinRatio,
          )
        : VynContrastUtils.ensureContrast(
            theme.colors.textPrimary,
            effectiveTileBg,
            minRatio: textMinRatio,
          );
    final subtitleColor = VynContrastUtils.ensureContrast(
      theme.colors.textSecondary,
      effectiveTileBg,
      minRatio: textMinRatio,
    );

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: VynPressable(
        key: Key('explore-mood-${mood.id}'),
        selected: selected,
        semanticLabel: '${mood.title}, ${mood.subtitle}',
        borderRadius: 14.0,
        onPressed: onTap,
        child: ExcludeSemantics(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: tileFill,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? theme.colors.accent : theme.colors.divider,
                width: selected || theme.highContrast ? 1.5 : 1.0,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: accentStripe,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const SizedBox(width: 4, height: 22),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (selected) ...[
                              VynIcon.id(
                                VynIconId.check,
                                size: 14.0,
                                color: titleColor,
                                excludeFromSemantics: true,
                              ),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: Text(
                                mood.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.typography.songTitle.copyWith(
                                  fontSize: 14.5,
                                  color: titleColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          mood.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.artist.copyWith(
                            color: subtitleColor,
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
      ),
    );
  }
}

class _ChartTrackRow extends StatelessWidget {
  const _ChartTrackRow({
    required this.entry,
    required this.isCurrent,
    required this.isPlaying,
    required this.onTap,
  });

  final ChartEntryEntity entry;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final artistLine = entry.track.artists.map((a) => a.name).join(', ');
    final tileFill = isCurrent
        ? theme.colors.accent.withValues(
            alpha: theme.highContrast ? 0.22 : 0.12,
          )
        : theme.colors.surfaceElevated;
    final effectiveTileBg = VynContrastUtils.alphaBlend(
      tileFill,
      theme.colors.background,
    );
    final textMinRatio = theme.highContrast ? 7.0 : 4.5;
    final primaryFg = isCurrent
        ? VynContrastUtils.ensureContrast(
            theme.colors.accent,
            effectiveTileBg,
            minRatio: textMinRatio,
          )
        : VynContrastUtils.ensureContrast(
            theme.colors.textPrimary,
            effectiveTileBg,
            minRatio: textMinRatio,
          );
    final secondaryFg = VynContrastUtils.ensureContrast(
      theme.colors.textSecondary,
      effectiveTileBg,
      minRatio: textMinRatio,
    );
    final deltaText = entry.rankDelta > 0
        ? '+${entry.rankDelta}'
        : (entry.rankDelta < 0 ? '${entry.rankDelta}' : '•');
    final rawDeltaColor = entry.rankDelta > 0
        ? theme.colors.success
        : (entry.rankDelta < 0
              ? theme.colors.error
              : theme.colors.textSecondary);
    final deltaColor = VynContrastUtils.ensureContrast(
      rawDeltaColor,
      effectiveTileBg,
      minRatio: textMinRatio,
    );

    return VynPressable(
      key: Key('explore-chart-${entry.track.id}'),
      selected: isCurrent,
      semanticLabel:
          'Rank ${entry.rank}, ${entry.track.title}${artistLine.isNotEmpty ? ' by $artistLine' : ''}',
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
                  constraints: const BoxConstraints(minWidth: 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${entry.rank}',
                        maxLines: 1,
                        softWrap: false,
                        style: theme.typography.songTitle.copyWith(
                          color: primaryFg,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        deltaText,
                        maxLines: 1,
                        softWrap: false,
                        style: theme.typography.timestamp.copyWith(
                          color: deltaColor,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        entry.track.title,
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
                const SizedBox(width: 8),
                VynIcon.id(
                  isPlaying ? VynIconId.pause : VynIconId.play,
                  variant: isCurrent
                      ? VynIconVariant.filled
                      : VynIconVariant.outline,
                  size: 18.0,
                  color: isCurrent ? primaryFg : secondaryFg,
                  excludeFromSemantics: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReleaseAlbumCard extends StatelessWidget {
  const _ReleaseAlbumCard({
    required this.album,
    required this.cardWidth,
    required this.onTap,
  });

  final AlbumSummaryEntity album;
  final double cardWidth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final seed = Color(album.accentArgb);
    final tileBg = theme.highContrast
        ? theme.colors.surfaceElevated
        : Color.lerp(seed, theme.colors.surfaceElevated, 0.72)!;
    final badgeFg = VynContrastUtils.onColorFor(
      tileBg,
      highContrast: theme.highContrast,
    );

    return SizedBox(
      width: cardWidth,
      child: VynPressable(
        key: Key('explore-album-${album.id}'),
        semanticLabel: '${album.title} by ${album.artistName}, ${album.year}',
        borderRadius: 16.0,
        onPressed: onTap,
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: tileBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: theme.highContrast
                          ? theme.colors.textPrimary
                          : theme.colors.divider,
                      width: theme.highContrast ? 1.5 : 1.0,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        VynIcon.id(
                          VynIconId.disc3,
                          size: 26.0,
                          color: badgeFg,
                          excludeFromSemantics: true,
                        ),
                        Text(
                          '${album.year}',
                          maxLines: 1,
                          softWrap: false,
                          style: theme.typography.timestamp.copyWith(
                            color: badgeFg,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                album.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.songTitle.copyWith(fontSize: 14.5),
              ),
              Text(
                album.artistName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.artist,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeaturedPlaylistRow extends StatelessWidget {
  const _FeaturedPlaylistRow({
    required this.playlist,
    required this.onTap,
  });

  final PlaylistSummaryEntity playlist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return VynPressable(
      key: Key('explore-playlist-${playlist.id}'),
      semanticLabel:
          '${playlist.title}, ${playlist.curator}, ${playlist.trackCount} tracks',
      borderRadius: 14.0,
      onPressed: onTap,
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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                VynIcon.id(
                  VynIconId.listMusic,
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
                        playlist.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.songTitle.copyWith(
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        '${playlist.curator} · ${playlist.trackCount} tracks',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.artist,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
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
    );
  }
}

class _ExploreInlineErrorBanner extends StatelessWidget {
  const _ExploreInlineErrorBanner({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return DecoratedBox(
      key: const Key('explore-inline-error'),
      decoration: BoxDecoration(
        color: theme.colors.error.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colors.error,
          width: theme.highContrast ? 1.5 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.bodySmall.copyWith(
                  color: theme.colors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            VynPressable(
              key: const Key('explore-inline-retry'),
              semanticLabel: 'Retry loading explore',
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
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Text(
                      'Retry',
                      style: theme.typography.bodySmall.copyWith(
                        color: theme.colors.onAccent,
                        fontWeight: FontWeight.w600,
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

class _ExploreLoadingState extends StatelessWidget {
  const _ExploreLoadingState({super.key, required this.hPad});

  final double hPad;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 8),
      child: Column(
        key: const Key('explore-loading-state'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < 4; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const SizedBox(height: 58),
              ),
            ),
        ],
      ),
    );
  }
}

class _ExploreErrorState extends StatelessWidget {
  const _ExploreErrorState({
    super.key,
    required this.hPad,
    required this.message,
    required this.onRetry,
  });

  final double hPad;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 32),
      child: Column(
        key: const Key('explore-error-state'),
        children: [
          VynIcon.id(
            VynIconId.compass,
            size: 32.0,
            color: theme.colors.error,
            excludeFromSemantics: true,
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.typography.body,
          ),
          const SizedBox(height: 14),
          VynPressable(
            key: const Key('explore-retry-button'),
            semanticLabel: 'Retry explore',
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
                    horizontal: 20,
                    vertical: 10,
                  ),
                  child: Text(
                    'Retry',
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
    );
  }
}

class _ExploreEmptyState extends StatelessWidget {
  const _ExploreEmptyState({
    super.key,
    required this.hPad,
    required this.hasMoodFilter,
    required this.onClearFilter,
  });

  final double hPad;
  final bool hasMoodFilter;
  final VoidCallback onClearFilter;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 32),
      child: Column(
        key: const Key('explore-empty-state'),
        children: [
          VynIcon.id(
            VynIconId.compass,
            size: 32.0,
            color: theme.colors.textSecondary,
            excludeFromSemantics: true,
          ),
          const SizedBox(height: 10),
          Text(
            hasMoodFilter
                ? 'Nothing matches this mood filter'
                : 'No explore items available right now',
            textAlign: TextAlign.center,
            style: theme.typography.sectionTitle.copyWith(fontSize: 18),
          ),
          if (hasMoodFilter) ...[
            const SizedBox(height: 14),
            VynPressable(
              key: const Key('explore-clear-mood-button'),
              semanticLabel: 'Clear mood filter',
              borderRadius: 999.0,
              onPressed: onClearFilter,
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
                      'Show all moods',
                      style: theme.typography.songTitle.copyWith(
                        color: theme.colors.onAccent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
