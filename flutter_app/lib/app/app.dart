import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers/core_providers.dart';

/// Phase 4 smoke shell: proves Flutter renders real state streamed from the Rust core.
/// The full Vyn design system and GoRouter shell arrive in Phases 5–6.
class VynApp extends StatelessWidget {
  const VynApp({super.key});

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      title: 'Vyn',
      color: const Color(0xFF0E0E12),
      pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) {
        return PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
        );
      },
      home: const CoreSmokeScreen(),
    );
  }
}

class CoreSmokeScreen extends ConsumerWidget {
  const CoreSmokeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(coreSnapshotProvider);
    return ColoredBox(
      color: const Color(0xFF0E0E12),
      child: Center(
        child: snap.when(
          data: (s) => Text(
            'state: ${s.status.name}\nqueue: ${s.queueLength}',
            key: const Key('core-state'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 16),
          ),
          loading: () => const Text(
            'loading...',
            key: Key('core-loading'),
            style: TextStyle(color: Color(0xFFA0A0B0), fontSize: 16),
          ),
          error: (e, _) => const Text(
            'core error',
            key: Key('core-error'),
            style: TextStyle(color: Color(0xFFFF6B6B), fontSize: 16),
          ),
        ),
      ),
    );
  }
}
