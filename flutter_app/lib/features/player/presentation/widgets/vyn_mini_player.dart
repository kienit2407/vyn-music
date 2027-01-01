import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../domain/entities/playback_state.dart';
import 'vyn_seek_bar.dart';

/// Production Liquid Glass Mini Player (`MIGRATION_PLAN.md` §6, §7.3, §8.3).
///
/// Reads ONLY `playbackProvider` (never `playbackPositionProvider`) so 4–10 Hz
/// progress ticks update ONLY the thin [_MiniPlayerProgressHairline] and
/// [_MiniPlayerTimeBadge] leaf widgets.
class VynMiniPlayer extends ConsumerWidget {
  const VynMiniPlayer({
    super.key,
    required this.compact,
    required this.onExpand,
  });

  final bool compact;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final playback = ref.watch(playbackProvider);
    final track = playback.currentTrack;
    final title = track?.title ?? 'Nothing playing';
    final artist = track != null && track.artistLine.isNotEmpty
        ? track.artistLine
        : (playback.status == PlaybackStatus.idle
              ? 'Select a track from Home'
              : playback.status.name);
    final isPlaying = playback.status == PlaybackStatus.playing;
    final hasTrack = track != null;

    final accentSeed = theme.artworkAccent ?? theme.colors.accent;
    final artTop = Color.lerp(accentSeed, const Color(0xFF16131C), 0.45)!;
    final artBottom = Color.lerp(accentSeed, const Color(0xFF0A080E), 0.78)!;
    final artInk = VynContrastUtils.onColorFor(
      Color.lerp(artTop, artBottom, 0.5)!,
      highContrast: theme.highContrast,
    );

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: !hasTrack
          ? null
          : (details) {
              final vx = details.primaryVelocity ?? 0.0;
              if (vx <= -280.0) {
                VynHaptics.light();
                unawaited(ref.read(playbackActionsProvider.notifier).nextTrack());
              } else if (vx >= 280.0) {
                VynHaptics.light();
                unawaited(
                  ref.read(playbackActionsProvider.notifier).previousTrack(),
                );
              }
            },
      child: VynGlassSurface(
      key: const Key('vyn-mini-player'),
      role: VynGlassRole.miniPlayer,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _MiniPlayerProgressHairline(),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8.0 : 12.0,
              vertical: compact ? 5.0 : 7.0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: VynPressable(
                    key: const Key('vyn-mini-player-open'),
                    semanticLabel: 'Open Now Playing: $title',
                    borderRadius: 10.0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4.0,
                      vertical: 2.0,
                    ),
                    onPressed: onExpand,
                    child: Row(
                      children: [
                        if (track?.artworkUrl != null &&
                            track!.artworkUrl!.isNotEmpty)
                          VynArtworkImage(
                            key: const Key('vyn-mini-artwork'),
                            accentArgb: accentSeed.toARGB32(),
                            artworkUrl: track.artworkUrl,
                            width: compact ? 36.0 : 42.0,
                            height: compact ? 36.0 : 42.0,
                            borderRadius: theme.radii.thumb.clamp(6.0, 12.0),
                            fallbackIcon: VynIconId.disc3,
                            fallbackIconSize: compact ? 18.0 : 20.0,
                          )
                        else
                          DecoratedBox(
                            key: const Key('vyn-mini-artwork'),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [artTop, artBottom],
                              ),
                              borderRadius: BorderRadius.circular(
                                theme.radii.thumb.clamp(6.0, 12.0),
                              ),
                              border: Border.all(
                                color: theme.colors.glassBorder,
                              ),
                            ),
                            child: SizedBox(
                              width: compact ? 36.0 : 42.0,
                              height: compact ? 36.0 : 42.0,
                              child: Center(
                                child: VynIcon.id(
                                  VynIconId.disc3,
                                  size: compact ? 18.0 : 20.0,
                                  color: artInk,
                                  excludeFromSemantics: true,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                key: const Key('core-state'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.typography.songTitle.copyWith(
                                  fontSize: compact
                                      ? 14.0
                                      : theme.typography.songTitle.fontSize,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.typography.artist.copyWith(
                                        fontSize: compact ? 12.0 : 13.0,
                                      ),
                                    ),
                                  ),
                                  if (!compact && hasTrack) ...[
                                    const SizedBox(width: 6),
                                    const _MiniPlayerTimeBadge(),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                VynPressable(
                  key: const Key('mini-player-toggle'),
                  semanticLabel: isPlaying ? 'Pause' : 'Play',
                  enabled: hasTrack,
                  borderRadius: 999.0,
                  onPressed: hasTrack
                      ? () => unawaited(
                          ref
                              .read(playbackActionsProvider.notifier)
                              .togglePlayPause(),
                        )
                      : null,
                  child: VynAnimatedIcon(
                    kind: VynAnimatedIconKind.playPause,
                    active: isPlaying,
                    enabled: hasTrack,
                    size: compact ? 20.0 : 22.0,
                    excludeFromSemantics: true,
                  ),
                ),
                if (!compact)
                  VynPressable(
                    key: const Key('mini-player-next'),
                    semanticLabel: 'Next track',
                    enabled: hasTrack,
                    borderRadius: 999.0,
                    onPressed: hasTrack
                        ? () => unawaited(
                            ref
                                .read(playbackActionsProvider.notifier)
                                .nextTrack(),
                          )
                        : null,
                    child: VynIcon.id(
                      VynIconId.skipForward,
                      enabled: hasTrack,
                      size: 20.0,
                      excludeFromSemantics: true,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }
}

/// Isolated 2.5px progress hairline watching ONLY `playbackPositionProvider`.
class _MiniPlayerProgressHairline extends ConsumerWidget {
  const _MiniPlayerProgressHairline();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final pos = ref.watch(playbackPositionProvider);
    final fraction = pos.durationMs > 0
        ? (pos.positionMs / pos.durationMs).clamp(0.0, 1.0)
        : 0.0;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return SizedBox(
      height: 2.5,
      width: double.infinity,
      child: CustomPaint(
        painter: _HairlineProgressPainter(
          fraction: fraction,
          activeColor: theme.colors.accent,
          trackColor: theme.colors.textPrimary.withValues(alpha: 0.12),
          isRtl: isRtl,
        ),
      ),
    );
  }
}

class _HairlineProgressPainter extends CustomPainter {
  const _HairlineProgressPainter({
    required this.fraction,
    required this.activeColor,
    required this.trackColor,
    required this.isRtl,
  });

  final double fraction;
  final Color activeColor;
  final Color trackColor;
  final bool isRtl;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.drawRect(Offset.zero & size, Paint()..color = trackColor);
    if (fraction > 0) {
      final w = size.width * fraction;
      final left = isRtl ? size.width - w : 0.0;
      canvas.drawRect(
        Rect.fromLTWH(left, 0, w, size.height),
        Paint()..color = activeColor,
      );
    }
  }

  @override
  bool shouldRepaint(_HairlineProgressPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.isRtl != isRtl;
}

/// Isolated compact tabular timestamp watching ONLY `playbackPositionProvider`.
class _MiniPlayerTimeBadge extends ConsumerWidget {
  const _MiniPlayerTimeBadge();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final pos = ref.watch(playbackPositionProvider);
    return Text(
      '${formatVynTimestampMs(pos.positionMs)} / ${formatVynTimestampMs(pos.durationMs)}',
      key: const Key('core-position'),
      maxLines: 1,
      softWrap: false,
      style: theme.typography.timestamp.copyWith(fontSize: 11.5),
    );
  }
}
