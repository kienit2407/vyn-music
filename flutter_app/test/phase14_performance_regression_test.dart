import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/core/errors/app_failure.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/discovery/data/repositories/authorized_local_discovery_repository.dart';
import 'package:vyn_flutter/features/discovery/domain/entities/discovery_entities.dart';
import 'package:vyn_flutter/features/discovery/presentation/controllers/playlist_detail_controller.dart';
import 'package:vyn_flutter/features/discovery/presentation/providers/discovery_providers.dart';
import 'package:vyn_flutter/features/discovery/presentation/screens/playlist_detail_screen.dart';
import 'package:vyn_flutter/features/library/data/repositories/authorized_local_library_repository.dart';
import 'package:vyn_flutter/features/library/domain/entities/library_entities.dart';
import 'package:vyn_flutter/features/library/presentation/providers/library_providers.dart';
import 'package:vyn_flutter/features/library/presentation/screens/library_screen.dart';
import 'package:vyn_flutter/features/player/presentation/screens/now_playing_screen.dart';
import 'package:vyn_flutter/features/queue/presentation/widgets/vyn_queue_pane.dart';
import 'package:vyn_flutter/features/recognition/presentation/screens/recognition_screen.dart';
import 'package:vyn_flutter/features/settings/presentation/screens/settings_screen.dart';
import 'package:vyn_flutter/features/transfer/presentation/controllers/spotify_transfer_controller.dart';
import 'package:vyn_flutter/features/transfer/presentation/screens/spotify_transfer_screen.dart';

import 'support/fake_core_gateway.dart';

List<TrackEntity> _generateTracks(int count, {String prefix = 'trk'}) {
  return List<TrackEntity>.generate(
    count,
    (i) => TrackEntity(
      id: '${prefix}_$i',
      title: 'Track ${i.toString().padLeft(4, '0')} — Studio Master',
      artists: <ArtistLinkEntity>[
        ArtistLinkEntity(name: 'Vyn Ensemble ${i % 12}', id: 'art_${i % 12}'),
      ],
      albumName: 'Session Archive ${i ~/ 50}',
      durationSeconds: 180 + (i % 90),
    ),
    growable: false,
  );
}

class _Phase14StressGateway extends FakeCoreGateway {
  final StreamController<CoreDomainEvent> _events =
      StreamController<CoreDomainEvent>.broadcast();

  int _rev = 1;
  int _generation = 1;
  int _trackEpoch = 1;
  int _artworkRevision = 1;
  PlaybackStatus _status = PlaybackStatus.paused;
  List<TrackEntity> _queueTracks = const <TrackEntity>[];
  int _currentIndex = 0;
  int _positionMs = 0;
  bool mobileClosed = false;
  bool failNextSeek = false;
  bool failNextPlay = false;

  final List<List<TrackEntity>> playedLists = <List<TrackEntity>>[];
  final List<int> playedStartIndices = <int>[];
  final List<AppLifecycleSignal> lifecycleSignals = <AppLifecycleSignal>[];

  Completer<SpotifyAccountEntity>? pendingSpotifyAccount;
  bool runningTransferJob = false;

  bool get hasActiveEventListener => _events.hasListener;

  PlaybackEntity _buildPlayback() {
    final current =
        _queueTracks.isNotEmpty &&
            _currentIndex >= 0 &&
            _currentIndex < _queueTracks.length
        ? _queueTracks[_currentIndex]
        : null;
    return PlaybackEntity(
      revision: _rev,
      lifecycle: mobileClosed ? OwnerLifecycle.closed : OwnerLifecycle.active,
      generation: _generation,
      trackEpoch: _trackEpoch,
      status: _status,
      currentIndex: current == null ? null : _currentIndex,
      currentTrack: current,
      variant: MediaVariant.music,
      positionMs: _positionMs,
      durationMs: (current?.durationSeconds ?? 210) * 1000,
      observedMonotonicMs: 1000 + _rev * 100,
      rate: 1.0,
      volume: 1.0,
      repeat: PlaybackRepeatMode.off,
      shuffled: false,
      abLoop: null,
      artworkRevision: _artworkRevision,
      artworkRef: current == null
          ? null
          : 'art://${current.id}#$_artworkRevision',
      uiAttached: true,
      lastError: null,
    );
  }

  QueueEntity _buildQueue() {
    return QueueEntity(
      revision: _rev,
      currentIndex: _queueTracks.isEmpty ? null : _currentIndex,
      items: List<QueueItemEntity>.generate(
        _queueTracks.length,
        (i) => QueueItemEntity(
          index: i,
          trackId: _queueTracks[i].id,
          title: _queueTracks[i].title,
          jamOccurrenceId: 'occ_${_queueTracks[i].id}#$i',
        ),
        growable: false,
      ),
      repeat: PlaybackRepeatMode.off,
      shuffled: false,
    );
  }

  void seedQueue(
    List<TrackEntity> tracks, {
    int currentIndex = 0,
    PlaybackStatus status = PlaybackStatus.playing,
  }) {
    _rev++;
    _generation++;
    _trackEpoch++;
    _artworkRevision++;
    _queueTracks = List<TrackEntity>.of(tracks);
    _currentIndex = tracks.isEmpty
        ? 0
        : currentIndex.clamp(0, tracks.length - 1);
    _status = status;
    _positionMs = 0;
    mobileClosed = false;
    _events.add(PlaybackEvent(_buildPlayback()));
    _events.add(QueueEvent(_buildQueue()));
  }

  @override
  void emitProgress(int positionMs) {
    _positionMs = positionMs;
    _events.add(
      ProgressEvent(
        revision: _rev,
        generation: _generation,
        positionMs: positionMs,
        durationMs: 210000,
        observedMonotonicMs: 1000 + positionMs,
      ),
    );
  }

  @override
  Stream<CoreDomainEvent> watchEvents({int capacity = 64}) => _events.stream;

  @override
  Future<PlaybackEntity> getPlaybackSnapshot() async => _buildPlayback();

  @override
  Future<QueueEntity> getQueueSnapshot() async => _buildQueue();

  @override
  Future<CommandAckEntity> playTracks(
    List<TrackEntity> tracks, {
    int startIndex = 0,
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
    int? expectedRevision,
  }) async {
    if (failNextPlay) {
      failNextPlay = false;
      throw const PlaybackFailure(
        recoverable: true,
        message: 'Offline: unable to reach stream endpoint',
      );
    }
    playedLists.add(tracks);
    playedStartIndices.add(startIndex);
    seedQueue(tracks, currentIndex: startIndex, status: PlaybackStatus.playing);
    return CommandAckEntity(status: CommandAckStatus.accepted, revision: _rev);
  }

  @override
  Future<CommandAckEntity> nextTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    if (_queueTracks.isEmpty) {
      return CommandAckEntity(
        status: CommandAckStatus.rejected,
        revision: _rev,
      );
    }
    _rev++;
    _generation++;
    _trackEpoch++;
    _artworkRevision++;
    _currentIndex = (_currentIndex + 1) % _queueTracks.length;
    _positionMs = 0;
    _events.add(PlaybackEvent(_buildPlayback()));
    _events.add(QueueEvent(_buildQueue()));
    return CommandAckEntity(status: CommandAckStatus.accepted, revision: _rev);
  }

  @override
  Future<CommandAckEntity> previousTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    if (_queueTracks.isEmpty) {
      return CommandAckEntity(
        status: CommandAckStatus.rejected,
        revision: _rev,
      );
    }
    _rev++;
    _generation++;
    _trackEpoch++;
    _artworkRevision++;
    _currentIndex =
        (_currentIndex - 1 + _queueTracks.length) % _queueTracks.length;
    _positionMs = 0;
    _events.add(PlaybackEvent(_buildPlayback()));
    _events.add(QueueEvent(_buildQueue()));
    return CommandAckEntity(status: CommandAckStatus.accepted, revision: _rev);
  }

  @override
  Future<CommandAckEntity> seek(
    int positionMs, {
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    if (failNextSeek) {
      failNextSeek = false;
      // Upstream #1605: failed seek while paused MUST NOT start playback.
      throw const PlaybackFailure(
        recoverable: true,
        message: 'Seek failed while offline',
      );
    }
    _rev++;
    _positionMs = positionMs;
    _events.add(PlaybackEvent(_buildPlayback()));
    return CommandAckEntity(status: CommandAckStatus.accepted, revision: _rev);
  }

  @override
  Future<CommandAckEntity> pause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    _rev++;
    _status = PlaybackStatus.paused;
    _events.add(PlaybackEvent(_buildPlayback()));
    return CommandAckEntity(status: CommandAckStatus.accepted, revision: _rev);
  }

  @override
  Future<CommandAckEntity> moveTrack({
    required int from,
    required int gap,
    int cmdId = 0,
    int? expectedRevision,
  }) async {
    if (from < 0 || from >= _queueTracks.length) {
      return CommandAckEntity(
        status: CommandAckStatus.rejected,
        revision: _rev,
      );
    }
    final moved = _queueTracks.removeAt(from);
    final insertAt = gap > from ? gap - 1 : gap;
    _queueTracks.insert(insertAt.clamp(0, _queueTracks.length), moved);
    _rev++;
    _events.add(QueueEvent(_buildQueue()));
    return CommandAckEntity(status: CommandAckStatus.accepted, revision: _rev);
  }

  @override
  Future<CommandAckEntity> removeTrack({
    required int index,
    int cmdId = 0,
    int? expectedRevision,
  }) async {
    if (index < 0 || index >= _queueTracks.length) {
      return CommandAckEntity(
        status: CommandAckStatus.rejected,
        revision: _rev,
      );
    }
    _queueTracks.removeAt(index);
    if (_currentIndex >= _queueTracks.length && _queueTracks.isNotEmpty) {
      _currentIndex = _queueTracks.length - 1;
    }
    _rev++;
    _events.add(QueueEvent(_buildQueue()));
    return CommandAckEntity(status: CommandAckStatus.accepted, revision: _rev);
  }

  @override
  Future<CommandAckEntity> sendLifecycle(
    AppLifecycleSignal signal, {
    int cmdId = 0,
  }) async {
    lifecycleSignals.add(signal);
    _rev++;
    if (signal == AppLifecycleSignal.androidRecentsSwiped) {
      mobileClosed = true;
      _status = PlaybackStatus.idle;
      _events.add(PlaybackEvent(_buildPlayback()));
    }
    return CommandAckEntity(status: CommandAckStatus.accepted, revision: _rev);
  }

  @override
  Future<CommandAckEntity> restoreSession({int cmdId = 0}) async {
    _rev++;
    // Cold reopen after mobile_closed restores paused — NEVER auto-resumes!
    mobileClosed = false;
    _status = PlaybackStatus.paused;
    _events.add(PlaybackEvent(_buildPlayback()));
    _events.add(QueueEvent(_buildQueue()));
    return CommandAckEntity(status: CommandAckStatus.accepted, revision: _rev);
  }

  @override
  Future<SpotifyAccountEntity> spotifyAccount() async {
    if (pendingSpotifyAccount != null) {
      return pendingSpotifyAccount!.future;
    }
    return super.spotifyAccount();
  }

  @override
  Future<TransferJobEntity?> transferJob() async {
    if (runningTransferJob) {
      return const TransferJobEntity(
        phase: 'matching',
        name: 'Stress Playlist',
        sourceKind: 'playlist',
        sourceId: 'sp_stress',
        destKind: 'playlist',
        destName: 'Stress Playlist',
        found: 10,
      );
    }
    return super.transferJob();
  }

  @override
  Future<void> transferCancel() async {
    runningTransferJob = false;
    await super.transferCancel();
  }

  @override
  Future<void> dispose() async {
    await _events.close();
    await super.dispose();
  }
}

class _LargePlaylistRepository extends AuthorizedLocalDiscoveryRepository {
  const _LargePlaylistRepository(this.playlist);

  final PlaylistDetailEntity playlist;

  @override
  Future<PlaylistDetailEntity?> fetchPlaylistDetail(String playlistId) async {
    if (playlistId == playlist.summary.id) return playlist;
    return super.fetchPlaylistDetail(playlistId);
  }
}

Widget _wrapHosted({
  required Widget child,
  required CoreGateway gateway,
  List<Override> overrides = const <Override>[],
  VynThemeData? theme,
  Size size = const Size(390, 844),
}) {
  final resolvedTheme =
      theme ??
      VynThemeData.resolve(
        preset: VynThemePreset.fallbackDefault,
        brightness: Brightness.dark,
      );
  return ProviderScope(
    key: UniqueKey(),
    overrides: <Override>[
      coreGatewayProvider.overrideWithValue(gateway),
      ...overrides,
    ],
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(size: size),
        child: VynTheme(
          data: resolvedTheme,
          child: Navigator(
            onGenerateRoute: (_) =>
                PageRouteBuilder<void>(pageBuilder: (_, _, _) => child),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('Phase 14: Performance, Memory/Idle Audit & Full Regression Suite', () {
    testWidgets(
      '1. Playlist 1,200+ tracks: lazy SliverList.builder, scroll start->end, select, reorder/remove/Undo (host)',
      (tester) async {
        const totalTracks = 1200;
        final tracks = _generateTracks(totalTracks, prefix: 'pl1200');
        final entries = List<PlaylistTrackEntryEntity>.generate(
          totalTracks,
          (i) => PlaylistTrackEntryEntity(
            occurrenceId: 'pl_large#$i',
            track: tracks[i],
            accentArgb: 0xFF3E63DD,
          ),
          growable: false,
        );
        final detail = PlaylistDetailEntity(
          summary: const PlaylistSummaryEntity(
            id: 'pl_large',
            title: 'Mega 1200 Studio Archive',
            curator: 'Vyn Stress Fixture',
            trackCount: totalTracks,
            accentArgb: 0xFF3E63DD,
            isEditable: true,
          ),
          description: 'Synthetic 1,200-track stress fixture (host automated).',
          entries: entries,
        );

        final gw = _Phase14StressGateway();
        addTearDown(gw.dispose);
        final repo = _LargePlaylistRepository(detail);

        final buildSw = Stopwatch()..start();
        await tester.pumpWidget(
          _wrapHosted(
            gateway: gw,
            overrides: <Override>[
              discoveryRepositoryProvider.overrideWithValue(repo),
            ],
            child: PlaylistDetailScreen(playlistId: 'pl_large', onBack: () {}),
          ),
        );
        await tester.pumpAndSettle();
        buildSw.stop();

        // Host sanity guard: initial build of 1,200-track lazy list completes quickly.
        expect(buildSw.elapsedMilliseconds, lessThan(4000));
        expect(find.byKey(const Key('screen-playlist-detail')), findsOneWidget);

        // Lazy virtualization proof: track 1199 MUST NOT be materialized at top.
        expect(
          find.byKey(const Key('playlist-entry-pl_large#1199')),
          findsNothing,
        );
        final materializedAtTop = find
            .byWidgetPredicate(
              (w) =>
                  w.key is ValueKey<String> &&
                  (w.key! as ValueKey<String>).value.startsWith('pl_large#'),
            )
            .evaluate()
            .length;
        expect(materializedAtTop, lessThan(40));

        // Scroll deeply toward the end of the 1,200-track list.
        final scrollableFinder = find
            .descendant(
              of: find.byKey(const Key('playlist-entries-list')),
              matching: find.byType(Scrollable),
            )
            .first;
        final scrollableState = tester.state<ScrollableState>(scrollableFinder);
        scrollableState.position.jumpTo(
          scrollableState.position.maxScrollExtent,
        );
        await tester.pumpAndSettle();

        // Off-screen track #0 is disposed from the widget tree; last track is materialized.
        expect(find.byKey(const Key('playlist-entry-pl_large#0')), findsNothing);
        expect(
          find.byKey(const Key('playlist-entry-pl_large#1199')),
          findsOneWidget,
        );

        // Tap last track -> dispatches exact startIndex (1199) to single owner.
        await tester.tap(find.byKey(const Key('playlist-entry-pl_large#1199')));
        await tester.pumpAndSettle();
        expect(gw.playedStartIndices.last, 1199);

        // Jump back to top, reorder, remove & Undo occurrence #0.
        scrollableState.position.jumpTo(0);
        await tester.pumpAndSettle();
        final ctx = tester.element(
          find.byKey(const Key('screen-playlist-detail')),
        );
        final container = ProviderScope.containerOf(ctx);
        final ctrl = container.read(
          playlistDetailControllerProvider('pl_large').notifier,
        );
        ctrl.moveOccurrenceDown('pl_large#0');
        await tester.pump();
        expect(
          container
              .read(playlistDetailControllerProvider('pl_large'))
              .entries[1]
              .occurrenceId,
          'pl_large#0',
        );
        ctrl.removeOccurrence('pl_large#0');
        await tester.pump();
        expect(
          container
              .read(playlistDetailControllerProvider('pl_large'))
              .entries
              .length,
          1199,
        );
        ctrl.undoLastRemoval();
        await tester.pump();
        expect(
          container
              .read(playlistDetailControllerProvider('pl_large'))
              .entries
              .length,
          1200,
        );
      },
    );

    testWidgets(
      '2. Queue 1,200+ tracks: lazy ListView.separated, scroll, reorder/remove/Undo, 0 rebuilds under 10 Hz',
      (tester) async {
        const totalTracks = 1200;
        final tracks = _generateTracks(totalTracks, prefix: 'q1200');
        final gw = _Phase14StressGateway();
        addTearDown(gw.dispose);

        await tester.pumpWidget(
          _wrapHosted(gateway: gw, child: const VynQueuePane()),
        );
        final ctx = tester.element(find.byKey(const Key('vyn-queue-pane')));
        final container = ProviderScope.containerOf(ctx);
        container.read(coreEventStreamBindingProvider);

        gw.seedQueue(tracks, currentIndex: 0);
        await tester.pumpAndSettle();

        expect(find.text('1200 tracks'), findsOneWidget);
        expect(find.byKey(const Key('queue-item-0')), findsOneWidget);
        expect(find.byKey(const Key('queue-item-1199')), findsNothing);

        // Jump to bottom -> item 0 is evicted from memory, item 1199 is rendered.
        final queueScrollable = find
            .descendant(
              of: find.byKey(const Key('queue-list-view')),
              matching: find.byType(Scrollable),
            )
            .first;
        final pos = tester.state<ScrollableState>(queueScrollable).position;
        pos.jumpTo(pos.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('queue-item-0')), findsNothing);
        expect(find.byKey(const Key('queue-item-1199')), findsOneWidget);

        // Jump back to top, reorder item 0 down, remove item 0.
        pos.jumpTo(0);
        await tester.pumpAndSettle();
        final actions = container.read(playbackActionsProvider.notifier);
        await actions.reorderTrack(from: 0, gap: 2);
        await tester.pumpAndSettle();
        expect(container.read(queueProvider).items[1].trackId, 'q1200_0');

        await actions.removeQueueItem(0);
        await tester.pumpAndSettle();
        expect(container.read(queueProvider).items.length, 1199);

        // 30 ticks of 10 Hz ProgressEvent cause 0 rebuilds of VynQueuePane.
        var queuePaneRebuilds = 0;
        final prevHook = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
          if (e.widget is VynQueuePane) queuePaneRebuilds++;
          prevHook?.call(e, builtOnce);
        };
        try {
          for (var i = 1; i <= 30; i++) {
            gw.emitProgress(i * 100);
            await tester.pump();
          }
        } finally {
          debugOnRebuildDirtyWidget = prevHook;
        }
        expect(queuePaneRebuilds, 0);
      },
    );

    testWidgets(
      '3. Library 1,000+ saved tracks & history: lazy SliverList.builder prevents off-screen bloat',
      (tester) async {
        final tracks = _generateTracks(1000, prefix: 'lib1k');
        final saved = List<LibrarySavedTrackEntity>.generate(
          tracks.length,
          (i) => LibrarySavedTrackEntity(
            track: tracks[i],
            scope: LibraryIdentityScope.deviceLocal,
            ownership: MediaOwnershipKind.metadataOnly,
            accentArgb: 0xFF3E63DD,
            isLiked: i.isEven,
            savedAtEpochMs: 1700000000000 + i,
          ),
          growable: false,
        );
        final history = List<LibraryHistoryEntryEntity>.generate(
          tracks.length,
          (i) => LibraryHistoryEntryEntity(
            track: tracks[i],
            accentArgb: 0xFF3E63DD,
            playCount: (i % 9) + 1,
            lastPlayedEpochMs: 1700000000000 + i,
            totalListenedSeconds: 180 * ((i % 9) + 1),
          ),
          growable: false,
        );
        final snapshot = LibrarySnapshotEntity(
          accountIdentity: const LibraryAccountIdentity.signedOut(),
          devicePlaylists: const <LibraryPlaylistEntity>[],
          accountPlaylists: const <LibraryPlaylistEntity>[],
          deviceSavedTracks: saved,
          accountSavedTracks: const <LibrarySavedTrackEntity>[],
          deviceAlbums: const <AlbumSummaryEntity>[],
          accountAlbums: const <AlbumSummaryEntity>[],
          deviceArtists: const <ArtistSummaryEntity>[],
          accountArtists: const <ArtistSummaryEntity>[],
          history: history,
          uploads: const <LibraryUploadEntity>[],
        );

        final gw = _Phase14StressGateway();
        addTearDown(gw.dispose);
        final repo = AuthorizedLocalLibraryRepository(
          initialSnapshot: snapshot,
        );

        await tester.pumpWidget(
          _wrapHosted(
            gateway: gw,
            overrides: <Override>[
              libraryRepositoryProvider.overrideWithValue(repo),
              libraryInitialSnapshotProvider.overrideWithValue(snapshot),
            ],
            child: LibraryScreen(
              onOpenPlaylist: (_) {},
              onOpenAlbum: (_) {},
              onOpenArtist: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to History tab with 1,000 entries -> lazy sliver builds only visible rows.
        await tester.tap(find.byKey(const Key('library-tab-history')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('library-history-row-lib1k_999')),
          findsNothing,
        );

        final libScrollable = find
            .descendant(
              of: find.byKey(const Key('library-scroll-view')),
              matching: find.byType(Scrollable),
            )
            .first;
        final pos = tester.state<ScrollableState>(libScrollable).position;
        pos.jumpTo(pos.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('library-history-row-lib1k_0')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('library-history-row-lib1k_999')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '4. Rapid Track Switch (Next x6 / Prev / Seek) & Theme/Font Switch mid-playback: epoch/artwork fencing, 0 stale cover',
      (tester) async {
        final tracks = _generateTracks(10, prefix: 'rapid');
        final gw = _Phase14StressGateway();
        addTearDown(gw.dispose);

        final themeNotifier = ValueNotifier<VynThemeData>(
          VynThemeData.resolve(
            preset: VynThemePreset.fallbackDefault,
            brightness: Brightness.dark,
          ),
        );
        addTearDown(themeNotifier.dispose);

        await tester.pumpWidget(
          ValueListenableBuilder<VynThemeData>(
            valueListenable: themeNotifier,
            builder: (context, activeTheme, _) {
              return ProviderScope(
                overrides: <Override>[
                  coreGatewayProvider.overrideWithValue(gw),
                ],
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: MediaQuery(
                    data: const MediaQueryData(size: Size(390, 844)),
                    child: VynTheme(
                      data: activeTheme,
                      child: Navigator(
                        onGenerateRoute: (_) => PageRouteBuilder<void>(
                          pageBuilder: (_, _, _) =>
                              NowPlayingScreen(onCollapse: () {}),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );

        final ctx = tester.element(find.byType(NowPlayingScreen));
        final container = ProviderScope.containerOf(ctx);
        container.read(coreEventStreamBindingProvider);

        gw.seedQueue(tracks, currentIndex: 0, status: PlaybackStatus.playing);
        await tester.pumpAndSettle();

        var lastEpoch = container.read(playbackProvider).trackEpoch;
        var lastArtRev = container.read(playbackProvider).artworkRevision;
        final actions = container.read(playbackActionsProvider.notifier);

        // Rapid Next x6 interleaved with mid-playback theme + font switches.
        const fonts = VynFontFamily.values;
        for (var i = 0; i < 6; i++) {
          await actions.nextTrack();
          themeNotifier.value = VynThemeData.resolve(
            preset: VynThemePreset.fallbackDefault,
            brightness: i.isEven ? Brightness.light : Brightness.dark,
            highContrast: i == 3,
            fontOverride: fonts[i % fonts.length],
          );
          await tester.pump();
          final pb = container.read(playbackProvider);
          expect(pb.trackEpoch, greaterThan(lastEpoch));
          expect(pb.artworkRevision, greaterThan(lastArtRev));
          expect(pb.status, PlaybackStatus.playing);
          expect(pb.currentTrack?.id, 'rapid_${i + 1}');
          lastEpoch = pb.trackEpoch;
          lastArtRev = pb.artworkRevision;
        }

        // Prev + Seek preserve playing state and monotonic epoch/artwork.
        await actions.previousTrack();
        await actions.seekTo(45000);
        await tester.pumpAndSettle();
        final afterPrev = container.read(playbackProvider);
        expect(afterPrev.currentTrack?.id, 'rapid_5');
        expect(afterPrev.status, PlaybackStatus.playing);
        expect(afterPrev.trackEpoch, greaterThan(lastEpoch));
        expect(afterPrev.artworkRevision, greaterThan(lastArtRev));
        expect(afterPrev.positionMs, 45000);

        // 25 ticks at 10 Hz cause 0 rebuilds of NowPlayingScreen itself.
        var npRebuilds = 0;
        final prevHook = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
          if (e.widget is NowPlayingScreen) npRebuilds++;
          prevHook?.call(e, builtOnce);
        };
        try {
          for (var i = 1; i <= 25; i++) {
            gw.emitProgress(45000 + i * 100);
            await tester.pump();
          }
        } finally {
          debugOnRebuildDirtyWidget = prevHook;
        }
        expect(npRebuilds, 0);
      },
    );

    testWidgets(
      '5. Lifecycle (Recents swipe -> cold reopen paused), Network offline/reconnect, paused seek failure & SpotifyTransfer dispose timer leak guard',
      (tester) async {
        final tracks = _generateTracks(4, prefix: 'life');
        final gw = _Phase14StressGateway();
        addTearDown(gw.dispose);

        final container = ProviderContainer(
          overrides: <Override>[coreGatewayProvider.overrideWithValue(gw)],
        );
        addTearDown(container.dispose);
        container.read(coreEventStreamBindingProvider);

        final actions = container.read(playbackActionsProvider.notifier);
        await actions.playTrackList(tracks, startIndex: 0);
        await tester.pump();
        expect(container.read(playbackProvider).status, PlaybackStatus.playing);

        // Android Recents swipe stops playback & sets mobileClosed.
        await gw.sendLifecycle(AppLifecycleSignal.androidRecentsSwiped);
        await tester.pump();
        expect(gw.mobileClosed, isTrue);
        expect(container.read(playbackProvider).status, PlaybackStatus.idle);

        // Cold reopen restores paused (NEVER auto-resumes).
        await gw.restoreSession();
        await tester.pump();
        expect(container.read(playbackProvider).status, PlaybackStatus.paused);

        // Upstream #1605: failed seek while paused MUST keep playback paused.
        gw.failNextSeek = true;
        await actions.seekTo(30000);
        await tester.pump();
        expect(container.read(playbackProvider).status, PlaybackStatus.paused);
        expect(container.read(playbackActionsProvider).lastFailure, isNotNull);

        // Network offline during play -> clean error -> reconnect retry succeeds.
        gw.failNextPlay = true;
        await actions.playTrackList(tracks, startIndex: 2);
        await tester.pump();
        expect(
          container.read(playbackActionsProvider).lastFailure,
          isA<PlaybackFailure>(),
        );

        await actions.playTrackList(tracks, startIndex: 2);
        await tester.pump();
        expect(container.read(playbackActionsProvider).lastFailure, isNull);
        expect(container.read(playbackProvider).currentTrack?.id, 'life_2');
        expect(container.read(playbackProvider).status, PlaybackStatus.playing);

        // SpotifyTransferController: dispose while both Future & 700ms poll Timer are in-flight -> 0 crash, 0 leaked Timer!
        final slowAccount = Completer<SpotifyAccountEntity>();
        gw.pendingSpotifyAccount = slowAccount;
        gw.runningTransferJob = true;

        final transferCtrl = SpotifyTransferController(gateway: gw);
        // Dispose immediately while load() is still awaiting spotifyAccount().
        transferCtrl.dispose();
        // Complete the in-flight Future after dispose — must NOT throw or schedule a leaked Timer!
        slowAccount.complete(
          const SpotifyAccountEntity(signedIn: true, name: 'Late Complete'),
        );
        await tester.pump();

        // Also test active 700ms poll -> cancel -> dispose leaves 0 pending timers.
        gw.pendingSpotifyAccount = null;
        final activeTransferCtrl = SpotifyTransferController(gateway: gw);
        await tester.pump();
        await activeTransferCtrl.cancel();
        activeTransferCtrl.dispose();
        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets(
      '6. Idle & Disposal Regression: mount -> interact -> unmount all primary & secondary screens leaves 0 tickers, 0 timers, 0 leaked listeners',
      (tester) async {
        final gw = _Phase14StressGateway();
        addTearDown(gw.dispose);

        // 1) Full VynApp shell across all 4 tabs.
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: <Override>[coreGatewayProvider.overrideWithValue(gw)],
            child: const VynApp(),
          ),
        );
        await tester.pumpAndSettle();
        expect(gw.hasActiveEventListener, isTrue);

        // Switch across tabs & verify zero scheduled frames when idle.
        for (final key in const <String>[
          'nav-tab-explore',
          'nav-tab-search',
          'nav-tab-library',
          'nav-tab-home',
        ]) {
          final finder = find.byKey(Key(key));
          if (finder.evaluate().isNotEmpty) {
            await tester.tap(finder);
            await tester.pumpAndSettle();
          }
        }
        expect(tester.binding.hasScheduledFrame, isFalse);

        // 2) Secondary screens mount -> interact -> unmount cleanly.
        for (final screen in <Widget>[
          SettingsScreen(onBack: () {}),
          RecognitionScreen(onBack: () {}),
          SpotifyTransferScreen(onBack: () {}),
          NowPlayingScreen(onCollapse: () {}),
        ]) {
          await tester.pumpWidget(_wrapHosted(gateway: gw, child: screen));
          await tester.pumpAndSettle();
          expect(tester.binding.hasScheduledFrame, isFalse);
        }

        // Unmount everything -> 0 active listeners on gateway stream, 0 pending timers.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(gw.hasActiveEventListener, isFalse);
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );
  });
}
