/// Pure-Dart Now Playing Related & Comments entities (`MIGRATION_PLAN.md` §9,
/// §12 Phase 10; `FEATURE_PARITY.md` `NpTab::Related`, `NpTab::Comments`).
///
/// Zero `package:flutter/` or Riverpod imports.
library;

import '../../../discovery/domain/entities/discovery_entities.dart';
import 'playback_state.dart';

/// Horizontal shelf inside the `Related` tab (must never trap vertical scroll).
class RelatedShelfEntity {
  const RelatedShelfEntity({
    required this.id,
    required this.title,
    this.tracks = const [],
    this.albums = const [],
    this.artists = const [],
  });

  final String id;
  final String title;
  final List<TrackEntity> tracks;
  final List<AlbumSummaryEntity> albums;
  final List<ArtistSummaryEntity> artists;

  bool get isEmpty => tracks.isEmpty && albums.isEmpty && artists.isEmpty;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RelatedShelfEntity &&
          other.id == id &&
          other.title == title &&
          _listEquals(other.tracks, tracks) &&
          _listEquals(other.albums, albums) &&
          _listEquals(other.artists, artists);

  @override
  int get hashCode => Object.hash(
    id,
    title,
    Object.hashAll(tracks),
    Object.hashAll(albums),
    Object.hashAll(artists),
  );
}

/// Nested reply to a track comment.
class TrackCommentReplyEntity {
  const TrackCommentReplyEntity({
    required this.id,
    required this.authorName,
    required this.body,
    required this.publishedLabel,
  });

  final String id;
  final String authorName;
  final String body;
  final String publishedLabel;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TrackCommentReplyEntity &&
          other.id == id &&
          other.authorName == authorName &&
          other.body == body &&
          other.publishedLabel == publishedLabel;

  @override
  int get hashCode => Object.hash(id, authorName, body, publishedLabel);
}

/// Top-level track comment supporting replies, pagination, and account-gated likes.
class TrackCommentEntity {
  const TrackCommentEntity({
    required this.id,
    required this.authorName,
    required this.body,
    required this.publishedLabel,
    required this.likeCount,
    this.isLiked = false,
    this.replies = const [],
  });

  final String id;
  final String authorName;
  final String body;
  final String publishedLabel;
  final int likeCount;
  final bool isLiked;
  final List<TrackCommentReplyEntity> replies;

  TrackCommentEntity copyWith({
    int? likeCount,
    bool? isLiked,
    List<TrackCommentReplyEntity>? replies,
  }) {
    return TrackCommentEntity(
      id: id,
      authorName: authorName,
      body: body,
      publishedLabel: publishedLabel,
      likeCount: likeCount ?? this.likeCount,
      isLiked: isLiked ?? this.isLiked,
      replies: replies ?? this.replies,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TrackCommentEntity &&
          other.id == id &&
          other.authorName == authorName &&
          other.body == body &&
          other.publishedLabel == publishedLabel &&
          other.likeCount == likeCount &&
          other.isLiked == isLiked &&
          _listEquals(other.replies, replies);

  @override
  int get hashCode => Object.hash(
    id,
    authorName,
    body,
    publishedLabel,
    likeCount,
    isLiked,
    Object.hashAll(replies),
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
