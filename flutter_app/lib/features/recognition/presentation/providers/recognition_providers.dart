/// Riverpod providers for the Music Recognition flow (`MIGRATION_PLAN.md`
/// §12 Phase 12).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/presentation/providers/device_library_providers.dart';
import '../../data/services/default_recognition_gateway.dart';
import '../../domain/repositories/recognition_gateway.dart';
import '../controllers/recognition_controller.dart';

/// App-lifetime recognition gateway. Swap via provider override to bind a
/// native microphone/fingerprint engine.
final recognitionGatewayProvider = Provider<RecognitionGateway>(
  (ref) => const DefaultRecognitionGateway(),
);

/// App-lifetime recognition controller. Verified matches are recorded into
/// the real Device Library Recognized History — never fabricated entries.
final recognitionControllerProvider =
    StateNotifierProvider<RecognitionController, RecognitionUiState>(
  (ref) => RecognitionController(
    gateway: ref.watch(recognitionGatewayProvider),
    onVerifiedMatch: (entry) => ref
        .read(deviceLibraryControllerProvider.notifier)
        .recordRealRecognitionResult(entry),
  ),
);