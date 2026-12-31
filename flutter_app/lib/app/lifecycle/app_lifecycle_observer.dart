import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../features/player/domain/entities/playback_state.dart';
import '../../features/player/domain/usecases/player_usecases.dart';

/// Maps Flutter [AppLifecycleState] transitions into pure-Dart [AppLifecycleSignal]s.
///
/// Invariant (`BRIDGE_CONTRACT.md`):
/// - Home, lock screen, and background NEVER invoke `shutdown()` or stop active playback.
/// - `detached` notifies `uiDetached` so background playback & media controls keep running.
AppLifecycleSignal mapFlutterLifecycle(AppLifecycleState state) {
  return switch (state) {
    AppLifecycleState.resumed => AppLifecycleSignal.foreground,
    AppLifecycleState.inactive => AppLifecycleSignal.background,
    AppLifecycleState.hidden => AppLifecycleSignal.background,
    AppLifecycleState.paused => AppLifecycleSignal.background,
    AppLifecycleState.detached => AppLifecycleSignal.uiDetached,
  };
}

/// Bridges Flutter widget lifecycle into the single Rust owner via [ForwardAppLifecycleUseCase].
class AppLifecycleBridge extends StatefulWidget {
  const AppLifecycleBridge({
    super.key,
    required this.forwardLifecycle,
    required this.child,
  });

  final ForwardAppLifecycleUseCase forwardLifecycle;
  final Widget child;

  @override
  State<AppLifecycleBridge> createState() => _AppLifecycleBridgeState();
}

class _AppLifecycleBridgeState extends State<AppLifecycleBridge>
    with WidgetsBindingObserver {
  AppLifecycleSignal? _lastSignal;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_dispatch(AppLifecycleSignal.uiAttached));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_lastSignal != AppLifecycleSignal.uiDetached) {
      unawaited(_dispatch(AppLifecycleSignal.uiDetached));
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    unawaited(_dispatch(mapFlutterLifecycle(state)));
  }

  Future<void> _dispatch(AppLifecycleSignal signal) async {
    if (_lastSignal == signal) return;
    _lastSignal = signal;
    try {
      await widget.forwardLifecycle(signal);
    } catch (_) {
      // Never crash UI on lifecycle notification failure (e.g., during shutdown).
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
