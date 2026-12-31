import 'dart:async';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import 'core_gateway.dart';
import 'generated/api.dart' as api;
import 'generated/frb_generated.dart';

/// The only Dart file allowed to import FRB generated code.
class FrbCoreGateway implements CoreGateway {
  FrbCoreGateway({ExternalLibrary? externalLibrary})
      : _externalLibrary = externalLibrary;

  final ExternalLibrary? _externalLibrary;
  static bool _libReady = false;

  @override
  Future<void> initialize({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  }) async {
    if (!_libReady) {
      final lib = _externalLibrary ??
          (Platform.isIOS
              ? ExternalLibrary.process(iKnowHowToUseIt: true)
              : null);
      await VynRustLib.init(externalLibrary: lib);
      _libReady = true;
    }
    await api.frbInitialize(
      config: api.FrbInitConfig(
        dataDir: dataDir,
        localMediaDir: localMediaDir,
        decodeChunkPaceMs: decodeChunkPaceMs,
      ),
    );
  }

  @override
  Future<void> playTracks(
    List<CoreTrack> tracks, {
    int startIndex = 0,
    int cmdId = 0,
  }) async {
    await api.frbPlayTracks(
      cmdId: cmdId,
      tracks: tracks
          .map(
            (t) => api.FrbTrack(
              id: t.id,
              title: t.title,
              artists: const [],
              durationSeconds: t.durationSeconds,
              thumbs: const [],
              musicVideo: false,
              video: false,
              explicit: false,
            ),
          )
          .toList(growable: false),
      startIndex: startIndex,
      source: api.FrbCommandSource.ui,
    );
  }

  @override
  Future<void> pause({int cmdId = 0}) async {
    await api.frbPause(cmdId: cmdId, source: api.FrbCommandSource.ui);
  }

  @override
  Future<int> observedPcmFrames() async {
    return (await api.frbObservedPcmFrames()).toInt();
  }

  @override
  Stream<CoreSnapshot> watch() {
    var current = const CoreSnapshot.initial();
    return api.frbWatchEvents(capacity: 32).transform(
      StreamTransformer<api.FrbCoreEvent, CoreSnapshot>.fromHandlers(
        handleData: (ev, sink) {
          switch (ev) {
            case api.FrbCoreEvent_Playback(:final snapshot):
              current = CoreSnapshot(
                status: PlaybackStatus.values.byName(snapshot.state.name),
                positionMs: snapshot.positionMs.toInt(),
                durationMs: snapshot.durationMs.toInt(),
                queueLength: current.queueLength,
                currentTitle: snapshot.currentTrack?.title,
              );
              sink.add(current);
            case api.FrbCoreEvent_Queue(:final snapshot):
              current = current.copyWith(queueLength: snapshot.items.length);
              sink.add(current);
            case api.FrbCoreEvent_Progress(:final positionMs, :final durationMs):
              current = current.copyWith(
                positionMs: positionMs.toInt(),
                durationMs: durationMs.toInt(),
              );
              sink.add(current);
            case api.FrbCoreEvent_ResyncRequired():
            case api.FrbCoreEvent_ShutdownComplete():
              break;
          }
        },
      ),
    );
  }

  @override
  Future<void> shutdown() async {
    await api.frbShutdown();
  }
}
