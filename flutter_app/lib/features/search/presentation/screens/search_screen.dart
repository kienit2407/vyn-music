import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../../discovery/domain/entities/discovery_entities.dart';
import '../../../discovery/domain/repositories/discovery_repository.dart';
import '../../../discovery/presentation/providers/discovery_providers.dart';
import '../../../player/domain/entities/playback_state.dart';
import '../../../player/presentation/controllers/playback_actions_controller.dart';
import '../controllers/search_controller.dart';

/// Vyn Search screen (`MIGRATION_PLAN.md` §6, §8.4, §9, §10.2, §12 Phase 8).
///
/// Key invariants:
/// - **Zero black overlay** behind Search capsule or suggestions popover — uses
///   transparent Liquid Glass (`VynGlassRole.searchCapsule` & `contextMenu`).
/// - **Keyboard opens on tap only** (`autofocus: false`), Return submits, and
///   Clear (`search-clear-button`) stays tappable at 44pt/48dp.
/// - Live **Markdown & `vyn://` link detection**, **Top Result** card, scope
///   chips (`All`/`Songs`/`Albums`/`Artists`/`Playlists`), and confirmation-gated
///   search history deletion.
/// - Never watches `playbackPositionProvider`, so 10 Hz playback ticks trigger
///   0 rebuilds on Search.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({
    super.key,
    this.onOpenAlbum,
    this.onOpenArtist,
    this.onOpenPlaylist,
    this.onOpenRecognize,
  });

  final ValueChanged<String>? onOpenAlbum;
  final ValueChanged<String>? onOpenArtist;
  final ValueChanged<String>? onOpenPlaylist;
  final VoidCallback? onOpenRecognize;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  static const Object _searchTapRegionGroup = Object();

  late final TextEditingController _textController;
  late final FocusNode _focusNode;
  final GlobalKey<EditableTextState> _editableTextKey =
      GlobalKey<EditableTextState>();

  @override
  void initState() {
    super.initState();
    final initialQuery = ref.read(searchControllerProvider).query;
    _textController = TextEditingController(text: initialQuery);
    _focusNode = FocusNode()..addListener(_handleFocusChange);
  }

  void _handleFocusChange() {
    if (!_focusNode.hasFocus && mounted) {
      ref.read(searchControllerProvider.notifier).dismissSuggestions();
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _syncTextController(String value) {
    if (_textController.text != value) {
      _textController.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
    }
  }

  void _submit([String? overrideQuery]) {
    if (overrideQuery != null) {
      _syncTextController(overrideQuery);
    }
    _focusNode.unfocus();
    unawaited(
      ref.read(searchControllerProvider.notifier).submitSearch(overrideQuery),
    );
  }

  void _clear() {
    _syncTextController('');
    ref.read(searchControllerProvider.notifier).clearQuery();
  }

  void _openDetectedLink(DetectedSearchLinkEntity link) {
    switch (link.kind) {
      case DetectedLinkKind.album:
        _openAlbum(link.targetId);
      case DetectedLinkKind.artist:
        _openArtist(link.targetId);
      case DetectedLinkKind.playlist:
        _openPlaylist(link.targetId);
      case DetectedLinkKind.track:
        final item = ref.read(catalogItemsByIdProvider)[link.targetId];
        if (item != null) {
          unawaited(
            ref
                .read(playbackActionsProvider.notifier)
                .playTrackList([item.track]),
          );
        }
    }
  }

  void _openAlbum(String albumId) {
    if (widget.onOpenAlbum != null) {
      widget.onOpenAlbum!(albumId);
      return;
    }
    final repo = ref.read(discoveryRepositoryProvider);
    final actions = ref.read(playbackActionsProvider.notifier);
    unawaited(_playAlbumFallback(repo, actions, albumId));
  }

  void _openArtist(String artistId) {
    if (widget.onOpenArtist != null) {
      widget.onOpenArtist!(artistId);
      return;
    }
    final repo = ref.read(discoveryRepositoryProvider);
    final actions = ref.read(playbackActionsProvider.notifier);
    unawaited(_playArtistFallback(repo, actions, artistId));
  }

  void _openPlaylist(String playlistId) {
    if (widget.onOpenPlaylist != null) {
      widget.onOpenPlaylist!(playlistId);
      return;
    }
    final repo = ref.read(discoveryRepositoryProvider);
    final actions = ref.read(playbackActionsProvider.notifier);
    unawaited(_playPlaylistFallback(repo, actions, playlistId));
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
      // Safe fallback; never leaks unhandled async exceptions across unmount.
    }
  }

  Future<void> _playArtistFallback(
    DiscoveryRepository repo,
    PlaybackActionsController actions,
    String artistId,
  ) async {
    try {
      final detail = await repo.fetchArtistDetail(artistId);
      if (detail != null && detail.topTracks.isNotEmpty) {
        await actions.playTrackList(detail.topTracks);
      }
    } catch (_) {
      // Safe fallback.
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
      // Safe fallback.
    }
  }

  @override
  Widget build(BuildContext context) {
    // Keep TextEditingController synchronized with programmatic, trimmed, or
    // cleared query updates without disturbing cursor/IME state during typing.
    ref.listen<String>(
      searchControllerProvider.select((s) => s.query),
      (_, next) => _syncTextController(next),
    );

    final theme = VynTheme.of(context);
    final searchState = ref.watch(searchControllerProvider);
    final currentTrackId = ref.watch(
      playbackProvider.select((p) => p.currentTrack?.id),
    );
    final isPlaying = ref.watch(
      playbackProvider.select((p) => p.status == PlaybackStatus.playing),
    );
    final controller = ref.read(searchControllerProvider.notifier);
    final imeBottom = MediaQuery.viewInsetsOf(context).bottom;

    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = VynLayoutClass.fromWidth(constraints.maxWidth);
        final hPad = layout.horizontalPadding;
        final animDur = VynMotion.resolveDuration(
          context,
          VynMotionTokens.contentCrossfade,
        );
        final showPopover =
            searchState.showSuggestions && searchState.suggestions.isNotEmpty;
        final popDur = VynMotion.resolveDuration(
          context,
          showPopover
              ? VynMotionTokens.popupEnter
              : VynMotionTokens.popupExit,
        );
        final curve = VynMotion.resolveCurve(context, VynCurves.standard);
        // Bound suggestions height against real viewport + open IME height so
        // 320x568@2.0x + keyboard never triggers RenderFlex overflow.
        final maxPopoverHeight = math.min(
          260.0,
          math.max(88.0, (constraints.maxHeight - imeBottom) * 0.36),
        );

        return ColoredBox(
          color: theme.colors.background,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Stable header + Liquid Glass search capsule (zero black overlay).
              Padding(
                padding: EdgeInsetsDirectional.fromSTEB(hPad, 16, hPad, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Search',
                            key: const Key('tab-search'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.pageTitle,
                          ),
                        ),
                        if (widget.onOpenRecognize != null)
                          VynPressable(
                            key: const Key('search-recognize-btn'),
                            semanticLabel: 'Recognize music',
                            borderRadius: 999,
                            onPressed: widget.onOpenRecognize,
                            child: ExcludeSemantics(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: theme.colors.surfaceElevated,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: theme.colors.divider,
                                    width: theme.highContrast ? 1.5 : 1.0,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      VynIcon.id(
                                        VynIconId.micVocal,
                                        size: 18,
                                        color: theme.colors.accent,
                                        excludeFromSemantics: true,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Recognize',
                                        style: theme.typography.caption
                                            .copyWith(
                                              color: theme.colors.textPrimary,
                                              fontWeight: FontWeight.w600,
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
                    const SizedBox(height: 12),
                    TapRegion(
                      groupId: _searchTapRegionGroup,
                      onTapOutside: (_) {
                        if (_focusNode.hasFocus) {
                          _focusNode.unfocus();
                        }
                        controller.dismissSuggestions();
                      },
                      child: _SearchGlassCapsule(
                        editableTextKey: _editableTextKey,
                        controller: _textController,
                        focusNode: _focusNode,
                        hasQuery: searchState.query.isNotEmpty,
                        onChanged: (value) =>
                            unawaited(controller.onQueryChanged(value)),
                        onSubmitted: (_) => _submit(),
                        onTapSubmit: _submit,
                        onClear: _clear,
                      ),
                    ),
                  ],
                ),
              ),

              // Anchored scrollable Liquid Glass suggestions popover — NO black overlay.
              TapRegion(
                groupId: _searchTapRegionGroup,
                child: AnimatedSize(
                  duration: popDur,
                  curve: curve,
                  alignment: Alignment.topCenter,
                  child: AnimatedOpacity(
                    duration: popDur,
                    curve: curve,
                    opacity: showPopover ? 1.0 : 0.0,
                    child: showPopover
                        ? Padding(
                            padding: EdgeInsetsDirectional.fromSTEB(
                              hPad,
                              0,
                              hPad,
                              10,
                            ),
                            child: VynGlassSurface(
                              key: const Key('search-suggestions-popover'),
                              role: VynGlassRole.contextMenu,
                              borderRadius: BorderRadius.circular(18),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 6,
                              ),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight: maxPopoverHeight,
                                ),
                                child: SingleChildScrollView(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (var i = 0;
                                          i < searchState.suggestions.length;
                                          i++)
                                        _SuggestionRow(
                                          index: i,
                                          text: searchState.suggestions[i],
                                          onTap: () => _submit(
                                            searchState.suggestions[i],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ),

              // Scrollable body (respects IME inset cleanly).
              Expanded(
                child: SingleChildScrollView(
                  key: const PageStorageKey<String>('search-scroll-view'),
                  padding: EdgeInsets.only(bottom: imeBottom + 24.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Detected Markdown / vyn:// link quick-open card.
                      if (searchState.detectedLink != null)
                        Padding(
                          padding: EdgeInsetsDirectional.fromSTEB(
                            hPad,
                            0,
                            hPad,
                            12,
                          ),
                          child: _DetectedLinkCard(
                            link: searchState.detectedLink!,
                            onOpen: () =>
                                _openDetectedLink(searchState.detectedLink!),
                          ),
                        ),

                      // Scope filter chips when searching or showing results/empty/error.
                      if (searchState.phase != SearchPhase.idle)
                        Padding(
                          padding: EdgeInsetsDirectional.fromSTEB(
                            hPad,
                            0,
                            hPad,
                            14,
                          ),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final scope in SearchScope.values) ...[
                                  _SearchScopeChip(
                                    scope: scope,
                                    selected: searchState.scope == scope,
                                    onTap: () => unawaited(
                                      controller.selectScope(scope),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                VynPressable(
                                  key: const Key('search-personalized-toggle'),
                                  selected: searchState.personalizedResults,
                                  semanticLabel: searchState.personalizedResults
                                      ? 'Personalized search results enabled'
                                      : 'Personalized search results disabled',
                                  borderRadius: 999.0,
                                  onPressed: () => unawaited(
                                    controller.togglePersonalizedResults(),
                                  ),
                                  child: ExcludeSemantics(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: searchState.personalizedResults
                                            ? theme.colors.surfaceElevated
                                            : theme.colors.surface,
                                        borderRadius: BorderRadius.circular(
                                          999.0,
                                        ),
                                        border: Border.all(
                                          color: searchState.personalizedResults
                                              ? (theme.highContrast
                                                    ? theme.colors.textPrimary
                                                    : theme.colors.accent)
                                              : theme.colors.divider,
                                          width:
                                              (searchState
                                                      .personalizedResults ||
                                                  theme.highContrast)
                                              ? 1.5
                                              : 1.0,
                                        ),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        ),
                                        child: Text(
                                          searchState.personalizedResults
                                              ? 'For you'
                                              : 'Exact',
                                          maxLines: 1,
                                          softWrap: false,
                                          style: theme.typography.caption
                                              .copyWith(
                                                color: theme.colors.textPrimary,
                                                fontWeight:
                                                    searchState
                                                        .personalizedResults
                                                    ? FontWeight.w600
                                                    : FontWeight.w500,
                                              ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                      // Crossfaded Search phase body.
                      AnimatedSwitcher(
                        duration: animDur,
                        switchInCurve: curve,
                        switchOutCurve: curve,
                        layoutBuilder: (currentChild, previousChildren) {
                          return Stack(
                            alignment: AlignmentDirectional.topStart,
                            children: [
                              for (final child in previousChildren)
                                IgnorePointer(child: child),
                              if (currentChild != null) currentChild,
                            ],
                          );
                        },
                        child: _buildPhaseBody(
                          context,
                          theme: theme,
                          hPad: hPad,
                          searchState: searchState,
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

  Widget _buildPhaseBody(
    BuildContext context, {
    required VynThemeData theme,
    required double hPad,
    required SearchUiState searchState,
    required String? currentTrackId,
    required bool isPlaying,
    required SearchController controller,
  }) {
    return switch (searchState.phase) {
      SearchPhase.idle => _SearchHistorySection(
        key: const ValueKey<String>('search-idle-history'),
        hPad: hPad,
        history: searchState.history,
        pendingDeleteItem: searchState.pendingDeleteHistoryItem,
        confirmClearAll: searchState.confirmClearAllHistory,
        onTapQuery: _submit,
        onRequestDelete: controller.requestDeleteHistoryItem,
        onConfirmDelete: controller.confirmDeleteHistoryItem,
        onCancelDelete: controller.cancelDeleteHistoryItem,
        onRequestClearAll: controller.requestClearAllHistory,
        onConfirmClearAll: controller.confirmClearAllHistory,
        onCancelClearAll: controller.cancelClearAllHistory,
      ),
      SearchPhase.searching => _SearchLoadingSection(
        key: const ValueKey<String>('search-loading'),
        hPad: hPad,
      ),
      SearchPhase.error => _SearchErrorSection(
        key: const ValueKey<String>('search-error'),
        hPad: hPad,
        message: searchState.failure?.message ?? 'Unable to complete search',
        onRetry: () => unawaited(controller.retrySearch()),
      ),
      SearchPhase.empty => _SearchEmptySection(
        key: ValueKey<String>(
          'search-empty-${searchState.submittedQuery}-${searchState.scope.name}',
        ),
        hPad: hPad,
        query: searchState.submittedQuery,
        isFilteredScope: searchState.scope != SearchScope.all,
        onResetScope: () => unawaited(controller.selectScope(SearchScope.all)),
        onClear: _clear,
      ),
      SearchPhase.results => searchState.result == null
          ? _SearchEmptySection(
              key: const ValueKey<String>('search-empty-fallback'),
              hPad: hPad,
              query: searchState.submittedQuery,
              isFilteredScope: searchState.scope != SearchScope.all,
              onResetScope: () =>
                  unawaited(controller.selectScope(SearchScope.all)),
              onClear: _clear,
            )
          : _SearchResultsSection(
              key: ValueKey<String>(
                'search-results-${searchState.result!.query}-${searchState.result!.scope.name}',
              ),
              hPad: hPad,
              result: searchState.result!,
              currentTrackId: currentTrackId,
              isPlaying: isPlaying,
              onPlaySongs: (tracks, startIndex) => unawaited(
                ref
                    .read(playbackActionsProvider.notifier)
                    .playTrackList(tracks, startIndex: startIndex),
              ),
              onOpenAlbum: _openAlbum,
              onOpenArtist: _openArtist,
              onOpenPlaylist: _openPlaylist,
            ),
    };
  }
}

class _SearchGlassCapsule extends StatelessWidget {
  const _SearchGlassCapsule({
    required this.editableTextKey,
    required this.controller,
    required this.focusNode,
    required this.hasQuery,
    required this.onChanged,
    required this.onSubmitted,
    required this.onTapSubmit,
    required this.onClear,
  });

  final GlobalKey<EditableTextState> editableTextKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool hasQuery;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onTapSubmit;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final effectiveBg = VynContrastUtils.alphaBlend(
      theme.colors.glassTint,
      theme.colors.background,
    );
    final placeholderColor = VynContrastUtils.ensureContrast(
      theme.colors.textSecondary,
      effectiveBg,
      minRatio: theme.highContrast ? 7.0 : 4.5,
    );
    final inputTextColor = VynContrastUtils.ensureContrast(
      theme.colors.textPrimary,
      effectiveBg,
      minRatio: theme.highContrast ? 7.0 : 4.5,
    );
    final minHeight = VynTouchTarget.minForContext(context);

    return VynGlassSurface(
      key: const Key('search-glass-capsule'),
      role: VynGlassRole.searchCapsule,
      borderRadius: BorderRadius.circular(999),
      padding: const EdgeInsetsDirectional.fromSTEB(6, 2, 6, 2),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: Row(
          children: [
            VynPressable(
              key: const Key('search-submit-button'),
              semanticLabel: 'Submit search',
              borderRadius: 999.0,
              onPressed: onTapSubmit,
              child: VynIcon.id(
                VynIconId.search,
                size: 20.0,
                color: inputTextColor,
                excludeFromSemantics: true,
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: GestureDetector(
                key: const Key('search-input-tap-target'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  focusNode.requestFocus();
                  editableTextKey.currentState?.requestKeyboard();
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
                                'Songs, albums, artists, or vyn:// link',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.typography.body.copyWith(
                                  color: placeholderColor,
                                ),
                              ),
                            ),
                          ),
                        Semantics(
                          label: 'Search music or paste a link',
                          child: KeyedSubtree(
                            key: const Key('search-input-field'),
                            child: EditableText(
                              key: editableTextKey,
                              controller: controller,
                              focusNode: focusNode,
                              autofocus: false,
                              maxLines: 1,
                              textInputAction: TextInputAction.search,
                              keyboardAppearance: theme.colors.brightness,
                              selectionColor: theme.colors.accent.withValues(
                                alpha: 0.30,
                              ),
                              style: theme.typography.body.copyWith(
                                color: inputTextColor,
                              ),
                              cursorColor: theme.colors.accent,
                              backgroundCursorColor:
                                  theme.colors.surfaceElevated,
                              onChanged: onChanged,
                              onSubmitted: onSubmitted,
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
                key: const Key('search-clear-button'),
                semanticLabel: 'Clear search query',
                borderRadius: 999.0,
                onPressed: onClear,
                child: VynIcon.id(
                  VynIconId.x,
                  size: 18.0,
                  color: inputTextColor,
                  excludeFromSemantics: true,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({
    required this.index,
    required this.text,
    required this.onTap,
  });

  final int index;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return VynPressable(
      key: Key('search-suggestion-$index'),
      semanticLabel: 'Search suggestion $text',
      borderRadius: 12.0,
      onPressed: onTap,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              VynIcon.id(
                VynIconId.search,
                size: 16.0,
                color: theme.colors.textSecondary,
                excludeFromSemantics: true,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetectedLinkCard extends StatelessWidget {
  const _DetectedLinkCard({
    required this.link,
    required this.onOpen,
  });

  final DetectedSearchLinkEntity link;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final icon = switch (link.kind) {
      DetectedLinkKind.track => VynIconId.music,
      DetectedLinkKind.album => VynIconId.disc3,
      DetectedLinkKind.artist => VynIconId.user,
      DetectedLinkKind.playlist => VynIconId.listMusic,
    };
    final kindLabel = switch (link.kind) {
      DetectedLinkKind.track => 'Track link detected',
      DetectedLinkKind.album => 'Album link detected',
      DetectedLinkKind.artist => 'Artist link detected',
      DetectedLinkKind.playlist => 'Playlist link detected',
    };

    return VynPressable(
      key: const Key('search-detected-link-card'),
      semanticLabel: '$kindLabel: ${link.label}, open directly',
      borderRadius: 16.0,
      onPressed: onOpen,
      child: ExcludeSemantics(
        child: VynGlassSurface(
          role: VynGlassRole.floatingControl,
          borderRadius: BorderRadius.circular(16),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              VynIcon.id(
                icon,
                variant: VynIconVariant.selected,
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
                      kindLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.artist.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      link.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.songTitle,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              VynIcon.id(
                VynIconId.chevronRight,
                size: 18.0,
                color: theme.colors.textPrimary,
                excludeFromSemantics: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchScopeChip extends StatelessWidget {
  const _SearchScopeChip({
    required this.scope,
    required this.selected,
    required this.onTap,
  });

  final SearchScope scope;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final label = switch (scope) {
      SearchScope.all => 'All',
      SearchScope.songs => 'Songs',
      SearchScope.albums => 'Albums',
      SearchScope.artists => 'Artists',
      SearchScope.playlists => 'Playlists',
    };
    final bg = selected ? theme.colors.accent : theme.colors.surfaceElevated;
    final fg = selected ? theme.colors.onAccent : theme.colors.textPrimary;

    return VynPressable(
      key: Key('search-scope-${scope.name}'),
      selected: selected,
      semanticLabel: 'Filter search by $label',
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
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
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
      ),
    );
  }
}

class _SearchHistorySection extends StatelessWidget {
  const _SearchHistorySection({
    super.key,
    required this.hPad,
    required this.history,
    required this.pendingDeleteItem,
    required this.confirmClearAll,
    required this.onTapQuery,
    required this.onRequestDelete,
    required this.onConfirmDelete,
    required this.onCancelDelete,
    required this.onRequestClearAll,
    required this.onConfirmClearAll,
    required this.onCancelClearAll,
  });

  final double hPad;
  final List<String> history;
  final String? pendingDeleteItem;
  final bool confirmClearAll;
  final ValueChanged<String> onTapQuery;
  final ValueChanged<String> onRequestDelete;
  final VoidCallback onConfirmDelete;
  final VoidCallback onCancelDelete;
  final VoidCallback onRequestClearAll;
  final VoidCallback onConfirmClearAll;
  final VoidCallback onCancelClearAll;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    if (history.isEmpty) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 32),
        child: Column(
          key: const Key('search-history-empty'),
          children: [
            VynIcon.id(
              VynIconId.search,
              size: 32.0,
              color: theme.colors.textSecondary,
              excludeFromSemantics: true,
            ),
            const SizedBox(height: 10),
            Text(
              'Search your Vyn catalog',
              textAlign: TextAlign.center,
              style: theme.typography.sectionTitle.copyWith(fontSize: 18),
            ),
            const SizedBox(height: 6),
            Text(
              'Type a song, artist, album, or paste a vyn:// / Markdown link.',
              textAlign: TextAlign.center,
              style: theme.typography.artist,
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Recent searches',
                  style: theme.typography.sectionTitle,
                ),
              ),
              VynPressable(
                key: const Key('search-history-clear-all'),
                semanticLabel: 'Clear all search history',
                borderRadius: 999.0,
                onPressed: onRequestClearAll,
                child: ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Text(
                      'Clear all',
                      style: theme.typography.bodySmall.copyWith(
                        color: theme.colors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (pendingDeleteItem != null) ...[
            const SizedBox(height: 8),
            _InlineConfirmBanner(
              bannerKey: const Key('search-history-confirm-delete'),
              confirmKey: const Key('search-history-confirm-delete-ok'),
              cancelKey: const Key('search-history-confirm-delete-cancel'),
              message: 'Remove "$pendingDeleteItem" from recent searches?',
              confirmLabel: 'Remove',
              onConfirm: onConfirmDelete,
              onCancel: onCancelDelete,
            ),
          ],
          if (confirmClearAll) ...[
            const SizedBox(height: 8),
            _InlineConfirmBanner(
              bannerKey: const Key('search-history-confirm-clear-all'),
              confirmKey: const Key('search-history-confirm-clear-all-ok'),
              cancelKey: const Key('search-history-confirm-clear-all-cancel'),
              message: 'Clear all recent search history?',
              confirmLabel: 'Clear all',
              onConfirm: onConfirmClearAll,
              onCancel: onCancelClearAll,
            ),
          ],
          const SizedBox(height: 10),
          for (var i = 0; i < history.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: theme.colors.divider,
                    width: theme.highContrast ? 1.5 : 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: VynPressable(
                        key: Key('search-history-item-$i'),
                        semanticLabel: 'Search again for ${history[i]}',
                        borderRadius: 14.0,
                        onPressed: () => onTapQuery(history[i]),
                        child: ExcludeSemantics(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                VynIcon.id(
                                  VynIconId.history,
                                  size: 18.0,
                                  color: theme.colors.textSecondary,
                                  excludeFromSemantics: true,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    history[i],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.typography.body,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    VynPressable(
                      key: Key('search-history-delete-$i'),
                      semanticLabel:
                          'Delete ${history[i]} from search history',
                      borderRadius: 999.0,
                      onPressed: () => onRequestDelete(history[i]),
                      child: VynIcon.id(
                        VynIconId.trash2,
                        size: 18.0,
                        color: theme.colors.textSecondary,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _InlineConfirmBanner extends StatelessWidget {
  const _InlineConfirmBanner({
    required this.bannerKey,
    required this.confirmKey,
    required this.cancelKey,
    required this.message,
    required this.confirmLabel,
    required this.onConfirm,
    required this.onCancel,
  });

  final Key bannerKey;
  final Key confirmKey;
  final Key cancelKey;
  final String message;
  final String confirmLabel;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return VynGlassSurface(
      key: bannerKey,
      role: VynGlassRole.networkBanner,
      borderRadius: BorderRadius.circular(14),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            style: theme.typography.bodySmall.copyWith(
              color: theme.colors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 6,
            children: [
              VynPressable(
                key: cancelKey,
                semanticLabel: 'Cancel deletion',
                borderRadius: 999.0,
                onPressed: onCancel,
                child: ExcludeSemantics(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colors.surfaceElevated,
                      borderRadius: BorderRadius.circular(999.0),
                      border: Border.all(color: theme.colors.divider),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      child: Text(
                        'Cancel',
                        style: theme.typography.bodySmall.copyWith(
                          color: theme.colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              VynPressable(
                key: confirmKey,
                semanticLabel: 'Confirm $confirmLabel',
                borderRadius: 999.0,
                onPressed: onConfirm,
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
                        confirmLabel,
                        style: theme.typography.bodySmall.copyWith(
                          color: theme.colors.onAccent,
                          fontWeight: FontWeight.w700,
                        ),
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

class _SearchResultsSection extends StatelessWidget {
  const _SearchResultsSection({
    super.key,
    required this.hPad,
    required this.result,
    required this.currentTrackId,
    required this.isPlaying,
    required this.onPlaySongs,
    required this.onOpenAlbum,
    required this.onOpenArtist,
    required this.onOpenPlaylist,
  });

  final double hPad;
  final SearchResultEntity result;
  final String? currentTrackId;
  final bool isPlaying;
  final void Function(List<TrackEntity> tracks, int startIndex) onPlaySongs;
  final ValueChanged<String> onOpenAlbum;
  final ValueChanged<String> onOpenArtist;
  final ValueChanged<String> onOpenPlaylist;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (result.topResult != null) ...[
            Text('Top result', style: theme.typography.sectionTitle),
            const SizedBox(height: 8),
            _TopResultCard(
              topResult: result.topResult!,
              onPlayTrack: (track) => onPlaySongs([track], 0),
              onOpenAlbum: onOpenAlbum,
              onOpenArtist: onOpenArtist,
              onOpenPlaylist: onOpenPlaylist,
            ),
            const SizedBox(height: 20),
          ],
          if (result.songs.isNotEmpty) ...[
            Text('Songs', style: theme.typography.sectionTitle),
            const SizedBox(height: 8),
            for (var i = 0; i < result.songs.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _SearchSongRow(
                  track: result.songs[i],
                  isCurrent: currentTrackId == result.songs[i].id,
                  isPlaying:
                      currentTrackId == result.songs[i].id && isPlaying,
                  onTap: () => onPlaySongs(result.songs, i),
                ),
              ),
            const SizedBox(height: 14),
          ],
          if (result.albums.isNotEmpty) ...[
            Text('Albums', style: theme.typography.sectionTitle),
            const SizedBox(height: 8),
            for (final album in result.albums)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _SearchEntityRow(
                  rowKey: Key('search-album-${album.id}'),
                  icon: VynIconId.disc3,
                  title: album.title,
                  subtitle: '${album.artistName} · ${album.year}',
                  explicit: album.isExplicit,
                  onTap: () => onOpenAlbum(album.id),
                ),
              ),
            const SizedBox(height: 14),
          ],
          if (result.artists.isNotEmpty) ...[
            Text('Artists', style: theme.typography.sectionTitle),
            const SizedBox(height: 8),
            for (final artist in result.artists)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _SearchEntityRow(
                  rowKey: Key('search-artist-${artist.id}'),
                  icon: VynIconId.user,
                  title: artist.name,
                  subtitle: artist.subtitle,
                  onTap: () => onOpenArtist(artist.id),
                ),
              ),
            const SizedBox(height: 14),
          ],
          if (result.playlists.isNotEmpty) ...[
            Text('Playlists', style: theme.typography.sectionTitle),
            const SizedBox(height: 8),
            for (final pl in result.playlists)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _SearchEntityRow(
                  rowKey: Key('search-playlist-${pl.id}'),
                  icon: VynIconId.listMusic,
                  title: pl.title,
                  subtitle: '${pl.curator} · ${pl.trackCount} tracks',
                  onTap: () => onOpenPlaylist(pl.id),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _TopResultCard extends StatelessWidget {
  const _TopResultCard({
    required this.topResult,
    required this.onPlayTrack,
    required this.onOpenAlbum,
    required this.onOpenArtist,
    required this.onOpenPlaylist,
  });

  final SearchTopResultEntity topResult;
  final ValueChanged<TrackEntity> onPlayTrack;
  final ValueChanged<String> onOpenAlbum;
  final ValueChanged<String> onOpenArtist;
  final ValueChanged<String> onOpenPlaylist;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final (
      String kindLabel,
      String title,
      String subtitle,
      VynIconId icon,
      VoidCallback onTap,
    ) = switch (topResult) {
      TopTrackResultEntity(:final track) => (
        'Song',
        track.title,
        track.artists.map((a) => a.name).join(', '),
        VynIconId.play,
        () => onPlayTrack(track),
      ),
      TopAlbumResultEntity(:final album) => (
        'Album · ${album.year}',
        album.title,
        album.artistName,
        VynIconId.disc3,
        () => onOpenAlbum(album.id),
      ),
      TopArtistResultEntity(:final artist) => (
        'Artist',
        artist.name,
        artist.subtitle,
        VynIconId.user,
        () => onOpenArtist(artist.id),
      ),
      TopPlaylistResultEntity(:final playlist) => (
        'Playlist',
        playlist.title,
        '${playlist.curator} · ${playlist.trackCount} tracks',
        VynIconId.listMusic,
        () => onOpenPlaylist(playlist.id),
      ),
    };

    final tileFill = theme.colors.accent.withValues(
      alpha: theme.highContrast ? 0.22 : 0.12,
    );
    final effectiveBg = VynContrastUtils.alphaBlend(
      tileFill,
      theme.colors.background,
    );
    final minRatio = theme.highContrast ? 7.0 : 4.5;
    final badgeFg = VynContrastUtils.ensureContrast(
      theme.colors.accent,
      effectiveBg,
      minRatio: minRatio,
    );
    final primaryFg = VynContrastUtils.ensureContrast(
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
      key: const Key('search-top-result'),
      semanticLabel: subtitle.isEmpty
          ? 'Top result, $kindLabel: $title'
          : 'Top result, $kindLabel: $title, $subtitle',
      borderRadius: 18.0,
      onPressed: onTap,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tileFill,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: theme.colors.accent,
              width: theme.highContrast ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colors.accent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: VynIcon.id(
                      icon,
                      variant: VynIconVariant.filled,
                      size: 22.0,
                      color: theme.colors.onAccent,
                      excludeFromSemantics: true,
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
                        kindLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.artist.copyWith(
                          color: badgeFg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.sectionTitle.copyWith(
                          fontSize: 18,
                          color: primaryFg,
                        ),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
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

class _SearchSongRow extends StatelessWidget {
  const _SearchSongRow({
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.onTap,
  });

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
      key: Key('search-song-${track.id}'),
      selected: isCurrent,
      semanticLabel:
          'Play ${track.title}${artistLine.isNotEmpty ? ' by $artistLine' : ''}',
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

class _SearchEntityRow extends StatelessWidget {
  const _SearchEntityRow({
    required this.rowKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.explicit = false,
  });

  final Key rowKey;
  final VynIconId icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool explicit;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return VynPressable(
      key: rowKey,
      semanticLabel: explicit
          ? '$title, Explicit, $subtitle'
          : '$title, $subtitle',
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
                  icon,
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
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.songTitle.copyWith(
                                fontSize: 15,
                              ),
                            ),
                          ),
                          if (explicit) ...[
                            const SizedBox(width: 6),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: theme.colors.surface,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: theme.highContrast
                                      ? theme.colors.textPrimary
                                      : theme.colors.textSecondary,
                                  width: theme.highContrast ? 1.5 : 1.0,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                child: Text(
                                  'E',
                                  maxLines: 1,
                                  softWrap: false,
                                  style: theme.typography.timestamp.copyWith(
                                    color: theme.colors.textPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      Text(
                        subtitle,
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

class _SearchLoadingSection extends StatelessWidget {
  const _SearchLoadingSection({super.key, required this.hPad});

  final double hPad;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 8),
      child: Column(
        key: const Key('search-loading-state'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < 3; i++)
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

class _SearchEmptySection extends StatelessWidget {
  const _SearchEmptySection({
    super.key,
    required this.hPad,
    required this.query,
    required this.isFilteredScope,
    required this.onResetScope,
    required this.onClear,
  });

  final double hPad;
  final String query;
  final bool isFilteredScope;
  final VoidCallback onResetScope;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 28),
      child: Column(
        key: const Key('search-empty-state'),
        children: [
          VynIcon.id(
            VynIconId.search,
            size: 32.0,
            color: theme.colors.textSecondary,
            excludeFromSemantics: true,
          ),
          const SizedBox(height: 10),
          Text(
            'No results for "$query"',
            textAlign: TextAlign.center,
            style: theme.typography.sectionTitle.copyWith(fontSize: 18),
          ),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              if (isFilteredScope)
                VynPressable(
                  key: const Key('search-reset-scope-button'),
                  semanticLabel: 'Search in All categories',
                  borderRadius: 999.0,
                  onPressed: onResetScope,
                  child: ExcludeSemantics(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: theme.colors.accent,
                        borderRadius: BorderRadius.circular(999.0),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        child: Text(
                          'Search all',
                          style: theme.typography.songTitle.copyWith(
                            color: theme.colors.onAccent,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              VynPressable(
                key: const Key('search-empty-clear-button'),
                semanticLabel: 'Clear search',
                borderRadius: 999.0,
                onPressed: onClear,
                child: ExcludeSemantics(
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
                        'Clear',
                        style: theme.typography.songTitle,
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

class _SearchErrorSection extends StatelessWidget {
  const _SearchErrorSection({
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
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 28),
      child: Column(
        key: const Key('search-error-state'),
        children: [
          VynIcon.id(
            VynIconId.search,
            size: 32.0,
            color: theme.colors.error,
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
            key: const Key('search-retry-button'),
            semanticLabel: 'Retry search',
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
