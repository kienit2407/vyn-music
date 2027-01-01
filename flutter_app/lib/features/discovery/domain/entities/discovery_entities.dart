/// Pure-Dart Discovery, Explore, Search, and Collection Detail entities
/// (`MIGRATION_PLAN.md` §3.2, §9, §10.2, §12 Phase 8).
///
/// Zero Flutter imports; every entity has deep structural equality so Riverpod
/// selectors avoid unnecessary rebuilds.
library;

import '../../../player/domain/entities/playback_state.dart';

/// Filter scope for Search (`MIGRATION_PLAN.md` §9).
enum SearchScope { all, songs, albums, artists, playlists }

/// Sort modes for Playlist Detail (includes upstream `#1590` Most Played).
enum PlaylistSortOrder { custom, titleAsc, durationAsc, mostPlayed }

/// Supported link destinations parsed from raw or Markdown links in Search.
enum DetectedLinkKind { track, album, artist, playlist }

/// Country selector entry for Explore Charts.
class DiscoveryCountryEntity {
  const DiscoveryCountryEntity({
    required this.code,
    required this.label,
  });

  final String code;
  final String label;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiscoveryCountryEntity &&
          other.code == code &&
          other.label == label;

  @override
  int get hashCode => Object.hash(code, label);
}

/// Mood / Genre browse tile on Explore.
class DiscoveryMoodEntity {
  const DiscoveryMoodEntity({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.accentArgb,
  });

  final String id;
  final String title;
  final String subtitle;
  final int accentArgb;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiscoveryMoodEntity &&
          other.id == id &&
          other.title == title &&
          other.subtitle == subtitle &&
          other.accentArgb == accentArgb;

  @override
  int get hashCode => Object.hash(id, title, subtitle, accentArgb);
}

/// Ranked chart item on Explore Charts.
class ChartEntryEntity {
  const ChartEntryEntity({
    required this.rank,
    required this.rankDelta,
    required this.track,
    required this.accentArgb,
    this.albumId,
    this.artistId,
  });

  final int rank;

  /// Positive = moved up, negative = moved down, 0 = steady.
  final int rankDelta;
  final TrackEntity track;
  final int accentArgb;
  final String? albumId;
  final String? artistId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChartEntryEntity &&
          other.rank == rank &&
          other.rankDelta == rankDelta &&
          other.track == track &&
          other.accentArgb == accentArgb &&
          other.albumId == albumId &&
          other.artistId == artistId;

  @override
  int get hashCode =>
      Object.hash(rank, rankDelta, track, accentArgb, albumId, artistId);
}

/// Lightweight Album card summary used on Explore, Search, and Artist pages.
class AlbumSummaryEntity {
  const AlbumSummaryEntity({
    required this.id,
    required this.title,
    required this.artistId,
    required this.artistName,
    required this.year,
    required this.accentArgb,
    this.subtitle = '',
    this.isExplicit = false,
    this.artworkUrl,
  });

  final String id;
  final String title;
  final String artistId;
  final String artistName;
  final int year;
  final int accentArgb;
  final String subtitle;

  /// Upstream `#1618`: whether this album carries an Explicit content advisory.
  final bool isExplicit;
  final String? artworkUrl;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AlbumSummaryEntity &&
          other.id == id &&
          other.title == title &&
          other.artistId == artistId &&
          other.artistName == artistName &&
          other.year == year &&
          other.accentArgb == accentArgb &&
          other.subtitle == subtitle &&
          other.isExplicit == isExplicit &&
          other.artworkUrl == artworkUrl;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    artistId,
    artistName,
    year,
    accentArgb,
    subtitle,
    isExplicit,
    artworkUrl,
  );
}

/// Full Album detail payload.
class AlbumDetailEntity {
  const AlbumDetailEntity({
    required this.summary,
    required this.description,
    required this.tracks,
  });

  final AlbumSummaryEntity summary;
  final String description;
  final List<TrackEntity> tracks;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AlbumDetailEntity &&
          other.summary == summary &&
          other.description == description &&
          _listEquals(other.tracks, tracks);

  @override
  int get hashCode => Object.hash(summary, description, Object.hashAll(tracks));
}

/// Lightweight Artist summary used in Search & Related Artists.
class ArtistSummaryEntity {
  const ArtistSummaryEntity({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.accentArgb,
    this.artworkUrl,
  });

  final String id;
  final String name;
  final String subtitle;
  final int accentArgb;
  final String? artworkUrl;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ArtistSummaryEntity &&
          other.id == id &&
          other.name == name &&
          other.subtitle == subtitle &&
          other.accentArgb == accentArgb &&
          other.artworkUrl == artworkUrl;

  @override
  int get hashCode => Object.hash(id, name, subtitle, accentArgb, artworkUrl);
}

/// Full Artist detail payload including songs already in the listener's local library
/// (`MIGRATION_PLAN.md` §10.2: "Hiển thị nhạc của nghệ sĩ đã có trong thư viện").
class ArtistDetailEntity {
  const ArtistDetailEntity({
    required this.summary,
    required this.bio,
    required this.topTracks,
    required this.libraryTracks,
    required this.albums,
    required this.relatedArtists,
  });

  final ArtistSummaryEntity summary;
  final String bio;
  final List<TrackEntity> topTracks;
  final List<TrackEntity> libraryTracks;
  final List<AlbumSummaryEntity> albums;
  final List<ArtistSummaryEntity> relatedArtists;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ArtistDetailEntity &&
          other.summary == summary &&
          other.bio == bio &&
          _listEquals(other.topTracks, topTracks) &&
          _listEquals(other.libraryTracks, libraryTracks) &&
          _listEquals(other.albums, albums) &&
          _listEquals(other.relatedArtists, relatedArtists);

  @override
  int get hashCode => Object.hash(
    summary,
    bio,
    Object.hashAll(topTracks),
    Object.hashAll(libraryTracks),
    Object.hashAll(albums),
    Object.hashAll(relatedArtists),
  );
}

/// Occurrence-addressed track entry inside a Playlist (supports duplicate tracks).
class PlaylistTrackEntryEntity {
  const PlaylistTrackEntryEntity({
    required this.occurrenceId,
    required this.track,
    required this.accentArgb,
  });

  final String occurrenceId;
  final TrackEntity track;
  final int accentArgb;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaylistTrackEntryEntity &&
          other.occurrenceId == occurrenceId &&
          other.track == track &&
          other.accentArgb == accentArgb;

  @override
  int get hashCode => Object.hash(occurrenceId, track, accentArgb);
}

/// Lightweight Playlist summary used in Explore & Search.
class PlaylistSummaryEntity {
  const PlaylistSummaryEntity({
    required this.id,
    required this.title,
    required this.curator,
    required this.accentArgb,
    required this.trackCount,
    this.isEditable = false,
    this.artworkUrl,
  });

  final String id;
  final String title;
  final String curator;
  final int accentArgb;
  final int trackCount;
  final bool isEditable;
  final String? artworkUrl;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaylistSummaryEntity &&
          other.id == id &&
          other.title == title &&
          other.curator == curator &&
          other.accentArgb == accentArgb &&
          other.trackCount == trackCount &&
          other.isEditable == isEditable &&
          other.artworkUrl == artworkUrl;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    curator,
    accentArgb,
    trackCount,
    isEditable,
    artworkUrl,
  );
}

/// Full Playlist detail payload.
class PlaylistDetailEntity {
  const PlaylistDetailEntity({
    required this.summary,
    required this.description,
    required this.entries,
  });

  final PlaylistSummaryEntity summary;
  final String description;
  final List<PlaylistTrackEntryEntity> entries;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaylistDetailEntity &&
          other.summary == summary &&
          other.description == description &&
          _listEquals(other.entries, entries);

  @override
  int get hashCode => Object.hash(summary, description, Object.hashAll(entries));
}

/// Explore page snapshot returned for a country + optional mood filter.
class ExploreFeedEntity {
  const ExploreFeedEntity({
    required this.countries,
    required this.activeCountryCode,
    required this.activeMoodId,
    required this.charts,
    required this.moods,
    required this.newReleases,
    required this.featuredPlaylists,
  });

  final List<DiscoveryCountryEntity> countries;
  final String activeCountryCode;
  final String? activeMoodId;
  final List<ChartEntryEntity> charts;
  final List<DiscoveryMoodEntity> moods;
  final List<AlbumSummaryEntity> newReleases;
  final List<PlaylistSummaryEntity> featuredPlaylists;

  bool get isEmpty =>
      charts.isEmpty && newReleases.isEmpty && featuredPlaylists.isEmpty;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExploreFeedEntity &&
          other.activeCountryCode == activeCountryCode &&
          other.activeMoodId == activeMoodId &&
          _listEquals(other.countries, countries) &&
          _listEquals(other.charts, charts) &&
          _listEquals(other.moods, moods) &&
          _listEquals(other.newReleases, newReleases) &&
          _listEquals(other.featuredPlaylists, featuredPlaylists);

  @override
  int get hashCode => Object.hash(
    activeCountryCode,
    activeMoodId,
    Object.hashAll(countries),
    Object.hashAll(charts),
    Object.hashAll(moods),
    Object.hashAll(newReleases),
    Object.hashAll(featuredPlaylists),
  );
}

/// Detected Vyn or Markdown link inside a Search query (`MIGRATION_PLAN.md` §10.2).
class DetectedSearchLinkEntity {
  const DetectedSearchLinkEntity({
    required this.kind,
    required this.targetId,
    required this.label,
    required this.rawUrl,
  });

  final DetectedLinkKind kind;
  final String targetId;
  final String label;
  final String rawUrl;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DetectedSearchLinkEntity &&
          other.kind == kind &&
          other.targetId == targetId &&
          other.label == label &&
          other.rawUrl == rawUrl;

  @override
  int get hashCode => Object.hash(kind, targetId, label, rawUrl);
}

/// Pure-Dart parser for Markdown `[Label](vyn://...)` and bare `vyn://...` links.
abstract final class VynSearchLinkParser {
  static final RegExp _markdownLinkRegex = RegExp(
    r'\[([^\]]+)\]\((vyn://[a-zA-Z0-9_\-/]+)\)',
  );
  static final RegExp _rawVynLinkRegex = RegExp(
    r'(vyn://(track|album|artist|playlist)/([a-zA-Z0-9_\-]+))',
  );

  static DetectedSearchLinkEntity? parse(
    String rawQuery, {
    String Function(DetectedLinkKind kind, String id)? labelResolver,
  }) {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) return null;

    String? labelOverride;
    var urlCandidate = trimmed;
    final mdMatch = _markdownLinkRegex.firstMatch(trimmed);
    if (mdMatch != null) {
      labelOverride = mdMatch.group(1)?.trim();
      urlCandidate = mdMatch.group(2) ?? trimmed;
    }

    final uriMatch = _rawVynLinkRegex.firstMatch(urlCandidate);
    if (uriMatch != null) {
      final rawUrl = uriMatch.group(1)!;
      final host = uriMatch.group(2)!;
      final targetId = uriMatch.group(3)!;
      final kind = switch (host) {
        'track' => DetectedLinkKind.track,
        'album' => DetectedLinkKind.album,
        'artist' => DetectedLinkKind.artist,
        'playlist' => DetectedLinkKind.playlist,
        _ => null,
      };
      if (kind != null) {
        final resolvedLabel =
            (labelOverride != null && labelOverride.isNotEmpty)
            ? labelOverride
            : (labelResolver?.call(kind, targetId) ??
                  'Open ${kind.name} $targetId');
        return DetectedSearchLinkEntity(
          kind: kind,
          targetId: targetId,
          label: resolvedLabel,
          rawUrl: rawUrl,
        );
      }
    }

    // Multi-platform music link detection (YouTube, YTM, Spotify, Apple Music,
    // Shazam, TikTok — upstream desktop & mobile parity).
    return _parseExternalMusicLink(urlCandidate, labelOverride: labelOverride);
  }

  static DetectedSearchLinkEntity? _parseExternalMusicLink(
    String raw, {
    String? labelOverride,
  }) {
    final start = raw.indexOf('https://');
    final startHttp = start >= 0 ? start : raw.indexOf('http://');
    if (startHttp < 0) return null;
    final token = raw.substring(startHttp).split(RegExp(r'\s+')).first;
    final uri = Uri.tryParse(token);
    if (uri == null || uri.host.isEmpty) return null;
    final host = uri.host.toLowerCase();
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();

    if (host == 'music.youtube.com' ||
        host == 'youtube.com' ||
        host == 'www.youtube.com' ||
        host == 'm.youtube.com' ||
        host == 'youtu.be') {
      final vid = host == 'youtu.be'
          ? (segs.isNotEmpty ? segs.first : null)
          : uri.queryParameters['v'];
      if (vid != null && vid.length == 11) {
        return DetectedSearchLinkEntity(
          kind: DetectedLinkKind.track,
          targetId: vid,
          label: labelOverride ?? 'Open YouTube track ($vid)',
          rawUrl: token,
        );
      }
      final list = uri.queryParameters['list'];
      if (list != null && list.isNotEmpty) {
        return DetectedSearchLinkEntity(
          kind: DetectedLinkKind.playlist,
          targetId: list,
          label: labelOverride ?? 'Open YouTube playlist',
          rawUrl: token,
        );
      }
    } else if (host == 'open.spotify.com' || host == 'play.spotify.com') {
      final offset =
          segs.isNotEmpty && segs.first.startsWith('intl-') ? 1 : 0;
      if (segs.length >= offset + 2) {
        final kindStr = segs[offset];
        final id = segs[offset + 1];
        final kind = switch (kindStr) {
          'track' => DetectedLinkKind.track,
          'album' => DetectedLinkKind.album,
          'artist' => DetectedLinkKind.artist,
          'playlist' => DetectedLinkKind.playlist,
          _ => null,
        };
        if (kind != null && id.isNotEmpty) {
          return DetectedSearchLinkEntity(
            kind: kind,
            targetId: 'spotify:$id',
            label: labelOverride ?? 'Open Spotify ${kind.name}',
            rawUrl: token,
          );
        }
      }
    } else if (host == 'music.apple.com' && segs.length >= 3) {
      final kind = switch (segs[1]) {
        'song' => DetectedLinkKind.track,
        'album' => DetectedLinkKind.album,
        'artist' => DetectedLinkKind.artist,
        'playlist' => DetectedLinkKind.playlist,
        _ => null,
      };
      if (kind != null) {
        return DetectedSearchLinkEntity(
          kind: kind,
          targetId: 'apple:${segs.last}',
          label: labelOverride ?? 'Open Apple Music ${kind.name}',
          rawUrl: token,
        );
      }
    } else if ((host == 'shazam.com' || host == 'www.shazam.com') &&
        segs.length >= 2) {
      final idx = segs.indexWhere((s) => s == 'song' || s == 'track');
      if (idx >= 0 && idx + 1 < segs.length) {
        return DetectedSearchLinkEntity(
          kind: DetectedLinkKind.track,
          targetId: 'shazam:${segs[idx + 1]}',
          label: labelOverride ?? 'Open Shazam track',
          rawUrl: token,
        );
      }
    } else if ((host == 'tiktok.com' ||
            host == 'www.tiktok.com' ||
            host == 'vm.tiktok.com') &&
        segs.isNotEmpty) {
      return DetectedSearchLinkEntity(
        kind: DetectedLinkKind.track,
        targetId: 'tiktok:${segs.last}',
        label: labelOverride ?? 'Find TikTok sound',
        rawUrl: token,
      );
    }
    return null;
  }
}

/// Top Result hero entity in Search (`MIGRATION_PLAN.md` §10.2).
sealed class SearchTopResultEntity {
  const SearchTopResultEntity();
}

final class TopTrackResultEntity extends SearchTopResultEntity {
  const TopTrackResultEntity(this.track, {required this.accentArgb});

  final TrackEntity track;
  final int accentArgb;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TopTrackResultEntity &&
          other.track == track &&
          other.accentArgb == accentArgb;

  @override
  int get hashCode => Object.hash(track, accentArgb);
}

final class TopAlbumResultEntity extends SearchTopResultEntity {
  const TopAlbumResultEntity(this.album);

  final AlbumSummaryEntity album;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TopAlbumResultEntity && other.album == album;

  @override
  int get hashCode => album.hashCode;
}

final class TopArtistResultEntity extends SearchTopResultEntity {
  const TopArtistResultEntity(this.artist);

  final ArtistSummaryEntity artist;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TopArtistResultEntity && other.artist == artist;

  @override
  int get hashCode => artist.hashCode;
}

final class TopPlaylistResultEntity extends SearchTopResultEntity {
  const TopPlaylistResultEntity(this.playlist);

  final PlaylistSummaryEntity playlist;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TopPlaylistResultEntity && other.playlist == playlist;

  @override
  int get hashCode => playlist.hashCode;
}

/// Aggregated search result returned by [DiscoveryRepository.search].
class SearchResultEntity {
  const SearchResultEntity({
    required this.query,
    required this.scope,
    this.topResult,
    this.detectedLink,
    this.songs = const [],
    this.albums = const [],
    this.artists = const [],
    this.playlists = const [],
  });

  final String query;
  final SearchScope scope;
  final SearchTopResultEntity? topResult;
  final DetectedSearchLinkEntity? detectedLink;
  final List<TrackEntity> songs;
  final List<AlbumSummaryEntity> albums;
  final List<ArtistSummaryEntity> artists;
  final List<PlaylistSummaryEntity> playlists;

  bool get isEmpty =>
      detectedLink == null &&
      topResult == null &&
      songs.isEmpty &&
      albums.isEmpty &&
      artists.isEmpty &&
      playlists.isEmpty;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchResultEntity &&
          other.query == query &&
          other.scope == scope &&
          other.topResult == topResult &&
          other.detectedLink == detectedLink &&
          _listEquals(other.songs, songs) &&
          _listEquals(other.albums, albums) &&
          _listEquals(other.artists, artists) &&
          _listEquals(other.playlists, playlists);

  @override
  int get hashCode => Object.hash(
    query,
    scope,
    topResult,
    detectedLink,
    Object.hashAll(songs),
    Object.hashAll(albums),
    Object.hashAll(artists),
    Object.hashAll(playlists),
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

/// Pure-Dart metadata & search ranking guards mirroring `vyn_core::innertube`
/// (`#1585` absurd duration guard, `#1609` exact-title ranking).
abstract final class VynMetadataGuard {
  static const int maxValidDurationSecs = 86400;

  /// Upstream `#1585`: refuses zero, negative, or absurd (> 24h) durations.
  static int? parseSafeDurationSecs(int? rawSecs) {
    if (rawSecs == null || rawSecs <= 0 || rawSecs > maxValidDurationSecs) {
      return null;
    }
    return rawSecs;
  }

  /// Upstream `#1609`: ranks exact case-insensitive title matches highest (3),
  /// prefix matches next (2), substring matches (1), and non-matches (0).
  static int searchTitleMatchRank(String query, String title) {
    final q = query.trim().toLowerCase();
    final t = title.trim().toLowerCase();
    if (q.isEmpty || t.isEmpty) return 0;
    if (t == q) return 3;
    if (t.startsWith(q)) return 2;
    if (t.contains(q)) return 1;
    return 0;
  }
}
