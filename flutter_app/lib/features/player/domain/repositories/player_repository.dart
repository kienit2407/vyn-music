import '../entities/playback_state.dart';

/// Pure-Dart repository contract for playback, queue, and owner lifecycle.
/// Domain & presentation depend only on this contract — never on FRB or DTOs.
abstract interface class PlayerRepository {
  Future<SessionBootstrapEntity> initialize({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  });

  Future<CommandAckEntity> restoreSession();

  Future<PlaybackEntity> getPlaybackSnapshot();

  Future<QueueEntity> getQueueSnapshot();

  Future<CommandAckEntity> playTracks(
    List<TrackEntity> tracks, {
    int startIndex = 0,
    CommandOrigin source = CommandOrigin.ui,
    int? expectedRevision,
  });

  Future<CommandAckEntity> play({CommandOrigin source = CommandOrigin.ui});

  Future<CommandAckEntity> pause({CommandOrigin source = CommandOrigin.ui});

  Future<CommandAckEntity> togglePlayPause({
    CommandOrigin source = CommandOrigin.ui,
  });

  Future<CommandAckEntity> seek(
    int positionMs, {
    CommandOrigin source = CommandOrigin.ui,
  });

  Future<CommandAckEntity> nextTrack({CommandOrigin source = CommandOrigin.ui});

  Future<CommandAckEntity> previousTrack({
    CommandOrigin source = CommandOrigin.ui,
  });

  Future<CommandAckEntity> moveTrack({
    required int from,
    required int gap,
    int? expectedRevision,
  });

  Future<CommandAckEntity> removeTrack({
    required int index,
    int? expectedRevision,
  });

  Future<CommandAckEntity> setRepeat(PlaybackRepeatMode mode);

  Future<CommandAckEntity> setMobileShuffle(
    MobileShuffleMode mode, {
    required int seed,
  });

  Future<CommandAckEntity> sendLifecycle(AppLifecycleSignal signal);

  Future<CommandAckEntity> saveSession();

  Future<int> observedPcmFrames();

  /// Bounded stream of core events with automatic snapshot resync on overflow.
  Stream<CoreDomainEvent> watchEvents({int capacity = 64});

  Future<bool> shutdown();
}
