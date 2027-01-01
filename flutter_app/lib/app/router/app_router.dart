import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../design_system/design_system.dart';
import '../../features/audio/presentation/screens/audio_dsp_screen.dart';
import '../../features/discovery/presentation/screens/album_detail_screen.dart';
import '../../features/discovery/presentation/screens/artist_detail_screen.dart';
import '../../features/discovery/presentation/screens/playlist_detail_screen.dart';
import '../../features/downloads/presentation/screens/cached_library_screen.dart';
import '../../features/downloads/presentation/screens/downloads_screen.dart';
import '../../features/explore/presentation/screens/explore_screen.dart';
import '../../features/home/presentation/screens/home_screen.dart';
import '../../features/library/presentation/screens/library_screen.dart';
import '../../features/library/presentation/screens/local_library_screen.dart';
import '../../features/library/presentation/screens/recap_screen.dart';
import '../../features/library/presentation/screens/recognized_history_screen.dart';
import '../../features/link/presentation/screens/link_screen.dart';
import '../../features/lyrics/presentation/widgets/karaoke_lyrics_pane.dart';
import '../../features/player/presentation/screens/now_playing_screen.dart';
import '../../features/player/presentation/widgets/vyn_expandable_player_host.dart';
import '../../features/player/presentation/widgets/vyn_mini_player.dart';
import '../../features/queue/presentation/widgets/vyn_queue_pane.dart';
import '../../features/recognition/presentation/screens/recognition_screen.dart';
import '../../features/search/presentation/screens/search_screen.dart';
import '../../features/settings/presentation/screens/settings_screen.dart';
import '../../features/transfer/presentation/screens/transfer_screen.dart';
import '../../features/transfer/presentation/screens/spotify_transfer_screen.dart';

/// Canonical Vyn route paths matching `mobile/AndroidManifest.xml` (`vyn://` deep links)
/// and `MIGRATION_PLAN.md` §3.2.
abstract final class AppRoutes {
  static const String home = '/home';
  static const String explore = '/explore';
  static const String search = '/search';
  static const String library = '/library';
  static const String libraryDownloads = '/library/downloads';
  static const String libraryCached = '/library/cached';
  static const String libraryLocal = '/library/local';
  static const String libraryRecognized = '/library/recognized';
  static const String libraryRecap = '/library/recap';
  static const String nowPlaying = '/now-playing';
  static const String audioDsp = '/audio';
  static const String queue = '/queue';
  static const String recognize = '/recognize';
  static const String link = '/link';
  static const String transfer = '/transfer';
  static const String spotifyTransfer = '/spotify-transfer';
  static const String settings = '/settings';
  static const String albumPath = '/album/:id';
  static const String artistPath = '/artist/:id';
  static const String playlistPath = '/playlist/:id';

  static String album(String id) => '/album/${Uri.encodeComponent(id)}';
  static String artist(String id) => '/artist/${Uri.encodeComponent(id)}';
  static String playlist(String id) => '/playlist/${Uri.encodeComponent(id)}';

  /// Normalizes incoming `vyn://home|explore|search|library|album/<id>|artist/<id>|playlist/<id>`
  /// deep-link URIs to canonical router paths.
  static String normalizeDeepLink(Uri uri) {
    if (uri.scheme == 'vyn') {
      final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if ((uri.host == 'album' ||
              uri.host == 'artist' ||
              uri.host == 'playlist') &&
          segments.isNotEmpty) {
        return '/${uri.host}/${Uri.encodeComponent(segments.first)}';
      }
      if (uri.host == 'library' && segments.isNotEmpty) {
        return switch (segments.first) {
          'downloads' => libraryDownloads,
          'cached' => libraryCached,
          'local' => libraryLocal,
          'recognized' => libraryRecognized,
          'recap' => libraryRecap,
          _ => library,
        };
      }
      return switch (uri.host) {
        'home' => home,
        'explore' => explore,
        'search' => search,
        'library' => library,
        'downloads' => libraryDownloads,
        'cached' => libraryCached,
        'local' => libraryLocal,
        'recognized' => libraryRecognized,
        'recap' => libraryRecap,
        'now-playing' => nowPlaying,
        'audio' => audioDsp,
        'queue' => queue,
        'recognize' => recognize,
        'link' => link,
        'transfer' => transfer,
        'spotify-transfer' => spotifyTransfer,
        'settings' => settings,
        _ => home,
      };
    }
    final path = uri.path;
    final pathSegs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (pathSegs.length == 2 &&
        (pathSegs.first == 'album' ||
            pathSegs.first == 'artist' ||
            pathSegs.first == 'playlist')) {
      return '/${pathSegs.first}/${Uri.encodeComponent(pathSegs[1])}';
    }
    return switch (path) {
      home ||
      explore ||
      search ||
      library ||
      libraryDownloads ||
      libraryCached ||
      libraryLocal ||
      libraryRecognized ||
      libraryRecap ||
      nowPlaying ||
      audioDsp ||
      queue ||
      recognize ||
      link ||
      transfer ||
      spotifyTransfer ||
      settings => path,
      _ => home,
    };
  }
}

/// Normalizes custom-scheme `vyn://<host>` deep links BEFORE `GoRouter`'s parser
/// strips the custom scheme and host into `/`.
class VynDeepLinkRouteInformationParser
    extends RouteInformationParser<RouteMatchList> {
  const VynDeepLinkRouteInformationParser(this._inner);

  final RouteInformationParser<RouteMatchList> _inner;

  RouteInformation _rewrite(RouteInformation info) {
    final uri = info.uri;
    if (uri.scheme == 'vyn') {
      final normalized = AppRoutes.normalizeDeepLink(uri);
      return RouteInformation(
        uri: Uri(
          path: normalized,
          queryParameters: uri.queryParameters.isEmpty
              ? null
              : uri.queryParameters,
        ),
        state: info.state,
      );
    }
    return info;
  }

  @override
  Future<RouteMatchList> parseRouteInformationWithDependencies(
    RouteInformation routeInformation,
    BuildContext context,
  ) =>
      _inner.parseRouteInformationWithDependencies(
        _rewrite(routeInformation),
        context,
      );

  @override
  Future<RouteMatchList> parseRouteInformation(
    RouteInformation routeInformation,
  ) =>
      _inner.parseRouteInformation(_rewrite(routeInformation));

  @override
  RouteInformation? restoreRouteInformation(RouteMatchList configuration) =>
      _inner.restoreRouteInformation(configuration);
}

GoRouter createAppRouter({String initialLocation = AppRoutes.home}) {
  final safeInitial = AppRoutes.normalizeDeepLink(Uri.parse(initialLocation));
  return GoRouter(
    initialLocation: safeInitial,
    redirect: (context, state) {
      if (state.uri.scheme == 'vyn') {
        return AppRoutes.normalizeDeepLink(state.uri);
      }
      if (state.uri.path.isEmpty || state.uri.path == '/') {
        return AppRoutes.home;
      }
      return null;
    },
    errorBuilder: (context, state) => _RouteNotFoundFallback(
      unknownPath: state.uri.toString(),
      onGoHome: () => GoRouter.of(context).go(AppRoutes.home),
    ),
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return _VynAppShellScaffold(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: HomeScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.explore,
                pageBuilder: (context, state) => NoTransitionPage(
                  child: ExploreScreen(
                    onOpenAlbum: (id) =>
                        GoRouter.of(context).push(AppRoutes.album(id)),
                    onOpenPlaylist: (id) =>
                        GoRouter.of(context).push(AppRoutes.playlist(id)),
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.search,
                pageBuilder: (context, state) => NoTransitionPage(
                  child: SearchScreen(
                    onOpenAlbum: (id) =>
                        GoRouter.of(context).push(AppRoutes.album(id)),
                    onOpenArtist: (id) =>
                        GoRouter.of(context).push(AppRoutes.artist(id)),
                    onOpenPlaylist: (id) =>
                        GoRouter.of(context).push(AppRoutes.playlist(id)),
                    onOpenRecognize: () =>
                        GoRouter.of(context).push(AppRoutes.recognize),
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.library,
                pageBuilder: (context, state) => NoTransitionPage(
                  child: LibraryScreen(
                    onOpenAlbum: (id) =>
                        GoRouter.of(context).push(AppRoutes.album(id)),
                    onOpenArtist: (id) =>
                        GoRouter.of(context).push(AppRoutes.artist(id)),
                    onOpenPlaylist: (id) =>
                        GoRouter.of(context).push(AppRoutes.playlist(id)),
                    onOpenDownloads: () =>
                        GoRouter.of(context).push(AppRoutes.libraryDownloads),
                    onOpenCached: () =>
                        GoRouter.of(context).push(AppRoutes.libraryCached),
                    onOpenLocalLibrary: () =>
                        GoRouter.of(context).push(AppRoutes.libraryLocal),
                    onOpenRecognized: () =>
                        GoRouter.of(context).push(AppRoutes.libraryRecognized),
                    onOpenRecap: () =>
                        GoRouter.of(context).push(AppRoutes.libraryRecap),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.nowPlaying,
        pageBuilder: (context, state) => NoTransitionPage(
          child: NowPlayingScreen(
            karaokePaneBuilder: (_) => const KaraokeLyricsPane(),
            queuePaneBuilder: (_) => const VynQueuePane(),
            onOpenAudioDsp: () => GoRouter.of(context).push(AppRoutes.audioDsp),
            onOpenArtist: (artistId) =>
                GoRouter.of(context).push(AppRoutes.artist(artistId)),
            onCollapse: () {
              final router = GoRouter.of(context);
              if (router.canPop()) {
                router.pop();
              } else {
                router.go(AppRoutes.home);
              }
            },
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.audioDsp,
        pageBuilder: (context, state) => NoTransitionPage(
          child: AudioDspScreen(
            onBack: () {
              final router = GoRouter.of(context);
              if (router.canPop()) {
                router.pop();
              } else {
                router.go(AppRoutes.nowPlaying);
              }
            },
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.queue,
        pageBuilder: (context, state) => NoTransitionPage(
          child: _VynStandaloneQueueScreen(
            onBack: () {
              final router = GoRouter.of(context);
              if (router.canPop()) {
                router.pop();
              } else {
                router.go(AppRoutes.home);
              }
            },
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.albumPath,
        pageBuilder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return NoTransitionPage(
            child: AlbumDetailScreen(
              albumId: id,
              onBack: () {
                final router = GoRouter.of(context);
                if (router.canPop()) {
                  router.pop();
                } else {
                  router.go(AppRoutes.home);
                }
              },
              onOpenArtist: (artistId) =>
                  GoRouter.of(context).push(AppRoutes.artist(artistId)),
            ),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.artistPath,
        pageBuilder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return NoTransitionPage(
            child: ArtistDetailScreen(
              artistId: id,
              onBack: () {
                final router = GoRouter.of(context);
                if (router.canPop()) {
                  router.pop();
                } else {
                  router.go(AppRoutes.home);
                }
              },
              onOpenAlbum: (albumId) =>
                  GoRouter.of(context).push(AppRoutes.album(albumId)),
              onOpenArtist: (artistId) =>
                  GoRouter.of(context).push(AppRoutes.artist(artistId)),
            ),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.playlistPath,
        pageBuilder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return NoTransitionPage(
            child: PlaylistDetailScreen(
              playlistId: id,
              onBack: () {
                final router = GoRouter.of(context);
                if (router.canPop()) {
                  router.pop();
                } else {
                  router.go(AppRoutes.home);
                }
              },
            ),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.libraryDownloads,
        pageBuilder: (context, state) => NoTransitionPage(
          child: DownloadsScreen(
            onBack: () {
              final router = GoRouter.of(context);
              if (router.canPop()) {
                router.pop();
              } else {
                router.go(AppRoutes.library);
              }
            },
            onOpenCached: () =>
                GoRouter.of(context).push(AppRoutes.libraryCached),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.libraryCached,
        pageBuilder: (context, state) => NoTransitionPage(
          child: CachedLibraryScreen(
            onBack: () {
              final router = GoRouter.of(context);
              if (router.canPop()) {
                router.pop();
              } else {
                router.go(AppRoutes.library);
              }
            },
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.libraryLocal,
        pageBuilder: (context, state) => NoTransitionPage(
          child: LocalLibraryScreen(
            onBack: () {
              final router = GoRouter.of(context);
              if (router.canPop()) {
                router.pop();
              } else {
                router.go(AppRoutes.library);
              }
            },
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.libraryRecognized,
        pageBuilder: (context, state) => NoTransitionPage(
          child: RecognizedHistoryScreen(
            onBack: () {
              final router = GoRouter.of(context);
              if (router.canPop()) {
                router.pop();
              } else {
                router.go(AppRoutes.library);
              }
            },
            onOpenRecognize: () =>
                GoRouter.of(context).push(AppRoutes.recognize),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.recognize,
        pageBuilder: (context, state) => NoTransitionPage(
          child: RecognitionScreen(
            onBack: () {
              final router = GoRouter.of(context);
              if (router.canPop()) {
                router.pop();
              } else {
                router.go(AppRoutes.home);
              }
            },
            onOpenHistory: () =>
                GoRouter.of(context).push(AppRoutes.libraryRecognized),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.link,
        pageBuilder: (context, state) => NoTransitionPage(
          child: LinkScreen(
            onBack: () {
              final router = GoRouter.of(context);
              if (router.canPop()) {
                router.pop();
              } else {
                router.go(AppRoutes.home);
              }
            },
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.transfer,
        pageBuilder: (context, state) => NoTransitionPage(
          child: TransferScreen(
            onBack: () {
              final router = GoRouter.of(context);
              if (router.canPop()) {
                router.pop();
              } else {
                router.go(AppRoutes.home);
              }
            },
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.spotifyTransfer,
        pageBuilder: (context, state) => NoTransitionPage(
          child: SpotifyTransferScreen(
            onBack: () {
              final router = GoRouter.of(context);
              if (router.canPop()) {
                router.pop();
              } else {
                router.go(AppRoutes.home);
              }
            },
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.libraryRecap,
        pageBuilder: (context, state) => NoTransitionPage(
          child: RecapScreen(
            onBack: () {
              final router = GoRouter.of(context);
              if (router.canPop()) {
                router.pop();
              } else {
                router.go(AppRoutes.library);
              }
            },
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.settings,
        pageBuilder: (context, state) => NoTransitionPage(
          child: SettingsScreen(
            onBack: () {
              final router = GoRouter.of(context);
              if (router.canPop()) {
                router.pop();
              } else {
                router.go(AppRoutes.home);
              }
            },
            onOpenAudioDsp: () => GoRouter.of(context).push(AppRoutes.audioDsp),
            onOpenDownloads: () =>
                GoRouter.of(context).push(AppRoutes.libraryDownloads),
            onOpenCached: () =>
                GoRouter.of(context).push(AppRoutes.libraryCached),
            onOpenNowPlaying: () =>
                GoRouter.of(context).push(AppRoutes.nowPlaying),
          ),
        ),
      ),
    ],
  );
}

typedef _NavTabSpec = ({String label, Key key, VynIconId icon});

const List<_NavTabSpec> _vynTabs = [
  (label: 'Home', key: Key('nav-home'), icon: VynIconId.house),
  (label: 'Explore', key: Key('nav-explore'), icon: VynIconId.compass),
  (label: 'Search', key: Key('nav-search'), icon: VynIconId.search),
  (label: 'Library', key: Key('nav-library'), icon: VynIconId.library),
];

/// Responsive Vyn Design System shell:
/// - Foldable vertical hinge (both panes `>= 180px`): physical hinge-aligned split
/// - `< 600`: floating Liquid Glass mini player + floating Liquid Glass bottom dock
/// - `600–839`: Liquid Glass navigation rail
/// - `840–1199`: Liquid Glass sidebar + main region
/// - `>= 1200`: sidebar + main region + collapsible right Queue glass pane
class _VynAppShellScaffold extends StatefulWidget {
  const _VynAppShellScaffold({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  State<_VynAppShellScaffold> createState() => _VynAppShellScaffoldState();
}

class _VynAppShellScaffoldState extends State<_VynAppShellScaffold> {
  bool _queuePaneExpanded = true;

  void _selectBranch(int index) {
    if (index != widget.navigationShell.currentIndex) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final parentTheme = VynTheme.of(context);
    // Capture SafeArea origin BEFORE SafeArea removes padding from child MediaQuery
    // so global displayFeatures align pixel-perfectly inside SafeArea.
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return VynExpandablePlayerHost(
      key: const Key('vyn-expandable-player-host'),
      karaokePaneBuilder: (_) => const KaraokeLyricsPane(),
      queuePaneBuilder: (_) => const VynQueuePane(),
      onOpenAudioDsp: () => GoRouter.of(context).push(AppRoutes.audioDsp),
      shellBuilder: (
        context,
        expandPlayer,
        onMiniDragStart,
        onMiniDragUpdate,
        onMiniDragEnd,
        onMiniDragCancel,
        expandProgress,
      ) {
        return ColoredBox(
          color: parentTheme.colors.background,
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final hinge = VynHingeGeometry.fromContext(
                  context,
                  constraints,
                  containerOrigin: safeOrigin,
                );
                final layoutClass = hinge.layoutClass;
                final theme = parentTheme.withTabletMetrics(
                  layoutClass.isTablet,
                );

                return VynTheme(
                  data: theme,
                  child: DefaultTextStyle(
                    style: theme.typography.body,
                    child: _buildForLayout(
                      context,
                      theme,
                      layoutClass,
                      hinge,
                      expandPlayer: expandPlayer,
                      onMiniDragStart: onMiniDragStart,
                      onMiniDragUpdate: onMiniDragUpdate,
                      onMiniDragEnd: onMiniDragEnd,
                      onMiniDragCancel: onMiniDragCancel,
                      expandProgress: expandProgress,
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildForLayout(
    BuildContext context,
    VynThemeData theme,
    VynLayoutClass layoutClass,
    VynHingeGeometry hinge, {
    required VoidCallback expandPlayer,
    required GestureDragStartCallback onMiniDragStart,
    required GestureDragUpdateCallback onMiniDragUpdate,
    required GestureDragEndCallback onMiniDragEnd,
    required GestureDragCancelCallback onMiniDragCancel,
    required double expandProgress,
  }) {
    final currentIndex = widget.navigationShell.currentIndex;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    Widget wrapMiniPlayer({required bool compact}) {
      return GestureDetector(
        key: const Key('vyn-mini-player-drag-surface'),
        behavior: HitTestBehavior.translucent,
        onVerticalDragStart: onMiniDragStart,
        onVerticalDragUpdate: onMiniDragUpdate,
        onVerticalDragEnd: onMiniDragEnd,
        onVerticalDragCancel: onMiniDragCancel,
        child: VynMiniPlayer(
          compact: compact,
          onExpand: expandPlayer,
        ),
      );
    }

    // 1. Foldable vertical hinge with two usable panes: pin physical left/right
    //    panes directly around the hinge dead-zone (safe under asymmetric hinges & RTL).
    final useVerticalHingeSplit = hinge.hasVerticalSplit &&
        hinge.leftPaneWidth >= 180.0 &&
        hinge.rightPaneWidth >= 180.0;
    if (useVerticalHingeSplit) {
      final navPaneWidth = isRtl ? hinge.rightPaneWidth : hinge.leftPaneWidth;
      final navPane = Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: _VynSidebarNav(
                currentIndex: currentIndex,
                railOnly: navPaneWidth < 220.0,
                onSelect: _selectBranch,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: wrapMiniPlayer(compact: true),
          ),
        ],
      );
      final physicalLeft = isRtl ? widget.navigationShell : navPane;
      final physicalRight = isRtl ? navPane : widget.navigationShell;

      return Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
          SizedBox(
            key: const Key('vyn-hinge-spacer'),
            width: hinge.hingeWidth,
          ),
          SizedBox(width: hinge.rightPaneWidth, child: physicalRight),
        ],
      );
    }

    // 2. Phone layout (< 600, including narrow/unusable vertical hinge):
    //    bottom glass dock + floating glass mini player.
    //    Bottom dock translates/fades out smoothly WITHOUT relayouting `navigationShell`
    //    or dropping `VynMiniPlayer` downward during upward swipe.
    if (layoutClass.usesBottomDock) {
      final hPad = layoutClass == VynLayoutClass.xCompact ? 8.0 : 12.0;
      final dockVisibility = (1.0 - expandProgress * 1.4).clamp(0.0, 1.0);
      final dockShiftY = (1.0 - dockVisibility) * 28.0;
      return Column(
        children: [
          Expanded(child: widget.navigationShell),
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 6),
            child: wrapMiniPlayer(
              compact: layoutClass == VynLayoutClass.xCompact,
            ),
          ),
          Transform.translate(
            offset: Offset(0, VynMotion.isReduced(context) ? 0.0 : dockShiftY),
            child: Opacity(
              opacity: dockVisibility,
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 8),
                child: _VynBottomNavDock(
                  currentIndex: currentIndex,
                  compact: layoutClass == VynLayoutClass.xCompact,
                  onSelect: _selectBranch,
                ),
              ),
            ),
          ),
        ],
      );
    }

    // 3. Tablet / Desktop-width layouts (>= 600): directional rail/sidebar +
    //    content + optional collapsible end-side Queue glass pane.
    final railOnly = layoutClass.usesNavigationRail;
    final showSecondaryPane = layoutClass.supportsSecondaryPane;
    final navWidth = railOnly
        ? 84.0
        : (layoutClass == VynLayoutClass.xLarge ? 236.0 : 216.0);
    // Asymmetric enter (260ms ease-out) vs exit (210ms ease-in) per MOTION_SPEC.md.
    final paneDuration = VynMotion.resolveDuration(
      context,
      _queuePaneExpanded
          ? VynMotionTokens.layoutResize
          : const Duration(milliseconds: 210),
    );
    final paneCurve = VynMotion.resolveCurve(
      context,
      _queuePaneExpanded ? VynCurves.enter : VynCurves.exit,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 0, 12),
          child: SizedBox(
            width: navWidth,
            child: _VynSidebarNav(
              currentIndex: currentIndex,
              railOnly: railOnly,
              onSelect: _selectBranch,
            ),
          ),
        ),
        Expanded(
          child: Column(
            children: [
              Expanded(child: widget.navigationShell),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 12, 12),
                child: wrapMiniPlayer(compact: false),
              ),
            ],
          ),
        ),
        if (showSecondaryPane)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(0, 12, 12, 12),
            child: AnimatedContainer(
              duration: paneDuration,
              curve: paneCurve,
              width: _queuePaneExpanded ? 296.0 : 68.0,
              child: _VynSecondaryQueuePane(
                expanded: _queuePaneExpanded,
                onToggle: () =>
                    setState(() => _queuePaneExpanded = !_queuePaneExpanded),
              ),
            ),
          ),
      ],
    );
  }
}

class _VynBottomNavDock extends StatelessWidget {
  const _VynBottomNavDock({
    required this.currentIndex,
    required this.compact,
    required this.onSelect,
  });

  final int currentIndex;
  final bool compact;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final iconSize = compact ? 20.0 : 22.0;

    return VynGlassSurface(
      key: const Key('vyn-bottom-dock'),
      role: VynGlassRole.navigationDock,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 4.0 : 8.0,
        vertical: 4.0,
      ),
      child: Row(
        children: [
          for (var i = 0; i < _vynTabs.length; i++)
            Expanded(
              child: _VynNavDockItem(
                tab: _vynTabs[i],
                selected: i == currentIndex,
                iconSize: iconSize,
                compact: compact,
                theme: theme,
                onPressed: () => onSelect(i),
              ),
            ),
        ],
      ),
    );
  }
}

class _VynNavDockItem extends StatelessWidget {
  const _VynNavDockItem({
    required this.tab,
    required this.selected,
    required this.iconSize,
    required this.compact,
    required this.theme,
    required this.onPressed,
  });

  final _NavTabSpec tab;
  final bool selected;
  final double iconSize;
  final bool compact;
  final VynThemeData theme;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? theme.colors.textPrimary
        : theme.colors.textSecondary;

    return VynPressable(
      key: tab.key,
      semanticLabel: tab.label,
      selected: selected,
      borderRadius: theme.radii.panel.clamp(10.0, 20.0),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 2.0 : 4.0,
        vertical: 2.0,
      ),
      onPressed: onPressed,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? theme.colors.accentMuted : const Color(0x00000000),
          borderRadius: BorderRadius.circular(12.0),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 4.0 : 8.0,
            vertical: 4.0,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              VynIcon.id(
                tab.icon,
                variant: selected
                    ? VynIconVariant.selected
                    : VynIconVariant.outline,
                size: iconSize,
                color: selected ? theme.colors.accent : color,
                excludeFromSemantics: true,
              ),
              const SizedBox(height: 2),
              Text(
                tab.label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.navigation.copyWith(
                  color: color,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VynSidebarNav extends StatelessWidget {
  const _VynSidebarNav({
    required this.currentIndex,
    required this.railOnly,
    required this.onSelect,
  });

  final int currentIndex;
  final bool railOnly;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return VynGlassSurface(
      key: railOnly
          ? const Key('vyn-nav-rail')
          : const Key('vyn-nav-sidebar'),
      role: VynGlassRole.navigationDock,
      padding: EdgeInsets.symmetric(
        horizontal: railOnly ? 6.0 : 12.0,
        vertical: 14.0,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: railOnly
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: railOnly ? 0.0 : 8.0,
                vertical: 6.0,
              ),
              child: Text(
                'Vyn',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: railOnly ? TextAlign.center : TextAlign.start,
                style: theme.typography.sectionTitle,
              ),
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < _vynTabs.length; i++) ...[
              _buildNavEntry(context, theme, i),
              const SizedBox(height: 4),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildNavEntry(BuildContext context, VynThemeData theme, int index) {
    final tab = _vynTabs[index];
    final selected = index == currentIndex;
    final fg = selected
        ? theme.colors.textPrimary
        : theme.colors.textSecondary;

    return VynPressable(
      key: tab.key,
      semanticLabel: tab.label,
      selected: selected,
      borderRadius: 12.0,
      onPressed: () => onSelect(index),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? theme.colors.accentMuted : const Color(0x00000000),
          borderRadius: BorderRadius.circular(10.0),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: railOnly ? 6.0 : 12.0,
            vertical: 10.0,
          ),
          child: railOnly
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    VynIcon.id(
                      tab.icon,
                      variant: selected
                          ? VynIconVariant.selected
                          : VynIconVariant.outline,
                      size: 22.0,
                      color: selected ? theme.colors.accent : fg,
                      excludeFromSemantics: true,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tab.label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.navigation.copyWith(color: fg),
                    ),
                  ],
                )
              : Row(
                  children: [
                    VynIcon.id(
                      tab.icon,
                      variant: selected
                          ? VynIconVariant.selected
                          : VynIconVariant.outline,
                      size: 22.0,
                      color: selected ? theme.colors.accent : fg,
                      excludeFromSemantics: true,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        tab.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.copyWith(
                          color: fg,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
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

/// Collapsible Queue/Now Playing glass panel shown on `xLarge >= 1200` tablets.
class _VynSecondaryQueuePane extends StatelessWidget {
  const _VynSecondaryQueuePane({
    required this.expanded,
    required this.onToggle,
  });

  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Gate full pane content on real animated width so mid-flight width
        // interpolation never overflows on narrow transition frames.
        final showContent = expanded && constraints.maxWidth >= 140.0;

        return VynGlassSurface(
          key: const Key('vyn-secondary-queue-pane'),
          role: VynGlassRole.sheet,
          padding: EdgeInsets.all(showContent ? 14.0 : 6.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: showContent
                    ? MainAxisAlignment.spaceBetween
                    : MainAxisAlignment.center,
                children: [
                  if (showContent) ...[
                    Expanded(
                      child: Text(
                        'Up next',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.sectionTitle.copyWith(
                          fontSize: 18,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  VynPressable(
                    key: const Key('vyn-toggle-queue-pane'),
                    semanticLabel: expanded
                        ? 'Collapse queue pane'
                        : 'Expand queue pane',
                    onPressed: onToggle,
                    child: VynIcon.id(
                      expanded ? VynIconId.chevronRight : VynIconId.chevronLeft,
                      size: 20.0,
                      excludeFromSemantics: true,
                    ),
                  ),
                ],
              ),
              if (showContent) ...[
                const SizedBox(height: 12),
                const Expanded(
                  child: VynQueuePane(showHeader: false),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _VynStandaloneQueueScreen extends StatelessWidget {
  const _VynStandaloneQueueScreen({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final parentTheme = VynTheme.of(context);
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('screen-queue'),
      color: parentTheme.colors.background,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hinge = VynHingeGeometry.fromContext(
              context,
              constraints,
              containerOrigin: safeOrigin,
            );
            final layoutClass = hinge.layoutClass;
            final theme = parentTheme.withTabletMetrics(layoutClass.isTablet);
            final isRtl = Directionality.of(context) == TextDirection.rtl;

            final headerRow = Row(
              children: [
                VynPressable(
                  key: const Key('standalone-queue-back'),
                  semanticLabel: 'Back',
                  onPressed: onBack,
                  child: VynIcon.id(
                    VynIconId.chevronLeft,
                    size: 22.0,
                    excludeFromSemantics: true,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Queue',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.pageTitle,
                  ),
                ),
              ],
            );

            final useVerticalHinge =
                hinge.hasVerticalSplit &&
                hinge.leftPaneWidth >= 220.0 &&
                hinge.rightPaneWidth >= 220.0;

            final Widget content;
            if (useVerticalHinge) {
              final infoPane = Padding(
                padding: EdgeInsets.all(layoutClass.horizontalPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    headerRow,
                    SizedBox(height: theme.spacing.sm),
                    Text(
                      'Up next tracks and playback order.',
                      style: theme.typography.bodySmall,
                    ),
                  ],
                ),
              );
              final listPane = Padding(
                padding: EdgeInsets.all(layoutClass.horizontalPadding),
                child: const VynQueuePane(showHeader: false),
              );
              final physicalLeft = isRtl ? listPane : infoPane;
              final physicalRight = isRtl ? infoPane : listPane;
              content = Row(
                textDirection: TextDirection.ltr,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
                  SizedBox(
                    key: const Key('vyn-hinge-spacer'),
                    width: hinge.hingeWidth,
                  ),
                  SizedBox(width: hinge.rightPaneWidth, child: physicalRight),
                ],
              );
            } else {
              content = Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: layoutClass.horizontalPadding,
                  vertical: theme.spacing.md,
                ),
                child: Align(
                  alignment: AlignmentDirectional.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: layoutClass.maxReadableWidth,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        headerRow,
                        SizedBox(height: theme.spacing.md),
                        const Expanded(
                          child: VynQueuePane(showHeader: false),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return VynTheme(
              data: theme,
              child: DefaultTextStyle(
                style: theme.typography.body,
                child: content,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RouteNotFoundFallback extends StatelessWidget {
  const _RouteNotFoundFallback({
    required this.unknownPath,
    required this.onGoHome,
  });

  final String unknownPath;
  final VoidCallback onGoHome;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return ColoredBox(
      color: theme.colors.background,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                VynIcon.id(
                  VynIconId.compass,
                  size: 32.0,
                  color: theme.colors.accent,
                  excludeFromSemantics: true,
                ),
                const SizedBox(height: 12),
                Text(
                  'Page not found',
                  key: const Key('route-error'),
                  style: theme.typography.sectionTitle,
                  textAlign: TextAlign.center,
                ),
                if (kDebugMode) ...[
                  const SizedBox(height: 6),
                  Text(
                    unknownPath,
                    style: theme.typography.caption,
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 16),
                VynPressable(
                  key: const Key('route-error-home'),
                  semanticLabel: 'Return Home',
                  borderRadius: 999.0,
                  onPressed: onGoHome,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colors.accent,
                      borderRadius: BorderRadius.circular(999.0),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      child: Text(
                        'Return Home',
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
      ),
    );
  }
}
