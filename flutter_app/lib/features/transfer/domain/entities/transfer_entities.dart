import '../../../player/domain/entities/playback_state.dart';

/// Entitlement state for the Playlist Transfer feature.
enum TransferEntitlementStatus { authorized, denied, unconfigured, unavailable }

/// How a track differs between source and destination playlists.
enum TransferTrackDiffKind { toCopy, alreadyInDestination, unmatched }

/// Outcome status of a single track transfer.
enum TransferItemOutcomeStatus { pending, transferring, succeeded, skipped, failed }

/// High-level phase of the transfer flow.
enum TransferPhase {
  idle,
  checkingEntitlement,
  comparing,
  readyToTransfer,
  transferring,
  completed,
  denied,
  unconfigured,
  unavailable,
  error,
}

/// A playlist on an endpoint, with its tracks.
class TransferPlaylistSummary {
  const TransferPlaylistSummary({
    required this.id,
    required this.title,
    this.tracks = const [],
  });

  final String id;
  final String title;
  final List<TrackEntity> tracks;

  int get trackCount => tracks.length;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TransferPlaylistSummary &&
          id == other.id &&
          title == other.title &&
          tracks.length == other.tracks.length;

  @override
  int get hashCode => Object.hash(id, title, tracks.length);
}

/// An authorized endpoint that hosts playlists (e.g. a music service account).
class TransferEndpointEntity {
  const TransferEndpointEntity({
    required this.id,
    required this.name,
    required this.serviceLabel,
    required this.isAuthorized,
    this.playlists = const [],
  });

  final String id;
  final String name;
  final String serviceLabel;
  final bool isAuthorized;
  final List<TransferPlaylistSummary> playlists;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TransferEndpointEntity &&
          id == other.id &&
          name == other.name &&
          serviceLabel == other.serviceLabel &&
          isAuthorized == other.isAuthorized &&
          playlists.length == other.playlists.length;

  @override
  int get hashCode =>
      Object.hash(id, name, serviceLabel, isAuthorized, playlists.length);
}

/// A single track with its diff classification between playlists.
class TransferDiffItemEntity {
  const TransferDiffItemEntity({
    required this.track,
    required this.kind,
    this.reason,
  });

  final TrackEntity track;
  final TransferTrackDiffKind kind;
  final String? reason;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TransferDiffItemEntity &&
          track == other.track &&
          kind == other.kind &&
          reason == other.reason;

  @override
  int get hashCode => Object.hash(track, kind, reason);
}

/// Result of comparing a source playlist against a destination playlist.
class TransferComparisonEntity {
  const TransferComparisonEntity({
    required this.sourceEndpointId,
    required this.destinationEndpointId,
    required this.sourcePlaylistId,
    required this.destinationPlaylistId,
    this.items = const [],
  });

  final String sourceEndpointId;
  final String destinationEndpointId;
  final String sourcePlaylistId;
  final String destinationPlaylistId;
  final List<TransferDiffItemEntity> items;

  int get toCopyCount =>
      items.where((item) => item.kind == TransferTrackDiffKind.toCopy).length;

  int get existingCount => items
      .where((item) => item.kind == TransferTrackDiffKind.alreadyInDestination)
      .length;

  int get unmatchedCount =>
      items.where((item) => item.kind == TransferTrackDiffKind.unmatched).length;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TransferComparisonEntity &&
          sourceEndpointId == other.sourceEndpointId &&
          destinationEndpointId == other.destinationEndpointId &&
          sourcePlaylistId == other.sourcePlaylistId &&
          destinationPlaylistId == other.destinationPlaylistId &&
          items.length == other.items.length;

  @override
  int get hashCode => Object.hash(
        sourceEndpointId,
        destinationEndpointId,
        sourcePlaylistId,
        destinationPlaylistId,
        items.length,
      );
}

/// Outcome of transferring one track to the destination playlist.
class TransferItemOutcome {
  const TransferItemOutcome({
    required this.track,
    required this.status,
    this.errorMessage,
  });

  final TrackEntity track;
  final TransferItemOutcomeStatus status;
  final String? errorMessage;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TransferItemOutcome &&
          track == other.track &&
          status == other.status &&
          errorMessage == other.errorMessage;

  @override
  int get hashCode => Object.hash(track, status, errorMessage);
}