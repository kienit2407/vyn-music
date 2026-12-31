import 'dart:async';

import '../../../../core/bridge/core_gateway.dart';
import '../../../../core/errors/app_failure.dart';
import '../../domain/repositories/player_repository.dart';

/// Data-layer repository bridging pure-Dart domain use cases to [CoreGateway].
///
/// Responsibilities:
/// - Allocates monotonic non-zero `cmdId`s starting at 1 for idempotent command delivery.
/// - Handles [ResyncRequiredEvent] by fetching canonical [PlaybackEntity] and [QueueEntity]
///   snapshots from Rust and re-emitting them downstream so presentation never diverges.
class BridgePlayerRepository implements PlayerRepository {
  BridgePlayerRepository(this._gateway);

  final CoreGateway _gateway;
  int _nextCmdId = 1;

  int _allocCmdId() => _nextCmdId++;

  @override
  Future<SessionBootstrapEntity> initialize({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  }) =>
      _gateway.initializeSession(
        dataDir: dataDir,
        localMediaDir: localMediaDir,
        decodeChunkPaceMs: decodeChunkPaceMs,
      );

  @override
  Future<CommandAckEntity> restoreSession() =>
      _gateway.restoreSession(cmdId: _allocCmdId());

  @override
  Future<PlaybackEntity> getPlaybackSnapshot() =>
      _gateway.getPlaybackSnapshot();

  @override
  Future<QueueEntity> getQueueSnapshot() => _gateway.getQueueSnapshot();

  @override
  Future<CommandAckEntity> playTracks(
    List<TrackEntity> tracks, {
    int startIndex = 0,
    CommandOrigin source = CommandOrigin.ui,
    int? expectedRevision,
  }) =>
      _gateway.playTracks(
        tracks,
        startIndex: startIndex,
        cmdId: _allocCmdId(),
        source: source,
        expectedRevision: expectedRevision,
      );

  @override
  Future<CommandAckEntity> play({CommandOrigin source = CommandOrigin.ui}) =>
      _gateway.play(cmdId: _allocCmdId(), source: source);

  @override
  Future<CommandAckEntity> pause({CommandOrigin source = CommandOrigin.ui}) =>
      _gateway.pause(cmdId: _allocCmdId(), source: source);

  @override
  Future<CommandAckEntity> togglePlayPause({
    CommandOrigin source = CommandOrigin.ui,
  }) =>
      _gateway.togglePlayPause(cmdId: _allocCmdId(), source: source);

  @override
  Future<CommandAckEntity> seek(
    int positionMs, {
    CommandOrigin source = CommandOrigin.ui,
  }) =>
      _gateway.seek(positionMs, cmdId: _allocCmdId(), source: source);

  @override
  Future<CommandAckEntity> nextTrack({
    CommandOrigin source = CommandOrigin.ui,
  }) =>
      _gateway.nextTrack(cmdId: _allocCmdId(), source: source);

  @override
  Future<CommandAckEntity> previousTrack({
    CommandOrigin source = CommandOrigin.ui,
  }) =>
      _gateway.previousTrack(cmdId: _allocCmdId(), source: source);

  @override
  Future<CommandAckEntity> moveTrack({
    required int from,
    required int gap,
    int? expectedRevision,
  }) =>
      _gateway.moveTrack(
        from: from,
        gap: gap,
        cmdId: _allocCmdId(),
        expectedRevision: expectedRevision,
      );

  @override
  Future<CommandAckEntity> removeTrack({
    required int index,
    int? expectedRevision,
  }) =>
      _gateway.removeTrack(
        index: index,
        cmdId: _allocCmdId(),
        expectedRevision: expectedRevision,
      );

  @override
  Future<CommandAckEntity> setRepeat(PlaybackRepeatMode mode) =>
      _gateway.setRepeat(mode, cmdId: _allocCmdId());

  @override
  Future<CommandAckEntity> setMobileShuffle(
    MobileShuffleMode mode, {
    required int seed,
  }) =>
      _gateway.setMobileShuffle(mode, seed: seed, cmdId: _allocCmdId());

  @override
  Future<CommandAckEntity> sendLifecycle(AppLifecycleSignal signal) =>
      _gateway.sendLifecycle(signal, cmdId: _allocCmdId());

  @override
  Future<CommandAckEntity> saveSession() =>
      _gateway.saveSession(cmdId: _allocCmdId());

  @override
  Future<int> observedPcmFrames() => _gateway.observedPcmFrames();

  @override
  Stream<CoreDomainEvent> watchEvents({int capacity = 64}) {
    // Use asyncExpand so subscribing attaches to the underlying gateway stream synchronously
    // (avoiding an async* startup microtask gap where initial events could be missed).
    return _gateway.watchEvents(capacity: capacity).asyncExpand((ev) async* {
      if (ev is ResyncRequiredEvent) {
        yield ev;
        try {
          final playback = await _gateway.getPlaybackSnapshot();
          final queue = await _gateway.getQueueSnapshot();
          yield PlaybackEvent(playback);
          yield QueueEvent(queue);
        } on SessionClosedFailure {
          yield ShutdownCompleteEvent(revision: ev.revision);
        } on NotInitializedFailure {
          yield ShutdownCompleteEvent(revision: ev.revision);
        } on AppFailure {
          rethrow;
        } catch (_) {
          throw const UnknownCoreFailure('Failed to resync core snapshots');
        }
      } else {
        yield ev;
      }
    });
  }

  @override
  Future<bool> shutdown() => _gateway.shutdown();
}
