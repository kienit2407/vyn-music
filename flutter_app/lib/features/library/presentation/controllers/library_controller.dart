import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../player/domain/entities/playback_state.dart';
import '../../domain/entities/library_entities.dart';
import '../../domain/repositories/library_repository.dart';
import '../../domain/services/playlist_codec.dart';

/// Inline editor panel modes inside `LibraryScreen` (progressive inline panels
/// instead of intrusive full-screen modals).
enum LibraryEditorMode {
  none,
  createPlaylist,
  editPlaylist,
  importExport,
}

/// Pending confirmation guard for destructive or explicit-consent operations
/// (`Dialog::ConfirmDelete`, `ConfirmDeleteUpload`, `ConfirmAddDuplicates`,
/// and explicit Device-local -> Account promotion).
@immutable
sealed class PendingLibraryConfirmation {
  const PendingLibraryConfirmation();
}

final class ConfirmDeletePlaylist extends PendingLibraryConfirmation {
  const ConfirmDeletePlaylist({
    required this.playlistId,
    required this.playlistTitle,
    required this.scope,
  });

  final String playlistId;
  final String playlistTitle;
  final LibraryIdentityScope scope;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConfirmDeletePlaylist &&
          other.playlistId == playlistId &&
          other.playlistTitle == playlistTitle &&
          other.scope == scope;

  @override
  int get hashCode => Object.hash(playlistId, playlistTitle, scope);
}

final class ConfirmAddDuplicates extends PendingLibraryConfirmation {
  const ConfirmAddDuplicates({
    required this.playlistId,
    required this.playlistTitle,
    required this.scope,
    required this.allCandidates,
    required this.duplicateTracks,
  });

  final String playlistId;
  final String playlistTitle;
  final LibraryIdentityScope scope;
  final List<TrackEntity> allCandidates;
  final List<TrackEntity> duplicateTracks;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConfirmAddDuplicates &&
          other.playlistId == playlistId &&
          other.playlistTitle == playlistTitle &&
          other.scope == scope &&
          listEquals(other.allCandidates, allCandidates) &&
          listEquals(other.duplicateTracks, duplicateTracks);

  @override
  int get hashCode => Object.hash(
    playlistId,
    playlistTitle,
    scope,
    Object.hashAll(allCandidates),
    Object.hashAll(duplicateTracks),
  );
}

final class ConfirmDeleteUploads extends PendingLibraryConfirmation {
  const ConfirmDeleteUploads({
    required this.uploadIds,
    required this.count,
  });

  final Set<String> uploadIds;
  final int count;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConfirmDeleteUploads &&
          other.count == count &&
          setEquals(other.uploadIds, uploadIds);

  @override
  int get hashCode => Object.hash(count, Object.hashAllUnordered(uploadIds));
}

final class ConfirmPromoteToAccount extends PendingLibraryConfirmation {
  const ConfirmPromoteToAccount({
    required this.preview,
    required this.playlistIdsToCopy,
    required this.trackIdsToCopy,
  });

  final LibraryPromotionPreviewEntity preview;
  final Set<String> playlistIdsToCopy;
  final Set<String> trackIdsToCopy;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConfirmPromoteToAccount &&
          other.preview == preview &&
          setEquals(other.playlistIdsToCopy, playlistIdsToCopy) &&
          setEquals(other.trackIdsToCopy, trackIdsToCopy);

  @override
  int get hashCode => Object.hash(
    preview,
    Object.hashAllUnordered(playlistIdsToCopy),
    Object.hashAllUnordered(trackIdsToCopy),
  );
}

/// Curated Vyn palette swatches available for custom playlist covers.
const List<int> kVynPlaylistCoverSwatches = <int>[
  0xFFFF3048,
  0xFF38BDF8,
  0xFFA78BFA,
  0xFF34D399,
  0xFFF59E0B,
  0xFFEC4899,
];

@immutable
class LibraryUiState {
  const LibraryUiState({
    required this.snapshot,
    this.isLoading = false,
    this.activeScope = LibraryIdentityScope.deviceLocal,
    this.activeTab = LibraryTabKind.playlists,
    this.savedFilterLikedOnly = false,
    this.uploadSelectionMode = false,
    this.selectedUploadIds = const {},
    this.editorMode = LibraryEditorMode.none,
    this.editorSessionEpoch = 0,
    this.editingPlaylistId,
    this.editorDraftTitle = '',
    this.editorDraftDescription = '',
    this.editorDraftAccentArgb = 0xFFFF3048,
    this.editorDraftCoverLabel = '',
    this.exchangeFormat = PlaylistExchangeFormat.m3u,
    this.exportedPayload,
    this.exportedPlaylistTitle,
    this.importSummary,
    this.pendingConfirmation,
    this.noticeMessage,
    this.errorMessage,
  });

  final LibrarySnapshotEntity snapshot;
  final bool isLoading;
  final LibraryIdentityScope activeScope;
  final LibraryTabKind activeTab;
  final bool savedFilterLikedOnly;
  final bool uploadSelectionMode;
  final Set<String> selectedUploadIds;
  final LibraryEditorMode editorMode;
  final int editorSessionEpoch;
  final String? editingPlaylistId;
  final String editorDraftTitle;
  final String editorDraftDescription;
  final int editorDraftAccentArgb;
  final String editorDraftCoverLabel;
  final PlaylistExchangeFormat exchangeFormat;
  final String? exportedPayload;
  final String? exportedPlaylistTitle;
  final String? importSummary;
  final PendingLibraryConfirmation? pendingConfirmation;
  final String? noticeMessage;
  final String? errorMessage;

  List<LibraryPlaylistEntity> get activePlaylists =>
      snapshot.playlistsFor(activeScope);

  List<LibrarySavedTrackEntity> get activeSavedTracks {
    final list = snapshot.savedTracksFor(activeScope);
    if (!savedFilterLikedOnly) return list;
    return list.where((e) => e.isLiked).toList(growable: false);
  }

  LibraryUiState copyWith({
    LibrarySnapshotEntity? snapshot,
    bool? isLoading,
    LibraryIdentityScope? activeScope,
    LibraryTabKind? activeTab,
    bool? savedFilterLikedOnly,
    bool? uploadSelectionMode,
    Set<String>? selectedUploadIds,
    LibraryEditorMode? editorMode,
    int? editorSessionEpoch,
    String? editingPlaylistId,
    bool clearEditingPlaylistId = false,
    String? editorDraftTitle,
    String? editorDraftDescription,
    int? editorDraftAccentArgb,
    String? editorDraftCoverLabel,
    PlaylistExchangeFormat? exchangeFormat,
    String? exportedPayload,
    bool clearExportedPayload = false,
    String? exportedPlaylistTitle,
    String? importSummary,
    bool clearImportSummary = false,
    PendingLibraryConfirmation? pendingConfirmation,
    bool clearPendingConfirmation = false,
    String? noticeMessage,
    bool clearNotice = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return LibraryUiState(
      snapshot: snapshot ?? this.snapshot,
      isLoading: isLoading ?? this.isLoading,
      activeScope: activeScope ?? this.activeScope,
      activeTab: activeTab ?? this.activeTab,
      savedFilterLikedOnly: savedFilterLikedOnly ?? this.savedFilterLikedOnly,
      uploadSelectionMode: uploadSelectionMode ?? this.uploadSelectionMode,
      selectedUploadIds: selectedUploadIds ?? this.selectedUploadIds,
      editorMode: editorMode ?? this.editorMode,
      editorSessionEpoch: editorSessionEpoch ?? this.editorSessionEpoch,
      editingPlaylistId: clearEditingPlaylistId
          ? null
          : (editingPlaylistId ?? this.editingPlaylistId),
      editorDraftTitle: editorDraftTitle ?? this.editorDraftTitle,
      editorDraftDescription:
          editorDraftDescription ?? this.editorDraftDescription,
      editorDraftAccentArgb:
          editorDraftAccentArgb ?? this.editorDraftAccentArgb,
      editorDraftCoverLabel:
          editorDraftCoverLabel ?? this.editorDraftCoverLabel,
      exchangeFormat: exchangeFormat ?? this.exchangeFormat,
      exportedPayload: clearExportedPayload
          ? null
          : (exportedPayload ?? this.exportedPayload),
      exportedPlaylistTitle: clearExportedPayload
          ? null
          : (exportedPlaylistTitle ?? this.exportedPlaylistTitle),
      importSummary: clearImportSummary
          ? null
          : (importSummary ?? this.importSummary),
      pendingConfirmation: clearPendingConfirmation
          ? null
          : (pendingConfirmation ?? this.pendingConfirmation),
      noticeMessage: clearNotice ? null : (noticeMessage ?? this.noticeMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LibraryUiState &&
          other.snapshot == snapshot &&
          other.isLoading == isLoading &&
          other.activeScope == activeScope &&
          other.activeTab == activeTab &&
          other.savedFilterLikedOnly == savedFilterLikedOnly &&
          other.uploadSelectionMode == uploadSelectionMode &&
          setEquals(other.selectedUploadIds, selectedUploadIds) &&
          other.editorMode == editorMode &&
          other.editorSessionEpoch == editorSessionEpoch &&
          other.editingPlaylistId == editingPlaylistId &&
          other.editorDraftTitle == editorDraftTitle &&
          other.editorDraftDescription == editorDraftDescription &&
          other.editorDraftAccentArgb == editorDraftAccentArgb &&
          other.editorDraftCoverLabel == editorDraftCoverLabel &&
          other.exchangeFormat == exchangeFormat &&
          other.exportedPayload == exportedPayload &&
          other.exportedPlaylistTitle == exportedPlaylistTitle &&
          other.importSummary == importSummary &&
          other.pendingConfirmation == pendingConfirmation &&
          other.noticeMessage == noticeMessage &&
          other.errorMessage == errorMessage;

  @override
  int get hashCode => Object.hashAll([
    snapshot,
    isLoading,
    activeScope,
    activeTab,
    savedFilterLikedOnly,
    uploadSelectionMode,
    Object.hashAllUnordered(selectedUploadIds),
    editorMode,
    editorSessionEpoch,
    editingPlaylistId,
    editorDraftTitle,
    editorDraftDescription,
    editorDraftAccentArgb,
    editorDraftCoverLabel,
    exchangeFormat,
    exportedPayload,
    exportedPlaylistTitle,
    importSummary,
    pendingConfirmation,
    noticeMessage,
    errorMessage,
  ]);
}

/// Coordinates Library mutations while strictly enforcing Device-local vs Account
/// boundaries, explicit confirmation gates, Save Queue as Playlist, and
/// M3U/CSV/Apple XML import/export.
class LibraryController extends StateNotifier<LibraryUiState> {
  LibraryController({
    required LibraryRepository repository,
    required LibrarySnapshotEntity initialSnapshot,
    required QueueEntity Function() readQueue,
    required PlaybackEntity Function() readPlayback,
    required Map<String, TrackEntity> Function() readKnownTracks,
    int Function()? nowEpochMs,
  }) : _repository = repository,
       _readQueue = readQueue,
       _readPlayback = readPlayback,
       _readKnownTracks = readKnownTracks,
       _nowEpochMs =
           nowEpochMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       super(LibraryUiState(snapshot: initialSnapshot));

  final LibraryRepository _repository;
  final QueueEntity Function() _readQueue;
  final PlaybackEntity Function() _readPlayback;
  final Map<String, TrackEntity> Function() _readKnownTracks;
  final int Function() _nowEpochMs;
  int _idSeq = 1;

  Future<void> refresh() async {
    if (!mounted) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final loaded = await _repository.loadLibrary();
      if (!mounted) return;
      state = state.copyWith(snapshot: loaded, isLoading: false);
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Unable to load local library.',
      );
    }
  }

  void selectScope(LibraryIdentityScope scope) {
    if (state.activeScope == scope) return;
    state = state.copyWith(
      activeScope: scope,
      uploadSelectionMode: false,
      selectedUploadIds: const {},
      clearPendingConfirmation: true,
      clearError: true,
    );
  }

  /// Synchronizes the authenticated Account identity from `SettingsTab::Account`
  /// without ever mutating, uploading, merging, or deleting Device-local saves.
  Future<void> syncAccountIdentity(LibraryAccountIdentity identity) async {
    if (!mounted) return;
    if (state.snapshot.accountIdentity == identity) return;
    final nextSnapshot = state.snapshot.copyWith(accountIdentity: identity);
    final resetToDevice =
        !identity.isSignedIn &&
        state.activeScope == LibraryIdentityScope.account;
    try {
      final saved = await _repository.saveSnapshot(nextSnapshot);
      if (!mounted) return;
      state = state.copyWith(
        snapshot: saved,
        activeScope: resetToDevice
            ? LibraryIdentityScope.deviceLocal
            : state.activeScope,
        clearPendingConfirmation: true,
      );
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        snapshot: nextSnapshot,
        activeScope: resetToDevice
            ? LibraryIdentityScope.deviceLocal
            : state.activeScope,
        clearPendingConfirmation: true,
      );
    }
  }

  Future<void> syncFromRepositoryIfUnchanged() async {
    final initial = state.snapshot;
    try {
      final loaded = await _repository.loadLibrary();
      if (!mounted) return;
      if (state.snapshot == initial && loaded != initial) {
        state = state.copyWith(snapshot: loaded);
      }
    } catch (_) {
      // Keep initial snapshot silently on cold-boot probe failure.
    }
  }

  void selectTab(LibraryTabKind tab) {
    if (state.activeTab == tab) return;
    state = state.copyWith(
      activeTab: tab,
      uploadSelectionMode: false,
      selectedUploadIds: const {},
      clearPendingConfirmation: true,
      clearError: true,
    );
  }

  void setSavedFilterLikedOnly(bool likedOnly) {
    if (state.savedFilterLikedOnly == likedOnly) return;
    state = state.copyWith(savedFilterLikedOnly: likedOnly);
  }

  void dismissNotice() {
    state = state.copyWith(clearNotice: true, clearError: true);
  }

  void cancelConfirmation() {
    state = state.copyWith(clearPendingConfirmation: true);
  }

  // ---------------------------------------------------------------------------
  // Explicit DeviceAction mutations (strictly deviceLocal, never cloud-synced)
  // ---------------------------------------------------------------------------

  Future<void> performDeviceAction(
    DeviceActionKind action, {
    required TrackEntity track,
    int accentArgb = 0xFFFF3048,
    String? targetPlaylistId,
  }) async {
    switch (action) {
      case DeviceActionKind.like:
      case DeviceActionKind.likeHeard:
        await _toggleDeviceTrackFlag(
          track: track,
          accentArgb: accentArgb,
          toggleLike: true,
        );
      case DeviceActionKind.save:
        await _toggleDeviceTrackFlag(
          track: track,
          accentArgb: accentArgb,
          toggleLike: false,
        );
      case DeviceActionKind.add:
        if (targetPlaylistId != null && targetPlaylistId.isNotEmpty) {
          await addTracksToPlaylist(
            playlistId: targetPlaylistId,
            scope: LibraryIdentityScope.deviceLocal,
            tracks: [track],
          );
        }
      case DeviceActionKind.newPlaylist:
        await createPlaylist(
          title: '${track.title} Mix',
          description: 'Created on this device.',
          scope: LibraryIdentityScope.deviceLocal,
          customCoverAccentArgb: accentArgb,
          initialTracks: [track],
        );
    }
  }

  Future<void> _toggleDeviceTrackFlag({
    required TrackEntity track,
    required int accentArgb,
    required bool toggleLike,
  }) async {
    final current = List<LibrarySavedTrackEntity>.from(
      state.snapshot.deviceSavedTracks,
    );
    final idx = current.indexWhere((e) => e.track.id == track.id);
    if (idx >= 0) {
      final existing = current[idx];
      if (toggleLike) {
        current[idx] = existing.copyWith(isLiked: !existing.isLiked);
      } else {
        current.removeAt(idx);
      }
    } else {
      current.insert(
        0,
        LibrarySavedTrackEntity(
          track: track,
          scope: LibraryIdentityScope.deviceLocal,
          ownership: MediaOwnershipKind.metadataOnly,
          accentArgb: accentArgb,
          savedAtEpochMs: _nowEpochMs(),
          isLiked: toggleLike,
          fileVerified: false,
        ),
      );
    }
    final next = state.snapshot.copyWith(
      deviceSavedTracks: List<LibrarySavedTrackEntity>.unmodifiable(current),
    );
    await _commitSnapshot(
      next,
      notice: toggleLike
          ? 'Updated device-local likes (not uploaded to Account).'
          : 'Updated device-local saved songs.',
    );
  }

  // ---------------------------------------------------------------------------
  // Playlist Create / Edit / Delete / Add with Duplicate Confirmation
  // ---------------------------------------------------------------------------

  void openCreatePlaylistEditor() {
    state = state.copyWith(
      editorMode: LibraryEditorMode.createPlaylist,
      editorSessionEpoch: state.editorSessionEpoch + 1,
      clearEditingPlaylistId: true,
      editorDraftTitle: '',
      editorDraftDescription: '',
      editorDraftAccentArgb: kVynPlaylistCoverSwatches.first,
      editorDraftCoverLabel: '',
      clearError: true,
    );
  }

  void openEditPlaylistEditor(LibraryPlaylistEntity playlist) {
    if (playlist.isReadOnly) {
      state = state.copyWith(
        errorMessage: 'This playlist is read-only and cannot be edited.',
      );
      return;
    }
    if (playlist.scope == LibraryIdentityScope.account &&
        !state.snapshot.accountIdentity.isSignedIn) {
      state = state.copyWith(
        errorMessage: 'Sign in to edit Account playlists.',
      );
      return;
    }
    state = state.copyWith(
      editorMode: LibraryEditorMode.editPlaylist,
      editorSessionEpoch: state.editorSessionEpoch + 1,
      editingPlaylistId: playlist.id,
      editorDraftTitle: playlist.title,
      editorDraftDescription: playlist.description,
      editorDraftAccentArgb: playlist.customCoverAccentArgb,
      editorDraftCoverLabel: playlist.customCoverLabel ?? '',
      clearError: true,
    );
  }

  void openImportExportPanel({PlaylistExchangeFormat? format}) {
    state = state.copyWith(
      editorMode: LibraryEditorMode.importExport,
      exchangeFormat: format ?? state.exchangeFormat,
      clearImportSummary: true,
      clearError: true,
    );
  }

  void closeEditor() {
    state = state.copyWith(
      editorMode: LibraryEditorMode.none,
      clearEditingPlaylistId: true,
      clearExportedPayload: true,
      clearImportSummary: true,
      clearError: true,
    );
  }

  void setEditorAccent(int accentArgb) {
    state = state.copyWith(editorDraftAccentArgb: accentArgb);
  }

  void setExchangeFormat(PlaylistExchangeFormat format) {
    state = state.copyWith(
      exchangeFormat: format,
      clearExportedPayload: true,
      clearImportSummary: true,
      clearError: true,
    );
  }

  Future<LibraryPlaylistEntity?> createPlaylist({
    required String title,
    String description = '',
    LibraryIdentityScope? scope,
    int? customCoverAccentArgb,
    String? customCoverLabel,
    List<TrackEntity> initialTracks = const [],
    bool keepEditorOpen = false,
  }) async {
    final targetScope = scope ?? state.activeScope;
    if (targetScope == LibraryIdentityScope.account &&
        !state.snapshot.accountIdentity.isSignedIn) {
      state = state.copyWith(
        errorMessage:
            'Account is signed out. Switch to On this device or sign in first.',
      );
      return null;
    }

    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      state = state.copyWith(errorMessage: 'Playlist title cannot be empty.');
      return null;
    }

    final now = _nowEpochMs();
    final id = 'pl_${targetScope.name}_${now}_${_idSeq++}';
    final accent = customCoverAccentArgb ?? state.editorDraftAccentArgb;
    final trimmedLabel = (customCoverLabel ?? '').trim();
    final normalizedLabel = trimmedLabel.isEmpty
        ? _deriveMonogram(cleanTitle)
        : trimmedLabel.substring(
            0,
            trimmedLabel.length > 3 ? 3 : trimmedLabel.length,
          ).toUpperCase();

    final entries = [
      for (var i = 0; i < initialTracks.length; i++)
        LibraryPlaylistEntryEntity(
          occurrenceId: '${id}_occ_${i + 1}',
          track: initialTracks[i],
          accentArgb: accent,
          ownership: MediaOwnershipKind.savedToPlaylist,
          fileVerified: false,
        ),
    ];

    final created = LibraryPlaylistEntity(
      id: id,
      title: cleanTitle,
      description: description.trim(),
      scope: targetScope,
      customCoverAccentArgb: accent,
      customCoverLabel: normalizedLabel,
      entries: List<LibraryPlaylistEntryEntity>.unmodifiable(entries),
      createdAtEpochMs: now,
      updatedAtEpochMs: now,
    );

    final next = _replacePlaylistsForScope(
      targetScope,
      [created, ...state.snapshot.playlistsFor(targetScope)],
    );
    final committed = await _commitSnapshot(
      next,
      notice: targetScope == LibraryIdentityScope.deviceLocal
          ? 'Created "$cleanTitle" on this device.'
          : 'Created "$cleanTitle" in Account library.',
      closeEditorAfter: !keepEditorOpen,
    );
    return committed ? created : null;
  }

  Future<bool> updatePlaylist({
    required String playlistId,
    required String title,
    required String description,
    int? customCoverAccentArgb,
    String? customCoverLabel,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      state = state.copyWith(errorMessage: 'Playlist title cannot be empty.');
      return false;
    }

    final targetScope = _locatePlaylistScope(playlistId);
    if (targetScope == null) {
      state = state.copyWith(errorMessage: 'Playlist not found.');
      return false;
    }
    if (targetScope == LibraryIdentityScope.account &&
        !state.snapshot.accountIdentity.isSignedIn) {
      state = state.copyWith(
        errorMessage: 'Sign in to edit Account playlists.',
      );
      return false;
    }

    final list = List<LibraryPlaylistEntity>.from(
      state.snapshot.playlistsFor(targetScope),
    );
    final idx = list.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return false;
    if (list[idx].isReadOnly) {
      state = state.copyWith(
        errorMessage: 'Read-only playlists cannot be modified.',
      );
      return false;
    }

    final trimmedLabel = (customCoverLabel ?? '').trim();
    final label = trimmedLabel.isEmpty
        ? _deriveMonogram(cleanTitle)
        : trimmedLabel
              .substring(0, trimmedLabel.length > 3 ? 3 : trimmedLabel.length)
              .toUpperCase();

    list[idx] = list[idx].copyWith(
      title: cleanTitle,
      description: description.trim(),
      customCoverAccentArgb:
          customCoverAccentArgb ?? list[idx].customCoverAccentArgb,
      customCoverLabel: label,
      updatedAtEpochMs: _nowEpochMs(),
    );

    return _commitSnapshot(
      _replacePlaylistsForScope(targetScope, list),
      notice: 'Saved changes to "$cleanTitle".',
      closeEditorAfter: true,
    );
  }

  void requestDeletePlaylist(LibraryPlaylistEntity playlist) {
    if (playlist.isReadOnly) {
      state = state.copyWith(
        errorMessage: 'Read-only playlists cannot be deleted.',
      );
      return;
    }
    if (playlist.scope == LibraryIdentityScope.account &&
        !state.snapshot.accountIdentity.isSignedIn) {
      state = state.copyWith(
        errorMessage: 'Sign in to delete Account playlists.',
      );
      return;
    }
    state = state.copyWith(
      pendingConfirmation: ConfirmDeletePlaylist(
        playlistId: playlist.id,
        playlistTitle: playlist.title,
        scope: playlist.scope,
      ),
      clearError: true,
    );
  }

  Future<void> confirmDeletePlaylist() async {
    final pending = state.pendingConfirmation;
    if (pending is! ConfirmDeletePlaylist) return;
    if (pending.scope == LibraryIdentityScope.account &&
        !state.snapshot.accountIdentity.isSignedIn) {
      state = state.copyWith(
        clearPendingConfirmation: true,
        errorMessage: 'Sign in to delete Account playlists.',
      );
      return;
    }
    final list = state.snapshot
        .playlistsFor(pending.scope)
        .where((p) => p.id != pending.playlistId)
        .toList(growable: false);
    await _commitSnapshot(
      _replacePlaylistsForScope(pending.scope, list),
      notice: 'Deleted "${pending.playlistTitle}".',
      clearConfirmation: true,
    );
  }

  /// Adds [tracks] to [playlistId]. When duplicates exist and [allowDuplicates]
  /// is null, opens `ConfirmAddDuplicates` rather than silently duplicating.
  Future<bool> addTracksToPlaylist({
    required String playlistId,
    required LibraryIdentityScope scope,
    required List<TrackEntity> tracks,
    bool? allowDuplicates,
  }) async {
    if (tracks.isEmpty) return false;
    if (scope == LibraryIdentityScope.account &&
        !state.snapshot.accountIdentity.isSignedIn) {
      state = state.copyWith(
        errorMessage: 'Sign in before modifying Account playlists.',
      );
      return false;
    }
    final list = List<LibraryPlaylistEntity>.from(
      state.snapshot.playlistsFor(scope),
    );
    final idx = list.indexWhere((p) => p.id == playlistId);
    if (idx < 0) {
      state = state.copyWith(errorMessage: 'Target playlist not found.');
      return false;
    }
    final playlist = list[idx];
    if (playlist.isReadOnly) {
      state = state.copyWith(
        errorMessage: 'Cannot add tracks to a read-only playlist.',
      );
      return false;
    }

    final duplicates = playlist.findDuplicates(tracks);
    if (duplicates.isNotEmpty && allowDuplicates == null) {
      state = state.copyWith(
        pendingConfirmation: ConfirmAddDuplicates(
          playlistId: playlist.id,
          playlistTitle: playlist.title,
          scope: scope,
          allCandidates: List<TrackEntity>.unmodifiable(tracks),
          duplicateTracks: List<TrackEntity>.unmodifiable(duplicates),
        ),
        clearError: true,
      );
      return false;
    }

    final existingIds = {for (final e in playlist.entries) e.track.id};
    final toAppend = (allowDuplicates ?? true)
        ? tracks
        : tracks.where((t) => !existingIds.contains(t.id)).toList();

    if (toAppend.isEmpty) {
      state = state.copyWith(
        clearPendingConfirmation: true,
        noticeMessage: 'Skipped duplicate tracks — playlist unchanged.',
      );
      return false;
    }

    final updatedEntries = [
      ...playlist.entries,
      for (final t in toAppend)
        LibraryPlaylistEntryEntity(
          occurrenceId: '${playlist.id}_occ_${_nowEpochMs()}_${_idSeq++}',
          track: t,
          accentArgb: playlist.customCoverAccentArgb,
          ownership: MediaOwnershipKind.savedToPlaylist,
          fileVerified: false,
        ),
    ];

    list[idx] = playlist.copyWith(
      entries: List<LibraryPlaylistEntryEntity>.unmodifiable(updatedEntries),
      updatedAtEpochMs: _nowEpochMs(),
    );

    return _commitSnapshot(
      _replacePlaylistsForScope(scope, list),
      notice:
          'Added ${toAppend.length} track(s) to "${playlist.title}".',
      clearConfirmation: true,
    );
  }

  Future<void> resolveDuplicateConfirmation({required bool includeDuplicates}) async {
    final pending = state.pendingConfirmation;
    if (pending is! ConfirmAddDuplicates) return;
    await addTracksToPlaylist(
      playlistId: pending.playlistId,
      scope: pending.scope,
      tracks: pending.allCandidates,
      allowDuplicates: includeDuplicates,
    );
  }

  // ---------------------------------------------------------------------------
  // Save Queue as Playlist (`MIGRATION_PLAN.md` §10.4)
  // ---------------------------------------------------------------------------

  Future<LibraryPlaylistEntity?> saveCurrentQueueAsPlaylist({
    String? title,
  }) async {
    final queue = _readQueue();
    if (queue.items.isEmpty) {
      state = state.copyWith(
        errorMessage: 'Queue is empty — start playback before saving.',
      );
      return null;
    }
    final known = _readKnownTracks();
    final currentTrack = _readPlayback().currentTrack;
    final resolvedTracks = [
      for (final item in queue.items)
        known[item.trackId] ??
            (currentTrack != null && currentTrack.id == item.trackId
                ? currentTrack
                : null) ??
            TrackEntity(id: item.trackId, title: item.title),
    ];

    final resolvedTitle = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : 'Saved Queue (${resolvedTracks.length})';

    // Always saves to Device-local by default — never silently uploads to Account.
    return createPlaylist(
      title: resolvedTitle,
      description: 'Saved from Up Next queue on this device.',
      scope: LibraryIdentityScope.deviceLocal,
      customCoverAccentArgb: 0xFFFF3048,
      customCoverLabel: 'SQ',
      initialTracks: resolvedTracks,
    );
  }

  // ---------------------------------------------------------------------------
  // Uploads Multi-Select Confirmed Deletion (`MIGRATION_PLAN.md` §10.2)
  // ---------------------------------------------------------------------------

  void toggleUploadSelectionMode() {
    final next = !state.uploadSelectionMode;
    state = state.copyWith(
      uploadSelectionMode: next,
      selectedUploadIds: const {},
      clearPendingConfirmation: true,
    );
  }

  void toggleUploadSelection(String uploadId) {
    final updated = Set<String>.from(state.selectedUploadIds);
    if (!updated.add(uploadId)) {
      updated.remove(uploadId);
    }
    state = state.copyWith(
      uploadSelectionMode: true,
      selectedUploadIds: Set<String>.unmodifiable(updated),
    );
  }

  void requestDeleteSelectedUploads() {
    if (state.selectedUploadIds.isEmpty) {
      state = state.copyWith(
        errorMessage: 'Select at least one upload to delete.',
      );
      return;
    }
    state = state.copyWith(
      pendingConfirmation: ConfirmDeleteUploads(
        uploadIds: Set<String>.unmodifiable(state.selectedUploadIds),
        count: state.selectedUploadIds.length,
      ),
      clearError: true,
    );
  }

  Future<void> confirmDeleteUploads() async {
    final pending = state.pendingConfirmation;
    if (pending is! ConfirmDeleteUploads) return;
    final remaining = state.snapshot.uploads
        .where((u) => !pending.uploadIds.contains(u.id))
        .toList(growable: false);
    final next = state.snapshot.copyWith(
      uploads: List<LibraryUploadEntity>.unmodifiable(remaining),
    );
    await _commitSnapshot(
      next,
      notice: 'Deleted ${pending.count} uploaded track(s).',
      clearConfirmation: true,
      resetUploadSelection: true,
    );
  }

  // ---------------------------------------------------------------------------
  // Explicit User-Confirmed Device-Local -> Account Promotion
  // ---------------------------------------------------------------------------

  void requestPromoteDeviceToAccount() {
    final identity = state.snapshot.accountIdentity;
    if (!identity.isSignedIn) {
      state = state.copyWith(
        errorMessage:
            'Sign in to an Account first. Device saves are never uploaded automatically.',
      );
      return;
    }

    final existingAccPlTitles = {
      for (final p in state.snapshot.accountPlaylists) p.title.toLowerCase(),
    };
    final existingAccTrackIds = {
      for (final t in state.snapshot.accountSavedTracks) t.track.id,
    };

    final eligiblePlaylists = state.snapshot.devicePlaylists
        .where((p) => !existingAccPlTitles.contains(p.title.toLowerCase()))
        .toList(growable: false);
    final eligibleTracks = state.snapshot.deviceSavedTracks
        .where((t) => !existingAccTrackIds.contains(t.track.id))
        .toList(growable: false);
    final newLikes = eligibleTracks.where((t) => t.isLiked).length;

    final preview = LibraryPromotionPreviewEntity(
      playlistCount: eligiblePlaylists.length,
      savedTrackCount: eligibleTracks.length,
      likedTrackCount: newLikes,
      targetAccountHandle: identity.handle ?? identity.displayName ?? 'Account',
    );
    if (preview.isEmpty) {
      state = state.copyWith(
        noticeMessage: 'Everything on this device is already in your Account.',
      );
      return;
    }

    state = state.copyWith(
      pendingConfirmation: ConfirmPromoteToAccount(
        preview: preview,
        playlistIdsToCopy: Set<String>.unmodifiable(
          eligiblePlaylists.map((p) => p.id),
        ),
        trackIdsToCopy: Set<String>.unmodifiable(
          eligibleTracks.map((t) => t.track.id),
        ),
      ),
      clearError: true,
    );
  }

  Future<void> confirmPromoteDeviceToAccount() async {
    final pending = state.pendingConfirmation;
    if (pending is! ConfirmPromoteToAccount) return;
    if (!state.snapshot.accountIdentity.isSignedIn) {
      state = state.copyWith(
        clearPendingConfirmation: true,
        errorMessage: 'Account session ended before promotion.',
      );
      return;
    }

    final existingAccPlTitles = {
      for (final p in state.snapshot.accountPlaylists) p.title.toLowerCase(),
    };
    final toCopyPlaylists = state.snapshot.devicePlaylists
        .where(
          (pl) =>
              pending.playlistIdsToCopy.contains(pl.id) &&
              !existingAccPlTitles.contains(pl.title.toLowerCase()),
        )
        .toList(growable: false);

    final promotedPlaylists = <LibraryPlaylistEntity>[
      ...state.snapshot.accountPlaylists,
      for (final pl in toCopyPlaylists)
        LibraryPlaylistEntity(
          id: 'acc_promoted_${pl.id}_${_idSeq++}',
          title: pl.title,
          description: pl.description,
          scope: LibraryIdentityScope.account,
          customCoverAccentArgb: pl.customCoverAccentArgb,
          customCoverLabel: pl.customCoverLabel,
          entries: [
            for (final e in pl.entries)
              LibraryPlaylistEntryEntity(
                occurrenceId: 'acc_${e.occurrenceId}_${_idSeq++}',
                track: e.track,
                accentArgb: e.accentArgb,
                // Promoted cloud playlist stores metadata references only.
                ownership: MediaOwnershipKind.savedToPlaylist,
                fileVerified: false,
              ),
          ],
          createdAtEpochMs: pl.createdAtEpochMs,
          updatedAtEpochMs: _nowEpochMs(),
        ),
    ];

    final existingAccTrackIds = {
      for (final t in state.snapshot.accountSavedTracks) t.track.id,
    };
    final toCopyTracks = state.snapshot.deviceSavedTracks
        .where(
          (t) =>
              pending.trackIdsToCopy.contains(t.track.id) &&
              !existingAccTrackIds.contains(t.track.id),
        )
        .toList(growable: false);

    final promotedTracks = <LibrarySavedTrackEntity>[
      ...state.snapshot.accountSavedTracks,
      for (final t in toCopyTracks)
        LibrarySavedTrackEntity(
          track: t.track,
          scope: LibraryIdentityScope.account,
          ownership: MediaOwnershipKind.metadataOnly,
          accentArgb: t.accentArgb,
          savedAtEpochMs: _nowEpochMs(),
          isLiked: t.isLiked,
          fileVerified: false,
        ),
    ];

    // Device-local data stays untouched — promotion copies only approved preview items.
    final next = state.snapshot.copyWith(
      accountPlaylists: List<LibraryPlaylistEntity>.unmodifiable(
        promotedPlaylists,
      ),
      accountSavedTracks: List<LibrarySavedTrackEntity>.unmodifiable(
        promotedTracks,
      ),
    );
    await _commitSnapshot(
      next,
      notice:
          'Copied ${toCopyPlaylists.length} playlist(s) and ${toCopyTracks.length} saved song(s) to ${pending.preview.targetAccountHandle}. Device copies kept intact.',
      clearConfirmation: true,
    );
  }

  // ---------------------------------------------------------------------------
  // Playlist Import / Export (M3U / CSV / Apple XML)
  // ---------------------------------------------------------------------------

  String? exportPlaylistPayload(
    LibraryPlaylistEntity playlist, {
    PlaylistExchangeFormat? format,
  }) {
    final targetFormat = format ?? state.exchangeFormat;
    final payload = PlaylistCodec.exportPlaylist(
      playlist,
      format: targetFormat,
    );
    state = state.copyWith(
      editorMode: LibraryEditorMode.importExport,
      exchangeFormat: targetFormat,
      exportedPayload: payload,
      exportedPlaylistTitle: playlist.title,
      noticeMessage: 'Exported "${playlist.title}" as ${targetFormat.label}.',
      clearError: true,
    );
    return payload;
  }

  Future<PlaylistImportResult> importPlaylistPayload({
    required PlaylistExchangeFormat format,
    required String rawPayload,
  }) async {
    final result = PlaylistCodec.importPlaylist(
      format: format,
      rawPayload: rawPayload,
    );
    if (!result.isSuccess) {
      state = state.copyWith(
        errorMessage: result.errorMessage,
        clearImportSummary: true,
      );
      return result;
    }

    // Metadata-only import into Device-local scope; NEVER auto-plays media.
    final created = await createPlaylist(
      title: result.playlistTitle,
      description:
          'Imported ${result.tracks.length} metadata entries (${format.label}).',
      scope: LibraryIdentityScope.deviceLocal,
      customCoverAccentArgb: 0xFF34D399,
      customCoverLabel: format.label.substring(0, 2).toUpperCase(),
      initialTracks: result.tracks,
      keepEditorOpen: true,
    );
    if (!mounted || created == null) return result;

    final skippedNote = result.skippedLines > 0
        ? ' (${result.skippedLines} unsafe/empty entries skipped)'
        : '';
    state = state.copyWith(
      importSummary:
          'Imported "${result.playlistTitle}": ${result.tracks.length} track(s)$skippedNote.',
      clearError: true,
    );
    return result;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  LibraryIdentityScope? _locatePlaylistScope(String id) {
    if (state.snapshot.devicePlaylists.any((p) => p.id == id)) {
      return LibraryIdentityScope.deviceLocal;
    }
    if (state.snapshot.accountPlaylists.any((p) => p.id == id)) {
      return LibraryIdentityScope.account;
    }
    return null;
  }

  LibrarySnapshotEntity _replacePlaylistsForScope(
    LibraryIdentityScope scope,
    List<LibraryPlaylistEntity> updated,
  ) {
    final immutable = List<LibraryPlaylistEntity>.unmodifiable(updated);
    return scope == LibraryIdentityScope.deviceLocal
        ? state.snapshot.copyWith(devicePlaylists: immutable)
        : state.snapshot.copyWith(accountPlaylists: immutable);
  }

  Future<bool> _commitSnapshot(
    LibrarySnapshotEntity next, {
    String? notice,
    bool closeEditorAfter = false,
    bool clearConfirmation = false,
    bool resetUploadSelection = false,
  }) async {
    try {
      final saved = await _repository.saveSnapshot(next);
      if (!mounted) return false;
      state = state.copyWith(
        snapshot: saved,
        editorMode: closeEditorAfter ? LibraryEditorMode.none : null,
        clearEditingPlaylistId: closeEditorAfter,
        clearPendingConfirmation: clearConfirmation,
        uploadSelectionMode: resetUploadSelection ? false : null,
        selectedUploadIds: resetUploadSelection ? const {} : null,
        noticeMessage: notice,
        clearError: true,
      );
      return true;
    } catch (_) {
      if (mounted) {
        state = state.copyWith(
          errorMessage: 'Unable to save library changes to local storage.',
        );
      }
      return false;
    }
  }

  static String _deriveMonogram(String title) {
    final words = title
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return 'PL';
    if (words.length == 1) {
      final w = words.first;
      return w.substring(0, w.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${words[0][0]}${words[1][0]}'.toUpperCase();
  }
}

/// Helper for building a `LibraryController` wired to app providers.
LibraryController createLibraryController(
  Ref ref,
  LibraryRepository repository,
  LibrarySnapshotEntity initialSnapshot,
) {
  return LibraryController(
    repository: repository,
    initialSnapshot: initialSnapshot,
    readQueue: () => ref.read(queueProvider),
    readPlayback: () => ref.read(playbackProvider),
    readKnownTracks: () {
      final items = ref.read(catalogItemsByIdProvider);
      return {for (final e in items.entries) e.key: e.value.track};
    },
  );
}
