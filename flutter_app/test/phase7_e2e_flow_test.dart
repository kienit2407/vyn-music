import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/core/platform/media_control_dispatcher.dart';
import 'package:vyn_flutter/features/home/data/repositories/authorized_local_home_repository.dart';
import 'package:vyn_flutter/features/lyrics/domain/entities/lyrics_document.dart';
import 'package:vyn_flutter/features/lyrics/presentation/controllers/lyrics_controller.dart';
import 'package:vyn_flutter/features/queue/presentation/widgets/vyn_queue_pane.dart';

class _Phase7E2eGateway implements CoreGateway {
  final StreamController<CoreDomainEvent> _controller =
      StreamController<CoreDomainEvent>.broadcast();

  List<TrackEntity> _queue = const [];
  List<String?> _occurrenceIds = const [];
  int? _currentIndex;
  PlaybackStatus _status = PlaybackStatus.idle;
  PlaybackRepeatMode _repeat = PlaybackRepeatMode.off;
  bool _shuffled = false;
  int _positionMs = 0;
  int _revision = 1;
  int _generation = 1;

  final List<({String op, CommandOrigin origin, Object? arg})> commands = [];
  final List<AppLifecycleSignal> lifecycleEvents = [];

  int get revision => _revision;

  PlaybackEntity _currentPlayback() {
    final currentTrack =
        (_currentIndex != null &&
            _currentIndex! >= 0 &&
            _currentIndex! < _queue.length)
        ? _queue[_currentIndex!]
        : null;
    final durationMs = (currentTrack?.durationSeconds ?? 214) * 1000;
    return PlaybackEntity(
      revision: _revision,
      lifecycle: OwnerLifecycle.active,
      generation: _generation,
      trackEpoch: _generation,
      status: _status,
      currentIndex: _currentIndex,
      currentTrack: currentTrack,
      variant: MediaVariant.music,
      positionMs: _positionMs,
      durationMs: currentTrack == null ? 0 : durationMs,
      observedMonotonicMs: 1000 + _positionMs,
      rate: 1.0,
      volume: 1.0,
      repeat: _repeat,
      shuffled: _shuffled,
      abLoop: null,
      artworkRevision: _generation,
      artworkRef: null,
      uiAttached: true,
      lastError: null,
    );
  }

  QueueEntity _currentQueue() {
    return QueueEntity(
      revision: _revision,
      currentIndex: _currentIndex,
      repeat: _repeat,
      shuffled: _shuffled,
      items: [
        for (var i = 0; i < _queue.length; i++)
          QueueItemEntity(
            index: i,
            trackId: _queue[i].id,
            title: _queue[i].title,
            jamOccurrenceId: i < _occurrenceIds.length
                ? _occurrenceIds[i]
                : null,
          ),
      ],
    );
  }

  void _emitState() {
    _controller.add(PlaybackEvent(_currentPlayback()));
    _controller.add(QueueEvent(_currentQueue()));
  }

  void seedDuplicateOccurrences(
    List<TrackEntity> tracks,
    List<String> occurrenceIds, {
    int currentIndex = 0,
  }) {
    _queue = List<TrackEntity>.from(tracks);
    _occurrenceIds = List<String?>.from(occurrenceIds);
    _currentIndex = currentIndex;
    _status = PlaybackStatus.playing;
    _revision++;
    _generation++;
    _emitState();
  }

  void emitProgress(int positionMs) {
    _positionMs = positionMs;
    final currentTrack =
        (_currentIndex != null &&
            _currentIndex! >= 0 &&
            _currentIndex! < _queue.length)
        ? _queue[_currentIndex!]
        : null;
    final durationMs = (currentTrack?.durationSeconds ?? 214) * 1000;
    _controller.add(
      ProgressEvent(
        revision: _revision,
        generation: _generation,
        positionMs: _positionMs,
        durationMs: durationMs,
        observedMonotonicMs: 1000 + _positionMs,
      ),
    );
  }

  CommandAckEntity _ok() =>
      CommandAckEntity(status: CommandAckStatus.accepted, revision: _revision);

  CommandAckEntity _rejected(String reason) => CommandAckEntity(
    status: CommandAckStatus.rejected,
    revision: _revision,
    rejectReason: reason,
  );

  @override
  Future<SessionBootstrapEntity> initializeSession({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  }) async => SessionBootstrapEntity(
    apiVersion: 1,
    sessionGeneration: 1,
    alreadyInitialized: false,
    playback: _currentPlayback(),
    queue: _currentQueue(),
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
  Future<PlaybackEntity> getPlaybackSnapshot() async => _currentPlayback();

  @override
  Future<QueueEntity> getQueueSnapshot() async => _currentQueue();

  @override
  Stream<CoreDomainEvent> watchEvents({int capacity = 64}) =>
      _controller.stream;

  @override
  Stream<CoreSnapshot> watch() => const Stream<CoreSnapshot>.empty();

  @override
  Future<CommandAckEntity> playTracks(
    List<TrackEntity> tracks, {
    int startIndex = 0,
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
    int? expectedRevision,
  }) async {
    commands.add((
      op: 'playTracks',
      origin: source,
      arg: (tracks.map((t) => t.id).toList(), startIndex, expectedRevision),
    ));
    if (expectedRevision != null && expectedRevision != _revision) {
      return _rejected('Stale queue revision');
    }
    _queue = List<TrackEntity>.from(tracks);
    _occurrenceIds = List<String?>.filled(tracks.length, null, growable: true);
    _currentIndex = startIndex;
    _status = PlaybackStatus.playing;
    _positionMs = 0;
    _revision++;
    _generation++;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> play({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    commands.add((op: 'play', origin: source, arg: null));
    _status = PlaybackStatus.playing;
    _revision++;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> pause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    commands.add((op: 'pause', origin: source, arg: null));
    _status = PlaybackStatus.paused;
    _revision++;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> togglePlayPause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    commands.add((op: 'togglePlayPause', origin: source, arg: null));
    _status = _status == PlaybackStatus.playing
        ? PlaybackStatus.paused
        : PlaybackStatus.playing;
    _revision++;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> seek(
    int positionMs, {
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    commands.add((op: 'seek', origin: source, arg: positionMs));
    _positionMs = positionMs;
    _revision++;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> nextTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    commands.add((op: 'nextTrack', origin: source, arg: null));
    if (_queue.isNotEmpty) {
      _currentIndex = ((_currentIndex ?? -1) + 1) % _queue.length;
      _positionMs = 0;
      _revision++;
      _generation++;
      _emitState();
    }
    return _ok();
  }

  @override
  Future<CommandAckEntity> previousTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    commands.add((op: 'previousTrack', origin: source, arg: null));
    if (_queue.isNotEmpty) {
      _currentIndex =
          ((_currentIndex ?? 0) - 1 + _queue.length) % _queue.length;
      _positionMs = 0;
      _revision++;
      _generation++;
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
    commands.add((
      op: 'moveTrack',
      origin: CommandOrigin.ui,
      arg: (from, gap, expectedRevision),
    ));
    if (expectedRevision != null && expectedRevision != _revision) {
      return _rejected('Stale queue revision');
    }
    // Exact Rust `vyn_core::queue::move_track(from, gap)` semantics.
    if (from < 0 ||
        from >= _queue.length ||
        gap < 0 ||
        gap > _queue.length ||
        gap == from ||
        gap == from + 1) {
      return _rejected('No-op move');
    }
    final moved = _queue.removeAt(from);
    final movedOcc = from < _occurrenceIds.length
        ? _occurrenceIds.removeAt(from)
        : null;
    final to = gap > from ? gap - 1 : gap;
    _queue.insert(to, moved);
    _occurrenceIds.insert(to, movedOcc);
    final cur = _currentIndex;
    if (cur != null) {
      if (cur == from) {
        _currentIndex = to;
      } else if (from < cur && to >= cur) {
        _currentIndex = cur - 1;
      } else if (from > cur && to <= cur) {
        _currentIndex = cur + 1;
      }
    }
    _revision++;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> removeTrack({
    required int index,
    int cmdId = 0,
    int? expectedRevision,
  }) async {
    commands.add((
      op: 'removeTrack',
      origin: CommandOrigin.ui,
      arg: (index, expectedRevision),
    ));
    if (expectedRevision != null && expectedRevision != _revision) {
      return _rejected('Stale queue revision');
    }
    if (index < 0 || index >= _queue.length) {
      return _rejected('Out of range');
    }
    _queue.removeAt(index);
    if (index < _occurrenceIds.length) {
      _occurrenceIds.removeAt(index);
    }
    if (_queue.isEmpty) {
      _currentIndex = null;
      _status = PlaybackStatus.idle;
    } else if (_currentIndex != null) {
      if (index < _currentIndex!) {
        _currentIndex = _currentIndex! - 1;
      } else if (_currentIndex! >= _queue.length) {
        _currentIndex = _queue.length - 1;
      }
    }
    _revision++;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> setRepeat(
    PlaybackRepeatMode mode, {
    int cmdId = 0,
  }) async {
    commands.add((op: 'setRepeat', origin: CommandOrigin.ui, arg: mode));
    _repeat = mode;
    _revision++;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> setMobileShuffle(
    MobileShuffleMode mode, {
    required int seed,
    int cmdId = 0,
  }) async {
    commands.add((
      op: 'setMobileShuffle',
      origin: CommandOrigin.ui,
      arg: (mode, seed),
    ));
    _shuffled = mode != MobileShuffleMode.off;
    _revision++;
    _emitState();
    return _ok();
  }

  @override
  Future<CommandAckEntity> sendLifecycle(
    AppLifecycleSignal signal, {
    int cmdId = 0,
  }) async {
    lifecycleEvents.add(signal);
    return _ok();
  }

  @override
  Future<CommandAckEntity> saveSession({int cmdId = 0}) async => _ok();

  @override
  Future<int> observedPcmFrames() async => 0;

  @override
  Future<bool> shutdown() async => true;

  Future<void> dispose() => _controller.close();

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
  group('LrcParser & single-clock cursor parity with vyn_core::lyrics', () {
    test('parses Enhanced-LRC word timing, multi-tags, decimals & offsets', () {
      const sample = '''
[ti:Test Song]
[ar:Vyn Studio]
[00:00.00]<00:00.00>Soft <00:00.80>needle <00:01.60>drops
[00:05.50][00:15.50]Chorus line with comma
[00:10,250]Millisecond precision
''';
      final doc = LrcParser.parse(sample, trackId: 't1');
      expect(doc.syncKind, LyricsSyncKind.word);
      expect(doc.isUsable, isTrue);
      expect(doc.lines.length, 4);
      expect(doc.lines[0].text, 'Soft needle drops');
      expect(doc.lines[0].words.length, 3);
      expect(doc.lines[1].startMs, 5500);
      expect(doc.lines[2].startMs, 10250);
      expect(doc.lines[3].startMs, 15500);

      // Cursor at 1200ms -> line 0, word 1 ("needle", 800..1600 -> progress 0.5).
      final c1 = doc.cursorAt(1200);
      expect(c1, isNotNull);
      expect(c1!.lineIndex, 0);
      expect(c1.wordIndex, 1);
      expect(c1.progress, closeTo(0.5, 0.01));

      // Positive offset (+500ms) delays lyrics (effective = 1200 - 500 = 700ms -> word 0).
      final delayed = doc.cursorAt(1200, offsetMs: 500);
      expect(delayed!.lineIndex, 0);
      expect(delayed.wordIndex, 0);

      // Before first line after large positive offset returns null.
      expect(doc.cursorAt(200, offsetMs: 500), isNull);
    });

    test('handles unsynced plain lyrics & empty input honestly', () {
      final plain = LrcParser.parse('Line one\nLine two', trackId: 'p1');
      expect(plain.syncKind, LyricsSyncKind.unsynced);
      expect(plain.isUsable, isTrue);
      expect(plain.cursorAt(5000), isNull);

      final empty = LrcParser.parse('[ti:Only Metadata]\n   ', trackId: 'e1');
      expect(empty.isUsable, isFalse);
      expect(empty.lines, isEmpty);
    });

    test(
      'matches vyn_core::lyrics on leading untimed text, trailing tags, literal <, non-monotonic words, [offset:], multi-tag word disabling, and 4 MiB expansion cap',
      () {
        // 1. Leading untimed text + trailing-only tag + literal "<3" + file [offset:500].
        const tricky = '''
\uFEFF[offset:500]
[00:05.00]Hello <00:05.50>world <3 <00:06.00>
[00:07.00]Trailing only <00:08.00>
[00:09.00]<00:09.50>Out <00:09.10>of <00:10.00>order
[00:12.00][00:24.00]<00:12.00>Repeated <00:12.50>chorus
''';
        final doc = LrcParser.parse(tricky, trackId: 'tricky');
        expect(doc.syncKind, LyricsSyncKind.word);
        expect(doc.lines.length, 5);

        // File [offset:500] shifts 5000ms -> 4500ms and preserves leading "Hello ".
        expect(doc.lines[0].startMs, 4500);
        expect(doc.lines[0].text, 'Hello world <3');
        expect(doc.lines[0].words.length, 2);
        expect(doc.lines[0].words[0].text, 'Hello ');
        expect(doc.lines[0].words[0].startMs, 4500);
        expect(doc.lines[0].words[1].text, 'world <3 ');
        expect(doc.lines[0].words[1].startMs, 5000);
        expect(doc.lines[0].words[1].endMs, 5500);

        // Trailing-only tag is stripped cleanly without leaking "<00:08.00>".
        expect(doc.lines[1].text, 'Trailing only');
        expect(doc.lines[1].text.contains('<'), isFalse);

        // Non-monotonic <00:09.10> after <00:09.50> is clamped monotonically for binary search.
        final w = doc.lines[2].words;
        expect(w.length, 3);
        expect(w[0].startMs, 9000);
        expect(w[1].startMs, greaterThanOrEqualTo(w[0].startMs));
        expect(w[2].startMs, greaterThanOrEqualTo(w[1].startMs));
        expect(doc.cursorAt(9100)?.lineIndex, 2);

        // Multi-timestamp line strips inline word tags and disables word sync on that line.
        expect(doc.lines[3].text, 'Repeated chorus');
        expect(doc.lines[3].words, isEmpty);
        expect(doc.lines[4].text, 'Repeated chorus');
        expect(doc.lines[4].words, isEmpty);

        // 2. Pathological multi-timestamp expansion (> 4 MiB expanded) is rejected cleanly.
        final tags = List<String>.generate(
          500,
          (i) => '[${(i ~/ 60).toString().padLeft(2, '0')}:${(i % 60).toString().padLeft(2, '0')}.00]',
        ).join();
        final bigPayload = 'A' * 9000; // 500 * 9000 = 4.5M > 4 MiB cap, input < 14 KiB
        final bomb = LrcParser.parse('$tags$bigPayload', trackId: 'bomb');
        expect(bomb.lines, isEmpty);
      },
    );
  });

  group('Phase 7 Full End-to-End Flow', () {
    Future<(_Phase7E2eGateway, ProviderContainer)> pumpFullApp(
      WidgetTester tester, {
      Size size = const Size(390, 844),
      TextScaler textScaler = TextScaler.noScaling,
      TextDirection textDirection = TextDirection.ltr,
      bool disableAnimations = false,
      bool highContrast = false,
      List<DisplayFeature> displayFeatures = const [],
      String initialLocation = AppRoutes.home,
    }) async {
      final gw = _Phase7E2eGateway();
      addTearDown(gw.dispose);

      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final router = createAppRouter(initialLocation: initialLocation);
      addTearDown(router.dispose);

      final container = ProviderContainer(
        overrides: [
          coreGatewayProvider.overrideWithValue(gw),
          appRouterProvider.overrideWithValue(router),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: textScaler,
              disableAnimations: disableAnimations,
              highContrast: highContrast,
              displayFeatures: displayFeatures,
            ),
            child: VynApp(
              textDirectionOverride: textDirection,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (gw, container);
    }

    testWidgets(
      'Home -> Play -> Mini Player -> Now Playing -> Karaoke single clock -> Queue reorder/remove/Undo -> Background Media Controls',
      (tester) async {
        final (gw, container) = await pumpFullApp(tester);

        // 1. Home Discovery: filter chip + start authorized local track.
        await tester.tap(find.byKey(const Key('home-chip-late-night')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('home-track-vyn_local_01')));
        await tester.pumpAndSettle();

        expect(gw.commands.first.op, 'playTracks');
        // Mini Player reflects active track from single Rust owner.
        expect(find.byKey(const Key('vyn-mini-player')), findsOneWidget);
        expect(find.text('Midnight Vinyl Study'), findsWidgets);

        // 2. Expand Mini Player -> Now Playing.
        await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('screen-now-playing')), findsOneWidget);

        // 3. Switch to Karaoke pane (single playback clock).
        await tester.tap(find.byKey(const Key('now-playing-tab-karaoke')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('karaoke-lyrics-pane')), findsOneWidget);

        // Advance single audio clock -> verify ACTUAL active line selection transitions
        // via single Semantics node (`isSelected`) and active word-synced RichText.
        final semanticsHandle = tester.ensureSemantics();
        gw.emitProgress(1700);
        await tester.pump();
        expect(
          tester
              .getSemantics(find.byKey(const Key('karaoke-line-0')))
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );
        expect(
          tester
              .getSemantics(find.byKey(const Key('karaoke-line-1')))
              .flagsCollection
              .isSelected,
          Tristate.isFalse,
        );

        gw.emitProgress(6300);
        await tester.pump();
        expect(
          tester
              .getSemantics(find.byKey(const Key('karaoke-line-0')))
              .flagsCollection
              .isSelected,
          Tristate.isFalse,
        );
        expect(
          tester
              .getSemantics(find.byKey(const Key('karaoke-line-1')))
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );
        semanticsHandle.dispose();

        // Offset nudger (+0.1s -> reset).
        await tester.tap(find.byKey(const Key('karaoke-offset-plus')));
        await tester.pump();
        expect(find.text('Sync +0.1s'), findsOneWidget);
        await tester.tap(find.byKey(const Key('karaoke-offset-reset')));
        await tester.pump();
        expect(find.text('Sync 0.0s'), findsOneWidget);

        // Tap lyric line 2 (11000ms) -> dispatches seek(11000) to single owner.
        await tester.ensureVisible(find.byKey(const Key('karaoke-line-2')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('karaoke-line-2')));
        await tester.pump();
        expect(
          gw.commands.any((c) => c.op == 'seek' && c.arg == 11000),
          isTrue,
        );

        // Manual drag reveals floating glass "Back to current line" pill -> tap clears it.
        await tester.drag(
          find.byKey(const Key('karaoke-scroll-view')),
          const Offset(0, -120),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('karaoke-back-to-current')), findsOneWidget);
        await tester.tap(find.byKey(const Key('karaoke-back-to-current')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('karaoke-back-to-current')), findsNothing);

        // 4. Switch to Queue pane -> Reorder down/up -> Remove -> Floating Glass Undo.
        await tester.tap(find.byKey(const Key('now-playing-tab-queue')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('vyn-queue-pane')), findsOneWidget);
        expect(find.text('3 tracks'), findsOneWidget);

        // Move index 0 down (from: 0, gap: 2).
        final initialFirstId = container.read(queueProvider).items[0].trackId;
        await tester.tap(find.byKey(const Key('queue-move-down-0')));
        await tester.pumpAndSettle();
        expect(
          gw.commands.last.op == 'moveTrack' &&
              (gw.commands.last.arg as (int, int, int?)).$1 == 0 &&
              (gw.commands.last.arg as (int, int, int?)).$2 == 2,
          isTrue,
        );
        expect(container.read(queueProvider).items[1].trackId, initialFirstId);

        // Move index 1 back up (from: 1, gap: 0).
        await tester.tap(find.byKey(const Key('queue-move-up-1')));
        await tester.pumpAndSettle();
        expect(container.read(queueProvider).items[0].trackId, initialFirstId);

        // Remove item 1 -> floating glass Undo banner appears -> tap Undo restores 3 tracks.
        await tester.tap(find.byKey(const Key('queue-remove-1')));
        await tester.pumpAndSettle();
        expect(find.text('2 tracks'), findsOneWidget);
        expect(find.byKey(const Key('queue-undo-banner')), findsOneWidget);

        await tester.tap(find.byKey(const Key('queue-undo-button')));
        await tester.pumpAndSettle();
        expect(find.text('3 tracks'), findsOneWidget);
        expect(find.byKey(const Key('queue-undo-banner')), findsNothing);

        final queueBeforeBg = container.read(queueProvider);
        final expectedNextTrackId =
            queueBeforeBg.items[((queueBeforeBg.currentIndex ?? 0) + 1) %
                    queueBeforeBg.items.length]
                .trackId;

        // 5. Collapse Now Playing + background app + dispatch MediaControlDispatcher commands.
        await tester.tap(find.byKey(const Key('now-playing-collapse')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('screen-now-playing')), findsNothing);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(gw.lifecycleEvents, contains(AppLifecycleSignal.background));

        final dispatcher = container.read(mediaControlDispatcherProvider);
        await dispatcher.dispatch(
          BackgroundMediaAction.next,
          origin: CommandOrigin.mediaSession,
        );
        await dispatcher.dispatch(
          BackgroundMediaAction.pause,
          origin: CommandOrigin.controlCenter,
        );
        await dispatcher.dispatch(
          BackgroundMediaAction.seek,
          origin: CommandOrigin.mediaSession,
          seekPositionMs: 12000,
        );
        await tester.pumpAndSettle();

        expect(
          gw.commands.any(
            (c) => c.op == 'nextTrack' && c.origin == CommandOrigin.mediaSession,
          ),
          isTrue,
        );
        expect(
          gw.commands.any(
            (c) => c.op == 'pause' && c.origin == CommandOrigin.controlCenter,
          ),
          isTrue,
        );
        expect(
          gw.commands.any(
            (c) =>
                c.op == 'seek' &&
                c.origin == CommandOrigin.mediaSession &&
                c.arg == 12000,
          ),
          isTrue,
        );

        // Resume app -> state reflects background commands coherently.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
        expect(
          container.read(playbackProvider).status,
          PlaybackStatus.paused,
        );
        expect(container.read(playbackProvider).positionMs, 12000);
        expect(
          container.read(playbackProvider).currentTrack?.id,
          expectedNextTrackId,
        );
      },
    );

    testWidgets(
      'Honest missing lyrics, duplicate track occurrences, and Undo after removing last track',
      (tester) async {
        final (gw, container) = await pumpFullApp(tester);

        // Play vyn_local_04 (no LRC lyrics) -> honest empty karaoke state.
        final noLyricsTrack =
            AuthorizedLocalHomeRepository.catalogById['vyn_local_04']!.track;
        await gw.playTracks([noLyricsTrack]);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('now-playing-tab-karaoke')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('karaoke-empty-state')), findsOneWidget);

        // Remove the ONLY track -> empty queue state appears while Undo remains reachable!
        await tester.tap(find.byKey(const Key('now-playing-tab-queue')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('queue-remove-0')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('queue-empty-state')), findsOneWidget);
        expect(find.byKey(const Key('queue-undo-banner')), findsOneWidget);

        await tester.tap(find.byKey(const Key('queue-undo-button')));
        await tester.pumpAndSettle();
        expect(container.read(queueProvider).items.length, 1);
        expect(find.byKey(const Key('queue-empty-state')), findsNothing);

        // Duplicate track IDs with distinct occurrence IDs render & remove cleanly.
        final track1 =
            AuthorizedLocalHomeRepository.catalogById['vyn_local_01']!.track;
        gw.seedDuplicateOccurrences(
          [track1, track1],
          ['occ-alpha', 'occ-beta'],
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('queue-item-0')), findsOneWidget);
        expect(find.byKey(const Key('queue-item-1')), findsOneWidget);
        await tester.tap(find.byKey(const Key('queue-remove-1')));
        await tester.pumpAndSettle();
        expect(container.read(queueProvider).items.length, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Karaoke + Queue responsive matrix: 320x568@2.0x + High Contrast, RTL, 744x1133 tablet, 1366x1024 secondary pane, standalone /queue & foldable',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          final vietTrack =
              AuthorizedLocalHomeRepository.catalogById['vyn_local_02']!.track;
          final studyTrack =
              AuthorizedLocalHomeRepository.catalogById['vyn_local_01']!.track;

          // 1. xCompact 320x568 + 2.0x text scale + High Contrast + Vietnamese LRC & Queue Undo.
          final (gw1, _) = await pumpFullApp(
            tester,
            size: const Size(320, 568),
            textScaler: const TextScaler.linear(2.0),
            highContrast: true,
          );
          await gw1.playTracks([vietTrack, studyTrack]);
          gw1.emitProgress(2000);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
          await tester.pumpAndSettle();

          await tester.ensureVisible(
            find.byKey(const Key('now-playing-tab-karaoke')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('now-playing-tab-karaoke')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('karaoke-lyrics-pane')), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.ensureVisible(
            find.byKey(const Key('now-playing-tab-queue')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('now-playing-tab-queue')));
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(const Key('queue-remove-1')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('queue-remove-1')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('queue-undo-banner')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 2. Phone 390x844 in true RTL with Reduce Motion.
          final (gw2, _) = await pumpFullApp(
            tester,
            size: const Size(390, 844),
            textDirection: TextDirection.rtl,
            disableAnimations: true,
          );
          await gw2.playTracks([studyTrack, vietTrack]);
          gw2.emitProgress(1000);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
          await tester.pump();
          await tester.tap(find.byKey(const Key('now-playing-tab-karaoke')));
          await tester.pump();
          expect(find.byKey(const Key('karaoke-lyrics-pane')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 3. Tablet 744x1133 split shows Artwork + live Karaoke simultaneously.
          final (gw3, _) = await pumpFullApp(
            tester,
            size: const Size(744, 1133),
          );
          await gw3.playTracks([studyTrack, vietTrack]);
          gw3.emitProgress(6500);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('now-playing-artwork')), findsOneWidget);
          expect(find.byKey(const Key('karaoke-lyrics-pane')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 4. Desktop/Tablet xLarge 1366x1024 renders interactive VynQueuePane in right sidebar.
          final (gw4, c4) = await pumpFullApp(
            tester,
            size: const Size(1366, 1024),
          );
          await gw4.playTracks([studyTrack, vietTrack]);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('vyn-secondary-queue-pane')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('vyn-queue-pane')), findsOneWidget);
          await tester.tap(find.byKey(const Key('queue-move-down-0')));
          await tester.pumpAndSettle();
          expect(c4.read(queueProvider).items.first.trackId, 'vyn_local_02');
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 5. Standalone /queue deep-link route + vertical foldable hinge (hinge-safe split).
          const verticalHinge = DisplayFeature(
            bounds: Rect.fromLTRB(390, 0, 422, 844),
            type: DisplayFeatureType.hinge,
            state: DisplayFeatureState.postureFlat,
          );
          final (gw5, _) = await pumpFullApp(
            tester,
            size: const Size(812, 844),
            displayFeatures: const [verticalHinge],
            initialLocation: AppRoutes.queue,
          );
          await gw5.playTracks([studyTrack, vietTrack]);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('screen-queue')), findsOneWidget);
          expect(find.byKey(const Key('vyn-queue-pane')), findsOneWidget);
          expect(find.byKey(const Key('vyn-hinge-spacer')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 6. Now Playing on vertical foldable hinge keeps Karaoke/Queue in hinge-safe glass sheet.
          final (gw6, _) = await pumpFullApp(
            tester,
            size: const Size(812, 844),
            displayFeatures: const [verticalHinge],
          );
          await gw6.playTracks([studyTrack, vietTrack]);
          gw6.emitProgress(1500);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('karaoke-lyrics-pane')), findsOneWidget);
          expect(
            find.byKey(const Key('vyn-hinge-spacer')),
            findsAtLeastNWidgets(1),
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 7. Horizontal tabletop foldable hinge (top artwork + bottom Karaoke/Queue sheet).
          const horizontalHinge = DisplayFeature(
            bounds: Rect.fromLTRB(0, 410, 420, 434),
            type: DisplayFeatureType.hinge,
            state: DisplayFeatureState.postureHalfOpened,
          );
          final (gw7, _) = await pumpFullApp(
            tester,
            size: const Size(420, 844),
            displayFeatures: const [horizontalHinge],
          );
          await gw7.playTracks([studyTrack, vietTrack]);
          gw7.emitProgress(1500);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('vyn-mini-player-open')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('now-playing-artwork')), findsOneWidget);
          expect(find.byKey(const Key('karaoke-lyrics-pane')), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      '10 Hz ProgressEvent ticks trigger 0 rebuilds of VynQueuePane and 0 re-parses of activeLyricsDocumentProvider',
      (tester) async {
        final (gw, container) = await pumpFullApp(
          tester,
          size: const Size(1366, 1024),
        );
        final studyTrack =
            AuthorizedLocalHomeRepository.catalogById['vyn_local_01']!.track;
        final vietTrack =
            AuthorizedLocalHomeRepository.catalogById['vyn_local_02']!.track;
        await gw.playTracks([studyTrack, vietTrack]);
        await tester.pumpAndSettle();

        final initialDoc = container.read(activeLyricsDocumentProvider);
        expect(initialDoc, isNotNull);

        var docUpdates = 0;
        final sub = container.listen<LyricsDocumentEntity?>(
          activeLyricsDocumentProvider,
          (_, _) => docUpdates++,
        );
        addTearDown(sub.close);

        // Track exact Widget rebuilds during 20 consecutive 10 Hz ticks via Flutter's
        // debugOnRebuildDirtyWidget hook (zero false positives).
        var queueBuilds = 0;
        final prevHook = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
          if (e.widget is VynQueuePane) {
            queueBuilds++;
          }
          prevHook?.call(e, builtOnce);
        };
        try {
          for (var i = 1; i <= 20; i++) {
            gw.emitProgress(i * 100);
            await tester.pump();
          }
        } finally {
          debugOnRebuildDirtyWidget = prevHook;
        }

        expect(docUpdates, 0);
        expect(queueBuilds, 0);
        expect(
          identical(container.read(activeLyricsDocumentProvider), initialDoc),
          isTrue,
        );
      },
    );
  });

}
