import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Canonical Vyn responsive layout classes strictly driven by available logical
/// width AFTER safe-area and foldable hinge partitioning (`RESPONSIVE_SPEC.md`).
enum VynLayoutClass {
  /// `< 360`: Very compact phone; single column, prioritize core actions.
  xCompact,

  /// `360–479`: Standard phone portrait.
  compact,

  /// `480–599`: Large handset / narrow split window.
  medium,

  /// `600–839`: Small tablet / unfolded foldable; navigation rail.
  expanded,

  /// `840–1199`: Large tablet; two-pane sidebar + content.
  large,

  /// `>= 1200`: Landscape large tablet; multi-region with optional right pane.
  xLarge;

  static VynLayoutClass fromWidth(double availableWidth) {
    final w = availableWidth.isFinite ? availableWidth : 390.0;
    if (w < 360.0) return VynLayoutClass.xCompact;
    if (w < 480.0) return VynLayoutClass.compact;
    if (w < 600.0) return VynLayoutClass.medium;
    if (w < 840.0) return VynLayoutClass.expanded;
    if (w < 1200.0) return VynLayoutClass.large;
    return VynLayoutClass.xLarge;
  }

  bool get isPhone =>
      this == VynLayoutClass.xCompact ||
      this == VynLayoutClass.compact ||
      this == VynLayoutClass.medium;

  bool get isTablet => !isPhone;

  bool get usesBottomDock => isPhone;

  bool get usesNavigationRail => this == VynLayoutClass.expanded;

  bool get usesSidebar =>
      this == VynLayoutClass.large || this == VynLayoutClass.xLarge;

  bool get supportsSecondaryPane => this == VynLayoutClass.xLarge;

  int get recommendedGridColumns => switch (this) {
    VynLayoutClass.xCompact => 2,
    VynLayoutClass.compact => 2,
    VynLayoutClass.medium => 3,
    VynLayoutClass.expanded => 3,
    VynLayoutClass.large => 4,
    VynLayoutClass.xLarge => 5,
  };

  /// Maximum readable measure for prose/settings forms (`RESPONSIVE_SPEC.md`).
  double get maxReadableWidth => isTablet ? 720.0 : double.infinity;

  /// Horizontal screen margin tuned to available width.
  double get horizontalPadding => switch (this) {
    VynLayoutClass.xCompact => 12.0,
    VynLayoutClass.compact => 16.0,
    VynLayoutClass.medium => 18.0,
    VynLayoutClass.expanded => 20.0,
    VynLayoutClass.large => 24.0,
    VynLayoutClass.xLarge => 28.0,
  };
}

/// Platform-aware minimum interactive hit target (`44pt` iOS/macOS, `48dp` Android).
abstract final class VynTouchTarget {
  static double minLogicalSize(TargetPlatform platform) {
    return switch (platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => 44.0,
      TargetPlatform.android ||
      TargetPlatform.fuchsia ||
      TargetPlatform.linux ||
      TargetPlatform.windows => 48.0,
    };
  }

  static double minForContext(BuildContext context) =>
      minLogicalSize(defaultTargetPlatform);
}

/// Foldable display hinge geometry translated strictly into the local container's
/// coordinate space (`containerOrigin` accounts for `SafeArea` / parent offsets).
@immutable
class VynHingeGeometry {
  const VynHingeGeometry({
    required this.totalSize,
    this.verticalHinge,
    this.horizontalHinge,
  });

  final Size totalSize;

  /// Vertical hinge rect in LOCAL container coordinates.
  final Rect? verticalHinge;

  /// Horizontal hinge rect in LOCAL container coordinates.
  final Rect? horizontalHinge;

  bool get hasVerticalSplit => verticalHinge != null;
  bool get hasHorizontalSplit => horizontalHinge != null;

  /// Physical left pane width in local coordinates.
  double get leftPaneWidth => verticalHinge != null
      ? verticalHinge!.left.clamp(0.0, totalSize.width)
      : totalSize.width;

  double get hingeWidth => verticalHinge?.width ?? 0.0;

  /// Physical right pane width in local coordinates.
  double get rightPaneWidth => verticalHinge != null
      ? (totalSize.width - verticalHinge!.right).clamp(0.0, totalSize.width)
      : 0.0;

  /// Alias preserving physical-left semantics for LTR callers.
  double get startPaneWidth => leftPaneWidth;

  /// Alias preserving physical-right semantics for LTR callers.
  double get endPaneWidth => rightPaneWidth;

  /// Physical top pane height in local coordinates (tabletop/flex posture).
  double get topPaneHeight => horizontalHinge != null
      ? horizontalHinge!.top.clamp(0.0, totalSize.height)
      : totalSize.height;

  double get horizontalHingeHeight => horizontalHinge?.height ?? 0.0;

  /// Physical bottom pane height in local coordinates (tabletop/flex posture).
  double get bottomPaneHeight => horizontalHinge != null
      ? (totalSize.height - horizontalHinge!.bottom).clamp(0.0, totalSize.height)
      : 0.0;

  /// Real usable logical width of the primary region after hinge partitioning.
  double get primaryUsableWidth => hasVerticalSplit
      ? math.max(leftPaneWidth, rightPaneWidth)
      : totalSize.width;

  VynLayoutClass get layoutClass =>
      VynLayoutClass.fromWidth(primaryUsableWidth);

  /// Extracts splitting hinge/fold features from global [displayFeatures] and
  /// shifts them into the local container whose top-left sits at [containerOrigin].
  static VynHingeGeometry resolve({
    required Size viewportSize,
    required List<DisplayFeature> displayFeatures,
    Offset containerOrigin = Offset.zero,
  }) {
    Rect? vertical;
    Rect? horizontal;
    final localRect = Offset.zero & viewportSize;

    for (final feature in displayFeatures) {
      final isPhysicalSplit =
          feature.type == DisplayFeatureType.hinge ||
          (feature.type == DisplayFeatureType.fold &&
              feature.state == DisplayFeatureState.postureHalfOpened);
      if (!isPhysicalSplit) continue;

      final localBounds = feature.bounds.shift(-containerOrigin);
      final clipped = localBounds.intersect(localRect);
      if (clipped.width < 0 || clipped.height < 0) continue;

      final spansVertically =
          clipped.height >= viewportSize.height * 0.7 &&
          clipped.left > 48.0 &&
          clipped.right < viewportSize.width - 48.0;
      final spansHorizontally =
          clipped.width >= viewportSize.width * 0.7 &&
          clipped.top > 48.0 &&
          clipped.bottom < viewportSize.height - 48.0;

      if (spansVertically && vertical == null) {
        vertical = clipped;
      } else if (spansHorizontally && horizontal == null) {
        horizontal = clipped;
      }
    }

    return VynHingeGeometry(
      totalSize: viewportSize,
      verticalHinge: vertical,
      horizontalHinge: horizontal,
    );
  }

  /// Resolves hinge geometry for a widget's [constraints], translating global
  /// `displayFeatures` by [containerOrigin] (e.g. `SafeArea` left/top inset).
  static VynHingeGeometry fromContext(
    BuildContext context,
    BoxConstraints constraints, {
    Offset? containerOrigin,
  }) {
    final media = MediaQuery.maybeOf(context);
    final size = Size(
      constraints.hasBoundedWidth
          ? constraints.maxWidth
          : (media?.size.width ?? 390.0),
      constraints.hasBoundedHeight
          ? constraints.maxHeight
          : (media?.size.height ?? 844.0),
    );
    var origin = containerOrigin;
    if (origin == null) {
      final renderObject = context.findRenderObject();
      if (renderObject is RenderBox && renderObject.hasSize) {
        origin = renderObject.localToGlobal(Offset.zero);
      } else {
        origin = Offset.zero;
      }
    }
    return resolve(
      viewportSize: size,
      displayFeatures: media?.displayFeatures ?? const [],
      containerOrigin: origin,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynHingeGeometry &&
          other.totalSize == totalSize &&
          other.verticalHinge == verticalHinge &&
          other.horizontalHinge == horizontalHinge;

  @override
  int get hashCode => Object.hash(totalSize, verticalHinge, horizontalHinge);
}

/// Hinge-aware two-pane container that keeps artwork and controls completely off
/// physical vertical AND horizontal hinges on foldable devices, preserving exact
/// physical alignment even under asymmetric hinges and RTL (`RESPONSIVE_SPEC.md`).
class VynTwoPaneLayout extends StatelessWidget {
  const VynTwoPaneLayout({
    super.key,
    required this.startPane,
    required this.endPane,
    this.startFraction = 0.42,
    this.paneGap = 16.0,
    this.minPaneWidth = 260.0,
    this.containerOrigin,
  });

  final Widget startPane;
  final Widget endPane;
  final double startFraction;
  final double paneGap;
  final double minPaneWidth;
  final Offset? containerOrigin;

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.maybeOf(context) == TextDirection.rtl;
    return LayoutBuilder(
      builder: (context, constraints) {
        final hinge = VynHingeGeometry.fromContext(
          context,
          constraints,
          containerOrigin: containerOrigin,
        );
        if (hinge.hasVerticalSplit &&
            hinge.leftPaneWidth >= 160.0 &&
            hinge.rightPaneWidth >= 160.0) {
          // Use physical LTR Row so leftPaneWidth stays on physical left and
          // rightPaneWidth stays on physical right even when asymmetric in RTL.
          final physicalLeft = isRtl ? endPane : startPane;
          final physicalRight = isRtl ? startPane : endPane;
          return Row(
            textDirection: TextDirection.ltr,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
              SizedBox(
                key: const Key('vyn-hinge-spacer'),
                width: hinge.hingeWidth,
              ),
              SizedBox(width: hinge.rightPaneWidth, child: physicalRight),
            ],
          );
        }

        if (hinge.hasHorizontalSplit &&
            hinge.topPaneHeight >= 160.0 &&
            hinge.bottomPaneHeight >= 160.0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: hinge.topPaneHeight, child: startPane),
              SizedBox(
                key: const Key('vyn-horizontal-hinge-spacer'),
                height: hinge.horizontalHingeHeight,
              ),
              SizedBox(height: hinge.bottomPaneHeight, child: endPane),
            ],
          );
        }

        final width = constraints.maxWidth;
        if (width >= minPaneWidth * 2 + paneGap) {
          final startWidth = (width - paneGap) * startFraction.clamp(0.25, 0.7);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: startWidth, child: startPane),
              SizedBox(width: paneGap),
              Expanded(child: endPane),
            ],
          );
        }

        return startPane;
      },
    );
  }
}
