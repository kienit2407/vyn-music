import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/audio_dsp_entities.dart';
import '../../domain/repositories/audio_dsp_repository.dart';

@immutable
class AudioDspUiState {
  const AudioDspUiState({
    required this.snapshot,
    this.streamDetails = const ActualAudioStreamDetailsEntity.unmeasured(),
    this.editingScope = AudioProfileScope.globalDefault,
    this.noticeMessage,
    this.errorMessage,
  });

  final AudioDspSnapshotEntity snapshot;

  /// Ephemeral live decoder telemetry — never persisted across app restarts.
  final ActualAudioStreamDetailsEntity streamDetails;
  final AudioProfileScope editingScope;
  final String? noticeMessage;
  final String? errorMessage;

  bool get isOutputMissing => !snapshot.activeOutputRoute.isAvailable;

  AudioProfileEntity editableProfile({String? trackId}) {
    return switch (editingScope) {
      AudioProfileScope.globalDefault => snapshot.globalProfile,
      AudioProfileScope.perOutputDevice =>
        snapshot.activeOutputRoute.isAvailable
            ? (snapshot.perOutputProfiles[snapshot.activeOutputRoute] ??
                  snapshot.globalProfile)
            : snapshot.globalProfile,
      AudioProfileScope.perTrack =>
        (trackId != null ? snapshot.perTrackProfiles[trackId] : null) ??
            snapshot.resolveEffectiveProfile(trackId: trackId),
    };
  }

  AudioDspUiState copyWith({
    AudioDspSnapshotEntity? snapshot,
    ActualAudioStreamDetailsEntity? streamDetails,
    AudioProfileScope? editingScope,
    String? noticeMessage,
    bool clearNotice = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return AudioDspUiState(
      snapshot: snapshot ?? this.snapshot,
      streamDetails: streamDetails ?? this.streamDetails,
      editingScope: editingScope ?? this.editingScope,
      noticeMessage: clearNotice ? null : (noticeMessage ?? this.noticeMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioDspUiState &&
          other.snapshot == snapshot &&
          other.streamDetails == streamDetails &&
          other.editingScope == editingScope &&
          other.noticeMessage == noticeMessage &&
          other.errorMessage == errorMessage;

  @override
  int get hashCode => Object.hash(
    snapshot,
    streamDetails,
    editingScope,
    noticeMessage,
    errorMessage,
  );
}

/// Coordinates 10-band EQ, sound effects, per-output & per-song profiles, and
/// honest output/format reporting with serialized persistence across restarts.
class AudioDspController extends StateNotifier<AudioDspUiState> {
  AudioDspController({
    required AudioDspRepository repository,
    required AudioDspSnapshotEntity initialSnapshot,
    required String? Function() readCurrentTrackId,
  }) : _repository = repository,
       _readCurrentTrackId = readCurrentTrackId,
       _lastPersistedSnapshot = initialSnapshot,
       super(AudioDspUiState(snapshot: initialSnapshot));

  final AudioDspRepository _repository;
  final String? Function() _readCurrentTrackId;
  AudioDspSnapshotEntity _lastPersistedSnapshot;
  int _mutationSeq = 0;
  Future<void> _persistChain = Future<void>.value();

  Future<void> hydrateFromRepository() async {
    final initial = state.snapshot;
    final startSeq = _mutationSeq;
    try {
      final loaded = await _repository.loadSnapshot();
      if (!mounted) return;
      // Only hydrate if no user mutation occurred while loading; ephemeral
      // streamDetails changes never block hydration.
      if (_mutationSeq == startSeq && state.snapshot == initial) {
        _lastPersistedSnapshot = loaded;
        if (loaded != initial) {
          state = state.copyWith(snapshot: loaded);
        }
      }
    } catch (_) {
      // Retain default snapshot safely.
    }
  }

  void selectEditingScope(AudioProfileScope scope) {
    if (scope == AudioProfileScope.perTrack && _readCurrentTrackId() == null) {
      state = state.copyWith(
        errorMessage: 'Play a track first to edit a per-song audio profile.',
        clearNotice: true,
      );
      return;
    }
    if (scope == AudioProfileScope.perOutputDevice &&
        !state.snapshot.activeOutputRoute.isAvailable) {
      state = state.copyWith(
        errorMessage:
            'Connect an audio output device before editing a per-output profile.',
        clearNotice: true,
      );
      return;
    }
    state = state.copyWith(editingScope: scope, clearError: true);
  }

  /// Switches active audio output route without interrupting playback.
  /// Unmasks failure honestly when the OS reports `missingOutput`.
  Future<bool> setActiveOutputRoute(AudioOutputRouteKind route) {
    if (!route.isAvailable) {
      return _mutateSnapshot(
        (s) => s.copyWith(activeOutputRoute: route),
        error:
            'No audio output device available. Reconnect headphones, Bluetooth, or speaker to resume audio.',
      );
    }
    final hasCustom = state.snapshot.perOutputProfiles.containsKey(route);
    return _mutateSnapshot(
      (s) => s.copyWith(activeOutputRoute: route),
      notice: hasCustom
          ? 'Switched to ${route.label} — applied saved output EQ profile.'
          : 'Switched to ${route.label} without interrupting playback.',
    );
  }

  /// Updates ephemeral live decoder-measured stream details truthfully without
  /// touching persisted DSP profiles.
  void reportMeasuredStreamDetails(ActualAudioStreamDetailsEntity details) {
    if (!mounted) return;
    state = state.copyWith(streamDetails: details);
  }

  Future<bool> mutateActiveProfile(
    AudioProfileEntity Function(AudioProfileEntity current) transform, {
    String? notice,
  }) {
    final trackId = _readCurrentTrackId();
    if (state.editingScope == AudioProfileScope.perTrack && trackId == null) {
      state = state.copyWith(
        errorMessage: 'No active track for per-song audio profile.',
        clearNotice: true,
      );
      return Future<bool>.value(false);
    }
    if (state.editingScope == AudioProfileScope.perOutputDevice &&
        !state.snapshot.activeOutputRoute.isAvailable) {
      state = state.copyWith(
        errorMessage:
            'Cannot save a per-output profile while no audio output is connected.',
        clearNotice: true,
      );
      return Future<bool>.value(false);
    }

    return _mutateSnapshot((snap) {
      switch (state.editingScope) {
        case AudioProfileScope.globalDefault:
          return snap.copyWith(globalProfile: transform(snap.globalProfile));
        case AudioProfileScope.perOutputDevice:
          final route = snap.activeOutputRoute;
          final base = snap.perOutputProfiles[route] ?? snap.globalProfile;
          final nextMap = Map<AudioOutputRouteKind, AudioProfileEntity>.from(
            snap.perOutputProfiles,
          )..[route] = transform(base);
          return snap.copyWith(
            perOutputProfiles:
                Map<AudioOutputRouteKind, AudioProfileEntity>.unmodifiable(
                  nextMap,
                ),
          );
        case AudioProfileScope.perTrack:
          final base =
              snap.perTrackProfiles[trackId!] ??
              snap.resolveEffectiveProfile(trackId: trackId);
          final nextMap = Map<String, AudioProfileEntity>.from(
            snap.perTrackProfiles,
          )..[trackId] = transform(base);
          return snap.copyWith(
            perTrackProfiles: Map<String, AudioProfileEntity>.unmodifiable(
              nextMap,
            ),
          );
      }
    }, notice: notice);
  }

  Future<bool> toggleEqEnabled() {
    final nextVal = !state
        .editableProfile(trackId: _readCurrentTrackId())
        .eqEnabled;
    return mutateActiveProfile(
      (p) => p.copyWith(eqEnabled: nextVal),
      notice: nextVal ? '10-band Equalizer enabled.' : 'Equalizer bypassed.',
    );
  }

  Future<bool> applyEqPreset(EqPresetEntity preset) {
    return mutateActiveProfile(
      (p) => p.applyPreset(preset),
      notice: 'Applied "${preset.name}" EQ preset.',
    );
  }

  Future<bool> setBandGain(int bandIndex, double gainDb) {
    return mutateActiveProfile((p) => p.withBandGain(bandIndex, gainDb));
  }

  Future<bool> clearCurrentScopeOverride() {
    final trackId = _readCurrentTrackId();
    return switch (state.editingScope) {
      AudioProfileScope.globalDefault => mutateActiveProfile(
        (_) => const AudioProfileEntity(),
        notice: 'Reset Global audio profile to Flat defaults.',
      ),
      AudioProfileScope.perOutputDevice => !state.snapshot.activeOutputRoute.isAvailable
          ? Future<bool>.value(false)
          : _mutateSnapshot((snap) {
              final nextMap =
                  Map<AudioOutputRouteKind, AudioProfileEntity>.from(
                    snap.perOutputProfiles,
                  )..remove(snap.activeOutputRoute);
              return snap.copyWith(
                perOutputProfiles:
                    Map<AudioOutputRouteKind, AudioProfileEntity>.unmodifiable(
                      nextMap,
                    ),
              );
            }, notice: 'Cleared custom profile for ${state.snapshot.activeOutputRoute.label}.'),
      AudioProfileScope.perTrack => trackId == null
          ? Future<bool>.value(false)
          : _mutateSnapshot((snap) {
              final nextMap = Map<String, AudioProfileEntity>.from(
                snap.perTrackProfiles,
              )..remove(trackId);
              return snap.copyWith(
                perTrackProfiles: Map<String, AudioProfileEntity>.unmodifiable(
                  nextMap,
                ),
              );
            }, notice: 'Cleared per-song audio override.'),
    };
  }

  void dismissNotice() {
    state = state.copyWith(clearNotice: true, clearError: true);
  }

  Future<bool> _mutateSnapshot(
    AudioDspSnapshotEntity Function(AudioDspSnapshotEntity current) transform, {
    String? notice,
    String? error,
  }) {
    if (!mounted) return Future<bool>.value(false);
    final seq = ++_mutationSeq;
    final next = transform(state.snapshot);
    state = state.copyWith(
      snapshot: next,
      noticeMessage: error == null ? notice : null,
      clearNotice: error != null,
      errorMessage: error,
      clearError: error == null,
    );

    final run = _persistChain.then((_) async {
      try {
        final persisted = await _repository.saveSnapshot(next);
        _lastPersistedSnapshot = persisted;
        if (mounted && seq == _mutationSeq && error == null) {
          state = state.copyWith(clearError: true);
        }
        return true;
      } catch (_) {
        if (mounted && seq == _mutationSeq) {
          state = state.copyWith(
            snapshot: _lastPersistedSnapshot,
            errorMessage: 'Unable to save audio DSP settings.',
            clearNotice: true,
          );
        }
        return false;
      }
    });
    _persistChain = run.then((_) {});
    return run;
  }
}
