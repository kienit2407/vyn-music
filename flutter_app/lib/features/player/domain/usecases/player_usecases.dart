import '../../../../core/errors/app_failure.dart';
import '../entities/playback_state.dart';
import '../repositories/player_repository.dart';

/// Starts playback for an authorized track list with input validation.
class PlayTracksUseCase {
  const PlayTracksUseCase(this._repo);

  final PlayerRepository _repo;

  Future<CommandAckEntity> call(
    List<TrackEntity> tracks, {
    int startIndex = 0,
    CommandOrigin source = CommandOrigin.ui,
    int? expectedRevision,
  }) async {
    if (tracks.isEmpty) {
      throw const InvalidInputFailure('Cannot play an empty track list');
    }
    if (startIndex < 0 || startIndex >= tracks.length) {
      throw const InvalidInputFailure('startIndex is out of bounds');
    }
    return _repo.playTracks(
      tracks,
      startIndex: startIndex,
      source: source,
      expectedRevision: expectedRevision,
    );
  }
}

/// Resumes or starts current track through the single Rust owner.
class PlayUseCase {
  const PlayUseCase(this._repo);

  final PlayerRepository _repo;

  Future<CommandAckEntity> call({CommandOrigin source = CommandOrigin.ui}) =>
      _repo.play(source: source);
}

/// Pauses active playback through the single Rust owner.
class PauseUseCase {
  const PauseUseCase(this._repo);

  final PlayerRepository _repo;

  Future<CommandAckEntity> call({CommandOrigin source = CommandOrigin.ui}) =>
      _repo.pause(source: source);
}

/// Toggles Play / Pause atomically on the single Rust owner.
class TogglePlayPauseUseCase {
  const TogglePlayPauseUseCase(this._repo);

  final PlayerRepository _repo;

  Future<CommandAckEntity> call({CommandOrigin source = CommandOrigin.ui}) =>
      _repo.togglePlayPause(source: source);
}

/// Advances to the next track in the owner-managed queue.
class NextTrackUseCase {
  const NextTrackUseCase(this._repo);

  final PlayerRepository _repo;

  Future<CommandAckEntity> call({CommandOrigin source = CommandOrigin.ui}) =>
      _repo.nextTrack(source: source);
}

/// Steps back to the previous track or restarts the current track.
class PreviousTrackUseCase {
  const PreviousTrackUseCase(this._repo);

  final PlayerRepository _repo;

  Future<CommandAckEntity> call({CommandOrigin source = CommandOrigin.ui}) =>
      _repo.previousTrack(source: source);
}

/// Seeks playback position (validates non-negative timestamp).
class SeekTrackUseCase {
  const SeekTrackUseCase(this._repo);

  final PlayerRepository _repo;

  Future<CommandAckEntity> call(
    int positionMs, {
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    if (positionMs < 0) {
      throw const InvalidInputFailure('Seek position must be non-negative');
    }
    return _repo.seek(positionMs, source: source);
  }
}

/// Reorders a queue track with optimistic-concurrency `expectedRevision` support.
class ReorderQueueUseCase {
  const ReorderQueueUseCase(this._repo);

  final PlayerRepository _repo;

  Future<CommandAckEntity> call({
    required int from,
    required int gap,
    int? expectedRevision,
  }) async {
    if (from < 0 || gap < 0) {
      throw const InvalidInputFailure('Queue indices must be non-negative');
    }
    return _repo.moveTrack(
      from: from,
      gap: gap,
      expectedRevision: expectedRevision,
    );
  }
}

/// Removes a track at [index] from the owner-managed queue.
class RemoveQueueTrackUseCase {
  const RemoveQueueTrackUseCase(this._repo);

  final PlayerRepository _repo;

  Future<CommandAckEntity> call({
    required int index,
    int? expectedRevision,
  }) async {
    if (index < 0) {
      throw const InvalidInputFailure('Queue index must be non-negative');
    }
    return _repo.removeTrack(
      index: index,
      expectedRevision: expectedRevision,
    );
  }
}

/// Sets repeat mode (`off` -> `all` -> `one`) on the single Rust owner.
class SetRepeatModeUseCase {
  const SetRepeatModeUseCase(this._repo);

  final PlayerRepository _repo;

  Future<CommandAckEntity> call(PlaybackRepeatMode mode) =>
      _repo.setRepeat(mode);
}

/// Sets mobile shuffle mode (`off` / `random` / `balanced`) with deterministic seed.
class SetShuffleModeUseCase {
  const SetShuffleModeUseCase(this._repo);

  final PlayerRepository _repo;

  Future<CommandAckEntity> call(
    MobileShuffleMode mode, {
    required int seed,
  }) async {
    if (seed < 0) {
      throw const InvalidInputFailure('Shuffle seed must be non-negative');
    }
    return _repo.setMobileShuffle(mode, seed: seed);
  }
}

/// Translates app lifecycle signals without shutting down the single owner on Home/Background.
class ForwardAppLifecycleUseCase {
  const ForwardAppLifecycleUseCase(this._repo);

  final PlayerRepository _repo;

  Future<CommandAckEntity> call(AppLifecycleSignal signal) {
    return _repo.sendLifecycle(signal);
  }
}
