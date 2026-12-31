import '../entities/transfer_entities.dart';
import '../../../player/domain/entities/playback_state.dart';

/// Gateway for playlist transfer operations against authorized endpoints.
abstract class TransferGateway {
  /// Checks whether the user has an authorized entitlement for transfer.
  Future<TransferEntitlementStatus> checkEntitlement();

  /// Lists endpoints (authorized accounts) that host playlists.
  Future<List<TransferEndpointEntity>> listEndpoints();

  /// Compares a source playlist against a destination playlist.
  Future<TransferComparisonEntity> comparePlaylists({
    required String sourceEndpointId,
    required String destinationEndpointId,
    required String sourcePlaylistId,
    required String destinationPlaylistId,
  });

  /// Transfers a single track into the destination playlist.
  Future<TransferItemOutcome> transferTrack({
    required String destinationEndpointId,
    required String destinationPlaylistId,
    required TrackEntity track,
  });
}