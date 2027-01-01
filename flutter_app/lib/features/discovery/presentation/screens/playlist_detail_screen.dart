import 'dart:async';

import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../../downloads/presentation/providers/downloads_providers.dart';
import '../../../player/domain/entities/playback_state.dart';
import '../../../player/presentation/controllers/playback_actions_controller.dart';
import '../../domain/entities/discovery_entities.dart';
import '../controllers/playlist_detail_controller.dart';

/// Playlist detail screen (`MIGRATION_PLAN.md` §9, §12 Phase 8; `FEATURE_PARITY.md`).
///
/// Features:
/// - Find within playlist (`autofocus: false`, clear button always tappable).
/// - Sort chips (`Custom`, `Title A–Z`, `Duration`).
/// - Occurrence-based multi-select mode: tapping a track toggles selection and
///   **NEVER auto-plays** (`FEATURE_PARITY.md`: "selection never plays").
/// - Occurrence-based reorder Up/Down and removal + floating Liquid Glass Undo
///   banner (remains reachable even if the last track is removed).
/// - Explicit refusal notice when attempting unauthorized edits on read-only
///   playlists (never mutates state silently).
class PlaylistDetailScreen extends ConsumerStatefulWidget {
  const PlaylistDetailScreen({
    super.key,
    required this.playlistId,
    required this.onBack,
  });

  final String playlistId;
  final VoidCallback onBack;

  @override
  ConsumerState<PlaylistDetailScreen> createState() =>
      _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<PlaylistDetailScreen> {
  final TextEditingController _findController = TextEditingController();
  final FocusNode _findFocusNode = FocusNode();
  final GlobalKey<EditableTextState> _editableKey =
      GlobalKey<EditableTextState>();

  @override
  void didUpdateWidget(covariant PlaylistDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playlistId != widget.playlistId) {
      final nextFilter = ref
          .read(playlistDetailControllerProvider(widget.playlistId))
          .filterQuery;
      _syncFindController(nextFilter);
    }
  }

  @override
  void dispose() {
    _findController.dispose();
    _findFocusNode.dispose();
    super.dispose();
  }

  void _syncFindController(String value) {
    if (_findController.text != value) {
      _findController.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = playlistDetailControllerProvider(widget.playlistId);
    ref.listen<String>(
      provider.select((s) => s.filterQuery),
      (_, next) => _syncFindController(next),
    );

    final parentTheme = VynTheme.of(context);
    final plState = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final actions = ref.read(playbackActionsProvider.notifier);
    final currentTrackId = ref.watch(
      playbackProvider.select((p) => p.currentTrack?.id),
    );
    final isPlaying = ref.watch(
      playbackProvider.select((p) => p.status == PlaybackStatus.playing),
    );
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);
    final imeBottom = MediaQuery.viewInsetsOf(context).bottom;

    return ColoredBox(
      key: const Key('screen-playlist-detail'),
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
                    // Top bar.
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
                            key: const Key('playlist-detail-back'),
                            semanticLabel: 'Back',
                            borderRadius: 999.0,
                            onPressed: widget.onBack,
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
                              'Playlist',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.sectionTitle,
                            ),
                          ),
                          if (plState.status == PlaylistDetailStatus.content)
                            VynPressable(
                              key: const Key('playlist-select-toggle'),
                              selected: plState.selectionMode,
                              semanticLabel: plState.selectionMode
                                  ? 'Exit selection mode'
                                  : 'Select playlist tracks',
                              borderRadius: 999.0,
                              onPressed: controller.toggleSelectionMode,
                              child: VynIcon.id(
                                VynIconId.listChecks,
                                variant: plState.selectionMode
                                    ? VynIconVariant.selected
                                    : VynIconVariant.outline,
                                size: 20.0,
                                color: plState.selectionMode
                                    ? theme.colors.accent
                                    : theme.colors.textPrimary,
                                excludeFromSemantics: true,
                              ),
                            ),
                        ],
                      ),
                    ),

                    // Unauthorized edit refusal banner (never swallows read-only refusal).
                    if (plState.mutationNotice != null)
                      Padding(
                        padding: EdgeInsetsDirectional.fromSTEB(
                          hPad,
                          0,
                          hPad,
                          8,
                        ),
                        child: DecoratedBox(
                          key: const Key('playlist-mutation-notice'),
                          decoration: BoxDecoration(
                            color: theme.colors.error.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: theme.colors.error,
                              width: theme.highContrast ? 1.5 : 1.0,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    plState.mutationNotice!,
                                    style: theme.typography.bodySmall.copyWith(
                                      color: theme.colors.textPrimary,
                                    ),
                                  ),
                                ),
                                VynPressable(
                                  key: const Key(
                                    'playlist-mutation-notice-dismiss',
                                  ),
                                  semanticLabel: 'Dismiss notice',
                                  onPressed: controller.dismissNotice,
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
                        ),
                      ),

                    Expanded(
                      child: switch (plState.status) {
                        PlaylistDetailStatus.loading => const Center(
                          key: Key('playlist-detail-loading'),
                          child: SizedBox(width: 24, height: 24),
                        ),
                        PlaylistDetailStatus.notFound => _PlaylistMessageView(
                          key: const Key('playlist-detail-not-found'),
                          message: 'Playlist not found in local catalog.',
                          actionLabel: 'Go back',
                          onAction: widget.onBack,
                        ),
                        PlaylistDetailStatus.error => _PlaylistMessageView(
                          key: const Key('playlist-detail-error'),
                          message:
                              plState.failure?.message ??
                              'Unable to load playlist.',
                          actionLabel: 'Retry',
                          onAction: () => unawaited(controller.load()),
                        ),
                        PlaylistDetailStatus.content => _buildLoadedContent(
                          context,
                          theme: theme,
                          hinge: hinge,
                          hPad: hPad,
                          imeBottom: imeBottom,
                          plState: plState,
                          controller: controller,
                          actions: actions,
                          currentTrackId: currentTrackId,
                          isPlaying: isPlaying,
                        ),
                      },
                    ),

                    // Floating Liquid Glass Undo banner kept outside empty-state
                    // so Undo remains reachable even after removing the last track.
                    if (plState.pendingUndo != null)
                      Padding(
                        padding: EdgeInsetsDirectional.fromSTEB(
                          hPad,
                          6,
                          hPad,
                          12,
                        ),
                        child: _PlaylistUndoBanner(
                          snapshot: plState.pendingUndo!,
                          onUndo: controller.undoLastRemoval,
                          onDismiss: controller.dismissUndo,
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

  Widget _buildLoadedContent(
    BuildContext context, {
    required VynThemeData theme,
    required VynHingeGeometry hinge,
    required double hPad,
    required double imeBottom,
    required PlaylistDetailUiState plState,
    required PlaylistDetailController controller,
    required PlaybackActionsController actions,
    required String? currentTrackId,
    required bool isPlaying,
  }) {
    final summary = plState.summary!;
    final visible = plState.visibleEntries;
    final canReorder =
        !plState.selectionMode &&
        plState.sortOrder == PlaylistSortOrder.custom &&
        plState.filterQuery.trim().isEmpty;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final headerSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          summary.title,
          key: const Key('playlist-detail-title'),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: theme.typography.pageTitle,
        ),
        const SizedBox(height: 4),
        Text(
          '${summary.curator} · ${plState.entries.length} tracks'
          '${summary.isEditable ? '' : ' · Read-only'}',
          style: theme.typography.artist,
        ),
        if (plState.description.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(plState.description, style: theme.typography.bodySmall),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            VynPressable(
              key: const Key('playlist-play-all'),
              semanticLabel: 'Play playlist ${summary.title}',
              borderRadius: 999.0,
              onPressed: visible.isEmpty
                  ? null
                  : () => unawaited(
                      actions.playTrackList(
                        visible.map((e) => e.track).toList(growable: false),
                      ),
                    ),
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
              key: const Key('playlist-shuffle'),
              semanticLabel: 'Shuffle playlist ${summary.title}',
              borderRadius: 999.0,
              onPressed: visible.isEmpty
                  ? null
                  : () => unawaited(
                      actions.playTrackListShuffled(
                        visible.map((e) => e.track).toList(growable: false),
                      ),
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
                      vertical: 10,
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
            Consumer(
              builder: (context, innerRef, _) {
                final isKeptOffline = innerRef.watch(
                  downloadsControllerProvider.select(
                    (s) => s.keptPlaylistIds.contains(summary.id),
                  ),
                );
                return VynPressable(
                  key: const Key('playlist-keep-offline-btn'),
                  selected: isKeptOffline,
                  semanticLabel: isKeptOffline
                      ? 'Stop keeping ${summary.title} offline'
                      : 'Keep ${summary.title} downloaded offline',
                  borderRadius: 999.0,
                  onPressed: () {
                    final dlCtrl = innerRef.read(
                      downloadsControllerProvider.notifier,
                    );
                    dlCtrl.toggleKeepPlaylistOffline(summary.id);
                    if (!isKeptOffline && visible.isNotEmpty) {
                      unawaited(
                        dlCtrl.syncKeptPlaylistTracks(
                          summary.id,
                          visible.map((e) => e.track).toList(growable: false),
                        ),
                      );
                    }
                  },
                  child: ExcludeSemantics(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: isKeptOffline
                            ? theme.colors.surfaceElevated
                            : theme.colors.surface,
                        borderRadius: BorderRadius.circular(999.0),
                        border: Border.all(
                          color: isKeptOffline
                              ? (theme.highContrast
                                    ? theme.colors.textPrimary
                                    : theme.colors.accent)
                              : theme.colors.divider,
                          width: (isKeptOffline || theme.highContrast)
                              ? 1.5
                              : 1.0,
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
                              isKeptOffline
                                  ? VynIconId.check
                                  : VynIconId.download,
                              size: 16.0,
                              color: isKeptOffline
                                  ? (theme.highContrast
                                        ? theme.colors.textPrimary
                                        : theme.colors.accent)
                                  : theme.colors.textPrimary,
                              excludeFromSemantics: true,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                isKeptOffline ? 'Kept offline' : 'Keep offline',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.typography.songTitle.copyWith(
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 14),
        // Inline Find within playlist.
        _PlaylistFindField(
          editableKey: _editableKey,
          controller: _findController,
          focusNode: _findFocusNode,
          hasQuery: plState.filterQuery.isNotEmpty,
          onChanged: controller.setFilterQuery,
          onClear: () => controller.setFilterQuery(''),
        ),
        const SizedBox(height: 10),
        // Sort chips.
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final order in PlaylistSortOrder.values)
              _PlaylistSortChip(
                order: order,
                selected: plState.sortOrder == order,
                onTap: () => controller.setSortOrder(order),
              ),
          ],
        ),
        if (plState.selectionMode) ...[
          const SizedBox(height: 10),
          _SelectionToolbar(
            selectedCount: plState.selectedOccurrenceIds.length,
            onPlaySelected: plState.selectedOccurrenceIds.isEmpty
                ? null
                : () {
                    final selectedTracks = plState.entries
                        .where(
                          (e) => plState.selectedOccurrenceIds.contains(
                            e.occurrenceId,
                          ),
                        )
                        .map((e) => e.track)
                        .toList(growable: false);
                    if (selectedTracks.isNotEmpty) {
                      unawaited(actions.playTrackList(selectedTracks));
                    }
                  },
            onRemoveSelected: plState.selectedOccurrenceIds.isEmpty
                ? null
                : controller.removeSelectedOccurrences,
            onDone: controller.toggleSelectionMode,
          ),
        ],
      ],
    );

    final maxReadableWidth = hinge.layoutClass.maxReadableWidth;
    final emptyEntriesWidget = Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Text(
        plState.filterQuery.trim().isNotEmpty
            ? 'No tracks match "${plState.filterQuery.trim()}".'
            : 'This playlist has no tracks.',
        key: const Key('playlist-entries-empty'),
        textAlign: TextAlign.center,
        style: theme.typography.artist,
      ),
    );

    Widget buildEntryRow(int i, {bool constrainReadableWidth = false}) {
      final entry = visible[i];
      final row = Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: _PlaylistEntryRow(
          key: ValueKey<String>(entry.occurrenceId),
          index: i,
          entry: entry,
          selectionMode: plState.selectionMode,
          isSelected: plState.selectedOccurrenceIds.contains(
            entry.occurrenceId,
          ),
          isCurrent: !plState.selectionMode && currentTrackId == entry.track.id,
          isPlaying:
              !plState.selectionMode &&
              currentTrackId == entry.track.id &&
              isPlaying,
          showReorderControls: canReorder,
          canMoveUp: i > 0,
          canMoveDown: i + 1 < visible.length,
          onTap: () {
            if (plState.selectionMode) {
              // Selection NEVER auto-plays (`FEATURE_PARITY.md`).
              controller.toggleSelectOccurrence(entry.occurrenceId);
            } else {
              unawaited(
                actions.playTrackList(
                  visible.map((e) => e.track).toList(growable: false),
                  startIndex: i,
                ),
              );
            }
          },
          onMoveUp: i > 0
              ? () => controller.moveOccurrenceUp(entry.occurrenceId)
              : null,
          onMoveDown: i + 1 < visible.length
              ? () => controller.moveOccurrenceDown(entry.occurrenceId)
              : null,
          onRemove: () => controller.removeOccurrence(entry.occurrenceId),
        ),
      );
      if (!constrainReadableWidth) return row;
      return Align(
        alignment: AlignmentDirectional.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxReadableWidth),
          child: row,
        ),
      );
    }

    final useVerticalHinge =
        hinge.hasVerticalSplit &&
        hinge.leftPaneWidth >= 240.0 &&
        hinge.rightPaneWidth >= 240.0;
    if (useVerticalHinge) {
      final startPane = SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(hPad, 8, hPad, imeBottom + 20),
        child: headerSection,
      );
      final endPane = visible.isEmpty
          ? SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(hPad, 8, hPad, imeBottom + 20),
              child: emptyEntriesWidget,
            )
          : ListView.builder(
              key: const Key('playlist-entries-list'),
              addAutomaticKeepAlives: false,
              padding: EdgeInsets.fromLTRB(hPad, 8, hPad, imeBottom + 20),
              itemCount: visible.length,
              itemBuilder: (_, i) => buildEntryRow(i),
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

    return CustomScrollView(
      key: const Key('playlist-entries-list'),
      slivers: [
        SliverPadding(
          padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 16),
          sliver: SliverToBoxAdapter(
            child: Align(
              alignment: AlignmentDirectional.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxReadableWidth),
                child: headerSection,
              ),
            ),
          ),
        ),
        if (visible.isEmpty)
          SliverPadding(
            padding: EdgeInsetsDirectional.fromSTEB(
              hPad,
              0,
              hPad,
              imeBottom + 24,
            ),
            sliver: SliverToBoxAdapter(
              child: Align(
                alignment: AlignmentDirectional.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxReadableWidth),
                  child: emptyEntriesWidget,
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsetsDirectional.fromSTEB(
              hPad,
              0,
              hPad,
              imeBottom + 24,
            ),
            sliver: SliverList.builder(
              addAutomaticKeepAlives: false,
              itemCount: visible.length,
              itemBuilder: (_, i) =>
                  buildEntryRow(i, constrainReadableWidth: true),
            ),
          ),
      ],
    );
  }
}

class _PlaylistFindField extends StatelessWidget {
  const _PlaylistFindField({
    required this.editableKey,
    required this.controller,
    required this.focusNode,
    required this.hasQuery,
    required this.onChanged,
    required this.onClear,
  });

  final GlobalKey<EditableTextState> editableKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool hasQuery;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final effectiveBg = VynContrastUtils.alphaBlend(
      theme.colors.glassTint,
      theme.colors.background,
    );
    final minRatio = theme.highContrast ? 7.0 : 4.5;
    final textFg = VynContrastUtils.ensureContrast(
      theme.colors.textPrimary,
      effectiveBg,
      minRatio: minRatio,
    );
    final hintFg = VynContrastUtils.ensureContrast(
      theme.colors.textSecondary,
      effectiveBg,
      minRatio: minRatio,
    );
    final minHeight = VynTouchTarget.minForContext(context);

    return VynGlassSurface(
      role: VynGlassRole.searchCapsule,
      borderRadius: BorderRadius.circular(14),
      padding: const EdgeInsetsDirectional.fromSTEB(10, 2, 6, 2),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: Row(
          children: [
            VynIcon.id(
              VynIconId.search,
              size: 18.0,
              color: hintFg,
              excludeFromSemantics: true,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  focusNode.requestFocus();
                  editableKey.currentState?.requestKeyboard();
                },
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: minHeight),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Stack(
                      alignment: AlignmentDirectional.centerStart,
                      children: [
                        if (!hasQuery)
                          ExcludeSemantics(
                            child: IgnorePointer(
                              child: Text(
                                'Find in playlist',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.typography.bodySmall.copyWith(
                                  color: hintFg,
                                ),
                              ),
                            ),
                          ),
                        Semantics(
                          label: 'Find tracks in playlist',
                          child: KeyedSubtree(
                            key: const Key('playlist-find-input'),
                            child: EditableText(
                              key: editableKey,
                              controller: controller,
                              focusNode: focusNode,
                              autofocus: false,
                              maxLines: 1,
                              textInputAction: TextInputAction.search,
                              keyboardAppearance: theme.colors.brightness,
                              selectionColor: theme.colors.accent.withValues(
                                alpha: 0.30,
                              ),
                              style: theme.typography.bodySmall.copyWith(
                                color: textFg,
                              ),
                              cursorColor: theme.colors.accent,
                              backgroundCursorColor:
                                  theme.colors.surfaceElevated,
                              onChanged: onChanged,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (hasQuery)
              VynPressable(
                key: const Key('playlist-find-clear'),
                semanticLabel: 'Clear playlist filter',
                borderRadius: 999.0,
                onPressed: onClear,
                child: VynIcon.id(
                  VynIconId.x,
                  size: 16.0,
                  color: textFg,
                  excludeFromSemantics: true,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistSortChip extends StatelessWidget {
  const _PlaylistSortChip({
    required this.order,
    required this.selected,
    required this.onTap,
  });

  final PlaylistSortOrder order;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final label = switch (order) {
      PlaylistSortOrder.custom => 'Custom order',
      PlaylistSortOrder.titleAsc => 'Title A–Z',
      PlaylistSortOrder.durationAsc => 'Duration',
      PlaylistSortOrder.mostPlayed => 'Most played',
    };
    final bg = selected ? theme.colors.accent : theme.colors.surfaceElevated;
    final fg = selected ? theme.colors.onAccent : theme.colors.textPrimary;

    return VynPressable(
      key: Key('playlist-sort-${order.name}'),
      selected: selected,
      semanticLabel: 'Sort playlist by $label',
      borderRadius: 999.0,
      onPressed: onTap,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999.0),
            border: Border.all(
              color: selected ? theme.colors.accent : theme.colors.divider,
              width: theme.highContrast ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                    label,
                    maxLines: 1,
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
      ),
    );
  }
}

class _SelectionToolbar extends StatelessWidget {
  const _SelectionToolbar({
    required this.selectedCount,
    required this.onPlaySelected,
    required this.onRemoveSelected,
    required this.onDone,
  });

  final int selectedCount;
  final VoidCallback? onPlaySelected;
  final VoidCallback? onRemoveSelected;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return VynGlassSurface(
      key: const Key('playlist-selection-toolbar'),
      role: VynGlassRole.floatingControl,
      borderRadius: BorderRadius.circular(14),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          Text(
            '$selectedCount selected',
            key: const Key('playlist-selected-count'),
            style: theme.typography.songTitle.copyWith(fontSize: 14.5),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              VynPressable(
                key: const Key('playlist-play-selected'),
                semanticLabel: 'Play selected tracks',
                borderRadius: 999.0,
                onPressed: onPlaySelected,
                child: ExcludeSemantics(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: onPlaySelected != null
                          ? theme.colors.accent
                          : theme.colors.disabledSurface,
                      borderRadius: BorderRadius.circular(999.0),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      child: Text(
                        'Play selected',
                        style: theme.typography.bodySmall.copyWith(
                          color: onPlaySelected != null
                              ? theme.colors.onAccent
                              : theme.colors.disabledForeground,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              VynPressable(
                key: const Key('playlist-remove-selected'),
                semanticLabel: 'Remove selected tracks',
                borderRadius: 999.0,
                onPressed: onRemoveSelected,
                child: ExcludeSemantics(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colors.surfaceElevated,
                      borderRadius: BorderRadius.circular(999.0),
                      border: Border.all(color: theme.colors.divider),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      child: Text(
                        'Remove',
                        style: theme.typography.bodySmall.copyWith(
                          color: onRemoveSelected != null
                              ? theme.colors.textPrimary
                              : theme.colors.disabledForeground,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              VynPressable(
                key: const Key('playlist-selection-done'),
                semanticLabel: 'Done selecting tracks',
                borderRadius: 999.0,
                onPressed: onDone,
                child: ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    child: Text(
                      'Done',
                      style: theme.typography.bodySmall.copyWith(
                        color: theme.colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlaylistEntryRow extends StatelessWidget {
  const _PlaylistEntryRow({
    super.key,
    required this.index,
    required this.entry,
    required this.selectionMode,
    required this.isSelected,
    required this.isCurrent,
    required this.isPlaying,
    required this.showReorderControls,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onTap,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onRemove,
  });

  final int index;
  final PlaylistTrackEntryEntity entry;
  final bool selectionMode;
  final bool isSelected;
  final bool isCurrent;
  final bool isPlaying;
  final bool showReorderControls;
  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onTap;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final artistLine = entry.track.artists.map((a) => a.name).join(', ');
    final highlighted = isSelected || isCurrent;
    final tileFill = highlighted
        ? theme.colors.accent.withValues(
            alpha: theme.highContrast ? 0.22 : 0.12,
          )
        : theme.colors.surfaceElevated;
    final effectiveBg = VynContrastUtils.alphaBlend(
      tileFill,
      theme.colors.background,
    );
    final minRatio = theme.highContrast ? 7.0 : 4.5;
    final primaryFg = highlighted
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

    return LayoutBuilder(
      builder: (context, constraints) {
        final stackActions = showReorderControls && constraints.maxWidth < 360.0;

        final mainTile = VynPressable(
          key: Key('playlist-entry-${entry.occurrenceId}'),
          selected: highlighted,
          semanticLabel: selectionMode
              ? '${isSelected ? 'Deselect' : 'Select'} ${entry.track.title}'
              : 'Play track ${index + 1}, ${entry.track.title}',
          borderRadius: 12.0,
          onPressed: onTap,
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Row(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 26),
                    child: Center(
                      child: selectionMode
                          ? VynIcon.id(
                              isSelected ? VynIconId.check : VynIconId.music,
                              variant: isSelected
                                  ? VynIconVariant.selected
                                  : VynIconVariant.outline,
                              size: 16.0,
                              color: isSelected ? primaryFg : secondaryFg,
                              excludeFromSemantics: true,
                            )
                          : (isCurrent
                                ? VynIcon.id(
                                    isPlaying
                                        ? VynIconId.pause
                                        : VynIconId.play,
                                    variant: VynIconVariant.filled,
                                    size: 16.0,
                                    color: primaryFg,
                                    excludeFromSemantics: true,
                                  )
                                : Text(
                                    '${index + 1}',
                                    maxLines: 1,
                                    softWrap: false,
                                    style: theme.typography.timestamp.copyWith(
                                      color: secondaryFg,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  )),
                    ),
                  ),
                  const SizedBox(width: 8),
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
                            fontSize: 15,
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
        );

        final actionControls = Wrap(
          alignment: WrapAlignment.end,
          spacing: 2,
          children: [
            VynPressable(
              key: Key('playlist-move-up-$index'),
              semanticLabel: 'Move ${entry.track.title} up',
              onPressed: canMoveUp ? onMoveUp : null,
              child: VynIcon.id(
                VynIconId.chevronUp,
                size: 18.0,
                enabled: canMoveUp,
                excludeFromSemantics: true,
              ),
            ),
            VynPressable(
              key: Key('playlist-move-down-$index'),
              semanticLabel: 'Move ${entry.track.title} down',
              onPressed: canMoveDown ? onMoveDown : null,
              child: VynIcon.id(
                VynIconId.chevronDown,
                size: 18.0,
                enabled: canMoveDown,
                excludeFromSemantics: true,
              ),
            ),
            VynPressable(
              key: Key('playlist-remove-$index'),
              semanticLabel: 'Remove ${entry.track.title} from playlist',
              onPressed: onRemove,
              child: VynIcon.id(
                VynIconId.listMinus,
                size: 18.0,
                color: secondaryFg,
                excludeFromSemantics: true,
              ),
            ),
          ],
        );

        return DecoratedBox(
          decoration: BoxDecoration(
            color: tileFill,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: highlighted ? theme.colors.accent : theme.colors.divider,
              width: theme.highContrast ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: !showReorderControls
                ? mainTile
                : (stackActions
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            mainTile,
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: actionControls,
                            ),
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(child: mainTile),
                            actionControls,
                          ],
                        )),
          ),
        );
      },
    );
  }
}

class _PlaylistUndoBanner extends StatelessWidget {
  const _PlaylistUndoBanner({
    required this.snapshot,
    required this.onUndo,
    required this.onDismiss,
  });

  final PlaylistUndoSnapshot snapshot;
  final VoidCallback onUndo;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return VynGlassSurface(
      key: const Key('playlist-undo-banner'),
      role: VynGlassRole.networkBanner,
      borderRadius: BorderRadius.circular(16),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 300.0;
          final label = Text(
            snapshot.label,
            maxLines: compact ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: theme.typography.bodySmall.copyWith(
              color: theme.colors.textPrimary,
            ),
          );
          final buttons = Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              VynPressable(
                key: const Key('playlist-undo-button'),
                semanticLabel: 'Undo playlist removal',
                borderRadius: 999.0,
                onPressed: onUndo,
                child: ExcludeSemantics(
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
                        style: theme.typography.songTitle.copyWith(
                          fontSize: 13.5,
                          color: theme.colors.onAccent,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              VynPressable(
                key: const Key('playlist-undo-dismiss'),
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
                  child: buttons,
                ),
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: label),
              const SizedBox(width: 8),
              buttons,
            ],
          );
        },
      ),
    );
  }
}

class _PlaylistMessageView extends StatelessWidget {
  const _PlaylistMessageView({
    super.key,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final String message;
  final String actionLabel;
  final VoidCallback onAction;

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
              VynIconId.listMusic,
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
