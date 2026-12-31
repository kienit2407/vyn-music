import '../../../../core/errors/app_failure.dart';
import '../entities/playback_state.dart';
import '../repositories/player_repository.dart';

/// Starts playback for a track list with input validation.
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

/// Translates app lifecycle signals without shutting down the single owner on Home/Background.
class ForwardAppLifecycleUseCase {
  const ForwardAppLifecycleUseCase(this._repo);

  final PlayerRepository _repo;

  Future<CommandAckEntity> call(AppLifecycleSignal signal) {
    return _repo.sendLifecycle(signal);
  }
}
