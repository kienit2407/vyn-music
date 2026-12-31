import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/design_system.dart';
import '../providers/advanced_player_providers.dart';
import '../screens/now_playing_screen.dart';

/// Signature Vyn continuous Mini Player ⇄ Now Playing morph host
/// (`MIGRATION_PLAN.md` §8.3, `MOTION_SPEC.md` row 3).
///
/// - Single [AnimationController] drives `0.0` (collapsed shell + Mini Player)
///   through `1.0` (full Now Playing studio overlay) synchronously with vertical
///   drag gestures or programmatic `expand()` / `collapse()`.
/// - `PopScope` stays reactive inside `AnimatedBuilder` so Android/system Back
///   smoothly collapses Now Playing without exiting the app.
/// - Keeps `NowPlayingScreen` mounted throughout an active drag even if dragged
///   past `0.0` so reversing upward in the same gesture never aborts; handles
///   `onVerticalDragCancel` so interrupted gestures never strand mid-flight.
/// - Offstages the underlying shell at `t >= 0.999 && !_dragging` to halt hidden
///   `BackdropFilter` passes and 4–10 Hz mini-player repaints, while gating focus,
///   semantics, and pointers cleanly with `ExcludeFocus` + `ExcludeSemantics` +
///   `IgnorePointer`.
class VynExpandablePlayerHost extends ConsumerStatefulWidget {
  const VynExpandablePlayerHost({
    super.key,
    required this.shellBuilder,
    this.karaokePaneBuilder,
    this.queuePaneBuilder,
    this.onOpenAudioDsp,
    this.onProgressChanged,
  });

  final Widget Function(
    BuildContext context,
    VoidCallback expand,
    GestureDragStartCallback onMiniDragStart,
    GestureDragUpdateCallback onMiniDragUpdate,
    GestureDragEndCallback onMiniDragEnd,
    GestureDragCancelCallback onMiniDragCancel,
    double expandProgress,
  ) shellBuilder;

  final WidgetBuilder? karaokePaneBuilder;
  final WidgetBuilder? queuePaneBuilder;
  final VoidCallback? onOpenAudioDsp;
  final ValueChanged<double>? onProgressChanged;

  @override
  ConsumerState<VynExpandablePlayerHost> createState() =>
      VynExpandablePlayerHostState();
}

class VynExpandablePlayerHostState
    extends ConsumerState<VynExpandablePlayerHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _dragging = false;

  /// Current continuous morph progress in `[0.0, 1.0]`.
  double get progress => _controller.value;

  bool get isExpanded => _controller.value >= 0.5;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      value: 0.0,
      duration: VynMotionTokens.sheetSettle,
    )..addListener(() {
        widget.onProgressChanged?.call(_controller.value);
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dur = VynMotion.resolveDuration(
      context,
      VynMotionTokens.sheetSettle,
    );
    _controller.duration = dur;
    if (dur == Duration.zero && _controller.isAnimating) {
      _controller.value = _controller.value >= 0.5 ? 1.0 : 0.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void expand() {
    final dur = VynMotion.resolveDuration(
      context,
      VynMotionTokens.sheetSettle,
    );
    if (dur == Duration.zero) {
      _controller.value = 1.0;
    } else {
      _controller.animateTo(
        1.0,
        duration: dur,
        curve: VynCurves.enter,
      );
    }
  }

  void collapse() {
    final dur = VynMotion.resolveDuration(
      context,
      VynMotionTokens.sheetDismiss,
    );
    if (dur == Duration.zero) {
      _controller.value = 0.0;
    } else {
      _controller.animateTo(
        0.0,
        duration: dur,
        curve: VynCurves.exit,
      );
    }
  }

  void _handleVerticalDragStart(DragStartDetails _) {
    if (!_dragging) {
      setState(() => _dragging = true);
    }
  }

  void _handleVerticalDragUpdate(DragUpdateDetails details, double travelPx) {
    if (!_dragging) {
      setState(() => _dragging = true);
    }
    final safeTravel = travelPx > 120.0 ? travelPx : 400.0;
    final delta = -(details.primaryDelta ?? 0.0) / safeTravel;
    _controller.value = (_controller.value + delta).clamp(0.0, 1.0);
  }

  void _handleVerticalDragEnd(DragEndDetails details) {
    if (_dragging) {
      setState(() => _dragging = false);
    }
    final velocity = -(details.primaryVelocity ?? 0.0);
    if (velocity > 420.0) {
      expand();
    } else if (velocity < -420.0) {
      collapse();
    } else if (_controller.value >= 0.4) {
      expand();
    } else {
      collapse();
    }
  }

  void _handleVerticalDragCancel() {
    if (_dragging) {
      setState(() => _dragging = false);
    }
    if (_controller.value >= 0.4) {
      expand();
    } else {
      collapse();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight > 0 ? constraints.maxHeight : 844.0;
        final travel = (height - 80.0).clamp(240.0, height);

        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value;
            final sheetMounted = t > 0.001 || _dragging;
            final sheetInteractive = t >= 0.5;
            final shellOffstage = t >= 0.999 && !_dragging;
            final radius = lerpDouble(22.0, 0.0, t)!;
            final translateY = (1.0 - t) * height;
            final backdropScale = lerpDouble(1.0, 0.96, t)!;

            return PopScope(
              canPop: t <= 0.05,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop && t > 0.05) {
                  // Exit video fullscreen FIRST before collapsing Now Playing so
                  // Back never double-pops both layers simultaneously.
                  if (ref.read(advancedPlaybackProvider).isInFullscreen) {
                    ref
                        .read(advancedPlaybackProvider.notifier)
                        .exitVideoFullscreen();
                  } else {
                    collapse();
                  }
                }
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Offstage(
                    offstage: shellOffstage,
                    child: IgnorePointer(
                      ignoring: sheetInteractive,
                      child: ExcludeSemantics(
                        excluding: sheetInteractive,
                        child: ExcludeFocus(
                          excluding: sheetInteractive,
                          child: Transform.scale(
                            scale: VynMotion.isReduced(context)
                                ? 1.0
                                : backdropScale,
                            child: widget.shellBuilder(
                              context,
                              expand,
                              _handleVerticalDragStart,
                              (d) => _handleVerticalDragUpdate(d, travel),
                              _handleVerticalDragEnd,
                              _handleVerticalDragCancel,
                              t,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (sheetMounted)
                    IgnorePointer(
                      ignoring: !sheetInteractive && !_dragging,
                      child: ExcludeSemantics(
                        excluding: !sheetInteractive,
                        child: ExcludeFocus(
                          excluding: !sheetInteractive,
                          child: Transform.translate(
                            offset: Offset(0, translateY),
                            child: ClipRRect(
                              borderRadius: BorderRadius.vertical(
                                top: Radius.circular(radius),
                              ),
                              child: Opacity(
                                opacity: (t * 2.2).clamp(0.0, 1.0),
                                child: NowPlayingScreen(
                                  onCollapse: collapse,
                                  onOpenAudioDsp: widget.onOpenAudioDsp,
                                  onHeaderDragStart: _handleVerticalDragStart,
                                  onHeaderDragUpdate: (d) =>
                                      _handleVerticalDragUpdate(d, travel),
                                  onHeaderDragEnd: _handleVerticalDragEnd,
                                  onHeaderDragCancel: _handleVerticalDragCancel,
                                  karaokePaneBuilder: widget.karaokePaneBuilder,
                                  queuePaneBuilder: widget.queuePaneBuilder,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
