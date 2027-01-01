import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/core/errors/app_failure.dart';
import 'package:vyn_flutter/core/platform/media_control_dispatcher.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/home/domain/entities/home_feed.dart';
import 'package:vyn_flutter/features/home/domain/repositories/home_repository.dart';
import 'package:vyn_flutter/features/home/presentation/controllers/home_controller.dart';

class _CapturedCommand {
  const _CapturedCommand(this.name, {this.origin, this.arg});

  final String name;
  final CommandOrigin? origin;
  final Object? arg;
}

class _Phase7Gateway implements CoreGateway {
  final StreamController<CoreDomainEvent> events =
      StreamController<CoreDomainEvent>.broadcast();
  final List<_CapturedCommand> commands = [];
  int _rev = 1;
  int _gen = 1;
  List<TrackEntity> _queue = const [];
  int _index = 0;
  PlaybackStatus _status = PlaybackStatus.idle;
  PlaybackRepeatMode _repeat = PlaybackRepeatMode.off;
  bool _shuffled = false;
  int _posMs = 0;
  String? rejectNextReason;

  void _emitState() {
    _rev++;
    final current = _queue.isNotEmpty ? _queue[_index] : null;
    events.add(
      PlaybackEvent(
        PlaybackEntity(
          revision: _rev,
          lifecycle: OwnerLifecycle.active,
          generation: _gen,
          trackEpoch: _gen,
          status: _status,
          currentIndex: current == null ? null : _index,
          currentTrack: current,
          variant: MediaVariant.music,
          positionMs: _posMs,
          durationMs: (current?.durationSeconds ?? 180) * 1000,
          observedMonotonicMs: 1000,
          rate: 1.0,
          volume: 1.0,
          repeat: _repeat,
          shuffled: _shuffled,
          abLoop: null,
          artworkRevision: _gen,
          artworkRef: null,
          uiAttached: true,
          lastError: null,
        ),
      ),
    );
    events.add(
      QueueEvent(
        QueueEntity(
          revision: _rev,
          currentIndex: current == null ? null : _index,
          repeat: _repeat,
          shuffled: _shuffled,
          items: [
            for (var i = 0; i < _queue.length; i++)
              QueueItemEntity(
                index: i,
                trackId: _queue[i].id,
                title: _queue[i].title,
                jamOccurrenceId: 'occ-$i-${_queue[i].id}',
              ),
          ],
        ),
      ),
    );
  }

  CommandAckEntity _ok() =>
      CommandAckEntity(status: CommandAckStatus.accepted, revision: _rev);

  CommandAckEntity? _maybeReject({int? expectedRevision}) {
    if (rejectNextReason != null) {
      final reason = rejectNextReason!;
      rejectNextReason = null;
      return CommandAckEntity(
        status: CommandAckStatus.rejected,
        revision: _rev,
        rejectReason: reason,
      );
    }
    if (expectedRevision != null && expectedRevision != _rev) {
      return CommandAckEntity(
        status: CommandAckStatus.rejected,
        revision: _rev,
        rejectReason: 'stale revision $expectedRevision != $_rev',
      );
    }
    return null;
  }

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
  Future<CommandAckEntity> restoreSession({int cmdId = 0}) async => _ok();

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
  }) async {
    commands.add(
      _CapturedCommand(
        'playTracks',
        origin: source,
        arg: (tracks, startIndex, expectedRevision),
      ),
    );
    final rejected = _maybeReject(expectedRevision: expectedRevision);
    if (rejected != null) return rejected;
    _queue = List<TrackEntity>.from(tracks);
    _index = startIndex;
    _status = PlaybackStatus.playing;
    _posMs = 0;
    _gen++;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> play({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    commands.add(_CapturedCommand('play', origin: source));
    _status = PlaybackStatus.playing;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> pause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    commands.add(_CapturedCommand('pause', origin: source));
    _status = PlaybackStatus.paused;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> togglePlayPause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    commands.add(_CapturedCommand('togglePlayPause', origin: source));
    _status = _status == PlaybackStatus.playing
        ? PlaybackStatus.paused
        : PlaybackStatus.playing;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> seek(
    int positionMs, {
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    commands.add(_CapturedCommand('seek', origin: source, arg: positionMs));
    _posMs = positionMs;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> nextTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    commands.add(_CapturedCommand('nextTrack', origin: source));
    if (_queue.isNotEmpty) {
      _index = (_index + 1) % _queue.length;
      _posMs = 0;
      _gen++;
      _emitState();
    }
    return _ok();
  }

  @override
  Future<CommandAckEntity> previousTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    commands.add(_CapturedCommand('previousTrack', origin: source));
    if (_queue.isNotEmpty) {
      _index = (_index - 1 + _queue.length) % _queue.length;
      _posMs = 0;
      _gen++;
      _emitState();
    }
    return _ok();
  }

  @override
  Future<CommandAckEntity> moveTrack({
    required int from,
    required int gap,
    int cmdId = 0,
    int? expectedRevision,
  }) async {
    commands.add(
      _CapturedCommand('moveTrack', arg: (from, gap, expectedRevision)),
    );
    final rejected = _maybeReject(expectedRevision: expectedRevision);
    if (rejected != null) return rejected;
    if (from >= 0 && from < _queue.length && gap >= 0 && gap <= _queue.length) {
      final item = _queue.removeAt(from);
      final target = gap > from ? gap - 1 : gap;
      _queue.insert(target.clamp(0, _queue.length), item);
      _emitState();
    }
    return _ok();
  }

  @override
  Future<CommandAckEntity> removeTrack({
    required int index,
    int cmdId = 0,
    int? expectedRevision,
  }) async {
    commands.add(_CapturedCommand('removeTrack', arg: (index, expectedRevision)));
    final rejected = _maybeReject(expectedRevision: expectedRevision);
    if (rejected != null) return rejected;
    if (index >= 0 && index < _queue.length) {
      _queue.removeAt(index);
      if (_queue.isEmpty) {
        _index = 0;
        _status = PlaybackStatus.idle;
      } else if (_index >= _queue.length) {
        _index = _queue.length - 1;
      }
      _emitState();
    }
    return _ok();
  }

  @override
  Future<CommandAckEntity> setRepeat(
    PlaybackRepeatMode mode, {
    int cmdId = 0,
  }) async {
    commands.add(_CapturedCommand('setRepeat', arg: mode));
    _repeat = mode;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> setMobileShuffle(
    MobileShuffleMode mode, {
    required int seed,
    int cmdId = 0,
  }) async {
    commands.add(_CapturedCommand('setMobileShuffle', arg: (mode, seed)));
    final rejected = _maybeReject();
    if (rejected != null) return rejected;
    _shuffled = mode != MobileShuffleMode.off;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> sendLifecycle(
    AppLifecycleSignal signal, {
    int cmdId = 0,
  }) async {
    commands.add(_CapturedCommand('lifecycle', arg: signal));
    return _ok();
  }

  @override
  Future<CommandAckEntity> saveSession({int cmdId = 0}) async => _ok();

  @override
  Future<int> observedPcmFrames() async => 0;

  @override
  Stream<CoreDomainEvent> watchEvents({int capacity = 64}) => events.stream;

  @override
  Stream<CoreSnapshot> watch() => const Stream<CoreSnapshot>.empty();

  @override
  Future<bool> shutdown() async => true;

  Future<void> close() => events.close();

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

class _ControllableHomeRepository implements HomeFeedRepository {
  Future<HomeFeedEntity> Function(String? chipId, bool forceRefresh)? handler;

  @override
  Future<HomeFeedEntity> fetchHome({
    String? moodChipId,
    bool forceRefresh = false,
  }) {
    return handler!(moodChipId, forceRefresh);
  }
}

void main() {
  group('HomeController Staleness Fencing, Coalescing, Offline & Error/Retry', () {
    test('discards superseded chip response and coalesces duplicate in-flight refresh',
        () async {
      final repo = _ControllableHomeRepository();
      final slowFocus = Completer<HomeFeedEntity>();
      final fastChill = Completer<HomeFeedEntity>();
      final refreshCompleter = Completer<HomeFeedEntity>();

      var calls = 0;
      var refreshCalls = 0;
      repo.handler = (chipId, forceRefresh) {
        if (forceRefresh) {
          refreshCalls++;
          return refreshCompleter.future;
        }
        calls++;
        if (calls == 1) {
          return Future.value(
            const HomeFeedEntity(
              chips: [
                HomeMoodChipEntity(id: 'focus', label: 'Focus'),
                HomeMoodChipEntity(id: 'chill', label: 'Chill'),
              ],
              shelves: [
                HomeShelfEntity(
                  id: 's',
                  title: 'Initial',
                  layout: HomeShelfLayout.verticalTrackList,
                  items: [
                    HomeTrackItemEntity(
                      track: TrackEntity(id: 't0', title: 'Initial Track'),
                      accentArgb: 0xFFFF3048,
                      moodIds: ['focus'],
                    ),
                  ],
                ),
              ],
            ),
          );
        }
        if (chipId == 'focus') return slowFocus.future;
        return fastChill.future;
      };

      final controller = HomeController(repo);
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.status, HomeLoadStatus.content);

      // Start slow 'focus', then immediately switch to 'chill'.
      final f1 = controller.toggleChip('focus');
      final f2 = controller.toggleChip('chill');

      fastChill.complete(
        const HomeFeedEntity(
          chips: [HomeMoodChipEntity(id: 'chill', label: 'Chill')],
          activeChipId: 'chill',
          shelves: [
            HomeShelfEntity(
              id: 's',
              title: 'Chill Shelf',
              layout: HomeShelfLayout.verticalTrackList,
              items: [
                HomeTrackItemEntity(
                  track: TrackEntity(id: 't2', title: 'Chill Track'),
                  accentArgb: 0xFF38BDF8,
                  moodIds: ['chill'],
                ),
              ],
            ),
          ],
        ),
      );
      await f2;
      expect(controller.state.selectedChipId, 'chill');
      expect(controller.state.feed.shelves.first.title, 'Chill Shelf');

      // Late 'focus' response resolves AFTER 'chill' -> must be ignored.
      slowFocus.complete(
        const HomeFeedEntity(
          chips: [HomeMoodChipEntity(id: 'focus', label: 'Focus')],
          activeChipId: 'focus',
          shelves: [
            HomeShelfEntity(
              id: 's',
              title: 'Stale Focus Shelf',
              layout: HomeShelfLayout.verticalTrackList,
              items: [],
            ),
          ],
        ),
      );
      await f1;
      expect(controller.state.selectedChipId, 'chill');
      expect(controller.state.feed.shelves.first.title, 'Chill Shelf');

      // Duplicate in-flight refresh coalesces into a single fetch.
      final r1 = controller.refresh();
      final r2 = controller.refresh();
      expect(refreshCalls, 1);
      refreshCompleter.complete(controller.state.feed);
      await Future.wait([r1, r2]);
    });

    testWidgets(
      'HomeScreen handles initial error -> retry -> post-cache chip error revert + inline banner -> empty -> clear filter',
      (tester) async {
        final gw = _Phase7Gateway();
        addTearDown(gw.close);

        final repo = _ControllableHomeRepository();
        var attempt = 0;
        repo.handler = (chipId, _) async {
          attempt++;
          if (attempt == 1) {
            throw const StorageFailure(
              recoverable: true,
              message: 'Local catalog unavailable',
            );
          }
          if (chipId == 'broken-mood') {
            throw const StorageFailure(
              recoverable: true,
              message: 'Mood shelf temporarily unavailable',
            );
          }
          if (chipId == 'empty-mood') {
            return const HomeFeedEntity(
              chips: [
                HomeMoodChipEntity(id: 'broken-mood', label: 'Broken'),
                HomeMoodChipEntity(id: 'empty-mood', label: 'Empty'),
              ],
              activeChipId: 'empty-mood',
              shelves: [],
              isOfflineCache: true,
            );
          }
          return const HomeFeedEntity(
            chips: [
              HomeMoodChipEntity(id: 'broken-mood', label: 'Broken'),
              HomeMoodChipEntity(id: 'empty-mood', label: 'Empty'),
            ],
            isOfflineCache: true,
            shelves: [
              HomeShelfEntity(
                id: 'quick',
                title: 'Quick picks',
                layout: HomeShelfLayout.verticalTrackList,
                items: [
                  HomeTrackItemEntity(
                    track: TrackEntity(
                      id: 'local_1',
                      title: 'Recovered Local Track',
                      artists: [ArtistLinkEntity(name: 'Vyn Studio')],
                      durationSeconds: 185,
                    ),
                    accentArgb: 0xFF34D399,
                    moodIds: ['focus'],
                  ),
                ],
              ),
            ],
          );
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreGatewayProvider.overrideWithValue(gw),
              homeFeedRepositoryProvider.overrideWithValue(repo),
            ],
            child: const VynApp(),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Initial load failed -> Error panel with Retry button.
        expect(find.byKey(const Key('home-error-panel')), findsOneWidget);
        await tester.tap(find.byKey(const Key('home-retry-button')));
        await tester.pumpAndSettle();

        // 2. Retry succeeded with offline cache banner + track row.
        expect(find.byKey(const Key('home-offline-banner')), findsOneWidget);
        expect(find.text('Recovered Local Track'), findsOneWidget);

        // 3. Post-cache chip failure reverts chip highlight and shows inline error banner.
        await tester.tap(find.byKey(const Key('home-chip-broken-mood')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('home-inline-error-banner')), findsOneWidget);
        expect(
          find.text('Mood shelf temporarily unavailable'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Semantics>(
                find
                    .descendant(
                      of: find.byKey(const Key('home-chip-broken-mood')),
                      matching: find.byType(Semantics),
                    )
                    .first,
              )
              .properties
              .selected,
          isFalse,
        );

        // 4. Tapping track starts playback through single owner.
        await tester.tap(find.byKey(const Key('home-track-local_1')));
        await tester.pumpAndSettle();
        expect(gw.commands.any((c) => c.name == 'playTracks'), isTrue);
        expect(
          find.textContaining('Recovered Local Track'),
          findsAtLeastNWidgets(1),
        );

        // 5. Filter to empty mood -> honest empty state + Show all tracks recovery.
        await tester.tap(find.byKey(const Key('home-chip-empty-mood')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('home-empty-state')), findsOneWidget);
        await tester.tap(find.byKey(const Key('home-clear-filter-button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('home-track-local_1')), findsOneWidget);
      },
    );
  });

  group('Single-Owner Background Media Controls, Revision-Fenced Undo & Accent Sync', () {
    test('routes lock-screen/MediaSession/ControlCenter/headset commands to single owner and validates seek arg',
        () async {
      final gw = _Phase7Gateway();
      final container = ProviderContainer(
        overrides: [coreGatewayProvider.overrideWithValue(gw)],
      );
      addTearDown(() async {
        container.dispose();
        await gw.close();
      });
      container.read(coreEventStreamBindingProvider);

      // Start a 3-track queue.
      final actions = container.read(playbackActionsProvider.notifier);
      await actions.playTrackList(
        const [
          TrackEntity(id: 'vyn_local_01', title: 'Track 1', durationSeconds: 120),
          TrackEntity(id: 'vyn_local_02', title: 'Track 2', durationSeconds: 140),
          TrackEntity(id: 'vyn_local_03', title: 'Track 3', durationSeconds: 160),
        ],
        startIndex: 0,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(playbackProvider).currentTrack?.id, 'vyn_local_01');
      // Accent derived from confirmed Rust snapshot matches vyn_local_01.
      expect(
        container.read(themePreferencesProvider).artworkAccent,
        const Color(0xFFFF3048),
      );

      // Missing seekPositionMs must throw InvalidInputFailure rather than jump to 0.
      final media = container.read(mediaControlDispatcherProvider);
      await expectLater(
        media.dispatch(
          BackgroundMediaAction.seek,
          origin: CommandOrigin.notification,
        ),
        throwsA(isA<InvalidInputFailure>()),
      );

      // Simulate UI detached / backgrounded, then dispatch OS media controls.
      await container.read(forwardAppLifecycleUseCaseProvider)(
        AppLifecycleSignal.uiDetached,
      );
      await media.dispatch(
        BackgroundMediaAction.next,
        origin: CommandOrigin.mediaSession,
      );
      await media.dispatch(
        BackgroundMediaAction.pause,
        origin: CommandOrigin.controlCenter,
      );
      await media.dispatch(
        BackgroundMediaAction.play,
        origin: CommandOrigin.headset,
      );
      await media.dispatch(
        BackgroundMediaAction.seek,
        origin: CommandOrigin.notification,
        seekPositionMs: 45000,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(container.read(playbackProvider).currentTrack?.id, 'vyn_local_02');
      expect(
        container.read(themePreferencesProvider).artworkAccent,
        const Color(0xFF38BDF8),
      );
      expect(container.read(playbackProvider).status, PlaybackStatus.playing);
      expect(container.read(playbackPositionProvider).positionMs, 45000);

      expect(
        gw.commands.where((c) => c.origin == CommandOrigin.mediaSession),
        isNotEmpty,
      );
      expect(
        gw.commands.where((c) => c.origin == CommandOrigin.controlCenter),
        isNotEmpty,
      );
      expect(
        gw.commands.where((c) => c.origin == CommandOrigin.headset),
        isNotEmpty,
      );
      expect(
        gw.commands.where((c) => c.origin == CommandOrigin.notification),
        isNotEmpty,
      );
    });

    test('preserves metadata & expectedRevision on Undo, exposes rejection reason, and resets accent when queue empties',
        () async {
      final gw = _Phase7Gateway();
      final container = ProviderContainer(
        overrides: [coreGatewayProvider.overrideWithValue(gw)],
      );
      addTearDown(() async {
        container.dispose();
        await gw.close();
      });
      container.read(coreEventStreamBindingProvider);

      final actions = container.read(playbackActionsProvider.notifier);

      // Rejected playTracks exposes real reason in failure.message & does NOT prematurely recolor theme.
      gw.rejectNextReason = 'owner queue busy';
      await actions.playTrackList(
        const [
          TrackEntity(id: 'vyn_local_01', title: 'Midnight Vinyl Study'),
        ],
      );
      expect(
        container.read(playbackActionsProvider).lastFailure?.message,
        'owner queue busy',
      );
      expect(container.read(themePreferencesProvider).artworkAccent, isNull);

      await actions.playTrackList(
        const [
          TrackEntity(
            id: 'vyn_local_01',
            title: 'Midnight Vinyl Study',
            artists: [ArtistLinkEntity(name: 'Vyn Studio Ensemble')],
            albumName: 'Obsidian Sessions',
            durationSeconds: 214,
          ),
          TrackEntity(
            id: 'vyn_local_02',
            title: 'Mưa Đêm Phố Cổ Hà Nội',
            artists: [ArtistLinkEntity(name: 'Lan Anh Acoustic')],
            albumName: 'Phố Nhỏ Sau Cơn Mưa',
            durationSeconds: 248,
          ),
        ],
        startIndex: 0,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Repeat cycle: off -> all -> one -> off
      await actions.cycleRepeatMode();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(playbackProvider).repeat, PlaybackRepeatMode.all);

      await actions.cycleRepeatMode();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(playbackProvider).repeat, PlaybackRepeatMode.one);

      await actions.cycleRepeatMode();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(playbackProvider).repeat, PlaybackRepeatMode.off);

      // Shuffle seed only increments when enabling shuffle succeeds.
      expect(container.read(playbackActionsProvider).shuffleSeed, 1);
      await actions.toggleShuffle();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(playbackProvider).shuffled, isTrue);
      expect(container.read(playbackActionsProvider).shuffleSeed, 2);

      // Disabling shuffle does NOT increment seed.
      await actions.toggleShuffle();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(playbackProvider).shuffled, isFalse);
      expect(container.read(playbackActionsProvider).shuffleSeed, 2);

      // Remove index 1 -> Undo preserves full metadata & passes expectedRevision.
      await actions.removeQueueItem(1);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(queueProvider).items.length, 1);
      final undoRecord = container.read(playbackActionsProvider).pendingUndo!;
      expect(undoRecord.previousQueue[1].artists.first.name, 'Lan Anh Acoustic');
      expect(undoRecord.expectedRevision, isNotNull);

      // If another queue mutation bumps revision (e.g. background media command),
      // stale Undo is rejected by expectedRevision rather than silently overwriting!
      gw.rejectNextReason = 'stale revision';
      await actions.undoLastQueueRemoval();
      expect(container.read(playbackActionsProvider).pendingUndo, isNotNull);

      // Clean Undo succeeds and restores full metadata.
      await actions.undoLastQueueRemoval();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(queueProvider).items.length, 2);
      expect(container.read(playbackActionsProvider).pendingUndo, isNull);

      // Emptying queue resets artworkAccent back to null.
      await actions.removeQueueItem(1);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await actions.removeQueueItem(0);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(playbackProvider).currentTrack, isNull);
      expect(container.read(themePreferencesProvider).artworkAccent, isNull);
    });
  });

}
