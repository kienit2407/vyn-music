import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../responsive/vyn_responsive.dart';
import '../theme/vyn_theme_data.dart';
import 'vyn_motion.dart';

/// Accessible, tactile interactive control honoring minimum platform touch targets
/// (`44pt` iOS/macOS, `48dp` Android), visible keyboard focus ring, subtle 115ms
/// press feedback, and Reduce Motion — never gating taps on animation completion.
class VynPressable extends StatefulWidget {
  const VynPressable({
    super.key,
    required this.child,
    required this.onPressed,
    this.semanticLabel,
    this.selected = false,
    this.enabled = true,
    this.borderRadius = 12.0,
    this.padding = EdgeInsets.zero,
    this.minTouchTarget,
    this.focusNode,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final bool selected;
  final bool enabled;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final double? minTouchTarget;
  final FocusNode? focusNode;

  bool get _isInteractive => enabled && onPressed != null;

  @override
  State<VynPressable> createState() => _VynPressableState();
}

class _VynPressableState extends State<VynPressable> {
  bool _pressed = false;
  bool _focused = false;
  bool _hovered = false;

  void _setPressed(bool value) {
    if (_pressed != value) {
      setState(() => _pressed = value);
    }
  }

  @override
  void didUpdateWidget(VynPressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget._isInteractive && _pressed) {
      _pressed = false;
    }
  }

  void _activate() {
    if (widget._isInteractive) {
      widget.onPressed!();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.maybeOf(context);
    final reducedMotion = VynMotion.isReduced(context);
    final minTarget =
        widget.minTouchTarget ?? VynTouchTarget.minForContext(context);
    final pressScale = reducedMotion
        ? 1.0
        : (theme?.preset.app.controls.pressScale ?? 0.94).clamp(0.88, 1.0);
    final duration = VynMotion.resolveDuration(
      context,
      VynMotionTokens.pressFeedback,
    );
    final curve = VynMotion.resolveCurve(context, VynCurves.standard);

    final focusColor = theme?.colors.focusRing ?? const Color(0xFFFF3048);
    final hoverFill = _hovered && widget._isInteractive
        ? (theme?.colors.textPrimary ?? const Color(0xFFFFFFFF)).withValues(
            alpha: 0.08,
          )
        : const Color(0x00000000);

    final content = AnimatedScale(
      scale: _pressed && widget._isInteractive ? pressScale : 1.0,
      duration: duration,
      curve: curve,
      child: AnimatedContainer(
        duration: duration,
        curve: curve,
        constraints: BoxConstraints(
          minWidth: minTarget,
          minHeight: minTarget,
        ),
        padding: widget.padding,
        decoration: BoxDecoration(
          color: hoverFill,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          border: _focused
              ? Border.all(color: focusColor, width: 2.0)
              : Border.all(color: const Color(0x00000000), width: 2.0),
        ),
        alignment: Alignment.center,
        child: widget.semanticLabel != null
            ? ExcludeSemantics(child: widget.child)
            : widget.child,
      ),
    );

    return Semantics(
      button: true,
      enabled: widget._isInteractive,
      selected: widget.selected,
      label: widget.semanticLabel,
      child: FocusableActionDetector(
        focusNode: widget.focusNode,
        enabled: widget._isInteractive,
        onShowFocusHighlight: (focused) {
          if (_focused != focused) setState(() => _focused = focused);
        },
        onShowHoverHighlight: (hovered) {
          if (_hovered != hovered) setState(() => _hovered = hovered);
        },
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _activate();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: widget._isInteractive ? (_) => _setPressed(true) : null,
          onTapUp: widget._isInteractive ? (_) => _setPressed(false) : null,
          onTapCancel: widget._isInteractive ? () => _setPressed(false) : null,
          onTap: widget._isInteractive ? _activate : null,
          child: content,
        ),
      ),
    );
  }
}
