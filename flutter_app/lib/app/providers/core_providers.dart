import 'dart:async';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/bridge/core_gateway.dart';
import '../../core/platform/media_control_dispatcher.dart';
import '../../design_system/theme/vyn_theme_provider.dart';
import '../../features/home/data/repositories/authorized_local_home_repository.dart';
import '../../features/home/domain/entities/home_feed.dart';
import '../../features/home/domain/repositories/home_repository.dart';
import '../../features/home/presentation/controllers/home_controller.dart';
import '../../features/player/data/repositories/bridge_player_repository.dart';
import '../../features/player/domain/repositories/player_repository.dart';
import '../../features/player/domain/usecases/player_usecases.dart';
import '../../features/player/presentation/controllers/playback_actions_controller.dart';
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

/// Authorized Home discovery feed repository (overridable in tests).
final homeFeedRepositoryProvider = Provider<HomeFeedRepository>(
  (ref) => const AuthorizedLocalHomeRepository(),
);

/// Use-case providers (domain layer entrypoints for controllers, UI, & OS media).
final playTracksUseCaseProvider = Provider<PlayTracksUseCase>(
  (ref) => PlayTracksUseCase(ref.watch(playerRepositoryProvider)),
);

final playUseCaseProvider = Provider<PlayUseCase>(
  (ref) => PlayUseCase(ref.watch(playerRepositoryProvider)),
);

final pauseUseCaseProvider = Provider<PauseUseCase>(
  (ref) => PauseUseCase(ref.watch(playerRepositoryProvider)),
);

final togglePlayPauseUseCaseProvider = Provider<TogglePlayPauseUseCase>(
  (ref) => TogglePlayPauseUseCase(ref.watch(playerRepositoryProvider)),
);

final nextTrackUseCaseProvider = Provider<NextTrackUseCase>(
  (ref) => NextTrackUseCase(ref.watch(playerRepositoryProvider)),
);

final previousTrackUseCaseProvider = Provider<PreviousTrackUseCase>(
  (ref) => PreviousTrackUseCase(ref.watch(playerRepositoryProvider)),
);

final seekTrackUseCaseProvider = Provider<SeekTrackUseCase>(
  (ref) => SeekTrackUseCase(ref.watch(playerRepositoryProvider)),
);

final reorderQueueUseCaseProvider = Provider<ReorderQueueUseCase>(
  (ref) => ReorderQueueUseCase(ref.watch(playerRepositoryProvider)),
);

final removeQueueTrackUseCaseProvider = Provider<RemoveQueueTrackUseCase>(
  (ref) => RemoveQueueTrackUseCase(ref.watch(playerRepositoryProvider)),
);

final setRepeatModeUseCaseProvider = Provider<SetRepeatModeUseCase>(
  (ref) => SetRepeatModeUseCase(ref.watch(playerRepositoryProvider)),
);

final setShuffleModeUseCaseProvider = Provider<SetShuffleModeUseCase>(
  (ref) => SetShuffleModeUseCase(ref.watch(playerRepositoryProvider)),
);

final forwardAppLifecycleUseCaseProvider = Provider<ForwardAppLifecycleUseCase>(
  (ref) => ForwardAppLifecycleUseCase(ref.watch(playerRepositoryProvider)),
);

/// Platform-neutral background media controls ingress (Android MediaSession,
/// iOS MPRemoteCommandCenter, headset, notifications) routing to the single owner.
final mediaControlDispatcherProvider = Provider<MediaControlDispatcher>(
  (ref) => MediaControlDispatcher(
    play: ref.watch(playUseCaseProvider),
    pause: ref.watch(pauseUseCaseProvider),
    togglePlayPause: ref.watch(togglePlayPauseUseCaseProvider),
    nextTrack: ref.watch(nextTrackUseCaseProvider),
    previousTrack: ref.watch(previousTrackUseCaseProvider),
    seekTrack: ref.watch(seekTrackUseCaseProvider),
  ),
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

/// Home discovery controller with request-ID staleness fencing.
final homeControllerProvider =
    StateNotifierProvider<HomeController, HomeState>(
  (ref) => HomeController(ref.watch(homeFeedRepositoryProvider)),
);

/// Chip-independent lookup table merging the full local catalog with any active
/// feed items. Recomputes ONLY when `feed` identity changes, never on `isRefreshing`/`isOffline`.
final catalogItemsByIdProvider = Provider<Map<String, HomeTrackItemEntity>>((ref) {
  final feed = ref.watch(homeControllerProvider.select((s) => s.feed));
  final merged = <String, HomeTrackItemEntity>{
    ...AuthorizedLocalHomeRepository.catalogById,
    ...feed.buildItemsByTrackId(),
  };
  return Map<String, HomeTrackItemEntity>.unmodifiable(merged);
});

/// Coordinates user playback & queue commands through pure-Dart UseCases.
final playbackActionsProvider =
    StateNotifierProvider<PlaybackActionsController, PlaybackActionState>(
  (ref) => PlaybackActionsController(
    playTracks: ref.watch(playTracksUseCaseProvider),
    togglePlayPause: ref.watch(togglePlayPauseUseCaseProvider),
    nextTrack: ref.watch(nextTrackUseCaseProvider),
    previousTrack: ref.watch(previousTrackUseCaseProvider),
    seekTrack: ref.watch(seekTrackUseCaseProvider),
    reorderQueue: ref.watch(reorderQueueUseCaseProvider),
    removeQueueTrack: ref.watch(removeQueueTrackUseCaseProvider),
    setRepeatMode: ref.watch(setRepeatModeUseCaseProvider),
    setShuffleMode: ref.watch(setShuffleModeUseCaseProvider),
    readPlayback: () => ref.read(playbackProvider),
    readQueue: () => ref.read(queueProvider),
    readKnownTracks: () {
      final items = ref.read(catalogItemsByIdProvider);
      return {for (final e in items.entries) e.key: e.value.track};
    },
  ),
);

/// Binds ONE event stream subscription from Rust into the independent slices above.
/// Artwork accent transitions are driven strictly by confirmed Rust playback snapshots
/// (never mutated prematurely before Rust accepts a command).
final coreEventStreamBindingProvider = Provider<CoreEventDispatcher>((ref) {
  final dispatcher = CoreEventDispatcher(
    repository: ref.watch(playerRepositoryProvider),
    onPlayback: (snap) {
      ref.read(playbackProvider.notifier).apply(snap);
      final id = snap.currentTrack?.id;
      if (id == null) {
        ref.read(themePreferencesProvider.notifier).setArtworkAccent(null);
      } else {
        final item = ref.read(catalogItemsByIdProvider)[id];
        if (item != null) {
          ref
              .read(themePreferencesProvider.notifier)
              .setArtworkAccent(Color(item.accentArgb));
        }
      }
    },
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
