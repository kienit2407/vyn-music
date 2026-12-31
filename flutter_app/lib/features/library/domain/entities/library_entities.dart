/// Pure-Dart Library domain entities for Phase 9 (`MIGRATION_PLAN.md` §9, §10.3,
/// §10.4, §12 Phase 9; `FEATURE_PARITY.md` `LibTab`, `DeviceAction`).
///
/// Zero `package:flutter/` or Riverpod imports. Strictly enforces:
/// 1. Separation between Device-local / Guest saves and Account / Cloud writes
///    (no silent upload, merge, or deletion).
/// 2. Explicit distinction between Download, Save to Playlist, Save Copy,
///    Cached, and Local Import — metadata alone NEVER proves offline playability.
library;

import '../../../discovery/domain/entities/discovery_entities.dart';
import '../../../player/domain/entities/playback_state.dart';

/// Explicit storage & ownership identity namespace (`FEATURE_PARITY.md`).
enum LibraryIdentityScope {
  /// Stays strictly on this device (guest / local library). Never silently uploaded.
  deviceLocal,

  /// Authenticated cloud account namespace. Read/write gated on explicit sign-in.
  account,
}

/// 5 legacy `DeviceAction` variants mapped to the explicit device-local namespace
/// (`FEATURE_PARITY.md`: `src/ui/actions.rs:23-27`).
enum DeviceActionKind {
  like,
  likeHeard,
  save,
  add,
  newPlaylist,
}

/// Visible mobile Library tabs (`FEATURE_PARITY.md` `LibTab`).
///
/// Note on `LibTab::Podcasts`: per `FEATURE_PARITY.md` and
/// `src/ui/mobile/device_library.rs:76`, `Podcasts` is a shared legacy enum
/// variant only and is NOT rendered as an empty synthetic phone tab.
enum LibraryTabKind {
  playlists,
  saved,
  songs,
  albums,
  artists,
  history,
  uploads,
}

/// Transparent policy record documenting why `LibTab::Podcasts` is omitted on mobile.
abstract final class LibraryPodcastsPolicy {
  static const bool isPublicMobileTab = false;
  static const String rationale =
      'Legacy LibTab::Podcasts is a shared enum only and redirects to Playlists '
      'on mobile; Vyn does not fabricate an empty Podcasts tab without source data.';
}

/// Strict provenance classification distinguishing metadata saves from verified
/// offline audio copies (`MIGRATION_PLAN.md` §10.3 & §10.4).
enum MediaOwnershipKind {
  /// Online/catalog metadata reference only — NOT offline playable.
  metadataOnly,

  /// Track reference saved into a playlist — metadata only, NOT offline playable.
  savedToPlaylist,

  /// Explicit user-exported/saved local copy of an authorized media asset.
  savedCopy,

  /// Explicitly downloaded offline track managed by the Downloads queue.
  downloadedOffline,

  /// Evictable playback cache entry managed separately by Cached Library.
  cachedEvictable,

  /// Authorized local file imported by the user into Device Library.
  localImported;

  /// Only physical local/offline audio kinds can ever be playable offline, and
  /// even then only when paired with `fileVerified == true`.
  bool get canHoldOfflineAudio => switch (this) {
    MediaOwnershipKind.savedCopy ||
    MediaOwnershipKind.downloadedOffline ||
    MediaOwnershipKind.cachedEvictable ||
    MediaOwnershipKind.localImported => true,
    MediaOwnershipKind.metadataOnly ||
    MediaOwnershipKind.savedToPlaylist => false,
  };

  String get displayLabel => switch (this) {
    MediaOwnershipKind.metadataOnly => 'Saved metadata',
    MediaOwnershipKind.savedToPlaylist => 'In playlist',
    MediaOwnershipKind.savedCopy => 'Saved copy',
    MediaOwnershipKind.downloadedOffline => 'Downloaded',
    MediaOwnershipKind.cachedEvictable => 'Cached',
    MediaOwnershipKind.localImported => 'Local file',
  };
}

/// Honest authentication state for the Account library namespace.
enum AccountSessionStatus {
  signedOut,
  signedIn,
}

/// Account identity metadata (never conflated with device-local guest saves).
class LibraryAccountIdentity {
  const LibraryAccountIdentity({
    required this.status,
    this.displayName,
    this.handle,
    this.accountId,
  });

  const LibraryAccountIdentity.signedOut()
    : status = AccountSessionStatus.signedOut,
      displayName = null,
      handle = null,
      accountId = null;

  final AccountSessionStatus status;
  final String? displayName;
  final String? handle;
  final String? accountId;

  bool get isSignedIn =>
      status == AccountSessionStatus.signedIn &&
      accountId != null &&
      accountId!.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LibraryAccountIdentity &&
          other.status == status &&
          other.displayName == displayName &&
          other.handle == handle &&
          other.accountId == accountId;

  @override
  int get hashCode => Object.hash(status, displayName, handle, accountId);
}

/// Occurrence-addressed entry inside a Library playlist.
class LibraryPlaylistEntryEntity {
  const LibraryPlaylistEntryEntity({
    required this.occurrenceId,
    required this.track,
    required this.accentArgb,
    this.ownership = MediaOwnershipKind.savedToPlaylist,
    this.fileVerified = false,
  });

  final String occurrenceId;
  final TrackEntity track;
  final int accentArgb;
  final MediaOwnershipKind ownership;

  /// True ONLY when an underlying authorized audio file has been verified.
  /// Metadata presence alone NEVER marks a track offline-playable.
  final bool fileVerified;

  bool get isOfflinePlayable => ownership.canHoldOfflineAudio && fileVerified;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LibraryPlaylistEntryEntity &&
          other.occurrenceId == occurrenceId &&
          other.track == track &&
          other.accentArgb == accentArgb &&
          other.ownership == ownership &&
          other.fileVerified == fileVerified;

  @override
  int get hashCode =>
      Object.hash(occurrenceId, track, accentArgb, ownership, fileVerified);
}

/// User or curated playlist scoped strictly to either `deviceLocal` or `account`.
class LibraryPlaylistEntity {
  const LibraryPlaylistEntity({
    required this.id,
    required this.title,
    required this.description,
    required this.scope,
    required this.customCoverAccentArgb,
    required this.entries,
    required this.createdAtEpochMs,
    required this.updatedAtEpochMs,
    this.customCoverLabel,
    this.isReadOnly = false,
  });

  final String id;
  final String title;
  final String description;
  final LibraryIdentityScope scope;
  final int customCoverAccentArgb;
  final String? customCoverLabel;
  final List<LibraryPlaylistEntryEntity> entries;
  final int createdAtEpochMs;
  final int updatedAtEpochMs;
  final bool isReadOnly;

  int get trackCount => entries.length;

  /// Returns IDs of candidate tracks already present in this playlist.
  List<TrackEntity> findDuplicates(List<TrackEntity> candidates) {
    final existingIds = {for (final entry in entries) entry.track.id};
    return [
      for (final track in candidates)
        if (existingIds.contains(track.id)) track,
    ];
  }

  LibraryPlaylistEntity copyWith({
    String? title,
    String? description,
    LibraryIdentityScope? scope,
    int? customCoverAccentArgb,
    String? customCoverLabel,
    bool clearCustomCoverLabel = false,
    List<LibraryPlaylistEntryEntity>? entries,
    int? updatedAtEpochMs,
    bool? isReadOnly,
  }) {
    return LibraryPlaylistEntity(
      id: id,
      title: title ?? this.title,
      description: description ?? this.description,
      scope: scope ?? this.scope,
      customCoverAccentArgb:
          customCoverAccentArgb ?? this.customCoverAccentArgb,
      customCoverLabel: clearCustomCoverLabel
          ? null
          : (customCoverLabel ?? this.customCoverLabel),
      entries: entries ?? this.entries,
      createdAtEpochMs: createdAtEpochMs,
      updatedAtEpochMs: updatedAtEpochMs ?? this.updatedAtEpochMs,
      isReadOnly: isReadOnly ?? this.isReadOnly,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LibraryPlaylistEntity &&
          other.id == id &&
          other.title == title &&
          other.description == description &&
          other.scope == scope &&
          other.customCoverAccentArgb == customCoverAccentArgb &&
          other.customCoverLabel == customCoverLabel &&
          other.createdAtEpochMs == createdAtEpochMs &&
          other.updatedAtEpochMs == updatedAtEpochMs &&
          other.isReadOnly == isReadOnly &&
          _listEquals(other.entries, entries);

  @override
  int get hashCode => Object.hash(
    id,
    title,
    description,
    scope,
    customCoverAccentArgb,
    customCoverLabel,
    createdAtEpochMs,
    updatedAtEpochMs,
    isReadOnly,
    Object.hashAll(entries),
  );
}

/// Saved or liked track entry tagged with strict scope and ownership provenance.
class LibrarySavedTrackEntity {
  const LibrarySavedTrackEntity({
    required this.track,
    required this.scope,
    required this.ownership,
    required this.accentArgb,
    required this.savedAtEpochMs,
    this.isLiked = false,
    this.fileVerified = false,
  });

  final TrackEntity track;
  final LibraryIdentityScope scope;
  final MediaOwnershipKind ownership;
  final int accentArgb;
  final int savedAtEpochMs;
  final bool isLiked;
  final bool fileVerified;

  /// True ONLY when both ownership kind supports offline audio AND the file is verified.
  bool get isOfflinePlayable => ownership.canHoldOfflineAudio && fileVerified;

  LibrarySavedTrackEntity copyWith({
    LibraryIdentityScope? scope,
    MediaOwnershipKind? ownership,
    bool? isLiked,
    bool? fileVerified,
    int? savedAtEpochMs,
  }) {
    return LibrarySavedTrackEntity(
      track: track,
      scope: scope ?? this.scope,
      ownership: ownership ?? this.ownership,
      accentArgb: accentArgb,
      savedAtEpochMs: savedAtEpochMs ?? this.savedAtEpochMs,
      isLiked: isLiked ?? this.isLiked,
      fileVerified: fileVerified ?? this.fileVerified,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LibrarySavedTrackEntity &&
          other.track == track &&
          other.scope == scope &&
          other.ownership == ownership &&
          other.accentArgb == accentArgb &&
          other.savedAtEpochMs == savedAtEpochMs &&
          other.isLiked == isLiked &&
          other.fileVerified == fileVerified;

  @override
  int get hashCode => Object.hash(
    track,
    scope,
    ownership,
    accentArgb,
    savedAtEpochMs,
    isLiked,
    fileVerified,
  );
}

/// Real listening history entry with play count (`MIGRATION_PLAN.md` §10.2).
class LibraryHistoryEntryEntity {
  const LibraryHistoryEntryEntity({
    required this.track,
    required this.playCount,
    required this.lastPlayedEpochMs,
    required this.totalListenedSeconds,
    required this.accentArgb,
  });

  final TrackEntity track;
  final int playCount;
  final int lastPlayedEpochMs;
  final int totalListenedSeconds;
  final int accentArgb;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LibraryHistoryEntryEntity &&
          other.track == track &&
          other.playCount == playCount &&
          other.lastPlayedEpochMs == lastPlayedEpochMs &&
          other.totalListenedSeconds == totalListenedSeconds &&
          other.accentArgb == accentArgb;

  @override
  int get hashCode => Object.hash(
    track,
    playCount,
    lastPlayedEpochMs,
    totalListenedSeconds,
    accentArgb,
  );
}

/// User-uploaded track entry supporting multi-select confirmed deletion
/// (`MIGRATION_PLAN.md` §10.2, `Dialog::ConfirmDeleteUpload`).
class LibraryUploadEntity {
  const LibraryUploadEntity({
    required this.id,
    required this.track,
    required this.sizeBytes,
    required this.formatLabel,
    required this.uploadedAtEpochMs,
    required this.accentArgb,
    this.scope = LibraryIdentityScope.deviceLocal,
  });

  final String id;
  final TrackEntity track;
  final int sizeBytes;
  final String formatLabel;
  final int uploadedAtEpochMs;
  final int accentArgb;
  final LibraryIdentityScope scope;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LibraryUploadEntity &&
          other.id == id &&
          other.track == track &&
          other.sizeBytes == sizeBytes &&
          other.formatLabel == formatLabel &&
          other.uploadedAtEpochMs == uploadedAtEpochMs &&
          other.accentArgb == accentArgb &&
          other.scope == scope;

  @override
  int get hashCode => Object.hash(
    id,
    track,
    sizeBytes,
    formatLabel,
    uploadedAtEpochMs,
    accentArgb,
    scope,
  );
}

/// Preview summary shown before a user explicitly confirms promoting
/// device-local saves to their signed-in Account library.
class LibraryPromotionPreviewEntity {
  const LibraryPromotionPreviewEntity({
    required this.playlistCount,
    required this.savedTrackCount,
    required this.likedTrackCount,
    required this.targetAccountHandle,
  });

  final int playlistCount;
  final int savedTrackCount;
  final int likedTrackCount;
  final String targetAccountHandle;

  bool get isEmpty =>
      playlistCount == 0 && savedTrackCount == 0 && likedTrackCount == 0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LibraryPromotionPreviewEntity &&
          other.playlistCount == playlistCount &&
          other.savedTrackCount == savedTrackCount &&
          other.likedTrackCount == likedTrackCount &&
          other.targetAccountHandle == targetAccountHandle;

  @override
  int get hashCode => Object.hash(
    playlistCount,
    savedTrackCount,
    likedTrackCount,
    targetAccountHandle,
  );
}

/// Complete Library snapshot keeping Device-local and Account namespaces strictly
/// partitioned in memory and API contracts.
class LibrarySnapshotEntity {
  const LibrarySnapshotEntity({
    required this.accountIdentity,
    required this.devicePlaylists,
    required this.accountPlaylists,
    required this.deviceSavedTracks,
    required this.accountSavedTracks,
    required this.deviceAlbums,
    required this.accountAlbums,
    required this.deviceArtists,
    required this.accountArtists,
    required this.history,
    required this.uploads,
  });

  final LibraryAccountIdentity accountIdentity;
  final List<LibraryPlaylistEntity> devicePlaylists;
  final List<LibraryPlaylistEntity> accountPlaylists;
  final List<LibrarySavedTrackEntity> deviceSavedTracks;
  final List<LibrarySavedTrackEntity> accountSavedTracks;
  final List<AlbumSummaryEntity> deviceAlbums;
  final List<AlbumSummaryEntity> accountAlbums;
  final List<ArtistSummaryEntity> deviceArtists;
  final List<ArtistSummaryEntity> accountArtists;
  final List<LibraryHistoryEntryEntity> history;
  final List<LibraryUploadEntity> uploads;

  List<LibraryPlaylistEntity> playlistsFor(LibraryIdentityScope scope) =>
      scope == LibraryIdentityScope.deviceLocal
      ? devicePlaylists
      : accountPlaylists;

  List<LibrarySavedTrackEntity> savedTracksFor(LibraryIdentityScope scope) =>
      scope == LibraryIdentityScope.deviceLocal
      ? deviceSavedTracks
      : accountSavedTracks;

  List<LibrarySavedTrackEntity> likedTracksFor(LibraryIdentityScope scope) =>
      savedTracksFor(scope).where((t) => t.isLiked).toList(growable: false);

  List<AlbumSummaryEntity> albumsFor(LibraryIdentityScope scope) =>
      scope == LibraryIdentityScope.deviceLocal ? deviceAlbums : accountAlbums;

  List<ArtistSummaryEntity> artistsFor(LibraryIdentityScope scope) =>
      scope == LibraryIdentityScope.deviceLocal
      ? deviceArtists
      : accountArtists;

  List<LibraryUploadEntity> uploadsFor(LibraryIdentityScope scope) =>
      uploads.where((u) => u.scope == scope).toList(growable: false);

  LibrarySnapshotEntity copyWith({
    LibraryAccountIdentity? accountIdentity,
    List<LibraryPlaylistEntity>? devicePlaylists,
    List<LibraryPlaylistEntity>? accountPlaylists,
    List<LibrarySavedTrackEntity>? deviceSavedTracks,
    List<LibrarySavedTrackEntity>? accountSavedTracks,
    List<AlbumSummaryEntity>? deviceAlbums,
    List<AlbumSummaryEntity>? accountAlbums,
    List<ArtistSummaryEntity>? deviceArtists,
    List<ArtistSummaryEntity>? accountArtists,
    List<LibraryHistoryEntryEntity>? history,
    List<LibraryUploadEntity>? uploads,
  }) {
    return LibrarySnapshotEntity(
      accountIdentity: accountIdentity ?? this.accountIdentity,
      devicePlaylists: devicePlaylists ?? this.devicePlaylists,
      accountPlaylists: accountPlaylists ?? this.accountPlaylists,
      deviceSavedTracks: deviceSavedTracks ?? this.deviceSavedTracks,
      accountSavedTracks: accountSavedTracks ?? this.accountSavedTracks,
      deviceAlbums: deviceAlbums ?? this.deviceAlbums,
      accountAlbums: accountAlbums ?? this.accountAlbums,
      deviceArtists: deviceArtists ?? this.deviceArtists,
      accountArtists: accountArtists ?? this.accountArtists,
      history: history ?? this.history,
      uploads: uploads ?? this.uploads,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LibrarySnapshotEntity &&
          other.accountIdentity == accountIdentity &&
          _listEquals(other.devicePlaylists, devicePlaylists) &&
          _listEquals(other.accountPlaylists, accountPlaylists) &&
          _listEquals(other.deviceSavedTracks, deviceSavedTracks) &&
          _listEquals(other.accountSavedTracks, accountSavedTracks) &&
          _listEquals(other.deviceAlbums, deviceAlbums) &&
          _listEquals(other.accountAlbums, accountAlbums) &&
          _listEquals(other.deviceArtists, deviceArtists) &&
          _listEquals(other.accountArtists, accountArtists) &&
          _listEquals(other.history, history) &&
          _listEquals(other.uploads, uploads);

  @override
  int get hashCode => Object.hash(
    accountIdentity,
    Object.hashAll(devicePlaylists),
    Object.hashAll(accountPlaylists),
    Object.hashAll(deviceSavedTracks),
    Object.hashAll(accountSavedTracks),
    Object.hashAll(deviceAlbums),
    Object.hashAll(accountAlbums),
    Object.hashAll(deviceArtists),
    Object.hashAll(accountArtists),
    Object.hashAll(history),
    Object.hashAll(uploads),
  );
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
