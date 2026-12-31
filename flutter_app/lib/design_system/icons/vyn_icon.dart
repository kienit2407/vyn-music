import 'package:flutter/widgets.dart';

import '../theme/vyn_theme_data.dart';
import 'vyn_icon_data.dart';
import 'vyn_icon_id.dart';
import 'vyn_icon_registry.dart';

/// First-party Vyn vector icon widget painted directly on Vyn's 24×24 grid.
///
/// Supports optical size calibration (`16`, `20`, `24`, `32`), outline/filled/
/// selected states, RTL directional mirroring, theme color/scale/alpha adaptation
/// without double-dimming disabled states, and TalkBack/VoiceOver semantics.
class VynIcon extends StatelessWidget {
  const VynIcon(
    this.icon, {
    super.key,
    this.size = 24.0,
    this.color,
    this.strokeScale = 1.0,
    this.semanticLabel,
    this.excludeFromSemantics = false,
    this.enabled = true,
  });

  /// Convenience constructor from a [VynIconId] and [VynIconVariant].
  VynIcon.id(
    VynIconId id, {
    super.key,
    VynIconVariant variant = VynIconVariant.outline,
    this.size = 24.0,
    this.color,
    this.strokeScale = 1.0,
    this.semanticLabel,
    this.excludeFromSemantics = false,
    this.enabled = true,
    bool? matchTextDirection,
  }) : icon = VynIconData(
         id,
         variant: variant,
         semanticLabel: semanticLabel,
         matchTextDirection: matchTextDirection,
       );

  final VynIconData icon;
  final double size;
  final Color? color;
  final double strokeScale;
  final String? semanticLabel;
  final bool excludeFromSemantics;
  final bool enabled;

  /// Shared color resolution helper preserving WCAG/High-Contrast disabled floor.
  static Color resolveColor({
    required VynThemeData? theme,
    required bool enabled,
    required bool isSelected,
    Color? overrideColor,
  }) {
    if (!enabled) {
      if (overrideColor != null) {
        final alphaMul = (theme?.highContrast ?? false) ? 1.0 : 0.6;
        return overrideColor.withValues(
          alpha: (overrideColor.a * alphaMul).clamp(0.0, 1.0),
        );
      }
      // `disabledForeground` is already contrast-calibrated (`>= 3.2:1` normal /
      // `>= 4.5:1` High Contrast) — never double-dim its alpha.
      return theme?.colors.disabledForeground ?? const Color(0xFF8C8696);
    }

    final base = overrideColor ??
        (isSelected ? theme?.colors.accent : theme?.colors.textPrimary) ??
        const Color(0xFFF2F0F5);
    final iconAlpha = (theme?.highContrast ?? false)
        ? 1.0
        : (theme?.preset.chrome.iconAlpha ?? 1.0);
    return base.withValues(alpha: (base.a * iconAlpha).clamp(0.0, 1.0));
  }

  /// Resolves logical icon size with theme `chrome.iconScale` adaptation.
  static double resolveScaledSize(double size, VynThemeData? theme) {
    final safeSize = size.isFinite && size > 0 ? size : 24.0;
    final themeScale = theme?.preset.chrome.iconScale ?? 1.0;
    return safeSize * themeScale.clamp(0.75, 1.5);
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.maybeOf(context);
    final resolvedColor = resolveColor(
      theme: theme,
      enabled: enabled,
      isSelected: icon.variant == VynIconVariant.selected,
      overrideColor: color,
    );
    final scaledSize = resolveScaledSize(size, theme);
    final optical = VynOpticalSize.nearest(scaledSize);
    final strokeWidth24 = VynOpticalSize.strokeWidthFor(
      scaledSize,
      weightScale: strokeScale,
    );
    final geometry = VynIconRegistry.resolve(icon.id, variant: icon.variant);
    final isRtl = Directionality.maybeOf(context) == TextDirection.rtl;
    final shouldMirror = isRtl && icon.effectiveMatchTextDirection;

    final paintBox = SizedBox(
      width: scaledSize,
      height: scaledSize,
      child: CustomPaint(
        painter: _VynVectorPainter(
          geometry: geometry,
          color: resolvedColor,
          strokeWidth24: strokeWidth24,
          opticalInset24: optical.opticalInset24,
          mirrorHorizontally: shouldMirror,
        ),
      ),
    );

    if (excludeFromSemantics) {
      return ExcludeSemantics(child: paintBox);
    }

    return Semantics(
      label: semanticLabel ?? icon.effectiveSemanticLabel,
      selected: icon.variant == VynIconVariant.selected,
      enabled: enabled,
      image: true,
      child: paintBox,
    );
  }
}

class _VynVectorPainter extends CustomPainter {
  const _VynVectorPainter({
    required this.geometry,
    required this.color,
    required this.strokeWidth24,
    required this.opticalInset24,
    required this.mirrorHorizontally,
  });

  final VynIconGeometry geometry;
  final Color color;
  final double strokeWidth24;
  final double opticalInset24;
  final bool mirrorHorizontally;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    canvas.save();
    final scaleX = size.width / 24.0;
    final scaleY = size.height / 24.0;
    if (mirrorHorizontally) {
      canvas.translate(size.width, 0.0);
      canvas.scale(-scaleX, scaleY);
    } else {
      canvas.scale(scaleX, scaleY);
    }

    if (opticalInset24 > 0.0) {
      final innerScale = (24.0 - 2.0 * opticalInset24) / 24.0;
      canvas.translate(opticalInset24, opticalInset24);
      canvas.scale(innerScale, innerScale);
    }

    final secondary = geometry.secondaryFillPath;
    if (secondary != null) {
      final secondaryPaint = Paint()
        ..color = color.withValues(alpha: (color.a * 0.22).clamp(0.0, 1.0))
        ..style = PaintingStyle.fill
        ..isAntiAlias = true;
      canvas.drawPath(secondary, secondaryPaint);
    }

    final fill = geometry.fillPath;
    if (fill != null) {
      final fillPaint = Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true;
      canvas.drawPath(fill, fillPaint);
    }

    final stroke = geometry.strokePath;
    if (stroke != null) {
      final strokePaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth24 * geometry.strokeWeightMultiplier
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true;
      canvas.drawPath(stroke, strokePaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_VynVectorPainter oldDelegate) =>
      oldDelegate.geometry != geometry ||
      oldDelegate.color != color ||
      oldDelegate.strokeWidth24 != strokeWidth24 ||
      oldDelegate.opticalInset24 != opticalInset24 ||
      oldDelegate.mirrorHorizontally != mirrorHorizontally;
}
