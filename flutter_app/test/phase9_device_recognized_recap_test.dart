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
import 'package:vyn_flutter/features/library/domain/entities/device_library_entities.dart';
import 'package:vyn_flutter/features/library/domain/entities/library_entities.dart';
import 'package:vyn_flutter/features/library/presentation/controllers/device_library_controller.dart';
import 'package:vyn_flutter/features/library/presentation/providers/device_library_providers.dart';
import 'package:vyn_flutter/features/library/presentation/providers/library_providers.dart';
import 'package:vyn_flutter/features/library/presentation/screens/local_library_screen.dart';
import 'package:vyn_flutter/features/library/presentation/screens/recap_screen.dart';
import 'package:vyn_flutter/features/library/presentation/screens/recognized_history_screen.dart';

class _Phase9DeviceGateway implements CoreGateway {
  final StreamController<CoreDomainEvent> _controller =
      StreamController<CoreDomainEvent>.broadcast();
  final List<List<String>> playedTrackIds = [];
  final int _rev = 1;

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
    playedTrackIds.add(tracks.map((t) => t.id).toList());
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
  group('Phase 9 [42] Pure-Dart Local Library, Recognized & Recap Logic', () {
    test(
      'local import deduplicates by fingerprint/path, rejects missing/unsupported, and blocks playback on missing files',
      () {
        final ctrl = DeviceLibraryController();
        final initialCount = ctrl.state.localFiles.length;
        final candidate =
            DeviceLibraryController.buildSampleAuthorizedCandidate();

        // First import adds once.
        final first = ctrl.importAuthorizedFiles([candidate]);
        expect(first.importedCount, 1);
        expect(first.duplicateCount, 0);
        expect(ctrl.state.localFiles.length, initialCount + 1);

        // Re-importing same candidate (or case/backslash path variant / same fingerprint
        // at different path) is NOT double-counted.
        final dup = ctrl.importAuthorizedFiles([
          candidate,
          LocalImportCandidateEntity(
            filePath: r'\MUSIC\VynStudio\velvet_rain_on_cedar.flac',
            contentFingerprint: 'sha256:different_fp_same_path',
            track: candidate.track,
            sizeBytes: candidate.sizeBytes,
            formatLabel: candidate.formatLabel,
            accentArgb: candidate.accentArgb,
          ),
          LocalImportCandidateEntity(
            filePath: '/Music/OtherFolder/renamed_copy.flac',
            contentFingerprint: candidate.contentFingerprint.toUpperCase(),
            track: candidate.track,
            sizeBytes: candidate.sizeBytes,
            formatLabel: candidate.formatLabel,
            accentArgb: candidate.accentArgb,
          ),
        ]);
        expect(dup.importedCount, 0);
        expect(dup.duplicateCount, 3);
        expect(ctrl.state.localFiles.length, initialCount + 1);

        // Missing or unauthorized candidates are rejected.
        final bad = ctrl.importAuthorizedFiles([
          const LocalImportCandidateEntity(
            filePath: '/Music/missing.flac',
            contentFingerprint: 'sha256:missing',
            track: TrackEntity(id: 'bad_1', title: 'Missing'),
            sizeBytes: 1000,
            formatLabel: 'FLAC',
            accentArgb: 0xFFFF3048,
            fileExists: false,
          ),
        ]);
        expect(bad.rejectedCount, 1);

        // Marking an existing file missing prevents playback with truthful error.
        ctrl.markFileMissing('loc_imp_01');
        final playResult = ctrl.resolveForOfflinePlayback('loc_imp_01');
        expect(playResult, isNull);
        expect(ctrl.state.errorMessage, contains('Missing file'));
      },
    );

    test(
      'Recognized History is strictly empty by default and only stores real recognition results',
      () {
        final ctrl = DeviceLibraryController();
        expect(ctrl.state.recognizedHistory, isEmpty);

        // Rejects invalid/zero-confidence fabricated result.
        final rejected = ctrl.recordRealRecognitionResult(
          const RecognizedTrackEntity(
            id: 'rec_bad',
            track: TrackEntity(id: 'x', title: ''),
            recognizedAtEpochMs: 1,
            confidencePercent: 0,
            sourceLabel: 'Mic',
            accentArgb: 0xFFFF3048,
          ),
        );
        expect(rejected, isFalse);
        expect(ctrl.state.recognizedHistory, isEmpty);

        // Stores valid real recognition result.
        final saved = ctrl.recordRealRecognitionResult(
          const RecognizedTrackEntity(
            id: 'rec_real_1',
            track: TrackEntity(
              id: 'vyn_local_02',
              title: 'Mưa Đêm Phố Cổ Hà Nội (Bản Thu Mộc Phòng Thu)',
              artists: [ArtistLinkEntity(name: 'Lan Anh Acoustic')],
            ),
            recognizedAtEpochMs: 1735660000000,
            confidencePercent: 96,
            sourceLabel: 'On-device microphone',
            accentArgb: 0xFF38BDF8,
          ),
        );
        expect(saved, isTrue);
        expect(ctrl.state.recognizedHistory.length, 1);
      },
    );

    test(
      'Listening Recap aggregates real history accurately and exports Vyn-token SVG without external URLs',
      () {
        // Empty history produces honest empty recap.
        final emptyRecap = ListeningRecapCalculator.compute(const []);
        expect(emptyRecap.hasData, isFalse);
        expect(emptyRecap.totalPlayCount, 0);

        final snapshot = AuthorizedLocalLibraryRepository.buildDefaultSnapshot();
        final recap = ListeningRecapCalculator.compute(snapshot.history);
        expect(recap.hasData, isTrue);
        expect(recap.totalPlayCount, 14 + 9 + 6 + 4);
        expect(recap.uniqueTracksCount, 4);
        expect(recap.topSongs.first.track.id, 'vyn_local_01');
        expect(recap.topSongs.first.playCount, 14);
        expect(recap.topArtists.first.artistName, 'Vyn Studio Ensemble');

        final payload = ListeningRecapCalculator.buildExportPayload(
          recap,
          backgroundArgb: 0xFF0C0A0E,
          surfaceArgb: 0xFF231F28,
          textArgb: 0xFFF2F0F5,
          accentArgb: 0xFFFF3048,
          generatedAtEpochMs: 1735660000000,
        );
        expect(payload.summaryText, contains('33 plays'));
        expect(payload.vynCardSvg, contains('<svg'));
        expect(payload.vynCardSvg, contains('#FF3048'));
        expect(payload.vynCardSvg, isNot(contains('<image')));
        expect(payload.vynCardSvg, isNot(contains('href=')));
        final svgWithoutXmlns = payload.vynCardSvg.replaceAll(
          'xmlns="http://www.w3.org/2000/svg"',
          '',
        );
        expect(svgWithoutXmlns, isNot(contains('http://')));
        expect(svgWithoutXmlns, isNot(contains('https://')));

        // XML entity escaping for special characters & whitespace-only artist fallback.
        final specialRecap = ListeningRecapCalculator.compute([
          const LibraryHistoryEntryEntity(
            track: TrackEntity(
              id: 't_xml',
              title: 'Rock & Roll <Live> "2026" \'Cut\'',
              artists: [ArtistLinkEntity(name: '   ')],
              durationSeconds: 180,
            ),
            playCount: 2,
            lastPlayedEpochMs: 1,
            totalListenedSeconds: 360,
            accentArgb: 0xFFFF3048,
          ),
        ]);
        expect(specialRecap.topArtists.single.artistName, 'Unknown Artist');
        final escapedSvg = ListeningRecapCalculator.buildExportPayload(
          specialRecap,
          backgroundArgb: 0xFF0C0A0E,
          surfaceArgb: 0xFF231F28,
          textArgb: 0xFFF2F0F5,
          accentArgb: 0xFFFF3048,
          generatedAtEpochMs: 1,
        ).vynCardSvg;
        expect(
          escapedSvg,
          contains('Rock &amp; Roll &lt;Live&gt; &quot;2026&quot; &apos;Cut&apos;'),
        );
      },
    );

    test('normalizes vyn:// deep links for all Phase 9 Library sub-routes', () {
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://library/downloads')),
        AppRoutes.libraryDownloads,
      );
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://library/cached')),
        AppRoutes.libraryCached,
      );
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://library/local')),
        AppRoutes.libraryLocal,
      );
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://library/recognized')),
        AppRoutes.libraryRecognized,
      );
      expect(
        AppRoutes.normalizeDeepLink(Uri.parse('vyn://library/recap')),
        AppRoutes.libraryRecap,
      );
    });
  });

  group('Phase 9 [42] Local, Recognized, Recap UI, 10 Hz Isolation & Full Responsive QA', () {
    testWidgets(
      'Local Library plays valid file via single Rust owner, blocks missing file, and cold-start Back returns safely to /library',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final gateway = _Phase9DeviceGateway();
        addTearDown(gateway.dispose);
        final ctrl = DeviceLibraryController();
        ctrl.markFileMissing('loc_imp_02');
        final router = createAppRouter(initialLocation: AppRoutes.libraryLocal);
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              coreGatewayProvider.overrideWithValue(gateway),
              appRouterProvider.overrideWithValue(router),
              deviceLibraryControllerProvider.overrideWith((_) => ctrl),
            ],
            child: const VynApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('screen-local-library')), findsOneWidget);

        // Playing missing file reports error and does NOT call playTracks.
        await tester.ensureVisible(
          find.byKey(const Key('local-file-play-loc_imp_02')),
        );
        await tester.tap(find.byKey(const Key('local-file-play-loc_imp_02')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('local-error-banner')), findsOneWidget);
        expect(gateway.playedTrackIds, isEmpty);

        // Playing ready file routes to single Rust playback owner.
        await tester.ensureVisible(
          find.byKey(const Key('local-file-play-loc_imp_01')),
        );
        await tester.tap(find.byKey(const Key('local-file-play-loc_imp_01')));
        await tester.pumpAndSettle();
        expect(gateway.playedTrackIds.single, ['vyn_local_01']);

        // Import twice -> second import skips duplicate.
        await tester.ensureVisible(find.byKey(const Key('local-import-btn')));
        await tester.tap(find.byKey(const Key('local-import-btn')));
        await tester.pumpAndSettle();
        expect(ctrl.state.localFiles.length, 3);
        await tester.tap(find.byKey(const Key('local-import-btn')));
        await tester.pumpAndSettle();
        expect(ctrl.state.localFiles.length, 3);

        // Cold-start Back lands cleanly on /library.
        await tester.tap(find.byKey(const Key('local-library-back-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tab-library')), findsOneWidget);
      },
    );

    testWidgets(
      'Recognized History starts honestly empty, renders real results at 320x568 @2.0x HC with zero overflow, and Close is tappable',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final gateway = _Phase9DeviceGateway();
        addTearDown(gateway.dispose);
        final ctrl = DeviceLibraryController();
        final router = createAppRouter(
          initialLocation: AppRoutes.libraryRecognized,
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              coreGatewayProvider.overrideWithValue(gateway),
              appRouterProvider.overrideWithValue(router),
              deviceLibraryControllerProvider.overrideWith((_) => ctrl),
            ],
            child: const MediaQuery(
              data: MediaQueryData(
                size: Size(320, 568),
                textScaler: TextScaler.linear(2.0),
                highContrast: true,
              ),
              child: VynApp(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Empty by default (zero fake data).
        expect(find.byKey(const Key('recognized-empty-state')), findsOneWidget);

        // Record real result with long Vietnamese title -> zero overflow at 320px @ 2.0x HC.
        ctrl.recordRealRecognitionResult(
          const RecognizedTrackEntity(
            id: 'rec_vn_01',
            track: TrackEntity(
              id: 'vyn_local_02',
              title:
                  'Mưa Đêm Phố Cổ Hà Nội (Bản Thu Mộc Phòng Thu Đặc Biệt 2026)',
              artists: [ArtistLinkEntity(name: 'Lan Anh Acoustic Quartet')],
            ),
            recognizedAtEpochMs: 1735660000000,
            confidencePercent: 98,
            sourceLabel: 'Microphone',
            accentArgb: 0xFF38BDF8,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('recognized-row-rec_vn_01')), findsOneWidget);

        // Close button remains tappable and returns safely to /library.
        await tester.tap(find.byKey(const Key('recognized-close-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tab-library')), findsOneWidget);
      },
    );

    testWidgets(
      'Recap shows real stats, exports Vyn SVG card, and shows empty state when history is empty',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final gateway = _Phase9DeviceGateway();
        addTearDown(gateway.dispose);
        final router = createAppRouter(initialLocation: AppRoutes.libraryRecap);
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              coreGatewayProvider.overrideWithValue(gateway),
              appRouterProvider.overrideWithValue(router),
            ],
            child: const VynApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('recap-preview-card')), findsOneWidget);
        expect(
          find.byKey(const Key('recap-top-song-vyn_local_01')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('recap-export-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('recap-exported-payload')), findsOneWidget);

        // Empty history renders honest empty recap state.
        final emptySnapshot = AuthorizedLocalLibraryRepository.buildDefaultSnapshot()
            .copyWith(history: const []);
        final emptyRouter = createAppRouter(
          initialLocation: AppRoutes.libraryRecap,
        );
        addTearDown(emptyRouter.dispose);
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              coreGatewayProvider.overrideWithValue(gateway),
              appRouterProvider.overrideWithValue(emptyRouter),
              libraryInitialSnapshotProvider.overrideWithValue(emptySnapshot),
              libraryRepositoryProvider.overrideWithValue(
                AuthorizedLocalLibraryRepository(
                  initialSnapshot: emptySnapshot,
                ),
              ),
            ],
            child: const VynApp(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('recap-empty-state')), findsOneWidget);
      },
    );

    testWidgets(
      'zero rebuilds on LocalLibraryScreen, RecognizedHistoryScreen, and RecapScreen under 10 Hz ProgressEvent ticks',
      (tester) async {
        for (final route in [
          AppRoutes.libraryLocal,
          AppRoutes.libraryRecognized,
          AppRoutes.libraryRecap,
        ]) {
          final gateway = _Phase9DeviceGateway();
          final router = createAppRouter(initialLocation: route);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                coreGatewayProvider.overrideWithValue(gateway),
                appRouterProvider.overrideWithValue(router),
              ],
              child: const VynApp(),
            ),
          );
          await tester.pumpAndSettle();

          var rebuilds = 0;
          final prevHook = debugOnRebuildDirtyWidget;
          debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
            if (element.widget is LocalLibraryScreen ||
                element.widget is RecognizedHistoryScreen ||
                element.widget is RecapScreen) {
              rebuilds++;
            }
            prevHook?.call(element, builtOnce);
          };

          for (var i = 1; i <= 20; i++) {
            gateway.emitProgress(i * 100);
            await tester.pump(const Duration(milliseconds: 100));
          }

          debugOnRebuildDirtyWidget = prevHook;
          expect(rebuilds, 0, reason: 'Unexpected rebuild on $route');

          router.dispose();
          await gateway.dispose();
        }
      },
    );

    testWidgets(
      'full responsive, High Contrast, RTL, Reduce Motion, and foldable vertical hinge matrix on Local, Recognized & Recap has zero overflow',
      (tester) async {
        final configs = <({
          String label,
          String route,
          Key? hingeSpacerKey,
          Size size,
          double textScale,
          bool highContrast,
          bool reducedMotion,
          TextDirection direction,
          List<DisplayFeature> features,
        })>[
          (
            label: 'Local 320x568 @2.0x HC',
            route: AppRoutes.libraryLocal,
            hingeSpacerKey: null,
            size: const Size(320, 568),
            textScale: 2.0,
            highContrast: true,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [],
          ),
          (
            label: 'Recap 320x568 @2.0x HC',
            route: AppRoutes.libraryRecap,
            hingeSpacerKey: null,
            size: const Size(320, 568),
            textScale: 2.0,
            highContrast: true,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [],
          ),
          (
            label: 'Recognized 390x844 RTL ReduceMotion',
            route: AppRoutes.libraryRecognized,
            hingeSpacerKey: null,
            size: const Size(390, 844),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: true,
            direction: TextDirection.rtl,
            features: const [],
          ),
          (
            label: 'Recap 744x1133 Tablet',
            route: AppRoutes.libraryRecap,
            hingeSpacerKey: null,
            size: const Size(744, 1133),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [],
          ),
          (
            label: 'Local 1366x1024 xLarge',
            route: AppRoutes.libraryLocal,
            hingeSpacerKey: null,
            size: const Size(1366, 1024),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [],
          ),
          (
            label: 'Local Foldable vertical hinge',
            route: AppRoutes.libraryLocal,
            hingeSpacerKey: const Key('local-library-hinge-spacer'),
            size: const Size(840, 900),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [
              DisplayFeature(
                bounds: Rect.fromLTWH(408, 0, 24, 900),
                type: DisplayFeatureType.hinge,
                state: DisplayFeatureState.postureFlat,
              ),
            ],
          ),
          (
            label: 'Recognized Foldable vertical hinge',
            route: AppRoutes.libraryRecognized,
            hingeSpacerKey: const Key('recognized-hinge-spacer'),
            size: const Size(840, 900),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [
              DisplayFeature(
                bounds: Rect.fromLTWH(408, 0, 24, 900),
                type: DisplayFeatureType.hinge,
                state: DisplayFeatureState.postureFlat,
              ),
            ],
          ),
          (
            label: 'Recap Foldable vertical hinge',
            route: AppRoutes.libraryRecap,
            hingeSpacerKey: const Key('recap-hinge-spacer'),
            size: const Size(840, 900),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [
              DisplayFeature(
                bounds: Rect.fromLTWH(408, 0, 24, 900),
                type: DisplayFeatureType.hinge,
                state: DisplayFeatureState.postureFlat,
              ),
            ],
          ),
        ];

        for (final cfg in configs) {
          final gateway = _Phase9DeviceGateway();
          final router = createAppRouter(initialLocation: cfg.route);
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
          if (cfg.hingeSpacerKey != null) {
            expect(find.byKey(cfg.hingeSpacerKey!), findsOneWidget);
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
