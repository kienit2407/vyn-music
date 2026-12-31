import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';

class _FakeGateway implements CoreGateway {
  @override
  Future<void> initialize({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  }) async {}

  @override
  Future<void> playTracks(
    List<CoreTrack> tracks, {
    int startIndex = 0,
    int cmdId = 0,
  }) async {}

  @override
  Future<void> pause({int cmdId = 0}) async {}

  @override
  Future<int> observedPcmFrames() async => 0;

  @override
  Stream<CoreSnapshot> watch() => Stream.value(
        const CoreSnapshot(
          status: PlaybackStatus.playing,
          positionMs: 1000,
          durationMs: 5000,
          queueLength: 3,
        ),
      );

  @override
  Future<void> shutdown() async {}
}

void main() {
  testWidgets('shows state coming from the core gateway', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [coreGatewayProvider.overrideWithValue(_FakeGateway())],
        child: const VynApp(),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('core-state')), findsOneWidget);
    expect(find.textContaining('playing'), findsOneWidget);
    expect(find.textContaining('queue: 3'), findsOneWidget);
  });
}
