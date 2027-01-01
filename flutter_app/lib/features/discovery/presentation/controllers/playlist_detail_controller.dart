import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../library/domain/entities/library_entities.dart';
import '../../../library/presentation/providers/library_providers.dart';
import '../../domain/entities/discovery_entities.dart';
import '../../domain/repositories/discovery_repository.dart';
import '../providers/discovery_providers.dart';

/// Auto-disposing providers for Album & Artist detail pages.
final albumDetailProvider =
    FutureProvider.autoDispose.family<AlbumDetailEntity?, String>((ref, id) {
      return ref.watch(discoveryRepositoryProvider).fetchAlbumDetail(id);
    });

final artistDetailProvider =
    FutureProvider.autoDispose.family<ArtistDetailEntity?, String>((ref, id) {
      return ref.watch(discoveryRepositoryProvider).fetchArtistDetail(id);
    });

enum PlaylistDetailStatus { loading, content, notFound, error }

@immutable
class PlaylistUndoSnapshot {
  const PlaylistUndoSnapshot({
    required this.label,
    required this.previousEntries,
  });

  final String label;
  final List<PlaylistTrackEntryEntity> previousEntries;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaylistUndoSnapshot &&
          other.label == label &&
          listEquals(other.previousEntries, previousEntries);

  @override
  int get hashCode => Object.hash(label, Object.hashAll(previousEntries));
}

@immutable
class PlaylistDetailUiState {
  const PlaylistDetailUiState({
    this.status = PlaylistDetailStatus.loading,
    this.summary,
    this.description = '',
    this.entries = const [],
    this.playCountsByTrackId = const {},
    this.filterQuery = '',
    this.sortOrder = PlaylistSortOrder.custom,
    this.selectionMode = false,
    this.selectedOccurrenceIds = const {},
    this.pendingUndo,
    this.mutationNotice,
    this.failure,
  });

  final PlaylistDetailStatus status;
  final PlaylistSummaryEntity? summary;
  final String description;
  final List<PlaylistTrackEntryEntity> entries;

  /// Upstream `#1590`: local listening play counts used by `PlaylistSortOrder.mostPlayed`.
  final Map<String, int> playCountsByTrackId;
  final String filterQuery;
  final PlaylistSortOrder sortOrder;
  final bool selectionMode;
  final Set<String> selectedOccurrenceIds;
  final PlaylistUndoSnapshot? pendingUndo;
  final String? mutationNotice;
  final AppFailure? failure;

  bool get isEditable => summary?.isEditable ?? false;

  /// Returns filtered & sorted view without mutating canonical custom order.
  List<PlaylistTrackEntryEntity> get visibleEntries {
    final q = filterQuery.trim().toLowerCase();
    final filtered = q.isEmpty
        ? List<PlaylistTrackEntryEntity>.from(entries)
        : entries
              .where((entry) {
                if (entry.track.title.toLowerCase().contains(q)) return true;
                for (final artist in entry.track.artists) {
                  if (artist.name.toLowerCase().contains(q)) return true;
                }
                return false;
              })
              .toList(growable: true);

    switch (sortOrder) {
      case PlaylistSortOrder.custom:
        break;
      case PlaylistSortOrder.titleAsc:
        filtered.sort(
          (a, b) => a.track.title.toLowerCase().compareTo(
            b.track.title.toLowerCase(),
          ),
        );
      case PlaylistSortOrder.durationAsc:
        filtered.sort(
          (a, b) => (a.track.durationSeconds ?? 0).compareTo(
            b.track.durationSeconds ?? 0,
          ),
        );
      case PlaylistSortOrder.mostPlayed:
        filtered.sort(
          (a, b) => (playCountsByTrackId[b.track.id] ?? 0).compareTo(
            playCountsByTrackId[a.track.id] ?? 0,
          ),
        );
    }
    return List<PlaylistTrackEntryEntity>.unmodifiable(filtered);
  }

  PlaylistDetailUiState copyWith({
    PlaylistDetailStatus? status,
    PlaylistSummaryEntity? summary,
    String? description,
    List<PlaylistTrackEntryEntity>? entries,
    String? filterQuery,
    PlaylistSortOrder? sortOrder,
    bool? selectionMode,
    Set<String>? selectedOccurrenceIds,
    PlaylistUndoSnapshot? pendingUndo,
    bool clearPendingUndo = false,
    String? mutationNotice,
    bool clearMutationNotice = false,
    AppFailure? failure,
    bool clearFailure = false,
  }) {
    return PlaylistDetailUiState(
      status: status ?? this.status,
      summary: summary ?? this.summary,
      description: description ?? this.description,
      entries: entries ?? this.entries,
      filterQuery: filterQuery ?? this.filterQuery,
      sortOrder: sortOrder ?? this.sortOrder,
      selectionMode: selectionMode ?? this.selectionMode,
      selectedOccurrenceIds:
          selectedOccurrenceIds ?? this.selectedOccurrenceIds,
      pendingUndo: clearPendingUndo ? null : (pendingUndo ?? this.pendingUndo),
      mutationNotice: clearMutationNotice
          ? null
          : (mutationNotice ?? this.mutationNotice),
      failure: clearFailure ? null : (failure ?? this.failure),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaylistDetailUiState &&
          other.status == status &&
          other.summary == summary &&
          other.description == description &&
          listEquals(other.entries, entries) &&
          other.filterQuery == filterQuery &&
          other.sortOrder == sortOrder &&
          other.selectionMode == selectionMode &&
          setEquals(other.selectedOccurrenceIds, selectedOccurrenceIds) &&
          other.pendingUndo == pendingUndo &&
          other.mutationNotice == mutationNotice &&
          other.failure == failure;

  @override
  int get hashCode => Object.hash(
    status,
    summary,
    description,
    Object.hashAll(entries),
    filterQuery,
    sortOrder,
    selectionMode,
    Object.hashAllUnordered(selectedOccurrenceIds),
    pendingUndo,
    mutationNotice,
    failure,
  );
}

/// Manages Playlist Detail find, sort, occurrence-based multi-select (never
/// auto-plays), reorder, removal + Undo, and explicit unauthorized-edit refusal
/// (`FEATURE_PARITY.md` Playlist detail/mutation row).
class PlaylistDetailController extends StateNotifier<PlaylistDetailUiState> {
  PlaylistDetailController(
    this._repo,
    this.playlistId, {
    PlaylistDetailEntity? Function(String id)? libraryPlaylistResolver,
  }) : _libraryPlaylistResolver = libraryPlaylistResolver,
       super(const PlaylistDetailUiState()) {
    unawaited(load());
  }

  final DiscoveryRepository _repo;
  final String playlistId;
  final PlaylistDetailEntity? Function(String id)? _libraryPlaylistResolver;
  int _requestId = 0;

  Future<void> load() async {
    final reqId = ++_requestId;
    if (mounted) {
      state = state.copyWith(
        status: PlaylistDetailStatus.loading,
        clearFailure: true,
        clearMutationNotice: true,
      );
    }
    try {
      final detail =
          await _repo.fetchPlaylistDetail(playlistId) ??
          _libraryPlaylistResolver?.call(playlistId);
      if (!mounted || reqId != _requestId) return;
      if (detail == null) {
        state = state.copyWith(status: PlaylistDetailStatus.notFound);
        return;
      }
      state = state.copyWith(
        status: PlaylistDetailStatus.content,
        summary: detail.summary,
        description: detail.description,
        entries: List<PlaylistTrackEntryEntity>.unmodifiable(detail.entries),
        clearFailure: true,
      );
    } on AppFailure catch (err) {
      if (!mounted || reqId != _requestId) return;
      state = state.copyWith(
        status: PlaylistDetailStatus.error,
        failure: err,
      );
    } catch (_) {
      if (!mounted || reqId != _requestId) return;
      state = state.copyWith(
        status: PlaylistDetailStatus.error,
        failure: const UnknownCoreFailure('Unable to load playlist details'),
      );
    }
  }

  void setFilterQuery(String value) {
    if (!mounted) return;
    state = state.copyWith(filterQuery: value);
  }

  void setSortOrder(PlaylistSortOrder order) {
    if (!mounted || state.sortOrder == order) return;
    state = state.copyWith(sortOrder: order);
  }

  void toggleSelectionMode() {
    if (!mounted) return;
    final next = !state.selectionMode;
    state = state.copyWith(
      selectionMode: next,
      selectedOccurrenceIds: next ? state.selectedOccurrenceIds : const {},
      clearMutationNotice: true,
    );
  }

  void toggleSelectOccurrence(String occurrenceId) {
    if (!mounted) return;
    final updated = Set<String>.from(state.selectedOccurrenceIds);
    if (!updated.add(occurrenceId)) {
      updated.remove(occurrenceId);
    }
    state = state.copyWith(
      selectionMode: true,
      selectedOccurrenceIds: Set<String>.unmodifiable(updated),
    );
  }

  bool _guardEditable(String actionLabel) {
    if (state.isEditable) return true;
    if (mounted) {
      state = state.copyWith(
        mutationNotice:
            'This playlist is read-only — cannot $actionLabel without edit permission.',
      );
    }
    return false;
  }

  void moveOccurrenceUp(String occurrenceId) {
    if (!mounted || !_guardEditable('reorder tracks')) return;
    final idx = state.entries.indexWhere((e) => e.occurrenceId == occurrenceId);
    if (idx <= 0) return;
    final updated = List<PlaylistTrackEntryEntity>.from(state.entries);
    final moved = updated.removeAt(idx);
    updated.insert(idx - 1, moved);
    state = state.copyWith(
      entries: List<PlaylistTrackEntryEntity>.unmodifiable(updated),
      clearPendingUndo: true,
      clearMutationNotice: true,
    );
  }

  void moveOccurrenceDown(String occurrenceId) {
    if (!mounted || !_guardEditable('reorder tracks')) return;
    final idx = state.entries.indexWhere((e) => e.occurrenceId == occurrenceId);
    if (idx < 0 || idx + 1 >= state.entries.length) return;
    final updated = List<PlaylistTrackEntryEntity>.from(state.entries);
    final moved = updated.removeAt(idx);
    updated.insert(idx + 1, moved);
    state = state.copyWith(
      entries: List<PlaylistTrackEntryEntity>.unmodifiable(updated),
      clearPendingUndo: true,
      clearMutationNotice: true,
    );
  }

  void removeOccurrence(String occurrenceId) {
    if (!mounted || !_guardEditable('remove tracks')) return;
    final idx = state.entries.indexWhere((e) => e.occurrenceId == occurrenceId);
    if (idx < 0) return;
    final previous = state.entries;
    final removed = previous[idx];
    final updated = List<PlaylistTrackEntryEntity>.from(previous)..removeAt(idx);
    final updatedSelection = Set<String>.from(state.selectedOccurrenceIds)
      ..remove(occurrenceId);
    state = state.copyWith(
      entries: List<PlaylistTrackEntryEntity>.unmodifiable(updated),
      selectedOccurrenceIds: Set<String>.unmodifiable(updatedSelection),
      pendingUndo: PlaylistUndoSnapshot(
        label: 'Removed "${removed.track.title}"',
        previousEntries: previous,
      ),
      clearMutationNotice: true,
    );
  }

  void removeSelectedOccurrences() {
    if (!mounted || state.selectedOccurrenceIds.isEmpty) return;
    if (!_guardEditable('remove selected tracks')) return;
    final previous = state.entries;
    final removedCount = previous
        .where((e) => state.selectedOccurrenceIds.contains(e.occurrenceId))
        .length;
    if (removedCount == 0) return;
    final updated = previous
        .where((e) => !state.selectedOccurrenceIds.contains(e.occurrenceId))
        .toList(growable: false);
    state = state.copyWith(
      entries: List<PlaylistTrackEntryEntity>.unmodifiable(updated),
      selectionMode: false,
      selectedOccurrenceIds: const {},
      pendingUndo: PlaylistUndoSnapshot(
        label: removedCount == 1
            ? 'Removed 1 track'
            : 'Removed $removedCount tracks',
        previousEntries: previous,
      ),
      clearMutationNotice: true,
    );
  }

  void undoLastRemoval() {
    final snap = state.pendingUndo;
    if (!mounted || snap == null) return;
    state = state.copyWith(
      entries: snap.previousEntries,
      clearPendingUndo: true,
      clearMutationNotice: true,
    );
  }

  void dismissUndo() {
    if (!mounted || state.pendingUndo == null) return;
    state = state.copyWith(clearPendingUndo: true);
  }

  void dismissNotice() {
    if (!mounted || state.mutationNotice == null) return;
    state = state.copyWith(clearMutationNotice: true);
  }
}

final playlistDetailControllerProvider = StateNotifierProvider.autoDispose
    .family<PlaylistDetailController, PlaylistDetailUiState, String>(
      (ref, playlistId) => PlaylistDetailController(
        ref.watch(discoveryRepositoryProvider),
        playlistId,
        libraryPlaylistResolver: (id) {
          final snapshot = ref.read(libraryControllerProvider).snapshot;
          final candidates = <LibraryPlaylistEntity>[
            ...snapshot.devicePlaylists,
            if (snapshot.accountIdentity.isSignedIn) ...snapshot.accountPlaylists,
          ];
          for (final pl in candidates) {
            if (pl.id == id) {
              return PlaylistDetailEntity(
                summary: PlaylistSummaryEntity(
                  id: pl.id,
                  title: pl.title,
                  curator: pl.scope == LibraryIdentityScope.deviceLocal
                      ? 'On this device'
                      : 'Account',
                  accentArgb: pl.customCoverAccentArgb,
                  trackCount: pl.entries.length,
                  isEditable: !pl.isReadOnly,
                ),
                description: pl.description,
                entries: [
                  for (final entry in pl.entries)
                    PlaylistTrackEntryEntity(
                      occurrenceId: entry.occurrenceId,
                      track: entry.track,
                      accentArgb: entry.accentArgb,
                    ),
                ],
              );
            }
          }
          return null;
        },
      ),
    );
