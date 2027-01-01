import 'package:flutter/services.dart';

/// Unified platform channel bridge connecting Flutter to native Android
/// (Media3/ExoPlayer, MediaSession, Equalizer, PiP, SAF, AudioRecord, NsdManager,
/// AppWidget, Notifications) and iOS (AVPlayer/AVAudioEngine, MPRemoteCommandCenter,
/// AVPictureInPictureController, UIDocumentPicker, NWBrowser, UNUserNotificationCenter).
///
/// Every call catches [MissingPluginException] cleanly so host widget/unit tests
/// remain 100% deterministic without native runners.
class VynNativeBridge {
  const VynNativeBridge();

  static const MethodChannel audioChannel = MethodChannel('vyn/audio');
  static const MethodChannel filePickerChannel = MethodChannel('vyn/file_picker');
  static const MethodChannel recognitionChannel = MethodChannel('vyn/recognition');
  static const MethodChannel castingChannel = MethodChannel('vyn/casting');
  static const MethodChannel osUtilsChannel = MethodChannel('vyn/os_utils');

  // ---------------------------------------------------------------------------
  // 1. Audio Playback, Background MediaSession & Video / PiP
  // ---------------------------------------------------------------------------

  Future<bool> loadAndPlayUrl({
    required String url,
    required String trackId,
    required String title,
    required String artist,
    String? artworkUrl,
    bool isVideo = false,
    Map<String, String> headers = const <String, String>{},
  }) async {
    try {
      final ok = await audioChannel.invokeMethod<bool>('loadAndPlay', <String, Object?>{
        'url': url,
        'trackId': trackId,
        'title': title,
        'artist': artist,
        'artworkUrl': artworkUrl,
        'isVideo': isVideo,
        'headers': headers,
      });
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> play() async {
    try {
      await audioChannel.invokeMethod<void>('play');
    } on MissingPluginException {
      // Host test environment.
    } on PlatformException {
      // Handled by caller state.
    }
  }

  Future<void> pause() async {
    try {
      await audioChannel.invokeMethod<void>('pause');
    } on MissingPluginException {
      // Host test environment.
    } on PlatformException {
      // Handled by caller state.
    }
  }

  Future<void> seek(int positionMs) async {
    try {
      await audioChannel.invokeMethod<void>('seek', <String, Object>{
        'positionMs': positionMs,
      });
    } on MissingPluginException {
      // Host test environment.
    } on PlatformException {
      // Handled by caller state.
    }
  }

  Future<void> stop() async {
    try {
      await audioChannel.invokeMethod<void>('stop');
    } on MissingPluginException {
      // Host test environment.
    } on PlatformException {
      // Handled by caller state.
    }
  }

  Future<void> setVolumeAndRate({
    required double volume,
    required double rate,
  }) async {
    try {
      await audioChannel.invokeMethod<void>('setVolumeAndRate', <String, Object>{
        'volume': volume.clamp(0.0, 1.0),
        'rate': rate.clamp(0.5, 2.0),
      });
    } on MissingPluginException {
      // Host test environment.
    } on PlatformException {
      // Handled by caller state.
    }
  }

  // ---------------------------------------------------------------------------
  // 2. Real Audio DSP / 10-Band EQ / Speed / Reverb
  // ---------------------------------------------------------------------------

  Future<bool> applyDsp({
    required bool eqEnabled,
    required List<double> bandGainsDb,
    required double preampDb,
    required double speed,
    required double pitchSemitones,
    required double reverbWet,
    required bool crossfeedEnabled,
    required bool monoEnabled,
    required double balance,
    required bool nightMode,
    required bool loudnessNormalization,
  }) async {
    try {
      final ok = await audioChannel.invokeMethod<bool>('applyDsp', <String, Object>{
        'eqEnabled': eqEnabled,
        'bandGainsDb': bandGainsDb,
        'preampDb': preampDb,
        'speed': speed,
        'pitchSemitones': pitchSemitones,
        'reverbWet': reverbWet,
        'crossfeedEnabled': crossfeedEnabled,
        'monoEnabled': monoEnabled,
        'balance': balance,
        'nightMode': nightMode,
        'loudnessNormalization': loudnessNormalization,
      });
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // 3. Native PiP (Android Picture-in-Picture / iOS AVPictureInPictureController)
  // ---------------------------------------------------------------------------

  Future<bool> isPipSupported() async {
    try {
      final supported = await audioChannel.invokeMethod<bool>('isPipSupported');
      return supported ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> enterPip() async {
    try {
      final entered = await audioChannel.invokeMethod<bool>('enterPip');
      return entered ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // 4. Native Document / Audio File Picker (Android SAF / iOS UIDocumentPicker)
  // ---------------------------------------------------------------------------

  Future<List<Map<String, Object?>>> pickLocalAudioFiles() async {
    try {
      final raw = await filePickerChannel.invokeMethod<List<Object?>>(
        'pickAudioFiles',
      );
      if (raw == null) return const <Map<String, Object?>>[];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(
            (m) => m.map<String, Object?>(
              (k, v) => MapEntry<String, Object?>('$k', v),
            ),
          )
          .toList(growable: false);
    } on MissingPluginException {
      return const <Map<String, Object?>>[];
    } on PlatformException {
      return const <Map<String, Object?>>[];
    }
  }

  // ---------------------------------------------------------------------------
  // 5. Native Microphone Capture (16 kHz mono PCM) for Music Recognition
  // ---------------------------------------------------------------------------

  Future<String> checkMicPermission() async {
    try {
      return await recognitionChannel.invokeMethod<String>('checkPermission') ??
          'notDetermined';
    } on MissingPluginException {
      return 'restricted';
    } on PlatformException {
      return 'denied';
    }
  }

  Future<String> requestMicPermission() async {
    try {
      return await recognitionChannel.invokeMethod<String>(
            'requestPermission',
          ) ??
          'denied';
    } on MissingPluginException {
      return 'restricted';
    } on PlatformException {
      return 'denied';
    }
  }

  Future<bool> openMicSettings() async {
    try {
      return await recognitionChannel.invokeMethod<bool>('openSettings') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<Uint8List?> captureAudioPcm16k({int durationMs = 5000}) async {
    try {
      return await recognitionChannel.invokeMethod<Uint8List>(
        'capturePcm16k',
        <String, Object>{'durationMs': durationMs},
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // 6. Native LAN Casting Discovery & Playback (AirPlay / Chromecast / DLNA / FCast)
  // ---------------------------------------------------------------------------

  Future<List<Map<String, Object?>>> scanLanCastDevices() async {
    try {
      final raw = await castingChannel.invokeMethod<List<Object?>>(
        'scanDevices',
      );
      if (raw == null) return const <Map<String, Object?>>[];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(
            (m) => m.map<String, Object?>(
              (k, v) => MapEntry<String, Object?>('$k', v),
            ),
          )
          .toList(growable: false);
    } on MissingPluginException {
      return const <Map<String, Object?>>[];
    } on PlatformException {
      return const <Map<String, Object?>>[];
    }
  }

  Future<bool> connectCastDevice({
    required String deviceId,
    required String protocol,
  }) async {
    try {
      return await castingChannel.invokeMethod<bool>(
            'connectDevice',
            <String, Object>{'deviceId': deviceId, 'protocol': protocol},
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> disconnectCastDevice() async {
    try {
      await castingChannel.invokeMethod<void>('disconnect');
    } on MissingPluginException {
      // Host test environment.
    } on PlatformException {
      // Handled by caller.
    }
  }

  // ---------------------------------------------------------------------------
  // 7. OS Widgets, Quick Settings Tiles & Release Notifications
  // ---------------------------------------------------------------------------

  Future<void> updateHomeWidget({
    required String title,
    required String artist,
    required bool isPlaying,
  }) async {
    try {
      await osUtilsChannel.invokeMethod<void>(
        'updateHomeWidget',
        <String, Object>{
          'title': title,
          'artist': artist,
          'isPlaying': isPlaying,
        },
      );
    } on MissingPluginException {
      // Host test environment.
    } on PlatformException {
      // Non-fatal UI utility.
    }
  }

  Future<bool> showArtistReleaseNotification({
    required String artistName,
    required String releaseTitle,
  }) async {
    try {
      return await osUtilsChannel.invokeMethod<bool>(
            'showReleaseNotification',
            <String, Object>{
              'artistName': artistName,
              'releaseTitle': releaseTitle,
            },
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
