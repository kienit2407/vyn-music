import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'vyn_icon_id.dart';

/// Visual variant of a Vyn vector control.
///
/// Active states such as `vyn.shuffle`, `vyn.repeat`, `vyn.repeat-1`, and
/// `vyn.heart` encode unmistakable geometric cues in [selected]/[filled]
/// so state is never communicated by color alone (`ICON_INVENTORY.md`).
enum VynIconVariant {
  outline,
  filled,
  selected,
}

/// Optical sizing tiers (`16`, `20`, `24`, `32`) with calibrated stroke weights
/// so physical stroke crispness stays uniform across sizes (`MIGRATION_PLAN.md` §5.2).
enum VynOpticalSize {
  s16(16.0, 2.15, 0.35),
  s20(20.0, 2.00, 0.20),
  s24(24.0, 1.85, 0.00),
  s32(32.0, 1.75, 0.00);

  const VynOpticalSize(this.logicalPx, this.baseStroke24, this.opticalInset24);

  final double logicalPx;

  /// Stroke width measured in the canonical 24×24 vector grid.
  final double baseStroke24;

  /// Subtle optical breathing inset on 24×24 grid for smaller sizes.
  final double opticalInset24;

  static VynOpticalSize nearest(double size) {
    if (size <= 17.5) return VynOpticalSize.s16;
    if (size <= 21.5) return VynOpticalSize.s20;
    if (size <= 27.5) return VynOpticalSize.s24;
    return VynOpticalSize.s32;
  }

  /// Computes calibrated 24-grid stroke width for any arbitrary logical [size].
  static double strokeWidthFor(double size, {double weightScale = 1.0}) {
    final safeScale = weightScale.isFinite ? weightScale.clamp(0.75, 1.4) : 1.0;
    final optical = nearest(size);
    return optical.baseStroke24 * safeScale;
  }
}

/// Immutable descriptor for rendering a first-party Vyn icon.
@immutable
class VynIconData {
  const VynIconData(
    this.id, {
    this.variant = VynIconVariant.outline,
    this.semanticLabel,
    this.matchTextDirection,
  });

  final VynIconId id;
  final VynIconVariant variant;
  final String? semanticLabel;
  final bool? matchTextDirection;

  String get effectiveSemanticLabel => semanticLabel ?? id.defaultSemanticLabel;
  bool get effectiveMatchTextDirection => matchTextDirection ?? id.isDirectional;

  VynIconData copyWith({
    VynIconId? id,
    VynIconVariant? variant,
    String? semanticLabel,
    bool? matchTextDirection,
  }) {
    return VynIconData(
      id ?? this.id,
      variant: variant ?? this.variant,
      semanticLabel: semanticLabel ?? this.semanticLabel,
      matchTextDirection: matchTextDirection ?? this.matchTextDirection,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynIconData &&
          other.id == id &&
          other.variant == variant &&
          other.semanticLabel == semanticLabel &&
          other.matchTextDirection == matchTextDirection;

  @override
  int get hashCode =>
      Object.hash(id, variant, semanticLabel, matchTextDirection);
}

/// Pre-built vector geometry on Vyn's canonical 24×24 coordinate space.
///
/// Cached per `(VynIconId, VynIconVariant)` so `CustomPainter.paint` never
/// allocates new `Path` objects during frames or scrolling.
@immutable
class VynIconGeometry {
  const VynIconGeometry({
    this.strokePath,
    this.fillPath,
    this.secondaryFillPath,
    this.strokeWeightMultiplier = 1.0,
  });

  /// Primary stroked vector linework (drawn with round caps & joins).
  final Path? strokePath;

  /// Primary solid filled shapes (e.g., filled heart, play triangle, indicator dots).
  final Path? fillPath;

  /// Soft translucent depth fill (e.g., subtle 18% inner tint on selected tabs).
  final Path? secondaryFillPath;

  /// Extra stroke emphasis (e.g., `1.12` on active/selected toggle controls).
  final double strokeWeightMultiplier;

  bool get isEmpty =>
      strokePath == null && fillPath == null && secondaryFillPath == null;

  /// Union bounding box across all present sub-paths (used in automated QA tests).
  Rect computeBounds() {
    Rect? acc;
    for (final path in [strokePath, fillPath, secondaryFillPath]) {
      if (path != null) {
        final b = path.getBounds();
        if (!b.isEmpty) {
          acc = acc == null ? b : acc.expandToInclude(b);
        }
      }
    }
    return acc ?? Rect.zero;
  }
}
