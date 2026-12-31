/// Pure-Dart recognition gateway interface (`MIGRATION_PLAN.md` §12 Phase 12).
///
/// Zero `package:flutter/` or Riverpod imports. Implementations must be
/// honest: never fabricate tracks, never claim a permission that was not
/// actually granted by the platform.
library;

import '../entities/recognition_entities.dart';

/// Platform-facing microphone permission, route capture, and recognition API.
abstract interface class RecognitionGateway {
  /// Reads the current microphone permission without prompting.
  Future<MicrophonePermissionStatus> checkPermission();

  /// Requests the microphone permission, prompting the OS when possible.
  Future<MicrophonePermissionStatus> requestPermission();

  /// Opens the OS microphone settings page. Returns false when unsupported.
  Future<bool> openOsSettings();

  /// Captures the current audio route before the microphone is opened.
  Future<AudioRouteSnapshot> acquireMicrophoneRoute();

  /// Restores the audio route captured by [acquireMicrophoneRoute].
  Future<void> releaseMicrophoneRoute(AudioRouteSnapshot snapshot);

  /// Listens to the microphone and recognizes the playing music.
  ///
  /// [isCancelled] is polled by the implementation; when it returns true the
  /// attempt must stop and report a cancelled outcome without fabricating
  /// results.
  Future<RecognitionOutcome> recognizeFromMicrophone({
    required int attemptNumber,
    required bool Function() isCancelled,
  });
}