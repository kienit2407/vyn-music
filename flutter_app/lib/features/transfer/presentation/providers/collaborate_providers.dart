import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/collaborate_entities.dart';
import '../controllers/collaborate_controller.dart';

/// Default collaborate gateway; replace with an authorized
/// account-backed implementation once collaboration is configured.
final collaborateGatewayProvider = Provider<CollaborateGateway>(
  (ref) => const DefaultCollaborateGateway(),
);

/// Controller for the Collaborate Dialog flow.
final collaborateControllerProvider =
    StateNotifierProvider<CollaborateController, CollaborateUiState>(
  (ref) => CollaborateController(gateway: ref.watch(collaborateGatewayProvider)),
);