// Pure-Dart Jam domain entities (zero Flutter, Riverpod, or FRB imports).

import '../../../player/domain/entities/playback_state.dart';

enum JamEntitlementStatus { authorized, denied, unconfigured, unavailable }

enum JamMemberRole { host, guest }

enum JamSessionPhase {
  idle,
  checkingEntitlement,
  creating,
  joining,
  active,
  leaving,
  denied,
  unconfigured,
  unavailable,
  error,
}

class JamMemberEntity {
  const JamMemberEntity({
    required this.id,
    required this.displayName,
    required this.role,
    this.isCurrentUser = false,
    this.isConnected = true,
  });

  final String id;
  final String displayName;
  final JamMemberRole role;
  final bool isCurrentUser;
  final bool isConnected;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is JamMemberEntity &&
          id == other.id &&
          displayName == other.displayName &&
          role == other.role &&
          isCurrentUser == other.isCurrentUser &&
          isConnected == other.isConnected;

  @override
  int get hashCode =>
      Object.hash(id, displayName, role, isCurrentUser, isConnected);
}

class JamQueueEntryEntity {
  const JamQueueEntryEntity({
    required this.id,
    required this.track,
    required this.addedByMemberId,
    required this.addedByName,
  });

  final String id;
  final TrackEntity track;
  final String addedByMemberId;
  final String addedByName;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is JamQueueEntryEntity &&
          id == other.id &&
          track == other.track &&
          addedByMemberId == other.addedByMemberId &&
          addedByName == other.addedByName;

  @override
  int get hashCode =>
      Object.hash(id, track, addedByMemberId, addedByName);
}

class JamRoomEntity {
  const JamRoomEntity({
    required this.roomCode,
    required this.hostName,
    this.members = const [],
    this.queue = const [],
    this.revision = 0,
    this.isPlaying = false,
    this.activeTrackId,
    this.endpointLabel = '',
  });

  final String roomCode;
  final String hostName;
  final List<JamMemberEntity> members;
  final List<JamQueueEntryEntity> queue;
  final int revision;
  final bool isPlaying;
  final String? activeTrackId;
  final String endpointLabel;

  JamRoomEntity copyWith({
    String? roomCode,
    String? hostName,
    List<JamMemberEntity>? members,
    List<JamQueueEntryEntity>? queue,
    int? revision,
    bool? isPlaying,
    String? activeTrackId,
    String? endpointLabel,
  }) {
    return JamRoomEntity(
      roomCode: roomCode ?? this.roomCode,
      hostName: hostName ?? this.hostName,
      members: members ?? this.members,
      queue: queue ?? this.queue,
      revision: revision ?? this.revision,
      isPlaying: isPlaying ?? this.isPlaying,
      activeTrackId: activeTrackId ?? this.activeTrackId,
      endpointLabel: endpointLabel ?? this.endpointLabel,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is JamRoomEntity &&
          roomCode == other.roomCode &&
          hostName == other.hostName &&
          revision == other.revision &&
          isPlaying == other.isPlaying &&
          activeTrackId == other.activeTrackId &&
          endpointLabel == other.endpointLabel &&
          _listEquals(members, other.members) &&
          _listEquals(queue, other.queue);

  @override
  int get hashCode => Object.hash(
        roomCode,
        hostName,
        revision,
        isPlaying,
        activeTrackId,
        endpointLabel,
        Object.hashAll(members),
        Object.hashAll(queue),
      );
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}