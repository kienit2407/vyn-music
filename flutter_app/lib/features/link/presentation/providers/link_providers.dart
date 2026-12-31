// Riverpod providers for the Aeri Link feature.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/default_link_gateway.dart';
import '../../domain/repositories/link_gateway.dart';
import '../controllers/link_controller.dart';

final Provider<LinkGateway> linkGatewayProvider = Provider<LinkGateway>(
  (ref) => const DefaultLinkGateway(),
);

final StateNotifierProvider<LinkController, LinkUiState> linkControllerProvider =
    StateNotifierProvider<LinkController, LinkUiState>(
  (ref) => LinkController(gateway: ref.watch(linkGatewayProvider)),
);