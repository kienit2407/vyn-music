import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../domain/entities/advanced_player_entities.dart';
import '../../domain/entities/playback_state.dart';
import '../providers/advanced_player_providers.dart';

/// Compact Disc / Video variant switch shown on `NowPlayingScreen` ONLY when
/// an authorized Music Video variant exists (`MIGRATION_PLAN.md` §2.5).
class VynSongVideoSwitch extends ConsumerWidget {
  const VynSongVideoSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canSwitch = ref.watch(
      advancedPlaybackProvider.select((s) => s.canSwitchToVideo),
    );
    if (!canSwitch) return const SizedBox.shrink();

    final activeVariant = ref.watch(
      advancedPlaybackProvider.select((s) => s.activeVariant),
    );
    final videoStatus = ref.watch(
      advancedPlaybackProvider.select((s) => s.videoStatus),
    );
    final controller = ref.read(advancedPlaybackProvider.notifier);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: VynGlassSurface(
        key: const Key('now-playing-song-video-switch'),
        role: VynGlassRole.floatingControl,
        borderRadius: BorderRadius.circular(999),
        padding: const EdgeInsets.all(3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _VariantPill(
              key: const Key('variant-switch-music'),
              icon: VynIconId.disc3,
              label: 'Song',
              selected: activeVariant == MediaVariant.music,
              onPressed: () =>
                  unawaited(controller.setMediaVariant(MediaVariant.music)),
            ),
            const SizedBox(width: 4),
            _VariantPill(
              key: const Key('variant-switch-video'),
              icon: VynIconId.settingsClapperboard,
              label: videoStatus == VideoVariantLoadStatus.loading
                  ? 'Loading...'
                  : 'Video',
              selected: activeVariant == MediaVariant.video,
              onPressed: () =>
                  unawaited(controller.setMediaVariant(MediaVariant.video)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Authorized Music Video stage displayed inside Now Playing when
/// `activeVariant == MediaVariant.video`, with Fullscreen and capability-gated
/// Native PiP controls (`MIGRATION_PLAN.md` §2.5).
class VynVideoStage extends ConsumerWidget {
  const VynVideoStage({
    super.key,
    required this.width,
    required this.height,
  });

  final double width;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final adv = ref.watch(advancedPlaybackProvider);
    final controller = ref.read(advancedPlaybackProvider.notifier);
    final isPlaying = ref.watch(
      playbackProvider.select((p) => p.status == PlaybackStatus.playing),
    );
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final variant = adv.videoVariant;
    final seed = Color(variant?.accentArgb ?? colors.accent.toARGB32());
    final topBg = Color.lerp(seed, const Color(0xFF14111B), 0.55)!;
    final bottomBg = Color.lerp(seed, const Color(0xFF09070D), 0.84)!;
    final ink = VynContrastUtils.ensureContrastOverAll(
      const Color(0xFFFFFFFF),
      [topBg, bottomBg],
      minRatio: theme.highContrast ? 7.0 : 4.5,
      preferredSurfaceBrightness: Brightness.dark,
    );

    return DecoratedBox(
      key: const Key('now-playing-video-stage'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(theme.radii.cover.clamp(12, 24)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: theme.highContrast
              ? [colors.surfaceElevated, colors.surface]
              : [topBg, bottomBg],
        ),
        border: Border.all(
          color: theme.highContrast ? colors.textPrimary : colors.glassBorder,
          width: theme.highContrast ? 1.5 : 1.0,
        ),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: height.clamp(150.0, 260.0),
          maxWidth: width,
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  VynIcon.id(
                    VynIconId.settingsClapperboard,
                    size: 18,
                    color: theme.highContrast ? colors.textPrimary : ink,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      variant?.resolutionLabel ?? 'Authorized Video',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.caption.copyWith(
                        color: theme.highContrast ? colors.textPrimary : ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surfaceElevated,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: colors.divider),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      child: Text(
                        adv.isInPip
                            ? 'PiP Active'
                            : (isPlaying ? 'Playing' : 'Paused'),
                        style: theme.typography.caption.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                variant?.title ?? 'Studio Video Layer',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.songTitle.copyWith(
                  color: theme.highContrast ? colors.textPrimary : ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Synchronized to the single playback clock (no duplicate audio engine).',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.caption.copyWith(
                  color: theme.highContrast ? colors.textSecondary : ink,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _StageButton(
                    key: const Key('video-enter-fullscreen-btn'),
                    icon: VynIconId.maximize2,
                    label: 'Fullscreen',
                    onPressed: controller.enterVideoFullscreen,
                  ),
                  _StageButton(
                    key: const Key('video-request-pip-btn'),
                    icon: VynIconId.pictureInPicture,
                    label: adv.isInPip ? 'Return from PiP' : 'Picture-in-Picture',
                    emphasized: adv.isInPip,
                    onPressed: adv.isInPip
                        ? controller.returnFromPictureInPicture
                        : () => controller.requestPictureInPicture(),
                  ),
                  if (adv.isInPip)
                    _StageButton(
                      key: const Key('video-close-pip-btn'),
                      icon: VynIconId.x,
                      label: 'Close PiP',
                      onPressed: () =>
                          unawaited(controller.closePictureInPicture()),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fullscreen MV presentation layer sharing the exact single playback owner.
class VynVideoFullscreenOverlay extends ConsumerWidget {
  const VynVideoFullscreenOverlay({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final adv = ref.watch(advancedPlaybackProvider);
    final controller = ref.read(advancedPlaybackProvider.notifier);
    final playback = ref.watch(playbackProvider);
    final actions = ref.read(playbackActionsProvider.notifier);
    final isPlaying = playback.status == PlaybackStatus.playing;
    final theme = VynTheme.of(context);
    final colors = theme.colors;

    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('video-fullscreen-overlay'),
      color: colors.background,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hinge = VynHingeGeometry.fromContext(
              context,
              constraints,
              containerOrigin: safeOrigin,
            );
            final useVerticalSplit = hinge.hasVerticalSplit &&
                hinge.leftPaneWidth >= 180.0 &&
                hinge.rightPaneWidth >= 180.0;
            final isRtl = Directionality.of(context) == TextDirection.rtl;

            final videoCard = Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: VynGlassSurface(
                  role: VynGlassRole.sheet,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      VynIcon.id(
                        VynIconId.settingsClapperboard,
                        size: 40,
                        color: colors.accent,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        adv.videoVariant?.resolutionLabel ?? 'Fullscreen MV',
                        style: theme.typography.songTitle,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Single playback owner · position & controls stay synchronized.',
                        style: theme.typography.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            );

            final transportControls = Padding(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    _StageButton(
                      key: const Key('video-fs-prev'),
                      icon: VynIconId.skipBack,
                      label: 'Previous',
                      onPressed: () => unawaited(actions.previousTrack()),
                    ),
                    _StageButton(
                      key: const Key('video-fs-play-pause'),
                      icon: isPlaying ? VynIconId.pause : VynIconId.play,
                      label: isPlaying ? 'Pause' : 'Play',
                      emphasized: true,
                      onPressed: () => unawaited(actions.togglePlayPause()),
                    ),
                    _StageButton(
                      key: const Key('video-fs-next'),
                      icon: VynIconId.skipForward,
                      label: 'Next',
                      onPressed: () => unawaited(actions.nextTrack()),
                    ),
                  ],
                ),
              ),
            );

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Row(
                    children: [
                      VynPressable(
                        key: const Key('video-exit-fullscreen-btn'),
                        semanticLabel: 'Exit video fullscreen',
                        borderRadius: 999,
                        onPressed: controller.exitVideoFullscreen,
                        child: VynIcon.id(
                          VynIconId.shrink,
                          size: 22,
                          color: colors.textPrimary,
                          excludeFromSemantics: true,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          adv.videoVariant?.title ??
                              playback.currentTrack?.title ??
                              'Video Fullscreen',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.sectionTitle,
                        ),
                      ),
                      VynPressable(
                        key: const Key('video-fullscreen-pip-btn'),
                        semanticLabel: 'Enter Picture-in-Picture',
                        borderRadius: 999,
                        onPressed: controller.requestPictureInPicture,
                        child: VynIcon.id(
                          VynIconId.pictureInPicture,
                          size: 22,
                          color: colors.textPrimary,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ],
                  ),
                ),
                if (adv.errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: DecoratedBox(
                      key: const Key('video-fullscreen-error'),
                      decoration: BoxDecoration(
                        color: colors.surfaceElevated,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: colors.error),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Text(
                          adv.errorMessage!,
                          style: theme.typography.bodySmall.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: useVerticalSplit
                      ? Row(
                          textDirection: TextDirection.ltr,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: hinge.leftPaneWidth,
                              child: isRtl ? transportControls : videoCard,
                            ),
                            SizedBox(
                              key: const Key('video-fs-hinge-spacer'),
                              width: hinge.hingeWidth,
                            ),
                            SizedBox(
                              width: hinge.rightPaneWidth,
                              child: isRtl ? videoCard : transportControls,
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: videoCard),
                            transportControls,
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _VariantPill extends StatelessWidget {
  const _VariantPill({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final VynIconId icon;
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    return VynPressable(
      selected: selected,
      semanticLabel: label,
      borderRadius: 999,
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? colors.surfaceElevated : const Color(0x00000000),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? (theme.highContrast ? colors.textPrimary : colors.accent)
                  : const Color(0x00000000),
              width: 1.5,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VynIcon.id(
                  icon,
                  size: 15,
                  color: selected ? colors.accent : colors.textSecondary,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 5),
                Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: theme.typography.caption.copyWith(
                    color: selected ? colors.textPrimary : colors.textSecondary,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StageButton extends StatelessWidget {
  const _StageButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.emphasized = false,
  });

  final VynIconId icon;
  final String label;
  final VoidCallback onPressed;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    return VynPressable(
      semanticLabel: label,
      borderRadius: 999,
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceElevated,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: emphasized
                  ? (theme.highContrast ? colors.textPrimary : colors.accent)
                  : colors.divider,
              width: (emphasized || theme.highContrast) ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VynIcon.id(
                  icon,
                  size: 16,
                  color: emphasized ? colors.accent : colors.textPrimary,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.bodySmall.copyWith(
                      color: colors.textPrimary,
                      fontWeight: emphasized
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
}
