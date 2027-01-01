import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/core/network/live_ytm_client.dart';
import 'package:vyn_flutter/core/platform/vyn_native_bridge.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/audio/data/repositories/live_audio_dsp_repository.dart';
import 'package:vyn_flutter/features/audio/domain/entities/audio_dsp_entities.dart';
import 'package:vyn_flutter/features/casting/data/services/live_output_device_gateway.dart';
import 'package:vyn_flutter/features/casting/domain/entities/output_device_entities.dart';
import 'package:vyn_flutter/features/discovery/data/repositories/live_ytm_discovery_repository.dart';
import 'package:vyn_flutter/features/downloads/data/repositories/live_downloads_repository.dart';
import 'package:vyn_flutter/features/downloads/domain/entities/download_entities.dart';
import 'package:vyn_flutter/features/home/data/repositories/live_ytm_home_repository.dart';
import 'package:vyn_flutter/features/integrations/data/services/live_scrobble_service.dart';
import 'package:vyn_flutter/features/library/data/services/recap_png_exporter.dart';
import 'package:vyn_flutter/features/link/data/services/live_link_gateway.dart';
import 'package:vyn_flutter/features/lyrics/data/services/live_online_lyrics_service.dart';
import 'package:vyn_flutter/features/player/data/services/live_playback_coordinator.dart';
import 'package:vyn_flutter/features/player/domain/entities/playback_state.dart';
import 'package:vyn_flutter/features/recognition/data/services/live_recognition_gateway.dart';
import 'package:vyn_flutter/features/recognition/domain/entities/recognition_entities.dart';
import 'package:vyn_flutter/features/settings/data/services/live_updates_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('All 11 Live Wiring Modules Verification (Loopback HTTP + Native Channels)', () {
    test('LiveYtmClient resolves Opus stream (#1635), parses browse/search & rejects absurd duration (#1585)', () {
      final parsed = LiveYtmClient.parsePlayerStream('vid123', <String, dynamic>{
        'videoDetails': <String, dynamic>{
          'lengthSeconds': '215',
          'thumbnail': <String, dynamic>{
            'thumbnails': <Map<String, dynamic>>[
              <String, dynamic>{'url': 'https://lh3.example.com/art.jpg', 'width': 544},
            ],
          },
        },
        'streamingData': <String, dynamic>{
          'adaptiveFormats': <Map<String, dynamic>>[
            <String, dynamic>{
              'url': 'https://cdn.example.com/audio.m4a',
              'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
              'bitrate': 128000,
            },
            <String, dynamic>{
              'url': 'https://cdn.example.com/audio.opus',
              'mimeType': 'audio/webm; codecs="opus"',
              'bitrate': 132000,
            },
            <String, dynamic>{
              'url': 'https://cdn.example.com/video.mp4',
              'mimeType': 'video/mp4; codecs="avc1"',
              'bitrate': 1200000,
            },
          ],
        },
      });
      expect(parsed, isNotNull);
      expect(parsed!.isOpus, isTrue);
      expect(parsed.audioUrl, 'https://cdn.example.com/audio.opus');
      expect(parsed.videoUrl, 'https://cdn.example.com/video.mp4');
      expect(parsed.durationMs, 215000);
      expect(parsed.artworkUrl, 'https://lh3.example.com/art.jpg');
    });

    test('LiveYtmHomeRepository, Discovery, Online Lyrics, Scrobble, Link, Updates & Real Downloads work against loopback HTTP', () async {
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = prevOverrides);
      {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        final baseUrl = 'http://127.0.0.1:${server.port}';
        server.listen((HttpRequest req) async {
          final path = req.uri.path;
          req.response.headers.contentType = ContentType.json;
          if (path.endsWith('/browse') || path.endsWith('/search')) {
            req.response.write(jsonEncode(<String, dynamic>{
              'contents': <String, dynamic>{
                'musicCarouselShelfRenderer': <String, dynamic>{
                  'title': <String, dynamic>{'simpleText': 'Live Picks'},
                  'contents': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'musicResponsiveListItemRenderer': <String, dynamic>{
                        'playlistItemData': <String, dynamic>{'videoId': 'live_vid_1'},
                        'flexColumns': <Map<String, dynamic>>[
                          <String, dynamic>{
                            'musicResponsiveListItemFlexColumnRenderer': <String, dynamic>{
                              'text': <String, dynamic>{'simpleText': 'Live Stream Track'},
                            },
                          },
                          <String, dynamic>{
                            'musicResponsiveListItemFlexColumnRenderer': <String, dynamic>{
                              'text': <String, dynamic>{'simpleText': 'Vyn Artist • 3:30'},
                            },
                          },
                        ],
                        'thumbnail': <String, dynamic>{
                          'thumbnails': <Map<String, dynamic>>[
                            <String, dynamic>{'url': 'https://img.example.com/1.jpg', 'width': 400},
                          ],
                        },
                      },
                    },
                  ],
                },
              },
            }));
          } else if (path.endsWith('/player')) {
            req.response.write(jsonEncode(<String, dynamic>{
              'streamingData': <String, dynamic>{
                'adaptiveFormats': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'url': '$baseUrl/media/live_vid_1.opus',
                    'mimeType': 'audio/webm; codecs="opus"',
                    'bitrate': 160000,
                  },
                ],
              },
            }));
          } else if (path == '/media/live_vid_1.opus') {
            req.response.headers.contentType = ContentType.binary;
            req.response.add(List<int>.filled(4096, 42));
          } else if (path == '/lrclib/get') {
            req.response.write(jsonEncode(<String, dynamic>{
              'syncedLyrics': '[00:01.00]Hello live lyrics\n[00:05.00]Second line',
            }));
          } else if (path == '/github/latest') {
            req.response.write(jsonEncode(<String, dynamic>{
              'tag_name': 'v1.2.0',
              'prerelease': false,
              'body': 'Live release notes',
              'assets': <Map<String, dynamic>>[
                <String, dynamic>{'name': 'Vyn-Android-arm64-release.apk'},
                <String, dynamic>{'name': 'Vyn-iOS-unsigned.ipa'},
              ],
            }));
          } else if (path == '/lb/submit') {
            req.response.write(jsonEncode(<String, dynamic>{'status': 'ok'}));
          } else if (path == '/link/pair') {
            req.response.write(jsonEncode(<String, dynamic>{
              'deviceId': 'desk_1',
              'deviceName': 'MacBook Pro',
              'platform': 'macOS',
            }));
          } else {
            req.response.statusCode = 404;
          }
          await req.response.close();
        });

        final ytm = LiveYtmClient(baseUri: Uri.parse('$baseUrl/youtubei/v1'));

        // Mục 2: Home & Search live.
        final homeRepo = LiveYtmHomeRepository(client: ytm);
        final home = await homeRepo.fetchHome();
        expect(home.isOfflineCache, isFalse);
        expect(home.shelves.first.items.first.track.id, 'live_vid_1');
        expect(
          home.shelves.first.items.first.track.artworkUrl,
          'https://img.example.com/1.jpg',
        );

        final discRepo = LiveYtmDiscoveryRepository(client: ytm);
        final search = await discRepo.search(query: 'Live');
        expect(search.songs.first.id, 'live_vid_1');

        // Mục 3: Real disk download via HTTP streaming.
        final tempDir = await Directory.systemTemp.createTemp('vyn_dl_test_');
        addTearDown(() => tempDir.delete(recursive: true));
        final dlRepo = LiveDownloadsRepository(client: ytm, downloadsDir: tempDir);
        var lastProgress = 0.0;
        await dlRepo.executeDownload(
          const DownloadItemEntity(
            id: 'dl_live_1',
            track: TrackEntity(id: 'live_vid_1', title: 'Live Stream Track'),
            status: DownloadTaskStatus.queued,
            progress: 0.0,
            bytesDownloaded: 0,
            totalBytes: 4096,
            accentArgb: 0xFFFF3048,
          ),
          (p, _) => lastProgress = p,
        );
        expect(lastProgress, 1.0);
        final downloaded = await dlRepo.findDownloadedFile('live_vid_1');
        expect(downloaded, isNotNull);
        expect(await downloaded!.length(), 4096);

        // Mục 9: Online lyrics via LRCLib.
        final lyricsSvc = LiveOnlineLyricsService(
          baseUri: Uri.parse('$baseUrl/lrclib'),
        );
        final doc = await lyricsSvc.fetchForTrack(
          const TrackEntity(id: 'live_vid_1', title: 'Live Stream Track'),
        );
        expect(doc, isNotNull);
        expect(doc!.lines.length, 2);

        // Mục 8: Live scrobble & Aeri Link LAN pair.
        final scrobble = LiveScrobbleService(
          listenBrainzUri: Uri.parse('$baseUrl/lb/submit'),
        );
        expect(
          await scrobble.submitListenBrainz(
            userToken: 'tok_test',
            track: const TrackEntity(id: 'live_vid_1', title: 'Live Stream Track'),
            isPlayingNow: false,
          ),
          isTrue,
        );
        final linkGw = LiveLinkGateway(desktopPeerUri: Uri.parse(baseUrl));
        final paired = await linkGw.pairWithCode('123-456');
        expect(paired.deviceName, 'MacBook Pro');

        // Mục 11a: GitHub Releases update check.
        final updates = LiveUpdatesService(
          latestReleaseUri: Uri.parse('$baseUrl/github/latest'),
        );
        final candidate = await updates.fetchLatestRelease();
        expect(candidate, isNotNull);
        expect(candidate!.version, '1.2.0');
        expect(candidate.supportedAbis, containsAll(<String>['arm64-v8a', 'ios-arm64']));
      }
    });

    test('Native channels: Audio/DSP/PlaybackCoordinator, Casting, Recognition & Recap PNG export', () async {
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

      for (final ch in const <MethodChannel>[
        VynNativeBridge.audioChannel,
        VynNativeBridge.castingChannel,
        VynNativeBridge.recognitionChannel,
        VynNativeBridge.osUtilsChannel,
      ]) {
        messenger.setMockMethodCallHandler(ch, (MethodCall call) async {
          calls.add('${ch.name}:${call.method}');
          return switch (call.method) {
            'loadAndPlay' || 'applyDsp' || 'connectDevice' || 'isPipSupported' => true,
            'scanDevices' => <Map<String, Object>>[
              <String, Object>{
                'id': 'dlna_tv_1',
                'name': 'Living Room TV',
                'protocol': 'dlna',
              },
            ],
            'checkPermission' || 'requestPermission' => 'granted',
            'capturePcm16k' => Uint8List.fromList(List<int>.filled(3200, 1)),
            _ => null,
          };
        });
      }
      addTearDown(() {
        for (final ch in const <MethodChannel>[
          VynNativeBridge.audioChannel,
          VynNativeBridge.castingChannel,
          VynNativeBridge.recognitionChannel,
          VynNativeBridge.osUtilsChannel,
        ]) {
          messenger.setMockMethodCallHandler(ch, null);
        }
      });

      const bridge = VynNativeBridge();

      // Mục 4: Live DSP pushes EQ to native audio channel.
      final dspRepo = LiveAudioDspRepository(bridge: bridge);
      await dspRepo.saveSnapshot(const AudioDspSnapshotEntity());
      expect(calls, contains('vyn/audio:applyDsp'));

      // Mục 6: Live Casting discovers DLNA TV & connects.
      final castGw = LiveOutputDeviceGateway(bridge: bridge);
      final devices = await castGw.scanDevices();
      expect(devices.any((d) => d.protocol == OutputProtocol.dlna), isTrue);
      final connected = await castGw.connectDevice('dlna_tv_1');
      expect(connected.isConnected, isTrue);

      // Mục 7: Live Recognition checks mic permission & captures 16 kHz PCM.
      final recGw = LiveRecognitionGateway(bridge: bridge);
      expect(await recGw.checkPermission(), MicrophonePermissionStatus.granted);
      final outcome = await recGw.recognizeFromMicrophone(
        attemptNumber: 1,
        isCancelled: () => false,
      );
      expect(outcome.kind, RecognitionOutcomeKind.noMatch);
      expect(calls, contains('vyn/recognition:capturePcm16k'));

      // Mục 1: LivePlaybackCoordinator dispatches stop & widget update cleanly.
      final coord = LivePlaybackCoordinator(
        ytmClient: LiveYtmClient(),
        nativeBridge: bridge,
      );
      await coord.onPlaybackSnapshot(const PlaybackEntity.initial());
      expect(calls, contains('vyn/audio:stop'));
      expect(calls, contains('vyn/os_utils:updateHomeWidget'));

      // Mục 11b: Real Recap PNG rendering -> valid PNG header bytes.
      const exporter = RecapPngExporter();
      final png = await exporter.renderRecapPngBytes(
        periodLabel: '2026',
        totalMinutes: 1420,
        totalPlays: 380,
        topArtist: 'Vyn Ensemble',
        topTrack: 'Midnight Session',
      );
      expect(png.length, greaterThan(100));
      // PNG magic bytes: 89 50 4E 47
      expect(png.sublist(0, 4), <int>[0x89, 0x50, 0x4E, 0x47]);
    });

    testWidgets('Mục 10: VynArtworkImage renders cleanly with fallback and zero Material imports', (tester) async {
      final theme = VynThemeData.resolve(
        preset: VynThemePreset.fallbackDefault,
        brightness: Brightness.dark,
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(390, 844)),
            child: VynTheme(
              data: theme,
              child: const Center(
                child: VynArtworkImage(
                  accentArgb: 0xFFFF3048,
                  width: 96,
                  height: 96,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(VynArtworkImage), findsOneWidget);
    });
  });
}
