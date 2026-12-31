import '../../features/player/domain/entities/playback_state.dart';

export '../../features/player/domain/entities/playback_state.dart';

/// Backward-compatible compact view used by Phase 4 smoke tests.
class CoreTrack {
  const CoreTrack({
    required this.id,
    required this.title,
    this.durationSeconds,
  });

  final String id;
  final String title;
  final int? durationSeconds;

  TrackEntity toEntity() => TrackEntity(
        id: id,
        title: title,
        durationSeconds: durationSeconds,
      );
}

class CoreSnapshot {
  const CoreSnapshot({
    required this.status,
    required this.positionMs,
    required this.durationMs,
    required this.queueLength,
    this.currentTitle,
  });

  const CoreSnapshot.initial()
      : status = PlaybackStatus.idle,
        positionMs = 0,
        durationMs = 0,
        queueLength = 0,
        currentTitle = null;

  final PlaybackStatus status;
  final int positionMs;
  final int durationMs;
  final int queueLength;
  final String? currentTitle;

  CoreSnapshot copyWith({
    PlaybackStatus? status,
    int? positionMs,
    int? durationMs,
    int? queueLength,
    String? currentTitle,
  }) {
    return CoreSnapshot(
      status: status ?? this.status,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      queueLength: queueLength ?? this.queueLength,
      currentTitle: currentTitle ?? this.currentTitle,
    );
  }
}

/// Pure-Dart low-level port to the Rust core bridge.
/// Repositories depend on this interface; widgets NEVER call it directly.
abstract interface class CoreGateway {
  Future<SessionBootstrapEntity> initializeSession({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  });

  /// Convenience wrapper kept for Phase 4 smoke test compatibility.
  Future<void> initialize({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  });

  Future<CommandAckEntity> restoreSession({int cmdId = 0});

  Future<PlaybackEntity> getPlaybackSnapshot();

  Future<QueueEntity> getQueueSnapshot();

  Future<CommandAckEntity> playTracks(
    List<TrackEntity> tracks, {
    int startIndex = 0,
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
    int? expectedRevision,
  });

  Future<CommandAckEntity> play({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  });

  Future<CommandAckEntity> pause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  });

  Future<CommandAckEntity> togglePlayPause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  });

  Future<CommandAckEntity> seek(
    int positionMs, {
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  });

  Future<CommandAckEntity> nextTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  });

  Future<CommandAckEntity> previousTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  });

  Future<CommandAckEntity> moveTrack({
    required int from,
    required int gap,
    int cmdId = 0,
    int? expectedRevision,
  });

  Future<CommandAckEntity> removeTrack({
    required int index,
    int cmdId = 0,
    int? expectedRevision,
  });

  Future<CommandAckEntity> setRepeat(PlaybackRepeatMode mode, {int cmdId = 0});

  Future<CommandAckEntity> setMobileShuffle(
    MobileShuffleMode mode, {
    required int seed,
    int cmdId = 0,
  });

  Future<CommandAckEntity> sendLifecycle(
    AppLifecycleSignal signal, {
    int cmdId = 0,
  });

  Future<CommandAckEntity> saveSession({int cmdId = 0});

  Future<int> observedPcmFrames();

  /// Bounded stream of canonical domain events pushed by the single Rust owner.
  Stream<CoreDomainEvent> watchEvents({int capacity = 64});

  /// Compact stream view kept for Phase 4 smoke test compatibility.
  Stream<CoreSnapshot> watch();

  Future<bool> shutdown();
}
