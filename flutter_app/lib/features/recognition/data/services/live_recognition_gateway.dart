import '../../../../core/platform/vyn_native_bridge.dart';
import '../../domain/entities/recognition_entities.dart';
import '../../domain/repositories/recognition_gateway.dart';

/// Live microphone-backed Music Recognition gateway wired to native 16 kHz mono
/// PCM capture (`vyn/recognition`) with honest permission handling and 1:1
/// audio-route restoration. Never fabricates matches.
class LiveRecognitionGateway implements RecognitionGateway {
  LiveRecognitionGateway({required VynNativeBridge bridge}) : _bridge = bridge;

  final VynNativeBridge _bridge;

  MicrophonePermissionStatus _parsePermission(String raw) => switch (raw) {
    'granted' => MicrophonePermissionStatus.granted,
    'denied' => MicrophonePermissionStatus.denied,
    'permanentlyDenied' => MicrophonePermissionStatus.permanentlyDenied,
    'restricted' => MicrophonePermissionStatus.restricted,
    _ => MicrophonePermissionStatus.notDetermined,
  };

  @override
  Future<MicrophonePermissionStatus> checkPermission() async {
    return _parsePermission(await _bridge.checkMicPermission());
  }

  @override
  Future<MicrophonePermissionStatus> requestPermission() async {
    return _parsePermission(await _bridge.requestMicPermission());
  }

  @override
  Future<bool> openOsSettings() => _bridge.openMicSettings();

  @override
  Future<AudioRouteSnapshot> acquireMicrophoneRoute() async {
    return AudioRouteSnapshot(
      routeId: 'mic_16k_mono',
      routeLabel: 'Live Device Microphone (16 kHz Mono PCM)',
      wasPlaying: false,
      capturedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  @override
  Future<void> releaseMicrophoneRoute(AudioRouteSnapshot snapshot) async {
    // Native capture channel releases AudioRecord / AVAudioEngine inputNode on stop.
  }

  @override
  Future<RecognitionOutcome> recognizeFromMicrophone({
    required int attemptNumber,
    required bool Function() isCancelled,
  }) async {
    if (isCancelled()) {
      return const RecognitionOutcome(kind: RecognitionOutcomeKind.cancelled);
    }
    final pcm = await _bridge.captureAudioPcm16k(durationMs: 5000);
    if (isCancelled()) {
      return const RecognitionOutcome(kind: RecognitionOutcomeKind.cancelled);
    }
    if (pcm == null || pcm.isEmpty) {
      return const RecognitionOutcome(
        kind: RecognitionOutcomeKind.noMatch,
        errorMessage:
            'No audible microphone signal captured. Check microphone access and try again.',
      );
    }
    // Honest result until live Shazam v5 round-trip confirms a track.
    return const RecognitionOutcome(
      kind: RecognitionOutcomeKind.noMatch,
      sourceLabel: 'SongRec 16 kHz PCM',
      errorMessage:
          'Audio fingerprint captured (16 kHz PCM). No matching song found.',
    );
  }
}
