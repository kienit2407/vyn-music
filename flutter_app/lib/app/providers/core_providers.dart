import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/bridge/core_gateway.dart';
import '../../features/player/data/repositories/bridge_player_repository.dart';
import '../../features/player/domain/repositories/player_repository.dart';
import '../../features/player/domain/usecases/player_usecases.dart';
import '../../features/player/presentation/controllers/playback_controller.dart';
import '../router/app_router.dart';

/// Low-level bridge gateway; overridden in `main.dart` with [FrbCoreGateway]
/// and in tests with an in-memory fake. Widgets NEVER watch this directly.
final coreGatewayProvider = Provider<CoreGateway>(
  (ref) => throw UnimplementedError('coreGatewayProvider must be overridden'),
);

/// Clean Architecture PlayerRepository backed by [CoreGateway].
final playerRepositoryProvider = Provider<PlayerRepository>(
  (ref) => BridgePlayerRepository(ref.watch(coreGatewayProvider)),
);

/// Use-case providers (domain layer entrypoints for controllers & lifecycle).
final playTracksUseCaseProvider = Provider<PlayTracksUseCase>(
  (ref) => PlayTracksUseCase(ref.watch(playerRepositoryProvider)),
);

final seekTrackUseCaseProvider = Provider<SeekTrackUseCase>(
  (ref) => SeekTrackUseCase(ref.watch(playerRepositoryProvider)),
);

final reorderQueueUseCaseProvider = Provider<ReorderQueueUseCase>(
  (ref) => ReorderQueueUseCase(ref.watch(playerRepositoryProvider)),
);

final forwardAppLifecycleUseCaseProvider = Provider<ForwardAppLifecycleUseCase>(
  (ref) => ForwardAppLifecycleUseCase(ref.watch(playerRepositoryProvider)),
);

/// Canonical app-lifetime Riverpod state slices (`MIGRATION_PLAN.md` §3.3).
final coreSessionProvider =
    StateNotifierProvider<CoreSessionNotifier, CoreSessionState>(
  (ref) => CoreSessionNotifier(),
);

final playbackProvider =
    StateNotifierProvider<PlaybackStateNotifier, PlaybackEntity>(
  (ref) => PlaybackStateNotifier(),
);

final currentTrackProvider = Provider<TrackEntity?>(
  (ref) => ref.watch(playbackProvider.select((p) => p.currentTrack)),
);

/// Dedicated high-frequency progress slice so 4–10 Hz position ticks never
/// rebuild widgets watching `playbackProvider` or `queueProvider`.
final playbackPositionProvider =
    StateNotifierProvider<PlaybackPositionNotifier, PlaybackPositionEntity>(
  (ref) => PlaybackPositionNotifier(),
);

final queueProvider = StateNotifierProvider<QueueStateNotifier, QueueEntity>(
  (ref) => QueueStateNotifier(),
);

/// Binds ONE event stream subscription from Rust into the independent slices above.
final coreEventStreamBindingProvider = Provider<CoreEventDispatcher>((ref) {
  final dispatcher = CoreEventDispatcher(
    repository: ref.watch(playerRepositoryProvider),
    onPlayback: ref.read(playbackProvider.notifier).apply,
    onPosition: ref.read(playbackPositionProvider.notifier).apply,
    onQueue: ref.read(queueProvider.notifier).apply,
    onSession: ref.read(coreSessionProvider.notifier).apply,
  )..start();
  ref.onDispose(() {
    unawaited(dispatcher.dispose());
  });
  return dispatcher;
});

/// App-lifetime GoRouter preserving tab branch state across Home/Explore/Search/Library.
final appRouterProvider = Provider<GoRouter>((ref) {
  final router = createAppRouter();
  ref.onDispose(router.dispose);
  return router;
});
