import 'dart:io';

import '../../core/bridge/core_gateway.dart';
import '../../core/bridge/frb_core_gateway.dart';

/// Loads the native library, starts the single Rust owner in an app-private dir.
Future<CoreGateway> bootstrapCore() async {
  final gateway = FrbCoreGateway();
  final dir = Directory('${Directory.systemTemp.path}/vyn_core_data');
  await dir.create(recursive: true);
  await gateway.initialize(dataDir: dir.path);
  return gateway;
}
