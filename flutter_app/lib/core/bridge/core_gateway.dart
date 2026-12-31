/// Pure-Dart domain port to the Rust core. Widgets and providers depend on this
/// interface only, never on flutter_rust_bridge generated code.
enum PlaybackStatus { idle, buffering, playing, paused, ended, error }

class CoreTrack {
  const CoreTrack({
    required this.id,
    required this.title,
    this.durationSeconds,
  });

  final String id;
  final String title;
  final int? durationSeconds;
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

abstract interface class CoreGateway {
  /// Starts (or idempotently re-attaches to) the single Rust playback owner.
  Future<void> initialize({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  });

  /// Plays a list of tracks starting at [startIndex].
  Future<void> playTracks(
    List<CoreTrack> tracks, {
    int startIndex = 0,
    int cmdId = 0,
  });

  /// Pauses active playback.
  Future<void> pause({int cmdId = 0});

  /// Total decoded PCM frames observed inside Rust (never streamed over Dart FFI).
  Future<int> observedPcmFrames();

  /// Snapshot on attach, then bounded updates. Rust owns the real clock.
  Stream<CoreSnapshot> watch();

  /// Idempotent shutdown persisting state and joining Rust worker threads.
  Future<void> shutdown();
}
