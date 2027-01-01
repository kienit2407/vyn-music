import 'dart:async';

import 'package:flutter/services.dart';

/// Subtle tactile feedback helpers for mobile gestures & controls.
/// Strictly event-driven (zero background timers/battery overhead).
abstract final class VynHaptics {
  static bool enabled = true;

  static void selection() {
    if (!enabled) return;
    unawaited(HapticFeedback.selectionClick());
  }

  static void light() {
    if (!enabled) return;
    unawaited(HapticFeedback.lightImpact());
  }

  static void medium() {
    if (!enabled) return;
    unawaited(HapticFeedback.mediumImpact());
  }
}
