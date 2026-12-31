// Pure-Dart Jam gateway interface (zero Flutter, Riverpod, or FRB imports).

import '../entities/jam_entities.dart';
import '../../../player/domain/entities/playback_state.dart';

abstract interface class JamGateway {
  Future<JamEntitlementStatus> checkEntitlement();

  Future<JamRoomEntity> createRoom({required String displayName});

  Future<JamRoomEntity> joinRoom({
    required String roomCode,
    required String displayName,
  });

  Future<JamRoomEntity> enqueueTrack({
    required String roomCode,
    required TrackEntity track,
  });

  Future<JamRoomEntity> syncPlaybackIntent({
    required String roomCode,
    required bool isPlaying,
    String? activeTrackId,
  });

  Future<void> leaveRoom(String roomCode);
}