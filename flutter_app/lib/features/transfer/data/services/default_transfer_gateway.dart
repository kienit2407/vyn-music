import '../../domain/entities/transfer_entities.dart';
import '../../domain/repositories/transfer_gateway.dart';
import '../../../player/domain/entities/playback_state.dart';

/// Honest default gateway: no OAuth endpoints are configured yet, so
/// entitlement reports [TransferEntitlementStatus.unconfigured] and the
/// endpoint list is empty. Comparison and transfer are not available until
/// a real authorized gateway is wired in.
class DefaultTransferGateway implements TransferGateway {
  const DefaultTransferGateway();

  @override
  Future<TransferEntitlementStatus> checkEntitlement() async =>
      TransferEntitlementStatus.unconfigured;

  @override
  Future<List<TransferEndpointEntity>> listEndpoints() async => const [];

  @override
  Future<TransferComparisonEntity> comparePlaylists({
    required String sourceEndpointId,
    required String destinationEndpointId,
    required String sourcePlaylistId,
    required String destinationPlaylistId,
  }) {
    throw StateError('Playlist Transfer requires authorized OAuth endpoints.');
  }

  @override
  Future<TransferItemOutcome> transferTrack({
    required String destinationEndpointId,
    required String destinationPlaylistId,
    required TrackEntity track,
  }) {
    throw StateError('Playlist Transfer requires authorized OAuth endpoints.');
  }
}