import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/app_failure.dart';
import '../../domain/entities/home_feed.dart';
import '../../domain/repositories/home_repository.dart';

enum HomeLoadStatus { initialLoading, content, empty, error }

@immutable
class HomeState {
  const HomeState({
    required this.status,
    required this.feed,
    this.selectedChipId,
    this.isRefreshing = false,
    this.isOffline = false,
    this.failure,
  });

  const HomeState.initial()
      : status = HomeLoadStatus.initialLoading,
        feed = const HomeFeedEntity.empty(),
        selectedChipId = null,
        isRefreshing = false,
        isOffline = false,
        failure = null;

  final HomeLoadStatus status;
  final HomeFeedEntity feed;
  final String? selectedChipId;
  final bool isRefreshing;
  final bool isOffline;
  final AppFailure? failure;

  HomeState copyWith({
    HomeLoadStatus? status,
    HomeFeedEntity? feed,
    String? selectedChipId,
    bool clearSelectedChip = false,
    bool? isRefreshing,
    bool? isOffline,
    AppFailure? failure,
    bool clearFailure = false,
  }) {
    return HomeState(
      status: status ?? this.status,
      feed: feed ?? this.feed,
      selectedChipId: clearSelectedChip
          ? null
          : (selectedChipId ?? this.selectedChipId),
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isOffline: isOffline ?? this.isOffline,
      failure: clearFailure ? null : (failure ?? this.failure),
    );
  }
}

/// Manages Home discovery feed with monotonic request-ID staleness fencing,
/// duplicate-refresh coalescing, and consistent rollback on post-cache failure
/// (`MOTION_SPEC.md`, `MIGRATION_PLAN.md` §8.4).
class HomeController extends StateNotifier<HomeState> {
  HomeController(this._repository) : super(const HomeState.initial()) {
    unawaited(load());
  }

  final HomeFeedRepository _repository;
  int _activeRequestId = 0;
  bool _inFlight = false;
  String? _inFlightChipId;
  Future<void>? _inFlightFuture;

  Future<void> load({String? moodChipId, bool forceRefresh = false}) {
    // Coalesce duplicate in-flight refresh for the exact same chip.
    if (_inFlight && _inFlightChipId == moodChipId && _inFlightFuture != null) {
      return _inFlightFuture!;
    }

    final reqId = ++_activeRequestId;
    final hasCachedContent = state.status == HomeLoadStatus.content;
    final previousCommittedChip = state.feed.activeChipId;

    state = state.copyWith(
      selectedChipId: moodChipId,
      clearSelectedChip: moodChipId == null,
      status: hasCachedContent
          ? HomeLoadStatus.content
          : HomeLoadStatus.initialLoading,
      isRefreshing: hasCachedContent || forceRefresh,
      clearFailure: true,
    );

    _inFlight = true;
    _inFlightChipId = moodChipId;

    final future = () async {
      try {
        final result = await _repository.fetchHome(
          moodChipId: moodChipId,
          forceRefresh: forceRefresh,
        );
        if (!mounted || reqId != _activeRequestId) return;
        state = state.copyWith(
          feed: result,
          selectedChipId: result.activeChipId,
          clearSelectedChip: result.activeChipId == null,
          status: result.isEmpty
              ? HomeLoadStatus.empty
              : HomeLoadStatus.content,
          isRefreshing: false,
          isOffline: result.isOfflineCache,
          clearFailure: true,
        );
      } on AppFailure catch (err) {
        if (!mounted || reqId != _activeRequestId) return;
        // Revert optimistic chip highlight to the feed's actual committed chip
        // and surface the error inline so cached content never lies about state.
        state = state.copyWith(
          status: hasCachedContent
              ? HomeLoadStatus.content
              : HomeLoadStatus.error,
          selectedChipId: hasCachedContent ? previousCommittedChip : moodChipId,
          clearSelectedChip:
              hasCachedContent ? previousCommittedChip == null : moodChipId == null,
          isRefreshing: false,
          failure: err,
        );
      } catch (_) {
        if (!mounted || reqId != _activeRequestId) return;
        state = state.copyWith(
          status: hasCachedContent
              ? HomeLoadStatus.content
              : HomeLoadStatus.error,
          selectedChipId: hasCachedContent ? previousCommittedChip : moodChipId,
          clearSelectedChip:
              hasCachedContent ? previousCommittedChip == null : moodChipId == null,
          isRefreshing: false,
          failure: const UnknownCoreFailure('Could not load Home shelves'),
        );
      } finally {
        if (reqId == _activeRequestId) {
          _inFlight = false;
          _inFlightFuture = null;
        }
      }
    }();

    _inFlightFuture = future;
    return future;
  }

  Future<void> toggleChip(String chipId) {
    final next = state.selectedChipId == chipId ? null : chipId;
    return load(moodChipId: next);
  }

  Future<void> refresh() =>
      load(moodChipId: state.selectedChipId, forceRefresh: true);

  void dismissFailure() {
    if (mounted && state.failure != null) {
      state = state.copyWith(clearFailure: true);
    }
  }

  void setOffline(bool offline) {
    if (mounted && state.isOffline != offline) {
      state = state.copyWith(isOffline: offline);
    }
  }
}
