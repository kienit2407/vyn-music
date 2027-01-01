import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../motion/vyn_motion.dart';
import '../theme/vyn_theme_data.dart';

/// Ambient album-art tint + seamless Cover Melt backdrop (`aeri-mobile`
/// `AmbientTint.kt` + `CoverMelt.kt` parity).
///
/// - Renders as a zero-overhead static radial/vertical melt gradient by default.
/// - Automatically disables translucency/glow under High Contrast or Reduced
///   Transparency so WCAG AA/AAA text contrast is strictly preserved.
class VynAmbientBackdrop extends StatelessWidget {
  const VynAmbientBackdrop({
    super.key,
    required this.child,
    this.seedColor,
    this.enabled = true,
  });

  final Widget child;
  final Color? seedColor;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final bg = theme.colors.background;
    if (!enabled || theme.highContrast || theme.reducedTransparency) {
      return ColoredBox(color: bg, child: child);
    }
    final accent = seedColor ?? theme.artworkAccent ?? theme.colors.accent;
    return DecoratedBox(
      key: const Key('vyn-ambient-backdrop'),
      decoration: BoxDecoration(
        color: bg,
        gradient: RadialGradient(
          center: const Alignment(0.0, -0.55),
          radius: 1.15,
          colors: <Color>[
            accent.withValues(alpha: 0.22),
            accent.withValues(alpha: 0.08),
            bg,
          ],
          stops: const <double>[0.0, 0.45, 1.0],
        ),
      ),
      child: child,
    );
  }
}

/// Soft bottom fade mask behind floating Liquid Glass nav pill / Mini Player
/// (`aeri-mobile DockFade.kt` parity).
class VynDockFade extends StatelessWidget {
  const VynDockFade({super.key, this.height = 36.0});

  final double height;

  @override
  Widget build(BuildContext context) {
    final bg = VynTheme.of(context).colors.background;
    return IgnorePointer(
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          key: const Key('vyn-dock-fade'),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                bg.withValues(alpha: 0.0),
                bg.withValues(alpha: 0.85),
                bg,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opt-in lightweight bottom audio visualizer bars (desktop `aeri` parity).
///
/// Strictly stops its [AnimationController] (0% CPU/GPU) whenever [enabled] is
/// `false`, [isPlaying] is `false`, or Reduce Motion is active.
class VynAudioVisualizer extends StatefulWidget {
  const VynAudioVisualizer({
    super.key,
    required this.enabled,
    required this.isPlaying,
    this.barCount = 16,
    this.height = 24.0,
  });

  final bool enabled;
  final bool isPlaying;
  final int barCount;
  final double height;

  @override
  State<VynAudioVisualizer> createState() => _VynAudioVisualizerState();
}

class _VynAudioVisualizerState extends State<VynAudioVisualizer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
  }

  void _syncTicker(BuildContext context) {
    final reduced = VynMotion.isReduced(context);
    final shouldRun = widget.enabled && widget.isPlaying && !reduced;
    if (shouldRun && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!shouldRun && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _syncTicker(context);
    if (!widget.enabled) return const SizedBox.shrink();
    final theme = VynTheme.of(context);
    final reduced = VynMotion.isReduced(context);
    final color = theme.artworkAccent ?? theme.colors.accent;

    return SizedBox(
      key: const Key('vyn-audio-visualizer'),
      height: widget.height,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (_, _) {
          final phase = reduced ? 0.25 : _controller.value * math.pi * 2.0;
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List<Widget>.generate(widget.barCount, (i) {
              final wave = widget.isPlaying
                  ? (0.25 + 0.75 * ((math.sin(phase + i * 0.7) + 1.0) / 2.0))
                  : 0.2;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: SizedBox(
                    width: 3.0,
                    height: (widget.height * wave).clamp(4.0, widget.height),
                  ),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
