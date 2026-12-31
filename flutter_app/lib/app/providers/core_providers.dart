import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bridge/core_gateway.dart';

/// Overridden in bootstrap with the FRB-backed gateway, and in tests with a fake.
final coreGatewayProvider = Provider<CoreGateway>(
  (ref) => throw UnimplementedError('coreGatewayProvider must be overridden'),
);

final coreSnapshotProvider = StreamProvider<CoreSnapshot>((ref) async* {
  yield const CoreSnapshot.initial();
  yield* ref.watch(coreGatewayProvider).watch();
});
