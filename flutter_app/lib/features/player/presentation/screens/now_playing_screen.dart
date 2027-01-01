import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../../casting/domain/entities/output_device_entities.dart';
import '../../../casting/presentation/providers/output_device_providers.dart';
import '../../../casting/presentation/widgets/vyn_output_device_sheet.dart';
import '../../domain/entities/advanced_player_entities.dart';
import '../../domain/entities/playback_state.dart';
import '../providers/advanced_player_providers.dart';
import '../widgets/vyn_comments_pane.dart';
import '../widgets/vyn_playback_tools_sheet.dart';
import '../widgets/vyn_related_pane.dart';
import '../widgets/vyn_seek_bar.dart';
import '../widgets/vyn_video_stage.dart';

/// Active content pane inside Now Playing (`MIGRATION_PLAN.md` §2.5, §7.5;
/// `FEATURE_PARITY.md` `NpTab` 5 variants).
/// Karaoke is strictly a separate pane on the same audio clock.
enum NowPlayingPaneTab { song, karaoke, queue, related, comments }

/// Hoisted active Now Playing tab so collapsing/re-expanding Now Playing
/// preserves the user's selected pane (`FEATURE_PARITY.md`).
final nowPlayingActiveTabProvider = StateProvider<NowPlayingPaneTab>(
  (ref) => NowPlayingPaneTab.song,
);

/// Shared `PageStorageBucket` so scroll offsets across Song, Karaoke, Related,
/// and Comments survive tab switches and mini-player collapse/expand cycles.
final nowPlayingPageStorageBucketProvider = Provider<PageStorageBucket>(
  (ref) => PageStorageBucket(),
);

/// Full Vyn Now Playing studio screen (`frontend-design` + `impeccable` Experience mode).
///
/// - Phone (`< 680` without wide foldable split): centered studio column with
///   Song / Karaoke / Queue switcher, constrained artwork square, title + artist +
///   animated Favorite heart, isolated [VynSeekBar], and full 5-control transport
///   deck (non-color-only Shuffle & Repeat 1).
/// - Tablet & Foldable (`>= 680`, wide vertical hinge, or horizontal tabletop fold
///   via [VynTwoPaneLayout]): Artwork + metadata + seek + transport on the start pane,
///   Karaoke/Lyrics or Queue on the end pane — keeping artwork & controls completely
///   off physical foldable hinges with zero transport overflow at every breakpoint.
class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({
    super.key,
    this.onCollapse,
    this.onOpenAudioDsp,
    this.onOpenArtist,
    this.onHeaderDragStart,
    this.onHeaderDragUpdate,
    this.onHeaderDragEnd,
    this.onHeaderDragCancel,
    this.karaokePaneBuilder,
    this.queuePaneBuilder,
  });

  final VoidCallback? onCollapse;
  final VoidCallback? onOpenAudioDsp;
  final ValueChanged<String>? onOpenArtist;
  final GestureDragStartCallback? onHeaderDragStart;
  final GestureDragUpdateCallback? onHeaderDragUpdate;
  final GestureDragEndCallback? onHeaderDragEnd;
  final GestureDragCancelCallback? onHeaderDragCancel;
  final WidgetBuilder? karaokePaneBuilder;
  final WidgetBuilder? queuePaneBuilder;

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  bool _toolsOpen = false;
  bool _outputOpen = false;
  bool _fullScreenCover = false;

  @override
  Widget build(BuildContext context) {
    final parentTheme = VynTheme.of(context);
    final playback = ref.watch(playbackProvider);
    final actionState = ref.watch(playbackActionsProvider);
    final adv = ref.watch(advancedPlaybackProvider);
    final activeTab = ref.watch(nowPlayingActiveTabProvider);
    final pageBucket = ref.watch(nowPlayingPageStorageBucketProvider);
    final track = playback.currentTrack;
    final hasTrack = track != null;
    final isPlaying = playback.status == PlaybackStatus.playing;
    final isLiked = actionState.isLiked(track?.id);

    if (adv.isInFullscreen) {
      // Only register a local PopScope on standalone `/now-playing`; when hosted
      // inside `VynExpandablePlayerHost`, the host owns system Back routing to
      // prevent double-popping both fullscreen and Now Playing together.
      if (widget.onHeaderDragStart != null) {
        return const VynVideoFullscreenOverlay();
      }
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            ref.read(advancedPlaybackProvider.notifier).exitVideoFullscreen();
          }
        },
        child: const VynVideoFullscreenOverlay(),
      );
    }

    final accentSeed = parentTheme.artworkAccent ?? parentTheme.colors.accent;
    final bgTop = parentTheme.highContrast
        ? parentTheme.colors.background
        : Color.lerp(accentSeed, parentTheme.colors.background, 0.84)!;
    final bgBottom = parentTheme.colors.background;
    final coverFadeDur = VynMotion.resolveDuration(
      context,
      VynMotionTokens.contentCrossfade,
    );
    final coverFadeCurve = VynMotion.resolveCurve(context, VynCurves.standard);

    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return DecoratedBox(
      key: const Key('screen-now-playing'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [bgTop, bgBottom],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Upstream `#123` / `#124`: borderless full-screen cover wash that
          // fades seamlessly into `colors.background` with zero hard seam and
          // preserves WCAG AA/AAA foreground legibility + Reduce Motion.
          IgnorePointer(
            child: AnimatedOpacity(
              key: const Key('now-playing-fullscreen-cover-backdrop'),
              duration: coverFadeDur,
              curve: coverFadeCurve,
              opacity: _fullScreenCover ? 1.0 : 0.0,
              child: _fullScreenCover
                  ? _FullScreenCoverBackdrop(
                      accentSeed: accentSeed,
                      theme: parentTheme,
                    )
                  : const SizedBox.shrink(),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final hinge = VynHingeGeometry.fromContext(
                  context,
                  constraints,
                  containerOrigin: safeOrigin,
                );
                final layoutClass = hinge.layoutClass;
                final theme = parentTheme.withTabletMetrics(layoutClass.isTablet);
                final hPad = layoutClass.horizontalPadding;
                // Require >= 290px for the direction-aware primary pane on vertical splits
                // (and >= 680px on flat tablets) so Android 48dp 5-button transport never
                // overflows at 600px or asymmetric RTL/LTR folds.
                final isRtl = Directionality.of(context) == TextDirection.rtl;
                final startPaneWidth = isRtl
                    ? hinge.rightPaneWidth
                    : hinge.leftPaneWidth;
                final endPaneWidth = isRtl
                    ? hinge.leftPaneWidth
                    : hinge.rightPaneWidth;
                final useVerticalSplit =
                    hinge.hasVerticalSplit &&
                    startPaneWidth >= 290.0 &&
                    endPaneWidth >= 220.0;
                // Account for the ~64px top bar above VynTwoPaneLayout so horizontal
                // tabletop folds stay in sync with VynTwoPaneLayout's 160px floor.
                final useHorizontalSplit =
                    hinge.hasHorizontalSplit &&
                    hinge.topPaneHeight >= 228.0 &&
                    hinge.bottomPaneHeight >= 180.0;
                final useSplit =
                    useVerticalSplit ||
                    useHorizontalSplit ||
                    (!hinge.hasVerticalSplit && constraints.maxWidth >= 680.0);

                return VynTheme(
                  data: theme,
                  child: PageStorage(
                    bucket: pageBucket,
                    child: DefaultTextStyle(
                      style: theme.typography.body,
                      child: Column(
                        children: [
                          _buildTopBar(
                            context,
                            theme: theme,
                            hPad: hPad,
                            activeTab: activeTab,
                            useSplit: useSplit,
                            useVerticalSplit: useVerticalSplit,
                            startPaneWidth: startPaneWidth,
                            hingeWidth: hinge.hingeWidth,
                            endPaneWidth: endPaneWidth,
                          ),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, bodyConstraints) {
                                final topBarHeight =
                                    (constraints.maxHeight -
                                            bodyConstraints.maxHeight)
                                        .clamp(0.0, constraints.maxHeight);
                                final bodyOrigin = Offset(
                                  safeOrigin.dx,
                                  safeOrigin.dy + topBarHeight,
                                );
                                return useSplit
                                    ? _buildTwoPaneBody(
                                        context,
                                        theme: theme,
                                        hPad: hPad,
                                        activeTab: activeTab,
                                        isHorizontalSplit:
                                            useHorizontalSplit &&
                                            !useVerticalSplit,
                                        containerOrigin: bodyOrigin,
                                        playback: playback,
                                        adv: adv,
                                        track: track,
                                        hasTrack: hasTrack,
                                        isPlaying: isPlaying,
                                        isLiked: isLiked,
                                      )
                                    : _buildPhoneBody(
                                        context,
                                        theme: theme,
                                        hPad: hPad,
                                        activeTab: activeTab,
                                        maxHeight: constraints.maxHeight,
                                        maxWidth: constraints.maxWidth,
                                        playback: playback,
                                        adv: adv,
                                        track: track,
                                        hasTrack: hasTrack,
                                        isPlaying: isPlaying,
                                        isLiked: isLiked,
                                      );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context, {
    required VynThemeData theme,
    required double hPad,
    required NowPlayingPaneTab activeTab,
    required bool useSplit,
    required bool useVerticalSplit,
    required double startPaneWidth,
    required double hingeWidth,
    required double endPaneWidth,
  }) {
    final tabs = useSplit
        ? const [
            NowPlayingPaneTab.karaoke,
            NowPlayingPaneTab.queue,
            NowPlayingPaneTab.related,
            NowPlayingPaneTab.comments,
          ]
        : NowPlayingPaneTab.values;
    final effectiveTab = useSplit && activeTab == NowPlayingPaneTab.song
        ? NowPlayingPaneTab.karaoke
        : activeTab;

    final collapseButton = VynPressable(
      key: const Key('now-playing-collapse'),
      semanticLabel: 'Collapse Now Playing',
      borderRadius: 999.0,
      onPressed: widget.onCollapse,
      child: VynIcon.id(
        VynIconId.chevronDown,
        size: 24.0,
        color: theme.colors.textPrimary,
        excludeFromSemantics: true,
      ),
    );

    final tabSwitcher = SingleChildScrollView(
      key: const Key('now-playing-tab-bar'),
      scrollDirection: Axis.horizontal,
      child: VynGlassSurface(
        role: VynGlassRole.floatingControl,
        borderRadius: BorderRadius.circular(999.0),
        padding: const EdgeInsets.all(3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final tab in tabs)
              _NowPlayingModePill(
                tab: tab,
                selected: effectiveTab == tab,
                onTap: () =>
                    ref.read(nowPlayingActiveTabProvider.notifier).state = tab,
              ),
          ],
        ),
      ),
    );

    // On vertical foldable splits, place Collapse strictly inside the start pane
    // and the 4-tab switcher strictly inside the end pane so zero interactive
    // controls cross the physical hinge dead-zone (`MIGRATION_PLAN.md` §7.5).
    final Widget barContent;
    if (useVerticalSplit) {
      barContent = Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: startPaneWidth,
              child: Padding(
                padding: EdgeInsetsDirectional.only(start: hPad, end: 8),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: collapseButton,
                ),
              ),
            ),
            SizedBox(
              key: const Key('now-playing-topbar-hinge-spacer'),
              width: hingeWidth,
            ),
            SizedBox(
              width: endPaneWidth,
              child: Padding(
                padding: EdgeInsetsDirectional.only(start: 8, end: hPad),
                child: Align(
                  alignment: AlignmentDirectional.center,
                  child: tabSwitcher,
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      barContent = Padding(
        padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 8),
        child: Row(
          children: [
            collapseButton,
            const SizedBox(width: 6),
            Expanded(
              child: Align(
                alignment: useSplit
                    ? AlignmentDirectional.center
                    : AlignmentDirectional.centerStart,
                child: tabSwitcher,
              ),
            ),
            if (useSplit) const SizedBox(width: 48, height: 48),
          ],
        ),
      );
    }

    return GestureDetector(
      key: const Key('now-playing-drag-header'),
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: widget.onHeaderDragStart,
      onVerticalDragUpdate: widget.onHeaderDragUpdate,
      onVerticalDragEnd: widget.onHeaderDragEnd,
      onVerticalDragCancel: widget.onHeaderDragCancel,
      child: barContent,
    );
  }

  Widget _buildPhoneBody(
    BuildContext context, {
    required VynThemeData theme,
    required double hPad,
    required NowPlayingPaneTab activeTab,
    required double maxHeight,
    required double maxWidth,
    required PlaybackEntity playback,
    required AdvancedPlaybackStateEntity adv,
    required TrackEntity? track,
    required bool hasTrack,
    required bool isPlaying,
    required bool isLiked,
  }) {
    final switchDur = VynMotion.resolveDuration(
      context,
      VynMotionTokens.contentCrossfade,
    );
    final curve = VynMotion.resolveCurve(context, VynCurves.standard);

    final artSide = math.min(
      (maxWidth - hPad * 2).clamp(140.0, 320.0),
      (maxHeight * 0.36).clamp(132.0, 320.0),
    );

    return Column(
      children: [
        Expanded(
          child: AnimatedSwitcher(
            duration: switchDur,
            switchInCurve: curve,
            switchOutCurve: curve,
            child: switch (activeTab) {
              NowPlayingPaneTab.song => SingleChildScrollView(
                key: const PageStorageKey<String>('now-playing-song-scroll'),
                padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (adv.canSwitchToVideo) const VynSongVideoSwitch(),
                        _buildToolsToggleButton(theme),
                        _buildOutputToggleButton(theme),
                        _buildFullScreenCoverButton(theme),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (adv.errorMessage != null || adv.statusNotice != null) ...[
                      _buildAdvStatusBanner(theme: theme, adv: adv),
                      const SizedBox(height: 10),
                    ],
                    if (_toolsOpen) ...[
                      VynPlaybackToolsPanel(
                        onClose: () => setState(() => _toolsOpen = false),
                        onOpenAudioDsp: widget.onOpenAudioDsp,
                      ),
                      const SizedBox(height: 12),
                    ] else if (_outputOpen) ...[
                      VynOutputDevicePanel(
                        onClose: () => setState(() => _outputOpen = false),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Center(
                      child: adv.isShowingVideo
                          ? VynVideoStage(
                              width: (maxWidth - hPad * 2).clamp(180.0, 380.0),
                              height: artSide,
                            )
                          : _NowPlayingArtwork(
                              side: artSide,
                              theme: theme,
                            ),
                    ),
                    const SizedBox(height: 20),
                    _buildTrackHeader(
                      theme: theme,
                      track: track,
                      hasTrack: hasTrack,
                      isLiked: isLiked,
                      hideSecondaryMetadata: adv.hideSecondaryMetadata,
                    ),
                  ],
                ),
              ),
              NowPlayingPaneTab.karaoke => Padding(
                key: const ValueKey<NowPlayingPaneTab>(
                  NowPlayingPaneTab.karaoke,
                ),
                padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 8),
                child: _buildKaraokeSlot(context, theme),
              ),
              NowPlayingPaneTab.queue => Padding(
                key: const ValueKey<NowPlayingPaneTab>(NowPlayingPaneTab.queue),
                padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 8),
                child: _buildQueueSlot(context, theme),
              ),
              NowPlayingPaneTab.related => Padding(
                key: const ValueKey<NowPlayingPaneTab>(
                  NowPlayingPaneTab.related,
                ),
                padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 8),
                child: const VynRelatedPane(),
              ),
              NowPlayingPaneTab.comments => Padding(
                key: const ValueKey<NowPlayingPaneTab>(
                  NowPlayingPaneTab.comments,
                ),
                padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 8),
                child: const VynCommentsPane(),
              ),
            },
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const VynSeekBar(),
              const SizedBox(height: 10),
              _buildTransportDeck(
                theme: theme,
                playback: playback,
                hasTrack: hasTrack,
                isPlaying: isPlaying,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTwoPaneBody(
    BuildContext context, {
    required VynThemeData theme,
    required double hPad,
    required NowPlayingPaneTab activeTab,
    required bool isHorizontalSplit,
    required Offset containerOrigin,
    required PlaybackEntity playback,
    required AdvancedPlaybackStateEntity adv,
    required TrackEntity? track,
    required bool hasTrack,
    required bool isPlaying,
    required bool isLiked,
  }) {
    final rightTab = activeTab == NowPlayingPaneTab.song
        ? NowPlayingPaneTab.karaoke
        : activeTab;

    final startPane = LayoutBuilder(
      builder: (context, paneConstraints) {
        final panePad = paneConstraints.maxWidth < 320.0 ? 12.0 : hPad;
        final artSide = math.min(
          (paneConstraints.maxWidth - panePad * 2).clamp(140.0, 320.0),
          (paneConstraints.maxHeight * 0.40).clamp(140.0, 320.0),
        );
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: panePad, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (adv.canSwitchToVideo) const VynSongVideoSwitch(),
                  _buildToolsToggleButton(theme),
                  _buildOutputToggleButton(theme),
                  _buildFullScreenCoverButton(theme),
                ],
              ),
              const SizedBox(height: 10),
              if (adv.errorMessage != null || adv.statusNotice != null) ...[
                _buildAdvStatusBanner(theme: theme, adv: adv),
                const SizedBox(height: 10),
              ],
              if (_toolsOpen) ...[
                VynPlaybackToolsPanel(
                  onClose: () => setState(() => _toolsOpen = false),
                  onOpenAudioDsp: widget.onOpenAudioDsp,
                ),
                const SizedBox(height: 12),
              ] else if (_outputOpen) ...[
                VynOutputDevicePanel(
                  onClose: () => setState(() => _outputOpen = false),
                ),
                const SizedBox(height: 12),
              ],
              Center(
                child: adv.isShowingVideo
                    ? VynVideoStage(
                        width: (paneConstraints.maxWidth - panePad * 2).clamp(
                          180.0,
                          380.0,
                        ),
                        height: artSide,
                      )
                    : _NowPlayingArtwork(side: artSide, theme: theme),
              ),
              const SizedBox(height: 18),
              _buildTrackHeader(
                theme: theme,
                track: track,
                hasTrack: hasTrack,
                isLiked: isLiked,
                hideSecondaryMetadata: adv.hideSecondaryMetadata,
              ),
              const SizedBox(height: 14),
              const VynSeekBar(),
              const SizedBox(height: 10),
              _buildTransportDeck(
                theme: theme,
                playback: playback,
                hasTrack: hasTrack,
                isPlaying: isPlaying,
              ),
            ],
          ),
        );
      },
    );

    final endPane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        isHorizontalSplit ? hPad : 0,
        8,
        hPad,
        16,
      ),
      child: VynGlassSurface(
        role: VynGlassRole.sheet,
        padding: const EdgeInsets.all(14.0),
        child: switch (rightTab) {
          NowPlayingPaneTab.queue => _buildQueueSlot(context, theme),
          NowPlayingPaneTab.related => const VynRelatedPane(),
          NowPlayingPaneTab.comments => const VynCommentsPane(),
          NowPlayingPaneTab.song ||
          NowPlayingPaneTab.karaoke => _buildKaraokeSlot(context, theme),
        },
      ),
    );

    return VynTwoPaneLayout(
      startFraction: 0.48,
      minPaneWidth: 290.0,
      containerOrigin: containerOrigin,
      startPane: startPane,
      endPane: endPane,
    );
  }

  Widget _buildFullScreenCoverButton(VynThemeData theme) {
    return VynPressable(
      key: const Key('now-playing-fullscreen-cover-toggle'),
      selected: _fullScreenCover,
      semanticLabel: _fullScreenCover
          ? 'Disable full-screen cover'
          : 'Enable full-screen cover',
      borderRadius: 999.0,
      onPressed: () => setState(() => _fullScreenCover = !_fullScreenCover),
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _fullScreenCover
                ? theme.colors.surfaceElevated
                : theme.colors.surface,
            borderRadius: BorderRadius.circular(999.0),
            border: Border.all(
              color: _fullScreenCover
                  ? (theme.highContrast
                        ? theme.colors.textPrimary
                        : theme.colors.accent)
                  : theme.colors.divider,
              width: (_fullScreenCover || theme.highContrast) ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VynIcon.id(
                  VynIconId.maximize2,
                  size: 16,
                  color: _fullScreenCover
                      ? (theme.highContrast
                            ? theme.colors.textPrimary
                            : theme.colors.accent)
                      : theme.colors.textPrimary,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    _fullScreenCover ? 'Full cover: On' : 'Full cover',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.caption.copyWith(
                      color: theme.colors.textPrimary,
                      fontWeight: _fullScreenCover
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOutputToggleButton(VynThemeData theme) {
    final output = ref.watch(outputDeviceControllerProvider);
    final active = output.activeDevice;
    final isRemote = output.isCastingRemotely;
    final iconId = switch (active?.protocol) {
      OutputProtocol.airPlay => VynIconId.airplay,
      OutputProtocol.chromecast ||
      OutputProtocol.dlna ||
      OutputProtocol.fCast => VynIconId.cast,
      _ => VynIconId.monitorSpeaker,
    };
    final activeHighlight = _outputOpen || isRemote;

    return VynPressable(
      key: const Key('now-playing-output-toggle'),
      selected: activeHighlight,
      semanticLabel: _outputOpen
          ? 'Close output devices'
          : (isRemote && active != null
                ? 'Output devices, casting to ${active.name}'
                : 'Open output devices and casting'),
      borderRadius: 999.0,
      onPressed: () => setState(() {
        _outputOpen = !_outputOpen;
        if (_outputOpen) _toolsOpen = false;
      }),
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: activeHighlight
                ? theme.colors.surfaceElevated
                : theme.colors.surface,
            borderRadius: BorderRadius.circular(999.0),
            border: Border.all(
              color: activeHighlight
                  ? (theme.highContrast
                        ? theme.colors.textPrimary
                        : theme.colors.accent)
                  : theme.colors.divider,
              width: (activeHighlight || theme.highContrast) ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VynIcon.id(
                  iconId,
                  size: 16,
                  color: activeHighlight
                      ? (theme.highContrast
                            ? theme.colors.textPrimary
                            : theme.colors.accent)
                      : theme.colors.textPrimary,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    isRemote && active != null ? active.name : 'Devices',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.caption.copyWith(
                      color: theme.colors.textPrimary,
                      fontWeight: activeHighlight
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToolsToggleButton(VynThemeData theme) {
    return VynPressable(
      key: const Key('now-playing-tools-toggle'),
      selected: _toolsOpen,
      semanticLabel: _toolsOpen
          ? 'Close playback tools'
          : 'Open playback tools',
      borderRadius: 999.0,
      onPressed: () => setState(() {
        _toolsOpen = !_toolsOpen;
        if (_toolsOpen) _outputOpen = false;
      }),
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _toolsOpen
                ? theme.colors.surfaceElevated
                : theme.colors.surface,
            borderRadius: BorderRadius.circular(999.0),
            border: Border.all(
              color: _toolsOpen
                  ? (theme.highContrast
                        ? theme.colors.textPrimary
                        : theme.colors.accent)
                  : theme.colors.divider,
              width: (_toolsOpen || theme.highContrast) ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VynIcon.id(
                  VynIconId.settingsSliders,
                  variant: _toolsOpen
                      ? VynIconVariant.selected
                      : VynIconVariant.outline,
                  size: 16.0,
                  color: _toolsOpen
                      ? theme.colors.accent
                      : theme.colors.textPrimary,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 6),
                Text(
                  'Tools',
                  maxLines: 1,
                  softWrap: false,
                  style: theme.typography.caption.copyWith(
                    color: theme.colors.textPrimary,
                    fontWeight: _toolsOpen ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAdvStatusBanner({
    required VynThemeData theme,
    required AdvancedPlaybackStateEntity adv,
  }) {
    final isError = adv.errorMessage != null;
    final msg = adv.errorMessage ?? adv.statusNotice ?? '';
    return DecoratedBox(
      key: isError
          ? const Key('now-playing-adv-error')
          : const Key('now-playing-adv-notice'),
      decoration: BoxDecoration(
        color: theme.colors.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isError ? theme.colors.error : theme.colors.accent,
          width: theme.highContrast ? 1.5 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                msg,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.caption.copyWith(
                  color: theme.colors.textPrimary,
                ),
              ),
            ),
            VynPressable(
              semanticLabel: 'Dismiss player notice',
              borderRadius: 999,
              onPressed: () =>
                  ref.read(advancedPlaybackProvider.notifier).dismissNotice(),
              child: VynIcon.id(
                VynIconId.x,
                size: 15,
                color: theme.colors.textPrimary,
                excludeFromSemantics: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrackHeader({
    required VynThemeData theme,
    required TrackEntity? track,
    required bool hasTrack,
    required bool isLiked,
    bool hideSecondaryMetadata = false,
  }) {
    final title = track?.title ?? 'Nothing playing';
    final artist = track != null && track.artistLine.isNotEmpty
        ? track.artistLine
        : 'Pick any local session from Home to start listening';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                key: const Key('now-playing-title'),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.sectionTitle,
              ),
              if (!hideSecondaryMetadata) ...[
                const SizedBox(height: 4),
                if (widget.onOpenArtist != null &&
                    track != null &&
                    track.artists.any((a) => a.id != null && a.id!.isNotEmpty))
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (var i = 0; i < track.artists.length; i++)
                        if (track.artists[i].id != null &&
                            track.artists[i].id!.isNotEmpty)
                          VynPressable(
                            key: Key('now-playing-artist-${track.artists[i].id}'),
                            semanticLabel: 'Open artist ${track.artists[i].name}',
                            borderRadius: 8,
                            onPressed: () =>
                                widget.onOpenArtist!(track.artists[i].id!),
                            child: ExcludeSemantics(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 2,
                                ),
                                child: Text(
                                  track.artists[i].name,
                                  key: i == 0
                                      ? const Key('now-playing-artist')
                                      : null,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.typography.artist.copyWith(
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                              ),
                            ),
                          )
                        else
                          Text(
                            track.artists[i].name,
                            key: i == 0
                                ? const Key('now-playing-artist')
                                : null,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.artist,
                          ),
                    ],
                  )
                else
                  Text(
                    artist,
                    key: const Key('now-playing-artist'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.artist,
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        VynPressable(
          key: const Key('now-playing-like'),
          semanticLabel: isLiked ? 'Remove from likes' : 'Save to likes',
          selected: isLiked,
          enabled: hasTrack,
          borderRadius: 999.0,
          onPressed: track != null
              ? () => ref
                    .read(playbackActionsProvider.notifier)
                    .toggleLike(track.id)
              : null,
          child: VynAnimatedIcon(
            kind: VynAnimatedIconKind.heartFavorite,
            active: isLiked,
            enabled: hasTrack,
            size: 24.0,
            excludeFromSemantics: true,
          ),
        ),
      ],
    );
  }

  Widget _buildTransportDeck({
    required VynThemeData theme,
    required PlaybackEntity playback,
    required bool hasTrack,
    required bool isPlaying,
  }) {
    final actions = ref.read(playbackActionsProvider.notifier);
    final repeatActive = playback.repeat != PlaybackRepeatMode.off;
    final repeatOne = playback.repeat == PlaybackRepeatMode.one;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        VynPressable(
          key: const Key('now-playing-shuffle'),
          semanticLabel: playback.shuffled ? 'Shuffle active' : 'Shuffle',
          selected: playback.shuffled,
          enabled: hasTrack,
          borderRadius: 999.0,
          onPressed: hasTrack ? () => unawaited(actions.toggleShuffle()) : null,
          child: VynAnimatedIcon(
            kind: VynAnimatedIconKind.shuffleState,
            active: playback.shuffled,
            enabled: hasTrack,
            size: 22.0,
            excludeFromSemantics: true,
          ),
        ),
        VynPressable(
          key: const Key('now-playing-previous'),
          semanticLabel: 'Previous track',
          enabled: hasTrack,
          borderRadius: 999.0,
          onPressed: hasTrack ? () => unawaited(actions.previousTrack()) : null,
          child: VynIcon.id(
            VynIconId.skipBack,
            enabled: hasTrack,
            size: 26.0,
            excludeFromSemantics: true,
          ),
        ),
        VynPressable(
          key: const Key('now-playing-play-pause'),
          semanticLabel: isPlaying ? 'Pause' : 'Play',
          enabled: hasTrack,
          borderRadius: 999.0,
          minTouchTarget: 62.0,
          onPressed: hasTrack
              ? () => unawaited(actions.togglePlayPause())
              : null,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: hasTrack
                  ? theme.colors.accent
                  : theme.colors.disabledSurface,
              shape: BoxShape.circle,
            ),
            child: SizedBox(
              width: 62,
              height: 62,
              child: Center(
                child: VynAnimatedIcon(
                  kind: VynAnimatedIconKind.playPause,
                  active: isPlaying,
                  enabled: hasTrack,
                  size: 28.0,
                  color: hasTrack ? theme.colors.onAccent : null,
                  excludeFromSemantics: true,
                ),
              ),
            ),
          ),
        ),
        VynPressable(
          key: const Key('now-playing-next'),
          semanticLabel: 'Next track',
          enabled: hasTrack,
          borderRadius: 999.0,
          onPressed: hasTrack ? () => unawaited(actions.nextTrack()) : null,
          child: VynIcon.id(
            VynIconId.skipForward,
            enabled: hasTrack,
            size: 26.0,
            excludeFromSemantics: true,
          ),
        ),
        VynPressable(
          key: const Key('now-playing-repeat'),
          semanticLabel: !repeatActive
              ? 'Repeat off'
              : (repeatOne ? 'Repeat one active' : 'Repeat all active'),
          selected: repeatActive,
          enabled: hasTrack,
          borderRadius: 999.0,
          onPressed: hasTrack
              ? () => unawaited(actions.cycleRepeatMode())
              : null,
          child: VynAnimatedIcon(
            kind: VynAnimatedIconKind.repeatState,
            active: repeatActive,
            repeatOne: repeatOne,
            enabled: hasTrack,
            size: 22.0,
            excludeFromSemantics: true,
          ),
        ),
      ],
    );
  }

  Widget _buildKaraokeSlot(BuildContext context, VynThemeData theme) {
    if (widget.karaokePaneBuilder != null) {
      return KeyedSubtree(
        key: const Key('now-playing-karaoke-slot'),
        child: widget.karaokePaneBuilder!(context),
      );
    }
    return SingleChildScrollView(
      key: const Key('now-playing-karaoke-slot'),
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Text(
          'Synced lyrics load on the single playback clock.',
          textAlign: TextAlign.center,
          style: theme.typography.bodySmall,
        ),
      ),
    );
  }

  Widget _buildQueueSlot(BuildContext context, VynThemeData theme) {
    if (widget.queuePaneBuilder != null) {
      return KeyedSubtree(
        key: const Key('now-playing-queue-slot'),
        child: widget.queuePaneBuilder!(context),
      );
    }
    return SingleChildScrollView(
      key: const Key('now-playing-queue-slot'),
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Text(
          'Up next queue.',
          textAlign: TextAlign.center,
          style: theme.typography.bodySmall,
        ),
      ),
    );
  }
}

class _NowPlayingModePill extends StatelessWidget {
  const _NowPlayingModePill({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final NowPlayingPaneTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final label = switch (tab) {
      NowPlayingPaneTab.song => 'Song',
      NowPlayingPaneTab.karaoke => 'Karaoke',
      NowPlayingPaneTab.queue => 'Queue',
      NowPlayingPaneTab.related => 'Related',
      NowPlayingPaneTab.comments => 'Comments',
    };
    final duration = VynMotion.resolveDuration(
      context,
      VynMotionTokens.chipToggle,
    );
    final curve = VynMotion.resolveCurve(context, VynCurves.standard);

    return VynPressable(
      key: Key('now-playing-tab-${tab.name}'),
      semanticLabel: label,
      selected: selected,
      borderRadius: 999.0,
      onPressed: onTap,
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: duration,
          curve: curve,
          decoration: BoxDecoration(
            color: selected ? theme.colors.accent : const Color(0x00000000),
            borderRadius: BorderRadius.circular(999.0),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: theme.typography.bodySmall.copyWith(
              color: selected
                  ? theme.colors.onAccent
                  : theme.colors.textSecondary,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _NowPlayingArtwork extends StatelessWidget {
  const _NowPlayingArtwork({required this.side, required this.theme});

  final double side;
  final VynThemeData theme;

  @override
  Widget build(BuildContext context) {
    final seed = theme.artworkAccent ?? theme.colors.accent;
    final top = Color.lerp(seed, const Color(0xFF1A1622), 0.42)!;
    final bottom = Color.lerp(seed, const Color(0xFF0A080E), 0.78)!;
    final ink = VynContrastUtils.onColorFor(
      Color.lerp(top, bottom, 0.5)!,
      highContrast: theme.highContrast,
    );
    final radius = theme.radii.cover.clamp(12.0, 28.0);

    return DecoratedBox(
      key: const Key('now-playing-artwork'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, bottom],
        ),
        border: Border.all(color: theme.colors.glassBorder, width: 1.0),
        boxShadow: theme.highContrast
            ? null
            : const [
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 32,
                  offset: Offset(0, 14),
                ),
              ],
      ),
      child: SizedBox(
        width: side,
        height: side,
        child: Center(
          child: VynIcon.id(
            VynIconId.disc3,
            size: (side * 0.28).clamp(32.0, 72.0),
            color: ink,
            excludeFromSemantics: true,
          ),
        ),
      ),
    );
  }
}

/// Upstream `#123` / `#124`: borderless full-screen cover wash behind Now Playing.
/// Uses a smooth radial bloom + multi-stop vertical scrim fading seamlessly into
/// `theme.colors.background` (zero hard seam) while preserving WCAG AA/AAA text
/// and control legibility in both standard and High Contrast modes.
class _FullScreenCoverBackdrop extends StatelessWidget {
  const _FullScreenCoverBackdrop({
    required this.accentSeed,
    required this.theme,
  });

  final Color accentSeed;
  final VynThemeData theme;

  @override
  Widget build(BuildContext context) {
    final bg = theme.colors.background;
    if (theme.highContrast) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0.0, 0.55, 1.0],
            colors: [
              Color.lerp(accentSeed, bg, 0.88)!,
              Color.lerp(accentSeed, bg, 0.96)!,
              bg,
            ],
          ),
        ),
      );
    }

    final bloomTop = Color.lerp(accentSeed, bg, 0.34)!;
    final bloomMid = Color.lerp(accentSeed, bg, 0.62)!;

    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.0, -0.35),
              radius: 1.05,
              stops: const [0.0, 0.52, 1.0],
              colors: [
                bloomTop.withValues(alpha: 0.72),
                bloomMid.withValues(alpha: 0.44),
                bg.withValues(alpha: 0.0),
              ],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.42, 0.78, 1.0],
              colors: [
                bg.withValues(alpha: 0.24),
                bg.withValues(alpha: 0.46),
                bg.withValues(alpha: 0.84),
                bg,
              ],
            ),
          ),
        ),
      ],
    );
  }
}
