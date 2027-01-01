import 'dart:async';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/casting/presentation/widgets/vyn_output_device_sheet.dart';
import 'package:vyn_flutter/features/link/presentation/screens/link_screen.dart';
import 'package:vyn_flutter/features/player/presentation/controllers/playback_controller.dart';
import 'package:vyn_flutter/features/player/presentation/screens/now_playing_screen.dart';
import 'package:vyn_flutter/features/recognition/presentation/screens/recognition_screen.dart';
import 'package:vyn_flutter/features/settings/domain/entities/settings_tab.dart';
import 'package:vyn_flutter/features/settings/presentation/providers/settings_providers.dart';
import 'package:vyn_flutter/features/settings/presentation/screens/settings_screen.dart';
import 'package:vyn_flutter/features/settings/presentation/widgets/settings_account_widgets.dart';
import 'package:vyn_flutter/features/transfer/presentation/screens/spotify_transfer_screen.dart';
import 'package:vyn_flutter/features/transfer/presentation/screens/transfer_screen.dart';
import 'package:vyn_flutter/features/transfer/presentation/widgets/vyn_collaborate_dialog.dart';

import 'support/fake_core_gateway.dart';

/// Canonical Phase 13 viewport & accessibility test configuration.
class _ViewportCase {
  const _ViewportCase({
    required this.label,
    required this.size,
    this.textScale = 1.0,
    this.highContrast = false,
    this.reducedTransparency = false,
    this.reduceMotion = false,
    this.textDirection = TextDirection.ltr,
    this.displayFeatures = const <DisplayFeature>[],
    this.viewInsets = EdgeInsets.zero,
  });

  final String label;
  final Size size;
  final double textScale;
  final bool highContrast;
  final bool reducedTransparency;
  final bool reduceMotion;
  final TextDirection textDirection;
  final List<DisplayFeature> displayFeatures;
  final EdgeInsets viewInsets;
}

const Rect _kVerticalHingeRect = Rect.fromLTWH(408, 0, 24, 900);
const Rect _kHorizontalHingeRect = Rect.fromLTWH(0, 388, 744, 24);

const List<_ViewportCase> _kMatrix = <_ViewportCase>[
  _ViewportCase(
    label: '320x568@2.0x HC Vietnamese',
    size: Size(320, 568),
    textScale: 2.0,
    highContrast: true,
    reducedTransparency: true,
  ),
  _ViewportCase(
    label: '844x390 landscape phone',
    size: Size(844, 390),
  ),
  _ViewportCase(
    label: '390x844 true RTL + Reduce Motion',
    size: Size(390, 844),
    textDirection: TextDirection.rtl,
    reduceMotion: true,
  ),
  _ViewportCase(
    label: '744x1133 iPad mini / tablet',
    size: Size(744, 1133),
  ),
  _ViewportCase(
    label: '1366x1024 wide desktop',
    size: Size(1366, 1024),
  ),
  _ViewportCase(
    label: '840x900 foldable vertical hinge',
    size: Size(840, 900),
    displayFeatures: <DisplayFeature>[
      DisplayFeature(
        bounds: _kVerticalHingeRect,
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureHalfOpened,
      ),
    ],
  ),
  _ViewportCase(
    label: '744x800 foldable horizontal tabletop hinge',
    size: Size(744, 800),
    displayFeatures: <DisplayFeature>[
      DisplayFeature(
        bounds: _kHorizontalHingeRect,
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureHalfOpened,
      ),
    ],
  ),
];

const String _kLongVietnameseTitle =
    'Danh sách phát nhạc Việt Nam tuyển chọn chất lượng cao dành cho đêm mưa Sài Gòn';

Widget _buildMatrixHarness({
  required _ViewportCase vp,
  required Widget child,
  List<Override> overrides = const <Override>[],
}) {
  final theme = VynThemeData.resolve(
    preset: VynThemePreset.fallbackDefault,
    brightness: Brightness.dark,
    highContrast: vp.highContrast,
    reducedTransparency: vp.reducedTransparency,
    reduceMotion: vp.reduceMotion,
  );
  return ProviderScope(
    key: UniqueKey(),
    overrides: overrides,
    child: Directionality(
      textDirection: vp.textDirection,
      child: MediaQuery(
        data: MediaQueryData(
          size: vp.size,
          textScaler: TextScaler.linear(vp.textScale),
          disableAnimations: vp.reduceMotion,
          highContrast: vp.highContrast,
          displayFeatures: vp.displayFeatures,
          viewInsets: vp.viewInsets,
        ),
        child: VynTheme(
          data: theme,
          child: Navigator(
            onGenerateRoute: (_) => PageRouteBuilder<void>(
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              pageBuilder: (_, _, _) => child,
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _pumpViewport(
  WidgetTester tester,
  _ViewportCase vp,
  Widget child, {
  List<Override> overrides = const <Override>[],
}) async {
  tester.view.physicalSize = vp.size;
  tester.view.devicePixelRatio = 1.0;
  await tester.pumpWidget(
    _buildMatrixHarness(vp: vp, child: child, overrides: overrides),
  );
  await tester.pumpAndSettle();
}

void _assertNoInteractiveControlCrossesRect(
  WidgetTester tester,
  Rect hingeRect,
  String contextLabel,
) {
  final pressables = find.byType(VynPressable);
  for (final element in pressables.evaluate()) {
    final renderBox = element.renderObject;
    if (renderBox is! RenderBox || !renderBox.hasSize) continue;
    final topLeft = renderBox.localToGlobal(Offset.zero);
    var visibleRect = topLeft & renderBox.size;
    if (visibleRect.isEmpty) continue;

    // Clip against ancestor Scrollable viewports so off-screen scrolled children
    // inside a pane's SingleChildScrollView are not mistaken for visible overlap.
    element.visitAncestorElements((ancestor) {
      if (ancestor.widget is Scrollable) {
        final scrollBox = ancestor.renderObject;
        if (scrollBox is RenderBox && scrollBox.hasSize) {
          final clip = scrollBox.localToGlobal(Offset.zero) & scrollBox.size;
          visibleRect = visibleRect.intersect(clip);
        }
      }
      return true;
    });
    if (visibleRect.width <= 0.0 || visibleRect.height <= 0.0) continue;

    final overlap = visibleRect.intersect(hingeRect);
    final crosses = overlap.width > 1.0 && overlap.height > 1.0;
    expect(
      crosses,
      isFalse,
      reason:
          '[$contextLabel] Visible VynPressable $visibleRect must not cross foldable hinge $hingeRect',
    );
  }
}

void main() {
  group('Phase 13 — Responsive, Foldable & A11y Matrix across all new surfaces', () {
    testWidgets(
      'SpotifyTransferScreen (setup + resumable + Vietnamese + vertical & horizontal hinge)',
      (tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final vp in _kMatrix) {
          final gw = FakeCoreGateway()
            ..spotifyAccountState = const SpotifyAccountEntity(
              signedIn: true,
              name: 'Nguyễn Văn Kiên — $_kLongVietnameseTitle',
              library: [
                SpotifyLibraryEntity(
                  kind: 'playlist',
                  id: 'pl-vn-1',
                  name: _kLongVietnameseTitle,
                  count: 128,
                ),
              ],
            )
            ..scriptedResumable = const TransferResumableEntity(
              sourceKind: 'playlist',
              sourceId: 'pl-vn-1',
              name: _kLongVietnameseTitle,
              searched: 42,
              total: 128,
            );

          await _pumpViewport(
            tester,
            vp,
            SpotifyTransferScreen(onBack: () {}),
            overrides: [coreGatewayProvider.overrideWithValue(gw)],
          );

          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow/exception in SpotifyTransferScreen (${vp.label})',
          );
          expect(
            find.byKey(const Key('spotify-transfer-resumable')),
            findsOneWidget,
            reason: 'Resumable banner visible (${vp.label})',
          );

          if (vp.displayFeatures.isNotEmpty) {
            final hingeRect = vp.displayFeatures.first.bounds;
            if (hingeRect == _kVerticalHingeRect) {
              expect(
                find.byKey(const Key('spotify-transfer-hinge-spacer')),
                findsOneWidget,
              );
            } else {
              expect(
                find.byKey(
                  const Key('spotify-transfer-horizontal-hinge-spacer'),
                ),
                findsOneWidget,
              );
            }
            _assertNoInteractiveControlCrossesRect(
              tester,
              hingeRect,
              'SpotifyTransferScreen setup (${vp.label})',
            );
          }
          await gw.dispose();
        }
      },
    );

    testWidgets(
      'SpotifyTransferScreen job phases (progress, review, done, failed) at 320x568@2.0x HC, landscape & hinges',
      (tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final phases = <String, TransferJobEntity>{
          'progress': const TransferJobEntity(
            phase: 'searching',
            name: _kLongVietnameseTitle,
            readDone: 40,
            readTotal: 100,
            found: 32,
            unsure: 5,
            missing: 3,
            paused: false,
          ),
          'review': const TransferJobEntity(
            phase: 'review',
            name: _kLongVietnameseTitle,
            doubts: [
              TransferDoubtEntity(
                index: 0,
                title: _kLongVietnameseTitle,
                artists: ['Nghệ sĩ độc lập Việt Nam'],
                candidates: [
                  TrackEntity(
                    id: 'yt-1',
                    title: 'Phiên bản phòng thu chính thức',
                    artists: [
                      ArtistLinkEntity(name: 'Nghệ sĩ độc lập Việt Nam'),
                    ],
                  ),
                ],
                decision: 'keep',
              ),
            ],
          ),
          'done': const TransferJobEntity(
            phase: 'done',
            name: _kLongVietnameseTitle,
            summary: TransferSummaryEntity(
              added: 42,
              already: 3,
              duplicates: 1,
              playlists: ['pl-1'],
            ),
          ),
          'failed': const TransferJobEntity(
            phase: 'failed',
            name: _kLongVietnameseTitle,
            failed: 'Mất kết nối mạng khi lưu danh sách phát lên YouTube Music.',
          ),
        };

        final criticalViewports = <_ViewportCase>[
          _kMatrix[0], // 320x568@2.0x HC
          _kMatrix[1], // 844x390 landscape
          _kMatrix[5], // vertical hinge
          _kMatrix[6], // horizontal hinge
        ];

        for (final entry in phases.entries) {
          for (final vp in criticalViewports) {
            final gw = FakeCoreGateway()..scriptedTransferJob = entry.value;
            await _pumpViewport(
              tester,
              vp,
              SpotifyTransferScreen(onBack: () {}),
              overrides: [coreGatewayProvider.overrideWithValue(gw)],
            );
            expect(
              tester.takeException(),
              isNull,
              reason:
                  'SpotifyTransferScreen phase=${entry.key} (${vp.label}) overflow',
            );
            if (vp.displayFeatures.isNotEmpty) {
              _assertNoInteractiveControlCrossesRect(
                tester,
                vp.displayFeatures.first.bounds,
                'SpotifyTransferScreen phase=${entry.key} (${vp.label})',
              );
            }
            await gw.dispose();
          }
        }
      },
    );

    testWidgets(
      'CookiePasteDialog (Google & Spotify) across full matrix + open keyboard + foldable hinges',
      (tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final vp in _kMatrix) {
          // Simulate software keyboard open on landscape phone to verify scrollability.
          final effectiveVp = vp.size == const Size(844, 390)
              ? _ViewportCase(
                  label: '${vp.label} + IME',
                  size: vp.size,
                  viewInsets: const EdgeInsets.only(bottom: 160),
                )
              : vp;

          for (final isSpotify in [false, true]) {
            await _pumpViewport(
              tester,
              effectiveVp,
              Builder(
                builder: (context) => VynPressable(
                  key: const Key('open-cookie-dialog-btn'),
                  semanticLabel: 'Open cookie dialog',
                  onPressed: () {
                    if (isSpotify) {
                      unawaited(showSpotifyCookiePasteDialog(context));
                    } else {
                      unawaited(showCookiePasteDialog(context));
                    }
                  },
                  child: const Text('Open'),
                ),
              ),
            );

            await tester.tap(find.byKey(const Key('open-cookie-dialog-btn')));
            await tester.pumpAndSettle();

            expect(
              tester.takeException(),
              isNull,
              reason:
                  'CookieDialog (spotify=$isSpotify) failed on ${effectiveVp.label}',
            );
            expect(
              find.byKey(const Key('cookie-paste-dialog')),
              findsOneWidget,
            );

            if (effectiveVp.displayFeatures.isNotEmpty) {
              final hingeRect = effectiveVp.displayFeatures.first.bounds;
              final dialogRect = tester.getRect(
                find.byKey(const Key('cookie-paste-dialog')),
              );
              final overlap = dialogRect.intersect(hingeRect);
              expect(
                overlap.width > 1.0 && overlap.height > 1.0,
                isFalse,
                reason:
                    'CookieDialog $dialogRect must not cross hinge $hingeRect (${effectiveVp.label})',
              );
            }
          }
        }
      },
    );

    testWidgets(
      'Settings > Connections (Spotify signed-out & signed-in + library list) across matrix',
      (tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final signedIn in [false, true]) {
          for (final vp in _kMatrix) {
            final gw = FakeCoreGateway()
              ..spotifyAccountState = signedIn
                  ? const SpotifyAccountEntity(
                      signedIn: true,
                      name: 'Kiên Spotify',
                      library: [
                        SpotifyLibraryEntity(
                          kind: 'playlist',
                          id: 'pl-1',
                          name: _kLongVietnameseTitle,
                          count: 55,
                        ),
                      ],
                    )
                  : const SpotifyAccountEntity.signedOut();

            await _pumpViewport(
              tester,
              vp,
              Consumer(
                builder: (context, ref, _) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    ref
                        .read(settingsControllerProvider.notifier)
                        .selectTab(SettingsTabKind.connections);
                  });
                  return SettingsScreen(onBack: () {});
                },
              ),
              overrides: [coreGatewayProvider.overrideWithValue(gw)],
            );

            expect(
              tester.takeException(),
              isNull,
              reason:
                  'Settings > Connections (signedIn=$signedIn) on ${vp.label}',
            );
            expect(
              find.byKey(const Key('settings-spotify-connection-card')),
              findsOneWidget,
            );
            if (signedIn) {
              expect(
                find.byKey(const Key('settings-spotify-library-list')),
                findsOneWidget,
              );
            }
            await gw.dispose();
          }
        }
      },
    );

    testWidgets(
      'RecognitionScreen, LinkScreen, TransferScreen across full matrix incl. vertical & horizontal hinges',
      (tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final screenBuilders = <String, Widget Function()>{
          'RecognitionScreen': () => RecognitionScreen(onBack: () {}),
          'LinkScreen': () => LinkScreen(onBack: () {}),
          'TransferScreen': () => TransferScreen(onBack: () {}),
        };

        for (final entry in screenBuilders.entries) {
          for (final vp in _kMatrix) {
            final gw = FakeCoreGateway();
            await _pumpViewport(
              tester,
              vp,
              entry.value(),
              overrides: [coreGatewayProvider.overrideWithValue(gw)],
            );
            expect(
              tester.takeException(),
              isNull,
              reason: '${entry.key} failed on ${vp.label}',
            );
            if (vp.displayFeatures.isNotEmpty) {
              _assertNoInteractiveControlCrossesRect(
                tester,
                vp.displayFeatures.first.bounds,
                '${entry.key} (${vp.label})',
              );
            }
            await gw.dispose();
          }
        }
      },
    );

    testWidgets(
      'VynCollaborateDialog & VynOutputDevicePanel across full matrix without overflow',
      (tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final vp in _kMatrix) {
          final gw = FakeCoreGateway();

          await _pumpViewport(
            tester,
            vp,
            Center(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: VynCollaborateDialog(
                  playlistId: 'pl-vn',
                  playlistTitle: _kLongVietnameseTitle,
                  onClose: () {},
                ),
              ),
            ),
            overrides: [coreGatewayProvider.overrideWithValue(gw)],
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'VynCollaborateDialog failed on ${vp.label}',
          );

          await _pumpViewport(
            tester,
            vp,
            Center(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: VynOutputDevicePanel(onClose: () {}),
              ),
            ),
            overrides: [coreGatewayProvider.overrideWithValue(gw)],
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'VynOutputDevicePanel failed on ${vp.label}',
          );
          await gw.dispose();
        }
      },
    );

    testWidgets(
      'NowPlayingScreen (normal + Full-screen cover ON) across full matrix incl. foldable hinges',
      (tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const sampleTrack = TrackEntity(
          id: 'trk-p13',
          title: _kLongVietnameseTitle,
          artists: [ArtistLinkEntity(name: 'Ban Nhạc Độc Lập Sài Gòn')],
        );

        for (final vp in _kMatrix) {
          final gw = FakeCoreGateway();
          await _pumpViewport(
            tester,
            vp,
            NowPlayingScreen(onCollapse: () {}),
            overrides: [
              coreGatewayProvider.overrideWithValue(gw),
              playbackProvider.overrideWith(
                (ref) => PlaybackStateNotifier()
                  ..apply(
                    const PlaybackEntity(
                      revision: 1,
                      lifecycle: OwnerLifecycle.active,
                      generation: 1,
                      trackEpoch: 1,
                      status: PlaybackStatus.playing,
                      currentIndex: 0,
                      currentTrack: sampleTrack,
                      variant: MediaVariant.music,
                      positionMs: 12000,
                      durationMs: 245000,
                      observedMonotonicMs: 12000,
                      rate: 1.0,
                      volume: 0.85,
                      repeat: PlaybackRepeatMode.off,
                      shuffled: false,
                      abLoop: null,
                      artworkRevision: 1,
                      artworkRef: null,
                      uiAttached: true,
                      lastError: null,
                    ),
                  ),
              ),
            ],
          );

          expect(
            tester.takeException(),
            isNull,
            reason: 'NowPlayingScreen default failed on ${vp.label}',
          );

          // Toggle Full-screen cover ON when visible on the Song tab.
          final fullCoverBtn = find.byKey(
            const Key('now-playing-fullscreen-cover-toggle'),
          );
          if (fullCoverBtn.evaluate().isNotEmpty) {
            await tester.ensureVisible(fullCoverBtn);
            await tester.tap(fullCoverBtn);
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason:
                  'NowPlayingScreen with Full-screen cover ON failed on ${vp.label}',
            );
            final backdrop = tester.widget<AnimatedOpacity>(
              find.byKey(const Key('now-playing-fullscreen-cover-backdrop')),
            );
            expect(backdrop.opacity, 1.0);
          }

          if (vp.displayFeatures.isNotEmpty) {
            _assertNoInteractiveControlCrossesRect(
              tester,
              vp.displayFeatures.first.bounds,
              'NowPlayingScreen (${vp.label})',
            );
          }
          await gw.dispose();
        }
      },
    );
  });

  group('Phase 13 — Motion, Liquid Glass, Touch Targets & Semantics Audit', () {
    testWidgets(
      'VynMotion honors OS disableAnimations and VynTheme.reduceMotion (0ms + linear)',
      (tester) async {
        Duration? osReducedDur;
        Curve? osReducedCurve;
        Duration? themeReducedDur;
        Curve? themeReducedCurve;
        Duration? normalDur;

        // 1. OS disableAnimations = true
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: VynTheme(
                data: VynThemeData.resolve(
                  preset: VynThemePreset.fallbackDefault,
                  brightness: Brightness.dark,
                ),
                child: Builder(
                  builder: (context) {
                    osReducedDur = VynMotion.resolveDuration(
                      context,
                      VynMotionTokens.tabSwitch,
                    );
                    osReducedCurve = VynMotion.resolveCurve(
                      context,
                      VynCurves.springSettle,
                    );
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );
        expect(osReducedDur, Duration.zero);
        expect(osReducedCurve, Curves.linear);

        // 2. VynTheme.reduceMotion = true (even when OS disableAnimations = false)
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(disableAnimations: false),
              child: VynTheme(
                data: VynThemeData.resolve(
                  preset: VynThemePreset.fallbackDefault,
                  brightness: Brightness.dark,
                  reduceMotion: true,
                ),
                child: Builder(
                  builder: (context) {
                    themeReducedDur = VynMotion.resolveDuration(
                      context,
                      VynMotionTokens.sheetSettle,
                    );
                    themeReducedCurve = VynMotion.resolveCurve(
                      context,
                      VynCurves.enter,
                    );
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );
        expect(themeReducedDur, Duration.zero);
        expect(themeReducedCurve, Curves.linear);

        // 3. Normal motion
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(disableAnimations: false),
              child: VynTheme(
                data: VynThemeData.resolve(
                  preset: VynThemePreset.fallbackDefault,
                  brightness: Brightness.dark,
                ),
                child: Builder(
                  builder: (context) {
                    normalDur = VynMotion.resolveDuration(
                      context,
                      VynMotionTokens.tabSwitch,
                    );
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );
        expect(normalDur, VynMotionTokens.tabSwitch);
      },
    );

    testWidgets(
      'VynGlassSurface prevents nested BackdropFilter & falls back to opaque WCAG AA/AAA',
      (tester) async {
        // 1. Nested VynGlassSurface -> strictly <= 1 BackdropFilter
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: VynTheme(
              data: VynThemeData.resolve(
                preset: VynThemePreset.fallbackDefault,
                brightness: Brightness.dark,
              ),
              child: const VynGlassSurface(
                role: VynGlassRole.sheet,
                child: VynGlassSurface(
                  role: VynGlassRole.floatingControl,
                  child: VynGlassSurface(
                    role: VynGlassRole.contextMenu,
                    child: Text('Nested'),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(find.byType(BackdropFilter), findsOneWidget);

        // 2. Reduced Transparency -> 0 BackdropFilter + opaque AA contrast >= 4.5:1
        final rtTheme = VynThemeData.resolve(
          preset: VynThemePreset.fallbackDefault,
          brightness: Brightness.dark,
          reducedTransparency: true,
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: VynTheme(
              data: rtTheme,
              child: const VynGlassSurface(
                role: VynGlassRole.sheet,
                child: Text('Opaque RT'),
              ),
            ),
          ),
        );
        expect(find.byType(BackdropFilter), findsNothing);
        expect(rtTheme.colors.surfaceElevated.a, 1.0);
        expect(
          VynContrastUtils.contrastRatio(
            rtTheme.colors.textPrimary,
            rtTheme.colors.surfaceElevated,
          ),
          greaterThanOrEqualTo(4.5),
        );

        // 3. High Contrast -> 0 BackdropFilter + opaque AAA contrast >= 7.0:1
        final hcTheme = VynThemeData.resolve(
          preset: VynThemePreset.fallbackDefault,
          brightness: Brightness.dark,
          highContrast: true,
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: VynTheme(
              data: hcTheme,
              child: const VynGlassSurface(
                role: VynGlassRole.sheet,
                child: Text('Opaque HC'),
              ),
            ),
          ),
        );
        expect(find.byType(BackdropFilter), findsNothing);
        expect(hcTheme.colors.surfaceElevated.a, 1.0);
        expect(
          VynContrastUtils.contrastRatio(
            hcTheme.colors.textPrimary,
            hcTheme.colors.surfaceElevated,
          ),
          greaterThanOrEqualTo(7.0),
        );
      },
    );

    testWidgets(
      'VynPressable with semanticLabel enforces ExcludeSemantics and >= 44pt/48dp touch targets',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: VynTheme(
                data: VynThemeData.resolve(
                  preset: VynThemePreset.fallbackDefault,
                  brightness: Brightness.dark,
                ),
                child: Center(
                  child: VynPressable(
                    key: const Key('audit-pressable'),
                    semanticLabel: 'Play track',
                    onPressed: () {},
                    // Intentionally pass a raw Text child WITHOUT manual ExcludeSemantics.
                    child: const Text('Play'),
                  ),
                ),
              ),
            ),
          );

          final size = tester.getSize(find.byKey(const Key('audit-pressable')));
          final expectedMin =
              VynTouchTarget.minLogicalSize(defaultTargetPlatform);
          expect(expectedMin, greaterThanOrEqualTo(44.0));
          expect(size.width, greaterThanOrEqualTo(expectedMin));
          expect(size.height, greaterThanOrEqualTo(expectedMin));

          // Semantics node carries ONLY 'Play track' (no duplicated 'Play').
          final semantics = tester.getSemantics(
            find.byKey(const Key('audit-pressable')),
          );
          expect(semantics.label, 'Play track');
          expect(
            find.descendant(
              of: find.byKey(const Key('audit-pressable')),
              matching: find.byType(ExcludeSemantics),
            ),
            findsOneWidget,
          );
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'Zero rebuilds under 20 ticks of 10 Hz playbackPositionProvider across Phase 11-12 & SpotifyTransfer surfaces',
      (tester) async {
        final gw = FakeCoreGateway();
        addTearDown(gw.dispose);

        late ProviderContainer container;
        int spotifyBuilds = 0;
        int recognitionBuilds = 0;
        int linkBuilds = 0;
        int transferBuilds = 0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [coreGatewayProvider.overrideWithValue(gw)],
            child: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return Directionality(
                  textDirection: TextDirection.ltr,
                  child: VynTheme(
                    data: VynThemeData.resolve(
                      preset: VynThemePreset.fallbackDefault,
                      brightness: Brightness.dark,
                    ),
                    child: Column(
                      children: [
                        Expanded(
                          child: Builder(
                            builder: (_) {
                              spotifyBuilds++;
                              return SpotifyTransferScreen(onBack: () {});
                            },
                          ),
                        ),
                        Expanded(
                          child: Builder(
                            builder: (_) {
                              recognitionBuilds++;
                              return RecognitionScreen(onBack: () {});
                            },
                          ),
                        ),
                        Expanded(
                          child: Builder(
                            builder: (_) {
                              linkBuilds++;
                              return LinkScreen(onBack: () {});
                            },
                          ),
                        ),
                        Expanded(
                          child: Builder(
                            builder: (_) {
                              transferBuilds++;
                              return TransferScreen(onBack: () {});
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final prevRebuildCallback = debugOnRebuildDirtyWidget;
        int watchedRebuilds = 0;
        debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
          final w = e.widget;
          if (w is SpotifyTransferScreen ||
              w is RecognitionScreen ||
              w is LinkScreen ||
              w is TransferScreen) {
            watchedRebuilds++;
          }
          prevRebuildCallback?.call(e, builtOnce);
        };
        addTearDown(() => debugOnRebuildDirtyWidget = prevRebuildCallback);

        final initialSpotify = spotifyBuilds;
        final initialRec = recognitionBuilds;
        final initialLink = linkBuilds;
        final initialTransfer = transferBuilds;

        // Emit 20 position ticks at 10 Hz (2 seconds of playback).
        final posNotifier = container.read(playbackPositionProvider.notifier);
        for (var i = 1; i <= 20; i++) {
          posNotifier.apply(
            PlaybackPositionEntity(
              generation: 1,
              positionMs: i * 100,
              durationMs: 240000,
              observedMonotonicMs: 1000 + i * 100,
              rate: 1.0,
              isPlaying: true,
            ),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }

        expect(watchedRebuilds, 0);
        expect(spotifyBuilds, initialSpotify);
        expect(recognitionBuilds, initialRec);
        expect(linkBuilds, initialLink);
        expect(transferBuilds, initialTransfer);
      },
    );
  });
}
