import 'dart:ui';

import 'package:flutter/widgets.dart';

import '../theme/vyn_theme_data.dart';

/// Semantic placement role for a Vyn Liquid Glass surface (`MIGRATION_PLAN.md` §6).
enum VynGlassRole {
  navigationDock,
  miniPlayer,
  searchCapsule,
  floatingControl,
  contextMenu,
  sheet,
  networkBanner,
}

/// Active rendering strategy chosen by [VynGlassSurface] based on accessibility
/// settings and GPU nested-backdrop protection.
enum VynGlassRenderMode {
  /// Single GPU-bounded `BackdropFilter` blur + translucent tint + specular rim.
  frosted,

  /// High-legibility solid/opaque surface when Reduce Transparency, High Contrast,
  /// or nested-glass protection is active.
  solidFallback,
}

/// Tracks whether an ancestor already owns a live `BackdropFilter` so nested
/// [VynGlassSurface] widgets never stack multiple GPU blur passes.
class _VynGlassBackdropScope extends InheritedWidget {
  const _VynGlassBackdropScope({
    required this.hasActiveBackdrop,
    required super.child,
  });

  final bool hasActiveBackdrop;

  static bool isInsideBackdrop(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<_VynGlassBackdropScope>()
            ?.hasActiveBackdrop ??
        false;
  }

  @override
  bool updateShouldNotify(_VynGlassBackdropScope oldWidget) =>
      hasActiveBackdrop != oldWidget.hasActiveBackdrop;
}

/// Vyn Liquid Glass surface primitive (`MIGRATION_PLAN.md` §6).
///
/// - Renders a single `BackdropFilter` (`TileMode.clamp`) frosted surface with
///   full-surface `colors.glassTint` backing, subtle top-edge specular sheen
///   composited over the tint (never discarding RGB), and hairline rim border.
/// - Automatically degrades to a crisp, high-contrast opaque surface when
///   `reducedTransparency`, `highContrast`, `forceOpaque`, or `chrome.glass <= 0`
///   is active.
/// - Automatically prevents nested `BackdropFilter` stacking via
///   [_VynGlassBackdropScope] to protect 60/120 Hz GPU frame budgets.
/// - Never inserts a full-screen black overlay behind Search surfaces.
class VynGlassSurface extends StatelessWidget {
  const VynGlassSurface({
    super.key,
    required this.child,
    this.role = VynGlassRole.floatingControl,
    this.borderRadius,
    this.padding,
    this.blurSigma,
    this.forceOpaque = false,
  });

  final Widget child;
  final VynGlassRole role;
  final BorderRadiusGeometry? borderRadius;
  final EdgeInsetsGeometry? padding;
  final double? blurSigma;
  final bool forceOpaque;

  /// Deterministically computes whether this surface paints a live blur pass or
  /// an opaque/nested fallback.
  static VynGlassRenderMode resolveRenderMode(
    BuildContext context, {
    required VynThemeData theme,
    bool forceOpaque = false,
    double? blurSigmaOverride,
  }) {
    if (forceOpaque || theme.reducedTransparency || theme.highContrast) {
      return VynGlassRenderMode.solidFallback;
    }
    if (_VynGlassBackdropScope.isInsideBackdrop(context)) {
      return VynGlassRenderMode.solidFallback;
    }
    final sigma = blurSigmaOverride ?? _defaultBlurSigma(theme);
    if (!sigma.isFinite || sigma <= 0.5) {
      return VynGlassRenderMode.solidFallback;
    }
    return VynGlassRenderMode.frosted;
  }

  static double _defaultBlurSigma(VynThemeData theme) {
    final glassScale = theme.preset.chrome.glass.clamp(0.0, 2.0);
    if (glassScale <= 0.0) return 0.0;
    return (16.0 * glassScale).clamp(8.0, 26.0);
  }

  double _roleBlurSigma(VynThemeData theme) {
    if (blurSigma != null) {
      return blurSigma!.isFinite ? blurSigma!.clamp(0.0, 32.0) : 0.0;
    }
    // Preset explicitly disabled glass (`chrome.glass <= 0`) -> no blur anywhere.
    if (theme.preset.chrome.glass <= 0.0) {
      return 0.0;
    }
    final presetGlass = theme.preset.app.glass;
    final slotBlur = switch (role) {
      VynGlassRole.navigationDock || VynGlassRole.miniPlayer =>
        presetGlass.bar?.blurPx,
      VynGlassRole.searchCapsule =>
        presetGlass.search?.blurPx ?? presetGlass.topBar?.blurPx,
      VynGlassRole.contextMenu => presetGlass.menu?.blurPx,
      VynGlassRole.sheet => presetGlass.dialog?.blurPx,
      VynGlassRole.networkBanner => presetGlass.toast?.blurPx,
      VynGlassRole.floatingControl => presetGlass.topBar?.blurPx,
    };
    if (slotBlur != null) {
      // Honor explicit slot blur == 0.0 instead of falling back to 16.0.
      if (slotBlur <= 0.0) return 0.0;
      return slotBlur.clamp(6.0, 28.0);
    }
    return _defaultBlurSigma(theme);
  }

  BorderRadiusGeometry _resolveBorderRadius(VynThemeData theme) {
    if (borderRadius != null) return borderRadius!;
    final r = switch (role) {
      VynGlassRole.navigationDock => theme.radii.playerBar.clamp(16.0, 28.0),
      VynGlassRole.miniPlayer => theme.radii.playerBar.clamp(14.0, 26.0),
      VynGlassRole.searchCapsule => theme.radii.search.clamp(14.0, 999.0),
      VynGlassRole.contextMenu => theme.radii.menu.clamp(12.0, 24.0),
      VynGlassRole.sheet => theme.radii.panel.clamp(16.0, 28.0),
      VynGlassRole.networkBanner => theme.radii.card.clamp(12.0, 20.0),
      VynGlassRole.floatingControl => theme.radii.panel.clamp(12.0, 24.0),
    };
    return BorderRadius.circular(r);
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final sigma = _roleBlurSigma(theme);
    final mode = resolveRenderMode(
      context,
      theme: theme,
      forceOpaque: forceOpaque,
      blurSigmaOverride: sigma,
    );
    final radius = _resolveBorderRadius(theme);
    final isNested = _VynGlassBackdropScope.isInsideBackdrop(context);

    final Color surfaceFill;
    if (mode == VynGlassRenderMode.frosted) {
      surfaceFill = colors.glassTint;
    } else if (theme.reducedTransparency || theme.highContrast || forceOpaque) {
      surfaceFill = role == VynGlassRole.contextMenu
          ? colors.menuSurface
          : colors.surfaceElevated;
    } else if (isNested) {
      // Inner surface inside an active glass backdrop uses subtle tonal contrast
      // without adding a second expensive blur pass.
      surfaceFill = colors.surfaceElevated.withValues(alpha: 0.72);
    } else {
      surfaceFill = colors.surfaceElevated;
    }

    final borderWidth = theme.highContrast ? 1.5 : 1.0;

    // Composite the specular highlight directly OVER `surfaceFill` in the gradient
    // so `BoxDecoration` preserves `colors.glassTint` across 100% of the surface
    // (setting both `color` and a transparent-bottom `gradient` would discard `color`).
    final hasSheen =
        mode == VynGlassRenderMode.frosted && colors.glassHighlight.a > 0;
    final BoxDecoration decoration;
    if (hasSheen) {
      final sheenOverlay = colors.glassHighlight.withValues(
        alpha: (colors.glassHighlight.a * 0.45).clamp(0.0, 1.0),
      );
      final topComposited = Color.alphaBlend(sheenOverlay, surfaceFill);
      decoration = BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.24, 1.0],
          colors: [topComposited, surfaceFill, surfaceFill],
        ),
        borderRadius: radius,
        border: Border.all(color: colors.glassBorder, width: borderWidth),
      );
    } else {
      decoration = BoxDecoration(
        color: surfaceFill,
        borderRadius: radius,
        border: Border.all(color: colors.glassBorder, width: borderWidth),
      );
    }

    final innerContent = DecoratedBox(
      decoration: decoration,
      child: padding != null ? Padding(padding: padding!, child: child) : child,
    );

    if (mode == VynGlassRenderMode.frosted) {
      return ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: sigma,
            tileMode: TileMode.clamp,
          ),
          child: _VynGlassBackdropScope(
            hasActiveBackdrop: true,
            child: innerContent,
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: radius,
      child: innerContent,
    );
  }
}
