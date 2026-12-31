import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design_system/design_system.dart';
import 'lifecycle/app_lifecycle_observer.dart';
import 'providers/core_providers.dart';
import 'router/app_router.dart';

/// Root Vyn Flutter application wired with Riverpod, GoRouter, AppLifecycleBridge,
/// and [VynTheme] (honoring OS high-contrast, reduce-motion, RTL directionality,
/// and non-accumulating text scaling). Widgets never call the Rust bridge directly
/// (`MIGRATION_PLAN.md` §3.2).
class VynApp extends ConsumerWidget {
  const VynApp({
    super.key,
    this.locale,
    this.textDirectionOverride,
  });

  /// Optional locale passed to [WidgetsApp.router].
  final Locale? locale;

  /// Optional explicit text direction (e.g., RTL testing or user direction preference).
  final TextDirection? textDirectionOverride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Bind the single Rust core event stream at root app lifetime so cold-starting
    // or deep-linking directly to non-shell routes (/now-playing, /queue, /settings)
    // still receives live playback, queue, and position updates.
    ref.watch(coreEventStreamBindingProvider);

    final router = ref.watch(appRouterProvider);
    final forwardLifecycle = ref.watch(forwardAppLifecycleUseCaseProvider);
    final baseTheme = ref.watch(activeThemeProvider);
    // Preserve an ancestor Directionality if a host/test wraps VynApp in RTL.
    final effectiveDirection =
        textDirectionOverride ?? Directionality.maybeOf(context);

    return AppLifecycleBridge(
      forwardLifecycle: forwardLifecycle,
      child: WidgetsApp.router(
        title: 'Vyn',
        locale: locale,
        color: baseTheme.colors.background,
        routeInformationProvider: router.routeInformationProvider,
        routeInformationParser: VynDeepLinkRouteInformationParser(
          router.routeInformationParser,
        ),
        routerDelegate: router.routerDelegate,
        backButtonDispatcher: router.backButtonDispatcher,
        builder: (context, child) {
          final media = MediaQuery.of(context);
          final effectiveHighContrast =
              baseTheme.highContrast || media.highContrast;
          final effectiveReduceMotion =
              baseTheme.reduceMotion || media.disableAnimations;

          final resolvedTheme =
              (effectiveHighContrast != baseTheme.highContrast ||
                      effectiveReduceMotion != baseTheme.reduceMotion)
                  ? VynThemeData.resolve(
                      preset: baseTheme.preset,
                      brightness: baseTheme.brightness,
                      isTablet: baseTheme.typography.isTablet,
                      artworkAccent: baseTheme.artworkAccent,
                      fontOverride: baseTheme.typography.fontFamily,
                      highContrast: effectiveHighContrast,
                      reducedTransparency:
                          baseTheme.reducedTransparency || effectiveHighContrast,
                      reduceMotion: effectiveReduceMotion,
                      animationSpeed: baseTheme.animationSpeed,
                      appFontScale: baseTheme.appFontScale,
                    )
                  : baseTheme;

          final composedScaler = VynTextScalePolicy.resolve(
            systemScaler: media.textScaler,
            appPreferenceScale: resolvedTheme.appFontScale,
          );

          Widget body = MediaQuery(
            data: media.copyWith(textScaler: composedScaler),
            child: VynTheme(
              data: resolvedTheme,
              child: DefaultTextStyle(
                style: resolvedTheme.typography.body,
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          );

          if (effectiveDirection != null) {
            body = Directionality(
              textDirection: effectiveDirection,
              child: body,
            );
          }
          return body;
        },
      ),
    );
  }
}
