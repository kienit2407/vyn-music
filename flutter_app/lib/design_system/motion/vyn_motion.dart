import 'package:flutter/widgets.dart';

import '../theme/vyn_theme_data.dart';

/// Canonical Vyn motion timing tokens aligned with `docs/migration/MOTION_SPEC.md`
/// and `docs/migration/MIGRATION_PLAN.md` §8.
abstract final class VynMotionTokens {
  /// Tap, press, and selection feedback (90–140 ms).
  static const Duration pressFeedback = Duration(milliseconds: 115);

  /// Filter chip, switch, and compact state toggle (160–220 ms).
  static const Duration chipToggle = Duration(milliseconds: 190);

  /// Anchored popup / menu / search popover enter (180–240 ms).
  static const Duration popupEnter = Duration(milliseconds: 220);

  /// Anchored popup / menu / search popover exit (180–220 ms).
  static const Duration popupExit = Duration(milliseconds: 180);

  /// Content crossfade on category/search/tab update (200–280 ms).
  static const Duration contentCrossfade = Duration(milliseconds: 240);

  /// Primary tab switch transition baseline (320 ms).
  static const Duration tabSwitch = Duration(milliseconds: 320);

  /// Settings navigation transition baseline (280 ms).
  static const Duration settingsTransition = Duration(milliseconds: 280);

  /// Mini player dock entrance (240 ms).
  static const Duration miniPlayerEnter = Duration(milliseconds: 240);

  /// Mini player dock exit (200 ms).
  static const Duration miniPlayerExit = Duration(milliseconds: 200);

  /// Bottom sheet interactive settle (260–340 ms).
  static const Duration sheetSettle = Duration(milliseconds: 300);

  /// Bottom sheet dismiss (220–280 ms).
  static const Duration sheetDismiss = Duration(milliseconds: 240);

  /// Structural width/height/rail resize interpolation (220–320 ms).
  static const Duration layoutResize = Duration(milliseconds: 260);

  /// Theme palette & artwork-derived color crossfade (350–500 ms).
  static const Duration themeCrossfade = Duration(milliseconds: 420);
}

/// Intentional easing curves with exponential deceleration from a visible state.
abstract final class VynCurves {
  static const Curve standard = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Curve enter = Cubic(0.16, 1.0, 0.30, 1.0);
  static const Curve exit = Cubic(0.40, 0.0, 1.0, 1.0);
  static const Curve springSettle = Curves.easeOutBack;
}

/// Runtime motion resolution honoring OS `disableAnimations` (Reduce Motion)
/// and Vyn's user-configurable `animationSpeed` without ever blocking input.
abstract final class VynMotion {
  /// Returns `true` when OS Reduce Motion, Vyn theme `reduceMotion`, or
  /// `animationSpeed <= 0` disables non-essential motion.
  static bool isReduced(BuildContext context) {
    final osDisabled = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final theme = VynTheme.maybeOf(context);
    if (osDisabled || (theme?.reduceMotion ?? false)) {
      return true;
    }
    final speed = theme?.animationSpeed ?? 1.0;
    return !speed.isFinite || speed <= 0.0;
  }

  /// Resolves an effective animation duration from [base] respecting Reduce Motion
  /// and theme animation speed. Never inflates `Duration.zero`.
  static Duration resolveDuration(
    BuildContext context,
    Duration base, {
    Duration reducedFallback = Duration.zero,
  }) {
    if (base <= Duration.zero) {
      return Duration.zero;
    }
    if (isReduced(context)) {
      return reducedFallback <= Duration.zero ? Duration.zero : reducedFallback;
    }
    final speed = VynTheme.maybeOf(context)?.animationSpeed ?? 1.0;
    final safeSpeed = speed.isFinite ? speed.clamp(0.25, 2.0) : 1.0;
    final ms = (base.inMilliseconds / safeSpeed).round();
    return Duration(milliseconds: ms.clamp(40, 1200));
  }

  /// Resolves an easing curve, collapsing bouncy springs to linear under Reduce Motion.
  static Curve resolveCurve(BuildContext context, Curve normal) {
    return isReduced(context) ? Curves.linear : normal;
  }
}
