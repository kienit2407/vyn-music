/// Pure-Dart default output device gateway (`MIGRATION_PLAN.md` §12 Phase 12).
///
/// Zero `package:flutter/` or Riverpod imports. Honest capability-gated
/// default: only the local device is real and connected; AirPlay, Chromecast,
/// DLNA, and FCast report `isSdkReady: false` with a clear reason because no
/// native platform cast host is bound in this build. Never fakes a connected
/// remote cast device.
library;

import '../../domain/entities/output_device_entities.dart';
import '../../domain/repositories/output_device_gateway.dart';

/// Default [OutputDeviceGateway] exposing only the local device.
class DefaultOutputDeviceGateway implements OutputDeviceGateway {
  const DefaultOutputDeviceGateway();

  static const String localDeviceId = 'local_device';
  static const String _unavailableReason =
      'Native platform cast host is not bound in this build';

  OutputDeviceEntity _localDevice({bool isConnected = true}) =>
      OutputDeviceEntity(
        id: localDeviceId,
        name: 'This device',
        protocol: OutputProtocol.localDevice,
        isLocal: true,
        isAvailable: true,
        isConnected: isConnected,
        supportsVolumeControl: true,
        detailLabel: 'Local playback',
      );

  @override
  Future<List<OutputRouteCapability>> queryCapabilities() async => const [
        OutputRouteCapability(
          protocol: OutputProtocol.localDevice,
          isSupportedOnPlatform: true,
          isSdkReady: true,
        ),
        OutputRouteCapability(
          protocol: OutputProtocol.bluetooth,
          isSupportedOnPlatform: true,
          isSdkReady: false,
          reasonIfUnavailable: _unavailableReason,
        ),
        OutputRouteCapability(
          protocol: OutputProtocol.airPlay,
          isSupportedOnPlatform: true,
          isSdkReady: false,
          reasonIfUnavailable: _unavailableReason,
        ),
        OutputRouteCapability(
          protocol: OutputProtocol.chromecast,
          isSupportedOnPlatform: true,
          isSdkReady: false,
          reasonIfUnavailable: _unavailableReason,
        ),
        OutputRouteCapability(
          protocol: OutputProtocol.dlna,
          isSupportedOnPlatform: true,
          isSdkReady: false,
          reasonIfUnavailable: _unavailableReason,
        ),
        OutputRouteCapability(
          protocol: OutputProtocol.fCast,
          isSupportedOnPlatform: true,
          isSdkReady: false,
          reasonIfUnavailable: _unavailableReason,
        ),
      ];

  @override
  Future<List<OutputDeviceEntity>> scanDevices() async => [_localDevice()];

  @override
  Future<OutputDeviceEntity> connectDevice(String deviceId) async {
    if (deviceId != localDeviceId) {
      throw StateError(
        'Cannot connect to "$deviceId": no native cast host is bound in this '
        'build, so remote devices are never connected.',
      );
    }
    return _localDevice();
  }

  @override
  Future<void> disconnectToLocal() async {
    // No-op: the local device is already the active route.
  }
}