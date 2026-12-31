import '../../../discovery/data/repositories/authorized_local_discovery_repository.dart';
import '../../../home/data/repositories/authorized_local_home_repository.dart';
import '../../domain/entities/library_entities.dart';
import '../../domain/repositories/library_repository.dart';

/// Authorized local Library repository backed strictly by Vyn's original local
/// studio fixtures (`MIGRATION_PLAN.md` §9, §10.4, §12 Phase 9).
///
/// Defaults to an honest signed-out Account state so Device-local / Guest saves
/// remain strictly isolated from Cloud account writes unless a user signs in
/// and explicitly confirms promotion.
class AuthorizedLocalLibraryRepository implements LibraryRepository {
  AuthorizedLocalLibraryRepository({
    LibrarySnapshotEntity? initialSnapshot,
  }) : _snapshot = initialSnapshot ?? buildDefaultSnapshot();

  LibrarySnapshotEntity _snapshot;

  static LibrarySnapshotEntity buildDefaultSnapshot({
    LibraryAccountIdentity accountIdentity =
        const LibraryAccountIdentity.signedOut(),
  }) {
    final t1 = AuthorizedLocalHomeRepository.catalogById['vyn_local_01']!;
    final t2 = AuthorizedLocalHomeRepository.catalogById['vyn_local_02']!;
    final t3 = AuthorizedLocalHomeRepository.catalogById['vyn_local_03']!;
    final t4 = AuthorizedLocalHomeRepository.catalogById['vyn_local_04']!;
    final t5 = AuthorizedLocalHomeRepository.catalogById['vyn_local_05']!;

    final albums = AuthorizedLocalDiscoveryRepository.albums
        .map((a) => a.summary)
        .toList(growable: false);
    final artists = AuthorizedLocalDiscoveryRepository.artists
        .map((a) => a.summary)
        .toList(growable: false);

    return LibrarySnapshotEntity(
      accountIdentity: accountIdentity,
      devicePlaylists: [
        LibraryPlaylistEntity(
          id: 'pl_midnight_focus',
          title: 'Midnight Focus',
          description:
              'Device-local studio playlist for late coding and quiet rooms.',
          scope: LibraryIdentityScope.deviceLocal,
          customCoverAccentArgb: 0xFFFF3048,
          customCoverLabel: 'MF',
          entries: [
            LibraryPlaylistEntryEntity(
              occurrenceId: 'dev_occ_1',
              track: t1.track,
              accentArgb: t1.accentArgb,
              ownership: MediaOwnershipKind.savedToPlaylist,
              fileVerified: false,
            ),
            LibraryPlaylistEntryEntity(
              occurrenceId: 'dev_occ_2',
              track: t2.track,
              accentArgb: t2.accentArgb,
              ownership: MediaOwnershipKind.savedToPlaylist,
              fileVerified: false,
            ),
            LibraryPlaylistEntryEntity(
              occurrenceId: 'dev_occ_3',
              track: t3.track,
              accentArgb: t3.accentArgb,
              ownership: MediaOwnershipKind.downloadedOffline,
              fileVerified: true,
            ),
          ],
          createdAtEpochMs: 1735500000000,
          updatedAtEpochMs: 1735600000000,
        ),
        LibraryPlaylistEntity(
          id: 'pl_hanoi_rain',
          title: 'Đêm Mưa Phố Cổ — Chọn Lọc Phòng Thu',
          description:
              'Bản thu mộc trên thiết bị, không tự đồng bộ lên đám mây.',
          scope: LibraryIdentityScope.deviceLocal,
          customCoverAccentArgb: 0xFF38BDF8,
          customCoverLabel: 'HN',
          entries: [
            LibraryPlaylistEntryEntity(
              occurrenceId: 'dev_occ_4',
              track: t2.track,
              accentArgb: t2.accentArgb,
              ownership: MediaOwnershipKind.localImported,
              fileVerified: true,
            ),
            LibraryPlaylistEntryEntity(
              occurrenceId: 'dev_occ_5',
              track: t4.track,
              accentArgb: t4.accentArgb,
              ownership: MediaOwnershipKind.savedToPlaylist,
              fileVerified: false,
            ),
          ],
          createdAtEpochMs: 1735520000000,
          updatedAtEpochMs: 1735610000000,
        ),
      ],
      accountPlaylists: accountIdentity.isSignedIn
          ? [
              LibraryPlaylistEntity(
                id: 'acc_pl_cloud_mix',
                title: 'Cloud Studio Favorites',
                description: 'Synced account playlist stored separately.',
                scope: LibraryIdentityScope.account,
                customCoverAccentArgb: 0xFFA78BFA,
                customCoverLabel: 'CS',
                entries: [
                  LibraryPlaylistEntryEntity(
                    occurrenceId: 'acc_occ_1',
                    track: t5.track,
                    accentArgb: t5.accentArgb,
                    ownership: MediaOwnershipKind.savedToPlaylist,
                    fileVerified: false,
                  ),
                ],
                createdAtEpochMs: 1735400000000,
                updatedAtEpochMs: 1735550000000,
              ),
            ]
          : const [],
      deviceSavedTracks: [
        LibrarySavedTrackEntity(
          track: t1.track,
          scope: LibraryIdentityScope.deviceLocal,
          ownership: MediaOwnershipKind.metadataOnly,
          accentArgb: t1.accentArgb,
          savedAtEpochMs: 1735600100000,
          isLiked: true,
          fileVerified: false,
        ),
        LibrarySavedTrackEntity(
          track: t2.track,
          scope: LibraryIdentityScope.deviceLocal,
          ownership: MediaOwnershipKind.localImported,
          accentArgb: t2.accentArgb,
          savedAtEpochMs: 1735600200000,
          isLiked: true,
          fileVerified: true,
        ),
        LibrarySavedTrackEntity(
          track: t3.track,
          scope: LibraryIdentityScope.deviceLocal,
          ownership: MediaOwnershipKind.downloadedOffline,
          accentArgb: t3.accentArgb,
          savedAtEpochMs: 1735600300000,
          isLiked: false,
          fileVerified: true,
        ),
        LibrarySavedTrackEntity(
          track: t4.track,
          scope: LibraryIdentityScope.deviceLocal,
          ownership: MediaOwnershipKind.savedCopy,
          accentArgb: t4.accentArgb,
          savedAtEpochMs: 1735600400000,
          isLiked: false,
          fileVerified: true,
        ),
      ],
      accountSavedTracks: accountIdentity.isSignedIn
          ? [
              LibrarySavedTrackEntity(
                track: t5.track,
                scope: LibraryIdentityScope.account,
                ownership: MediaOwnershipKind.metadataOnly,
                accentArgb: t5.accentArgb,
                savedAtEpochMs: 1735590000000,
                isLiked: true,
                fileVerified: false,
              ),
            ]
          : const [],
      deviceAlbums: [albums[0], albums[1]],
      accountAlbums: accountIdentity.isSignedIn ? [albums[2]] : const [],
      deviceArtists: [artists[0], artists[1]],
      accountArtists: accountIdentity.isSignedIn ? [artists[2]] : const [],
      history: [
        LibraryHistoryEntryEntity(
          track: t1.track,
          playCount: 14,
          lastPlayedEpochMs: 1735650000000,
          totalListenedSeconds: 14 * (t1.track.durationSeconds ?? 214),
          accentArgb: t1.accentArgb,
        ),
        LibraryHistoryEntryEntity(
          track: t2.track,
          playCount: 9,
          lastPlayedEpochMs: 1735645000000,
          totalListenedSeconds: 9 * (t2.track.durationSeconds ?? 248),
          accentArgb: t2.accentArgb,
        ),
        LibraryHistoryEntryEntity(
          track: t3.track,
          playCount: 6,
          lastPlayedEpochMs: 1735640000000,
          totalListenedSeconds: 6 * (t3.track.durationSeconds ?? 196),
          accentArgb: t3.accentArgb,
        ),
        LibraryHistoryEntryEntity(
          track: t5.track,
          playCount: 4,
          lastPlayedEpochMs: 1735630000000,
          totalListenedSeconds: 4 * (t5.track.durationSeconds ?? 184),
          accentArgb: t5.accentArgb,
        ),
      ],
      uploads: [
        LibraryUploadEntity(
          id: 'upl_demo_01',
          track: t3.track,
          sizeBytes: 18420000,
          formatLabel: 'FLAC · 16-bit',
          uploadedAtEpochMs: 1735580000000,
          accentArgb: t3.accentArgb,
          scope: LibraryIdentityScope.deviceLocal,
        ),
        LibraryUploadEntity(
          id: 'upl_demo_02',
          track: t4.track,
          sizeBytes: 24150000,
          formatLabel: 'WAV · Studio Stem',
          uploadedAtEpochMs: 1735585000000,
          accentArgb: t4.accentArgb,
          scope: LibraryIdentityScope.deviceLocal,
        ),
      ],
    );
  }

  @override
  Future<LibrarySnapshotEntity> loadLibrary() async => _snapshot;

  @override
  Future<LibrarySnapshotEntity> saveSnapshot(
    LibrarySnapshotEntity snapshot,
  ) async {
    _snapshot = snapshot;
    return _snapshot;
  }
}
