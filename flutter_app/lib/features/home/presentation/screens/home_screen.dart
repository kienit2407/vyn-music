import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../app/router/app_router.dart';
import '../../../../design_system/design_system.dart';
import '../../../player/domain/entities/playback_state.dart';
import '../../domain/entities/home_feed.dart';
import '../controllers/home_controller.dart';

/// Discovery-first Vyn Home screen (`MIGRATION_PLAN.md` §7.3, §8.4, §12 Phase 7).
///
/// Design craft (`frontend-design` + `impeccable` Operate mode):
/// - Stable header (`Home` + Refresh & Settings) that never pulses on chip switches.
/// - Animated mood chips (`VynMotionTokens.chipToggle`, 190ms) with non-color-only
///   selected checkmark + pill contrast.
/// - Crossfaded content/loading/empty/error states (`VynMotionTokens.contentCrossfade`,
///   240ms; instant under Reduce Motion) plus inline post-cache error/retry banner.
/// - Horizontal `Listen again` artwork rail with `PageStorageKey` scroll preservation
///   and contrast-calibrated vinyl artwork surfaces safe on Light & Dark modes.
/// - Vertical `Quick picks` list with accessible 44pt/48dp targets that wrap cleanly
///   at 2.0x text scale and long Vietnamese titles.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final homeState = ref.watch(homeControllerProvider);
    final currentTrackId = ref.watch(
      playbackProvider.select((p) => p.currentTrack?.id),
    );
    final isPlaying = ref.watch(
      playbackProvider.select((p) => p.status == PlaybackStatus.playing),
    );
    final controller = ref.read(homeControllerProvider.notifier);

    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = VynLayoutClass.fromWidth(constraints.maxWidth);
        final hPad = layout.horizontalPadding;
        final animDur = VynMotion.resolveDuration(
          context,
          VynMotionTokens.contentCrossfade,
        );
        final curve = VynMotion.resolveCurve(context, VynCurves.standard);

        return ColoredBox(
          color: theme.colors.background,
          child: CustomScrollView(
            key: const PageStorageKey<String>('home-scroll-view'),
            slivers: [
              // Stable header — does not pulse when chips or shelves update.
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(hPad, 16, hPad, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Home',
                          key: const Key('tab-home'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.pageTitle,
                        ),
                      ),
                      VynPressable(
                        key: const Key('home-refresh-button'),
                        semanticLabel: 'Refresh home',
                        borderRadius: 999.0,
                        onPressed: () => unawaited(controller.refresh()),
                        child: VynIcon.id(
                          VynIconId.history,
                          size: 20.0,
                          color: homeState.isRefreshing
                              ? theme.colors.accent
                              : theme.colors.textSecondary,
                          excludeFromSemantics: true,
                        ),
                      ),
                      const SizedBox(width: 4),
                      VynPressable(
                        key: const Key('home-settings-button'),
                        semanticLabel: 'Open settings',
                        borderRadius: 999.0,
                        onPressed: () =>
                            unawaited(GoRouter.of(context).push(AppRoutes.settings)),
                        child: VynIcon.id(
                          VynIconId.settings,
                          size: 22.0,
                          color: theme.colors.textPrimary,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Glass offline banner pushes layout cleanly without overlaying controls.
              SliverToBoxAdapter(
                child: AnimatedSize(
                  duration: animDur,
                  curve: curve,
                  alignment: Alignment.topCenter,
                  child: homeState.isOffline
                      ? Padding(
                          padding: EdgeInsetsDirectional.fromSTEB(
                            hPad,
                            0,
                            hPad,
                            12,
                          ),
                          child: VynGlassSurface(
                            key: const Key('home-offline-banner'),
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
                                    'Offline mode — showing saved local tracks',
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
              ),

              // Post-cache inline failure banner (never swallows chip/refresh failures).
              SliverToBoxAdapter(
                child: AnimatedSize(
                  duration: animDur,
                  curve: curve,
                  alignment: Alignment.topCenter,
                  child: homeState.status == HomeLoadStatus.content &&
                          homeState.failure != null
                      ? Padding(
                          padding: EdgeInsetsDirectional.fromSTEB(
                            hPad,
                            0,
                            hPad,
                            12,
                          ),
                          child: DecoratedBox(
                            key: const Key('home-inline-error-banner'),
                            decoration: BoxDecoration(
                              color: theme.colors.surfaceElevated,
                              borderRadius: BorderRadius.circular(
                                theme.radii.card.clamp(10.0, 16.0),
                              ),
                              border: Border.all(color: theme.colors.error),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      homeState.failure!.message,
                                      style: theme.typography.bodySmall
                                          .copyWith(
                                            color: theme.colors.textPrimary,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  VynPressable(
                                    key: const Key('home-inline-retry-button'),
                                    semanticLabel: 'Retry loading home',
                                    borderRadius: 999.0,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    onPressed: () =>
                                        unawaited(controller.refresh()),
                                    child: Text(
                                      'Retry',
                                      style: theme.typography.bodySmall
                                          .copyWith(
                                            color: theme.colors.accent,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),

              // Horizontal mood filter chips (symmetric horizontal padding).
              if (homeState.feed.chips.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(horizontal: hPad),
                      child: Row(
                        children: [
                          for (var i = 0; i < homeState.feed.chips.length; i++) ...[
                            _HomeMoodChip(
                              chip: homeState.feed.chips[i],
                              selected:
                                  homeState.selectedChipId ==
                                  homeState.feed.chips[i].id,
                              onTap: () => unawaited(
                                controller.toggleChip(homeState.feed.chips[i].id),
                              ),
                            ),
                            if (i < homeState.feed.chips.length - 1)
                              const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),

              // Crossfaded Home body (`MOTION_SPEC.md` 200-280ms; instant under Reduce Motion).
              SliverToBoxAdapter(
                child: AnimatedSwitcher(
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
                  child: KeyedSubtree(
                    key: ValueKey<(HomeLoadStatus, String?)>((
                      homeState.status,
                      homeState.feed.activeChipId,
                    )),
                    child: _buildBodyContent(
                      context: context,
                      ref: ref,
                      theme: theme,
                      homeState: homeState,
                      hPad: hPad,
                      layout: layout,
                      currentTrackId: currentTrackId,
                      isPlaying: isPlaying,
                    ),
                  ),
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBodyContent({
    required BuildContext context,
    required WidgetRef ref,
    required VynThemeData theme,
    required HomeState homeState,
    required double hPad,
    required VynLayoutClass layout,
    required String? currentTrackId,
    required bool isPlaying,
  }) {
    switch (homeState.status) {
      case HomeLoadStatus.initialLoading:
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: hPad),
          child: Column(
            key: const Key('home-loading-skeleton'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < 4; i++) ...[
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colors.surface,
                    borderRadius: BorderRadius.circular(
                      theme.radii.card.clamp(8.0, 16.0),
                    ),
                  ),
                  child: const SizedBox(height: 60, width: double.infinity),
                ),
                const SizedBox(height: 10),
              ],
            ],
          ),
        );

      case HomeLoadStatus.error:
        return Padding(
          padding: EdgeInsets.all(hPad),
          child: DecoratedBox(
            key: const Key('home-error-panel'),
            decoration: BoxDecoration(
              color: theme.colors.surface,
              borderRadius: BorderRadius.circular(
                theme.radii.panel.clamp(12.0, 20.0),
              ),
              border: Border.all(color: theme.colors.divider),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Could not load shelves',
                    style: theme.typography.sectionTitle.copyWith(fontSize: 18),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    homeState.failure?.message ??
                        'Check local storage or retry.',
                    style: theme.typography.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  VynPressable(
                    key: const Key('home-retry-button'),
                    semanticLabel: 'Retry loading home',
                    borderRadius: 999.0,
                    onPressed: () => unawaited(
                      ref.read(homeControllerProvider.notifier).refresh(),
                    ),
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
                          'Retry',
                          style: theme.typography.songTitle.copyWith(
                            color: theme.colors.onAccent,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

      case HomeLoadStatus.empty:
        return Padding(
          padding: EdgeInsets.all(hPad),
          child: Column(
            key: const Key('home-empty-state'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'No tracks match this mood',
                style: theme.typography.sectionTitle.copyWith(fontSize: 19),
              ),
              const SizedBox(height: 6),
              Text(
                'Clear the active filter to browse all available local sessions.',
                style: theme.typography.bodySmall,
              ),
              if (homeState.selectedChipId != null) ...[
                const SizedBox(height: 14),
                VynPressable(
                  key: const Key('home-clear-filter-button'),
                  semanticLabel: 'Show all tracks',
                  borderRadius: 999.0,
                  onPressed: () => unawaited(
                    ref
                        .read(homeControllerProvider.notifier)
                        .load(moodChipId: null),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colors.surfaceElevated,
                      borderRadius: BorderRadius.circular(999.0),
                      border: Border.all(color: theme.colors.divider),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Text(
                        'Show all tracks',
                        style: theme.typography.songTitle,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );

      case HomeLoadStatus.content:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final shelf in homeState.feed.shelves)
              if (shelf.items.isNotEmpty) ...[
                Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(hPad, 12, hPad, 10),
                  child: Text(
                    shelf.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.sectionTitle,
                  ),
                ),
                if (shelf.layout == HomeShelfLayout.horizontalCovers)
                  SingleChildScrollView(
                    key: PageStorageKey<String>('home-rail-${shelf.id}'),
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: hPad),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < shelf.items.length; i++) ...[
                          _HomeCoverCard(
                            item: shelf.items[i],
                            width: layout == VynLayoutClass.xCompact
                                ? 136.0
                                : (layout.isTablet ? 168.0 : 152.0),
                            isCurrent:
                                shelf.items[i].track.id == currentTrackId,
                            isPlaying:
                                shelf.items[i].track.id == currentTrackId &&
                                isPlaying,
                            onTap: () => _playShelfFrom(ref, shelf, i),
                          ),
                          if (i < shelf.items.length - 1)
                            const SizedBox(width: 12),
                        ],
                      ],
                    ),
                  )
                else
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: hPad),
                    child: Column(
                      children: [
                        for (var i = 0; i < shelf.items.length; i++) ...[
                          _HomeTrackRow(
                            item: shelf.items[i],
                            isCurrent:
                                shelf.items[i].track.id == currentTrackId,
                            isPlaying:
                                shelf.items[i].track.id == currentTrackId &&
                                isPlaying,
                            onTap: () => _playShelfFrom(ref, shelf, i),
                          ),
                          if (i < shelf.items.length - 1)
                            const SizedBox(height: 6),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
              ],
          ],
        );
    }
  }

  void _playShelfFrom(WidgetRef ref, HomeShelfEntity shelf, int startIndex) {
    final tracks = [for (final item in shelf.items) item.track];
    // Artwork accent updates strictly when the single Rust owner confirms playback.
    unawaited(
      ref
          .read(playbackActionsProvider.notifier)
          .playTrackList(tracks, startIndex: startIndex),
    );
  }
}

class _HomeMoodChip extends StatelessWidget {
  const _HomeMoodChip({
    required this.chip,
    required this.selected,
    required this.onTap,
  });

  final HomeMoodChipEntity chip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final radius = theme.radii.chip.clamp(10.0, 999.0);
    final duration = VynMotion.resolveDuration(
      context,
      VynMotionTokens.chipToggle,
    );
    final curve = VynMotion.resolveCurve(context, VynCurves.standard);

    return VynPressable(
      key: Key('home-chip-${chip.id}'),
      semanticLabel: chip.label,
      selected: selected,
      borderRadius: radius,
      onPressed: onTap,
      child: AnimatedContainer(
        duration: duration,
        curve: curve,
        decoration: BoxDecoration(
          color: selected ? theme.colors.accent : theme.colors.surface,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: selected ? theme.colors.accent : theme.colors.divider,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              VynIcon.id(
                VynIconId.check,
                size: 14.0,
                color: theme.colors.onAccent,
                excludeFromSemantics: true,
              ),
              const SizedBox(width: 6),
            ],
            Text(
              chip.label,
              maxLines: 1,
              softWrap: false,
              style: theme.typography.bodySmall.copyWith(
                color: selected
                    ? theme.colors.onAccent
                    : theme.colors.textPrimary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Computes a contrast-safe dark-grounded vinyl artwork gradient + calibrated ink
/// that stays crisp (`>= 4.5:1` / `>= 7.0:1`) on both Light and Dark themes.
(Color top, Color bottom, Color ink) _artworkTileColors(
  Color seedColor, {
  required bool highContrast,
}) {
  final top = Color.lerp(seedColor, const Color(0xFF16131C), 0.48)!;
  final bottom = Color.lerp(seedColor, const Color(0xFF0A080E), 0.80)!;
  final mid = Color.lerp(top, bottom, 0.5)!;
  final ink = VynContrastUtils.onColorFor(mid, highContrast: highContrast);
  return (top, bottom, ink);
}

class _HomeCoverCard extends StatelessWidget {
  const _HomeCoverCard({
    required this.item,
    required this.width,
    required this.isCurrent,
    required this.isPlaying,
    required this.onTap,
  });

  final HomeTrackItemEntity item;
  final double width;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final coverRadius = theme.radii.cover.clamp(8.0, 20.0);
    final (top, bottom, ink) = _artworkTileColors(
      Color(item.accentArgb),
      highContrast: theme.highContrast,
    );

    return SizedBox(
      width: width,
      child: VynPressable(
        key: Key('home-card-${item.track.id}'),
        semanticLabel: 'Play ${item.track.title} by ${item.track.artistLine}',
        selected: isCurrent,
        borderRadius: coverRadius,
        onPressed: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1.0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(coverRadius),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [top, bottom],
                  ),
                  border: Border.all(
                    color: isCurrent
                        ? theme.colors.accent
                        : theme.colors.glassBorder,
                    width: isCurrent ? 1.5 : 1.0,
                  ),
                ),
                child: Stack(
                  children: [
                    Center(
                      child: VynIcon.id(
                        VynIconId.disc3,
                        size: 32.0,
                        color: ink,
                        excludeFromSemantics: true,
                      ),
                    ),
                    PositionedDirectional(
                      end: 10,
                      bottom: 10,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? theme.colors.accent
                              : const Color(0xE00C0A0E),
                          borderRadius: BorderRadius.circular(999.0),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(7),
                          child: VynIcon.id(
                            isPlaying ? VynIconId.pause : VynIconId.play,
                            variant: VynIconVariant.filled,
                            size: 16.0,
                            color: isCurrent
                                ? theme.colors.onAccent
                                : const Color(0xFFFFFFFF),
                            excludeFromSemantics: true,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              item.track.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.songTitle.copyWith(
                color: isCurrent
                    ? theme.colors.accent
                    : theme.colors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              item.track.artistLine,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.artist,
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeTrackRow extends StatelessWidget {
  const _HomeTrackRow({
    required this.item,
    required this.isCurrent,
    required this.isPlaying,
    required this.onTap,
  });

  final HomeTrackItemEntity item;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final (top, bottom, ink) = _artworkTileColors(
      Color(item.accentArgb),
      highContrast: theme.highContrast,
    );
    final rowRadius = theme.radii.card.clamp(8.0, 14.0);

    return VynPressable(
      key: Key('home-track-${item.track.id}'),
      semanticLabel: 'Play ${item.track.title} by ${item.track.artistLine}',
      selected: isCurrent,
      borderRadius: rowRadius,
      onPressed: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isCurrent ? theme.colors.accentMuted : theme.colors.surface,
          borderRadius: BorderRadius.circular(rowRadius),
          border: Border.all(
            color: isCurrent ? theme.colors.accent : theme.colors.divider,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(
                    theme.radii.thumb.clamp(6.0, 10.0),
                  ),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [top, bottom],
                  ),
                ),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: VynIcon.id(
                      isPlaying ? VynIconId.pause : VynIconId.music,
                      variant: isCurrent
                          ? VynIconVariant.filled
                          : VynIconVariant.outline,
                      size: 18.0,
                      color: ink,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.track.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.songTitle.copyWith(
                        color: isCurrent
                            ? theme.colors.accent
                            : theme.colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.track.artistLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.artist,
                    ),
                  ],
                ),
              ),
              if (item.track.durationSeconds != null) ...[
                const SizedBox(width: 8),
                Text(
                  _formatDurationSeconds(item.track.durationSeconds!),
                  style: theme.typography.timestamp,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

String _formatDurationSeconds(int totalSeconds) {
  final clamped = totalSeconds < 0 ? 0 : totalSeconds;
  final mins = clamped ~/ 60;
  final secs = clamped % 60;
  return '$mins:${secs.toString().padLeft(2, '0')}';
}
