/// Music Recognition controller (`MIGRATION_PLAN.md` §12 Phase 12).
///
/// Owns the recognition lifecycle: permission gating, microphone route
/// capture/restore, attempt fencing, and honest outcome handling. A
/// monotonic session id fences every async call so cancelled or superseded
/// attempts never mutate state or record stale results.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/domain/entities/device_library_entities.dart';
import '../../domain/entities/recognition_entities.dart';
import '../../domain/repositories/recognition_gateway.dart';

/// Immutable UI state of the recognition flow.
@immutable
class RecognitionUiState {
  const RecognitionUiState({
    this.phase = RecognitionPhase.idle,
    this.permissionStatus = MicrophonePermissionStatus.notDetermined,
    this.attemptCount = 0,
    this.lastMatchedEntry,
    this.activeRouteSnapshot,
    this.routeRestoredCount = 0,
    this.openedSettingsPendingReturn = false,
    this.statusMessage,
    this.errorMessage,
  });

  final RecognitionPhase phase;
  final MicrophonePermissionStatus permissionStatus;
  final int attemptCount;
  final RecognizedTrackEntity? lastMatchedEntry;
  final AudioRouteSnapshot? activeRouteSnapshot;
  final int routeRestoredCount;
  final bool openedSettingsPendingReturn;
  final String? statusMessage;
  final String? errorMessage;

  RecognitionUiState copyWith({
    RecognitionPhase? phase,
    MicrophonePermissionStatus? permissionStatus,
    int? attemptCount,
    Object? lastMatchedEntry = _unset,
    Object? activeRouteSnapshot = _unset,
    int? routeRestoredCount,
    bool? openedSettingsPendingReturn,
    Object? statusMessage = _unset,
    Object? errorMessage = _unset,
  }) {
    return RecognitionUiState(
      phase: phase ?? this.phase,
      permissionStatus: permissionStatus ?? this.permissionStatus,
      attemptCount: attemptCount ?? this.attemptCount,
      lastMatchedEntry: identical(lastMatchedEntry, _unset)
          ? this.lastMatchedEntry
          : lastMatchedEntry as RecognizedTrackEntity?,
      activeRouteSnapshot: identical(activeRouteSnapshot, _unset)
          ? this.activeRouteSnapshot
          : activeRouteSnapshot as AudioRouteSnapshot?,
      routeRestoredCount: routeRestoredCount ?? this.routeRestoredCount,
      openedSettingsPendingReturn:
          openedSettingsPendingReturn ?? this.openedSettingsPendingReturn,
      statusMessage: identical(statusMessage, _unset)
          ? this.statusMessage
          : statusMessage as String?,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RecognitionUiState &&
          other.phase == phase &&
          other.permissionStatus == permissionStatus &&
          other.attemptCount == attemptCount &&
          other.lastMatchedEntry == lastMatchedEntry &&
          other.activeRouteSnapshot == activeRouteSnapshot &&
          other.routeRestoredCount == routeRestoredCount &&
          other.openedSettingsPendingReturn == openedSettingsPendingReturn &&
          other.statusMessage == statusMessage &&
          other.errorMessage == errorMessage;

  @override
  int get hashCode => Object.hash(
        phase,
        permissionStatus,
        attemptCount,
        lastMatchedEntry,
        activeRouteSnapshot,
        routeRestoredCount,
        openedSettingsPendingReturn,
        statusMessage,
        errorMessage,
      );
}

const Object _unset = Object();

/// Drives the recognition flow against a [RecognitionGateway].
class RecognitionController extends StateNotifier<RecognitionUiState> {
  RecognitionController({
    required RecognitionGateway gateway,
    required bool Function(RecognizedTrackEntity entry) onVerifiedMatch,
    int Function()? nowEpochMs,
  })  : _gateway = gateway,
        _onVerifiedMatch = onVerifiedMatch,
        _nowEpochMs = nowEpochMs ?? (() => DateTime.now().millisecondsSinceEpoch),
        super(const RecognitionUiState());

  final RecognitionGateway _gateway;
  final bool Function(RecognizedTrackEntity entry) _onVerifiedMatch;
  final int Function() _nowEpochMs;

  /// Monotonic session id. Every async operation captures its own session and
  /// is discarded when a newer session (or a cancel) supersedes it.
  int _sessionId = 0;
  bool _cancelled = false;

  /// The route snapshot currently held by this controller, if any. Exactly
  /// one of [cancelRecognition] or the in-flight `finally` restores it.
  AudioRouteSnapshot? _heldSnapshot;

  int get _now => _nowEpochMs();

  /// Runs one full recognition attempt: permission gate, route capture,
  /// listening, and honest outcome handling. The captured route is always
  /// released exactly once, even on cancel or error.
  Future<void> startRecognition() async {
    if (state.phase == RecognitionPhase.listening ||
        state.phase == RecognitionPhase.matching) {
      return;
    }

    _cancelled = false;
    final mySession = ++_sessionId;

    state = state.copyWith(
      phase: RecognitionPhase.requestingPermission,
      statusMessage: null,
      errorMessage: null,
    );

    var permission = await _gateway.checkPermission();
    if (permission == MicrophonePermissionStatus.notDetermined ||
        permission == MicrophonePermissionStatus.denied) {
      permission = await _gateway.requestPermission();
    }
    if (!mounted || _sessionId != mySession) return;

    state = state.copyWith(permissionStatus: permission);

    if (permission == MicrophonePermissionStatus.denied) {
      state = state.copyWith(
        phase: RecognitionPhase.permissionDenied,
        statusMessage:
            'Microphone access is off. Tap retry to ask again, or enable it '
            'in OS Settings.',
      );
      return;
    }
    if (permission == MicrophonePermissionStatus.permanentlyDenied ||
        permission == MicrophonePermissionStatus.restricted) {
      state = state.copyWith(
        phase: RecognitionPhase.permanentlyDenied,
        statusMessage:
            'Microphone access is blocked by the system. Open OS Settings to '
            'grant it, then return here.',
      );
      return;
    }

    final snapshot = await _gateway.acquireMicrophoneRoute();
    if (_sessionId != mySession) {
      // Superseded before we could hold the route: release it right away.
      await _gateway.releaseMicrophoneRoute(snapshot);
      return;
    }
    _heldSnapshot = snapshot;

    final nextAttempt = state.attemptCount + 1;
    state = state.copyWith(
      phase: RecognitionPhase.listening,
      attemptCount: nextAttempt,
      activeRouteSnapshot: snapshot,
      statusMessage: 'Listening… play some music and Vyn will recognize it.',
    );

    try {
      final outcome = await _gateway.recognizeFromMicrophone(
        attemptNumber: nextAttempt,
        isCancelled: () => _sessionId != mySession || _cancelled,
      );

      if (!mounted || _sessionId != mySession || _cancelled) return;

      if (outcome.isVerifiedMatch) {
        final entry = RecognizedTrackEntity(
          id: 'rec_${_now}_$nextAttempt',
          track: outcome.track!,
          recognizedAtEpochMs: _now,
          confidencePercent: outcome.confidencePercent,
          sourceLabel: outcome.sourceLabel.isEmpty
              ? 'Music recognition'
              : outcome.sourceLabel,
          accentArgb: outcome.accentArgb,
        );
        _onVerifiedMatch(entry);
        state = state.copyWith(
          phase: RecognitionPhase.matched,
          lastMatchedEntry: entry,
          statusMessage: 'Recognized: ${entry.track.title}',
        );
      } else if (outcome.kind == RecognitionOutcomeKind.noMatch) {
        state = state.copyWith(
          phase: RecognitionPhase.noMatch,
          statusMessage: 'No match found. Keep playing and try again.',
        );
      } else if (outcome.kind == RecognitionOutcomeKind.cancelled) {
        state = state.copyWith(
          phase: RecognitionPhase.cancelled,
          statusMessage: 'Recognition cancelled.',
        );
      } else {
        state = state.copyWith(
          phase: RecognitionPhase.error,
          errorMessage: outcome.errorMessage ??
              'Recognition failed. Please try again.',
        );
      }
    } catch (error) {
      if (mounted && _sessionId == mySession && !_cancelled) {
        state = state.copyWith(
          phase: RecognitionPhase.error,
          errorMessage: 'Recognition failed: $error',
        );
      }
    } finally {
      await _restoreHeldRoute();
    }
  }

  /// Cancels the in-flight attempt. The held route snapshot is restored
  /// exactly once (here, or by the in-flight `finally`).
  Future<void> cancelRecognition() async {
    _sessionId++;
    _cancelled = true;
    state = state.copyWith(
      phase: RecognitionPhase.cancelled,
      activeRouteSnapshot: null,
      statusMessage: 'Recognition cancelled.',
    );
    await _restoreHeldRoute();
  }

  /// Opens the OS microphone settings page and marks the pending return.
  Future<void> openOsSettings() async {
    await _gateway.openOsSettings();
    state = state.copyWith(openedSettingsPendingReturn: true);
  }

  /// Re-checks the permission after returning from OS Settings.
  Future<void> refreshPermissionAfterSettings() async {
    final permission = await _gateway.checkPermission();
    state = state.copyWith(permissionStatus: permission);

    if (permission == MicrophonePermissionStatus.granted) {
      state = state.copyWith(
        phase: RecognitionPhase.idle,
        openedSettingsPendingReturn: false,
        statusMessage:
            'Microphone permission granted. Ready to recognize music.',
        errorMessage: null,
      );
    } else if (permission == MicrophonePermissionStatus.permanentlyDenied ||
        permission == MicrophonePermissionStatus.restricted) {
      state = state.copyWith(
        phase: RecognitionPhase.permanentlyDenied,
        openedSettingsPendingReturn: false,
        statusMessage:
            'Microphone access is still blocked by the system. Open OS '
            'Settings to grant it.',
      );
    } else if (permission == MicrophonePermissionStatus.denied) {
      state = state.copyWith(
        phase: RecognitionPhase.permissionDenied,
        openedSettingsPendingReturn: false,
        statusMessage:
            'Microphone access is still off. Tap retry to ask again.',
      );
    }
  }

  /// Resets the flow back to its initial idle state.
  void resetToIdle() {
    _sessionId++;
    _cancelled = false;
    state = const RecognitionUiState();
  }

  /// Releases the held route snapshot exactly once and counts the restore.
  Future<void> _restoreHeldRoute() async {
    final snapshot = _heldSnapshot;
    if (snapshot == null) return;
    _heldSnapshot = null;
    await _gateway.releaseMicrophoneRoute(snapshot);
    if (!mounted) return;
    state = state.copyWith(
      activeRouteSnapshot: null,
      routeRestoredCount: state.routeRestoredCount + 1,
    );
  }
}