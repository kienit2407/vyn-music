import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/features/downloads/data/repositories/authorized_local_downloads_repository.dart';
import 'package:vyn_flutter/features/downloads/domain/entities/download_entities.dart';
import 'package:vyn_flutter/features/downloads/presentation/controllers/downloads_controller.dart';
import 'package:vyn_flutter/features/downloads/presentation/screens/cached_library_screen.dart';
import 'package:vyn_flutter/features/downloads/presentation/screens/downloads_screen.dart';

class _Phase9DownloadsGateway implements CoreGateway {
  final StreamController<CoreDomainEvent> _controller =
      StreamController<CoreDomainEvent>.broadcast();
  final List<List<String>> playedTracks = [];
  final int _rev = 1;

  void emitProgress(int positionMs) {
    _controller.add(
      ProgressEvent(
        revision: _rev,
        generation: _rev,
        positionMs: positionMs,
        durationMs: 200000,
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
    playedTracks.add(tracks.map((t) => t.id).toList());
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
  group('Phase 9 [41] Pure-Dart Downloads Queue, Smart Downloads & Cache Isolation', () {
    test(
      'partial-error isolation: failure on track #2 does NOT halt tracks #1 and #3, and Retry recovers #2',
      () async {
        var shouldFailTrack2 = true;
        const vault = StorageVaultSnapshotEntity(
          downloads: [
            DownloadItemEntity(
              id: 'dl_1',
              track: TrackEntity(id: 't1', title: 'Track One'),
              status: DownloadTaskStatus.queued,
              progress: 0.0,
              bytesDownloaded: 0,
              totalBytes: 4000000,
              accentArgb: 0xFFFF3048,
            ),
            DownloadItemEntity(
              id: 'dl_2',
              track: TrackEntity(id: 't2', title: 'Track Two'),
              status: DownloadTaskStatus.queued,
              progress: 0.0,
              bytesDownloaded: 0,
              totalBytes: 5000000,
              accentArgb: 0xFF38BDF8,
            ),
            DownloadItemEntity(
              id: 'dl_3',
              track: TrackEntity(id: 't3', title: 'Track Three'),
              status: DownloadTaskStatus.queued,
              progress: 0.0,
              bytesDownloaded: 0,
              totalBytes: 6000000,
              accentArgb: 0xFF34D399,
            ),
          ],
          cachedEntries: [],
          protectedLocalImportIds: {'loc_1'},
          smartConfig: SmartDownloadsConfigEntity(),
        );

        final repo = AuthorizedLocalDownloadsRepository(
          initialVault: vault,
          executor: (item, onProgress) async {
            if (item.id == 'dl_2' && shouldFailTrack2) {
              throw StateError('Transient network reset on Track Two');
            }
            onProgress(0.5, item.totalBytes ~/ 2);
            onProgress(1.0, item.totalBytes);
          },
        );
        final controller = DownloadsController(
          repository: repo,
          initialVault: vault,
        );

        final summary = await controller.processQueue();
        expect(summary.completed, 2);
        expect(summary.failed, 1);

        final afterFirst = controller.state.vault.downloads;
        expect(afterFirst[0].status, DownloadTaskStatus.completed);
        expect(afterFirst[1].status, DownloadTaskStatus.failed);
        expect(afterFirst[1].errorMessage, contains('Transient network reset'));
        expect(afterFirst[2].status, DownloadTaskStatus.completed);

        // Retry only the failed item -> recovers cleanly.
        shouldFailTrack2 = false;
        final retried = await controller.retryItem('dl_2');
        expect(retried, isTrue);
        expect(
          controller.state.vault.downloads[1].status,
          DownloadTaskStatus.completed,
        );
        expect(controller.state.vault.downloads[1].isOfflineReady, isTrue);
      },
    );

    test(
      'Smart Downloads is OFF by default, honors Wi-Fi only & lyrics TTL when opted in, and refuses unauthorized sources',
      () async {
        final vault = AuthorizedLocalDownloadsRepository.buildDefaultVault();
        expect(vault.smartConfig.enabled, isFalse);

        final repo = AuthorizedLocalDownloadsRepository(initialVault: vault);
        final controller = DownloadsController(
          repository: repo,
          initialVault: vault,
          nowEpochMs: () => 1700000000000,
        );

        // Refuses unauthorized source.
        final rejected = await controller.enqueueDownload(
          track: const TrackEntity(id: 'unauth_01', title: 'Locked Stream'),
          authorization: DownloadAuthorizationStatus.unauthorizedSource,
        );
        expect(rejected, isFalse);
        expect(controller.state.errorMessage, contains('authorized'));

        // Smart Downloads does nothing while OFF.
        final queuedWhileOff = await controller.enqueueSmartDownloadsForLiked([
          const TrackEntity(id: 't_liked', title: 'Liked Track'),
        ]);
        expect(queuedWhileOff, 0);

        // Opt in with Wi-Fi only + Auto-download liked + Auto-save lyrics TTL 14d.
        await controller.updateSmartConfig(
          const SmartDownloadsConfigEntity(
            enabled: true,
            wifiOnly: true,
            autoDownloadLikedTracks: true,
            autoSaveLyrics: true,
            lyricsTtlDays: 14,
            storageCapMb: 512,
          ),
        );

        // Cellular network blocks Wi-Fi-only Smart Downloads.
        controller.setNetworkOnWifi(false);
        final blockedOnCell = await controller.enqueueSmartDownloadsForLiked([
          const TrackEntity(id: 't_liked', title: 'Liked Track'),
        ]);
        expect(blockedOnCell, 0);

        // Switch back to Wi-Fi -> queues and saves lyrics with 14-day TTL.
        controller.setNetworkOnWifi(true);
        final queuedOnWifi = await controller.enqueueSmartDownloadsForLiked([
          const TrackEntity(id: 't_liked', title: 'Liked Track'),
        ]);
        expect(queuedOnWifi, 1);

        await controller.processQueue();
        final completedLiked = controller.state.vault.downloads.firstWhere(
          (d) => d.track.id == 't_liked',
        );
        expect(completedLiked.status, DownloadTaskStatus.completed);
        expect(completedLiked.lyricsSaved, isTrue);
        expect(
          completedLiked.lyricsExpiresAtEpochMs,
          1700000000000 + 14 * 86400000,
        );
        expect(completedLiked.hasValidOfflineLyrics(1700000000000), isTrue);

        // Lyrics TTL expiry check + purge.
        final expiredClock = 1700000000000 + 15 * 86400000;
        final expiredCtrl = DownloadsController(
          repository: repo,
          initialVault: controller.state.vault,
          nowEpochMs: () => expiredClock,
        );
        expect(completedLiked.isLyricsExpired(expiredClock), isTrue);
        final purged = await expiredCtrl.purgeExpiredLyrics();
        expect(purged, greaterThanOrEqualTo(1));
        final afterPurge = expiredCtrl.state.vault.downloads.firstWhere(
          (d) => d.track.id == 't_liked',
        );
        expect(afterPurge.lyricsSaved, isFalse);

        // Disabling Smart Downloads blocks already-queued smart items in processQueue & retry.
        await controller.enqueueDownload(
          track: const TrackEntity(id: 't_smart_gate', title: 'Smart Gated'),
          fromSmartDownload: true,
        );
        await controller.updateSmartConfig(
          controller.state.vault.smartConfig.copyWith(enabled: false),
        );
        final gatedResult = await controller.processQueue();
        expect(gatedResult.skipped, greaterThanOrEqualTo(1));
        final pausedSmart = controller.state.vault.downloads.firstWhere(
          (d) => d.track.id == 't_smart_gate',
        );
        expect(pausedSmart.status, DownloadTaskStatus.paused);
      },
    );

    test(
      'pausing an active download mid-transfer is counted as interrupted/skipped, NEVER as a failure',
      () async {
        final gate = Completer<void>();
        const vault = StorageVaultSnapshotEntity(
          downloads: [
            DownloadItemEntity(
              id: 'dl_mid',
              track: TrackEntity(id: 't_mid', title: 'Mid Pause Track'),
              status: DownloadTaskStatus.queued,
              progress: 0.0,
              bytesDownloaded: 0,
              totalBytes: 4000000,
              accentArgb: 0xFFFF3048,
            ),
          ],
          cachedEntries: [],
          protectedLocalImportIds: {'loc_1'},
          smartConfig: SmartDownloadsConfigEntity(),
        );
        late DownloadsController ctrl;
        final repo = AuthorizedLocalDownloadsRepository(
          initialVault: vault,
          executor: (item, onProgress) async {
            onProgress(0.3, 1200000);
            await ctrl.pauseItem(item.id);
            await gate.future;
          },
        );
        ctrl = DownloadsController(repository: repo, initialVault: vault);
        final fut = ctrl.processQueue();
        await Future<void>.delayed(Duration.zero);
        gate.complete();
        final summary = await fut;
        expect(summary.failed, 0);
        expect(summary.skipped, 1);
        expect(ctrl.state.errorMessage, isNull);
        expect(
          ctrl.state.vault.downloads.single.status,
          DownloadTaskStatus.paused,
        );
      },
    );

    test(
      'ConfirmClearCache clears ONLY cachedEntries and NEVER deletes Downloads or Local Imports',
      () async {
        final vault = AuthorizedLocalDownloadsRepository.buildDefaultVault();
        final initialDownloads = List<DownloadItemEntity>.from(vault.downloads);
        final initialImports = Set<String>.from(vault.protectedLocalImportIds);
        expect(vault.cachedEntries, isNotEmpty);

        final repo = AuthorizedLocalDownloadsRepository(initialVault: vault);
        final controller = DownloadsController(
          repository: repo,
          initialVault: vault,
        );

        // Calling confirmClearCache without opening confirmation is a safe no-op.
        expect(await controller.confirmClearCache(), 0);
        expect(controller.state.vault.cachedEntries, isNotEmpty);

        controller.requestClearCache();
        expect(controller.state.confirmClearCacheOpen, isTrue);
        final freed = await controller.confirmClearCache();
        expect(freed, greaterThan(0));

        expect(controller.state.vault.cachedEntries, isEmpty);
        expect(controller.state.vault.downloads, initialDownloads);
        expect(controller.state.vault.protectedLocalImportIds, initialImports);
      },
    );
  });

  group('Phase 9 [41] Downloads & Cached Library UI, 10 Hz Isolation & Responsive QA', () {
    testWidgets(
      'navigates /library/downloads -> Pause/Resume/Cancel/Delete, Smart settings, and /library/cached ConfirmClearCache',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final gateway = _Phase9DownloadsGateway();
        addTearDown(gateway.dispose);
        final router = createAppRouter(
          initialLocation: AppRoutes.libraryDownloads,
        );
        addTearDown(router.dispose);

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

        expect(find.byKey(const Key('screen-downloads')), findsOneWidget);

        // Play completed offline download via single Rust owner.
        await tester.tap(
          find.byKey(const Key('download-play-dl_vyn_local_03')),
        );
        await tester.pumpAndSettle();
        expect(gateway.playedTracks.last, ['vyn_local_03']);

        // Pause queued item -> Resume -> Cancel -> Retry -> Delete.
        await tester.ensureVisible(
          find.byKey(const Key('download-pause-dl_vyn_local_01')),
        );
        await tester.tap(
          find.byKey(const Key('download-pause-dl_vyn_local_01')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('download-resume-dl_vyn_local_01')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('download-resume-dl_vyn_local_01')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('download-cancel-dl_vyn_local_01')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('download-retry-dl_vyn_local_01')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('download-retry-dl_vyn_local_01')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('download-play-dl_vyn_local_01')),
          findsOneWidget,
        );
        await tester.ensureVisible(
          find.byKey(const Key('download-delete-dl_vyn_local_01')),
        );
        await tester.tap(
          find.byKey(const Key('download-delete-dl_vyn_local_01')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('download-card-dl_vyn_local_01')),
          findsNothing,
        );

        // Switch to Smart Downloads tab -> OFF by default -> opt in.
        await tester.ensureVisible(
          find.byKey(const Key('downloads-tab-smart')),
        );
        await tester.tap(find.byKey(const Key('downloads-tab-smart')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('downloads-smart-settings-panel')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('smart-toggle-enabled')));
        await tester.pumpAndSettle();
        expect(find.text('Smart · On'), findsOneWidget);

        // Navigate to Cached Library -> ConfirmClearCache -> clears cache only.
        await tester.ensureVisible(
          find.byKey(const Key('downloads-open-cached-btn')),
        );
        await tester.tap(find.byKey(const Key('downloads-open-cached-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('screen-cached-library')), findsOneWidget);
        expect(find.byKey(const Key('cached-row-cache_vyn_local_04')), findsOneWidget);

        await tester.tap(find.byKey(const Key('cached-clear-request-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('cached-confirm-clear-panel')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('cached-confirm-clear-submit')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('cached-empty-state')), findsOneWidget);

        // Back to Downloads -> Downloads intact!
        await tester.tap(find.byKey(const Key('cached-back-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('screen-downloads')), findsOneWidget);

        // Cold-start safe Back from /library/downloads returns cleanly to /library.
        await tester.tap(find.byKey(const Key('downloads-back-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tab-library')), findsOneWidget);
      },
    );

    testWidgets(
      'zero DownloadsScreen & CachedLibraryScreen rebuilds under 10 Hz ProgressEvent ticks',
      (tester) async {
        for (final route in [
          AppRoutes.libraryDownloads,
          AppRoutes.libraryCached,
        ]) {
          final gateway = _Phase9DownloadsGateway();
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
            if (element.widget is DownloadsScreen ||
                element.widget is CachedLibraryScreen) {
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
      'responsive, High Contrast, RTL, Reduce Motion, and foldable hinge matrix on Downloads & Cached has zero overflow',
      (tester) async {
        final configs = <({
          String label,
          String route,
          Size size,
          double textScale,
          bool highContrast,
          bool reducedMotion,
          TextDirection direction,
          List<DisplayFeature> features,
        })>[
          (
            label: 'Downloads 320x568 @2.0x HC',
            route: AppRoutes.libraryDownloads,
            size: const Size(320, 568),
            textScale: 2.0,
            highContrast: true,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [],
          ),
          (
            label: 'Cached 390x844 RTL ReduceMotion',
            route: AppRoutes.libraryCached,
            size: const Size(390, 844),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: true,
            direction: TextDirection.rtl,
            features: const [],
          ),
          (
            label: 'Downloads 744x1133 Tablet',
            route: AppRoutes.libraryDownloads,
            size: const Size(744, 1133),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [],
          ),
          (
            label: 'Cached 1366x1024 xLarge',
            route: AppRoutes.libraryCached,
            size: const Size(1366, 1024),
            textScale: 1.0,
            highContrast: false,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [],
          ),
          (
            label: 'Cached 320x568 @2.0x HC',
            route: AppRoutes.libraryCached,
            size: const Size(320, 568),
            textScale: 2.0,
            highContrast: true,
            reducedMotion: false,
            direction: TextDirection.ltr,
            features: const [],
          ),
          (
            label: 'Downloads Foldable vertical hinge',
            route: AppRoutes.libraryDownloads,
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
            label: 'Cached Foldable vertical hinge',
            route: AppRoutes.libraryCached,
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
          final gateway = _Phase9DownloadsGateway();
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
          if (cfg.features.isNotEmpty) {
            final expectedSpacer = cfg.route == AppRoutes.libraryDownloads
                ? const Key('downloads-hinge-spacer')
                : const Key('cached-hinge-spacer');
            expect(find.byKey(expectedSpacer), findsOneWidget);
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
