/// Pure-Dart output device / casting domain entities (`MIGRATION_PLAN.md`
/// §12 Phase 12; `FEATURE_PARITY.md` Output Device rows).
///
/// Zero `package:flutter/` or Riverpod imports. Strictly enforces honesty:
/// a remote cast device is only ever marked connected when the platform
/// binding actually confirms the connection.
library;

/// Transport protocol used to reach an output device.
enum OutputProtocol {
  localDevice,
  bluetooth,
  airPlay,
  chromecast,
  dlna,
  fCast;

  String get displayLabel => switch (this) {
        OutputProtocol.localDevice => 'This device',
        OutputProtocol.bluetooth => 'Bluetooth',
        OutputProtocol.airPlay => 'AirPlay',
        OutputProtocol.chromecast => 'Chromecast',
        OutputProtocol.dlna => 'DLNA',
        OutputProtocol.fCast => 'FCast',
      };
}

/// Connection lifecycle phase of the output device flow.
enum OutputConnectionPhase {
  idle,
  scanning,
  connecting,
  connected,
  disconnecting,
  unavailable,
  error,
}

/// Platform capability report for one output protocol.
class OutputRouteCapability {
  const OutputRouteCapability({
    required this.protocol,
    required this.isSupportedOnPlatform,
    required this.isSdkReady,
    this.reasonIfUnavailable,
  });

  final OutputProtocol protocol;
  final bool isSupportedOnPlatform;
  final bool isSdkReady;
  final String? reasonIfUnavailable;

  bool get isUsable => isSupportedOnPlatform && isSdkReady;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OutputRouteCapability &&
          other.protocol == protocol &&
          other.isSupportedOnPlatform == isSupportedOnPlatform &&
          other.isSdkReady == isSdkReady &&
          other.reasonIfUnavailable == reasonIfUnavailable;

  @override
  int get hashCode => Object.hash(
        protocol,
        isSupportedOnPlatform,
        isSdkReady,
        reasonIfUnavailable,
      );
}

/// A discoverable or connected audio output device.
class OutputDeviceEntity {
  const OutputDeviceEntity({
    required this.id,
    required this.name,
    required this.protocol,
    required this.isLocal,
    required this.isAvailable,
    required this.isConnected,
    required this.supportsVolumeControl,
    this.detailLabel,
  });

  final String id;
  final String name;
  final OutputProtocol protocol;
  final bool isLocal;
  final bool isAvailable;
  final bool isConnected;
  final bool supportsVolumeControl;
  final String? detailLabel;

  OutputDeviceEntity copyWith({
    String? id,
    String? name,
    OutputProtocol? protocol,
    bool? isLocal,
    bool? isAvailable,
    bool? isConnected,
    bool? supportsVolumeControl,
    String? detailLabel,
  }) {
    return OutputDeviceEntity(
      id: id ?? this.id,
      name: name ?? this.name,
      protocol: protocol ?? this.protocol,
      isLocal: isLocal ?? this.isLocal,
      isAvailable: isAvailable ?? this.isAvailable,
      isConnected: isConnected ?? this.isConnected,
      supportsVolumeControl:
          supportsVolumeControl ?? this.supportsVolumeControl,
      detailLabel: detailLabel ?? this.detailLabel,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OutputDeviceEntity &&
          other.id == id &&
          other.name == name &&
          other.protocol == protocol &&
          other.isLocal == isLocal &&
          other.isAvailable == isAvailable &&
          other.isConnected == isConnected &&
          other.supportsVolumeControl == supportsVolumeControl &&
          other.detailLabel == detailLabel;

  @override
  int get hashCode => Object.hash(
        id,
        name,
        protocol,
        isLocal,
        isAvailable,
        isConnected,
        supportsVolumeControl,
        detailLabel,
      );
}