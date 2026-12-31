// Pure-Dart Aeri Link domain entities (zero Flutter, Riverpod, or FRB imports).

enum LinkConnectionState {
  unpaired,
  pairing,
  connected,
  stale,
  disconnected,
  unconfigured,
  error,
}

extension LinkConnectionStateLabel on LinkConnectionState {
  String get displayLabel {
    switch (this) {
      case LinkConnectionState.unpaired:
        return 'Not paired';
      case LinkConnectionState.pairing:
        return 'Pairing';
      case LinkConnectionState.connected:
        return 'Connected';
      case LinkConnectionState.stale:
        return 'Stale';
      case LinkConnectionState.disconnected:
        return 'Disconnected';
      case LinkConnectionState.unconfigured:
        return 'Not configured';
      case LinkConnectionState.error:
        return 'Error';
    }
  }
}

class PairedLinkDeviceEntity {
  const PairedLinkDeviceEntity({
    required this.deviceId,
    required this.deviceName,
    required this.platformLabel,
    this.connectionState = LinkConnectionState.unpaired,
    this.pairedAtEpochMs = 0,
    this.lastSeenEpochMs = 0,
    this.capabilities = const [],
  });

  final String deviceId;
  final String deviceName;
  final String platformLabel;
  final LinkConnectionState connectionState;
  final int pairedAtEpochMs;
  final int lastSeenEpochMs;
  final List<String> capabilities;

  PairedLinkDeviceEntity copyWith({
    String? deviceId,
    String? deviceName,
    String? platformLabel,
    LinkConnectionState? connectionState,
    int? pairedAtEpochMs,
    int? lastSeenEpochMs,
    List<String>? capabilities,
  }) {
    return PairedLinkDeviceEntity(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      platformLabel: platformLabel ?? this.platformLabel,
      connectionState: connectionState ?? this.connectionState,
      pairedAtEpochMs: pairedAtEpochMs ?? this.pairedAtEpochMs,
      lastSeenEpochMs: lastSeenEpochMs ?? this.lastSeenEpochMs,
      capabilities: capabilities ?? this.capabilities,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PairedLinkDeviceEntity &&
          deviceId == other.deviceId &&
          deviceName == other.deviceName &&
          platformLabel == other.platformLabel &&
          connectionState == other.connectionState &&
          pairedAtEpochMs == other.pairedAtEpochMs &&
          lastSeenEpochMs == other.lastSeenEpochMs &&
          _listEquals(capabilities, other.capabilities);

  @override
  int get hashCode => Object.hash(
        deviceId,
        deviceName,
        platformLabel,
        connectionState,
        pairedAtEpochMs,
        lastSeenEpochMs,
        Object.hashAll(capabilities),
      );
}

abstract final class SafeLinkSettingsFilter {
  static const Set<String> allowedKeys = <String>{
    'themePresetId',
    'highContrast',
    'reduceMotion',
    'gaplessPlayback',
    'skipSilence',
    // Upstream `#115`: remote speed & audio effects preset control over Link.
    'remoteSpeed',
    'remoteEffectsPreset',
  };

  static final RegExp _secretKeyPattern = RegExp(
    r'(token|secret|cookie|password|auth|key|credential|session|path|bearer|oauth)',
    caseSensitive: false,
  );

  /// Returns an unmodifiable map containing ONLY keys in [allowedKeys] that do
  /// not match the secret pattern and hold primitive (String/bool/num) values.
  static Map<String, Object?> sanitize(Map<String, Object?> raw) {
    final result = <String, Object?>{};
    for (final entry in raw.entries) {
      if (!allowedKeys.contains(entry.key)) continue;
      if (_secretKeyPattern.hasMatch(entry.key)) continue;
      final value = entry.value;
      if (entry.key == 'remoteSpeed' && value is num && value.isFinite) {
        result[entry.key] = value.toDouble().clamp(0.5, 2.0);
        continue;
      }
      if (value is String || value is bool || value is num) {
        result[entry.key] = value;
      }
    }
    return Map<String, Object?>.unmodifiable(result);
  }

  /// Returns the keys present in [raw] that [sanitize] excluded.
  static List<String> strippedKeys(Map<String, Object?> raw) {
    return raw.keys.where((key) => !allowedKeys.contains(key)).toList();
  }
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}