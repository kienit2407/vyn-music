import 'dart:async';

import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../../discovery/domain/entities/discovery_entities.dart';
import '../../../player/domain/entities/playback_state.dart';
import '../../../settings/domain/entities/settings_preferences.dart';
import '../../../settings/presentation/providers/settings_providers.dart';
import '../../domain/entities/library_entities.dart';
import '../../domain/services/playlist_codec.dart';
import '../controllers/library_controller.dart';
import '../providers/library_providers.dart';

/// Main Library screen (`/library`) for Phase 9 (`MIGRATION_PLAN.md` §9, §10.4,
/// §12 Phase 9; `FEATURE_PARITY.md`).
///
/// Architectural & UX invariants:
/// - **Zero `playbackPositionProvider` coupling** (0 rebuilds under 10 Hz ticks).
/// - **Zero `material.dart` / `cupertino.dart` / third-party icons** — 100% Vyn
///   vector icons & Liquid Glass surfaces.
/// - Strict separation between **On this device** (Guest / Device-local) and
///   **Account** (Cloud) with honest Signed-out state and explicit confirmation
///   before promoting saves.
/// - Explicit provenance badges distinguishing `Downloaded`, `Local file`,
///   `Saved copy`, `Cached`, and `Saved metadata` (metadata never claims offline).
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({
    super.key,
    required this.onOpenAlbum,
    required this.onOpenArtist,
    required this.onOpenPlaylist,
    this.onOpenDownloads,
    this.onOpenCached,
    this.onOpenLocalLibrary,
    this.onOpenRecognized,
    this.onOpenRecap,
  });

  final ValueChanged<String> onOpenAlbum;
  final ValueChanged<String> onOpenArtist;
  final ValueChanged<String> onOpenPlaylist;
  final VoidCallback? onOpenDownloads;
  final VoidCallback? onOpenCached;
  final VoidCallback? onOpenLocalLibrary;
  final VoidCallback? onOpenRecognized;
  final VoidCallback? onOpenRecap;

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descController = TextEditingController();
  final TextEditingController _coverLabelController = TextEditingController();
  final TextEditingController _importPayloadController =
      TextEditingController();

  final FocusNode _titleFocus = FocusNode();
  final FocusNode _descFocus = FocusNode();
  final FocusNode _coverLabelFocus = FocusNode();
  final FocusNode _importFocus = FocusNode();

  final GlobalKey<EditableTextState> _titleKey = GlobalKey<EditableTextState>();
  final GlobalKey<EditableTextState> _descKey = GlobalKey<EditableTextState>();
  final GlobalKey<EditableTextState> _coverLabelKey =
      GlobalKey<EditableTextState>();
  final GlobalKey<EditableTextState> _importKey =
      GlobalKey<EditableTextState>();

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    _coverLabelController.dispose();
    _importPayloadController.dispose();
    _titleFocus.dispose();
    _descFocus.dispose();
    _coverLabelFocus.dispose();
    _importFocus.dispose();
    super.dispose();
  }

  void _syncEditorFields(LibraryUiState state) {
    if (_titleController.text != state.editorDraftTitle) {
      _titleController.text = state.editorDraftTitle;
    }
    if (_descController.text != state.editorDraftDescription) {
      _descController.text = state.editorDraftDescription;
    }
    if (_coverLabelController.text != state.editorDraftCoverLabel) {
      _coverLabelController.text = state.editorDraftCoverLabel;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(
      libraryControllerProvider.select((s) => s.editorSessionEpoch),
      (prev, next) {
        if (prev != next) {
          _syncEditorFields(ref.read(libraryControllerProvider));
        }
      },
    );

    final libState = ref.watch(libraryControllerProvider);
    final contentFilter = ref.watch(
      settingsControllerProvider.select((s) => s.snapshot.content),
    );
    final controller = ref.read(libraryControllerProvider.notifier);
    final actions = ref.read(playbackActionsProvider.notifier);
    final currentTrackId = ref.watch(
      playbackProvider.select((p) => p.currentTrack?.id),
    );
    final parentTheme = VynTheme.of(context);
    final imeBottom = MediaQuery.viewInsetsOf(context).bottom;

    return ColoredBox(
      key: const Key('tab-library'),
      color: parentTheme.colors.background,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Shell (`_VynAppShellScaffold`) already applies SafeArea and splits
          // vertical hinges; use available pane width directly to prevent double-splits.
          final layout = VynLayoutClass.fromWidth(constraints.maxWidth);
          final theme = parentTheme.withTabletMetrics(layout.isTablet);
          final hPad = layout.horizontalPadding;

          return VynTheme(
            data: theme,
            child: DefaultTextStyle(
              style: theme.typography.body,
              child: _buildBody(
                context,
                theme: theme,
                hPad: hPad,
                imeBottom: imeBottom,
                libState: libState,
                contentFilter: contentFilter,
                controller: controller,
                onPlayTracks: (tracks, {int startIndex = 0}) {
                  unawaited(
                    actions.playTrackList(tracks, startIndex: startIndex),
                  );
                },
                currentTrackId: currentTrackId,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required VynThemeData theme,
    required double hPad,
    required double imeBottom,
    required LibraryUiState libState,
    required ContentSettingsEntity contentFilter,
    required LibraryController controller,
    required void Function(List<TrackEntity> tracks, {int startIndex})
    onPlayTracks,
    required String? currentTrackId,
  }) {
    final headerAndControls = _buildHeaderControls(
      context,
      theme: theme,
      hPad: hPad,
      libState: libState,
      controller: controller,
    );

    final sectionSlivers = _buildTabSectionSlivers(
      context,
      theme: theme,
      libState: libState,
      contentFilter: contentFilter,
      controller: controller,
      onPlayTracks: onPlayTracks,
      currentTrackId: currentTrackId,
    );

    return CustomScrollView(
      key: const Key('library-scroll-view'),
      slivers: [
        SliverToBoxAdapter(child: headerAndControls),
        for (var i = 0; i < sectionSlivers.length; i++)
          SliverPadding(
            padding: EdgeInsetsDirectional.fromSTEB(
              hPad,
              i == 0 ? 8 : 0,
              hPad,
              i == sectionSlivers.length - 1 ? 24 + imeBottom : 0,
            ),
            sliver: sectionSlivers[i],
          ),
      ],
    );
  }

  Widget _buildHeaderControls(
    BuildContext context, {
    required VynThemeData theme,
    required double hPad,
    required LibraryUiState libState,
    required LibraryController controller,
  }) {
    final colors = theme.colors;
    final identity = libState.snapshot.accountIdentity;

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 12, hPad, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top header row: Title + Primary Actions (New Playlist, Save Queue, Import/Export).
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Library',
                style: theme.typography.pageTitle,
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _VynPillButton(
                    key: const Key('library-new-playlist-btn'),
                    icon: VynIconId.listPlus,
                    label: 'New playlist',
                    emphasized: true,
                    onPressed: controller.openCreatePlaylistEditor,
                  ),
                  _VynPillButton(
                    key: const Key('library-save-queue-btn'),
                    icon: VynIconId.listMusic,
                    label: 'Save queue',
                    onPressed: () =>
                        unawaited(controller.saveCurrentQueueAsPlaylist()),
                  ),
                  _VynPillButton(
                    key: const Key('library-import-export-btn'),
                    icon: VynIconId.upload,
                    label: 'Import / Export',
                    onPressed: controller.openImportExportPanel,
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Explicit Identity Scope Switcher: On this device vs Account.
          VynGlassSurface(
            key: const Key('library-identity-switcher'),
            role: VynGlassRole.floatingControl,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _ScopeOptionChip(
                        key: const Key('library-scope-device'),
                        icon: VynIconId.folderOpen,
                        label: 'On this device',
                        selected:
                            libState.activeScope ==
                            LibraryIdentityScope.deviceLocal,
                        onPressed: () => controller.selectScope(
                          LibraryIdentityScope.deviceLocal,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _ScopeOptionChip(
                        key: const Key('library-scope-account'),
                        icon: VynIconId.circleUser,
                        label: identity.isSignedIn
                            ? 'Account'
                            : 'Account · Signed out',
                        selected:
                            libState.activeScope ==
                            LibraryIdentityScope.account,
                        onPressed: () => controller.selectScope(
                          LibraryIdentityScope.account,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        libState.activeScope == LibraryIdentityScope.deviceLocal
                            ? 'Guest & device saves stay local — never uploaded automatically.'
                            : (identity.isSignedIn
                                  ? 'Signed in as ${identity.handle ?? identity.displayName}. Cloud writes stay separate.'
                                  : 'Signed out — Account library requires sign-in.'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      if (libState.activeScope ==
                          LibraryIdentityScope.deviceLocal)
                        _VynPillButton(
                          key: const Key('library-promote-to-account-btn'),
                          icon: VynIconId.upload,
                          label: 'Promote to Account',
                          onPressed: controller.requestPromoteDeviceToAccount,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 8),

          // Quick access strip for dedicated storage/activity surfaces (Phase 9).
          if (widget.onOpenDownloads != null ||
              widget.onOpenCached != null ||
              widget.onOpenLocalLibrary != null ||
              widget.onOpenRecognized != null ||
              widget.onOpenRecap != null) ...[
            SingleChildScrollView(
              key: const Key('library-vault-shortcuts'),
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (widget.onOpenDownloads != null) ...[
                    _VynPillButton(
                      key: const Key('library-open-downloads'),
                      icon: VynIconId.download,
                      label: 'Downloads',
                      unboundedWidth: true,
                      onPressed: widget.onOpenDownloads!,
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (widget.onOpenCached != null) ...[
                    _VynPillButton(
                      key: const Key('library-open-cached'),
                      icon: VynIconId.disc3,
                      label: 'Cached',
                      unboundedWidth: true,
                      onPressed: widget.onOpenCached!,
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (widget.onOpenLocalLibrary != null) ...[
                    _VynPillButton(
                      key: const Key('library-open-local'),
                      icon: VynIconId.folderOpen,
                      label: 'Local files',
                      unboundedWidth: true,
                      onPressed: widget.onOpenLocalLibrary!,
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (widget.onOpenRecognized != null) ...[
                    _VynPillButton(
                      key: const Key('library-open-recognized'),
                      icon: VynIconId.micVocal,
                      label: 'Recognized',
                      unboundedWidth: true,
                      onPressed: widget.onOpenRecognized!,
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (widget.onOpenRecap != null)
                    _VynPillButton(
                      key: const Key('library-open-recap'),
                      icon: VynIconId.sparkles,
                      label: 'Recap',
                      unboundedWidth: true,
                      onPressed: widget.onOpenRecap!,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],

          // Library section tabs (Playlists, Saved, Songs, Albums, Artists, History, Uploads).
          // Podcasts is intentionally omitted per LibraryPodcastsPolicy (no empty synthetic tab).
          SingleChildScrollView(
            key: const Key('library-tab-strip'),
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final tab in LibraryTabKind.values) ...[
                  _LibraryTabChip(
                    key: Key('library-tab-${tab.name}'),
                    label: _tabLabel(tab),
                    selected: libState.activeTab == tab,
                    onPressed: () => controller.selectTab(tab),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),

          // Status / Error feedback banners.
          if (libState.errorMessage != null) ...[
            const SizedBox(height: 10),
            _StatusBanner(
              key: const Key('library-error-banner'),
              message: libState.errorMessage!,
              isError: true,
              onDismiss: controller.dismissNotice,
            ),
          ] else if (libState.noticeMessage != null) ...[
            const SizedBox(height: 10),
            _StatusBanner(
              key: const Key('library-notice-banner'),
              message: libState.noticeMessage!,
              isError: false,
              onDismiss: controller.dismissNotice,
            ),
          ],

          // Confirmation panel (Delete playlist / Duplicate tracks / Delete uploads / Promote).
          if (libState.pendingConfirmation != null) ...[
            const SizedBox(height: 10),
            _ConfirmationPanel(
              confirmation: libState.pendingConfirmation!,
              controller: controller,
            ),
          ],

          // Progressive inline editor panels (Create/Edit Playlist, Import/Export).
          if (libState.editorMode == LibraryEditorMode.createPlaylist ||
              libState.editorMode == LibraryEditorMode.editPlaylist) ...[
            const SizedBox(height: 10),
            _buildPlaylistEditorPanel(
              context,
              theme: theme,
              libState: libState,
              controller: controller,
            ),
          ] else if (libState.editorMode ==
              LibraryEditorMode.importExport) ...[
            const SizedBox(height: 10),
            _buildImportExportPanel(
              context,
              theme: theme,
              libState: libState,
              controller: controller,
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildTabSectionSlivers(
    BuildContext context, {
    required VynThemeData theme,
    required LibraryUiState libState,
    required ContentSettingsEntity contentFilter,
    required LibraryController controller,
    required void Function(List<TrackEntity> tracks, {int startIndex})
    onPlayTracks,
    required String? currentTrackId,
  }) {
    final isAccountScope = libState.activeScope == LibraryIdentityScope.account;
    final isSignedIn = libState.snapshot.accountIdentity.isSignedIn;

    // Honest signed-out state for Account namespace (except History which is device-recorded).
    if (isAccountScope &&
        !isSignedIn &&
        libState.activeTab != LibraryTabKind.history) {
      return [
        SliverToBoxAdapter(
          child: _EmptyStateCard(
            key: const Key('library-account-signed-out'),
            icon: VynIconId.circleUser,
            title: 'Account library is signed out',
            body:
                'Sign in from Account settings to view cloud playlists, likes, albums, or artists. Your device-local library remains available offline.',
            actionLabel: 'Switch to On this device',
            actionKey: const Key('library-switch-to-device-cta'),
            onAction: () =>
                controller.selectScope(LibraryIdentityScope.deviceLocal),
          ),
        ),
      ];
    }

    return switch (libState.activeTab) {
      LibraryTabKind.playlists => _buildPlaylistsTabSlivers(
        theme: theme,
        libState: libState,
        controller: controller,
        onPlayTracks: onPlayTracks,
      ),
      LibraryTabKind.saved || LibraryTabKind.songs => _buildSavedSongsTabSlivers(
        theme: theme,
        libState: libState,
        contentFilter: contentFilter,
        controller: controller,
        onPlayTracks: onPlayTracks,
        currentTrackId: currentTrackId,
      ),
      LibraryTabKind.albums => _buildAlbumsTabSlivers(
        theme: theme,
        albums: libState.snapshot.albumsFor(libState.activeScope),
      ),
      LibraryTabKind.artists => _buildArtistsTabSlivers(
        theme: theme,
        artists: libState.snapshot
            .artistsFor(libState.activeScope)
            .where((a) => !contentFilter.hidesArtist(a.id))
            .toList(growable: false),
      ),
      LibraryTabKind.history => _buildHistoryTabSlivers(
        theme: theme,
        history: libState.snapshot.history,
        onPlayTracks: onPlayTracks,
        currentTrackId: currentTrackId,
      ),
      LibraryTabKind.uploads => _buildUploadsTabSlivers(
        theme: theme,
        libState: libState,
        contentFilter: contentFilter,
        controller: controller,
        onPlayTracks: onPlayTracks,
      ),
    };
  }

  List<Widget> _buildPlaylistsTabSlivers({
    required VynThemeData theme,
    required LibraryUiState libState,
    required LibraryController controller,
    required void Function(List<TrackEntity> tracks, {int startIndex})
    onPlayTracks,
  }) {
    final playlists = libState.activePlaylists;
    if (playlists.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: _EmptyStateCard(
            key: const Key('library-playlists-empty'),
            icon: VynIconId.library,
            title: 'No playlists yet',
            body:
                'Create a playlist on this device, save your current Up Next queue, or import an M3U, CSV, or Apple XML file.',
            actionLabel: 'Create playlist',
            actionKey: const Key('library-empty-create-playlist'),
            onAction: controller.openCreatePlaylistEditor,
          ),
        ),
      ];
    }

    return [
      SliverList.builder(
        addAutomaticKeepAlives: false,
        itemCount: playlists.length,
        itemBuilder: (_, i) {
          final pl = playlists[i];
          return Padding(
            key: ValueKey<String>(pl.id),
            padding: const EdgeInsets.only(bottom: 10),
            child: _PlaylistCardRow(
              playlist: pl,
              onOpen: () => widget.onOpenPlaylist(pl.id),
              onPlay: pl.entries.isEmpty
                  ? null
                  : () => onPlayTracks(
                      pl.entries.map((e) => e.track).toList(growable: false),
                    ),
              onEdit: pl.isReadOnly
                  ? null
                  : () => controller.openEditPlaylistEditor(pl),
              onExport: () => controller.exportPlaylistPayload(pl),
              onDelete: pl.isReadOnly
                  ? null
                  : () => controller.requestDeletePlaylist(pl),
            ),
          );
        },
      ),
    ];
  }

  List<Widget> _buildSavedSongsTabSlivers({
    required VynThemeData theme,
    required LibraryUiState libState,
    required ContentSettingsEntity contentFilter,
    required LibraryController controller,
    required void Function(List<TrackEntity> tracks, {int startIndex})
    onPlayTracks,
    required String? currentTrackId,
  }) {
    final items = libState.activeSavedTracks
        .where(
          (e) => !contentFilter.hidesTrack(
            e.track.id,
            isExplicit: e.track.explicit,
          ),
        )
        .toList(growable: false);
    final colors = theme.colors;
    final filterBar = SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _LibraryTabChip(
              key: const Key('library-saved-filter-all'),
              label: 'All saved',
              selected: !libState.savedFilterLikedOnly,
              onPressed: () => controller.setSavedFilterLikedOnly(false),
            ),
            _LibraryTabChip(
              key: const Key('library-saved-filter-liked'),
              label: 'Liked songs',
              selected: libState.savedFilterLikedOnly,
              onPressed: () => controller.setSavedFilterLikedOnly(true),
            ),
          ],
        ),
      ),
    );

    if (items.isEmpty) {
      return [
        filterBar,
        SliverToBoxAdapter(
          child: _EmptyStateCard(
            key: const Key('library-saved-empty'),
            icon: VynIconId.heart,
            title: libState.savedFilterLikedOnly
                ? 'No liked songs in this scope'
                : 'No saved songs yet',
            body:
                'Likes and saved songs stay in their chosen scope. Metadata saves never claim offline availability until downloaded or imported.',
          ),
        ),
      ];
    }

    return [
      filterBar,
      SliverList.builder(
        addAutomaticKeepAlives: false,
        itemCount: items.length,
        itemBuilder: (_, i) {
          final item = items[i];
          return Padding(
            key: ValueKey<String>(item.track.id),
            padding: const EdgeInsets.only(bottom: 8),
            child: _SavedTrackRow(
              item: item,
              isCurrent: currentTrackId == item.track.id,
              onPlay: () => onPlayTracks(
                items.map((e) => e.track).toList(growable: false),
                startIndex: i,
              ),
              onToggleLike: libState.activeScope ==
                      LibraryIdentityScope.deviceLocal
                  ? () => unawaited(
                      controller.performDeviceAction(
                        DeviceActionKind.like,
                        track: item.track,
                        accentArgb: item.accentArgb,
                      ),
                    )
                  : null,
              onAddToFirstPlaylist:
                  libState.activeScope == LibraryIdentityScope.deviceLocal &&
                      libState.snapshot.devicePlaylists.isNotEmpty
                  ? () => unawaited(
                      controller.performDeviceAction(
                        DeviceActionKind.add,
                        track: item.track,
                        targetPlaylistId:
                            libState.snapshot.devicePlaylists.first.id,
                      ),
                    )
                  : null,
              colors: colors,
            ),
          );
        },
      ),
    ];
  }

  List<Widget> _buildAlbumsTabSlivers({
    required VynThemeData theme,
    required List<AlbumSummaryEntity> albums,
  }) {
    if (albums.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: _EmptyStateCard(
            key: Key('library-albums-empty'),
            icon: VynIconId.disc3,
            title: 'No albums in this scope',
            body: 'Saved albums for this scope will appear here.',
          ),
        ),
      ];
    }
    return [
      SliverList.builder(
        addAutomaticKeepAlives: false,
        itemCount: albums.length,
        itemBuilder: (_, i) {
          final album = albums[i];
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _CollectionRowCard(
              key: Key('library-album-${album.id}'),
              accentArgb: album.accentArgb,
              icon: VynIconId.disc3,
              title: album.title,
              subtitle: '${album.artistName} · ${album.year}',
              onPressed: () => widget.onOpenAlbum(album.id),
            ),
          );
        },
      ),
    ];
  }

  List<Widget> _buildArtistsTabSlivers({
    required VynThemeData theme,
    required List<ArtistSummaryEntity> artists,
  }) {
    if (artists.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: _EmptyStateCard(
            key: Key('library-artists-empty'),
            icon: VynIconId.user,
            title: 'No artists in this scope',
            body: 'Artists saved in this scope will appear here.',
          ),
        ),
      ];
    }
    return [
      SliverList.builder(
        addAutomaticKeepAlives: false,
        itemCount: artists.length,
        itemBuilder: (_, i) {
          final artist = artists[i];
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _CollectionRowCard(
              key: Key('library-artist-${artist.id}'),
              accentArgb: artist.accentArgb,
              icon: VynIconId.user,
              title: artist.name,
              subtitle: artist.subtitle,
              onPressed: () => widget.onOpenArtist(artist.id),
            ),
          );
        },
      ),
    ];
  }

  List<Widget> _buildHistoryTabSlivers({
    required VynThemeData theme,
    required List<LibraryHistoryEntryEntity> history,
    required void Function(List<TrackEntity> tracks, {int startIndex})
    onPlayTracks,
    required String? currentTrackId,
  }) {
    final colors = theme.colors;
    if (history.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: _EmptyStateCard(
            key: Key('library-history-empty'),
            icon: VynIconId.history,
            title: 'No listening history yet',
            body: 'Tracks you play on this device appear here with play counts.',
          ),
        ),
      ];
    }
    return [
      SliverList.builder(
        addAutomaticKeepAlives: false,
        itemCount: history.length,
        itemBuilder: (_, i) {
          final entry = history[i];
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: DecoratedBox(
              key: Key('library-history-row-${entry.track.id}'),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: currentTrackId == entry.track.id
                      ? colors.accent
                      : colors.divider,
                ),
              ),
              child: VynPressable(
                semanticLabel:
                    'Play ${entry.track.title}, ${entry.playCount} plays',
                borderRadius: 14,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                onPressed: () => onPlayTracks(
                  history.map((e) => e.track).toList(growable: false),
                  startIndex: i,
                ),
                child: ExcludeSemantics(
                  child: Row(
                    children: [
                      _MiniAccentBadge(
                        accentArgb: entry.accentArgb,
                        icon: VynIconId.history,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.track.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.songTitle,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              entry.track.artistLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.artist,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: colors.divider),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          child: Text(
                            '${entry.playCount} plays',
                            style: theme.typography.timestamp.copyWith(
                              color: colors.textPrimary,
                            ),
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
    ];
  }

  List<Widget> _buildUploadsTabSlivers({
    required VynThemeData theme,
    required LibraryUiState libState,
    required ContentSettingsEntity contentFilter,
    required LibraryController controller,
    required void Function(List<TrackEntity> tracks, {int startIndex})
    onPlayTracks,
  }) {
    final uploads = libState.snapshot
        .uploadsFor(libState.activeScope)
        .where(
          (u) => !contentFilter.hidesTrack(
            u.track.id,
            isExplicit: u.track.explicit,
          ),
        )
        .toList(growable: false);
    final colors = theme.colors;
    if (uploads.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: _EmptyStateCard(
            key: Key('library-uploads-empty'),
            icon: VynIconId.upload,
            title: 'No uploads in this scope',
            body: 'Uploaded audio files will appear here.',
          ),
        ),
      ];
    }

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _VynPillButton(
                key: const Key('library-uploads-select-toggle'),
                icon: VynIconId.listChecks,
                label: libState.uploadSelectionMode
                    ? 'Cancel selection'
                    : 'Select uploads',
                emphasized: libState.uploadSelectionMode,
                onPressed: controller.toggleUploadSelectionMode,
              ),
              if (libState.uploadSelectionMode)
                _VynPillButton(
                  key: const Key('library-uploads-delete-selected'),
                  icon: VynIconId.trash2,
                  label: 'Delete (${libState.selectedUploadIds.length})',
                  destructive: true,
                  onPressed: controller.requestDeleteSelectedUploads,
                ),
            ],
          ),
        ),
      ),
      SliverList.builder(
        addAutomaticKeepAlives: false,
        itemCount: uploads.length,
        itemBuilder: (_, i) {
          final upload = uploads[i];
          final selected = libState.selectedUploadIds.contains(upload.id);
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: DecoratedBox(
              key: Key('library-upload-row-${upload.id}'),
              decoration: BoxDecoration(
                color: selected ? colors.surfaceElevated : colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected ? colors.accent : colors.divider,
                  width: selected ? 1.5 : 1.0,
                ),
              ),
              child: VynPressable(
                selected: selected,
                semanticLabel: libState.uploadSelectionMode
                    ? '${selected ? "Deselect" : "Select"} upload ${upload.track.title}'
                    : 'Play upload ${upload.track.title}',
                borderRadius: 14,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                onPressed: () {
                  if (libState.uploadSelectionMode) {
                    controller.toggleUploadSelection(upload.id);
                  } else {
                    onPlayTracks(
                      uploads.map((e) => e.track).toList(growable: false),
                      startIndex: i,
                    );
                  }
                },
                child: ExcludeSemantics(
                  child: Row(
                    children: [
                      VynIcon.id(
                        libState.uploadSelectionMode
                            ? (selected
                                  ? VynIconId.check
                                  : VynIconId.listChecks)
                            : VynIconId.upload,
                        variant: selected
                            ? VynIconVariant.selected
                            : VynIconVariant.outline,
                        size: 20,
                        color: selected ? colors.accent : colors.textPrimary,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              upload.track.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.songTitle,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${upload.formatLabel} · ${_formatBytes(upload.sizeBytes)}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.caption.copyWith(
                                color: colors.textSecondary,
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
        },
      ),
    ];
  }

  Widget _buildPlaylistEditorPanel(
    BuildContext context, {
    required VynThemeData theme,
    required LibraryUiState libState,
    required LibraryController controller,
  }) {
    final isEdit = libState.editorMode == LibraryEditorMode.editPlaylist;
    final colors = theme.colors;

    return VynGlassSurface(
      key: const Key('library-playlist-editor-panel'),
      role: VynGlassRole.sheet,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isEdit ? 'Edit playlist' : 'New playlist',
                  style: theme.typography.sectionTitle,
                ),
              ),
              VynPressable(
                key: const Key('library-editor-close'),
                semanticLabel: 'Close playlist editor',
                borderRadius: 999,
                onPressed: controller.closeEditor,
                child: VynIcon.id(
                  VynIconId.x,
                  size: 18,
                  color: colors.textPrimary,
                  excludeFromSemantics: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _VynTextFieldBox(
            fieldKey: const Key('library-editor-title-input'),
            editableKey: _titleKey,
            controller: _titleController,
            focusNode: _titleFocus,
            label: 'Title',
            placeholder: 'Playlist title',
          ),
          const SizedBox(height: 10),
          _VynTextFieldBox(
            fieldKey: const Key('library-editor-description-input'),
            editableKey: _descKey,
            controller: _descController,
            focusNode: _descFocus,
            label: 'Description',
            placeholder: 'Optional notes for this playlist',
          ),
          const SizedBox(height: 10),
          _VynTextFieldBox(
            fieldKey: const Key('library-editor-cover-label-input'),
            editableKey: _coverLabelKey,
            controller: _coverLabelController,
            focusNode: _coverLabelFocus,
            label: 'Custom cover badge (up to 3 chars)',
            placeholder: 'e.g. MF',
          ),
          const SizedBox(height: 10),
          Text(
            'Custom cover color',
            style: theme.typography.caption.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final swatch in kVynPlaylistCoverSwatches)
                VynPressable(
                  key: Key(
                    'library-cover-swatch-${swatch.toRadixString(16)}',
                  ),
                  selected: libState.editorDraftAccentArgb == swatch,
                  semanticLabel: 'Select cover accent color',
                  borderRadius: 999,
                  onPressed: () => controller.setEditorAccent(swatch),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color(swatch),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: libState.editorDraftAccentArgb == swatch
                            ? colors.textPrimary
                            : colors.divider,
                        width: libState.editorDraftAccentArgb == swatch
                            ? 2.5
                            : 1.0,
                      ),
                    ),
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: libState.editorDraftAccentArgb == swatch
                          ? Center(
                              child: VynIcon.id(
                                VynIconId.check,
                                size: 14,
                                color: VynContrastUtils.onColorFor(
                                  Color(swatch),
                                  highContrast: theme.highContrast,
                                ),
                                excludeFromSemantics: true,
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              _VynPillButton(
                key: const Key('library-editor-cancel'),
                icon: VynIconId.x,
                label: 'Cancel',
                onPressed: controller.closeEditor,
              ),
              _VynPillButton(
                key: const Key('library-editor-save'),
                icon: VynIconId.check,
                label: isEdit ? 'Save changes' : 'Create playlist',
                emphasized: true,
                onPressed: () {
                  if (isEdit && libState.editingPlaylistId != null) {
                    unawaited(
                      controller.updatePlaylist(
                        playlistId: libState.editingPlaylistId!,
                        title: _titleController.text,
                        description: _descController.text,
                        customCoverAccentArgb: libState.editorDraftAccentArgb,
                        customCoverLabel: _coverLabelController.text,
                      ),
                    );
                  } else {
                    unawaited(
                      controller.createPlaylist(
                        title: _titleController.text,
                        description: _descController.text,
                        customCoverAccentArgb: libState.editorDraftAccentArgb,
                        customCoverLabel: _coverLabelController.text,
                      ),
                    );
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildImportExportPanel(
    BuildContext context, {
    required VynThemeData theme,
    required LibraryUiState libState,
    required LibraryController controller,
  }) {
    final colors = theme.colors;
    return VynGlassSurface(
      key: const Key('library-import-export-panel'),
      role: VynGlassRole.sheet,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Import / Export playlist',
                  style: theme.typography.sectionTitle,
                ),
              ),
              VynPressable(
                key: const Key('library-import-export-close'),
                semanticLabel: 'Close import export panel',
                borderRadius: 999,
                onPressed: controller.closeEditor,
                child: VynIcon.id(
                  VynIconId.x,
                  size: 18,
                  color: colors.textPrimary,
                  excludeFromSemantics: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Metadata-only interchange (M3U, CSV, Apple XML). Imported entries stay on this device and never open or play media automatically.',
            style: theme.typography.caption.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final fmt in PlaylistExchangeFormat.values)
                _LibraryTabChip(
                  key: Key('library-format-${fmt.name}'),
                  label: fmt.label,
                  selected: libState.exchangeFormat == fmt,
                  onPressed: () => controller.setExchangeFormat(fmt),
                ),
            ],
          ),
          const SizedBox(height: 10),
          _VynTextFieldBox(
            fieldKey: const Key('library-import-payload-input'),
            editableKey: _importKey,
            controller: _importPayloadController,
            focusNode: _importFocus,
            label: 'Paste ${libState.exchangeFormat.label} payload to import',
            placeholder: '#EXTM3U ... or CSV / Apple XML',
            maxLines: 5,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _VynPillButton(
                key: const Key('library-import-submit-btn'),
                icon: VynIconId.download,
                label: 'Import as device playlist',
                emphasized: true,
                onPressed: () => unawaited(
                  controller.importPlaylistPayload(
                    format: libState.exchangeFormat,
                    rawPayload: _importPayloadController.text,
                  ),
                ),
              ),
              if (libState.activePlaylists.isNotEmpty)
                _VynPillButton(
                  key: const Key('library-export-first-btn'),
                  icon: VynIconId.copy,
                  label: 'Export "${libState.activePlaylists.first.title}"',
                  onPressed: () => controller.exportPlaylistPayload(
                    libState.activePlaylists.first,
                    format: libState.exchangeFormat,
                  ),
                ),
            ],
          ),
          if (libState.importSummary != null) ...[
            const SizedBox(height: 8),
            Text(
              libState.importSummary!,
              key: const Key('library-import-summary'),
              style: theme.typography.bodySmall.copyWith(
                color: colors.success,
              ),
            ),
          ],
          if (libState.exportedPayload != null) ...[
            const SizedBox(height: 10),
            DecoratedBox(
              key: const Key('library-exported-preview'),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.divider),
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Exported ${libState.exchangeFormat.label} · ${libState.exportedPlaylistTitle ?? ''}',
                      style: theme.typography.caption.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      libState.exportedPayload!,
                      maxLines: 8,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.timestamp.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _tabLabel(LibraryTabKind tab) => switch (tab) {
    LibraryTabKind.playlists => 'Playlists',
    LibraryTabKind.saved => 'Saved',
    LibraryTabKind.songs => 'Songs',
    LibraryTabKind.albums => 'Albums',
    LibraryTabKind.artists => 'Artists',
    LibraryTabKind.history => 'History',
    LibraryTabKind.uploads => 'Uploads',
  };

  static String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }
}

class _ScopeOptionChip extends StatelessWidget {
  const _ScopeOptionChip({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final VynIconId icon;
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    return VynPressable(
      selected: selected,
      semanticLabel: label,
      borderRadius: 12,
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? colors.surfaceElevated : const Color(0x00000000),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? (theme.highContrast ? colors.textPrimary : colors.accent)
                  : colors.divider,
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                VynIcon.id(
                  icon,
                  variant: selected
                      ? VynIconVariant.selected
                      : VynIconVariant.outline,
                  size: 16,
                  color: selected ? colors.accent : colors.textSecondary,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.bodySmall.copyWith(
                      color: selected
                          ? colors.textPrimary
                          : colors.textSecondary,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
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

class _LibraryTabChip extends StatelessWidget {
  const _LibraryTabChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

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
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.bodySmall.copyWith(
                color: selected ? colors.textPrimary : colors.textSecondary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VynPillButton extends StatelessWidget {
  const _VynPillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.emphasized = false,
    this.destructive = false,
    this.unboundedWidth = false,
  });

  final VynIconId icon;
  final String label;
  final VoidCallback onPressed;
  final bool emphasized;
  final bool destructive;
  final bool unboundedWidth;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final bg = colors.surfaceElevated;
    final borderColor = destructive
        ? colors.error
        : (emphasized
              ? (theme.highContrast ? colors.textPrimary : colors.accent)
              : colors.divider);
    final iconColor = destructive
        ? colors.error
        : (emphasized ? colors.accent : colors.textPrimary);

    final textWidget = Text(
      label,
      maxLines: unboundedWidth ? 1 : 2,
      softWrap: !unboundedWidth,
      overflow: TextOverflow.ellipsis,
      style: theme.typography.bodySmall.copyWith(
        color: colors.textPrimary,
        fontWeight: emphasized ? FontWeight.w600 : FontWeight.w500,
      ),
    );

    return VynPressable(
      semanticLabel: label,
      borderRadius: 999,
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: borderColor,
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
                  color: iconColor,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 6),
                if (unboundedWidth) textWidget else Flexible(child: textWidget),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    super.key,
    required this.message,
    required this.isError,
    required this.onDismiss,
  });

  final String message;
  final bool isError;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final border = isError ? colors.error : colors.accent;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: border,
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
                style: theme.typography.bodySmall.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
            VynPressable(
              semanticLabel: 'Dismiss status message',
              borderRadius: 999,
              onPressed: onDismiss,
              child: VynIcon.id(
                VynIconId.x,
                size: 16,
                color: colors.textPrimary,
                excludeFromSemantics: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConfirmationPanel extends StatelessWidget {
  const _ConfirmationPanel({
    required this.confirmation,
    required this.controller,
  });

  final PendingLibraryConfirmation confirmation;
  final LibraryController controller;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;

    final String title;
    final String body;
    final List<Widget> buttons;

    switch (confirmation) {
      case ConfirmDeletePlaylist(:final playlistTitle):
        title = 'Delete "$playlistTitle"?';
        body =
            'This removes the playlist from its current scope. Downloaded or local audio files are not erased.';
        buttons = [
          _VynPillButton(
            key: const Key('library-confirm-cancel'),
            icon: VynIconId.x,
            label: 'Cancel',
            onPressed: controller.cancelConfirmation,
          ),
          _VynPillButton(
            key: const Key('library-confirm-delete-playlist'),
            icon: VynIconId.trash2,
            label: 'Delete playlist',
            destructive: true,
            onPressed: () => unawaited(controller.confirmDeletePlaylist()),
          ),
        ];
      case ConfirmAddDuplicates(:final playlistTitle, :final duplicateTracks):
        title = 'Already in "$playlistTitle"';
        body =
            '${duplicateTracks.length} track(s) are already in this playlist. Choose whether to add duplicates or skip them.';
        buttons = [
          _VynPillButton(
            key: const Key('library-confirm-cancel'),
            icon: VynIconId.x,
            label: 'Cancel',
            onPressed: controller.cancelConfirmation,
          ),
          _VynPillButton(
            key: const Key('library-confirm-skip-duplicates'),
            icon: VynIconId.check,
            label: 'Skip duplicates',
            onPressed: () => unawaited(
              controller.resolveDuplicateConfirmation(includeDuplicates: false),
            ),
          ),
          _VynPillButton(
            key: const Key('library-confirm-add-duplicates'),
            icon: VynIconId.listPlus,
            label: 'Add anyway',
            emphasized: true,
            onPressed: () => unawaited(
              controller.resolveDuplicateConfirmation(includeDuplicates: true),
            ),
          ),
        ];
      case ConfirmDeleteUploads(:final count):
        title = 'Delete $count upload(s)?';
        body = 'Confirm removal of the selected uploads from this scope.';
        buttons = [
          _VynPillButton(
            key: const Key('library-confirm-cancel'),
            icon: VynIconId.x,
            label: 'Cancel',
            onPressed: controller.cancelConfirmation,
          ),
          _VynPillButton(
            key: const Key('library-confirm-delete-uploads'),
            icon: VynIconId.trash2,
            label: 'Delete uploads',
            destructive: true,
            onPressed: () => unawaited(controller.confirmDeleteUploads()),
          ),
        ];
      case ConfirmPromoteToAccount(:final preview):
        title = 'Copy device saves to ${preview.targetAccountHandle}?';
        body =
            'Copies ${preview.playlistCount} playlist(s) and ${preview.savedTrackCount} saved song(s) (${preview.likedTrackCount} liked) to Account metadata. Device-local originals are kept intact.';
        buttons = [
          _VynPillButton(
            key: const Key('library-confirm-cancel'),
            icon: VynIconId.x,
            label: 'Cancel',
            onPressed: controller.cancelConfirmation,
          ),
          _VynPillButton(
            key: const Key('library-confirm-promote-account'),
            icon: VynIconId.upload,
            label: 'Confirm copy',
            emphasized: true,
            onPressed: () =>
                unawaited(controller.confirmPromoteDeviceToAccount()),
          ),
        ];
    }

    return VynGlassSurface(
      key: const Key('library-confirmation-panel'),
      role: VynGlassRole.sheet,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: theme.typography.songTitle.copyWith(
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: theme.typography.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: buttons,
          ),
        ],
      ),
    );
  }
}

class _PlaylistCardRow extends StatelessWidget {
  const _PlaylistCardRow({
    required this.playlist,
    required this.onOpen,
    required this.onPlay,
    required this.onEdit,
    required this.onExport,
    required this.onDelete,
  });

  final LibraryPlaylistEntity playlist;
  final VoidCallback onOpen;
  final VoidCallback? onPlay;
  final VoidCallback? onEdit;
  final VoidCallback onExport;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final coverBg = Color(playlist.customCoverAccentArgb);
    final coverInk = VynContrastUtils.onColorFor(
      coverBg,
      highContrast: theme.highContrast,
    );

    return DecoratedBox(
      key: Key('library-playlist-card-${playlist.id}'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colors.divider,
          width: theme.highContrast ? 1.5 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            VynPressable(
              semanticLabel: 'Open playlist ${playlist.title}',
              borderRadius: 12,
              onPressed: onOpen,
              child: ExcludeSemantics(
                child: Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: coverBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: SizedBox(
                        width: 52,
                        height: 52,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              playlist.customCoverLabel ?? 'PL',
                              maxLines: 1,
                              style: theme.typography.songTitle.copyWith(
                                color: coverInk,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            playlist.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.songTitle,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${playlist.trackCount} track(s) · ${playlist.scope == LibraryIdentityScope.deviceLocal ? "On this device" : "Account"}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.caption.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                          if (playlist.description.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              playlist.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.bodySmall,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (onPlay != null)
                  _VynPillButton(
                    key: Key('library-playlist-play-${playlist.id}'),
                    icon: VynIconId.play,
                    label: 'Play',
                    emphasized: true,
                    onPressed: onPlay!,
                  ),
                if (onEdit != null)
                  _VynPillButton(
                    key: Key('library-playlist-edit-${playlist.id}'),
                    icon: VynIconId.settingsPaintbrush,
                    label: 'Edit',
                    onPressed: onEdit!,
                  ),
                _VynPillButton(
                  key: Key('library-playlist-export-${playlist.id}'),
                  icon: VynIconId.copy,
                  label: 'Export',
                  onPressed: onExport,
                ),
                if (onDelete != null)
                  _VynPillButton(
                    key: Key('library-playlist-delete-${playlist.id}'),
                    icon: VynIconId.trash2,
                    label: 'Delete',
                    destructive: true,
                    onPressed: onDelete!,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SavedTrackRow extends StatelessWidget {
  const _SavedTrackRow({
    required this.item,
    required this.isCurrent,
    required this.onPlay,
    required this.onToggleLike,
    required this.onAddToFirstPlaylist,
    required this.colors,
  });

  final LibrarySavedTrackEntity item;
  final bool isCurrent;
  final VoidCallback onPlay;
  final VoidCallback? onToggleLike;
  final VoidCallback? onAddToFirstPlaylist;
  final VynColorTokens colors;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final ownershipIcon = switch (item.ownership) {
      MediaOwnershipKind.downloadedOffline => VynIconId.download,
      MediaOwnershipKind.localImported => VynIconId.folderOpen,
      MediaOwnershipKind.cachedEvictable => VynIconId.disc3,
      MediaOwnershipKind.savedCopy => VynIconId.check,
      MediaOwnershipKind.savedToPlaylist => VynIconId.library,
      MediaOwnershipKind.metadataOnly => VynIconId.music,
    };

    return DecoratedBox(
      key: Key('library-saved-track-${item.track.id}'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isCurrent ? colors.accent : colors.divider,
          width: (isCurrent || theme.highContrast) ? 1.5 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: VynPressable(
                    semanticLabel:
                        'Play ${item.track.title}, ${item.ownership.displayLabel}',
                    borderRadius: 10,
                    onPressed: onPlay,
                    child: ExcludeSemantics(
                      child: Row(
                        children: [
                          _MiniAccentBadge(
                            accentArgb: item.accentArgb,
                            icon: ownershipIcon,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.track.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.typography.songTitle,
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
                        ],
                      ),
                    ),
                  ),
                ),
                if (onToggleLike != null)
                  VynPressable(
                    key: Key('library-like-btn-${item.track.id}'),
                    selected: item.isLiked,
                    semanticLabel: item.isLiked
                        ? 'Unlike ${item.track.title} on this device'
                        : 'Like ${item.track.title} on this device',
                    borderRadius: 999,
                    onPressed: onToggleLike,
                    child: VynIcon.id(
                      VynIconId.heart,
                      variant: item.isLiked
                          ? VynIconVariant.filled
                          : VynIconVariant.outline,
                      size: 20,
                      color: item.isLiked
                          ? colors.accent
                          : colors.textSecondary,
                      excludeFromSemantics: true,
                    ),
                  ),
                if (onAddToFirstPlaylist != null)
                  VynPressable(
                    key: Key('library-add-pl-btn-${item.track.id}'),
                    semanticLabel: 'Add ${item.track.title} to playlist',
                    borderRadius: 999,
                    onPressed: onAddToFirstPlaylist,
                    child: VynIcon.id(
                      VynIconId.listPlus,
                      size: 20,
                      color: colors.textPrimary,
                      excludeFromSemantics: true,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                _ProvenanceTag(
                  icon: ownershipIcon,
                  label: item.ownership.displayLabel,
                ),
                _ProvenanceTag(
                  icon: item.isOfflinePlayable
                      ? VynIconId.check
                      : VynIconId.link,
                  label: item.isOfflinePlayable
                      ? 'Offline verified'
                      : 'Metadata only (not offline)',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ProvenanceTag extends StatelessWidget {
  const _ProvenanceTag({required this.icon, required this.label});

  final VynIconId icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.divider),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            VynIcon.id(
              icon,
              size: 13,
              color: colors.textSecondary,
              excludeFromSemantics: true,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.caption.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CollectionRowCard extends StatelessWidget {
  const _CollectionRowCard({
    super.key,
    required this.accentArgb,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onPressed,
  });

  final int accentArgb;
  final VynIconId icon;
  final String title;
  final String subtitle;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.divider),
      ),
      child: VynPressable(
        semanticLabel: title,
        borderRadius: 14,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        onPressed: onPressed,
        child: ExcludeSemantics(
          child: Row(
            children: [
              _MiniAccentBadge(accentArgb: accentArgb, icon: icon),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.songTitle,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.artist,
                    ),
                  ],
                ),
              ),
              VynIcon.id(
                VynIconId.chevronRight,
                size: 18,
                color: colors.textSecondary,
                excludeFromSemantics: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniAccentBadge extends StatelessWidget {
  const _MiniAccentBadge({required this.accentArgb, required this.icon});

  final int accentArgb;
  final VynIconId icon;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final bg = Color(accentArgb);
    final fg = VynContrastUtils.onColorFor(
      bg,
      highContrast: theme.highContrast,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: SizedBox(
        width: 40,
        height: 40,
        child: Center(
          child: VynIcon.id(
            icon,
            size: 20,
            color: fg,
            excludeFromSemantics: true,
          ),
        ),
      ),
    );
  }
}

class _EmptyStateCard extends StatelessWidget {
  const _EmptyStateCard({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.actionKey,
    this.onAction,
  });

  final VynIconId icon;
  final String title;
  final String body;
  final String? actionLabel;
  final Key? actionKey;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    return DecoratedBox(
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
              icon,
              size: 24,
              color: colors.accent,
              excludeFromSemantics: true,
            ),
            const SizedBox(height: 8),
            Text(title, style: theme.typography.sectionTitle),
            const SizedBox(height: 6),
            Text(body, style: theme.typography.bodySmall),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 12),
              _VynPillButton(
                key: actionKey,
                icon: VynIconId.check,
                label: actionLabel!,
                emphasized: true,
                onPressed: onAction!,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _VynTextFieldBox extends StatelessWidget {
  const _VynTextFieldBox({
    required this.fieldKey,
    required this.editableKey,
    required this.controller,
    required this.focusNode,
    required this.label,
    required this.placeholder,
    this.maxLines = 1,
  });

  final Key fieldKey;
  final GlobalKey<EditableTextState> editableKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String label;
  final String placeholder;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final minTarget = VynTouchTarget.minForContext(context);
    final placeholderColor = VynContrastUtils.ensureContrast(
      colors.textSecondary,
      colors.surface,
      minRatio: theme.highContrast ? 7.0 : 4.5,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.typography.caption.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: 4),
        Semantics(
          textField: true,
          label: label,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              focusNode.requestFocus();
              editableKey.currentState?.requestKeyboard();
            },
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: minTarget),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: colors.divider,
                    width: theme.highContrast ? 1.5 : 1.0,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: controller,
                    builder: (context, value, _) {
                      return Stack(
                        alignment: AlignmentDirectional.topStart,
                        children: [
                          if (value.text.isEmpty)
                            ExcludeSemantics(
                              child: IgnorePointer(
                                child: Text(
                                  placeholder,
                                  style: theme.typography.bodySmall.copyWith(
                                    color: placeholderColor,
                                  ),
                                ),
                              ),
                            ),
                          KeyedSubtree(
                            key: fieldKey,
                            child: EditableText(
                              key: editableKey,
                              controller: controller,
                              focusNode: focusNode,
                              style: theme.typography.body.copyWith(
                                color: colors.textPrimary,
                              ),
                              cursorColor: colors.accent,
                              backgroundCursorColor: colors.divider,
                              maxLines: maxLines,
                              textInputAction: maxLines > 1
                                  ? TextInputAction.newline
                                  : TextInputAction.done,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
