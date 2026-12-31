import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';

/// Precision, isolated playback seek bar (`RESPONSIVE_SPEC.md`, `MIGRATION_PLAN.md` §4.2).
///
/// Subscribes strictly to `playbackPositionProvider` so 4–10 Hz ticks NEVER
/// rebuild parent Now Playing artwork or transport controls.
/// - Full-width 44pt/48dp hit target covering center AND both start/end caps.
/// - Local drag scrubbing preview commits `seekTo` only on tap or drag end,
///   resets cleanly if track generation changes or duration drops to 0.
/// - Mirrors horizontal scrub direction seamlessly in RTL.
/// - Full screen-reader slider adjustment (`onIncrease`/`onDecrease` ±5s).
/// - Expands thumb smoothly on press (140ms; disabled under Reduce Motion).
class VynSeekBar extends ConsumerStatefulWidget {
  const VynSeekBar({super.key});

  @override
  ConsumerState<VynSeekBar> createState() => _VynSeekBarState();
}

class _VynSeekBarState extends ConsumerState<VynSeekBar> {
  static const int _accessibilityStepMs = 5000;

  double? _dragFraction;
  bool _pressing = false;
  int _lastGeneration = -1;

  double _fractionForLocalX(double localX, double width, bool isRtl) {
    if (width <= 0) return 0.0;
    final raw = (localX / width).clamp(0.0, 1.0);
    return isRtl ? 1.0 - raw : raw;
  }

  void _commitSeekMs(int targetMs, int durationMs) {
    if (durationMs <= 0) return;
    final clamped = targetMs.clamp(0, durationMs);
    unawaited(ref.read(playbackActionsProvider.notifier).seekTo(clamped));
  }

  void _commitSeekFraction(double fraction, int durationMs) {
    if (durationMs <= 0) return;
    _commitSeekMs((fraction.clamp(0.0, 1.0) * durationMs).round(), durationMs);
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final pos = ref.watch(playbackPositionProvider);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final minHitHeight = VynTouchTarget.minForContext(context);
    final reducedMotion = VynMotion.isReduced(context);
    final thumbDur = VynMotion.resolveDuration(
      context,
      const Duration(milliseconds: 140),
    );

    final durationMs = pos.durationMs > 0 ? pos.durationMs : 0;
    if (_lastGeneration != pos.generation || durationMs <= 0) {
      _lastGeneration = pos.generation;
      _dragFraction = null;
      _pressing = false;
    }

    final liveFraction = durationMs > 0
        ? (pos.positionMs / durationMs).clamp(0.0, 1.0)
        : 0.0;
    final displayFraction = _dragFraction ?? liveFraction;
    final displayPositionMs = _dragFraction != null
        ? (displayFraction * durationMs).round()
        : pos.positionMs;
    final canSeek = durationMs > 0;
    final increasedMs = (displayPositionMs + _accessibilityStepMs).clamp(
      0,
      durationMs,
    );
    final decreasedMs = (displayPositionMs - _accessibilityStepMs).clamp(
      0,
      durationMs,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final trackWidth = constraints.maxWidth;
            return Semantics(
              container: true,
              slider: true,
              enabled: canSeek,
              label: 'Playback progress',
              value:
                  '${formatVynTimestampMs(displayPositionMs)} of ${formatVynTimestampMs(durationMs)}',
              increasedValue: canSeek ? formatVynTimestampMs(increasedMs) : null,
              decreasedValue: canSeek ? formatVynTimestampMs(decreasedMs) : null,
              onIncrease: canSeek
                  ? () => _commitSeekMs(increasedMs, durationMs)
                  : null,
              onDecrease: canSeek
                  ? () => _commitSeekMs(decreasedMs, durationMs)
                  : null,
              child: GestureDetector(
                key: const Key('vyn-seek-bar'),
                behavior: HitTestBehavior.opaque,
                onTapDown: canSeek
                    ? (_) => setState(() => _pressing = true)
                    : null,
                onTapCancel: () {
                  if (_pressing) setState(() => _pressing = false);
                },
                onTapUp: canSeek
                    ? (details) {
                        final frac = _fractionForLocalX(
                          details.localPosition.dx,
                          trackWidth,
                          isRtl,
                        );
                        setState(() {
                          _dragFraction = null;
                          _pressing = false;
                        });
                        _commitSeekFraction(frac, durationMs);
                      }
                    : null,
                onHorizontalDragStart: canSeek
                    ? (details) {
                        final frac = _fractionForLocalX(
                          details.localPosition.dx,
                          trackWidth,
                          isRtl,
                        );
                        setState(() {
                          _pressing = true;
                          _dragFraction = frac;
                        });
                      }
                    : null,
                onHorizontalDragUpdate: canSeek
                    ? (details) {
                        final frac = _fractionForLocalX(
                          details.localPosition.dx,
                          trackWidth,
                          isRtl,
                        );
                        setState(() => _dragFraction = frac);
                      }
                    : null,
                onHorizontalDragEnd: (_) {
                  final frac = _dragFraction;
                  if (_pressing || _dragFraction != null) {
                    setState(() {
                      _pressing = false;
                      _dragFraction = null;
                    });
                  }
                  if (frac != null && canSeek) {
                    _commitSeekFraction(frac, durationMs);
                  }
                },
                onHorizontalDragCancel: () {
                  if (_pressing || _dragFraction != null) {
                    setState(() {
                      _pressing = false;
                      _dragFraction = null;
                    });
                  }
                },
                child: SizedBox(
                  height: minHitHeight,
                  width: double.infinity,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(
                      end: _pressing && !reducedMotion ? 1.0 : 0.0,
                    ),
                    duration: thumbDur,
                    curve: VynMotion.resolveCurve(context, VynCurves.standard),
                    builder: (context, pressAmount, _) {
                      return CustomPaint(
                        painter: _VynSeekBarPainter(
                          fraction: displayFraction,
                          pressAmount: pressAmount,
                          activeColor: theme.colors.accent,
                          trackColor: theme.colors.textPrimary.withValues(
                            alpha: theme.highContrast ? 0.35 : 0.16,
                          ),
                          thumbColor: theme.colors.textPrimary,
                          isRtl: isRtl,
                        ),
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
        if (durationMs >= 0)
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 56) {
                return const SizedBox.shrink();
              }
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      formatVynTimestampMs(displayPositionMs),
                      key: const Key('now-playing-elapsed'),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.fade,
                      style: theme.typography.timestamp,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      formatVynTimestampMs(durationMs),
                      key: const Key('now-playing-duration'),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.fade,
                      style: theme.typography.timestamp,
                    ),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }
}

class _VynSeekBarPainter extends CustomPainter {
  const _VynSeekBarPainter({
    required this.fraction,
    required this.pressAmount,
    required this.activeColor,
    required this.trackColor,
    required this.thumbColor,
    required this.isRtl,
  });

  final double fraction;
  final double pressAmount;
  final Color activeColor;
  final Color trackColor;
  final Color thumbColor;
  final bool isRtl;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final cy = size.height / 2.0;
    final trackHeight = lerpDouble(4.0, 6.0, pressAmount)!;
    final thumbRadius = lerpDouble(6.0, 9.0, pressAmount)!;
    final clampedFrac = fraction.clamp(0.0, 1.0);

    final trackRRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, cy - trackHeight / 2.0, size.width, trackHeight),
      Radius.circular(trackHeight / 2.0),
    );
    canvas.drawRRect(trackRRect, Paint()..color = trackColor);

    final fillWidth = size.width * clampedFrac;
    final fillLeft = isRtl ? size.width - fillWidth : 0.0;
    final fillRRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(fillLeft, cy - trackHeight / 2.0, fillWidth, trackHeight),
      Radius.circular(trackHeight / 2.0),
    );
    canvas.drawRRect(fillRRect, Paint()..color = activeColor);

    final rawX = isRtl ? size.width - fillWidth : fillWidth;
    final thumbX = size.width <= thumbRadius * 2.0
        ? size.width / 2.0
        : rawX.clamp(thumbRadius, size.width - thumbRadius);
    canvas.drawCircle(
      Offset(thumbX, cy),
      thumbRadius,
      Paint()..color = thumbColor,
    );
  }

  @override
  bool shouldRepaint(_VynSeekBarPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.pressAmount != pressAmount ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.thumbColor != thumbColor ||
      oldDelegate.isRtl != isRtl;
}

/// Formats millisecond duration into crisp tabular `m:ss` or `h:mm:ss`.
String formatVynTimestampMs(int ms) {
  final safeSeconds = ms <= 0 ? 0 : (ms ~/ 1000);
  final hours = safeSeconds ~/ 3600;
  final minutes = (safeSeconds % 3600) ~/ 60;
  final seconds = safeSeconds % 60;
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
