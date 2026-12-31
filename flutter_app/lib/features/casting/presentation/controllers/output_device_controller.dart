/// Output Device / Casting controller (`MIGRATION_PLAN.md` §12 Phase 12).
///
/// Owns device discovery, capability gating, and connection lifecycle. Every
/// async operation is fenced by a monotonic generation id so stale results
/// from superseded scans or connections never mutate state.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/output_device_entities.dart';
import '../../domain/repositories/output_device_gateway.dart';

/// Immutable UI state of the output device flow.
@immutable
class OutputDeviceUiState {
  const OutputDeviceUiState({
    this.phase = OutputConnectionPhase.idle,
    this.capabilities = const [],
    this.devices = const [],
    this.activeDeviceId = 'local_device',
    this.pendingDeviceId,
    this.lastScanEpochMs,
    this.noticeMessage,
    this.errorMessage,
  });

  final OutputConnectionPhase phase;
  final List<OutputRouteCapability> capabilities;
  final List<OutputDeviceEntity> devices;
  final String activeDeviceId;
  final String? pendingDeviceId;
  final int? lastScanEpochMs;
  final String? noticeMessage;
  final String? errorMessage;

  OutputDeviceEntity? get activeDevice {
    for (final device in devices) {
      if (device.id == activeDeviceId) return device;
    }
    return null;
  }

  bool get isCastingRemotely =>
      activeDevice != null &&
      !activeDevice!.isLocal &&
      activeDevice!.isConnected;

  OutputDeviceUiState copyWith({
    OutputConnectionPhase? phase,
    List<OutputRouteCapability>? capabilities,
    List<OutputDeviceEntity>? devices,
    String? activeDeviceId,
    Object? pendingDeviceId = _unset,
    Object? lastScanEpochMs = _unset,
    Object? noticeMessage = _unset,
    Object? errorMessage = _unset,
  }) {
    return OutputDeviceUiState(
      phase: phase ?? this.phase,
      capabilities: capabilities ?? this.capabilities,
      devices: devices ?? this.devices,
      activeDeviceId: activeDeviceId ?? this.activeDeviceId,
      pendingDeviceId: identical(pendingDeviceId, _unset)
          ? this.pendingDeviceId
          : pendingDeviceId as String?,
      lastScanEpochMs: identical(lastScanEpochMs, _unset)
          ? this.lastScanEpochMs
          : lastScanEpochMs as int?,
      noticeMessage: identical(noticeMessage, _unset)
          ? this.noticeMessage
          : noticeMessage as String?,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OutputDeviceUiState &&
          other.phase == phase &&
          _listEquals(other.capabilities, capabilities) &&
          _listEquals(other.devices, devices) &&
          other.activeDeviceId == activeDeviceId &&
          other.pendingDeviceId == pendingDeviceId &&
          other.lastScanEpochMs == lastScanEpochMs &&
          other.noticeMessage == noticeMessage &&
          other.errorMessage == errorMessage;

  @override
  int get hashCode => Object.hash(
        phase,
        Object.hashAll(capabilities),
        Object.hashAll(devices),
        activeDeviceId,
        pendingDeviceId,
        lastScanEpochMs,
        noticeMessage,
        errorMessage,
      );
}

const Object _unset = Object();

/// Drives the output device flow against an [OutputDeviceGateway].
class OutputDeviceController extends StateNotifier<OutputDeviceUiState> {
  OutputDeviceController({required OutputDeviceGateway gateway})
      : _gateway = gateway,
        super(const OutputDeviceUiState());

  final OutputDeviceGateway _gateway;

  /// Monotonic operation generation. Stale async results are discarded when
  /// a newer operation supersedes them.
  int _opId = 0;

  int get _now => DateTime.now().millisecondsSinceEpoch;

  /// Refreshes capabilities and scans for available devices.
  Future<void> refreshDevices() async {
    final myOp = ++_opId;
    state = state.copyWith(
      phase: OutputConnectionPhase.scanning,
      errorMessage: null,
      noticeMessage: null,
    );

    try {
      final results = await Future.wait([
        _gateway.queryCapabilities(),
        _gateway.scanDevices(),
      ]);
      if (!mounted || _opId != myOp) return;

      final capabilities = results[0] as List<OutputRouteCapability>;
      final devices = results[1] as List<OutputDeviceEntity>;

      // Keep the active device honest: if it disappeared from the scan,
      // fall back to the local device instead of faking a connection.
      var activeDeviceId = state.activeDeviceId;
      if (!devices.any((d) => d.id == activeDeviceId && d.isConnected)) {
        activeDeviceId = 'local_device';
      }

      state = state.copyWith(
        phase: OutputConnectionPhase.idle,
        capabilities: capabilities,
        devices: devices,
        activeDeviceId: activeDeviceId,
        lastScanEpochMs: _now,
      );
    } catch (error) {
      if (!mounted || _opId != myOp) return;
      state = state.copyWith(
        phase: OutputConnectionPhase.error,
        errorMessage: 'Device scan failed: $error',
      );
    }
  }

  /// Selects [deviceId] as the active output device. Local targets go through
  /// [disconnectToLocal]; remote targets must be available and SDK-ready, and
  /// the gateway must confirm the connection before it becomes active.
  Future<void> selectDevice(String deviceId) async {
    final target = _findDevice(deviceId);
    final isLocalTarget = target == null || target.isLocal;

    if (isLocalTarget) {
      await disconnectToLocal();
      return;
    }

    final device = target;
    if (!device.isAvailable) {
      state = state.copyWith(
        errorMessage: '${device.name} is not available right now.',
      );
      return;
    }

    final capability = state.capabilities
        .where((c) => c.protocol == device.protocol)
        .firstOrNull;
    if (capability == null || !capability.isSupportedOnPlatform) {
      state = state.copyWith(
        errorMessage:
            '${device.protocol.displayLabel} is not supported on this platform.',
      );
      return;
    }
    if (!capability.isSdkReady) {
      state = state.copyWith(
        errorMessage:
            '${device.protocol.displayLabel} is unavailable: '
            '${capability.reasonIfUnavailable ?? 'not ready on this build'}.',
      );
      return;
    }

    final myOp = ++_opId;
    final previousActiveId = state.activeDeviceId;
    state = state.copyWith(
      phase: OutputConnectionPhase.connecting,
      pendingDeviceId: deviceId,
      errorMessage: null,
      noticeMessage: null,
    );

    try {
      final connected = await _gateway.connectDevice(deviceId);
      if (!mounted || _opId != myOp) return;

      if (!connected.isConnected) {
        // Honest rollback: the gateway did not confirm the connection.
        state = state.copyWith(
          phase: OutputConnectionPhase.idle,
          pendingDeviceId: null,
          activeDeviceId: previousActiveId,
          errorMessage:
              '${connected.name} did not confirm the connection. Staying on '
              'the previous output.',
        );
        return;
      }

      state = state.copyWith(
        phase: OutputConnectionPhase.connected,
        pendingDeviceId: null,
        activeDeviceId: connected.id,
        devices: [
          for (final d in state.devices)
            if (d.id == connected.id)
              connected
            else
              d.copyWith(isConnected: false),
        ],
        noticeMessage: 'Casting to ${connected.name}.',
      );
    } catch (error) {
      if (!mounted || _opId != myOp) return;
      state = state.copyWith(
        phase: OutputConnectionPhase.error,
        pendingDeviceId: null,
        activeDeviceId: previousActiveId,
        errorMessage: 'Connection failed: $error',
      );
    }
  }

  /// Disconnects from any remote device and returns to the local device.
  Future<void> disconnectToLocal() async {
    final myOp = ++_opId;
    state = state.copyWith(
      phase: OutputConnectionPhase.disconnecting,
      pendingDeviceId: null,
      errorMessage: null,
    );

    try {
      await _gateway.disconnectToLocal();
      if (!mounted || _opId != myOp) return;
      state = state.copyWith(
        phase: OutputConnectionPhase.connected,
        activeDeviceId: 'local_device',
        devices: [
          for (final d in state.devices)
            d.copyWith(isConnected: d.isLocal),
        ],
        noticeMessage: 'Playing on this device.',
      );
    } catch (error) {
      if (!mounted || _opId != myOp) return;
      state = state.copyWith(
        phase: OutputConnectionPhase.error,
        activeDeviceId: 'local_device',
        errorMessage: 'Could not disconnect: $error',
      );
    }
  }

  OutputDeviceEntity? _findDevice(String deviceId) {
    for (final device in state.devices) {
      if (device.id == deviceId) return device;
    }
    return null;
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