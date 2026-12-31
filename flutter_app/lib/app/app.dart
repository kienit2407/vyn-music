import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers/core_providers.dart';

/// Phase 4 smoke screen: proves Flutter reads real state from the Rust core.
/// The real Vyn design system arrives in Phase 6.
class VynApp extends StatelessWidget {
  const VynApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Vyn',
      home: CoreSmokeScreen(),
    );
  }
}

class CoreSmokeScreen extends ConsumerWidget {
  const CoreSmokeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(coreSnapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Vyn · Rust core')),
      body: Center(
        child: snap.when(
          data: (s) => Text(
            'state: ${s.status.name}\nqueue: ${s.queueLength}',
            key: const Key('core-state'),
            textAlign: TextAlign.center,
          ),
          loading: () => const CircularProgressIndicator(),
          error: (e, _) => const Text('core error', key: Key('core-error')),
        ),
      ),
    );
  }
}
