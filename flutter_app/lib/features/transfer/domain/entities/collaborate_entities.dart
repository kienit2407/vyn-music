/// Entitlement state for the Playlist Collaboration feature.
enum CollaborateEntitlementStatus { authorized, denied, unconfigured, unavailable }

/// An invite for collaborating on a playlist.
class CollaborateInviteEntity {
  const CollaborateInviteEntity({
    required this.playlistId,
    required this.playlistTitle,
    this.inviteUrl,
    this.allowEdits = true,
    this.collaboratorCount = 0,
  });

  final String playlistId;
  final String playlistTitle;
  final String? inviteUrl;
  final bool allowEdits;
  final int collaboratorCount;

  CollaborateInviteEntity copyWith({
    String? playlistId,
    String? playlistTitle,
    String? inviteUrl,
    bool? allowEdits,
    int? collaboratorCount,
    bool clearInviteUrl = false,
  }) {
    return CollaborateInviteEntity(
      playlistId: playlistId ?? this.playlistId,
      playlistTitle: playlistTitle ?? this.playlistTitle,
      inviteUrl: clearInviteUrl ? null : (inviteUrl ?? this.inviteUrl),
      allowEdits: allowEdits ?? this.allowEdits,
      collaboratorCount: collaboratorCount ?? this.collaboratorCount,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CollaborateInviteEntity &&
          playlistId == other.playlistId &&
          playlistTitle == other.playlistTitle &&
          inviteUrl == other.inviteUrl &&
          allowEdits == other.allowEdits &&
          collaboratorCount == other.collaboratorCount;

  @override
  int get hashCode =>
      Object.hash(playlistId, playlistTitle, inviteUrl, allowEdits, collaboratorCount);
}

/// Gateway for playlist collaboration operations.
abstract class CollaborateGateway {
  /// Checks whether the user may collaborate on the given playlist.
  Future<CollaborateEntitlementStatus> checkEntitlement(String playlistId);

  /// Creates or loads the invite for the given playlist.
  Future<CollaborateInviteEntity> createOrLoadInvite({
    required String playlistId,
    required String playlistTitle,
    required bool allowEdits,
  });

  /// Revokes the invite for the given playlist.
  Future<void> revokeInvite(String playlistId);
}

/// Honest default gateway: collaboration is not configured yet.
class DefaultCollaborateGateway implements CollaborateGateway {
  const DefaultCollaborateGateway();

  @override
  Future<CollaborateEntitlementStatus> checkEntitlement(String playlistId) async =>
      CollaborateEntitlementStatus.unconfigured;

  @override
  Future<CollaborateInviteEntity> createOrLoadInvite({
    required String playlistId,
    required String playlistTitle,
    required bool allowEdits,
  }) {
    throw StateError(
      'Playlist collaboration requires an authorized account entitlement.',
    );
  }

  @override
  Future<void> revokeInvite(String playlistId) async {}
}