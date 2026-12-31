// Pure-Dart Aeri Link gateway interface (zero Flutter, Riverpod, or FRB imports).

import '../entities/link_entities.dart';

abstract interface class LinkGateway {
  Future<bool> isServiceConfigured();

  Future<String> generatePairingCode();

  Future<PairedLinkDeviceEntity> pairWithCode(String code);

  Future<void> cancelPairing();

  Future<void> forgetDevice(String deviceId);

  Future<PairedLinkDeviceEntity> refreshDeviceStatus(String deviceId);

  Future<void> syncSafeSettings({
    required String deviceId,
    required Map<String, Object?> payload,
  });
}