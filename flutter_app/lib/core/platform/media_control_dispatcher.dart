import '../errors/app_failure.dart';
import '../../features/player/domain/entities/playback_state.dart';
import '../../features/player/domain/usecases/player_usecases.dart';

/// Platform-neutral background media command types arriving from Android
/// MediaSession, iOS MPRemoteCommandCenter, Bluetooth headsets, or notifications.
enum BackgroundMediaAction {
  play,
  pause,
  togglePlayPause,
  next,
  previous,
  seek,
}

/// Single-owner background media control ingress (`MIGRATION_PLAN.md` §2.4, §12 Phase 7).
///
/// Routes OS lock-screen, notification, Control Center, and headset commands
/// straight into the same [PlayerRepository] / Rust owner queue with exact
/// [CommandOrigin] attribution — works even when Flutter UI routes are detached
/// or backgrounded, and never spawns a second playback owner.
class MediaControlDispatcher {
  const MediaControlDispatcher({
    required PlayUseCase play,
    required PauseUseCase pause,
    required TogglePlayPauseUseCase togglePlayPause,
    required NextTrackUseCase nextTrack,
    required PreviousTrackUseCase previousTrack,
    required SeekTrackUseCase seekTrack,
  }) : _play = play,
       _pause = pause,
       _togglePlayPause = togglePlayPause,
       _nextTrack = nextTrack,
       _previousTrack = previousTrack,
       _seekTrack = seekTrack;

  final PlayUseCase _play;
  final PauseUseCase _pause;
  final TogglePlayPauseUseCase _togglePlayPause;
  final NextTrackUseCase _nextTrack;
  final PreviousTrackUseCase _previousTrack;
  final SeekTrackUseCase _seekTrack;

  Future<CommandAckEntity> dispatch(
    BackgroundMediaAction action, {
    required CommandOrigin origin,
    int? seekPositionMs,
  }) async {
    return switch (action) {
      BackgroundMediaAction.play => _play(source: origin),
      BackgroundMediaAction.pause => _pause(source: origin),
      BackgroundMediaAction.togglePlayPause => _togglePlayPause(source: origin),
      BackgroundMediaAction.next => _nextTrack(source: origin),
      BackgroundMediaAction.previous => _previousTrack(source: origin),
      BackgroundMediaAction.seek => _dispatchSeek(seekPositionMs, origin),
    };
  }

  Future<CommandAckEntity> _dispatchSeek(
    int? seekPositionMs,
    CommandOrigin origin,
  ) async {
    if (seekPositionMs == null) {
      throw const InvalidInputFailure('Seek action requires seekPositionMs');
    }
    return _seekTrack(seekPositionMs, source: origin);
  }
}
