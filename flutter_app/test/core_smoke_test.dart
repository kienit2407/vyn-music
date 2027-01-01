import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';

class _FakeGateway implements CoreGateway {
  @override
  Future<SessionBootstrapEntity> initializeSession({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  }) async =>
      const SessionBootstrapEntity(
        apiVersion: 1,
        sessionGeneration: 1,
        alreadyInitialized: false,
        playback: PlaybackEntity.initial(),
        queue: QueueEntity.empty(),
      );

  @override
  Future<void> initialize({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  }) async {}

  @override
  Future<CommandAckEntity> restoreSession({int cmdId = 0}) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<PlaybackEntity> getPlaybackSnapshot() async =>
      const PlaybackEntity.initial();

  @override
  Future<QueueEntity> getQueueSnapshot() async => const QueueEntity.empty();

  @override
  Future<CommandAckEntity> playTracks(
    List<TrackEntity> tracks, {
    int startIndex = 0,
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
    int? expectedRevision,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> play({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> pause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> togglePlayPause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> seek(
    int positionMs, {
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> nextTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> previousTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> moveTrack({
    required int from,
    required int gap,
    int cmdId = 0,
    int? expectedRevision,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> removeTrack({
    required int index,
    int cmdId = 0,
    int? expectedRevision,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> setRepeat(PlaybackRepeatMode mode, {int cmdId = 0}) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> setMobileShuffle(
    MobileShuffleMode mode, {
    required int seed,
    int cmdId = 0,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> sendLifecycle(
    AppLifecycleSignal signal, {
    int cmdId = 0,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> saveSession({int cmdId = 0}) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<int> observedPcmFrames() async => 0;

  @override
  Stream<CoreDomainEvent> watchEvents({int capacity = 64}) =>
      Stream<CoreDomainEvent>.fromIterable(
        const [
          PlaybackEvent(
            PlaybackEntity(
              revision: 2,
              lifecycle: OwnerLifecycle.active,
              generation: 1,
              trackEpoch: 1,
              status: PlaybackStatus.playing,
              currentIndex: 0,
              currentTrack: TrackEntity(id: 'aaa12345678', title: 'Smoke Song'),
              variant: MediaVariant.music,
              positionMs: 1000,
              durationMs: 5000,
              observedMonotonicMs: 100,
              rate: 1.0,
              volume: 1.0,
              repeat: PlaybackRepeatMode.off,
              shuffled: false,
              abLoop: null,
              artworkRevision: 0,
              artworkRef: null,
              uiAttached: true,
              lastError: null,
            ),
          ),
          QueueEvent(
            QueueEntity(
              revision: 2,
              currentIndex: 0,
              repeat: PlaybackRepeatMode.off,
              shuffled: false,
              items: [
                QueueItemEntity(index: 0, trackId: 'a', title: 'A'),
                QueueItemEntity(index: 1, trackId: 'b', title: 'B'),
                QueueItemEntity(index: 2, trackId: 'c', title: 'C'),
              ],
            ),
          ),
        ],
      );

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
  Future<bool> shutdown() async => true;

  @override
  Future<AccountStatusEntity> signInWithCookie(String cookie) async =>
      const AccountStatusEntity.signedOut();

  @override
  Future<AccountStatusEntity> signOutAccount() async =>
      const AccountStatusEntity.signedOut();

  @override
  Future<AccountStatusEntity> accountStatus() async =>
      const AccountStatusEntity.signedOut();

  @override
  Future<SpotifyAccountEntity> spotifyAccount() async =>
      const SpotifyAccountEntity.signedOut();

  @override
  Future<SpotifyAccountEntity> spotifySetCookie(String? cookie) async =>
      const SpotifyAccountEntity.signedOut();

  @override
  Future<TransferLookupEntity?> spotifyLookup(String link) async => null;

  @override
  Future<void> transferStart({
    required String sourceKind,
    required String sourceId,
    required String destKind,
    String? destName,
    bool resume = false,
  }) async {}

  @override
  Future<TransferJobEntity?> transferJob() async => null;

  @override
  Future<TransferResumableEntity?> transferResumable() async => null;

  @override
  Future<void> transferDecide({
    required int index,
    required String decision,
    int? pick,
  }) async {}

  @override
  Future<void> transferCancel() async {}

  @override
  Future<void> transferSetPaused(bool paused) async {}

  @override
  Future<void> transferFinishReview() async {}

  @override
  Future<void> transferDismiss() async {}

  @override
  Future<void> transferDiscard({
    required String sourceKind,
    required String sourceId,
  }) async {}
}

void main() {
  testWidgets('renders state streamed through repository and Riverpod slices',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [coreGatewayProvider.overrideWithValue(_FakeGateway())],
        child: const VynApp(),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('core-state')), findsOneWidget);
    expect(find.text('Smoke Song'), findsOneWidget);
    expect(find.text('0:01 / 0:05'), findsOneWidget);
    expect(
      tester
          .widget<Semantics>(
            find
                .descendant(
                  of: find.byKey(const Key('mini-player-toggle')),
                  matching: find.byType(Semantics),
                )
                .first,
          )
          .properties
          .label,
      'Pause',
    );
  });

}
