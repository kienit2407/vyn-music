import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/core/errors/app_failure.dart';
import 'package:vyn_flutter/features/discovery/data/repositories/authorized_local_discovery_repository.dart';
import 'package:vyn_flutter/features/discovery/domain/entities/discovery_entities.dart';
import 'package:vyn_flutter/features/discovery/domain/repositories/discovery_repository.dart';
import 'package:vyn_flutter/features/discovery/presentation/providers/discovery_providers.dart';
import 'package:vyn_flutter/features/search/presentation/controllers/search_controller.dart';
import 'package:vyn_flutter/features/search/presentation/screens/search_screen.dart';

class _SearchTestGateway implements CoreGateway {
  final StreamController<CoreDomainEvent> _controller =
      StreamController<CoreDomainEvent>.broadcast();
  final List<List<String>> playedTrackIds = [];
  int _rev = 1;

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
    playedTrackIds.add(tracks.map((t) => t.id).toList());
    _rev++;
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

class _ControllableSearchRepo extends AuthorizedLocalDiscoveryRepository {
  final Map<String, Completer<SearchResultEntity>> pendingSearchByQuery = {};
  final Map<String, Completer<List<String>>> pendingSuggestionsByQuery = {};
  bool failNextSearch = false;

  @override
  Future<List<String>> fetchSuggestions(String query) async {
    final pending = pendingSuggestionsByQuery.remove(query);
    if (pending != null) return pending.future;
    return super.fetchSuggestions(query);
  }

  @override
  Future<SearchResultEntity> search({
    required String query,
    SearchScope scope = SearchScope.all,
  }) async {
    if (failNextSearch) {
      failNextSearch = false;
      throw const UnknownCoreFailure('Search backend offline');
    }
    final pending = pendingSearchByQuery.remove(query);
    if (pending != null) return pending.future;
    return super.search(query: query, scope: scope);
  }
}

void main() {
  group('Phase 8 Search (Zero Black Overlay, Markdown Links, History Confirm)', () {
    Future<(_SearchTestGateway, ProviderContainer)> pumpSearch(
      WidgetTester tester, {
      DiscoveryRepository? repo,
      Size size = const Size(390, 844),
      TextScaler textScaler = TextScaler.noScaling,
      TextDirection textDirection = TextDirection.ltr,
      bool disableAnimations = false,
      bool highContrast = false,
      double viewInsetBottom = 0.0,
    }) async {
      final gw = _SearchTestGateway();
      addTearDown(gw.dispose);

      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final router = createAppRouter(initialLocation: AppRoutes.search);
      addTearDown(router.dispose);

      final container = ProviderContainer(
        overrides: [
          coreGatewayProvider.overrideWithValue(gw),
          appRouterProvider.overrideWithValue(router),
          if (repo != null) discoveryRepositoryProvider.overrideWithValue(repo),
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
              viewInsets: EdgeInsets.only(bottom: viewInsetBottom),
            ),
            child: VynApp(textDirectionOverride: textDirection),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (gw, container);
    }

    testWidgets(
      'Keyboard on tap only, suggestions glass popover (zero black overlay), Return submit, Top Result, Scope filter, Markdown link, Stale fencing & History delete confirm',
      (tester) async {
        final repo = _ControllableSearchRepo();
        final (gw, container) = await pumpSearch(tester, repo: repo);

        // 1. Keyboard MUST NOT auto-open on initial render.
        final editableFinder = find.descendant(
          of: find.byKey(const Key('search-input-field')),
          matching: find.byType(EditableText),
        );
        final inputWidget = tester.widget<EditableText>(editableFinder);
        expect(inputWidget.autofocus, isFalse);
        expect(inputWidget.focusNode.hasFocus, isFalse);

        // 2. Tap to type -> stale suggestion fencing + Liquid Glass popover with ZERO black overlay.
        final slowSuggest = Completer<List<String>>();
        repo.pendingSuggestionsByQuery['Mid'] = slowSuggest;
        await tester.tap(find.byKey(const Key('search-input-tap-target')));
        await tester.enterText(editableFinder, 'Mid');
        await tester.pump();
        await tester.enterText(editableFinder, 'Midnight');
        await tester.pumpAndSettle();
        // Complete late 'Mid' suggestions -> MUST be discarded.
        slowSuggest.complete(const ['Stale Suggestion Should Not Appear']);
        await tester.pumpAndSettle();
        expect(find.text('Stale Suggestion Should Not Appear'), findsNothing);
        expect(
          find.byKey(const Key('search-suggestions-popover')),
          findsOneWidget,
        );
        // Zero black overlay inside SearchScreen or tinted scrim ModalBarrier anywhere.
        expect(
          find.descendant(
            of: find.byType(SearchScreen),
            matching: find.byType(ModalBarrier),
          ),
          findsNothing,
        );
        for (final barrier in tester.widgetList<ModalBarrier>(
          find.byType(ModalBarrier),
        )) {
          expect(barrier.color == null || barrier.color!.a == 0.0, isTrue);
        }

        // Tap outside dismisses suggestions popover cleanly.
        await tester.tap(find.byKey(const Key('tab-search')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('search-suggestions-popover')),
          findsNothing,
        );

        // 3. Re-focus + Return submits -> Top Result + Songs appear and query added to history.
        await tester.tap(find.byKey(const Key('search-input-tap-target')));
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('search-top-result')), findsOneWidget);
        expect(find.byKey(const Key('search-song-vyn_local_01')), findsOneWidget);

        // Tap song plays through single Rust owner.
        await tester.tap(find.byKey(const Key('search-song-vyn_local_01')));
        await tester.pumpAndSettle();
        expect(gw.playedTrackIds.last, contains('vyn_local_01'));

        // 4. Scope filter: Albums hides Songs -> Empty state -> Search all resets cleanly.
        await tester.tap(find.byKey(const Key('search-scope-albums')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('search-song-vyn_local_01')), findsNothing);
        expect(find.byKey(const Key('search-empty-state')), findsOneWidget);
        await tester.tap(find.byKey(const Key('search-reset-scope-button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('search-song-vyn_local_01')), findsOneWidget);

        // 5. Markdown link detection & late search MUST NOT clobber newer detectedLink.
        final slowSearch = Completer<SearchResultEntity>();
        repo.pendingSearchByQuery['Amber'] = slowSearch;
        unawaited(
          container.read(searchControllerProvider.notifier).submitSearch('Amber'),
        );
        await tester.pump();
        // Verify TextEditingController synced with programmatic submitSearch!
        expect(tester.widget<EditableText>(editableFinder).controller.text, 'Amber');

        await tester.enterText(
          editableFinder,
          '[Obsidian Master](vyn://track/vyn_local_01)',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('search-detected-link-card')),
          findsOneWidget,
        );
        // Late 'Amber' search finishes -> must NOT wipe detectedLink for current input!
        slowSearch.complete(
          await const AuthorizedLocalDiscoveryRepository().search(
            query: 'Amber',
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('search-detected-link-card')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('search-detected-link-card')));
        await tester.pumpAndSettle();
        expect(gw.playedTrackIds.last, ['vyn_local_01']);

        // 6. Stale search fencing: slow query "Amber" followed by fast query "Lan Anh".
        final slowAmber = Completer<SearchResultEntity>();
        repo.pendingSearchByQuery['Amber'] = slowAmber;
        unawaited(
          container.read(searchControllerProvider.notifier).submitSearch('Amber'),
        );
        await tester.pump();
        await container
            .read(searchControllerProvider.notifier)
            .submitSearch('Lan Anh');
        await tester.pumpAndSettle();
        expect(
          tester.widget<EditableText>(editableFinder).controller.text,
          'Lan Anh',
        );
        expect(find.byKey(const Key('search-artist-art_lan_anh')), findsOneWidget);

        // Complete late "Amber" response -> MUST be discarded.
        slowAmber.complete(
          await const AuthorizedLocalDiscoveryRepository().search(
            query: 'Amber',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('search-artist-art_lan_anh')), findsOneWidget);
        expect(
          container.read(searchControllerProvider).result?.query,
          'Lan Anh',
        );

        // 7. Whitespace-only submit clears both SearchController and TextEditingController.
        await tester.enterText(editableFinder, '   ');
        await tester.pump();
        await tester.tap(find.byKey(const Key('search-submit-button')));
        await tester.pumpAndSettle();
        expect(tester.widget<EditableText>(editableFinder).controller.text, '');

        // 8. History delete confirm (single item + Clear All cancel & confirm).
        final initialCount =
            container.read(searchControllerProvider).history.length;
        expect(initialCount, greaterThanOrEqualTo(2));

        // Tapping delete shows confirmation first — does NOT delete silently!
        await tester.tap(find.byKey(const Key('search-history-delete-0')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('search-history-confirm-delete')),
          findsOneWidget,
        );
        expect(
          container.read(searchControllerProvider).history.length,
          initialCount,
        );

        // Cancel preserves history; confirm deletes exactly one entry.
        await tester.tap(
          find.byKey(const Key('search-history-confirm-delete-cancel')),
        );
        await tester.pumpAndSettle();
        expect(
          container.read(searchControllerProvider).history.length,
          initialCount,
        );

        await tester.tap(find.byKey(const Key('search-history-delete-0')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('search-history-confirm-delete-ok')),
        );
        await tester.pumpAndSettle();
        expect(
          container.read(searchControllerProvider).history.length,
          initialCount - 1,
        );

        // Clear All confirmation: cancel keeps remaining, confirm empties history.
        await tester.tap(find.byKey(const Key('search-history-clear-all')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('search-history-confirm-clear-all')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('search-history-confirm-clear-all-cancel')),
        );
        await tester.pumpAndSettle();
        expect(
          container.read(searchControllerProvider).history.length,
          initialCount - 1,
        );

        await tester.tap(find.byKey(const Key('search-history-clear-all')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('search-history-confirm-clear-all-ok')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('search-history-empty')), findsOneWidget);

        // 9. Error -> Retry recovery.
        repo.failNextSearch = true;
        await container
            .read(searchControllerProvider.notifier)
            .submitSearch('Obsidian');
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('search-error-state')), findsOneWidget);
        await tester.tap(find.byKey(const Key('search-retry-button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('search-album-alb_obsidian')), findsOneWidget);

        // 10. 10 Hz ProgressEvent ticks trigger 0 rebuilds of SearchScreen.
        var searchBuilds = 0;
        final prevHook = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
          if (e.widget is SearchScreen) searchBuilds++;
          prevHook?.call(e, builtOnce);
        };
        try {
          for (var i = 1; i <= 15; i++) {
            gw.emitProgress(i * 100);
            await tester.pump();
          }
        } finally {
          debugOnRebuildDirtyWidget = prevHook;
        }
        expect(searchBuilds, 0);
      },
    );

    testWidgets(
      'Search responsive matrix: 320x568@2.0x + High Contrast + open IME + live 6-item suggestions popover, RTL + Reduce Motion, 744x1133 & 1366x1024',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          // 1. xCompact 320x568 + 2.0x text scale + High Contrast + open keyboard inset
          //    + open 6-item suggestions popover -> ZERO RenderFlex overflow!
          final (_, c1) = await pumpSearch(
            tester,
            size: const Size(320, 568),
            textScaler: const TextScaler.linear(2.0),
            highContrast: true,
            viewInsetBottom: 220.0,
          );
          await c1.read(searchControllerProvider.notifier).onQueryChanged('a');
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('search-suggestions-popover')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          await c1.read(searchControllerProvider.notifier).submitSearch('Mưa');
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('search-top-result')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 2. True RTL + Reduce Motion.
          await pumpSearch(
            tester,
            size: const Size(390, 844),
            textDirection: TextDirection.rtl,
            disableAnimations: true,
          );
          expect(find.byKey(const Key('tab-search')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          // 3. Tablet 744x1133 & xLarge 1366x1024.
          await pumpSearch(tester, size: const Size(744, 1133));
          expect(find.byKey(const Key('tab-search')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());

          await pumpSearch(tester, size: const Size(1366, 1024));
          expect(find.byKey(const Key('tab-search')), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  });

}
