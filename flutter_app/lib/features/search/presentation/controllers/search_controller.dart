import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../discovery/domain/entities/discovery_entities.dart';
import '../../../discovery/domain/repositories/discovery_repository.dart';
import '../../../discovery/presentation/providers/discovery_providers.dart';

enum SearchPhase { idle, searching, results, empty, error }

@immutable
class SearchUiState {
  const SearchUiState({
    this.query = '',
    this.submittedQuery = '',
    this.scope = SearchScope.all,
    this.phase = SearchPhase.idle,
    this.suggestions = const [],
    this.showSuggestions = false,
    this.result,
    this.detectedLink,
    this.history = const ['Midnight Vinyl', 'Phố Cổ Hà Nội'],
    this.pendingDeleteHistoryItem,
    this.confirmClearAllHistory = false,
    this.failure,
  });

  final String query;
  final String submittedQuery;
  final SearchScope scope;
  final SearchPhase phase;
  final List<String> suggestions;
  final bool showSuggestions;
  final SearchResultEntity? result;
  final DetectedSearchLinkEntity? detectedLink;
  final List<String> history;
  final String? pendingDeleteHistoryItem;
  final bool confirmClearAllHistory;
  final AppFailure? failure;

  SearchUiState copyWith({
    String? query,
    String? submittedQuery,
    SearchScope? scope,
    SearchPhase? phase,
    List<String>? suggestions,
    bool? showSuggestions,
    SearchResultEntity? result,
    bool clearResult = false,
    DetectedSearchLinkEntity? detectedLink,
    bool clearDetectedLink = false,
    List<String>? history,
    String? pendingDeleteHistoryItem,
    bool clearPendingDelete = false,
    bool? confirmClearAllHistory,
    AppFailure? failure,
    bool clearFailure = false,
  }) {
    return SearchUiState(
      query: query ?? this.query,
      submittedQuery: submittedQuery ?? this.submittedQuery,
      scope: scope ?? this.scope,
      phase: phase ?? this.phase,
      suggestions: suggestions ?? this.suggestions,
      showSuggestions: showSuggestions ?? this.showSuggestions,
      result: clearResult ? null : (result ?? this.result),
      detectedLink: clearDetectedLink
          ? null
          : (detectedLink ?? this.detectedLink),
      history: history ?? this.history,
      pendingDeleteHistoryItem: clearPendingDelete
          ? null
          : (pendingDeleteHistoryItem ?? this.pendingDeleteHistoryItem),
      confirmClearAllHistory:
          confirmClearAllHistory ?? this.confirmClearAllHistory,
      failure: clearFailure ? null : (failure ?? this.failure),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchUiState &&
          other.query == query &&
          other.submittedQuery == submittedQuery &&
          other.scope == scope &&
          other.phase == phase &&
          listEquals(other.suggestions, suggestions) &&
          other.showSuggestions == showSuggestions &&
          other.result == result &&
          other.detectedLink == detectedLink &&
          listEquals(other.history, history) &&
          other.pendingDeleteHistoryItem == pendingDeleteHistoryItem &&
          other.confirmClearAllHistory == confirmClearAllHistory &&
          other.failure == failure;

  @override
  int get hashCode => Object.hash(
    query,
    submittedQuery,
    scope,
    phase,
    Object.hashAll(suggestions),
    showSuggestions,
    result,
    detectedLink,
    Object.hashAll(history),
    pendingDeleteHistoryItem,
    confirmClearAllHistory,
    failure,
  );
}

/// Manages Vyn Search state with separate monotonic request-ID fences for live
/// suggestions and submitted search queries, Markdown/Vyn link detection,
/// scope filtering, and confirmation-gated history deletion.
class SearchController extends StateNotifier<SearchUiState> {
  SearchController(this._repo) : super(const SearchUiState());

  static const int maxHistoryItems = 20;

  final DiscoveryRepository _repo;
  int _suggestRequestId = 0;
  int _searchRequestId = 0;

  Future<void> onQueryChanged(String value) async {
    final trimmed = value.trim();
    final detected = VynSearchLinkParser.parse(value);
    final suggestId = ++_suggestRequestId;

    if (trimmed.isEmpty) {
      // Cancel any in-flight search so stale results never overwrite cleared state.
      _searchRequestId++;
      if (!mounted) return;
      state = state.copyWith(
        query: value,
        submittedQuery: '',
        phase: SearchPhase.idle,
        suggestions: const [],
        showSuggestions: false,
        clearResult: true,
        clearDetectedLink: true,
        clearFailure: true,
        clearPendingDelete: true,
        confirmClearAllHistory: false,
      );
      return;
    }

    if (!mounted) return;
    state = state.copyWith(
      query: value,
      detectedLink: detected,
      clearDetectedLink: detected == null,
      showSuggestions: true,
      clearPendingDelete: true,
      confirmClearAllHistory: false,
    );

    try {
      final list = await _repo.fetchSuggestions(trimmed);
      if (!mounted || suggestId != _suggestRequestId) return;
      state = state.copyWith(
        suggestions: List<String>.unmodifiable(list),
        showSuggestions: state.showSuggestions && list.isNotEmpty,
      );
    } catch (_) {
      if (!mounted || suggestId != _suggestRequestId) return;
      state = state.copyWith(suggestions: const [], showSuggestions: false);
    }
  }

  Future<void> submitSearch([String? overrideQuery]) async {
    final raw = overrideQuery ?? state.query;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      clearQuery();
      return;
    }

    final updatedHistory = <String>[
      trimmed,
      for (final item in state.history)
        if (item.toLowerCase() != trimmed.toLowerCase()) item,
    ];
    if (updatedHistory.length > maxHistoryItems) {
      updatedHistory.removeRange(maxHistoryItems, updatedHistory.length);
    }

    final detected = VynSearchLinkParser.parse(raw);
    _suggestRequestId++;
    if (!mounted) return;
    state = state.copyWith(
      query: trimmed,
      submittedQuery: trimmed,
      history: List<String>.unmodifiable(updatedHistory),
      showSuggestions: false,
      suggestions: const [],
      detectedLink: detected,
      clearDetectedLink: detected == null,
      clearPendingDelete: true,
      confirmClearAllHistory: false,
    );

    await _runSearch(query: trimmed, scope: state.scope);
  }

  Future<void> selectScope(SearchScope scope) async {
    if (scope == state.scope) return;
    _suggestRequestId++;
    if (!mounted) return;
    final activeQuery = state.submittedQuery.isNotEmpty
        ? state.submittedQuery
        : state.query.trim();
    state = state.copyWith(
      scope: scope,
      submittedQuery: activeQuery,
      showSuggestions: false,
      suggestions: const [],
    );

    if (activeQuery.isNotEmpty) {
      await _runSearch(query: activeQuery, scope: scope);
    }
  }

  Future<void> retrySearch() async {
    final activeQuery = state.submittedQuery.isNotEmpty
        ? state.submittedQuery
        : state.query.trim();
    if (activeQuery.isEmpty) return;
    await _runSearch(query: activeQuery, scope: state.scope);
  }

  void dismissSuggestions() {
    if (!mounted || !state.showSuggestions) return;
    state = state.copyWith(showSuggestions: false);
  }

  void clearQuery() {
    _suggestRequestId++;
    _searchRequestId++;
    if (!mounted) return;
    state = state.copyWith(
      query: '',
      submittedQuery: '',
      phase: SearchPhase.idle,
      suggestions: const [],
      showSuggestions: false,
      clearResult: true,
      clearDetectedLink: true,
      clearFailure: true,
      clearPendingDelete: true,
      confirmClearAllHistory: false,
    );
  }

  void requestDeleteHistoryItem(String item) {
    if (!mounted || !state.history.contains(item)) return;
    state = state.copyWith(
      pendingDeleteHistoryItem: item,
      confirmClearAllHistory: false,
    );
  }

  void confirmDeleteHistoryItem() {
    final target = state.pendingDeleteHistoryItem;
    if (!mounted || target == null) return;
    final next = state.history.where((e) => e != target).toList(growable: false);
    state = state.copyWith(
      history: List<String>.unmodifiable(next),
      clearPendingDelete: true,
    );
  }

  void cancelDeleteHistoryItem() {
    if (!mounted || state.pendingDeleteHistoryItem == null) return;
    state = state.copyWith(clearPendingDelete: true);
  }

  void requestClearAllHistory() {
    if (!mounted || state.history.isEmpty) return;
    state = state.copyWith(
      confirmClearAllHistory: true,
      clearPendingDelete: true,
    );
  }

  void confirmClearAllHistory() {
    if (!mounted) return;
    state = state.copyWith(
      history: const [],
      confirmClearAllHistory: false,
      clearPendingDelete: true,
    );
  }

  void cancelClearAllHistory() {
    if (!mounted || !state.confirmClearAllHistory) return;
    state = state.copyWith(confirmClearAllHistory: false);
  }

  Future<void> _runSearch({
    required String query,
    required SearchScope scope,
  }) async {
    final reqId = ++_searchRequestId;
    if (mounted) {
      state = state.copyWith(
        phase: SearchPhase.searching,
        clearFailure: true,
      );
    }

    try {
      final result = await _repo.search(query: query, scope: scope);
      if (!mounted || reqId != _searchRequestId) return;
      final inputMatchesQuery = state.query.trim() == query;
      final detected = inputMatchesQuery
          ? (result.detectedLink ?? VynSearchLinkParser.parse(query))
          : state.detectedLink;
      state = state.copyWith(
        phase: result.isEmpty ? SearchPhase.empty : SearchPhase.results,
        result: result,
        detectedLink: detected,
        clearDetectedLink: detected == null,
        clearFailure: true,
      );
    } on AppFailure catch (err) {
      if (!mounted || reqId != _searchRequestId) return;
      state = state.copyWith(
        phase: SearchPhase.error,
        failure: err,
      );
    } catch (_) {
      if (!mounted || reqId != _searchRequestId) return;
      state = state.copyWith(
        phase: SearchPhase.error,
        failure: const UnknownCoreFailure('Unable to complete search'),
      );
    }
  }
}

final searchControllerProvider =
    StateNotifierProvider<SearchController, SearchUiState>((ref) {
      return SearchController(ref.watch(discoveryRepositoryProvider));
    });
