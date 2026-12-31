import 'core_gateway.dart';
import 'generated/api.dart' as api;
import 'generated/frb_generated.dart';

/// The only Dart file allowed to import FRB generated code.
class FrbCoreGateway implements CoreGateway {
  bool _libReady = false;

  @override
  Future<void> initialize({
    required String dataDir,
    String? localMediaDir,
  }) async {
    if (!_libReady) {
      await VynRustLib.init();
      _libReady = true;
    }
    await api.frbInitialize(
      config: api.FrbInitConfig(
        dataDir: dataDir,
        localMediaDir: localMediaDir,
      ),
    );
  }

  @override
  Stream<CoreSnapshot> watch() {
    return api.frbWatchEvents(capacity: 32).map(_toSnapshot).where((s) => s != null).cast<CoreSnapshot>();
  }

  CoreSnapshot? _toSnapshot(api.FrbCoreEvent ev) {
    return ev.maybeWhen(
      playback: (p) => CoreSnapshot(
        status: PlaybackStatus.values.byName(p.state.name),
        positionMs: p.positionMs.toInt(),
        durationMs: p.durationMs.toInt(),
        queueLength: 0,
        currentTitle: p.currentTrack?.title,
      ),
      orElse: () => null,
    );
  }

  @override
  Future<void> shutdown() async {
    await api.frbShutdown();
  }
}
