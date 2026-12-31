// Pure-Dart default Aeri Link gateway: honest unconfigured behavior (zero
// Flutter, Riverpod, or FRB imports). No hardcoded servers, tokens, or keys.

import '../../domain/entities/link_entities.dart';
import '../../domain/repositories/link_gateway.dart';

class DefaultLinkGateway implements LinkGateway {
  const DefaultLinkGateway();

  @override
  Future<bool> isServiceConfigured() async => false;

  @override
  Future<String> generatePairingCode() =>
      throw StateError('Aeri Link relay is not configured with an authorized endpoint.');

  @override
  Future<PairedLinkDeviceEntity> pairWithCode(String code) =>
      throw StateError('Aeri Link relay is not configured with an authorized endpoint.');

  @override
  Future<void> cancelPairing() async {}

  @override
  Future<void> forgetDevice(String deviceId) async {}

  @override
  Future<PairedLinkDeviceEntity> refreshDeviceStatus(String deviceId) =>
      throw StateError('Aeri Link relay is not configured with an authorized endpoint.');

  @override
  Future<void> syncSafeSettings({
    required String deviceId,
    required Map<String, Object?> payload,
  }) =>
      throw StateError('Aeri Link relay is not configured with an authorized endpoint.');
}