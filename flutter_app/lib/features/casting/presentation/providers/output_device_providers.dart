/// Riverpod providers for the Output Device / Casting flow (`MIGRATION_PLAN.md`
/// §12 Phase 12).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/default_output_device_gateway.dart';
import '../../domain/repositories/output_device_gateway.dart';
import '../controllers/output_device_controller.dart';

/// App-lifetime output device gateway. Swap via provider override to bind a
/// native cast host (AirPlay, Chromecast, DLNA, FCast).
final outputDeviceGatewayProvider = Provider<OutputDeviceGateway>(
  (ref) => const DefaultOutputDeviceGateway(),
);

/// App-lifetime output device controller.
final outputDeviceControllerProvider =
    StateNotifierProvider<OutputDeviceController, OutputDeviceUiState>(
  (ref) => OutputDeviceController(
    gateway: ref.watch(outputDeviceGatewayProvider),
  ),
);