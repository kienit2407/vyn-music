import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../discovery/domain/entities/discovery_entities.dart';
import '../../../discovery/domain/repositories/discovery_repository.dart';
import '../../../discovery/presentation/providers/discovery_providers.dart';

enum ExploreLoadStatus { loading, content, empty, error }

@immutable
class ExploreUiState {
  const ExploreUiState({
    this.status = ExploreLoadStatus.loading,
    this.feed,
    this.activeCountryCode = 'GLOBAL',
    this.activeMoodId,
    this.isRefreshing = false,
    this.isOffline = false,
    this.failure,
  });

  final ExploreLoadStatus status;
  final ExploreFeedEntity? feed;
  final String activeCountryCode;
  final String? activeMoodId;
  final bool isRefreshing;
  final bool isOffline;
  final AppFailure? failure;

  ExploreUiState copyWith({
    ExploreLoadStatus? status,
    ExploreFeedEntity? feed,
    String? activeCountryCode,
    String? activeMoodId,
    bool clearActiveMood = false,
    bool? isRefreshing,
    bool? isOffline,
    AppFailure? failure,
    bool clearFailure = false,
  }) {
    return ExploreUiState(
      status: status ?? this.status,
      feed: feed ?? this.feed,
      activeCountryCode: activeCountryCode ?? this.activeCountryCode,
      activeMoodId:
          clearActiveMood ? null : (activeMoodId ?? this.activeMoodId),
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isOffline: isOffline ?? this.isOffline,
      failure: clearFailure ? null : (failure ?? this.failure),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExploreUiState &&
          other.status == status &&
          other.feed == feed &&
          other.activeCountryCode == activeCountryCode &&
          other.activeMoodId == activeMoodId &&
          other.isRefreshing == isRefreshing &&
          other.isOffline == isOffline &&
          other.failure == failure;

  @override
  int get hashCode => Object.hash(
    status,
    feed,
    activeCountryCode,
    activeMoodId,
    isRefreshing,
    isOffline,
    failure,
  );
}

/// Manages Explore browse state (country charts, moods, new releases) with
/// strict monotonic request-ID fencing so stale country/mood responses never
/// overwrite a newer user selection (`FEATURE_PARITY.md` Explore row).
class ExploreController extends StateNotifier<ExploreUiState> {
  ExploreController(this._repo) : super(const ExploreUiState()) {
    unawaited(loadInitial());
  }

  final DiscoveryRepository _repo;
  int _requestId = 0;
  bool _inFlight = false;
  String? _inFlightCountry;
  String? _inFlightMood;

  Future<void> loadInitial() => _fetch(
    countryCode: state.activeCountryCode,
    moodId: state.activeMoodId,
    forceRefresh: false,
  );

  Future<void> refresh() => _fetch(
    countryCode: state.activeCountryCode,
    moodId: state.activeMoodId,
    forceRefresh: true,
  );

  Future<void> selectCountry(String countryCode) {
    if (_inFlight &&
        _inFlightCountry == countryCode &&
        _inFlightMood == state.activeMoodId) {
      return Future<void>.value();
    }
    if (countryCode == state.activeCountryCode &&
        state.status == ExploreLoadStatus.content &&
        state.failure == null) {
      return Future<void>.value();
    }
    return _fetch(
      countryCode: countryCode,
      moodId: state.activeMoodId,
      forceRefresh: false,
    );
  }

  Future<void> toggleMood(String moodId) {
    final nextMood = state.activeMoodId == moodId ? null : moodId;
    if (_inFlight &&
        _inFlightCountry == state.activeCountryCode &&
        _inFlightMood == nextMood) {
      return Future<void>.value();
    }
    return _fetch(
      countryCode: state.activeCountryCode,
      moodId: nextMood,
      forceRefresh: false,
    );
  }

  Future<void> clearMoodFilter() => _fetch(
    countryCode: state.activeCountryCode,
    moodId: null,
    forceRefresh: false,
  );

  void setOffline(bool offline) {
    if (!mounted || state.isOffline == offline) return;
    state = state.copyWith(isOffline: offline);
  }

  Future<void> _fetch({
    required String countryCode,
    required String? moodId,
    required bool forceRefresh,
  }) async {
    final reqId = ++_requestId;
    _inFlight = true;
    _inFlightCountry = countryCode;
    _inFlightMood = moodId;
    final hasCached = state.feed != null;

    if (mounted) {
      state = state.copyWith(
        status: hasCached ? state.status : ExploreLoadStatus.loading,
        activeCountryCode: countryCode,
        activeMoodId: moodId,
        clearActiveMood: moodId == null,
        isRefreshing: hasCached,
        clearFailure: true,
      );
    }

    try {
      final feed = await _repo.fetchExplore(
        countryCode: countryCode,
        moodId: moodId,
        forceRefresh: forceRefresh,
      );
      if (!mounted || reqId != _requestId) return;
      _inFlight = false;
      state = state.copyWith(
        status: feed.isEmpty
            ? ExploreLoadStatus.empty
            : ExploreLoadStatus.content,
        feed: feed,
        activeCountryCode: feed.activeCountryCode,
        activeMoodId: feed.activeMoodId,
        clearActiveMood: feed.activeMoodId == null,
        isRefreshing: false,
        clearFailure: true,
      );
    } on AppFailure catch (err) {
      if (!mounted || reqId != _requestId) return;
      _inFlight = false;
      final cached = state.feed;
      state = state.copyWith(
        status: cached != null
            ? (cached.isEmpty
                ? ExploreLoadStatus.empty
                : ExploreLoadStatus.content)
            : ExploreLoadStatus.error,
        activeCountryCode: cached?.activeCountryCode ?? state.activeCountryCode,
        activeMoodId: cached?.activeMoodId,
        clearActiveMood: cached == null || cached.activeMoodId == null,
        isRefreshing: false,
        failure: err,
      );
    } catch (_) {
      if (!mounted || reqId != _requestId) return;
      _inFlight = false;
      final cached = state.feed;
      state = state.copyWith(
        status: cached != null
            ? (cached.isEmpty
                ? ExploreLoadStatus.empty
                : ExploreLoadStatus.content)
            : ExploreLoadStatus.error,
        activeCountryCode: cached?.activeCountryCode ?? state.activeCountryCode,
        activeMoodId: cached?.activeMoodId,
        clearActiveMood: cached == null || cached.activeMoodId == null,
        isRefreshing: false,
        failure: const UnknownCoreFailure('Unable to load Explore catalog'),
      );
    }
  }
}

final exploreControllerProvider =
    StateNotifierProvider<ExploreController, ExploreUiState>((ref) {
      return ExploreController(ref.watch(discoveryRepositoryProvider));
    });
