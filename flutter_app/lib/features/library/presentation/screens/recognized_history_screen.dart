import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../controllers/device_library_controller.dart';
import '../providers/device_library_providers.dart';

/// Recognized History screen (`/library/recognized`) (`MIGRATION_PLAN.md` §9,
/// §10.4; `FEATURE_PARITY.md` Search / Recognized History row).
///
/// - Stores ONLY real recognition results; never fabricates dummy items when empty.
/// - Guaranteed zero overflow at `320×568 @ 2.0x` + High Contrast + long Vietnamese
///   titles; Close / Back button always remains tappable.
class RecognizedHistoryScreen extends ConsumerWidget {
  const RecognizedHistoryScreen({
    super.key,
    required this.onBack,
    this.onOpenRecognize,
  });

  final VoidCallback onBack;
  final VoidCallback? onOpenRecognize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(deviceLibraryControllerProvider);
    final controller = ref.read(deviceLibraryControllerProvider.notifier);
    final actions = ref.read(playbackActionsProvider.notifier);
    final parentTheme = VynTheme.of(context);
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('screen-recognized-history'),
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
                    // Close/Back is always pinned at top bar and tappable at 320px @ 2.0x.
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
                            key: const Key('recognized-close-btn'),
                            semanticLabel: 'Close recognized history',
                            borderRadius: 999,
                            onPressed: onBack,
                            child: VynIcon.id(
                              VynIconId.x,
                              size: 20,
                              color: theme.colors.textPrimary,
                              excludeFromSemantics: true,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Recognized History',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.sectionTitle,
                            ),
                          ),
                          if (onOpenRecognize != null)
                            VynPressable(
                              key: const Key('recognized-open-recognize-btn'),
                              semanticLabel: 'Recognize music with microphone',
                              borderRadius: 999,
                              onPressed: onOpenRecognize,
                              child: ExcludeSemantics(
                                child: VynIcon.id(
                                  VynIconId.micVocal,
                                  size: 20,
                                  color: theme.colors.accent,
                                  excludeFromSemantics: true,
                                ),
                              ),
                            ),
                          if (state.recognizedHistory.isNotEmpty)
                            VynPressable(
                              key: const Key('recognized-clear-all-btn'),
                              semanticLabel: 'Clear recognized history',
                              borderRadius: 999,
                              onPressed: controller.requestClearRecognized,
                              child: VynIcon.id(
                                VynIconId.trash2,
                                size: 20,
                                color: theme.colors.error,
                                excludeFromSemantics: true,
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
                        state: state,
                        controller: controller,
                        onPlayEntry: (index) {
                          final tracks = state.recognizedHistory
                              .map((e) => e.track)
                              .toList(growable: false);
                          unawaited(
                            actions.playTrackList(tracks, startIndex: index),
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
    required DeviceLibraryUiState state,
    required DeviceLibraryController controller,
    required ValueChanged<int> onPlayEntry,
  }) {
    final useVerticalHingeSplit = hinge.hasVerticalSplit &&
        hinge.leftPaneWidth >= 200.0 &&
        hinge.rightPaneWidth >= 200.0;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final infoPane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          VynGlassSurface(
            role: VynGlassRole.floatingControl,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${state.recognizedHistory.length} recognized track(s)',
                  style: theme.typography.songTitle.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Only verified results from microphone music recognition are stored here on your device.',
                  style: theme.typography.bodySmall,
                ),
              ],
            ),
          ),
          if (state.confirmClearRecognizedOpen) ...[
            const SizedBox(height: 10),
            VynGlassSurface(
              key: const Key('recognized-confirm-clear-panel'),
              role: VynGlassRole.sheet,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Clear recognized history?',
                    style: theme.typography.songTitle,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Removes saved recognition matches from this device.',
                    style: theme.typography.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      _RecPillBtn(
                        key: const Key('recognized-confirm-cancel'),
                        icon: VynIconId.x,
                        label: 'Cancel',
                        onPressed: controller.cancelClearRecognized,
                      ),
                      _RecPillBtn(
                        key: const Key('recognized-confirm-clear-submit'),
                        icon: VynIconId.trash2,
                        label: 'Clear history',
                        destructive: true,
                        onPressed: controller.confirmClearRecognized,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );

    final listPane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 24),
      child: _buildEntries(
        theme: theme,
        state: state,
        controller: controller,
        onPlayEntry: onPlayEntry,
      ),
    );

    if (useVerticalHingeSplit) {
      final startPane = SingleChildScrollView(child: infoPane);
      final endPane = SingleChildScrollView(child: listPane);
      final physicalLeft = isRtl ? endPane : startPane;
      final physicalRight = isRtl ? startPane : endPane;

      return Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
          SizedBox(
            key: const Key('recognized-hinge-spacer'),
            width: hinge.hingeWidth,
          ),
          SizedBox(width: hinge.rightPaneWidth, child: physicalRight),
        ],
      );
    }

    return SingleChildScrollView(
      key: const Key('recognized-scroll-view'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [infoPane, listPane],
      ),
    );
  }

  Widget _buildEntries({
    required VynThemeData theme,
    required DeviceLibraryUiState state,
    required DeviceLibraryController controller,
    required ValueChanged<int> onPlayEntry,
  }) {
    final colors = theme.colors;
    final items = state.recognizedHistory;

    if (items.isEmpty) {
      return DecoratedBox(
        key: const Key('recognized-empty-state'),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.divider),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              VynIcon.id(
                VynIconId.micVocal,
                size: 24,
                color: colors.accent,
                excludeFromSemantics: true,
              ),
              const SizedBox(height: 8),
              Text('No recognized songs yet', style: theme.typography.sectionTitle),
              const SizedBox(height: 4),
              Text(
                'When you recognize a song using the microphone, verified matches will be saved here automatically.',
                style: theme.typography.bodySmall,
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          DecoratedBox(
            key: Key('recognized-row-${items[i].id}'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: colors.divider,
                width: theme.highContrast ? 1.5 : 1.0,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    items[i].track.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.songTitle,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    items[i].track.artistLine,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.artist,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${items[i].sourceLabel} · ${items[i].confidencePercent}% match',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.caption.copyWith(
                      color: colors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _RecPillBtn(
                        key: Key('recognized-play-${items[i].id}'),
                        icon: VynIconId.play,
                        label: 'Play',
                        emphasized: true,
                        onPressed: () => onPlayEntry(i),
                      ),
                      _RecPillBtn(
                        key: Key('recognized-remove-${items[i].id}'),
                        icon: VynIconId.trash2,
                        label: 'Remove',
                        destructive: true,
                        onPressed: () =>
                            controller.removeRecognizedEntry(items[i].id),
                      ),
                    ],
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

class _RecPillBtn extends StatelessWidget {
  const _RecPillBtn({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.emphasized = false,
    this.destructive = false,
  });

  final VynIconId icon;
  final String label;
  final VoidCallback onPressed;
  final bool emphasized;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    return VynPressable(
      semanticLabel: label,
      borderRadius: 999,
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceElevated,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: destructive
                  ? colors.error
                  : (emphasized
                        ? (theme.highContrast
                              ? colors.textPrimary
                              : colors.accent)
                        : colors.divider),
              width: (emphasized || destructive || theme.highContrast)
                  ? 1.5
                  : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VynIcon.id(
                  icon,
                  size: 16,
                  color: destructive
                      ? colors.error
                      : (emphasized ? colors.accent : colors.textPrimary),
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.bodySmall.copyWith(
                      color: colors.textPrimary,
                      fontWeight: emphasized
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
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
