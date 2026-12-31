import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/domain/entities/playback_state.dart';
import '../../domain/entities/integrations_entities.dart';

@immutable
class IntegrationsUiState {
  const IntegrationsUiState({
    this.lastFmAuth = IntegrationAuthStatus.unconfigured,
    this.listenBrainzAuth = IntegrationAuthStatus.unconfigured,
    this.lastFmOptIn = false,
    this.listenBrainzOptIn = false,
    this.releaseNotificationsOptIn = false,
    this.submittedScrobbles = const [],
    this.statusMessage,
    this.errorMessage,
  });

  final IntegrationAuthStatus lastFmAuth;
  final IntegrationAuthStatus listenBrainzAuth;

  /// Strictly opt-in; defaults to `false` (never auto-scrobbles).
  final bool lastFmOptIn;

  /// Strictly opt-in; defaults to `false` (never auto-submits).
  final bool listenBrainzOptIn;

  /// Strictly opt-in artist release alerts; defaults to `false`.
  final bool releaseNotificationsOptIn;

  final List<ScrobbleSubmissionEntity> submittedScrobbles;
  final String? statusMessage;
  final String? errorMessage;

  static const String lastFmDisclosure =
      'Sends only played track title, artist name, and UTC timestamp to your authorized Last.fm account when opted in. Never uploads library or tokens.';
  static const String listenBrainzDisclosure =
      'Submits only track title, artist name, and UTC timestamp to your authorized ListenBrainz endpoint when opted in.';
  static const String releaseNotificationsDisclosure =
      'Checks new release metadata for artists you explicitly follow when opted in. Never uploads listening history or personal data.';

  IntegrationsUiState copyWith({
    IntegrationAuthStatus? lastFmAuth,
    IntegrationAuthStatus? listenBrainzAuth,
    bool? lastFmOptIn,
    bool? listenBrainzOptIn,
    bool? releaseNotificationsOptIn,
    List<ScrobbleSubmissionEntity>? submittedScrobbles,
    String? statusMessage,
    bool clearStatus = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return IntegrationsUiState(
      lastFmAuth: lastFmAuth ?? this.lastFmAuth,
      listenBrainzAuth: listenBrainzAuth ?? this.listenBrainzAuth,
      lastFmOptIn: lastFmOptIn ?? this.lastFmOptIn,
      listenBrainzOptIn: listenBrainzOptIn ?? this.listenBrainzOptIn,
      releaseNotificationsOptIn:
          releaseNotificationsOptIn ?? this.releaseNotificationsOptIn,
      submittedScrobbles: submittedScrobbles ?? this.submittedScrobbles,
      statusMessage: clearStatus
          ? null
          : (statusMessage ?? this.statusMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is IntegrationsUiState &&
          other.lastFmAuth == lastFmAuth &&
          other.listenBrainzAuth == listenBrainzAuth &&
          other.lastFmOptIn == lastFmOptIn &&
          other.listenBrainzOptIn == listenBrainzOptIn &&
          other.releaseNotificationsOptIn == releaseNotificationsOptIn &&
          listEquals(other.submittedScrobbles, submittedScrobbles) &&
          other.statusMessage == statusMessage &&
          other.errorMessage == errorMessage;

  @override
  int get hashCode => Object.hash(
    lastFmAuth,
    listenBrainzAuth,
    lastFmOptIn,
    listenBrainzOptIn,
    releaseNotificationsOptIn,
    Object.hashAll(submittedScrobbles),
    statusMessage,
    errorMessage,
  );
}

/// Manages explicit opt-in state for Last.fm, ListenBrainz, and Artist Release
/// Notifications (`SettingsTab::Connections`).
class IntegrationsController extends StateNotifier<IntegrationsUiState> {
  IntegrationsController({
    required IntegrationsGateway gateway,
    int Function()? nowEpochMs,
  }) : _gateway = gateway,
       _nowEpochMs =
           nowEpochMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       super(const IntegrationsUiState());

  final IntegrationsGateway _gateway;
  final int Function() _nowEpochMs;
  int _opId = 0;

  Future<void> refreshAuthStates() async {
    final myOp = ++_opId;
    final lastFm = await _gateway.checkLastFmAuth();
    final lb = await _gateway.checkListenBrainzAuth();
    if (!mounted || _opId != myOp) return;
    state = state.copyWith(
      lastFmAuth: lastFm,
      listenBrainzAuth: lb,
      lastFmOptIn: lastFm == IntegrationAuthStatus.authorized
          ? state.lastFmOptIn
          : false,
      listenBrainzOptIn: lb == IntegrationAuthStatus.authorized
          ? state.listenBrainzOptIn
          : false,
      clearError: true,
    );
  }

  Future<bool> setLastFmOptIn(bool enabled) async {
    if (!enabled) {
      state = state.copyWith(
        lastFmOptIn: false,
        statusMessage: 'Last.fm scrobbling disabled.',
        clearError: true,
      );
      return true;
    }
    final myOp = ++_opId;
    final auth = await _gateway.checkLastFmAuth();
    if (!mounted || _opId != myOp) return false;
    if (auth != IntegrationAuthStatus.authorized) {
      state = state.copyWith(
        lastFmAuth: auth,
        lastFmOptIn: false,
        errorMessage:
            'Last.fm requires an authorized API client before enabling scrobbling.',
        clearStatus: true,
      );
      return false;
    }
    state = state.copyWith(
      lastFmAuth: auth,
      lastFmOptIn: true,
      statusMessage: 'Last.fm scrobbling enabled (explicit opt-in).',
      clearError: true,
    );
    return true;
  }

  Future<bool> setListenBrainzOptIn(bool enabled) async {
    if (!enabled) {
      state = state.copyWith(
        listenBrainzOptIn: false,
        statusMessage: 'ListenBrainz submissions disabled.',
        clearError: true,
      );
      return true;
    }
    final myOp = ++_opId;
    final auth = await _gateway.checkListenBrainzAuth();
    if (!mounted || _opId != myOp) return false;
    if (auth != IntegrationAuthStatus.authorized) {
      state = state.copyWith(
        listenBrainzAuth: auth,
        listenBrainzOptIn: false,
        errorMessage:
            'ListenBrainz requires an authorized endpoint token before enabling submissions.',
        clearStatus: true,
      );
      return false;
    }
    state = state.copyWith(
      listenBrainzAuth: auth,
      listenBrainzOptIn: true,
      statusMessage: 'ListenBrainz submissions enabled (explicit opt-in).',
      clearError: true,
    );
    return true;
  }

  Future<bool> setReleaseNotificationsOptIn(bool enabled) async {
    if (!enabled) {
      state = state.copyWith(
        releaseNotificationsOptIn: false,
        statusMessage: 'Artist release notifications disabled.',
        clearError: true,
      );
      return true;
    }
    final myOp = ++_opId;
    final granted = await _gateway.isReleaseNotificationPermissionGranted();
    if (!mounted || _opId != myOp) return false;
    if (!granted) {
      state = state.copyWith(
        releaseNotificationsOptIn: false,
        errorMessage:
            'Enable notification permission first to opt in to artist release alerts.',
        clearStatus: true,
      );
      return false;
    }
    state = state.copyWith(
      releaseNotificationsOptIn: true,
      statusMessage: 'Opted in to followed artist release notifications.',
      clearError: true,
    );
    return true;
  }

  /// Submits a scrobble ONLY to explicitly opted-in AND authorized services.
  /// Returns the count of submissions accepted (0 when opted out or unauthorized).
  Future<int> submitTrackIfOptedIn(TrackEntity track) async {
    var count = 0;
    final now = _nowEpochMs();
    final updated = List<ScrobbleSubmissionEntity>.from(
      state.submittedScrobbles,
    );

    if (state.lastFmOptIn &&
        state.lastFmAuth == IntegrationAuthStatus.authorized) {
      final sub = buildScrobbleSubmission(
        serviceId: 'lastfm',
        track: track,
        playedAtEpochMs: now,
      );
      if (await _gateway.submitScrobble(sub)) {
        updated.add(sub);
        count++;
      }
    }
    if (state.listenBrainzOptIn &&
        state.listenBrainzAuth == IntegrationAuthStatus.authorized) {
      final sub = buildScrobbleSubmission(
        serviceId: 'listenbrainz',
        track: track,
        playedAtEpochMs: now,
      );
      if (await _gateway.submitScrobble(sub)) {
        updated.add(sub);
        count++;
      }
    }

    if (!mounted) return count;
    if (count > 0) {
      state = state.copyWith(
        submittedScrobbles: List<ScrobbleSubmissionEntity>.unmodifiable(
          updated,
        ),
      );
    }
    return count;
  }
}
