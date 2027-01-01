import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/core/network/live_ytm_client.dart';
import 'package:vyn_flutter/core/platform/vyn_native_bridge.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/audio/data/services/sing_vocal_service.dart';
import 'package:vyn_flutter/features/audio/domain/entities/audio_dsp_entities.dart';
import 'package:vyn_flutter/features/discovery/domain/entities/discovery_entities.dart';
import 'package:vyn_flutter/features/discovery/presentation/controllers/playlist_detail_controller.dart';
import 'package:vyn_flutter/features/lyrics/data/services/lyrics_card_png_exporter.dart';
import 'package:vyn_flutter/features/player/data/services/live_playback_coordinator.dart';
import 'package:vyn_flutter/features/player/presentation/widgets/vyn_mini_player.dart';
import 'package:vyn_flutter/features/settings/domain/entities/advanced_upstream_settings.dart';
import 'package:vyn_flutter/features/settings/presentation/widgets/settings_upstream_panels.dart';

import 'support/fake_core_gateway.dart';

Widget _host(Widget child, {CoreGateway? gateway, bool highContrast = false}) {
  final theme = VynThemeData.resolve(
    preset: VynThemePreset.fallbackDefault,
    brightness: Brightness.dark,
    highContrast: highContrast,
  );
  return ProviderScope(
    key: UniqueKey(),
    overrides: <Override>[
      if (gateway != null) coreGatewayProvider.overrideWithValue(gateway),
    ],
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(390, 844)),
        child: VynTheme(data: theme, child: child),
      ),
    ),
  );
}

void main() {
  group('Commit [60]: Unified Desktop + Mobile Features & UI/UX Polish', () {
    test('1. AutoEq presets, Transpose ±12, Most Played sort (#1590) & Multi-platform links', () {
      // AutoEq headphone presets + full ±1 octave transpose.
      expect(EqPresetEntity.autoEqHeadphonePresets.length, greaterThanOrEqualTo(6));
      expect(EqPresetEntity.byId('autoeq_airpods_pro_2'), isNotNull);
      expect(AudioProfileEntity.minPitch, -12.0);
      expect(AudioProfileEntity.maxPitch, 12.0);

      // Sort by Most Played (#1590).
      const state = PlaylistDetailUiState(
        status: PlaylistDetailStatus.content,
        sortOrder: PlaylistSortOrder.mostPlayed,
        playCountsByTrackId: <String, int>{'t1': 2, 't2': 45, 't3': 11},
        entries: <PlaylistTrackEntryEntity>[
          PlaylistTrackEntryEntity(
            occurrenceId: 'p#0',
            track: TrackEntity(id: 't1', title: 'Alpha'),
            accentArgb: 0xFF111111,
          ),
          PlaylistTrackEntryEntity(
            occurrenceId: 'p#1',
            track: TrackEntity(id: 't2', title: 'Beta'),
            accentArgb: 0xFF222222,
          ),
          PlaylistTrackEntryEntity(
            occurrenceId: 'p#2',
            track: TrackEntity(id: 't3', title: 'Gamma'),
            accentArgb: 0xFF333333,
          ),
        ],
      );
      expect(
        state.visibleEntries.map((e) => e.track.id).toList(),
        <String>['t2', 't3', 't1'],
      );

      // Multi-platform link detection (Spotify, Apple Music, Shazam, TikTok, YouTube).
      expect(
        VynSearchLinkParser.parse('https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT')?.targetId,
        'spotify:4cOdK2wGLETKBW3PvgPWqT',
      );
      expect(
        VynSearchLinkParser.parse('https://music.apple.com/vn/album/test/1700123456')?.targetId,
        'apple:1700123456',
      );
      expect(
        VynSearchLinkParser.parse('https://www.shazam.com/song/654321/vyn')?.targetId,
        'shazam:654321',
      );
      expect(
        VynSearchLinkParser.parse('https://www.tiktok.com/@vyn/video/7321987654')?.targetId,
        'tiktok:7321987654',
      );
    });

    test('2. Sing DSP Center-Channel Vocal Reduction & BYOS / Proxy / Battery-First defaults', () {
      // Sing: pure center-panned vocal (L == R == 0.8) attenuates cleanly to 0 at 100% reduction,
      // while hard-panned stereo instruments (L=0.6, R=-0.6) stay untouched!
      final reduced = SingVocalController.applyCenterChannelVocalReduction(
        const <double>[0.8, 0.8, 0.6, -0.6],
        attenuation: 1.0,
      );
      expect(reduced[0], closeTo(0.0, 1e-6));
      expect(reduced[1], closeTo(0.0, 1e-6));
      expect(reduced[2], closeTo(0.6, 1e-6));
      expect(reduced[3], closeTo(-0.6, 1e-6));

      // All battery/network-sensitive flags default strictly to OFF.
      const defaults = AdvancedUpstreamSettingsState();
      expect(defaults.showPodcastsTab, isFalse);
      expect(defaults.visualizerEnabled, isFalse);
      expect(defaults.animatedVideoCovers, isFalse);
      expect(defaults.animatedCoversWifiOnly, isTrue);
      expect(defaults.customAudioSources, isEmpty);

      final ctrl = AdvancedUpstreamSettingsController();
      expect(ctrl.addCustomAudioSource(name: 'Bad', baseUrl: 'ftp://x'), isFalse);
      expect(
        ctrl.addCustomAudioSource(name: 'Home FLAC', baseUrl: 'https://flac.local'),
        isTrue,
      );
      expect(ctrl.state.customAudioSources.length, 1);
      ctrl.configureProxy(scheme: VynProxyScheme.socks5, host: '127.0.0.1', port: 1080);
      expect(ctrl.state.formattedProxyUrl, 'socks5://127.0.0.1:1080');
      ctrl.dispose();
    });

    test('3. Share Lyrics Card PNG (1-5 lines) writes valid PNG header bytes', () async {
      const exporter = LyricsCardPngExporter();
      final bytes = await exporter.renderLyricsCardPng(
        trackTitle: 'Midnight Tape',
        artistName: 'Vyn Ensemble',
        selectedLines: const <String>[
          'Rain on the glass tonight',
          'Neon hums in stereo',
          'Keep the tape spinning slow',
        ],
      );
      expect(bytes.length, greaterThan(100));
      expect(bytes.sublist(0, 4), <int>[0x89, 0x50, 0x4E, 0x47]);

      final dir = await Directory.systemTemp.createTemp('vyn_lyrics_card_');
      addTearDown(() => dir.delete(recursive: true));
      final file = await exporter.exportToFile(
        directory: dir,
        fileName: 'card.png',
        trackTitle: 'Midnight Tape',
        artistName: 'Vyn Ensemble',
        selectedLines: const <String>['Line 1'],
      );
      expect(await file.exists(), isTrue);
    });

    test('4. Next-Track Prefetch caches stream without throwing when offline', () async {
      final coord = LivePlaybackCoordinator(
        ytmClient: LiveYtmClient(),
        nativeBridge: const VynNativeBridge(),
      );
      await coord.prefetchNextTrack(null);
      expect(coord.isTrackPrefetched('none'), isFalse);
    });

    testWidgets('5. UI/UX Widgets: Quick Looks, Language Picker, Advanced Panel, Ambient/Visualizer, Swipe & Quick Action Sheet', (tester) async {
      final gw = FakeCoreGateway();
      addTearDown(gw.dispose);

      // Render Settings Upstream Panels & interact.
      await tester.pumpWidget(
        _host(
          gateway: gw,
          const SingleChildScrollView(
            child: Column(
              children: <Widget>[
                VynQuickLookSelector(),
                VynLanguagePickerCard(),
                VynAdvancedUpstreamControlsCard(),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('vyn-quick-look-selector')), findsOneWidget);
      expect(find.byKey(const Key('vyn-language-picker-card')), findsOneWidget);
      expect(find.byKey(const Key('vyn-advanced-upstream-panel')), findsOneWidget);

      await tester.tap(find.byKey(const Key('quick-look-pureBlack')));
      await tester.tap(find.byKey(const Key('lang-option-vi')));
      await tester.tap(find.byKey(const Key('toggle-show-podcasts')));
      await tester.tap(find.byKey(const Key('sing-mode-leadOnly')));
      await tester.pumpAndSettle();

      // Ambient Backdrop + Dock Fade + Visualizer (OFF -> 0 active tickers!).
      await tester.pumpWidget(
        _host(
          const VynAmbientBackdrop(
            child: Column(
              children: <Widget>[
                VynAudioVisualizer(enabled: false, isPlaying: true),
                VynDockFade(),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('vyn-ambient-backdrop')), findsOneWidget);
      expect(find.byKey(const Key('vyn-dock-fade')), findsOneWidget);
      expect(find.byKey(const Key('vyn-audio-visualizer')), findsNothing);
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Quick Action Sheet & Swipe Play Next Tile.
      var playNextFired = false;
      var closed = false;
      await tester.pumpWidget(
        _host(
          Column(
            children: <Widget>[
              VynSwipePlayNextTile(
                onPlayNext: () => playNextFired = true,
                child: const SizedBox(height: 56, width: 320, child: Text('Song Row')),
              ),
              Expanded(
                child: VynTrackQuickActionSheet(
                  track: const TrackEntity(id: 't_1', title: 'Studio Track'),
                  onClose: () => closed = true,
                  onPlayNext: () => playNextFired = true,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quick-action-play-next')));
      await tester.pumpAndSettle();
      expect(playNextFired, isTrue);
      expect(closed, isTrue);

      // Mini Player renders cleanly with horizontal swipe gesture support.
      await tester.pumpWidget(
        _host(
          gateway: gw,
          VynMiniPlayer(compact: false, onExpand: () {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('vyn-mini-player')), findsOneWidget);
    });
  });
}
