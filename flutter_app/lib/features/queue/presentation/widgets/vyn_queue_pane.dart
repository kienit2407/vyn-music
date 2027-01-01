import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../../player/domain/entities/playback_state.dart';
import '../../../player/presentation/controllers/playback_actions_controller.dart';

/// Interactive Up Next Queue pane (`MIGRATION_PLAN.md` §12, `impeccable` Operate mode).
///
/// - Uses occurrence-based identity (`jamOccurrenceId ?? '${item.trackId}#${item.index}'`)
///   so duplicate songs in a session remain independently addressable.
/// - Reorder Up/Down dispatches `reorderTrack(from, gap)` with `expectedRevision`
///   matching `vyn_core::queue::move_track` gap semantics (`index - 1` / `index + 2`).
/// - Remove dispatches `removeQueueItem(index)` and exposes a floating Liquid Glass
///   Undo banner — kept visible even when removing the last remaining track.
/// - Never watches `playbackPositionProvider`, so 10 Hz playback ticks never churn
///   queue rows.
class VynQueuePane extends ConsumerStatefulWidget {
  const VynQueuePane({
    super.key,
    this.showHeader = true,
  });

  final bool showHeader;

  @override
  ConsumerState<VynQueuePane> createState() => _VynQueuePaneState();
}

class _VynQueuePaneState extends ConsumerState<VynQueuePane> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _jumpToPlaying(int? currentIndex, int totalCount) {
    if (currentIndex == null || totalCount <= 0 || !_scrollController.hasClients) {
      return;
    }
    VynHaptics.selection();
    final max = _scrollController.position.maxScrollExtent;
    final frac = totalCount <= 1 ? 0.0 : currentIndex / (totalCount - 1);
    final target = (max * frac).clamp(0.0, max);
    _scrollController.jumpTo(target);
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final queue = ref.watch(queueProvider);
    final actionState = ref.watch(playbackActionsProvider);
    final catalogById = ref.watch(catalogItemsByIdProvider);
    final currentTrack = ref.watch(
      playbackProvider.select((p) => p.currentTrack),
    );
    final pendingUndo = actionState.pendingUndo;
    final failure = actionState.lastFailure;
    final currentArtists = currentTrack == null
        ? ''
        : currentTrack.artists.map((a) => a.name).join(', ');

    return Column(
      key: const Key('vyn-queue-pane'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showHeader) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  'Up next',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.sectionTitle.copyWith(fontSize: 18),
                ),
              ),
              if (queue.currentIndex != null && queue.items.length > 5) ...[
                const SizedBox(width: 6),
                VynPressable(
                  key: const Key('queue-go-to-playing'),
                  semanticLabel: 'Go to playing track',
                  borderRadius: 999,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  onPressed: () =>
                      _jumpToPlaying(queue.currentIndex, queue.items.length),
                  child: Text(
                    'Playing',
                    style: theme.typography.caption.copyWith(
                      color: theme.colors.accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Text(
                queue.items.length == 1
                    ? '1 track'
                    : '${queue.items.length} tracks',
                key: const Key('queue-track-count'),
                maxLines: 1,
                softWrap: false,
                style: theme.typography.timestamp,
              ),
            ],
          ),
          SizedBox(height: theme.spacing.sm),
        ],
        if (failure != null) ...[
          _QueueErrorBanner(
            message: failure.message,
            onDismiss: () =>
                ref.read(playbackActionsProvider.notifier).dismissFailure(),
          ),
          SizedBox(height: theme.spacing.sm),
        ],
        Expanded(
          child: queue.items.isEmpty
              ? _QueueEmptyState(theme: theme)
              : VynFastScroll(
                  controller: _scrollController,
                  child: ListView.separated(
                  key: const Key('queue-list-view'),
                  controller: _scrollController,
                  addAutomaticKeepAlives: false,
                  physics: const AlwaysScrollableScrollPhysics(),
                  // Upstream `#113`: include bottom safe-area + control clearance
                  // so half-screen Up Next always scrolls cleanly to the last track.
                  padding: EdgeInsets.only(
                    bottom:
                        theme.spacing.md +
                        MediaQuery.paddingOf(context).bottom +
                        (pendingUndo != null ? 88.0 : 56.0),
                  ),
                  itemCount: queue.items.length,
                  separatorBuilder: (_, _) => SizedBox(height: theme.spacing.xs),
                  itemBuilder: (context, index) {
                    final item = queue.items[index];
                    final isCurrent = queue.currentIndex == index;
                    final catalogItem = catalogById[item.trackId];
                    final catalogArtists = catalogItem == null
                        ? ''
                        : catalogItem.track.artists
                            .map((a) => a.name)
                            .join(', ');
                    final artistLabel =
                        (currentTrack != null &&
                                currentTrack.id == item.trackId &&
                                currentArtists.isNotEmpty)
                            ? currentArtists
                            : catalogArtists;
                    final occurrenceKey =
                        item.jamOccurrenceId ?? '${item.trackId}#${item.index}';

                    return _QueueRowTile(
                      key: ValueKey<String>(occurrenceKey),
                      itemKey: Key('queue-item-$index'),
                      index: index,
                      totalCount: queue.items.length,
                      item: item,
                      artistLabel: artistLabel,
                      isCurrent: isCurrent,
                      onMoveUp: index > 0
                          ? () => unawaited(
                              ref
                                  .read(playbackActionsProvider.notifier)
                                  .reorderTrack(from: index, gap: index - 1),
                            )
                          : null,
                      onMoveDown: index + 1 < queue.items.length
                          ? () => unawaited(
                              ref
                                  .read(playbackActionsProvider.notifier)
                                  .reorderTrack(from: index, gap: index + 2),
                            )
                          : null,
                      onRemove: () => unawaited(
                        ref
                            .read(playbackActionsProvider.notifier)
                            .removeQueueItem(index),
                      ),
                    );
                  },
                ),
                ),
        ),
        if (pendingUndo != null) ...[
          SizedBox(height: theme.spacing.xs),
          _QueueUndoBanner(
            record: pendingUndo,
            onUndo: () => unawaited(
              ref
                  .read(playbackActionsProvider.notifier)
                  .undoLastQueueRemoval(),
            ),
            onDismiss: () =>
                ref.read(playbackActionsProvider.notifier).dismissUndo(),
          ),
        ],
      ],
    );
  }
}

class _QueueRowTile extends StatelessWidget {
  const _QueueRowTile({
    super.key,
    required this.itemKey,
    required this.index,
    required this.totalCount,
    required this.item,
    required this.artistLabel,
    required this.isCurrent,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onRemove,
  });

  final Key itemKey;
  final int index;
  final int totalCount;
  final QueueItemEntity item;
  final String artistLabel;
  final bool isCurrent;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final bgColor = isCurrent
        ? theme.colors.accent.withValues(
            alpha: theme.highContrast ? 0.20 : 0.12,
          )
        : theme.colors.surfaceElevated;
    final borderColor = isCurrent
        ? theme.colors.accent.withValues(
            alpha: theme.highContrast ? 0.90 : 0.40,
          )
        : theme.colors.divider;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Stack actions cleanly on a second row when narrow (< 340px) so 3 platform
        // 44pt/48dp buttons never crush Vietnamese titles or overflow RenderFlex.
        final stackActions = constraints.maxWidth < 340.0;

        final leadingAndMeta = Row(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 24),
              child: Center(
                child: isCurrent
                    ? VynIcon.id(
                        VynIconId.play,
                        variant: VynIconVariant.filled,
                        size: 16.0,
                        color: theme.colors.accent,
                        excludeFromSemantics: true,
                      )
                    : Text(
                        '${index + 1}',
                        maxLines: 1,
                        softWrap: false,
                        style: theme.typography.timestamp,
                      ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.songTitle.copyWith(
                      fontSize: 14.5,
                      color: isCurrent
                          ? theme.colors.accent
                          : theme.colors.textPrimary,
                      fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                  if (artistLabel.isNotEmpty)
                    Text(
                      artistLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.caption,
                    ),
                ],
              ),
            ),
          ],
        );

        final actions = Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 2,
          children: [
            VynPressable(
              key: Key('queue-move-up-$index'),
              semanticLabel: 'Move ${item.title} up in queue',
              onPressed: onMoveUp,
              child: VynIcon.id(
                VynIconId.chevronUp,
                size: 18.0,
                enabled: onMoveUp != null,
                excludeFromSemantics: true,
              ),
            ),
            VynPressable(
              key: Key('queue-move-down-$index'),
              semanticLabel: 'Move ${item.title} down in queue',
              onPressed: onMoveDown,
              child: VynIcon.id(
                VynIconId.chevronDown,
                size: 18.0,
                enabled: onMoveDown != null,
                excludeFromSemantics: true,
              ),
            ),
            VynPressable(
              key: Key('queue-remove-$index'),
              semanticLabel: 'Remove ${item.title} from queue',
              onPressed: onRemove,
              child: VynIcon.id(
                VynIconId.listMinus,
                size: 18.0,
                color: theme.colors.textSecondary,
                excludeFromSemantics: true,
              ),
            ),
          ],
        );

        return Semantics(
          container: true,
          selected: isCurrent,
          label: isCurrent
              ? 'Now playing, item ${index + 1} of $totalCount: ${item.title}'
              : 'Queue item ${index + 1} of $totalCount: ${item.title}',
          child: DecoratedBox(
            key: itemKey,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: borderColor,
                width: theme.highContrast ? 1.5 : 1.0,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: stackActions
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        leadingAndMeta,
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: actions,
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: leadingAndMeta),
                        const SizedBox(width: 4),
                        actions,
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _QueueUndoBanner extends StatelessWidget {
  const _QueueUndoBanner({
    required this.record,
    required this.onUndo,
    required this.onDismiss,
  });

  final RemovedQueueRecord record;
  final VoidCallback onUndo;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return VynGlassSurface(
      key: const Key('queue-undo-banner'),
      role: VynGlassRole.networkBanner,
      borderRadius: BorderRadius.circular(16.0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 300.0;
          final label = Text(
            'Removed "${record.item.title}"',
            maxLines: compact ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: theme.typography.bodySmall.copyWith(
              color: theme.colors.textPrimary,
            ),
          );
          final controls = Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              VynPressable(
                key: const Key('queue-undo-button'),
                semanticLabel: 'Undo removing ${record.item.title}',
                borderRadius: 999.0,
                onPressed: onUndo,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colors.accent,
                    borderRadius: BorderRadius.circular(999.0),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Text(
                      'Undo',
                      maxLines: 1,
                      softWrap: false,
                      style: theme.typography.songTitle.copyWith(
                        fontSize: 13.5,
                        color: theme.colors.onAccent,
                      ),
                    ),
                  ),
                ),
              ),
              VynPressable(
                key: const Key('queue-undo-dismiss'),
                semanticLabel: 'Dismiss undo banner',
                onPressed: onDismiss,
                child: VynIcon.id(
                  VynIconId.x,
                  size: 16.0,
                  color: theme.colors.textSecondary,
                  excludeFromSemantics: true,
                ),
              ),
            ],
          );

          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                label,
                const SizedBox(height: 6),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: controls,
                ),
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: label),
              const SizedBox(width: 8),
              controls,
            ],
          );
        },
      ),
    );
  }
}

class _QueueErrorBanner extends StatelessWidget {
  const _QueueErrorBanner({
    required this.message,
    required this.onDismiss,
  });

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return DecoratedBox(
      key: const Key('queue-error-banner'),
      decoration: BoxDecoration(
        color: theme.colors.error.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colors.error,
          width: theme.highContrast ? 1.5 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                message,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.bodySmall.copyWith(
                  color: theme.colors.textPrimary,
                ),
              ),
            ),
            VynPressable(
              key: const Key('queue-error-dismiss'),
              semanticLabel: 'Dismiss queue error',
              onPressed: onDismiss,
              child: VynIcon.id(
                VynIconId.x,
                size: 16.0,
                color: theme.colors.textPrimary,
                excludeFromSemantics: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QueueEmptyState extends StatelessWidget {
  const _QueueEmptyState({required this.theme});

  final VynThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(theme.spacing.lg),
        child: Column(
          key: const Key('queue-empty-state'),
          mainAxisSize: MainAxisSize.min,
          children: [
            VynIcon.id(
              VynIconId.listMusic,
              size: 28.0,
              color: theme.colors.textSecondary,
              excludeFromSemantics: true,
            ),
            const SizedBox(height: 10),
            Text(
              'Queue is empty',
              textAlign: TextAlign.center,
              style: theme.typography.sectionTitle.copyWith(fontSize: 18),
            ),
            const SizedBox(height: 6),
            Text(
              'Play a track from Home to populate Up Next.',
              textAlign: TextAlign.center,
              style: theme.typography.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
