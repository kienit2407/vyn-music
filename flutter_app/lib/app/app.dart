import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'lifecycle/app_lifecycle_observer.dart';
import 'providers/core_providers.dart';
import 'router/app_router.dart';

/// Root Vyn Flutter application wired with Riverpod, GoRouter, and AppLifecycleBridge.
/// Widgets never call the Rust bridge directly (`MIGRATION_PLAN.md` §3.2).
class VynApp extends ConsumerWidget {
  const VynApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Bind the single Rust core event stream at root app lifetime so cold-starting
    // or deep-linking directly to non-shell routes (/now-playing, /queue, /settings)
    // still receives live playback, queue, and position updates.
    ref.watch(coreEventStreamBindingProvider);

    final router = ref.watch(appRouterProvider);
    final forwardLifecycle = ref.watch(forwardAppLifecycleUseCaseProvider);
    return AppLifecycleBridge(
      forwardLifecycle: forwardLifecycle,
      child: WidgetsApp.router(
        title: 'Vyn',
        color: const Color(0xFF0E0E12),
        routeInformationProvider: router.routeInformationProvider,
        routeInformationParser: VynDeepLinkRouteInformationParser(
          router.routeInformationParser,
        ),
        routerDelegate: router.routerDelegate,
        backButtonDispatcher: router.backButtonDispatcher,
      ),
    );
  }
}
