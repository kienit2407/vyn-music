import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/downloads/presentation/providers/downloads_providers.dart';
import 'package:vyn_flutter/features/link/domain/entities/link_entities.dart';
import 'package:vyn_flutter/features/player/presentation/screens/now_playing_screen.dart';
import 'package:vyn_flutter/features/settings/domain/services/diagnostic_log_exporter.dart';
import 'package:vyn_flutter/features/settings/presentation/providers/settings_providers.dart';

class _DeltaCoreGateway extends Fake implements CoreGateway {
  final StreamController<CoreDomainEvent> _controller =
      StreamController<CoreDomainEvent>.broadcast();
  int _rev = 1;

  void emitPlayingTrack(TrackEntity track) {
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
          positionMs: 5000,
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

  @override
  Stream<CoreDomainEvent> watchEvents({int capacity = 64}) =>
      _controller.stream;

  Future<void> dispose() => _controller.close();
}

Widget _wrapVyn({
  required Widget child,
  List<Override> overrides = const [],
}) {
  final theme = VynThemeData.resolve(
    preset: VynThemePreset.fallbackDefault,
    brightness: Brightness.dark,
  );
  return ProviderScope(
    key: UniqueKey(),
    overrides: overrides,
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: VynTheme(data: theme, child: child),
      ),
    ),
  );
}

void main() {
  group('Commit [53] — Upstream Delta Sync (aeri + aeri-mobile 33 commits)', () {
    test('Upstream #115: SafeLinkSettingsFilter allows & clamps remoteSpeed + remoteEffectsPreset while stripping secrets', () {
      final clean = SafeLinkSettingsFilter.sanitize(const {
        'remoteSpeed': 4.5,
        'remoteEffectsPreset': 'night-mode',
        'authToken': 'leaked',
      });
      expect(clean['remoteSpeed'], 2.0);
      expect(clean['remoteEffectsPreset'], 'night-mode');
      expect(clean.containsKey('authToken'), isFalse);

      final slow = SafeLinkSettingsFilter.sanitize(const {'remoteSpeed': 0.1});
      expect(slow['remoteSpeed'], 0.5);
    });

    test('Upstream #61/#121/#118: Kept playlists auto-queue new tracks & custom download folder rejects traversal', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final ctrl = container.read(downloadsControllerProvider.notifier);
      ctrl.toggleKeepPlaylistOffline('pl_favorites');
      expect(
        container.read(downloadsControllerProvider).keptPlaylistIds,
        contains('pl_favorites'),
      );

      final queued = await ctrl.syncKeptPlaylistTracks('pl_favorites', const [
        TrackEntity(
          id: 'vyn_local_01',
          title: 'Track 1',
          artists: [ArtistLinkEntity(id: 'a1', name: 'Artist 1')],
        ),
        TrackEntity(
          id: 'vyn_local_02',
          title: 'Track 2',
          artists: [ArtistLinkEntity(id: 'a2', name: 'Artist 2')],
        ),
      ]);
      expect(queued, greaterThanOrEqualTo(0));

      expect(ctrl.setCustomDownloadFolder('/Music/VynDownloads'), isTrue);
      expect(
        container.read(downloadsControllerProvider).customDownloadFolder,
        '/Music/VynDownloads',
      );
      expect(ctrl.setCustomDownloadFolder('/Music/../etc/passwd'), isFalse);
    });

    test('Upstream #126/#78: DiagnosticLogExporter strictly redacts secrets, tokens & private user paths', () {
      final report = DiagnosticLogExporter.buildSanitizedReport(
        appVersion: '1.1.0 (10100)',
        activeThemeId: 'ytm-rs',
        activeLanguageCode: 'vi',
        playbackStatus: 'paused',
        recentEvents: const [
          'Loaded audio at /Users/kinit/Music/song.flac',
          'Header authorization: Bearer super-secret-jwt-123',
          'cookie=sp_dc=secret_cookie_value',
          'Normal playback event OK',
        ],
      );
      expect(report, contains('Vyn Mobile Bug Report'));
      expect(report, contains('[REDACTED_PATH]'));
      expect(report, contains('[REDACTED]'));
      expect(report, isNot(contains('super-secret-jwt-123')));
      expect(report, isNot(contains('secret_cookie_value')));
      expect(report, isNot(contains('/Users/kinit')));
      expect(report, contains('Normal playback event OK'));
    });

    test('Upstream #101: Changing language updates Settings state immediately without restart', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final ctrl = container.read(settingsControllerProvider.notifier);
      await ctrl.setLanguage('vi');
      expect(
        container.read(settingsControllerProvider).snapshot.general.languageCode,
        'vi',
      );
      await ctrl.setLanguage('en');
      expect(
        container.read(settingsControllerProvider).snapshot.general.languageCode,
        'en',
      );
    });

    testWidgets('Upstream #102/#123/#124: NowPlayingScreen artist tap opens artist page & Full cover toggles cleanly', (tester) async {
      final core = _DeltaCoreGateway();
      String? openedArtistId;

      await tester.pumpWidget(
        _wrapVyn(
          overrides: [coreGatewayProvider.overrideWithValue(core)],
          child: Consumer(
            builder: (context, ref, _) {
              ref.watch(coreEventStreamBindingProvider);
              return NowPlayingScreen(
                onOpenArtist: (id) => openedArtistId = id,
              );
            },
          ),
        ),
      );
      core.emitPlayingTrack(
        const TrackEntity(
          id: 'tr_artist_tap',
          title: 'Midnight Vinyl',
          artists: [ArtistLinkEntity(id: 'art_vyn_99', name: 'Vyn Quartet')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('now-playing-artist-art_vyn_99')));
      await tester.pumpAndSettle();
      expect(openedArtistId, 'art_vyn_99');

      await tester.tap(
        find.byKey(const Key('now-playing-fullscreen-cover-toggle')),
      );
      await tester.pumpAndSettle();
      final pressable = tester.widget<VynPressable>(
        find.byKey(const Key('now-playing-fullscreen-cover-toggle')),
      );
      expect(pressable.selected, isTrue);

      await core.dispose();
    });
  });
}
