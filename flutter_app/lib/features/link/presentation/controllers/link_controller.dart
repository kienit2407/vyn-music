// Aeri Link presentation controller (Riverpod StateNotifier).

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/link_entities.dart';
import '../../domain/repositories/link_gateway.dart';

class LinkUiState {
  const LinkUiState({
    this.connectionState = LinkConnectionState.unpaired,
    this.isConfigured = false,
    this.activePairingCode,
    this.pairedDevices = const [],
    this.lastSyncedPayload,
    this.strippedSecretCount = 0,
    this.statusMessage,
    this.errorMessage,
  });

  final LinkConnectionState connectionState;
  final bool isConfigured;
  final String? activePairingCode;
  final List<PairedLinkDeviceEntity> pairedDevices;
  final Map<String, Object?>? lastSyncedPayload;
  final int strippedSecretCount;
  final String? statusMessage;
  final String? errorMessage;

  LinkUiState copyWith({
    LinkConnectionState? connectionState,
    bool? isConfigured,
    String? activePairingCode,
    bool clearPairingCode = false,
    List<PairedLinkDeviceEntity>? pairedDevices,
    Map<String, Object?>? lastSyncedPayload,
    int? strippedSecretCount,
    String? statusMessage,
    bool clearStatusMessage = false,
    String? errorMessage,
    bool clearErrorMessage = false,
  }) {
    return LinkUiState(
      connectionState: connectionState ?? this.connectionState,
      isConfigured: isConfigured ?? this.isConfigured,
      activePairingCode:
          clearPairingCode ? null : (activePairingCode ?? this.activePairingCode),
      pairedDevices: pairedDevices ?? this.pairedDevices,
      lastSyncedPayload: lastSyncedPayload ?? this.lastSyncedPayload,
      strippedSecretCount: strippedSecretCount ?? this.strippedSecretCount,
      statusMessage:
          clearStatusMessage ? null : (statusMessage ?? this.statusMessage),
      errorMessage:
          clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LinkUiState &&
          connectionState == other.connectionState &&
          isConfigured == other.isConfigured &&
          activePairingCode == other.activePairingCode &&
          _listEquals(pairedDevices, other.pairedDevices) &&
          _mapEquals(lastSyncedPayload, other.lastSyncedPayload) &&
          strippedSecretCount == other.strippedSecretCount &&
          statusMessage == other.statusMessage &&
          errorMessage == other.errorMessage;

  @override
  int get hashCode => Object.hash(
        connectionState,
        isConfigured,
        activePairingCode,
        Object.hashAll(pairedDevices),
        Object.hashAll(lastSyncedPayload?.entries ?? const []),
        strippedSecretCount,
        statusMessage,
        errorMessage,
      );
}

class LinkController extends StateNotifier<LinkUiState> {
  LinkController({required LinkGateway gateway})
      : _gateway = gateway,
        super(const LinkUiState());

  final LinkGateway _gateway;
  int _opId = 0;

  Future<void> checkConfiguration() async {
    final opId = ++_opId;
    try {
      final configured = await _gateway.isServiceConfigured();
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        isConfigured: configured,
        connectionState: configured
            ? state.connectionState
            : LinkConnectionState.unconfigured,
        clearErrorMessage: true,
      );
    } catch (error) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        isConfigured: false,
        connectionState: LinkConnectionState.unconfigured,
        errorMessage: error.toString(),
      );
    }
  }

  Future<void> startPairing() async {
    final opId = ++_opId;
    try {
      final configured = await _gateway.isServiceConfigured();
      if (!mounted || opId != _opId) return;
      if (!configured) {
        state = state.copyWith(
          isConfigured: false,
          connectionState: LinkConnectionState.unconfigured,
          statusMessage:
              'Aeri Link relay is not configured with an authorized endpoint.',
          clearErrorMessage: true,
        );
        return;
      }
      final code = await _gateway.generatePairingCode();
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        isConfigured: true,
        connectionState: LinkConnectionState.pairing,
        activePairingCode: code,
        statusMessage: 'Pairing code generated.',
        clearErrorMessage: true,
      );
    } catch (error) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        connectionState: LinkConnectionState.error,
        errorMessage: error.toString(),
      );
    }
  }

  Future<void> pairWithCode(String code) async {
    final trimmed = code.trim();
    if (trimmed.isEmpty) {
      state = state.copyWith(
        connectionState: LinkConnectionState.error,
        errorMessage: 'Pairing code is required.',
      );
      return;
    }
    final opId = ++_opId;
    try {
      final configured = await _gateway.isServiceConfigured();
      if (!mounted || opId != _opId) return;
      if (!configured) {
        state = state.copyWith(
          isConfigured: false,
          connectionState: LinkConnectionState.unconfigured,
          statusMessage:
              'Aeri Link relay is not configured with an authorized endpoint.',
          clearErrorMessage: true,
        );
        return;
      }
      final device = await _gateway.pairWithCode(trimmed);
      if (!mounted || opId != _opId) return;
      final devices = [...state.pairedDevices];
      final index = devices.indexWhere((d) => d.deviceId == device.deviceId);
      if (index >= 0) {
        devices[index] = device;
      } else {
        devices.add(device);
      }
      state = state.copyWith(
        isConfigured: true,
        pairedDevices: devices,
        clearPairingCode: true,
        connectionState: device.connectionState,
        statusMessage: 'Paired with ${device.deviceName}.',
        clearErrorMessage: true,
      );
    } catch (error) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        connectionState: LinkConnectionState.error,
        errorMessage: error.toString(),
      );
    }
  }

  Future<void> cancelPairing() async {
    final opId = ++_opId;
    try {
      await _gateway.cancelPairing();
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        clearPairingCode: true,
        connectionState: state.pairedDevices.isEmpty
            ? LinkConnectionState.unpaired
            : state.pairedDevices.first.connectionState,
        clearErrorMessage: true,
      );
    } catch (error) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        connectionState: LinkConnectionState.error,
        errorMessage: error.toString(),
      );
    }
  }

  Future<void> refreshDeviceStatus(String deviceId) async {
    final opId = ++_opId;
    try {
      final updated = await _gateway.refreshDeviceStatus(deviceId);
      if (!mounted || opId != _opId) return;
      final devices = [...state.pairedDevices];
      final index = devices.indexWhere((d) => d.deviceId == deviceId);
      if (index >= 0) {
        devices[index] = updated;
      } else {
        devices.add(updated);
      }
      state = state.copyWith(
        pairedDevices: devices,
        connectionState: updated.connectionState,
        clearErrorMessage: true,
      );
    } catch (error) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        connectionState: LinkConnectionState.error,
        errorMessage: error.toString(),
      );
    }
  }

  Future<void> forgetDevice(String deviceId) async {
    final opId = ++_opId;
    try {
      await _gateway.forgetDevice(deviceId);
      if (!mounted || opId != _opId) return;
      final devices =
          state.pairedDevices.where((d) => d.deviceId != deviceId).toList();
      state = state.copyWith(
        pairedDevices: devices,
        connectionState: devices.isEmpty
            ? LinkConnectionState.unpaired
            : devices.first.connectionState,
        statusMessage: 'Forgot device $deviceId.',
        clearErrorMessage: true,
      );
    } catch (error) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        connectionState: LinkConnectionState.error,
        errorMessage: error.toString(),
      );
    }
  }

  Future<bool> syncSafeSettings({
    required String deviceId,
    required Map<String, Object?> rawSettings,
  }) async {
    final device =
        state.pairedDevices.where((d) => d.deviceId == deviceId).firstOrNull;
    if (device == null) {
      state = state.copyWith(
        errorMessage: 'Device $deviceId is not paired.',
      );
      return false;
    }
    if (device.connectionState != LinkConnectionState.connected) {
      state = state.copyWith(
        errorMessage:
            'Device ${device.deviceName} is ${device.connectionState.displayLabel}; '
            'safe settings sync requires a connected device.',
      );
      return false;
    }
    final sanitized = SafeLinkSettingsFilter.sanitize(rawSettings);
    final stripped = SafeLinkSettingsFilter.strippedKeys(rawSettings).length;
    final opId = ++_opId;
    try {
      await _gateway.syncSafeSettings(deviceId: deviceId, payload: sanitized);
      if (!mounted || opId != _opId) return true;
      state = state.copyWith(
        lastSyncedPayload: sanitized,
        strippedSecretCount: stripped,
        statusMessage: 'Synced $stripped safe setting(s) to ${device.deviceName}.',
        clearErrorMessage: true,
      );
      return true;
    } catch (error) {
      if (!mounted || opId != _opId) return true;
      state = state.copyWith(
        connectionState: LinkConnectionState.error,
        errorMessage: error.toString(),
      );
      return false;
    }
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

bool _mapEquals(Map<String, Object?>? a, Map<String, Object?>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null) return false;
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) return false;
  }
  return true;
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}