import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/entities/link_entities.dart';
import '../../domain/repositories/link_gateway.dart';

/// Live LAN HTTP Aeri Link gateway pairing with Aeri Desktop over local Wi-Fi,
/// strictly filtering every synced settings payload through [SafeLinkSettingsFilter].
class LiveLinkGateway implements LinkGateway {
  LiveLinkGateway({
    Uri? desktopPeerUri,
    HttpClient Function()? httpClientFactory,
    Duration timeout = const Duration(seconds: 6),
  }) : _peerUri = desktopPeerUri,
       _httpClientFactory = httpClientFactory ?? HttpClient.new,
       _timeout = timeout;

  final Uri? _peerUri;
  final HttpClient Function() _httpClientFactory;
  final Duration _timeout;

  @override
  Future<bool> isServiceConfigured() async => _peerUri != null;

  @override
  Future<String> generatePairingCode() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final code = (now % 900000 + 100000).toString();
    return '${code.substring(0, 3)}-${code.substring(3)}';
  }

  @override
  Future<PairedLinkDeviceEntity> pairWithCode(String code) async {
    final peer = _peerUri;
    if (peer == null) {
      throw StateError(
        'Enter your Aeri Desktop LAN address in Link settings to pair.',
      );
    }
    final client = _httpClientFactory()..connectionTimeout = _timeout;
    try {
      final uri = peer.resolve('/link/pair');
      final req = await client.postUrl(uri).timeout(_timeout);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.add(utf8.encode(jsonEncode(<String, Object>{'code': code.trim()})));
      final res = await req.close().timeout(_timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException(
          'Desktop peer refused pairing (HTTP ${res.statusCode})',
        );
      }
      final body = await res.transform(utf8.decoder).join().timeout(_timeout);
      final json = jsonDecode(body) as Map<String, dynamic>;
      final now = DateTime.now().millisecondsSinceEpoch;
      return PairedLinkDeviceEntity(
        deviceId: '${json['deviceId'] ?? 'aeri_desktop_lan'}',
        deviceName: '${json['deviceName'] ?? 'Aeri Desktop (LAN)'}',
        platformLabel: '${json['platform'] ?? 'Desktop'}',
        connectionState: LinkConnectionState.connected,
        pairedAtEpochMs: now,
        lastSeenEpochMs: now,
      );
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> cancelPairing() async {}

  @override
  Future<void> forgetDevice(String deviceId) async {}

  @override
  Future<PairedLinkDeviceEntity> refreshDeviceStatus(String deviceId) async {
    final peer = _peerUri;
    if (peer == null) {
      return PairedLinkDeviceEntity(
        deviceId: deviceId,
        deviceName: 'Aeri Desktop',
        platformLabel: 'Desktop',
        connectionState: LinkConnectionState.disconnected,
      );
    }
    final client = _httpClientFactory()..connectionTimeout = _timeout;
    try {
      final req = await client
          .getUrl(peer.resolve('/link/health'))
          .timeout(_timeout);
      final res = await req.close().timeout(_timeout);
      await res.drain<void>();
      final ok = res.statusCode >= 200 && res.statusCode < 300;
      return PairedLinkDeviceEntity(
        deviceId: deviceId,
        deviceName: 'Aeri Desktop (LAN)',
        platformLabel: 'Desktop',
        connectionState: ok
            ? LinkConnectionState.connected
            : LinkConnectionState.stale,
        lastSeenEpochMs: DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {
      return PairedLinkDeviceEntity(
        deviceId: deviceId,
        deviceName: 'Aeri Desktop (LAN)',
        platformLabel: 'Desktop',
        connectionState: LinkConnectionState.disconnected,
      );
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> syncSafeSettings({
    required String deviceId,
    required Map<String, Object?> payload,
  }) async {
    final peer = _peerUri;
    if (peer == null) return;
    final sanitized = SafeLinkSettingsFilter.sanitize(payload);
    final client = _httpClientFactory()..connectionTimeout = _timeout;
    try {
      final req = await client
          .postUrl(peer.resolve('/link/sync'))
          .timeout(_timeout);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.add(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'deviceId': deviceId,
            'settings': sanitized,
          }),
        ),
      );
      final res = await req.close().timeout(_timeout);
      await res.drain<void>();
    } finally {
      client.close(force: true);
    }
  }
}
