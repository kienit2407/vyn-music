import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/default_transfer_gateway.dart';
import '../../domain/repositories/transfer_gateway.dart';
import '../controllers/transfer_controller.dart';

/// Default transfer gateway; replace with an authorized OAuth-backed
/// implementation once endpoints are configured.
final transferGatewayProvider = Provider<TransferGateway>(
  (ref) => const DefaultTransferGateway(),
);

/// Controller for the Playlist Transfer flow.
final transferControllerProvider =
    StateNotifierProvider<TransferController, TransferUiState>(
  (ref) => TransferController(gateway: ref.watch(transferGatewayProvider)),
);