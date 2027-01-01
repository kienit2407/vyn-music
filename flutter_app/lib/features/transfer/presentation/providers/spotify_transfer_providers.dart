import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../controllers/spotify_transfer_controller.dart';

/// Controller for the Spotify → YouTube Music transfer flow.
final spotifyTransferControllerProvider = StateNotifierProvider<
    SpotifyTransferController, SpotifyTransferUiState>(
  (ref) =>
      SpotifyTransferController(gateway: ref.watch(coreGatewayProvider)),
);