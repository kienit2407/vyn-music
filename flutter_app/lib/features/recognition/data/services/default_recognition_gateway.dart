/// Pure-Dart default recognition gateway (`MIGRATION_PLAN.md` §12 Phase 12).
///
/// Zero `package:flutter/` or Riverpod imports. This is the honest
/// capability-gated default used when no native microphone/fingerprint engine
/// is bound to the build: it never fabricates tracks and never pretends a
/// permission was granted. Tests and platform bindings may override any method.
library;

import '../../domain/entities/recognition_entities.dart';
import '../../domain/repositories/recognition_gateway.dart';

/// Default [RecognitionGateway] that reports the engine as not connected.
class DefaultRecognitionGateway implements RecognitionGateway {
  const DefaultRecognitionGateway();

  @override
  Future<MicrophonePermissionStatus> checkPermission() async =>
      MicrophonePermissionStatus.notDetermined;

  @override
  Future<MicrophonePermissionStatus> requestPermission() async =>
      MicrophonePermissionStatus.denied;

  @override
  Future<bool> openOsSettings() async => false;

  @override
  Future<AudioRouteSnapshot> acquireMicrophoneRoute() async =>
      AudioRouteSnapshot(
        routeId: 'local_speaker',
        routeLabel: 'This device',
        wasPlaying: false,
        activeTrackId: null,
        capturedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
      );

  @override
  Future<void> releaseMicrophoneRoute(AudioRouteSnapshot snapshot) async {
    // No-op: the default gateway never actually changes the audio route.
  }

  @override
  Future<RecognitionOutcome> recognizeFromMicrophone({
    required int attemptNumber,
    required bool Function() isCancelled,
  }) async =>
      const RecognitionOutcome(
        kind: RecognitionOutcomeKind.error,
        errorMessage:
            'Microphone recognition engine is not connected on this build. '
            'No audio was uploaded or fabricated.',
      );
}