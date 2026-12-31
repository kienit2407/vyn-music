/// Pure-Dart Music Recognition domain entities (`MIGRATION_PLAN.md` §12 Phase 12;
/// `FEATURE_PARITY.md` Music Recognition rows).
///
/// Zero `package:flutter/` or Riverpod imports. Strictly enforces:
/// 1. Recognition outcomes are honest — a match requires a real track, a
///    non-empty title, and a positive confidence percent.
/// 2. Audio route snapshots record the exact playback route captured before
///    the microphone was opened so playback can be restored exactly once.
library;

import '../../../player/domain/entities/playback_state.dart';

/// Microphone permission state reported by the platform binding.
enum MicrophonePermissionStatus {
  notDetermined,
  granted,
  denied,
  permanentlyDenied,
  restricted,
}

/// Lifecycle phase of the recognition flow.
enum RecognitionPhase {
  idle,
  requestingPermission,
  permissionDenied,
  permanentlyDenied,
  listening,
  matching,
  matched,
  noMatch,
  cancelled,
  error,
}

/// Terminal outcome kind of a single recognition attempt.
enum RecognitionOutcomeKind { matched, noMatch, cancelled, error }

/// Snapshot of the audio route captured before the microphone was acquired,
/// so playback can be restored to exactly where it was.
class AudioRouteSnapshot {
  const AudioRouteSnapshot({
    required this.routeId,
    required this.routeLabel,
    required this.wasPlaying,
    required this.capturedAtEpochMs,
    this.activeTrackId,
  });

  final String routeId;
  final String routeLabel;
  final bool wasPlaying;
  final String? activeTrackId;
  final int capturedAtEpochMs;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioRouteSnapshot &&
          other.routeId == routeId &&
          other.routeLabel == routeLabel &&
          other.wasPlaying == wasPlaying &&
          other.activeTrackId == activeTrackId &&
          other.capturedAtEpochMs == capturedAtEpochMs;

  @override
  int get hashCode => Object.hash(
        routeId,
        routeLabel,
        wasPlaying,
        activeTrackId,
        capturedAtEpochMs,
      );
}

/// Honest outcome of one recognition attempt. Never fabricates a track:
/// a [matched] outcome must carry a real [track] with a non-empty title.
class RecognitionOutcome {
  const RecognitionOutcome({
    required this.kind,
    this.track,
    this.confidencePercent = 0,
    this.sourceLabel = '',
    this.accentArgb = 0xFFFF3048,
    this.errorMessage,
  });

  final RecognitionOutcomeKind kind;
  final TrackEntity? track;
  final int confidencePercent;
  final String sourceLabel;
  final int accentArgb;
  final String? errorMessage;

  /// A match is verified only when it carries a real track with a non-empty
  /// title and a positive confidence percent.
  bool get isVerifiedMatch =>
      kind == RecognitionOutcomeKind.matched &&
      track != null &&
      track!.title.trim().isNotEmpty &&
      confidencePercent > 0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RecognitionOutcome &&
          other.kind == kind &&
          other.track == track &&
          other.confidencePercent == confidencePercent &&
          other.sourceLabel == sourceLabel &&
          other.accentArgb == accentArgb &&
          other.errorMessage == errorMessage;

  @override
  int get hashCode => Object.hash(
        kind,
        track,
        confidencePercent,
        sourceLabel,
        accentArgb,
        errorMessage,
      );
}