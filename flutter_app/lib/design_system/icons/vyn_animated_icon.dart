import 'package:flutter/widgets.dart';

import '../theme/vyn_theme_data.dart';
import 'vyn_icon.dart';
import 'vyn_icon_data.dart';
import 'vyn_icon_id.dart';
import 'vyn_icon_registry.dart';

/// Supported animated Vyn icon morph families (`MIGRATION_PLAN.md` §5.2 & §8.2).
enum VynAnimatedIconKind {
  /// True compatible-vertex polygon morph between Play (0.0) and Pause (1.0).
  playPause,

  /// Outline heart (0.0) morphing into solid saved heart with subtle pulse (1.0).
  heartFavorite,

  /// Shuffle inactive (0.0) -> active with anchor indicator dot (1.0).
  shuffleState,

  /// Repeat inactive (0.0) -> active / Repeat One (1.0).
  repeatState,

  /// Expand (0.0) <-> Shrink (1.0).
  expandShrink,
}

/// First-party animated Vyn vector icon honoring OS Reduce Motion, Vyn theme
/// `reduceMotion`/`animationSpeed`/`iconScale`/`iconAlpha`, and disabled state
/// without ever blocking user interaction.
class VynAnimatedIcon extends StatefulWidget {
  const VynAnimatedIcon({
    super.key,
    required this.kind,
    required this.active,
    this.size = 24.0,
    this.color,
    this.strokeScale = 1.0,
    this.semanticLabel,
    this.excludeFromSemantics = false,
    this.enabled = true,
    this.duration,
    this.repeatOne = false,
  });

  final VynAnimatedIconKind kind;
  final bool active;
  final double size;
  final Color? color;
  final double strokeScale;
  final String? semanticLabel;
  final bool excludeFromSemantics;
  final bool enabled;
  final Duration? duration;

  /// When [kind] is [VynAnimatedIconKind.repeatState] and [active] is true,
  /// renders `vyn.repeat-1` with accessible label `'Repeat one active'`.
  final bool repeatOne;

  @override
  State<VynAnimatedIcon> createState() => _VynAnimatedIconState();
}

class _VynAnimatedIconState extends State<VynAnimatedIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  Duration _baseDurationForKind() {
    return widget.duration ??
        switch (widget.kind) {
          VynAnimatedIconKind.playPause => const Duration(milliseconds: 200),
          VynAnimatedIconKind.heartFavorite =>
            const Duration(milliseconds: 260),
          VynAnimatedIconKind.shuffleState ||
          VynAnimatedIconKind.repeatState ||
          VynAnimatedIconKind.expandShrink => const Duration(milliseconds: 210),
        };
  }

  Duration _resolvedDuration(BuildContext context) {
    final base = _baseDurationForKind();
    if (base <= Duration.zero) {
      return Duration.zero;
    }
    final osDisable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final theme = VynTheme.maybeOf(context);
    final reduceMotion = osDisable || (theme?.reduceMotion ?? false);
    final speed = theme?.animationSpeed ?? 1.0;
    if (reduceMotion || !speed.isFinite || speed <= 0.0) {
      return Duration.zero;
    }
    final ms = (base.inMilliseconds / speed).round();
    return Duration(milliseconds: ms.clamp(40, 1000));
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      value: widget.active ? 1.0 : 0.0,
      duration: _baseDurationForKind(),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dur = _resolvedDuration(context);
    _controller.duration = dur;
    // Immediately settle any in-flight animation if Reduce Motion / speed == 0 turns on.
    if (dur == Duration.zero && _controller.isAnimating) {
      _controller.value = widget.active ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(VynAnimatedIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    final dur = _resolvedDuration(context);
    _controller.duration = dur;

    if (oldWidget.kind != widget.kind) {
      // Kind changed: jump cleanly to the new kind's target state so old progress never leaks.
      _controller.value = widget.active ? 1.0 : 0.0;
      return;
    }

    if (oldWidget.active != widget.active) {
      if (dur == Duration.zero) {
        _controller.value = widget.active ? 1.0 : 0.0;
      } else if (widget.active) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
      return;
    }

    // Cycling Repeat All <-> Repeat One while already active animates the badge change.
    if (widget.kind == VynAnimatedIconKind.repeatState &&
        widget.active &&
        oldWidget.repeatOne != widget.repeatOne) {
      if (dur == Duration.zero) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.35);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _defaultLabel() {
    return widget.semanticLabel ??
        switch (widget.kind) {
          VynAnimatedIconKind.playPause => widget.active ? 'Pause' : 'Play',
          VynAnimatedIconKind.heartFavorite =>
            widget.active ? 'Saved to likes' : 'Like',
          VynAnimatedIconKind.shuffleState =>
            widget.active ? 'Shuffle active' : 'Shuffle',
          VynAnimatedIconKind.repeatState => !widget.active
              ? 'Repeat'
              : (widget.repeatOne ? 'Repeat one active' : 'Repeat all active'),
          VynAnimatedIconKind.expandShrink =>
            widget.active ? 'Shrink player' : 'Expand player',
        };
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.maybeOf(context);
    final inactiveColor = VynIcon.resolveColor(
      theme: theme,
      enabled: widget.enabled,
      isSelected: false,
      overrideColor: widget.color,
    );
    final activeColor = VynIcon.resolveColor(
      theme: theme,
      enabled: widget.enabled,
      isSelected: widget.kind != VynAnimatedIconKind.playPause,
      overrideColor: widget.color,
    );
    final scaledSize = VynIcon.resolveScaledSize(widget.size, theme);
    final optical = VynOpticalSize.nearest(scaledSize);

    final Widget visual;
    if (widget.kind == VynAnimatedIconKind.playPause) {
      visual = AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = Curves.easeInOutCubic.transform(_controller.value);
          return SizedBox(
            width: scaledSize,
            height: scaledSize,
            child: CustomPaint(
              painter: _PlayPauseMorphPainter(
                progress: t,
                color: Color.lerp(inactiveColor, activeColor, t)!,
                opticalInset24: optical.opticalInset24,
              ),
            ),
          );
        },
      );
    } else {
      visual = AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = Curves.easeOutCubic.transform(_controller.value);
          final pulse = widget.kind == VynAnimatedIconKind.heartFavorite &&
                  _controller.status == AnimationStatus.forward
              ? 1.0 + 0.14 * (1.0 - (2.0 * t - 1.0).abs())
              : 1.0;

          final (VynIconId inactiveId, VynIconId activeId) = switch (
            widget.kind
          ) {
            VynAnimatedIconKind.heartFavorite => (
              VynIconId.heart,
              VynIconId.heart,
            ),
            VynAnimatedIconKind.shuffleState => (
              VynIconId.shuffle,
              VynIconId.shuffle,
            ),
            VynAnimatedIconKind.repeatState => (
              VynIconId.repeat,
              widget.repeatOne ? VynIconId.repeat1 : VynIconId.repeat,
            ),
            VynAnimatedIconKind.expandShrink => (
              VynIconId.expand,
              VynIconId.shrink,
            ),
            VynAnimatedIconKind.playPause => (VynIconId.play, VynIconId.pause),
          };

          final activeVariant = widget.kind == VynAnimatedIconKind.heartFavorite
              ? VynIconVariant.filled
              : VynIconVariant.selected;
          // Pass raw color overrides to VynIcon.id so iconAlpha and disabled
          // contrast resolution apply strictly once (never double-dimmed).
          final activeOverride = widget.color ??
              (widget.kind == VynAnimatedIconKind.heartFavorite && widget.enabled
                  ? theme?.colors.accent
                  : null);

          return Transform.scale(
            scale: pulse,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (t < 1.0)
                  Opacity(
                    opacity: (1.0 - t).clamp(0.0, 1.0),
                    child: VynIcon.id(
                      inactiveId,
                      variant: VynIconVariant.outline,
                      size: widget.size,
                      color: widget.color,
                      strokeScale: widget.strokeScale,
                      enabled: widget.enabled,
                      excludeFromSemantics: true,
                    ),
                  ),
                if (t > 0.0)
                  Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: VynIcon.id(
                      activeId,
                      variant: activeVariant,
                      size: widget.size,
                      color: activeOverride,
                      strokeScale: widget.strokeScale,
                      enabled: widget.enabled,
                      excludeFromSemantics: true,
                    ),
                  ),
              ],
            ),
          );
        },
      );
    }

    if (widget.excludeFromSemantics) {
      return ExcludeSemantics(child: visual);
    }
    return Semantics(
      label: _defaultLabel(),
      selected: widget.active,
      enabled: widget.enabled,
      image: true,
      child: visual,
    );
  }
}

/// Morphs Play (exact collinear split) into Pause (rounded acoustic bars) with
/// seamless endpoints matching [VynIconRegistry] and optical size calibration.
class _PlayPauseMorphPainter extends CustomPainter {
  const _PlayPauseMorphPainter({
    required this.progress,
    required this.color,
    required this.opticalInset24,
  });

  final double progress;
  final Color color;
  final double opticalInset24;

  // Exact collinear split of Play triangle (7.4,5.2)-(19.0,12.0)-(7.4,18.8) at x = 13.2:
  // top edge at x=13.2 is y = 5.2 + 0.5*(12.0 - 5.2) = 8.6; bottom edge is y = 15.4.
  static const List<Offset> _playLeft = [
    Offset(7.4, 5.2),
    Offset(13.2, 8.6),
    Offset(13.2, 15.4),
    Offset(7.4, 18.8),
  ];
  static const List<Offset> _playRight = [
    Offset(13.2, 8.6),
    Offset(19.0, 12.0),
    Offset(19.0, 12.0),
    Offset(13.2, 15.4),
  ];

  // Pause twin vertical bars matching `VynIconId.pause` bounds.
  static const List<Offset> _pauseLeft = [
    Offset(6.3, 4.8),
    Offset(10.1, 4.8),
    Offset(10.1, 19.2),
    Offset(6.3, 19.2),
  ];
  static const List<Offset> _pauseRight = [
    Offset(13.9, 4.8),
    Offset(17.7, 4.8),
    Offset(17.7, 19.2),
    Offset(13.9, 19.2),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.scale(size.width / 24.0, size.height / 24.0);
    if (opticalInset24 > 0.0) {
      final innerScale = (24.0 - 2.0 * opticalInset24) / 24.0;
      canvas.translate(opticalInset24, opticalInset24);
      canvas.scale(innerScale, innerScale);
    }

    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    // Endpoints render the canonical single-path chamfered/rounded geometries
    // with zero Skia/Impeller conflation seam.
    if (progress <= 0.001) {
      final playPath =
          VynIconRegistry.resolve(VynIconId.play, variant: VynIconVariant.filled)
              .fillPath!;
      canvas.drawPath(playPath, fillPaint);
      canvas.restore();
      return;
    }
    if (progress >= 0.999) {
      final pausePath =
          VynIconRegistry.resolve(VynIconId.pause, variant: VynIconVariant.filled)
              .fillPath!;
      canvas.drawPath(pausePath, fillPaint);
      canvas.restore();
      return;
    }

    // Mid-flight morph: subtle rounded contour + transient seam overlap near t -> 0.
    final seamOverlap = progress < 0.2 ? (1.0 - progress / 0.2) * 0.28 : 0.0;
    final roundStrokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    final left = _buildInterpolatedQuad(
      _playLeft,
      _pauseLeft,
      rightEdgeOffset: seamOverlap,
    );
    final right = _buildInterpolatedQuad(
      _playRight,
      _pauseRight,
      leftEdgeOffset: -seamOverlap,
    );
    canvas.drawPath(left, fillPaint);
    canvas.drawPath(right, fillPaint);
    canvas.drawPath(left, roundStrokePaint);
    canvas.drawPath(right, roundStrokePaint);

    canvas.restore();
  }

  Path _buildInterpolatedQuad(
    List<Offset> from,
    List<Offset> to, {
    double leftEdgeOffset = 0.0,
    double rightEdgeOffset = 0.0,
  }) {
    final path = Path();
    for (var i = 0; i < 4; i++) {
      var pt = Offset.lerp(from[i], to[i], progress)!;
      if (i == 0 || i == 3) {
        pt = Offset(pt.dx + leftEdgeOffset, pt.dy);
      } else {
        pt = Offset(pt.dx + rightEdgeOffset, pt.dy);
      }
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(_PlayPauseMorphPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.opticalInset24 != opticalInset24;
}
