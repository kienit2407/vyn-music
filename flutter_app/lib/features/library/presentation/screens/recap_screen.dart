import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../domain/entities/device_library_entities.dart';
import '../controllers/device_library_controller.dart';
import '../providers/device_library_providers.dart';

/// Listening Recap screen (`/library/recap`) (`MIGRATION_PLAN.md` §9, §12 Phase 9;
/// `FEATURE_PARITY.md` Recap row).
///
/// - Computes all statistics strictly from real listening history (`listeningRecapProvider`).
/// - Renders a Vyn-authored geometric vinyl card preview using Vyn design tokens
///   only (zero third-party/external image scraping).
/// - Exports verifiable text summary & self-contained Vyn SVG card payload.
class RecapScreen extends ConsumerWidget {
  const RecapScreen({
    super.key,
    required this.onBack,
  });

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recap = ref.watch(listeningRecapProvider);
    final devState = ref.watch(deviceLibraryControllerProvider);
    final controller = ref.read(deviceLibraryControllerProvider.notifier);
    final actions = ref.read(playbackActionsProvider.notifier);
    final parentTheme = VynTheme.of(context);
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('screen-recap'),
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
                            key: const Key('recap-back-btn'),
                            semanticLabel: 'Back',
                            borderRadius: 999,
                            onPressed: onBack,
                            child: VynIcon.id(
                              VynIconId.chevronLeft,
                              size: 22,
                              color: theme.colors.textPrimary,
                              excludeFromSemantics: true,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Listening Recap',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.sectionTitle,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _buildBody(
                        context,
                        theme: theme,
                        hinge: hinge,
                        hPad: hPad,
                        recap: recap,
                        devState: devState,
                        controller: controller,
                        onPlayTopSongs: (startIndex) {
                          final tracks = recap.topSongs
                              .map((s) => s.track)
                              .toList(growable: false);
                          if (tracks.isNotEmpty) {
                            unawaited(
                              actions.playTrackList(
                                tracks,
                                startIndex: startIndex,
                              ),
                            );
                          }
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
    BuildContext context, {
    required VynThemeData theme,
    required VynHingeGeometry hinge,
    required double hPad,
    required ListeningRecapEntity recap,
    required DeviceLibraryUiState devState,
    required DeviceLibraryController controller,
    required ValueChanged<int> onPlayTopSongs,
  }) {
    final useVerticalHingeSplit = hinge.hasVerticalSplit &&
        hinge.leftPaneWidth >= 200.0 &&
        hinge.rightPaneWidth >= 200.0;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    if (!recap.hasData) {
      final emptyCard = SingleChildScrollView(
        padding: EdgeInsetsDirectional.fromSTEB(hPad, 12, hPad, 24),
        child: DecoratedBox(
          key: const Key('recap-empty-state'),
          decoration: BoxDecoration(
            color: theme.colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.colors.divider),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                VynIcon.id(
                  VynIconId.sparkles,
                  size: 24,
                  color: theme.colors.accent,
                  excludeFromSemantics: true,
                ),
                const SizedBox(height: 8),
                Text(
                  'Not enough listening history yet',
                  style: theme.typography.sectionTitle,
                ),
                const SizedBox(height: 4),
                Text(
                  'Play tracks on this device to build your real Listening Recap. Vyn never fabricates statistics.',
                  style: theme.typography.bodySmall,
                ),
              ],
            ),
          ),
        ),
      );

      if (useVerticalHingeSplit) {
        final physicalLeft = isRtl ? const SizedBox.shrink() : emptyCard;
        final physicalRight = isRtl ? emptyCard : const SizedBox.shrink();
        return Row(
          textDirection: TextDirection.ltr,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
            SizedBox(
              key: const Key('recap-hinge-spacer'),
              width: hinge.hingeWidth,
            ),
            SizedBox(width: hinge.rightPaneWidth, child: physicalRight),
          ],
        );
      }
      return emptyCard;
    }

    final previewCardPane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 8),
      child: _buildPreviewAndExport(
        theme: theme,
        isRtl: isRtl,
        recap: recap,
        devState: devState,
        controller: controller,
      ),
    );

    final rankingsPane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 24),
      child: _buildRankings(
        theme: theme,
        recap: recap,
        onPlayTopSongs: onPlayTopSongs,
      ),
    );

    if (useVerticalHingeSplit) {
      final startPane = SingleChildScrollView(child: previewCardPane);
      final endPane = SingleChildScrollView(child: rankingsPane);
      final physicalLeft = isRtl ? endPane : startPane;
      final physicalRight = isRtl ? startPane : endPane;

      return Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
          SizedBox(
            key: const Key('recap-hinge-spacer'),
            width: hinge.hingeWidth,
          ),
          SizedBox(width: hinge.rightPaneWidth, child: physicalRight),
        ],
      );
    }

    return SingleChildScrollView(
      key: const Key('recap-scroll-view'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [previewCardPane, rankingsPane],
      ),
    );
  }

  Widget _buildPreviewAndExport({
    required VynThemeData theme,
    required bool isRtl,
    required ListeningRecapEntity recap,
    required DeviceLibraryUiState devState,
    required DeviceLibraryController controller,
  }) {
    final colors = theme.colors;
    final totalMinutes = (recap.totalListenSeconds / 60).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Vyn-owned geometric vinyl preview card.
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: CustomPaint(
            key: const Key('recap-preview-card'),
            painter: _VynRecapCardPainter(
              surfaceColor: colors.surfaceElevated,
              accentColor: theme.highContrast
                  ? colors.textPrimary
                  : Color(recap.accentArgb),
              borderColor: colors.glassBorder,
              highContrast: theme.highContrast,
              isRtl: isRtl,
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    recap.periodLabel,
                    style: theme.typography.caption.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '$totalMinutes min listened',
                    style: theme.typography.pageTitle.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${recap.totalPlayCount} plays · ${recap.uniqueTracksCount} unique songs',
                    style: theme.typography.bodySmall.copyWith(
                      color: colors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (recap.topSongs.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Top song: ${recap.topSongs.first.track.title}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.songTitle,
                    ),
                  ],
                  if (recap.topArtists.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Top artist: ${recap.topArtists.first.artistName}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.artist,
                    ),
                  ],
                  const SizedBox(height: 12),
                  VynPressable(
                    key: const Key('recap-export-btn'),
                    semanticLabel: 'Export Recap card payload and summary',
                    borderRadius: 999,
                    onPressed: () {
                      controller.exportRecap(
                        recap: recap,
                        backgroundArgb: colors.background.toARGB32(),
                        surfaceArgb: colors.surfaceElevated.toARGB32(),
                        textArgb: colors.textPrimary.toARGB32(),
                        accentArgb: colors.accent.toARGB32(),
                      );
                    },
                    child: ExcludeSemantics(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: theme.highContrast
                                ? colors.textPrimary
                                : colors.accent,
                            width: 1.5,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              VynIcon.id(
                                VynIconId.copy,
                                size: 16,
                                color: colors.accent,
                                excludeFromSemantics: true,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Export Recap card',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.typography.bodySmall.copyWith(
                                    color: colors.textPrimary,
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
            ),
          ),
        ),
        if (devState.lastExportedRecap != null) ...[
          const SizedBox(height: 10),
          DecoratedBox(
            key: const Key('recap-exported-payload'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.accent),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Exported Vyn Recap Summary',
                    style: theme.typography.songTitle,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    devState.lastExportedRecap!.summaryText,
                    style: theme.typography.bodySmall.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Vyn vector card ready (${devState.lastExportedRecap!.vynCardSvg.length} chars SVG · local tokens only)',
                    style: theme.typography.caption.copyWith(
                      color: colors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRankings({
    required VynThemeData theme,
    required ListeningRecapEntity recap,
    required ValueChanged<int> onPlayTopSongs,
  }) {
    final colors = theme.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Top songs', style: theme.typography.sectionTitle),
        const SizedBox(height: 8),
        for (var i = 0; i < recap.topSongs.length; i++) ...[
          DecoratedBox(
            key: Key('recap-top-song-${recap.topSongs[i].track.id}'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.divider),
            ),
            child: VynPressable(
              semanticLabel:
                  'Rank ${recap.topSongs[i].rank}, ${recap.topSongs[i].track.title}, ${recap.topSongs[i].playCount} plays',
              borderRadius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              onPressed: () => onPlayTopSongs(i),
              child: ExcludeSemantics(
                child: Row(
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 28),
                      child: Text(
                        '#${recap.topSongs[i].rank}',
                        maxLines: 1,
                        softWrap: false,
                        style: theme.typography.timestamp.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            recap.topSongs[i].track.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.songTitle,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${recap.topSongs[i].track.artistLine} · ${recap.topSongs[i].playCount} plays',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.artist.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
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
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 12),
        Text('Top artists', style: theme.typography.sectionTitle),
        const SizedBox(height: 8),
        for (final artist in recap.topArtists) ...[
          DecoratedBox(
            key: Key('recap-top-artist-${artist.rank}'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.divider),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 28),
                    child: Text(
                      '#${artist.rank}',
                      maxLines: 1,
                      softWrap: false,
                      style: theme.typography.timestamp.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          artist.artistName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.songTitle,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${artist.playCount} plays · ${(artist.totalListenedSeconds / 60).round()} min',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.caption.copyWith(
                            color: colors.textSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _VynRecapCardPainter extends CustomPainter {
  const _VynRecapCardPainter({
    required this.surfaceColor,
    required this.accentColor,
    required this.borderColor,
    required this.highContrast,
    required this.isRtl,
  });

  final Color surfaceColor;
  final Color accentColor;
  final Color borderColor;
  final bool highContrast;
  final bool isRtl;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(20));

    final bgPaint = Paint()..color = surfaceColor;
    canvas.drawRRect(rrect, bgPaint);

    // Subtle concentric vinyl groove arcs anchored away from reading start edge.
    if (!highContrast) {
      final center = isRtl
          ? const Offset(28, 36)
          : Offset(size.width - 28, 36);
      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = accentColor.withValues(alpha: 0.22);
      for (final r in const [28.0, 52.0, 76.0]) {
        canvas.drawCircle(center, r, ringPaint);
      }
      final hubPaint = Paint()..color = accentColor.withValues(alpha: 0.16);
      canvas.drawCircle(center, 14.0, hubPaint);
    }

    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = highContrast ? 2.0 : 1.0
      ..color = highContrast ? accentColor : borderColor;
    canvas.drawRRect(rrect.deflate(0.75), borderPaint);
  }

  @override
  bool shouldRepaint(covariant _VynRecapCardPainter oldDelegate) =>
      oldDelegate.surfaceColor != surfaceColor ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.highContrast != highContrast ||
      oldDelegate.isRtl != isRtl;
}
