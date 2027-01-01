import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/app.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/design_system/design_system.dart';

class _MatrixFakeGateway implements CoreGateway {
  _MatrixFakeGateway({this.initialTitle = 'Smoke Song'});

  final String initialTitle;

  @override
  Future<SessionBootstrapEntity> initializeSession({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  }) async =>
      const SessionBootstrapEntity(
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
  Future<CommandAckEntity> restoreSession({int cmdId = 0}) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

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
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> play({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> pause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> togglePlayPause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> seek(
    int positionMs, {
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> nextTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> previousTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> moveTrack({
    required int from,
    required int gap,
    int cmdId = 0,
    int? expectedRevision,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> removeTrack({
    required int index,
    int cmdId = 0,
    int? expectedRevision,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> setRepeat(
    PlaybackRepeatMode mode, {
    int cmdId = 0,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> setMobileShuffle(
    MobileShuffleMode mode, {
    required int seed,
    int cmdId = 0,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> sendLifecycle(
    AppLifecycleSignal signal, {
    int cmdId = 0,
  }) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<CommandAckEntity> saveSession({int cmdId = 0}) async =>
      const CommandAckEntity(status: CommandAckStatus.accepted, revision: 1);

  @override
  Future<int> observedPcmFrames() async => 0;

  @override
  Stream<CoreDomainEvent> watchEvents({int capacity = 64}) =>
      Stream<CoreDomainEvent>.fromIterable([
        PlaybackEvent(
          PlaybackEntity(
            revision: 2,
            lifecycle: OwnerLifecycle.active,
            generation: 1,
            trackEpoch: 1,
            status: PlaybackStatus.playing,
            currentIndex: 0,
            currentTrack: TrackEntity(id: 'aaa12345678', title: initialTitle),
            variant: MediaVariant.music,
            positionMs: 42150,
            durationMs: 245000,
            observedMonotonicMs: 100,
            rate: 1.0,
            volume: 1.0,
            repeat: PlaybackRepeatMode.off,
            shuffled: false,
            abLoop: null,
            artworkRevision: 0,
            artworkRef: null,
            uiAttached: true,
            lastError: null,
          ),
        ),
        QueueEvent(
          QueueEntity(
            revision: 2,
            currentIndex: 0,
            repeat: PlaybackRepeatMode.off,
            shuffled: false,
            items: [
              QueueItemEntity(index: 0, trackId: 'a', title: initialTitle),
              const QueueItemEntity(
                index: 1,
                trackId: 'b',
                title: 'Đêm nay mưa rơi trên phố nhỏ đầy kỷ niệm',
              ),
            ],
          ),
        ),
      ]);

  @override
  Stream<CoreSnapshot> watch() => const Stream<CoreSnapshot>.empty();

  @override
  Future<bool> shutdown() async => true;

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

  @override
  Future<AccountStatusEntity> signInWithCookie(String cookie) async =>
      const AccountStatusEntity.signedOut();

  @override
  Future<AccountStatusEntity> signOutAccount() async =>
      const AccountStatusEntity.signedOut();

  @override
  Future<AccountStatusEntity> accountStatus() async =>
      const AccountStatusEntity.signedOut();
}

void main() {
  group('Liquid Glass Surface, Tint Preservation, Nested Guard & Fallbacks', () {
    testWidgets(
      'preserves full glassTint backing across light/dark frosted gradients, blocks nested BackdropFilter, and honors disabled glass',
      (tester) async {
        for (final brightness in Brightness.values) {
          final theme = VynThemeData.resolve(
            preset: VynThemePreset.fallbackDefault,
            brightness: brightness,
          );
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: VynTheme(
                data: theme,
                child: const VynGlassSurface(
                  key: Key('outer-glass'),
                  role: VynGlassRole.navigationDock,
                  child: VynGlassSurface(
                    key: Key('inner-glass'),
                    role: VynGlassRole.floatingControl,
                    child: SizedBox(width: 80, height: 48),
                  ),
                ),
              ),
            ),
          );

          // Single BackdropFilter: nested glass never stacks a second GPU blur.
          expect(find.byType(BackdropFilter), findsOneWidget);

          // Outer frosted BoxDecoration composites sheen over glassTint so bottom
          // 76% carries full `colors.glassTint` (never discarded to 0x00000000).
          final outerDecorated = tester.widget<DecoratedBox>(
            find
                .descendant(
                  of: find.byKey(const Key('outer-glass')),
                  matching: find.byType(DecoratedBox),
                )
                .first,
          );
          final boxDec = outerDecorated.decoration as BoxDecoration;
          expect(boxDec.color, isNull);
          final gradient = boxDec.gradient as LinearGradient;
          expect(gradient.colors.last, equals(theme.colors.glassTint));
          expect(gradient.colors.last.a, greaterThan(0.4));
        }

        // Disabled glass preset (`chrome.glass == 0`) or explicit `blurSigma: 0` -> 0 BackdropFilter.
        final noGlassPreset = VynThemePreset.tryParseJsonString('''
        {
          "id": "no-glass",
          "name": "No Glass",
          "chrome": {"glass": 0.0},
          "app": {"glass": {"bar": [20, 1, 1]}}
        }
        ''')!;
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: VynTheme(
              data: VynThemeData.resolve(
                preset: noGlassPreset,
                brightness: Brightness.dark,
              ),
              child: const VynGlassSurface(
                role: VynGlassRole.navigationDock,
                child: SizedBox(width: 80, height: 48),
              ),
            ),
          ),
        );
        expect(find.byType(BackdropFilter), findsNothing);

        // Reduced Transparency & High Contrast -> 0 BackdropFilter opaque fallback.
        for (final (rt, hc) in const [(true, false), (false, true)]) {
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: VynTheme(
                data: VynThemeData.resolve(
                  preset: VynThemePreset.fallbackDefault,
                  brightness: Brightness.dark,
                  reducedTransparency: rt,
                  highContrast: hc,
                ),
                child: const VynGlassSurface(
                  role: VynGlassRole.navigationDock,
                  child: SizedBox(width: 80, height: 48),
                ),
              ),
            ),
          );
          expect(find.byType(BackdropFilter), findsNothing);
        }
      },
    );
  });

  group('Motion Tokens, Keyboard Focus & Foldable Two-Pane Primitives', () {
    test('breakpoints and platform touch targets match RESPONSIVE_SPEC.md', () {
      expect(VynLayoutClass.fromWidth(320), VynLayoutClass.xCompact);
      expect(VynLayoutClass.fromWidth(359), VynLayoutClass.xCompact);
      expect(VynLayoutClass.fromWidth(360), VynLayoutClass.compact);
      expect(VynLayoutClass.fromWidth(479), VynLayoutClass.compact);
      expect(VynLayoutClass.fromWidth(480), VynLayoutClass.medium);
      expect(VynLayoutClass.fromWidth(599), VynLayoutClass.medium);
      expect(VynLayoutClass.fromWidth(600), VynLayoutClass.expanded);
      expect(VynLayoutClass.fromWidth(839), VynLayoutClass.expanded);
      expect(VynLayoutClass.fromWidth(840), VynLayoutClass.large);
      expect(VynLayoutClass.fromWidth(1199), VynLayoutClass.large);
      expect(VynLayoutClass.fromWidth(1200), VynLayoutClass.xLarge);
      expect(VynLayoutClass.fromWidth(1366), VynLayoutClass.xLarge);

      expect(VynTouchTarget.minLogicalSize(TargetPlatform.iOS), 44.0);
      expect(VynTouchTarget.minLogicalSize(TargetPlatform.macOS), 44.0);
      expect(VynTouchTarget.minLogicalSize(TargetPlatform.android), 48.0);
    });

    testWidgets('VynPressable honors keyboard focus ring, Enter/Space activation, touch target & Reduce Motion',
        (tester) async {
      var taps = 0;
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      late Duration reducedDuration;

      final theme = VynThemeData.resolve(
        preset: VynThemePreset.fallbackDefault,
        brightness: Brightness.dark,
      );

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: VynTheme(
              data: theme,
              child: Builder(
                builder: (context) {
                  reducedDuration = VynMotion.resolveDuration(
                    context,
                    VynMotionTokens.tabSwitch,
                  );
                  return Center(
                    child: VynPressable(
                      key: const Key('pressable-target'),
                      focusNode: focusNode,
                      semanticLabel: 'Play sample',
                      onPressed: () => taps++,
                      child: VynIcon.id(
                        VynIconId.play,
                        size: 16.0,
                        excludeFromSemantics: true,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      expect(reducedDuration, Duration.zero);
      final targetSize = tester.getSize(find.byKey(const Key('pressable-target')));
      final expectedMin = VynTouchTarget.minLogicalSize(defaultTargetPlatform);
      expect(targetSize.width, greaterThanOrEqualTo(expectedMin));
      expect(targetSize.height, greaterThanOrEqualTo(expectedMin));

      // Focus & activate via Enter and Space keys.
      focusNode.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(taps, 2);

      // Rapid pointer taps never blocked by animations.
      await tester.tap(find.byKey(const Key('pressable-target')));
      await tester.tap(find.byKey(const Key('pressable-target')));
      expect(taps, 4);
    });

    testWidgets('VynTwoPaneLayout handles horizontal tabletop fold (postureHalfOpened)',
        (tester) async {
      tester.view.physicalSize = const Size(744, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      const tabletopFold = DisplayFeature(
        bounds: Rect.fromLTRB(0, 380, 744, 412),
        type: DisplayFeatureType.fold,
        state: DisplayFeatureState.postureHalfOpened,
      );
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(
            size: Size(744, 800),
            displayFeatures: [tabletopFold],
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: VynTwoPaneLayout(
              startPane: SizedBox(key: Key('top-pane')),
              endPane: SizedBox(key: Key('bottom-pane')),
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('vyn-horizontal-hinge-spacer')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('vyn-horizontal-hinge-spacer'))).height,
        32.0,
      );
      expect(tester.getSize(find.byKey(const Key('top-pane'))).height, 380.0);
      expect(tester.getSize(find.byKey(const Key('bottom-pane'))).height, 388.0);
    });
  });

  group('Responsive Matrix, True RTL & Foldable Hinge on VynApp Shell', () {
    const longVietnameseTitle =
        'Bản giao hưởng mùa thu trên những con phố mưa dài vô tận giữa lòng Hà Nội (Phiên bản phòng thu 2026)';

    Future<void> pumpViewport(
      WidgetTester tester, {
      required Size size,
      TextScaler textScaler = TextScaler.noScaling,
      TextDirection textDirection = TextDirection.ltr,
      EdgeInsets padding = EdgeInsets.zero,
      List<DisplayFeature> displayFeatures = const [],
      bool highContrast = false,
      bool disableAnimations = false,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final gw = _MatrixFakeGateway(initialTitle: longVietnameseTitle);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [coreGatewayProvider.overrideWithValue(gw)],
          child: MediaQuery(
            data: MediaQueryData(
              size: size,
              padding: padding,
              textScaler: textScaler,
              displayFeatures: displayFeatures,
              highContrast: highContrast,
              disableAnimations: disableAnimations,
            ),
            child: VynApp(textDirectionOverride: textDirection),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
    }

    testWidgets('320x568 xCompact phone + 2.0x text scale + long Vietnamese title: zero overflow & 44/48px targets',
        (tester) async {
      await pumpViewport(
        tester,
        size: const Size(320, 568),
        textScaler: const TextScaler.linear(2.0),
      );
      expect(find.byKey(const Key('vyn-bottom-dock')), findsOneWidget);
      expect(find.byKey(const Key('vyn-mini-player')), findsOneWidget);
      expect(find.textContaining('Bản giao hưởng mùa thu'), findsOneWidget);

      // Verify OS 2.0x text scaler propagates without clamping down or accumulating.
      final homeElement = tester.element(find.byKey(const Key('tab-home')));
      expect(MediaQuery.textScalerOf(homeElement).scale(16.0), 32.0);

      final minTarget = VynTouchTarget.minLogicalSize(defaultTargetPlatform);
      for (final key in const [
        Key('nav-home'),
        Key('nav-explore'),
        Key('nav-search'),
        Key('nav-library'),
      ]) {
        final box = tester.getSize(find.byKey(key));
        expect(box.height, greaterThanOrEqualTo(minTarget));
        expect(box.width, greaterThanOrEqualTo(minTarget));
      }
    });

    testWidgets('390x844 compact phone runs in TRUE RTL with mirrored nav order',
        (tester) async {
      await pumpViewport(
        tester,
        size: const Size(390, 844),
        textDirection: TextDirection.rtl,
      );
      final homeElement = tester.element(find.byKey(const Key('tab-home')));
      expect(Directionality.of(homeElement), TextDirection.rtl);

      // In true RTL, Home tab sits physically to the RIGHT of Library tab.
      final homeX = tester.getCenter(find.byKey(const Key('nav-home'))).dx;
      final libraryX = tester.getCenter(find.byKey(const Key('nav-library'))).dx;
      expect(homeX, greaterThan(libraryX));

      await tester.tap(find.byKey(const Key('nav-library')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tab-library')), findsOneWidget);
    });

    testWidgets('744x1133 expanded tablet switches to navigation rail with tablet typography',
        (tester) async {
      await pumpViewport(tester, size: const Size(744, 1133));
      expect(find.byKey(const Key('vyn-nav-rail')), findsOneWidget);
      expect(find.byKey(const Key('vyn-bottom-dock')), findsNothing);

      final titleText = tester.widget<Text>(find.byKey(const Key('tab-home')));
      expect(titleText.style?.fontSize, 31.0);
    });

    testWidgets('1366x1024 xLarge tablet renders sidebar + collapsible right Queue glass pane (LTR & true RTL)',
        (tester) async {
      await pumpViewport(tester, size: const Size(1366, 1024));
      expect(find.byKey(const Key('vyn-nav-sidebar')), findsOneWidget);
      expect(find.byKey(const Key('vyn-secondary-queue-pane')), findsOneWidget);
      expect(
        find.text('Đêm nay mưa rơi trên phố nhỏ đầy kỷ niệm'),
        findsOneWidget,
      );

      // Collapse & re-expand right Queue pane cleanly across animated frames.
      await tester.tap(find.byKey(const Key('vyn-toggle-queue-pane')));
      await tester.pumpAndSettle();
      expect(
        find.text('Đêm nay mưa rơi trên phố nhỏ đầy kỷ niệm'),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('vyn-toggle-queue-pane')));
      await tester.pumpAndSettle();
      expect(
        find.text('Đêm nay mưa rơi trên phố nhỏ đầy kỷ niệm'),
        findsOneWidget,
      );

      // True RTL on xLarge tablet: sidebar sits on the physical RIGHT with 12px outer margin.
      await pumpViewport(
        tester,
        size: const Size(1366, 1024),
        textDirection: TextDirection.rtl,
      );
      final sidebarRect = tester.getRect(find.byKey(const Key('vyn-nav-sidebar')));
      final queueRect = tester.getRect(
        find.byKey(const Key('vyn-secondary-queue-pane')),
      );
      expect(sidebarRect.left, greaterThan(queueRect.right));
      expect(1366.0 - sidebarRect.right, closeTo(12.0, 0.5));
      expect(queueRect.left, closeTo(12.0, 0.5));
    });

    testWidgets('asymmetric foldable vertical hinge with SafeArea inset aligns pixel-perfectly in LTR & RTL, and narrow hinge falls back to bottom dock',
        (tester) async {
      // Asymmetric hinge at global x=[340, 372] with left SafeArea cutout=40px.
      const asymmetricHinge = DisplayFeature(
        bounds: Rect.fromLTRB(340, 0, 372, 844),
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureFlat,
      );
      for (final dir in TextDirection.values) {
        await pumpViewport(
          tester,
          size: const Size(820, 844),
          padding: const EdgeInsets.only(left: 40),
          textDirection: dir,
          displayFeatures: const [asymmetricHinge],
        );
        final spacerRect = tester.getRect(
          find.byKey(const Key('vyn-hinge-spacer')),
        );
        expect(spacerRect.left, closeTo(340.0, 0.5), reason: 'aligned in $dir');
        expect(spacerRect.right, closeTo(372.0, 0.5), reason: 'aligned in $dir');
      }

      // Narrow vertical hinge (left pane 120px < 180px) safely falls back to phone bottom dock.
      const narrowHinge = DisplayFeature(
        bounds: Rect.fromLTRB(120, 0, 140, 844),
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureFlat,
      );
      await pumpViewport(
        tester,
        size: const Size(400, 844),
        displayFeatures: const [narrowHinge],
      );
      expect(find.byKey(const Key('vyn-bottom-dock')), findsOneWidget);
      expect(find.byKey(const Key('vyn-nav-sidebar')), findsNothing);
    });

    testWidgets('OS High Contrast + Disable Animations turns off BackdropFilter blur cleanly',
        (tester) async {
      await pumpViewport(
        tester,
        size: const Size(390, 844),
        highContrast: true,
        disableAnimations: true,
      );
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });
}
