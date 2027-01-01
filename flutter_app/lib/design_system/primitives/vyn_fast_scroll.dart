import 'package:flutter/widgets.dart';

import '../motion/vyn_haptics.dart';
import '../theme/vyn_theme_data.dart';

/// Draggable fast-scroll overlay (`aeri-mobile FastScroll.kt` parity) for long
/// 1,000+ track playlists and libraries.
///
/// Zero background timers; attaches cleanly to an external [ScrollController]
/// and only shows the draggable thumb when content exceeds 1.5x viewport height.
class VynFastScroll extends StatefulWidget {
  const VynFastScroll({
    super.key,
    required this.controller,
    required this.child,
    this.labelForFraction,
  });

  final ScrollController controller;
  final Widget child;
  final String Function(double fraction)? labelForFraction;

  @override
  State<VynFastScroll> createState() => _VynFastScrollState();
}

class _VynFastScrollState extends State<VynFastScroll> {
  double _fraction = 0.0;
  bool _visible = false;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant VynFastScroll oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    if (!widget.controller.hasClients) return;
    final pos = widget.controller.position;
    final max = pos.maxScrollExtent;
    final show = max > pos.viewportDimension * 0.5;
    final nextFrac = max > 0 ? (pos.pixels / max).clamp(0.0, 1.0) : 0.0;
    if (show != _visible || (nextFrac - _fraction).abs() > 0.005) {
      setState(() {
        _visible = show;
        _fraction = nextFrac;
      });
    }
  }

  void _jumpToFraction(double fraction) {
    if (!widget.controller.hasClients) return;
    final pos = widget.controller.position;
    final target = (pos.maxScrollExtent * fraction.clamp(0.0, 1.0));
    widget.controller.jumpTo(target);
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return LayoutBuilder(
      builder: (context, constraints) {
        const thumbHeight = 44.0;
        final trackHeight = (constraints.maxHeight - thumbHeight - 16.0).clamp(
          1.0,
          double.infinity,
        );
        final topOffset = 8.0 + trackHeight * _fraction;
        final label = _dragging ? widget.labelForFraction?.call(_fraction) : null;

        return Stack(
          children: <Widget>[
            widget.child,
            if (_visible)
              Positioned(
                top: 0,
                bottom: 0,
                right: isRtl ? null : 2,
                left: isRtl ? 2 : null,
                width: 32,
                child: GestureDetector(
                  key: const Key('vyn-fast-scroll-track'),
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragStart: (_) {
                    VynHaptics.selection();
                    setState(() => _dragging = true);
                  },
                  onVerticalDragUpdate: (details) {
                    final localY = (details.localPosition.dy - thumbHeight / 2)
                        .clamp(0.0, trackHeight);
                    final frac = localY / trackHeight;
                    _jumpToFraction(frac);
                  },
                  onVerticalDragEnd: (_) => setState(() => _dragging = false),
                  onVerticalDragCancel: () => setState(() => _dragging = false),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      Positioned(
                        top: topOffset,
                        right: isRtl ? null : 2,
                        left: isRtl ? 2 : null,
                        child: DecoratedBox(
                          key: const Key('vyn-fast-scroll-thumb'),
                          decoration: BoxDecoration(
                            color: _dragging
                                ? theme.colors.accent
                                : theme.colors.textSecondary.withValues(
                                    alpha: theme.highContrast ? 0.9 : 0.55,
                                  ),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: SizedBox(
                            width: _dragging ? 8.0 : 5.0,
                            height: thumbHeight,
                          ),
                        ),
                      ),
                      if (label != null && label.isNotEmpty)
                        Positioned(
                          top: topOffset + 4,
                          right: isRtl ? null : 22,
                          left: isRtl ? 22 : null,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: theme.colors.surfaceElevated,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: theme.colors.accent),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Text(
                                label,
                                style: theme.typography.caption.copyWith(
                                  color: theme.colors.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
