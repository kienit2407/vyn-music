import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/app/router/app_router.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/features/home/data/repositories/authorized_local_home_repository.dart';
import 'package:vyn_flutter/features/library/data/repositories/authorized_local_library_repository.dart';
import 'package:vyn_flutter/features/library/domain/entities/library_entities.dart';
import 'package:vyn_flutter/features/library/presentation/providers/library_providers.dart';
import 'package:vyn_flutter/features/lyrics/domain/entities/lyrics_advanced_entities.dart';
import 'package:vyn_flutter/features/lyrics/domain/entities/lyrics_document.dart';
import 'package:vyn_flutter/features/lyrics/presentation/controllers/lyrics_controller.dart';
import 'package:vyn_flutter/features/player/presentation/widgets/vyn_comments_pane.dart';
import 'package:vyn_flutter/features/player/presentation/widgets/vyn_related_pane.dart';

class _Phase10SocialGateway implements CoreGateway {
  final StreamController<CoreDomainEvent> _controller =
      StreamController<CoreDomainEvent>.broadcast();
  final List<String> playedTrackIds = [];
  int _rev = 1;

  void emitPlayingTrack(TrackEntity track, {int positionMs = 1200}) {
    _rev++;
    _controller.add(
      PlaybackEvent(
        PlaybackEntity(
          revision: _rev,
          lifecycle: OwnerLifecycle.active,
          generation: _rev,
          trackEpoch: _rev,
          status: PlaybackStatus.playing,
          currentIndex: 0,
          currentTrack: track,
          variant: MediaVariant.music,
          positionMs: positionMs,
          durationMs: (track.durationSeconds ?? 214) * 1000,
          observedMonotonicMs: 1000 + positionMs,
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
  }

  void emitProgress(int positionMs) {
    _controller.add(
      ProgressEvent(
        revision: _rev,
        generation: _rev,
        positionMs: positionMs,
        durationMs: 248000,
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
    final chosen = tracks[startIndex];
    playedTrackIds.add(chosen.id);
    emitPlayingTrack(chosen);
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
  group('Phase 10 [45]: Pure-Dart Lyrics Advanced Domain', () {
    test(
      'source priority reordering, do-not-translate exclusions, and share authorization',
      () {
        const prefs = LyricsPreferencesEntity();
        expect(prefs.sourcePriority.first, LyricsSourceKind.manualImported);

        final reordered = prefs.moveSource(2, -1);
        expect(reordered.sourcePriority[1], LyricsSourceKind.syncedStudio);
        expect(reordered.sourcePriority[2], LyricsSourceKind.embeddedLocal);

        // Out-of-bounds move is a safe no-op.
        expect(reordered.moveSource(0, -1), reordered);
        expect(reordered.moveSource(99, -1), reordered);

        // Translation off -> never translates.
        expect(prefs.shouldTranslateLanguage('vi'), isFalse);

        // Translation on -> respects default `en` exclusion (including regional subtags), allows `vi`.
        final withTrans = prefs.copyWith(showTranslation: true);
        expect(withTrans.shouldTranslateLanguage('en'), isFalse);
        expect(withTrans.shouldTranslateLanguage('en-US'), isFalse);
        expect(withTrans.shouldTranslateLanguage('vi'), isTrue);
        expect(withTrans.shouldTranslateLanguage('vi_VN'), isTrue);

        // Toggling `vi` into do-not-translate skips `vi`, toggling `en` off allows `en`.
        final customDnt = withTrans
            .toggleDoNotTranslate('vi')
            .toggleDoNotTranslate('en');
        expect(customDnt.shouldTranslateLanguage('vi'), isFalse);
        expect(customDnt.shouldTranslateLanguage('en'), isTrue);

        // Authorized vs unauthorized excerpt sharing.
        final doc = LrcParser.parse(
          '[00:00.00]Line one\n[00:04.00]Line two',
          trackId: 't1',
        );
        final authorized = ResolvedLyricsBundleEntity(
          document: doc,
          source: LyricsSourceKind.embeddedLocal,
          languageCode: 'en',
          isShareAuthorized: true,
        );
        final excerpt = authorized.buildAuthorizedExcerpt(
          trackTitle: 'Midnight Vinyl Study',
          artistLine: 'Vyn Studio Ensemble',
        );
        expect(excerpt, isNotNull);
        expect(excerpt, contains('Line one'));
        expect(excerpt, contains('Embedded local'));

        final unauthorized = ResolvedLyricsBundleEntity(
          document: doc,
          source: LyricsSourceKind.embeddedLocal,
          languageCode: 'en',
          isShareAuthorized: false,
        );
        expect(
          unauthorized.buildAuthorizedExcerpt(
            trackTitle: 'Midnight Vinyl Study',
            artistLine: 'Vyn Studio Ensemble',
          ),
          isNull,
        );
      },
    );

    test(
      'ManualImportedLyricsController rejects empty/oversized/unusable LRC',
      () {
        final ctrl = ManualImportedLyricsController();
        expect(ctrl.importManualLrc(trackId: 't1', rawLrc: '   '), isNotNull);
        expect(
          ctrl.importManualLrc(
            trackId: 't1',
            rawLrc: 'a' * (LrcParser.maxLyricsChars + 1),
          ),
          contains('1 MiB'),
        );
        expect(
          ctrl.importManualLrc(
            trackId: 't1',
            rawLrc: '[ti:Only Metadata]\n[ar:No Lines]',
          ),
          isNotNull,
        );
        expect(
          ctrl.importManualLrc(
            trackId: 't1',
            rawLrc: '[00:01.00]Manual imported line\n[00:04.00]Second line',
          ),
          isNull,
        );
        expect(ctrl.state['t1'], isNotNull);
        ctrl.clearTrackImport('t1');
        expect(ctrl.state.containsKey('t1'), isFalse);
        ctrl.dispose();
      },
    );
  });

  group(
    'Phase 10 [45]: Karaoke+, Related & Comments Widget & Performance QA',
    () {
      testWidgets(
        'Karaoke options: translation, romanization, do-not-translate, global offset, manual LRC import & 0 re-parse under 10 Hz',
        (tester) async {
          tester.view.physicalSize = const Size(430, 932);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final gateway = _Phase10SocialGateway();
          addTearDown(gateway.dispose);
          final router = createAppRouter(initialLocation: AppRoutes.nowPlaying);
          addTearDown(router.dispose);

          late ProviderContainer container;
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                coreGatewayProvider.overrideWithValue(gateway),
                appRouterProvider.overrideWithValue(router),
              ],
              child: Consumer(
                builder: (context, ref, _) {
                  container = ProviderScope.containerOf(context);
                  return const VynApp();
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          final vnTrack =
              AuthorizedLocalHomeRepository.catalogById['vyn_local_02']!.track;
          gateway.emitPlayingTrack(vnTrack, positionMs: 1000);
          await tester.pumpAndSettle();

          // Switch to Karaoke tab.
          await tester.tap(find.byKey(const Key('now-playing-tab-karaoke')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('karaoke-lyrics-pane')), findsOneWidget);

          // Open Options panel.
          await tester.tap(find.byKey(const Key('karaoke-options-toggle')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('karaoke-options-panel')),
            findsOneWidget,
          );

          // Toggle Romanization & Translation on Vietnamese track.
          await tester.tap(find.byKey(const Key('karaoke-toggle-romanization')));
          await tester.tap(find.byKey(const Key('karaoke-toggle-translation')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('karaoke-romanized-0')), findsOneWidget);
          expect(find.byKey(const Key('karaoke-translated-0')), findsOneWidget);

          // Enable "Skip vi" -> hides translation, keeps romanization.
          await tester.tap(find.byKey(const Key('karaoke-dnt-vi')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('karaoke-translated-0')), findsNothing);
          expect(find.byKey(const Key('karaoke-romanized-0')), findsOneWidget);

          // Global + per-track offset honesty: both show in header, and header reset
          // clears both back to 0.0s instead of silently snapping back to global.
          await tester.ensureVisible(
            find.byKey(const Key('karaoke-global-offset-plus')),
          );
          await tester.tap(find.byKey(const Key('karaoke-global-offset-plus')));
          await tester.pumpAndSettle();
          expect(find.text('Sync +0.1s (Global)'), findsOneWidget);

          await tester.tap(find.byKey(const Key('karaoke-offset-plus')));
          await tester.pumpAndSettle();
          expect(find.text('Sync +0.2s (T +0.1s · G +0.1s)'), findsOneWidget);

          await tester.tap(find.byKey(const Key('karaoke-offset-reset')));
          await tester.pumpAndSettle();
          expect(find.text('Sync 0.0s'), findsOneWidget);

          // Authorized lyrics excerpt share preview.
          await tester.ensureVisible(find.byKey(const Key('karaoke-share-btn')));
          await tester.tap(find.byKey(const Key('karaoke-share-btn')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('karaoke-share-preview')),
            findsOneWidget,
          );

          // Type unsent draft into manual LRC before track switch -> must NOT crash
          // during build() and must clear draft cleanly on track change.
          await tester.ensureVisible(
            find.byKey(const Key('karaoke-manual-lrc-input')),
          );
          await tester.enterText(
            find.byKey(const Key('karaoke-manual-lrc-input')),
            '[00:00.00]Unsent draft before switch',
          );
          await tester.pump();

          // 10 Hz ticks do NOT re-evaluate activeLyricsBundleProvider.
          var bundleEvaluations = 0;
          final sub = container.listen(
            activeLyricsBundleProvider,
            (_, __) => bundleEvaluations++,
          );
          for (var i = 0; i < 20; i++) {
            gateway.emitProgress(1000 + i * 100);
            await tester.pump();
          }
          expect(bundleEvaluations, 0);
          sub.close();

          // Switch to track with NO embedded lyrics (`vyn_local_04`) and import manual LRC.
          final noLyricsTrack =
              AuthorizedLocalHomeRepository.catalogById['vyn_local_04']!.track;
          gateway.emitPlayingTrack(noLyricsTrack, positionMs: 500);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byKey(const Key('karaoke-empty-state')), findsOneWidget);

          // Enter manual LRC and submit.
          await tester.ensureVisible(
            find.byKey(const Key('karaoke-manual-lrc-input')),
          );
          await tester.enterText(
            find.byKey(const Key('karaoke-manual-lrc-input')),
            '[00:00.00]Imported studio cedar verse\n[00:05.00]Second imported line',
          );
          await tester.ensureVisible(
            find.byKey(const Key('karaoke-manual-lrc-submit')),
          );
          await tester.tap(find.byKey(const Key('karaoke-manual-lrc-submit')));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('karaoke-empty-state')), findsNothing);
          expect(find.text('Imported studio cedar verse'), findsOneWidget);

          // Clear manual LRC returns honestly to empty state and clears notices.
          await tester.ensureVisible(
            find.byKey(const Key('karaoke-manual-lrc-clear')),
          );
          await tester.tap(find.byKey(const Key('karaoke-manual-lrc-clear')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('karaoke-empty-state')), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'Related & Comments tabs: playback routing, replies, pagination, signed-out error, and 0 rebuilds under 10 Hz ticks',
        (tester) async {
          tester.view.physicalSize = const Size(430, 932);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final gateway = _Phase10SocialGateway();
          addTearDown(gateway.dispose);
          final router = createAppRouter(initialLocation: AppRoutes.nowPlaying);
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

          final t1 =
              AuthorizedLocalHomeRepository.catalogById['vyn_local_01']!.track;
          gateway.emitPlayingTrack(t1, positionMs: 2000);
          await tester.pumpAndSettle();

          // Switch to Related tab.
          await tester.ensureVisible(
            find.byKey(const Key('now-playing-tab-related')),
          );
          await tester.tap(find.byKey(const Key('now-playing-tab-related')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('related-vertical-scroll')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('related-albums-horizontal-shelf')),
            findsOneWidget,
          );

          // Verify 0 rebuilds on VynRelatedPane under 20 ticks at 10 Hz.
          var relatedRebuilds = 0;
          final prevCallback = debugOnRebuildDirtyWidget;
          debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
            if (e.widget is VynRelatedPane) relatedRebuilds++;
            prevCallback?.call(e, builtOnce);
          };
          try {
            for (var i = 0; i < 20; i++) {
              gateway.emitProgress(2000 + i * 100);
              await tester.pump();
            }
          } finally {
            debugOnRebuildDirtyWidget = prevCallback;
          }
          expect(relatedRebuilds, 0);

          // Tap a related track -> routes to single Rust owner.
          await tester.tap(find.byKey(const Key('related-track-vyn_local_02')));
          await tester.pumpAndSettle();
          expect(gateway.playedTrackIds, contains('vyn_local_02'));

          // Switch to Comments tab.
          await tester.ensureVisible(
            find.byKey(const Key('now-playing-tab-comments')),
          );
          await tester.tap(find.byKey(const Key('now-playing-tab-comments')));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('comments-scroll-view')), findsOneWidget);
          expect(
            find.byKey(const Key('comment-row-vyn_local_02_c1')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('comment-row-vyn_local_02_c3')),
            findsNothing,
          );

          // Expand replies on first comment and verify selected semantics.
          final repliesFinder = find.byKey(
            const Key('comment-replies-toggle-vyn_local_02_c1'),
          );
          await tester.tap(repliesFinder);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('comment-reply-vyn_local_02_r1')),
            findsOneWidget,
          );
          expect(
            tester.getSemantics(repliesFinder).flagsCollection.isSelected,
            Tristate.isTrue,
          );

          // Draft text survives tab switch (Comments -> Related -> Comments),
          // and clears safely without crashing on track switch.
          await tester.enterText(
            find.byKey(const Key('comments-composer-input')),
            'Nháp bình luận giữ qua đổi tab',
          );
          await tester.pump();
          await tester.ensureVisible(
            find.byKey(const Key('now-playing-tab-related')),
          );
          await tester.tap(find.byKey(const Key('now-playing-tab-related')));
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(const Key('now-playing-tab-comments')),
          );
          await tester.tap(find.byKey(const Key('now-playing-tab-comments')));
          await tester.pumpAndSettle();
          expect(find.text('Nháp bình luận giữ qua đổi tab'), findsOneWidget);

          // Track switch while composer has non-empty draft must NOT throw during build.
          gateway.emitPlayingTrack(t1, positionMs: 3000);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Nháp bình luận giữ qua đổi tab'), findsNothing);

          // Switch back to vyn_local_02 for pagination + signed-out error checks.
          gateway.emitPlayingTrack(
            AuthorizedLocalHomeRepository.catalogById['vyn_local_02']!.track,
            positionMs: 2500,
          );
          await tester.pumpAndSettle();

          // Paginate: load more comments.
          await tester.ensureVisible(
            find.byKey(const Key('comments-load-more-btn')),
          );
          await tester.tap(find.byKey(const Key('comments-load-more-btn')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('comment-row-vyn_local_02_c3')),
            findsOneWidget,
          );

          // Signed-out Like must display honest Account error.
          await tester.ensureVisible(
            find.byKey(const Key('comment-like-vyn_local_02_c1')),
          );
          await tester.tap(
            find.byKey(const Key('comment-like-vyn_local_02_c1')),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('comments-account-error')),
            findsOneWidget,
          );

          // Verify 0 rebuilds on VynCommentsPane under 20 ticks at 10 Hz.
          var commentsRebuilds = 0;
          final prevCommentsCallback = debugOnRebuildDirtyWidget;
          debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
            if (e.widget is VynCommentsPane) commentsRebuilds++;
            prevCommentsCallback?.call(e, builtOnce);
          };
          try {
            for (var i = 0; i < 20; i++) {
              gateway.emitProgress(5000 + i * 100);
              await tester.pump();
            }
          } finally {
            debugOnRebuildDirtyWidget = prevCommentsCallback;
          }
          expect(commentsRebuilds, 0);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('Signed-in Comments allows like and posting new comments', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final gateway = _Phase10SocialGateway();
        addTearDown(gateway.dispose);
        final router = createAppRouter(initialLocation: AppRoutes.nowPlaying);
        addTearDown(router.dispose);
        final signedInRepo = AuthorizedLocalLibraryRepository(
          initialSnapshot: AuthorizedLocalLibraryRepository.buildDefaultSnapshot(
            accountIdentity: const LibraryAccountIdentity(
              status: AccountSessionStatus.signedIn,
              displayName: 'Kiên Studio',
              handle: '@kien',
              accountId: 'acc_kien',
            ),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreGatewayProvider.overrideWithValue(gateway),
              appRouterProvider.overrideWithValue(router),
              libraryRepositoryProvider.overrideWithValue(signedInRepo),
            ],
            child: const VynApp(),
          ),
        );
        await tester.pumpAndSettle();

        gateway.emitPlayingTrack(
          AuthorizedLocalHomeRepository.catalogById['vyn_local_01']!.track,
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('now-playing-tab-comments')),
        );
        await tester.tap(find.byKey(const Key('now-playing-tab-comments')));
        await tester.pumpAndSettle();

        // Like increments from 18 to 19, changes text to non-color-only "Liked (19)",
        // and reports selected semantics for screen readers.
        final likeFinder = find.byKey(const Key('comment-like-vyn_local_01_c1'));
        await tester.tap(likeFinder);
        await tester.pumpAndSettle();
        expect(find.text('Liked (19)'), findsOneWidget);
        expect(
          tester.getSemantics(likeFinder).flagsCollection.isSelected,
          Tristate.isTrue,
        );
        expect(find.byKey(const Key('comments-account-error')), findsNothing);

        // Post a Vietnamese comment.
        await tester.enterText(
          find.byKey(const Key('comments-composer-input')),
          'Âm thanh rất sạch và ấm!',
        );
        await tester.tap(find.byKey(const Key('comments-post-btn')));
        await tester.pumpAndSettle();

        expect(find.text('Âm thanh rất sạch và ấm!'), findsOneWidget);
        expect(find.byKey(const Key('comments-notice-banner')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'Responsive & A11y matrix (320@2.0x HC, 390 RTL RM, 744, 1366, foldable hinge) across Karaoke, Related, and Comments',
        (tester) async {
          final configs = <({
            String name,
            Size size,
            double textScale,
            bool highContrast,
            bool disableAnimations,
            TextDirection direction,
            List<DisplayFeature> features,
          })>[
            (
              name: '320x568@2.0x HC',
              size: const Size(320, 568),
              textScale: 2.0,
              highContrast: true,
              disableAnimations: false,
              direction: TextDirection.ltr,
              features: const [],
            ),
            (
              name: '390x844 RTL RM',
              size: const Size(390, 844),
              textScale: 1.0,
              highContrast: false,
              disableAnimations: true,
              direction: TextDirection.rtl,
              features: const [],
            ),
            (
              name: '744x1133 Tablet',
              size: const Size(744, 1133),
              textScale: 1.0,
              highContrast: false,
              disableAnimations: false,
              direction: TextDirection.ltr,
              features: const [],
            ),
            (
              name: '1366x1024 Desktop',
              size: const Size(1366, 1024),
              textScale: 1.0,
              highContrast: false,
              disableAnimations: false,
              direction: TextDirection.ltr,
              features: const [],
            ),
            (
              name: '844x390 Landscape phone',
              size: const Size(844, 390),
              textScale: 1.0,
              highContrast: false,
              disableAnimations: false,
              direction: TextDirection.ltr,
              features: const [],
            ),
            (
              name: 'Foldable vertical hinge',
              size: const Size(840, 800),
              textScale: 1.0,
              highContrast: false,
              disableAnimations: false,
              direction: TextDirection.ltr,
              features: const [
                DisplayFeature(
                  bounds: Rect.fromLTWH(408, 0, 24, 800),
                  type: DisplayFeatureType.hinge,
                  state: DisplayFeatureState.postureFlat,
                ),
              ],
            ),
          ];

          for (final cfg in configs) {
            tester.view.physicalSize = cfg.size;
            tester.view.devicePixelRatio = 1.0;

            final gateway = _Phase10SocialGateway();
            final router = createAppRouter(
              initialLocation: AppRoutes.nowPlaying,
            );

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
                    disableAnimations: cfg.disableAnimations,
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

            gateway.emitPlayingTrack(
              AuthorizedLocalHomeRepository.catalogById['vyn_local_02']!.track,
              positionMs: 1500,
            );
            await tester.pumpAndSettle();

            // On vertical foldable hinge, top tab bar MUST stay strictly off the 408..432 hinge.
            if (cfg.features.isNotEmpty) {
              final tabBarRect = tester.getRect(
                find.byKey(const Key('now-playing-tab-bar')),
              );
              expect(
                tabBarRect.left,
                greaterThanOrEqualTo(432.0),
                reason: 'Top tab bar must not cross vertical foldable hinge',
              );
            }

            for (final tabKey in const [
              'now-playing-tab-karaoke',
              'now-playing-tab-related',
              'now-playing-tab-comments',
            ]) {
              final finder = find.byKey(Key(tabKey));
              await tester.ensureVisible(finder);
              await tester.tap(finder);
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: 'Overflow or error on ${cfg.name} tab $tabKey',
              );
              // Also stress Karaoke Options panel open on compact 320@2.0x and landscape.
              if (tabKey == 'now-playing-tab-karaoke' &&
                  (cfg.size.width <= 320 || cfg.size.height <= 400)) {
                final optBtn = find.byKey(const Key('karaoke-options-toggle'));
                await tester.ensureVisible(optBtn);
                await tester.tap(optBtn);
                await tester.pumpAndSettle();
                expect(
                  find.byKey(const Key('karaoke-options-panel')),
                  findsOneWidget,
                );
                expect(
                  tester.takeException(),
                  isNull,
                  reason: 'Options drawer overflow on ${cfg.name}',
                );
                await tester.ensureVisible(optBtn);
                await tester.tap(optBtn);
                await tester.pumpAndSettle();
              }
            }

            router.dispose();
            await gateway.dispose();
          }

          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        },
      );
    },
  );

}
