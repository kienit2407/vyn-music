import 'dart:async';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/discovery/domain/entities/discovery_entities.dart';
import 'package:vyn_flutter/features/discovery/domain/repositories/discovery_repository.dart';
import 'package:vyn_flutter/features/discovery/presentation/providers/discovery_providers.dart';
import 'package:vyn_flutter/features/discovery/presentation/screens/album_detail_screen.dart';
import 'package:vyn_flutter/features/discovery/presentation/screens/playlist_detail_screen.dart';
import 'package:vyn_flutter/features/downloads/presentation/controllers/downloads_controller.dart';
import 'package:vyn_flutter/features/downloads/presentation/providers/downloads_providers.dart';
import 'package:vyn_flutter/features/downloads/presentation/screens/downloads_screen.dart';
import 'package:vyn_flutter/features/lyrics/domain/entities/lyrics_advanced_entities.dart';
import 'package:vyn_flutter/features/lyrics/domain/entities/lyrics_document.dart';
import 'package:vyn_flutter/features/lyrics/presentation/controllers/lyrics_controller.dart';
import 'package:vyn_flutter/features/lyrics/presentation/widgets/karaoke_lyrics_pane.dart';
import 'package:vyn_flutter/features/player/presentation/screens/now_playing_screen.dart';
import 'package:vyn_flutter/features/queue/presentation/widgets/vyn_queue_pane.dart';
import 'package:vyn_flutter/features/search/presentation/controllers/search_controller.dart';
import 'package:vyn_flutter/features/search/presentation/screens/search_screen.dart';

class _Commit54Gateway extends Fake implements CoreGateway {
  final StreamController<CoreDomainEvent> _controller =
      StreamController<CoreDomainEvent>.broadcast();
  int _rev = 1;
  bool failSeek = false;
  PlaybackStatus currentStatus = PlaybackStatus.playing;

  void emitPlayback({
    required TrackEntity track,
    PlaybackStatus status = PlaybackStatus.playing,
    int positionMs = 5000,
  }) {
    _rev++;
    currentStatus = status;
    _controller.add(
      PlaybackEvent(
        PlaybackEntity(
          revision: _rev,
          lifecycle: OwnerLifecycle.active,
          generation: _rev,
          trackEpoch: _rev,
          status: status,
          currentIndex: 0,
          currentTrack: track,
          variant: MediaVariant.music,
          positionMs: positionMs,
          durationMs: 214000,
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
  }

  void emitQueue(List<QueueItemEntity> items, {int currentIndex = 0}) {
    _rev++;
    _controller.add(
      QueueEvent(
        QueueEntity(
          revision: _rev,
          currentIndex: currentIndex,
          repeat: PlaybackRepeatMode.off,
          shuffled: false,
          items: items,
        ),
      ),
    );
  }

  void emitProgressTick(int positionMs) {
    _controller.add(
      ProgressEvent(
        revision: _rev,
        generation: _rev,
        positionMs: positionMs,
        durationMs: 214000,
        observedMonotonicMs: positionMs,
      ),
    );
  }

  @override
  Future<CommandAckEntity> seek(
    int positionMs, {
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async {
    if (failSeek) {
      return CommandAckEntity(
        revision: _rev,
        status: CommandAckStatus.rejected,
        rejectReason: 'Seek unsupported while buffered',
      );
    }
    return CommandAckEntity(
      revision: _rev,
      status: CommandAckStatus.accepted,
    );
  }

  @override
  Stream<CoreDomainEvent> watchEvents({int capacity = 64}) =>
      _controller.stream;

  Future<void> dispose() => _controller.close();
}

class _RankingSearchRepo extends Fake implements DiscoveryRepository {
  @override
  Future<SearchResultEntity> search({
    required String query,
    SearchScope scope = SearchScope.all,
  }) async {
    return SearchResultEntity(
      query: query,
      scope: scope,
      songs: const [
        TrackEntity(
          id: 't_sub',
          title: 'Acoustic Glue Song Live',
          durationSeconds: 999999, // Absurd > 24h duration (#1585)
        ),
        TrackEntity(
          id: 't_pre',
          title: 'Glue Song (Demo)',
          durationSeconds: -5, // Negative duration (#1585)
        ),
        TrackEntity(
          id: 't_exact',
          title: 'Glue Song',
          durationSeconds: 185, // Valid duration
        ),
      ],
    );
  }

  @override
  Future<List<String>> fetchSuggestions(String query) async => const [];
}

Widget _wrapVyn({
  required Widget child,
  List<Override> overrides = const [],
  Size size = const Size(390, 844),
  double textScale = 1.0,
  bool highContrast = false,
  bool disableAnimations = false,
  TextDirection direction = TextDirection.ltr,
  List<DisplayFeature> displayFeatures = const [],
}) {
  final theme = VynThemeData.resolve(
    preset: VynThemePreset.fallbackDefault,
    brightness: Brightness.dark,
    highContrast: highContrast,
  );
  return ProviderScope(
    key: UniqueKey(),
    overrides: overrides,
    child: Directionality(
      textDirection: direction,
      child: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
          highContrast: highContrast,
          disableAnimations: disableAnimations,
          displayFeatures: displayFeatures,
        ),
        child: VynTheme(data: theme, child: child),
      ),
    ),
  );
}

void main() {
  group('Commit [54] — End-to-End Upstream Delta Completion', () {
    test('Upstream #1584 & #1624: LRC HH:MM:SS.xx word-timed parsing and Vietnamese/Telugu grapheme cluster preservation', () {
      const raw =
          '[1:02:03.45]<1:02:03.45>Ti\u0065\u0302\u0301ng <1:02:04.500>తెలుగు <01:02:05.75>lyric\n'
          '[01:02:07.00]Next hour line\n';
      final doc = LrcParser.parse(raw, trackId: 'hour_track');
      expect(doc.syncKind, LyricsSyncKind.word);
      expect(doc.lines.length, 2);
      expect(doc.lines[0].startMs, 3723450);
      expect(doc.lines[0].words.length, 3);
      expect(doc.lines[0].words[0].startMs, 3723450);
      expect(doc.lines[0].words[1].startMs, 3724500);
      expect(doc.lines[0].words[2].startMs, 3725750);

      // Vietnamese NFD combining marks must never split mid-cluster.
      const viNfd = 'Ti\u0065\u0302\u0301ng';
      expect(
        VynGraphemeUtils.splitClusters(viNfd),
        ['T', 'i', 'e\u0302\u0301', 'n', 'g'],
      );
      final viSplit = VynGraphemeUtils.highlightPrefixByProgress(viNfd, 0.6);
      expect(viSplit.highlighted, 'Tie\u0302\u0301');
      expect(viSplit.remaining, 'ng');

      // Telugu vowel signs stay bound to their base consonants.
      expect(
        VynGraphemeUtils.splitClusters('తెలుగు'),
        ['తె', 'లు', 'గు'],
      );
    });

    test('Upstream #1531 & #1582: selectBestLyricsBundle demotes ASCII QQ Music & shouldRomanizeLanguage honors exclusions', () {
      final asciiQqDoc = LrcParser.parse(
        '[00:01.00]Mua dem pho co Ha Noi',
        trackId: 't_vi',
      );
      final accentedDoc = LrcParser.parse(
        '[00:01.00]Mưa đêm phố cổ Hà Nội',
        trackId: 't_vi',
      );

      final chosen = selectBestLyricsBundle([
        (
          providerKey: 'qqmusic',
          bundle: ResolvedLyricsBundleEntity(
            document: asciiQqDoc,
            source: LyricsSourceKind.syncedStudio,
            languageCode: 'vi',
          ),
        ),
        (
          providerKey: 'lrclib-synced',
          bundle: ResolvedLyricsBundleEntity(
            document: accentedDoc,
            source: LyricsSourceKind.embeddedLocal,
            languageCode: 'vi',
          ),
        ),
      ]);
      expect(chosen, isNotNull);
      expect(chosen!.document.lines.first.text, 'Mưa đêm phố cổ Hà Nội');

      const prefs = LyricsPreferencesEntity(
        showRomanization: true,
        noRomanizeLanguages: {'vi-VN'},
      );
      expect(prefs.shouldRomanizeLanguage('vi'), isFalse);
      expect(prefs.shouldRomanizeLanguage('ko-KR'), isTrue);
    });

    testWidgets('Upstream #1531: KaraokeLyricsPane no-romanize toggle hides Vietnamese romanization live', (tester) async {
      final gw = _Commit54Gateway();
      addTearDown(gw.dispose);
      final container = ProviderContainer(
        overrides: [coreGatewayProvider.overrideWithValue(gw)],
      );
      addTearDown(container.dispose);

      container.read(playbackProvider.notifier).apply(
        const PlaybackEntity(
          revision: 2,
          lifecycle: OwnerLifecycle.active,
          generation: 2,
          trackEpoch: 2,
          status: PlaybackStatus.playing,
          currentIndex: 0,
          currentTrack: TrackEntity(
            id: 'vyn_local_02',
            title: 'Mưa Phố Cổ',
            artists: [ArtistLinkEntity(id: 'art_lan_anh', name: 'Lan Anh')],
          ),
          variant: MediaVariant.music,
          positionMs: 1200,
          durationMs: 214000,
          observedMonotonicMs: 1000,
          rate: 1.0,
          volume: 1.0,
          repeat: PlaybackRepeatMode.off,
          shuffled: false,
          abLoop: null,
          artworkRevision: 2,
          artworkRef: null,
          uiAttached: true,
          lastError: null,
        ),
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(390, 844)),
              child: VynTheme(
                data: VynThemeData.resolve(
                  preset: VynThemePreset.fallbackDefault,
                  brightness: Brightness.dark,
                ),
                child: const KaraokeLyricsPane(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open options, enable Romanization, verify romanized line shows.
      await tester.tap(find.byKey(const Key('karaoke-options-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('karaoke-toggle-romanization')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('karaoke-romanized-0')), findsOneWidget);

      // Enable Keep script vi (no-romanize #1531) -> romanization disappears.
      await tester.ensureVisible(find.byKey(const Key('karaoke-no-rom-vi')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('karaoke-no-rom-vi')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('karaoke-romanized-0')), findsNothing);
    });

    testWidgets('Upstream #123/#124: Full-screen cover toggle renders borderless backdrop respecting Reduce Motion', (tester) async {
      final gw = _Commit54Gateway();
      addTearDown(gw.dispose);

      await tester.pumpWidget(
        _wrapVyn(
          disableAnimations: true,
          overrides: [coreGatewayProvider.overrideWithValue(gw)],
          child: const NowPlayingScreen(),
        ),
      );

      gw.emitPlayback(
        track: const TrackEntity(
          id: 'vyn_local_01',
          title: 'Midnight Vinyl Groove',
          artists: [ArtistLinkEntity(id: 'art_1', name: 'Vyn Ensemble')],
        ),
      );
      await tester.pumpAndSettle();

      final beforeOpacity = tester.widget<AnimatedOpacity>(
        find.byKey(const Key('now-playing-fullscreen-cover-backdrop')),
      );
      expect(beforeOpacity.opacity, 0.0);

      await tester.tap(
        find.byKey(const Key('now-playing-fullscreen-cover-toggle')),
      );
      await tester.pumpAndSettle();

      final afterOpacity = tester.widget<AnimatedOpacity>(
        find.byKey(const Key('now-playing-fullscreen-cover-backdrop')),
      );
      expect(afterOpacity.opacity, 1.0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Upstream #61/#121/#118: Playlist Keep Offline & Downloads Custom Folder E2E', (tester) async {
      final gw = _Commit54Gateway();
      addTearDown(gw.dispose);
      final container = ProviderContainer(
        overrides: [coreGatewayProvider.overrideWithValue(gw)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(390, 844)),
              child: VynTheme(
                data: VynThemeData.resolve(
                  preset: VynThemePreset.fallbackDefault,
                  brightness: Brightness.dark,
                ),
                child: PlaylistDetailScreen(
                  playlistId: 'pl_studio_focus',
                  onBack: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Keep offline on PlaylistDetailScreen (#61/#121).
      await tester.tap(find.byKey(const Key('playlist-keep-offline-btn')));
      await tester.pumpAndSettle();

      expect(
        container.read(downloadsControllerProvider).keptPlaylistIds,
        contains('pl_studio_focus'),
      );
      expect(
        container.read(downloadsControllerProvider).vault.downloads,
        isNotEmpty,
      );

      // Switch to DownloadsScreen -> Smart Settings tab -> verify kept playlist & custom folder (#118).
      container
          .read(downloadsControllerProvider.notifier)
          .selectSection(DownloadsSectionTab.smartSettings);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(390, 844)),
              child: VynTheme(
                data: VynThemeData.resolve(
                  preset: VynThemePreset.fallbackDefault,
                  brightness: Brightness.dark,
                ),
                child: DownloadsScreen(onBack: () {}),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('downloads-kept-playlists-section')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('downloads-folder-path')), findsOneWidget);

      // Path traversal must be refused honestly with error banner.
      await tester.enterText(
        find.byKey(const Key('downloads-folder-input')),
        '../etc/passwd',
      );
      await tester.ensureVisible(
        find.byKey(const Key('downloads-folder-apply-btn')),
      );
      await tester.tap(find.byKey(const Key('downloads-folder-apply-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('downloads-error-banner')), findsOneWidget);

      // Valid folder updates destination.
      await tester.enterText(
        find.byKey(const Key('downloads-folder-input')),
        '/Music/VynOffline',
      );
      await tester.tap(find.byKey(const Key('downloads-folder-apply-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Destination: /Music/VynOffline'), findsOneWidget);
    });

    test('Upstream #1609 & #1585: Search ranks exact titles first, toggles personalized, and strips absurd durations', () async {
      final container = ProviderContainer(
        overrides: [
          discoveryRepositoryProvider.overrideWithValue(_RankingSearchRepo()),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(searchControllerProvider.notifier);
      await ctrl.submitSearch('Glue Song');

      final state = container.read(searchControllerProvider);
      expect(state.result, isNotNull);
      expect(state.result!.songs.first.title, 'Glue Song');
      expect(state.result!.songs[0].durationSeconds, 185);
      // Absurd (>24h) and negative durations stripped to null (#1585).
      expect(state.result!.songs[1].durationSeconds, isNull);
      expect(state.result!.songs[2].durationSeconds, isNull);

      expect(state.personalizedResults, isTrue);
      await ctrl.togglePersonalizedResults();
      expect(
        container.read(searchControllerProvider).personalizedResults,
        isFalse,
      );
    });

    test('Upstream #1605: Paused song stays paused when seekTo is rejected', () async {
      final gw = _Commit54Gateway()..failSeek = true;
      addTearDown(gw.dispose);

      final container = ProviderContainer(
        overrides: [coreGatewayProvider.overrideWithValue(gw)],
      );
      addTearDown(container.dispose);

      container.read(playbackProvider.notifier).apply(
        const PlaybackEntity(
          revision: 2,
          lifecycle: OwnerLifecycle.active,
          generation: 2,
          trackEpoch: 2,
          status: PlaybackStatus.paused,
          currentIndex: 0,
          currentTrack: TrackEntity(id: 't1', title: 'Paused Song'),
          variant: MediaVariant.music,
          positionMs: 5000,
          durationMs: 214000,
          observedMonotonicMs: 1000,
          rate: 1.0,
          volume: 1.0,
          repeat: PlaybackRepeatMode.off,
          shuffled: false,
          abLoop: null,
          artworkRevision: 2,
          artworkRef: null,
          uiAttached: true,
          lastError: null,
        ),
      );
      expect(
        container.read(playbackProvider).status,
        PlaybackStatus.paused,
      );

      final ack = await container
          .read(playbackActionsProvider.notifier)
          .seekTo(45000);
      expect(ack?.status, CommandAckStatus.rejected);
      expect(
        container.read(playbackProvider).status,
        PlaybackStatus.paused,
      );
    });

    testWidgets('Upstream #1618: AlbumDetailScreen displays non-color-only Explicit badge with Semantics', (tester) async {
      final gw = _Commit54Gateway();
      addTearDown(gw.dispose);

      await tester.pumpWidget(
        _wrapVyn(
          overrides: [coreGatewayProvider.overrideWithValue(gw)],
          child: AlbumDetailScreen(
            albumId: 'alb_after_hours',
            onBack: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('album-explicit-badge-alb_after_hours')),
        findsOneWidget,
      );
      expect(find.text('E · Explicit'), findsOneWidget);
      expect(find.bySemanticsLabel('Explicit album'), findsOneWidget);
    });

    testWidgets('Upstream #113: Half-screen VynQueuePane scrolls cleanly to the last track', (tester) async {
      final gw = _Commit54Gateway();
      addTearDown(gw.dispose);
      final container = ProviderContainer(
        overrides: [coreGatewayProvider.overrideWithValue(gw)],
      );
      addTearDown(container.dispose);

      final items = [
        for (var i = 0; i < 12; i++)
          QueueItemEntity(
            index: i,
            trackId: 'track_$i',
            title: 'Up Next Track #${i + 1}',
          ),
      ];
      container.read(queueProvider.notifier).apply(
        QueueEntity(
          revision: 2,
          currentIndex: 0,
          repeat: PlaybackRepeatMode.off,
          shuffled: false,
          items: items,
        ),
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(390, 380)),
              child: VynTheme(
                data: VynThemeData.resolve(
                  preset: VynThemePreset.fallbackDefault,
                  brightness: Brightness.dark,
                ),
                child: const SizedBox(
                  width: 390,
                  height: 360,
                  child: VynQueuePane(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('queue-item-11')),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('queue-item-11')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('6-viewport QA matrix + 0 rebuilds under 20 ticks at 10 Hz', (tester) async {
      final gw = _Commit54Gateway();
      addTearDown(gw.dispose);

      final matrix =
          <({
            String name,
            Size size,
            double textScale,
            bool highContrast,
            bool reduceMotion,
            TextDirection direction,
            List<DisplayFeature> features,
          })>[
            (
              name: '320x568@2.0x HC VI',
              size: const Size(320, 568),
              textScale: 2.0,
              highContrast: true,
              reduceMotion: false,
              direction: TextDirection.ltr,
              features: const [],
            ),
            (
              name: '844x390 landscape',
              size: const Size(844, 390),
              textScale: 1.0,
              highContrast: false,
              reduceMotion: false,
              direction: TextDirection.ltr,
              features: const [],
            ),
            (
              name: '390x844 RTL + Reduce Motion',
              size: const Size(390, 844),
              textScale: 1.0,
              highContrast: false,
              reduceMotion: true,
              direction: TextDirection.rtl,
              features: const [],
            ),
            (
              name: '744x1133 tablet',
              size: const Size(744, 1133),
              textScale: 1.0,
              highContrast: false,
              reduceMotion: false,
              direction: TextDirection.ltr,
              features: const [],
            ),
            (
              name: '1366x1024 wide',
              size: const Size(1366, 1024),
              textScale: 1.0,
              highContrast: false,
              reduceMotion: false,
              direction: TextDirection.ltr,
              features: const [],
            ),
            (
              name: 'Foldable vertical hinge',
              size: const Size(840, 900),
              textScale: 1.0,
              highContrast: false,
              reduceMotion: false,
              direction: TextDirection.ltr,
              features: const [
                DisplayFeature(
                  bounds: Rect.fromLTWH(408, 0, 24, 900),
                  type: DisplayFeatureType.hinge,
                  state: DisplayFeatureState.postureHalfOpened,
                ),
              ],
            ),
          ];

      for (final vp in matrix) {
        tester.view.physicalSize = vp.size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          _wrapVyn(
            size: vp.size,
            textScale: vp.textScale,
            highContrast: vp.highContrast,
            disableAnimations: vp.reduceMotion,
            direction: vp.direction,
            displayFeatures: vp.features,
            overrides: [coreGatewayProvider.overrideWithValue(gw)],
            child: const SearchScreen(),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Zero overflow/exceptions on ${vp.name}',
        );
      }

      // Verify 0 rebuilds on AlbumDetailScreen under 20 ticks at 10 Hz.
      tester.view.physicalSize = const Size(390, 844);
      var albumBuilds = 0;
      await tester.pumpWidget(
        _wrapVyn(
          overrides: [coreGatewayProvider.overrideWithValue(gw)],
          child: Builder(
            builder: (context) {
              albumBuilds++;
              return AlbumDetailScreen(
                albumId: 'alb_after_hours',
                onBack: () {},
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final buildsAfterSettle = albumBuilds;

      for (var tick = 1; tick <= 20; tick++) {
        gw.emitProgressTick(tick * 100);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(albumBuilds, buildsAfterSettle);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });
}
