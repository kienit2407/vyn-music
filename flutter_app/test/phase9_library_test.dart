import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/features/library/data/repositories/authorized_local_library_repository.dart';
import 'package:vyn_flutter/features/library/domain/entities/library_entities.dart';
import 'package:vyn_flutter/features/library/domain/services/playlist_codec.dart';
import 'package:vyn_flutter/features/library/presentation/providers/library_providers.dart';
import 'package:vyn_flutter/features/library/presentation/screens/library_screen.dart';

class _Phase9LibraryGateway implements CoreGateway {
  final StreamController<CoreDomainEvent> _controller =
      StreamController<CoreDomainEvent>.broadcast();
  final List<List<String>> playedTrackLists = [];
  int _rev = 1;

  void emitQueue(List<QueueItemEntity> items) {
    _rev++;
    _controller.add(
      QueueEvent(
        QueueEntity(
          revision: _rev,
          currentIndex: items.isEmpty ? null : 0,
          repeat: PlaybackRepeatMode.off,
          shuffled: false,
          items: items,
        ),
      ),
    );
  }

  void emitProgress(int positionMs) {
    _controller.add(
      ProgressEvent(
        revision: _rev,
        generation: _rev,
        positionMs: positionMs,
        durationMs: 214000,
        observedMonotonicMs: 1000 + positionMs,
      ),
    );
  }

  CommandAckEntity _ok() =>
      CommandAckEntity(status: CommandAckStatus.accepted, revision: _rev);

  @override
  Stream<CoreDomainEvent> watchEvents({int capacity = 64}) =>
      _controller.stream;

  @override
  Stream<CoreSnapshot> watch() => const Stream<CoreSnapshot>.empty();

  @override
  Future<SessionBootstrapEntity> initializeSession({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  }) async => const SessionBootstrapEntity(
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
    playedTrackLists.add(tracks.map((t) => t.id).toList());
    _rev++;
    _controller.add(
      PlaybackEvent(
        PlaybackEntity(
          revision: _rev,
          lifecycle: OwnerLifecycle.active,
          generation: _rev,
          trackEpoch: _rev,
          status: PlaybackStatus.playing,
          currentIndex: startIndex,
          currentTrack: tracks[startIndex],
          variant: MediaVariant.music,
          positionMs: 0,
          durationMs: (tracks[startIndex].durationSeconds ?? 200) * 1000,
          observedMonotonicMs: 1000,
          rate: 1.0,
          volume: 1.0,
          repeat: PlaybackRepeatMode.off,
          shuffled: false,
          abLoop: null,
          artworkRevision: _rev,
          artworkRef: null,
          uiAttached: true,
          lastError: null,
        ),
      ),
    );
    return _ok();
  }

  @override
  Future<CommandAckEntity> play({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async => _ok();

  @override
  Future<CommandAckEntity> pause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async => _ok();

  @override
  Future<CommandAckEntity> togglePlayPause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async => _ok();

  @override
  Future<CommandAckEntity> seek(
    int positionMs, {
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async => _ok();

  @override
  Future<CommandAckEntity> nextTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async => _ok();

  @override
  Future<CommandAckEntity> previousTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async => _ok();

  @override
  Future<CommandAckEntity> moveTrack({
    required int from,
    required int gap,
    int cmdId = 0,
    int? expectedRevision,
  }) async => _ok();

  @override
  Future<CommandAckEntity> removeTrack({
    required int index,
    int cmdId = 0,
    int? expectedRevision,
  }) async => _ok();

  @override
  Future<CommandAckEntity> setRepeat(
    PlaybackRepeatMode mode, {
    int cmdId = 0,
  }) async => _ok();

  @override
  Future<CommandAckEntity> setMobileShuffle(
    MobileShuffleMode mode, {
    required int seed,
    int cmdId = 0,
  }) async => _ok();

  @override
  Future<CommandAckEntity> sendLifecycle(
    AppLifecycleSignal signal, {
    int cmdId = 0,
  }) async => _ok();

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
  group('Phase 9 [40] Pure-Dart Domain & Playlist Codec', () {
    test(
      'distinguishes Download / Save to Playlist / Save Copy / Cached / Local Import honestly',
      () {
        const track = TrackEntity(id: 'vyn_local_01', title: 'Midnight Study');
        const metaOnly = LibrarySavedTrackEntity(
          track: track,
          scope: LibraryIdentityScope.deviceLocal,
          ownership: MediaOwnershipKind.metadataOnly,
          accentArgb: 0xFFFF3048,
          savedAtEpochMs: 1,
          fileVerified: true, // Even if set true, metadataOnly is NEVER offline!
        );
        const playlistRef = LibraryPlaylistEntryEntity(
          occurrenceId: 'occ_1',
          track: track,
          accentArgb: 0xFFFF3048,
          ownership: MediaOwnershipKind.savedToPlaylist,
          fileVerified: true,
        );
        const unverifiedDownload = LibrarySavedTrackEntity(
          track: track,
          scope: LibraryIdentityScope.deviceLocal,
          ownership: MediaOwnershipKind.downloadedOffline,
          accentArgb: 0xFFFF3048,
          savedAtEpochMs: 1,
          fileVerified: false,
        );
        const verifiedDownload = LibrarySavedTrackEntity(
          track: track,
          scope: LibraryIdentityScope.deviceLocal,
          ownership: MediaOwnershipKind.downloadedOffline,
          accentArgb: 0xFFFF3048,
          savedAtEpochMs: 1,
          fileVerified: true,
        );

        expect(metaOnly.isOfflinePlayable, isFalse);
        expect(playlistRef.isOfflinePlayable, isFalse);
        expect(unverifiedDownload.isOfflinePlayable, isFalse);
        expect(verifiedDownload.isOfflinePlayable, isTrue);
        expect(LibraryPodcastsPolicy.isPublicMobileTab, isFalse);
      },
    );

    test('round-trips M3U, CSV, and Apple XML cleanly without data loss', () {
      final snapshot = AuthorizedLocalLibraryRepository.buildDefaultSnapshot();
      final playlist = snapshot.devicePlaylists.first;

      for (final format in PlaylistExchangeFormat.values) {
        final exported = PlaylistCodec.exportPlaylist(
          playlist,
          format: format,
        );
        final imported = PlaylistCodec.importPlaylist(
          format: format,
          rawPayload: exported,
          fallbackTitle: playlist.title,
        );
        expect(imported.isSuccess, isTrue, reason: 'Failed for $format');
        expect(imported.tracks.length, playlist.entries.length);
        expect(imported.tracks.first.id, playlist.entries.first.track.id);
        expect(imported.tracks.first.title, playlist.entries.first.track.title);
      }
    });

    test(
      'rejects oversized, malformed, XXE, and unsafe-URI playlist payloads',
      () {
        // Oversized payload rejected.
        final huge = 'a' * (PlaylistCodec.maxInputBytes + 64);
        final hugeRes = PlaylistCodec.importPlaylist(
          format: PlaylistExchangeFormat.m3u,
          rawPayload: huge,
        );
        expect(hugeRes.isSuccess, isFalse);

        // XXE rejected in Apple XML.
        const xxeXml = '''
<?xml version="1.0"?>
<!DOCTYPE plist [ <!ENTITY xxe SYSTEM "file:///etc/passwd"> ]>
<plist version="1.0"><dict></dict></plist>
''';
        final xxeRes = PlaylistCodec.importPlaylist(
          format: PlaylistExchangeFormat.appleXml,
          rawPayload: xxeXml,
        );
        expect(xxeRes.isSuccess, isFalse);
        expect(xxeRes.errorMessage, contains('DOCTYPE/ENTITY'));

        // Unsafe schemes skipped in M3U while keeping valid vyn:// entries.
        const mixedM3u = '''
#EXTM3U
#PLAYLIST:Safe Mix
#EXTINF:120,Bad Actor - Exploit
javascript:alert(1)
#EXTINF:120,Path Traversal - Secret
file:///etc/passwd
#EXTINF:214,Vyn Studio Ensemble - Midnight Vinyl Study
vyn://track/vyn_local_01
''';
        final m3uRes = PlaylistCodec.importPlaylist(
          format: PlaylistExchangeFormat.m3u,
          rawPayload: mixedM3u,
        );
        expect(m3uRes.isSuccess, isTrue);
        expect(m3uRes.tracks.length, 1);
        expect(m3uRes.tracks.first.id, 'vyn_local_01');
        expect(m3uRes.skippedLines, 2);

        // Malformed CSV with unterminated quote rejected.
        const badCsv = 'title,artist\n"Unclosed,Artist\n';
        final csvRes = PlaylistCodec.importPlaylist(
          format: PlaylistExchangeFormat.csv,
          rawPayload: badCsv,
        );
        expect(csvRes.isSuccess, isFalse);

        // UTF-8 BOM handled cleanly in CSV & M3U.
        const bomCsv = '\uFEFFtitle,artist,duration_sec,track_id\nStudy,Vyn,200,vyn_local_01\n';
        final bomCsvRes = PlaylistCodec.importPlaylist(
          format: PlaylistExchangeFormat.csv,
          rawPayload: bomCsv,
        );
        expect(bomCsvRes.isSuccess, isTrue);
        expect(bomCsvRes.tracks.single.id, 'vyn_local_01');

        // Adversarial 300 KiB unclosed Apple XML completes linearly (no ReDoS).
        final evilXml =
            '<plist version="1.0"><dict>${'<key>1</key><dict>' * 14000}</dict></plist>';
        final sw = Stopwatch()..start();
        final evilRes = PlaylistCodec.importPlaylist(
          format: PlaylistExchangeFormat.appleXml,
          rawPayload: evilXml,
        );
        sw.stop();
        expect(evilRes.isSuccess, isFalse);
        expect(sw.elapsedMilliseconds, lessThan(500));
      },
    );
  });

  group('Phase 9 [40] LibraryScreen UI, Identity Isolation & Responsive QA', () {
    Future<void> tapVisible(WidgetTester tester, Finder finder) async {
      if (finder.evaluate().isEmpty) {
        final libScroll = find.byKey(const Key('library-scroll-view'));
        if (libScroll.evaluate().isNotEmpty) {
          final scrollable = find.descendant(
            of: libScroll,
            matching: find.byType(Scrollable),
          ).first;
          // Scroll up to top first, then scan down so lazy slivers materialize.
          for (var i = 0; i < 6 && finder.evaluate().isEmpty; i++) {
            await tester.drag(scrollable, const Offset(0, 300));
            await tester.pumpAndSettle();
          }
          for (var i = 0; i < 12 && finder.evaluate().isEmpty; i++) {
            await tester.drag(scrollable, const Offset(0, -250));
            await tester.pumpAndSettle();
          }
        }
      }
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'separates Device-local vs Account, requires explicit confirmation to promote, and never silently uploads',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final gateway = _Phase9LibraryGateway();
        addTearDown(gateway.dispose);

        final signedInSnapshot =
            AuthorizedLocalLibraryRepository.buildDefaultSnapshot(
              accountIdentity: const LibraryAccountIdentity(
                status: AccountSessionStatus.signedIn,
                displayName: 'Kien Studio',
                handle: '@kien',
                accountId: 'acc_01',
              ),
            );
        final repo = AuthorizedLocalLibraryRepository(
          initialSnapshot: signedInSnapshot,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreGatewayProvider.overrideWithValue(gateway),
              libraryRepositoryProvider.overrideWithValue(repo),
              libraryInitialSnapshotProvider.overrideWithValue(
                signedInSnapshot,
              ),
            ],
            child: const VynApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Navigate to Library tab.
        await tester.tap(find.byKey(const Key('nav-library')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tab-library')), findsOneWidget);

        // Device-local playlists visible; Account playlist NOT mixed in.
        expect(find.text('Midnight Focus'), findsOneWidget);
        expect(find.text('Cloud Studio Favorites'), findsNothing);

        // Switch to Account scope -> only Account playlist visible.
        await tester.tap(find.byKey(const Key('library-scope-account')));
        await tester.pumpAndSettle();
        expect(find.text('Cloud Studio Favorites'), findsOneWidget);
        expect(find.text('Midnight Focus'), findsNothing);

        // Switch back to Device scope and trigger Promote to Account -> confirmation required.
        await tester.tap(find.byKey(const Key('library-scope-device')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('library-promote-to-account-btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('library-confirmation-panel')),
          findsOneWidget,
        );

        // Confirm promotion -> Account now gets copy while device-local stays intact.
        await tapVisible(
          tester,
          find.byKey(const Key('library-confirm-promote-account')),
        );
        expect(find.text('Midnight Focus'), findsOneWidget);

        await tapVisible(
          tester,
          find.byKey(const Key('library-scope-account')),
        );
        expect(find.text('Midnight Focus'), findsOneWidget);
        expect(find.text('Cloud Studio Favorites'), findsOneWidget);
      },
    );

    testWidgets(
      'supports Create/Edit Playlist, Save Queue as Playlist, duplicate add confirm, multi-select Upload delete, and Import/Export',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final gateway = _Phase9LibraryGateway();
        addTearDown(gateway.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [coreGatewayProvider.overrideWithValue(gateway)],
            child: const VynApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Populate queue via Rust event.
        gateway.emitQueue(const [
          QueueItemEntity(
            index: 0,
            trackId: 'vyn_local_01',
            title: 'Midnight Vinyl Study',
          ),
          QueueItemEntity(
            index: 1,
            trackId: 'vyn_local_02',
            title: 'Mưa Đêm Phố Cổ Hà Nội (Bản Thu Mộc Phòng Thu)',
          ),
        ]);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('nav-library')));
        await tester.pumpAndSettle();

        // Signed-out Account state is honest.
        await tapVisible(tester, find.byKey(const Key('library-scope-account')));
        expect(
          find.byKey(const Key('library-account-signed-out')),
          findsOneWidget,
        );
        await tapVisible(
          tester,
          find.byKey(const Key('library-switch-to-device-cta')),
        );

        // Opening a Library playlist pushes PlaylistDetailScreen without 404.
        await tester.drag(
          find.byKey(const Key('library-scroll-view')),
          const Offset(0, -180),
        );
        await tester.pumpAndSettle();
        await tapVisible(tester, find.text('Midnight Focus'));
        expect(find.byKey(const Key('screen-playlist-detail')), findsOneWidget);
        expect(find.byKey(const Key('playlist-detail-not-found')), findsNothing);
        expect(find.text('Midnight Focus'), findsOneWidget);
        await tapVisible(tester, find.byKey(const Key('playlist-detail-back')));
        expect(find.byKey(const Key('tab-library')), findsOneWidget);

        // Save Queue as Playlist.
        await tapVisible(tester, find.byKey(const Key('library-save-queue-btn')));
        expect(find.text('Saved Queue (2)'), findsOneWidget);

        // Create custom playlist with title & cover label.
        await tapVisible(
          tester,
          find.byKey(const Key('library-new-playlist-btn')),
        );
        await tester.enterText(
          find.byKey(const Key('library-editor-title-input')),
          'Studio Vinyl Picks',
        );
        await tester.enterText(
          find.byKey(const Key('library-editor-cover-label-input')),
          'SV',
        );
        await tapVisible(tester, find.byKey(const Key('library-editor-save')));
        expect(find.text('Studio Vinyl Picks'), findsOneWidget);

        // Switch to Saved tab & trigger duplicate add confirmation into first playlist.
        await tapVisible(tester, find.byKey(const Key('library-tab-saved')));
        expect(find.text('Metadata only (not offline)'), findsWidgets);
        await tapVisible(
          tester,
          find.byKey(const Key('library-add-pl-btn-vyn_local_01')),
        );
        // First device playlist is "Studio Vinyl Picks" (empty) -> adds once cleanly.
        // Add same track again -> triggers ConfirmAddDuplicates.
        await tapVisible(
          tester,
          find.byKey(const Key('library-add-pl-btn-vyn_local_01')),
        );
        expect(
          find.byKey(const Key('library-confirm-skip-duplicates')),
          findsOneWidget,
        );
        await tapVisible(
          tester,
          find.byKey(const Key('library-confirm-skip-duplicates')),
        );

        // Uploads multi-select delete with confirmation.
        await tapVisible(tester, find.byKey(const Key('library-tab-uploads')));
        await tapVisible(
          tester,
          find.byKey(const Key('library-uploads-select-toggle')),
        );
        await tapVisible(
          tester,
          find.byKey(const Key('library-upload-row-upl_demo_01')),
        );
        await tapVisible(
          tester,
          find.byKey(const Key('library-uploads-delete-selected')),
        );
        expect(
          find.byKey(const Key('library-confirm-delete-uploads')),
          findsOneWidget,
        );
        await tapVisible(
          tester,
          find.byKey(const Key('library-confirm-delete-uploads')),
        );
        expect(
          find.byKey(const Key('library-upload-row-upl_demo_01')),
          findsNothing,
        );

        // Import M3U payload via Import/Export panel -> does NOT auto-play.
        await tapVisible(
          tester,
          find.byKey(const Key('library-import-export-btn')),
        );
        await tester.ensureVisible(
          find.byKey(const Key('library-import-payload-input')),
        );
        await tester.enterText(
          find.byKey(const Key('library-import-payload-input')),
          '#EXTM3U\n#PLAYLIST:Imported Acoustic\n#EXTINF:214,Vyn - Study\nvyn://track/vyn_local_01\n',
        );
        await tapVisible(
          tester,
          find.byKey(const Key('library-import-submit-btn')),
        );
        expect(find.byKey(const Key('library-import-summary')), findsOneWidget);
        expect(gateway.playedTrackLists, isEmpty);
      },
    );

    testWidgets(
      'zero LibraryScreen rebuilds under 10 Hz ProgressEvent stream ticks',
      (tester) async {
        final gateway = _Phase9LibraryGateway();
        addTearDown(gateway.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [coreGatewayProvider.overrideWithValue(gateway)],
            child: const VynApp(),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('nav-library')));
        await tester.pumpAndSettle();

        var libraryRebuilds = 0;
        final prevHook = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
          if (element.widget is LibraryScreen) {
            libraryRebuilds++;
          }
          prevHook?.call(element, builtOnce);
        };
        addTearDown(() => debugOnRebuildDirtyWidget = prevHook);

        for (var i = 1; i <= 20; i++) {
          gateway.emitProgress(i * 100);
          await tester.pump(const Duration(milliseconds: 100));
        }

        expect(libraryRebuilds, 0);
      },
    );

    testWidgets(
      'responsive, High Contrast, RTL, Reduce Motion, and foldable hinge matrix has zero overflow',
      (tester) async {
        final configs = <({
          String label,
          Size size,
          double textScale,
          bool highContrast,
          bool reducedMotion,
          TextDirection direction,
          List<DisplayFeature> features,
        })>[
          (
            label: '320x568 @2.0x HighContrast',
            size: const Size(320, 568),
            textScale: 2.0,
            highContrast: true,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [],
          ),
          (
            label: '390x844 RTL ReduceMotion',
            size: const Size(390, 844),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: true,
            direction: TextDirection.rtl,
            features: const [],
          ),
          (
            label: '744x1133 Tablet',
            size: const Size(744, 1133),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [],
          ),
          (
            label: '1366x1024 xLarge',
            size: const Size(1366, 1024),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [],
          ),
          (
            label: 'Foldable asymmetric vertical hinge',
            size: const Size(840, 900),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [
              DisplayFeature(
                bounds: Rect.fromLTWH(280, 0, 24, 900),
                type: DisplayFeatureType.hinge,
                state: DisplayFeatureState.postureFlat,
              ),
            ],
          ),
        ];

        for (final cfg in configs) {
          final gateway = _Phase9LibraryGateway();
          final router = createAppRouter(initialLocation: AppRoutes.library);
          tester.view.physicalSize = cfg.size;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                coreGatewayProvider.overrideWithValue(gateway),
                appRouterProvider.overrideWithValue(router),
              ],
              child: MediaQuery(
                data: MediaQueryData(
                  size: cfg.size,
                  textScaler: TextScaler.linear(cfg.textScale),
                  highContrast: cfg.highContrast,
                  disableAnimations: cfg.reducedMotion,
                  displayFeatures: cfg.features,
                ),
                child: Directionality(
                  textDirection: cfg.direction,
                  child: const VynApp(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow/exception on ${cfg.label}',
          );
          expect(find.byKey(const Key('tab-library')), findsOneWidget);
          if (cfg.features.isNotEmpty) {
            expect(find.byKey(const Key('vyn-hinge-spacer')), findsOneWidget);
            expect(find.byKey(const Key('library-hinge-spacer')), findsNothing);
          }

          router.dispose();
          await gateway.dispose();
        }
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
      },
    );
  });

}
