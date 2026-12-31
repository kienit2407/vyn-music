import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/integrations_entities.dart';
import '../controllers/integrations_controller.dart';

final integrationsGatewayProvider = Provider<IntegrationsGateway>(
  (ref) => const DefaultIntegrationsGateway(),
);

final integrationsControllerProvider =
    StateNotifierProvider<IntegrationsController, IntegrationsUiState>(
      (ref) => IntegrationsController(
        gateway: ref.watch(integrationsGatewayProvider),
      ),
    );
