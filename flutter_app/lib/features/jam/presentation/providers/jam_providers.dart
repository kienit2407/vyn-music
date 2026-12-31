// Riverpod providers for the Jam feature.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/default_jam_gateway.dart';
import '../../domain/repositories/jam_gateway.dart';
import '../controllers/jam_controller.dart';

final Provider<JamGateway> jamGatewayProvider = Provider<JamGateway>(
  (ref) => const DefaultJamGateway(),
);

final StateNotifierProvider<JamController, JamUiState> jamControllerProvider =
    StateNotifierProvider<JamController, JamUiState>(
  (ref) => JamController(gateway: ref.watch(jamGatewayProvider)),
);