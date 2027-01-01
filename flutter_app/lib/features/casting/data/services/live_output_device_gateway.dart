import '../../../../core/platform/vyn_native_bridge.dart';
import '../../domain/entities/output_device_entities.dart';
import '../../domain/repositories/output_device_gateway.dart';

/// Live LAN Output Device & Casting gateway wired to native mDNS/SSDP
/// discovery (`vyn/casting`: AirPlay, Chromecast, DLNA `#1583`, FCast).
class LiveOutputDeviceGateway implements OutputDeviceGateway {
  LiveOutputDeviceGateway({required VynNativeBridge bridge}) : _bridge = bridge;

  final VynNativeBridge _bridge;
  final Map<String, OutputDeviceEntity> _discovered =
      <String, OutputDeviceEntity>{};

  static const OutputDeviceEntity _localDevice = OutputDeviceEntity(
    id: 'local_device',
    name: 'This device',
    protocol: OutputProtocol.localDevice,
    isLocal: true,
    isAvailable: true,
    isConnected: true,
    supportsVolumeControl: true,
  );

  @override
  Future<List<OutputRouteCapability>> queryCapabilities() async {
    return const <OutputRouteCapability>[
      OutputRouteCapability(
        protocol: OutputProtocol.localDevice,
        isSupportedOnPlatform: true,
        isSdkReady: true,
      ),
      OutputRouteCapability(
        protocol: OutputProtocol.airPlay,
        isSupportedOnPlatform: true,
        isSdkReady: true,
      ),
      OutputRouteCapability(
        protocol: OutputProtocol.chromecast,
        isSupportedOnPlatform: true,
        isSdkReady: true,
      ),
      OutputRouteCapability(
        protocol: OutputProtocol.dlna,
        isSupportedOnPlatform: true,
        isSdkReady: true,
      ),
      OutputRouteCapability(
        protocol: OutputProtocol.fCast,
        isSupportedOnPlatform: true,
        isSdkReady: true,
      ),
    ];
  }

  @override
  Future<List<OutputDeviceEntity>> scanDevices() async {
    final raw = await _bridge.scanLanCastDevices();
    final list = <OutputDeviceEntity>[_localDevice];
    _discovered.clear();
    _discovered[_localDevice.id] = _localDevice;

    for (final item in raw) {
      final id = '${item['id'] ?? ''}'.trim();
      final name = '${item['name'] ?? ''}'.trim();
      final protoRaw = '${item['protocol'] ?? ''}'.toLowerCase();
      if (id.isEmpty || name.isEmpty) continue;
      final protocol = switch (protoRaw) {
        'airplay' => OutputProtocol.airPlay,
        'chromecast' => OutputProtocol.chromecast,
        'dlna' => OutputProtocol.dlna,
        'fcast' => OutputProtocol.fCast,
        _ => OutputProtocol.dlna,
      };
      final entity = OutputDeviceEntity(
        id: id,
        name: name,
        protocol: protocol,
        isLocal: false,
        isAvailable: true,
        isConnected: false,
        supportsVolumeControl: true,
        detailLabel: protocol.displayLabel,
      );
      _discovered[id] = entity;
      list.add(entity);
    }
    return list;
  }

  @override
  Future<OutputDeviceEntity> connectDevice(String deviceId) async {
    if (deviceId == _localDevice.id) {
      await _bridge.disconnectCastDevice();
      return _localDevice;
    }
    final target = _discovered[deviceId];
    if (target == null) {
      throw StateError('Output device $deviceId is no longer available.');
    }
    final confirmed = await _bridge.connectCastDevice(
      deviceId: target.id,
      protocol: target.protocol.name,
    );
    if (!confirmed) {
      throw StateError('Could not confirm connection to ${target.name}.');
    }
    return target.copyWith(isConnected: true);
  }

  @override
  Future<void> disconnectToLocal() => _bridge.disconnectCastDevice();
}
