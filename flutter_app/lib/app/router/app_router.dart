import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
          return _AppShellScaffold(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: _TabPlaceholderScreen(
                    tabKey: Key('tab-home'),
                    counterKey: Key('tab-home-counter'),
                    title: 'Home',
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
                  child: _TabPlaceholderScreen(
                    tabKey: Key('tab-explore'),
                    title: 'Explore',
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
                  child: _TabPlaceholderScreen(
                    tabKey: Key('tab-search'),
                    title: 'Search',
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
                  child: _TabPlaceholderScreen(
                    tabKey: Key('tab-library'),
                    title: 'Library',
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
          child: _TabPlaceholderScreen(
            tabKey: Key('screen-now-playing'),
            title: 'Now Playing',
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.queue,
        pageBuilder: (context, state) => const NoTransitionPage(
          child: _TabPlaceholderScreen(
            tabKey: Key('screen-queue'),
            title: 'Queue',
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.settings,
        pageBuilder: (context, state) => const NoTransitionPage(
          child: _TabPlaceholderScreen(
            tabKey: Key('screen-settings'),
            title: 'Settings',
          ),
        ),
      ),
    ],
  );
}

/// Phase 5 architectural shell proving stateful tab preservation + isolated Riverpod slices.
/// Full Vyn Design System (colors, custom icons, glass, motion, responsive) arrives in Phase 6.
class _AppShellScaffold extends StatelessWidget {
  const _AppShellScaffold({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const _tabs = [
    (label: 'Home', key: Key('nav-home')),
    (label: 'Explore', key: Key('nav-explore')),
    (label: 'Search', key: Key('nav-search')),
    (label: 'Library', key: Key('nav-library')),
  ];

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF0E0E12),
      child: SafeArea(
        child: Column(
          children: [
            Expanded(child: navigationShell),
            const _MiniPlaybackStatusStrip(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (var i = 0; i < _tabs.length; i++)
                  GestureDetector(
                    key: _tabs[i].key,
                    onTap: () => navigationShell.goBranch(
                      i,
                      initialLocation: i == navigationShell.currentIndex,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 14,
                      ),
                      child: Text(
                        _tabs[i].label,
                        style: TextStyle(
                          color: i == navigationShell.currentIndex
                              ? const Color(0xFFFFFFFF)
                              : const Color(0xFF8E8E9E),
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Reads ONLY `playbackProvider` & `queueProvider` slices — progress ticks update
/// `playbackPositionProvider` separately so this strip avoids 10 Hz rebuild churn.
class _MiniPlaybackStatusStrip extends ConsumerWidget {
  const _MiniPlaybackStatusStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playbackProvider);
    final queue = ref.watch(queueProvider);
    final title = playback.currentTrack?.title ?? 'Idle';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'state: ${playback.status.name} · $title · queue: ${queue.items.length}',
              key: const Key('core-state'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFDCDCE8), fontSize: 13),
            ),
          ),
          const SizedBox(width: 8),
          const _PlaybackPositionReadout(),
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
    final pos = ref.watch(playbackPositionProvider);
    return Text(
      '${pos.positionMs}/${pos.durationMs}ms',
      key: const Key('core-position'),
      style: const TextStyle(color: Color(0xFF9A9AAE), fontSize: 12),
    );
  }
}

class _TabPlaceholderScreen extends StatefulWidget {
  const _TabPlaceholderScreen({
    required this.tabKey,
    required this.title,
    this.counterKey,
  });

  final Key tabKey;
  final String title;
  final Key? counterKey;

  @override
  State<_TabPlaceholderScreen> createState() => _TabPlaceholderScreenState();
}

class _TabPlaceholderScreenState extends State<_TabPlaceholderScreen> {
  int _visits = 0;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF0E0E12),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.title,
              key: widget.tabKey,
              style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 20),
            ),
            if (widget.counterKey != null) ...[
              const SizedBox(height: 12),
              GestureDetector(
                key: widget.counterKey,
                onTap: () => setState(() => _visits++),
                child: Text(
                  'state: $_visits',
                  style: const TextStyle(
                    color: Color(0xFF9A9AAE),
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ],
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
    return ColoredBox(
      color: const Color(0xFF0E0E12),
      child: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Page not found',
                key: Key('route-error'),
                style: TextStyle(color: Color(0xFFFFFFFF), fontSize: 18),
              ),
              if (kDebugMode) ...[
                const SizedBox(height: 6),
                Text(
                  unknownPath,
                  style: const TextStyle(
                    color: Color(0xFF8E8E9E),
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              GestureDetector(
                key: const Key('route-error-home'),
                onTap: onGoHome,
                child: const Text(
                  'Return Home',
                  style: TextStyle(color: Color(0xFFDCDCE8), fontSize: 14),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
