// Pure-Dart default Jam gateway: honest unconfigured behavior (zero Flutter,
// Riverpod, or FRB imports). No hardcoded servers, tokens, or API keys.

import '../../domain/entities/jam_entities.dart';
import '../../domain/repositories/jam_gateway.dart';
import '../../../player/domain/entities/playback_state.dart';

class DefaultJamGateway implements JamGateway {
  const DefaultJamGateway();

  @override
  Future<JamEntitlementStatus> checkEntitlement() async =>
      JamEntitlementStatus.unconfigured;

  @override
  Future<JamRoomEntity> createRoom({required String displayName}) =>
      throw StateError('Jam service is not configured with an authorized endpoint.');

  @override
  Future<JamRoomEntity> joinRoom({
    required String roomCode,
    required String displayName,
  }) =>
      throw StateError('Jam service is not configured with an authorized endpoint.');

  @override
  Future<JamRoomEntity> enqueueTrack({
    required String roomCode,
    required TrackEntity track,
  }) =>
      throw StateError('Jam service is not configured with an authorized endpoint.');

  @override
  Future<JamRoomEntity> syncPlaybackIntent({
    required String roomCode,
    required bool isPlaying,
    String? activeTrackId,
  }) =>
      throw StateError('Jam service is not configured with an authorized endpoint.');

  @override
  Future<void> leaveRoom(String roomCode) async {}
}