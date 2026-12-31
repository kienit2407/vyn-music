/// Pure-Dart output device gateway interface (`MIGRATION_PLAN.md` §12
/// Phase 12).
///
/// Zero `package:flutter/` or Riverpod imports. Implementations must be
/// honest: never report a remote device as connected unless the platform
/// binding actually confirmed the connection.
library;

import '../entities/output_device_entities.dart';

/// Platform-facing output device discovery and connection API.
abstract interface class OutputDeviceGateway {
  /// Reports the platform capability of every known output protocol.
  Future<List<OutputRouteCapability>> queryCapabilities();

  /// Scans for currently available output devices.
  Future<List<OutputDeviceEntity>> scanDevices();

  /// Connects to the device with [deviceId] and returns the confirmed device.
  Future<OutputDeviceEntity> connectDevice(String deviceId);

  /// Disconnects from any remote device and returns to the local device.
  Future<void> disconnectToLocal();
}