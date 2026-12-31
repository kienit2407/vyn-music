/// Pure-Dart Integrations domain entities & gateway (`MIGRATION_PLAN.md` §9,
/// §10.4, §12 Phase 12; `UPSTREAM_PARITY.md` Last.fm / ListenBrainz / Release
/// Notifications).
///
/// Zero `package:flutter/` or Riverpod imports. Strictly enforces:
/// - Explicit opt-in only (all external scrobbling and release notifications
///   start OFF by default; zero automatic background sync or upload).
/// - Clear data disclosure for every service.
/// - No hardcoded API keys, tokens, or unapproved endpoints.
library;

import '../../../player/domain/entities/playback_state.dart';

/// Authorization state of an integration endpoint.
enum IntegrationAuthStatus {
  unconfigured,
  denied,
  authorized,
}

/// Pure-Dart record of a user-approved scrobble event (no secrets/tokens).
class ScrobbleSubmissionEntity {
  const ScrobbleSubmissionEntity({
    required this.serviceId,
    required this.trackTitle,
    required this.artistName,
    required this.playedAtEpochMs,
  });

  final String serviceId;
  final String trackTitle;
  final String artistName;
  final int playedAtEpochMs;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScrobbleSubmissionEntity &&
          other.serviceId == serviceId &&
          other.trackTitle == trackTitle &&
          other.artistName == artistName &&
          other.playedAtEpochMs == playedAtEpochMs;

  @override
  int get hashCode =>
      Object.hash(serviceId, trackTitle, artistName, playedAtEpochMs);
}

/// Abstract gateway for authorized external integrations.
abstract interface class IntegrationsGateway {
  Future<IntegrationAuthStatus> checkLastFmAuth();
  Future<IntegrationAuthStatus> checkListenBrainzAuth();
  Future<bool> submitScrobble(ScrobbleSubmissionEntity submission);
  Future<bool> isReleaseNotificationPermissionGranted();
}

/// Honest unconfigured default gateway: never auto-syncs, never uses hidden keys.
class DefaultIntegrationsGateway implements IntegrationsGateway {
  const DefaultIntegrationsGateway();

  @override
  Future<IntegrationAuthStatus> checkLastFmAuth() async =>
      IntegrationAuthStatus.unconfigured;

  @override
  Future<IntegrationAuthStatus> checkListenBrainzAuth() async =>
      IntegrationAuthStatus.unconfigured;

  @override
  Future<bool> submitScrobble(ScrobbleSubmissionEntity submission) async =>
      false;

  @override
  Future<bool> isReleaseNotificationPermissionGranted() async => false;
}

/// Helper to build a minimal, privacy-respecting scrobble payload.
ScrobbleSubmissionEntity buildScrobbleSubmission({
  required String serviceId,
  required TrackEntity track,
  required int playedAtEpochMs,
}) {
  return ScrobbleSubmissionEntity(
    serviceId: serviceId,
    trackTitle: track.title,
    artistName: track.artistLine,
    playedAtEpochMs: playedAtEpochMs,
  );
}
