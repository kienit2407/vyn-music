import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/design_system.dart';
import '../../domain/entities/transfer_entities.dart';
import '../controllers/transfer_controller.dart';
import '../providers/transfer_providers.dart';

/// Playlist Transfer screen (`Page::Transfer`, `/transfer`, `vyn://transfer`)
/// (`MIGRATION_PLAN.md` §9, §12 Phase 12; `FEATURE_PARITY.md` `Page::Transfer`).
///
/// - Gated by OAuth/entitlement: renders honest `denied`, `unconfigured`, and
///   `unavailable` states without scraping or fake transfers.
/// - Requires explicit source/destination selection and pre-transfer comparison
///   before copying tracks; reports per-item progress and failures honestly.
/// - Zero `playbackPositionProvider` subscription (0 rebuilds under 10 Hz ticks).
/// - Responsive down to `320×568 @ 2.0x` + High Contrast + long Vietnamese +
///   RTL + Reduce Motion + foldable vertical hinge.
class TransferScreen extends ConsumerStatefulWidget {
  const TransferScreen({
    super.key,
    required this.onBack,
  });

  final VoidCallback onBack;

  @override
  ConsumerState<TransferScreen> createState() => _TransferScreenState();
}

class _TransferScreenState extends ConsumerState<TransferScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(transferControllerProvider.notifier).loadEndpoints());
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(transferControllerProvider);
    final controller = ref.read(transferControllerProvider.notifier);
    final parentTheme = VynTheme.of(context);
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('screen-transfer'),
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
                            key: const Key('transfer-back-btn'),
                            semanticLabel: 'Close playlist transfer',
                            borderRadius: 999,
                            onPressed: widget.onBack,
                            child: ExcludeSemantics(
                              child: VynIcon.id(
                                VynIconId.x,
                                size: 20,
                                color: theme.colors.textPrimary,
                                excludeFromSemantics: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          VynIcon.id(
                            VynIconId.upload,
                            size: 20,
                            color: theme.colors.accent,
                            excludeFromSemantics: true,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Playlist Transfer',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.sectionTitle,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, bodyConstraints) {
                          final topBarHeight =
                              (constraints.maxHeight -
                                      bodyConstraints.maxHeight)
                                  .clamp(0.0, constraints.maxHeight);
                          final bodyHinge = VynHingeGeometry.fromContext(
                            context,
                            bodyConstraints,
                            containerOrigin: Offset(
                              safeOrigin.dx,
                              safeOrigin.dy + topBarHeight,
                            ),
                          );
                          return _buildBody(
                            context,
                            theme: theme,
                            hinge: bodyHinge,
                            hPad: hPad,
                            state: state,
                            controller: controller,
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
    BuildContext context, {
    required VynThemeData theme,
    required VynHingeGeometry hinge,
    required double hPad,
    required TransferUiState state,
    required TransferController controller,
  }) {
    final useVerticalHingeSplit =
        hinge.hasVerticalSplit &&
        hinge.leftPaneWidth >= 200.0 &&
        hinge.rightPaneWidth >= 200.0;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final configPane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 12),
      child: _buildConfigPane(theme, state, controller),
    );

    final diffPane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 24),
      child: _buildComparisonAndProgressPane(theme, state, controller),
    );

    if (useVerticalHingeSplit) {
      final startPane = SingleChildScrollView(child: configPane);
      final endPane = SingleChildScrollView(child: diffPane);
      final physicalLeft = isRtl ? endPane : startPane;
      final physicalRight = isRtl ? startPane : endPane;

      return Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
          SizedBox(
            key: const Key('transfer-hinge-spacer'),
            width: hinge.hingeWidth,
          ),
          SizedBox(width: hinge.rightPaneWidth, child: physicalRight),
        ],
      );
    }

    if (hinge.hasHorizontalSplit &&
        hinge.topPaneHeight >= 140.0 &&
        hinge.bottomPaneHeight >= 140.0) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: hinge.topPaneHeight,
            child: SingleChildScrollView(child: configPane),
          ),
          SizedBox(
            key: const Key('transfer-horizontal-hinge-spacer'),
            height: hinge.horizontalHingeHeight,
          ),
          SizedBox(
            height: hinge.bottomPaneHeight,
            child: SingleChildScrollView(child: diffPane),
          ),
        ],
      );
    }

    return SingleChildScrollView(
      key: const Key('transfer-scroll-view'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [configPane, diffPane],
      ),
    );
  }

  Widget _buildConfigPane(
    VynThemeData theme,
    TransferUiState state,
    TransferController controller,
  ) {
    final colors = theme.colors;
    final isGated =
        state.phase == TransferPhase.denied ||
        state.phase == TransferPhase.unconfigured ||
        state.phase == TransferPhase.unavailable;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.errorMessage != null) ...[
          DecoratedBox(
            key: const Key('transfer-error-banner'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: colors.error,
                width: theme.highContrast ? 1.5 : 1.0,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                state.errorMessage!,
                style: theme.typography.bodySmall.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ] else if (state.statusMessage != null) ...[
          DecoratedBox(
            key: const Key('transfer-status-banner'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.divider),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                state.statusMessage!,
                style: theme.typography.bodySmall.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],

        if (isGated)
          DecoratedBox(
            key: const Key('transfer-entitlement-gate'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.divider),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    switch (state.phase) {
                      TransferPhase.denied => 'Playlist Transfer access denied',
                      TransferPhase.unavailable =>
                        'Playlist Transfer unavailable',
                      _ => 'Playlist Transfer not configured',
                    },
                    style: theme.typography.songTitle,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Connect authorized OAuth source and destination services before comparing or transferring playlists. Vyn never scrapes accounts or transfers automatically.',
                    style: theme.typography.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          VynGlassSurface(
            role: VynGlassRole.floatingControl,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Source playlist', style: theme.typography.songTitle),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final ep in state.endpoints)
                      for (final pl in ep.playlists)
                        _TransferChip(
                          key: Key('transfer-src-${ep.id}-${pl.id}'),
                          label: '${ep.name}: ${pl.title} (${pl.trackCount})',
                          selected:
                              state.sourceEndpointId == ep.id &&
                              state.sourcePlaylistId == pl.id,
                          onPressed: () => controller.selectSource(ep.id, pl.id),
                        ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('Destination playlist', style: theme.typography.songTitle),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final ep in state.endpoints)
                      for (final pl in ep.playlists)
                        _TransferChip(
                          key: Key('transfer-dst-${ep.id}-${pl.id}'),
                          label: '${ep.name}: ${pl.title} (${pl.trackCount})',
                          selected:
                              state.destinationEndpointId == ep.id &&
                              state.destinationPlaylistId == pl.id,
                          onPressed: () =>
                              controller.selectDestination(ep.id, pl.id),
                        ),
                  ],
                ),
                const SizedBox(height: 12),
                _TransferChip(
                  key: const Key('transfer-compare-btn'),
                  label: state.phase == TransferPhase.comparing
                      ? 'Comparing playlists…'
                      : 'Compare playlists',
                  selected: true,
                  onPressed: state.phase == TransferPhase.comparing
                      ? null
                      : () => unawaited(controller.compareSelected()),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildComparisonAndProgressPane(
    VynThemeData theme,
    TransferUiState state,
    TransferController controller,
  ) {
    final colors = theme.colors;
    final comp = state.comparison;
    if (comp == null) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          key: const Key('transfer-comparison-summary'),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: theme.highContrast ? colors.textPrimary : colors.accent,
              width: 1.5,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Comparison preview', style: theme.typography.songTitle),
                const SizedBox(height: 4),
                Text(
                  'To copy: ${comp.toCopyCount} · Already present: ${comp.existingCount} · Unmatched: ${comp.unmatchedCount}',
                  style: theme.typography.caption.copyWith(
                    color: colors.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 10),
                _TransferChip(
                  key: const Key('transfer-start-btn'),
                  label: state.phase == TransferPhase.transferring
                      ? 'Transferring (${state.completedCount}/${comp.toCopyCount})…'
                      : 'Start transfer (${comp.toCopyCount} track(s))',
                  selected: true,
                  onPressed:
                      (state.phase == TransferPhase.transferring ||
                          comp.toCopyCount == 0)
                      ? null
                      : () => unawaited(controller.startTransfer()),
                ),
              ],
            ),
          ),
        ),
        if (state.outcomes.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Transfer results (${state.completedCount} succeeded, ${state.failedCount} failed)',
            key: const Key('transfer-results-heading'),
            style: theme.typography.songTitle.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 6),
          for (final outcome in state.outcomes) ...[
            DecoratedBox(
              key: Key('transfer-outcome-${outcome.track.id}'),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: outcome.status == TransferItemOutcomeStatus.failed
                      ? colors.error
                      : colors.divider,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      outcome.track.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.bodySmall.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      outcome.errorMessage != null
                          ? '${outcome.status.name}: ${outcome.errorMessage}'
                          : outcome.status.name,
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
            const SizedBox(height: 6),
          ],
        ],
      ],
    );
  }
}

class _TransferChip extends StatelessWidget {
  const _TransferChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    return VynPressable(
      selected: selected,
      semanticLabel: label,
      borderRadius: 999,
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? colors.surfaceElevated : colors.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? (theme.highContrast ? colors.textPrimary : colors.accent)
                  : colors.divider,
              width: (selected || theme.highContrast) ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.caption.copyWith(
                color: colors.textPrimary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
