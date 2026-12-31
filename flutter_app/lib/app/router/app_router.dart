import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../design_system/design_system.dart';
import '../../features/player/domain/entities/playback_state.dart';
import '../providers/core_providers.dart';

/// Canonical Vyn route paths matching `mobile/AndroidManifest.xml` (`vyn://` deep links)
/// and `MIGRATION_PLAN.md` §3.2.
abstract final class AppRoutes {
  static const String home = '/home';
  static const String explore = '/explore';
  static const String search = '/search';
  static const String library = '/library';
  static const String nowPlaying = '/now-playing';
  static const String queue = '/queue';
  static const String settings = '/settings';

  /// Normalizes incoming `vyn://home|explore|search|library` deep-link URIs to router paths.
  static String normalizeDeepLink(Uri uri) {
    if (uri.scheme == 'vyn') {
      return switch (uri.host) {
        'home' => home,
        'explore' => explore,
        'search' => search,
        'library' => library,
        'now-playing' => nowPlaying,
        'queue' => queue,
        'settings' => settings,
        _ => home,
      };
    }
    final path = uri.path;
    return switch (path) {
      home || explore || search || library || nowPlaying || queue || settings =>
        path,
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
                  child: _VynTabShellView(
                    tabKey: Key('tab-home'),
                    counterKey: Key('tab-home-counter'),
                    title: 'Home',
                    subtitle: 'Discovery and listening shelves load in Phase 7.',
                    iconId: VynIconId.house,
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.explore,
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: _VynTabShellView(
                    tabKey: Key('tab-explore'),
                    title: 'Explore',
                    subtitle: 'Charts, genres, and new releases.',
                    iconId: VynIconId.compass,
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.search,
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: _VynTabShellView(
                    tabKey: Key('tab-search'),
                    title: 'Search',
                    subtitle: 'Find tracks, albums, artists, or recognize music.',
                    iconId: VynIconId.search,
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.library,
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: _VynTabShellView(
                    tabKey: Key('tab-library'),
                    title: 'Library',
                    subtitle: 'Saved playlists, offline downloads, and local files.',
                    iconId: VynIconId.library,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.nowPlaying,
        pageBuilder: (context, state) => const NoTransitionPage(
          child: _VynTabShellView(
            tabKey: Key('screen-now-playing'),
            title: 'Now Playing',
            subtitle: 'Artwork, lyrics, and audio transport.',
            iconId: VynIconId.disc3,
            standalone: true,
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.queue,
        pageBuilder: (context, state) => const NoTransitionPage(
          child: _VynTabShellView(
            tabKey: Key('screen-queue'),
            title: 'Queue',
            subtitle: 'Up next tracks and playback order.',
            iconId: VynIconId.listMusic,
            standalone: true,
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.settings,
        pageBuilder: (context, state) => const NoTransitionPage(
          child: _VynTabShellView(
            tabKey: Key('screen-settings'),
            title: 'Settings',
            subtitle: 'Themes, audio profiles, and app preferences.',
            iconId: VynIconId.settings,
            standalone: true,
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
            final theme = parentTheme.withTabletMetrics(layoutClass.isTablet);

            return VynTheme(
              data: theme,
              child: DefaultTextStyle(
                style: theme.typography.body,
                child: _buildForLayout(context, theme, layoutClass, hinge),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildForLayout(
    BuildContext context,
    VynThemeData theme,
    VynLayoutClass layoutClass,
    VynHingeGeometry hinge,
  ) {
    final currentIndex = widget.navigationShell.currentIndex;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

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
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: _VynMiniPlayerBar(compact: true),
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
    if (layoutClass.usesBottomDock) {
      final hPad = layoutClass == VynLayoutClass.xCompact ? 8.0 : 12.0;
      return Column(
        children: [
          Expanded(child: widget.navigationShell),
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 6),
            child: _VynMiniPlayerBar(
              compact: layoutClass == VynLayoutClass.xCompact,
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 8),
            child: _VynBottomNavDock(
              currentIndex: currentIndex,
              compact: layoutClass == VynLayoutClass.xCompact,
              onSelect: _selectBranch,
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
              const Padding(
                padding: EdgeInsetsDirectional.fromSTEB(12, 6, 12, 12),
                child: _VynMiniPlayerBar(compact: false),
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

/// Floating Liquid Glass Mini Player reading ONLY `playbackProvider` & `queueProvider`
/// slices. Progress ticks update [_PlaybackPositionReadout] independently so 10 Hz
/// position updates never rebuild the mini player or navigation shell.
class _VynMiniPlayerBar extends ConsumerWidget {
  const _VynMiniPlayerBar({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final playback = ref.watch(playbackProvider);
    final queue = ref.watch(queueProvider);
    final title = playback.currentTrack?.title ?? 'Idle';
    final isPlaying = playback.status == PlaybackStatus.playing;

    return VynGlassSurface(
      key: const Key('vyn-mini-player'),
      role: VynGlassRole.miniPlayer,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10.0 : 14.0,
        vertical: compact ? 6.0 : 8.0,
      ),
      child: Row(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colors.accentMuted,
              borderRadius: BorderRadius.circular(
                theme.radii.thumb.clamp(6.0, 12.0),
              ),
              border: Border.all(color: theme.colors.glassBorder),
            ),
            child: SizedBox(
              width: compact ? 34.0 : 40.0,
              height: compact ? 34.0 : 40.0,
              child: Center(
                child: VynIcon.id(
                  VynIconId.disc3,
                  size: compact ? 18.0 : 20.0,
                  color: theme.colors.accent,
                  excludeFromSemantics: true,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'state: ${playback.status.name} · $title · queue: ${queue.items.length}',
                  key: const Key('core-state'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.songTitle.copyWith(
                    fontSize:
                        compact ? 14.0 : theme.typography.songTitle.fontSize,
                  ),
                ),
                const SizedBox(height: 2),
                const _PlaybackPositionReadout(),
              ],
            ),
          ),
          const SizedBox(width: 6),
          VynPressable(
            key: const Key('mini-player-toggle'),
            semanticLabel: isPlaying ? 'Pause' : 'Play',
            borderRadius: 999.0,
            onPressed: () {
              // Phase 7 binds live playback commands via PlayerRepository use cases.
            },
            child: VynAnimatedIcon(
              kind: VynAnimatedIconKind.playPause,
              active: isPlaying,
              size: compact ? 20.0 : 22.0,
              color: theme.colors.textPrimary,
              excludeFromSemantics: true,
            ),
          ),
        ],
      ),
    );
  }
}

/// Isolated widget subscribed strictly to `playbackPositionProvider` (4–10 Hz ticks).
class _PlaybackPositionReadout extends ConsumerWidget {
  const _PlaybackPositionReadout();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final pos = ref.watch(playbackPositionProvider);
    return Text(
      '${pos.positionMs}/${pos.durationMs}ms',
      key: const Key('core-position'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.typography.timestamp,
    );
  }
}

/// Collapsible Queue/Now Playing glass panel shown on `xLarge >= 1200` tablets.
class _VynSecondaryQueuePane extends ConsumerWidget {
  const _VynSecondaryQueuePane({
    required this.expanded,
    required this.onToggle,
  });

  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final queue = ref.watch(queueProvider);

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
                Expanded(
                  child: queue.items.isEmpty
                      ? Text(
                          'Queue is empty. Play a song to populate Up Next.',
                          style: theme.typography.bodySmall,
                        )
                      : ListView.builder(
                          itemCount: queue.items.length,
                          itemBuilder: (context, index) {
                            final item = queue.items[index];
                            final isCurrent = queue.currentIndex == index;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8.0),
                              child: Row(
                                children: [
                                  VynIcon.id(
                                    isCurrent ? VynIconId.play : VynIconId.music,
                                    variant: isCurrent
                                        ? VynIconVariant.filled
                                        : VynIconVariant.outline,
                                    size: 16.0,
                                    color: isCurrent
                                        ? theme.colors.accent
                                        : theme.colors.textSecondary,
                                    excludeFromSemantics: true,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      item.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.typography.songTitle
                                          .copyWith(
                                            fontSize: 14.5,
                                            color: isCurrent
                                                ? theme.colors.accent
                                                : theme.colors.textPrimary,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _VynTabShellView extends StatefulWidget {
  const _VynTabShellView({
    required this.tabKey,
    required this.title,
    required this.subtitle,
    required this.iconId,
    this.counterKey,
    this.standalone = false,
  });

  final Key tabKey;
  final String title;
  final String subtitle;
  final VynIconId iconId;
  final Key? counterKey;
  final bool standalone;

  @override
  State<_VynTabShellView> createState() => _VynTabShellViewState();
}

class _VynTabShellViewState extends State<_VynTabShellView> {
  int _visits = 0;

  @override
  Widget build(BuildContext context) {
    final parentTheme = VynTheme.of(context);
    final body = LayoutBuilder(
      builder: (context, constraints) {
        final layoutClass = VynLayoutClass.fromWidth(constraints.maxWidth);
        final theme = widget.standalone
            ? parentTheme.withTabletMetrics(layoutClass.isTablet)
            : parentTheme;
        return ColoredBox(
          color: theme.colors.background,
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: layoutClass.horizontalPadding,
              vertical: theme.spacing.xl,
            ),
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: layoutClass.maxReadableWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        VynIcon.id(
                          widget.iconId,
                          variant: VynIconVariant.selected,
                          size: 24.0,
                          color: theme.colors.accent,
                          excludeFromSemantics: true,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            widget.title,
                            key: widget.tabKey,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.pageTitle,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.subtitle,
                      style: theme.typography.bodySmall,
                    ),
                    if (widget.counterKey != null) ...[
                      const SizedBox(height: 16),
                      VynPressable(
                        key: widget.counterKey,
                        semanticLabel: 'Increment branch state counter',
                        borderRadius: theme.radii.card.clamp(8.0, 16.0),
                        onPressed: () => setState(() => _visits++),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: theme.colors.surface,
                            borderRadius: BorderRadius.circular(
                              theme.radii.card.clamp(8.0, 16.0),
                            ),
                            border: Border.all(color: theme.colors.divider),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Text(
                              'state: $_visits',
                              style: theme.typography.timestamp.copyWith(
                                color: theme.colors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    if (!widget.standalone) return body;
    return ColoredBox(
      color: parentTheme.colors.background,
      child: SafeArea(child: body),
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
