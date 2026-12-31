/// Pure-Dart port to the Rust core. Widgets and providers depend on this
/// interface only, never on flutter_rust_bridge generated code.
enum PlaybackStatus { idle, buffering, playing, paused, ended, error }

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
}

abstract interface class CoreGateway {
  /// Starts (or idempotently re-attaches to) the single Rust playback owner.
  Future<void> initialize({required String dataDir, String? localMediaDir});

  /// Snapshot on attach, then bounded updates. Rust owns the real clock.
  Stream<CoreSnapshot> watch();

  Future<void> shutdown();
}
