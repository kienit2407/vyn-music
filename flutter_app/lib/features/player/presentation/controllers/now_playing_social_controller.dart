import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../discovery/data/repositories/authorized_local_discovery_repository.dart';
import '../../../home/data/repositories/authorized_local_home_repository.dart';
import '../../../library/presentation/providers/library_providers.dart';
import '../../domain/entities/now_playing_social_entities.dart';

/// Computes related shelves for the active track strictly from authorized local
/// catalog data (zero `playbackPositionProvider` coupling).
final nowPlayingRelatedProvider = Provider<List<RelatedShelfEntity>>((ref) {
  final currentTrack = ref.watch(
    playbackProvider.select((p) => p.currentTrack),
  );
  if (currentTrack == null) return const [];

  final otherTracks = AuthorizedLocalHomeRepository.catalogItems
      .where((item) => item.track.id != currentTrack.id)
      .map((item) => item.track)
      .toList(growable: false);

  final albums = AuthorizedLocalDiscoveryRepository.albums
      .map((a) => a.summary)
      .toList(growable: false);
  final artists = AuthorizedLocalDiscoveryRepository.artists
      .map((a) => a.summary)
      .toList(growable: false);

  return List<RelatedShelfEntity>.unmodifiable([
    RelatedShelfEntity(
      id: 'similar-songs',
      title: 'Similar studio tracks',
      tracks: otherTracks,
    ),
    RelatedShelfEntity(
      id: 'recommended-albums',
      title: 'Related albums',
      albums: albums,
    ),
    RelatedShelfEntity(
      id: 'similar-artists',
      title: 'Artists you may like',
      artists: artists,
    ),
  ]);
});

@immutable
class CommentsUiState {
  const CommentsUiState({
    this.trackId,
    this.comments = const [],
    this.page = 1,
    this.hasMore = false,
    this.expandedReplyIds = const {},
    this.accountErrorMessage,
    this.noticeMessage,
  });

  final String? trackId;
  final List<TrackCommentEntity> comments;
  final int page;
  final bool hasMore;
  final Set<String> expandedReplyIds;
  final String? accountErrorMessage;
  final String? noticeMessage;

  CommentsUiState copyWith({
    String? trackId,
    bool clearTrackId = false,
    List<TrackCommentEntity>? comments,
    int? page,
    bool? hasMore,
    Set<String>? expandedReplyIds,
    String? accountErrorMessage,
    bool clearAccountError = false,
    String? noticeMessage,
    bool clearNotice = false,
  }) {
    return CommentsUiState(
      trackId: clearTrackId ? null : (trackId ?? this.trackId),
      comments: comments ?? this.comments,
      page: page ?? this.page,
      hasMore: hasMore ?? this.hasMore,
      expandedReplyIds: expandedReplyIds ?? this.expandedReplyIds,
      accountErrorMessage: clearAccountError
          ? null
          : (accountErrorMessage ?? this.accountErrorMessage),
      noticeMessage: clearNotice ? null : (noticeMessage ?? this.noticeMessage),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CommentsUiState &&
          other.trackId == trackId &&
          listEquals(other.comments, comments) &&
          other.page == page &&
          other.hasMore == hasMore &&
          setEquals(other.expandedReplyIds, expandedReplyIds) &&
          other.accountErrorMessage == accountErrorMessage &&
          other.noticeMessage == noticeMessage;

  @override
  int get hashCode => Object.hash(
    trackId,
    Object.hashAll(comments),
    page,
    hasMore,
    Object.hashAllUnordered(expandedReplyIds),
    accountErrorMessage,
    noticeMessage,
  );
}

/// Manages paginated comments, replies, and account-gated interactions for
/// `NpTab::Comments` (`FEATURE_PARITY.md`: "account errors visible").
class NowPlayingCommentsController extends StateNotifier<CommentsUiState> {
  NowPlayingCommentsController({
    required bool Function() readIsSignedIn,
    required String Function() readAccountName,
  }) : _readIsSignedIn = readIsSignedIn,
       _readAccountName = readAccountName,
       super(const CommentsUiState());

  final bool Function() _readIsSignedIn;
  final String Function() _readAccountName;
  int _commentSeq = 1;

  static List<TrackCommentEntity> _allPagesForTrack(String trackId) {
    return [
      TrackCommentEntity(
        id: '${trackId}_c1',
        authorName: 'Minh Khôi',
        body: 'Bản thu phòng thu này giữ không gian guitar mộc và âm nền rất thoáng.',
        publishedLabel: '2 days ago',
        likeCount: 18,
        replies: [
          TrackCommentReplyEntity(
            id: '${trackId}_r1',
            authorName: 'Vyn Studio Ensemble',
            body: 'Cảm ơn bạn — thu trực tiếp bằng cặp micro condenser gần phòng gỗ.',
            publishedLabel: '1 day ago',
          ),
        ],
      ),
      TrackCommentEntity(
        id: '${trackId}_c2',
        authorName: 'Hana Sound',
        body: 'Single-clock karaoke timing on the chorus feels effortless at 120 Hz.',
        publishedLabel: '5 days ago',
        likeCount: 11,
        replies: [
          TrackCommentReplyEntity(
            id: '${trackId}_r2',
            authorName: 'Kairo Modular',
            body: 'Zero drift even after scrubbing back and forth.',
            publishedLabel: '4 days ago',
          ),
        ],
      ),
      TrackCommentEntity(
        id: '${trackId}_c3',
        authorName: 'Tuấn Anh',
        body: 'Nghe ban đêm cùng preset Warm Vinyl trên tai nghe rất dễ chịu.',
        publishedLabel: '1 week ago',
        likeCount: 7,
      ),
      TrackCommentEntity(
        id: '${trackId}_c4',
        authorName: 'Sora Listener',
        body: 'Would love an acoustic instrumental mix for deep focus sessions.',
        publishedLabel: '2 weeks ago',
        likeCount: 5,
      ),
    ];
  }

  void bindTrack(String? trackId) {
    if (!mounted) return;
    if (trackId == state.trackId) return;
    if (trackId == null || trackId.isEmpty) {
      state = const CommentsUiState();
      return;
    }
    final all = _allPagesForTrack(trackId);
    state = CommentsUiState(
      trackId: trackId,
      comments: List<TrackCommentEntity>.unmodifiable(all.take(2)),
      page: 1,
      hasMore: all.length > 2,
    );
  }

  void loadNextPage() {
    final trackId = state.trackId;
    if (!mounted || trackId == null || !state.hasMore) return;
    final all = _allPagesForTrack(trackId);
    final nextPage = state.page + 1;
    final existingIds = {for (final c in state.comments) c.id};
    final extra = all
        .skip(state.page * 2)
        .take(2)
        .where((c) => !existingIds.contains(c.id))
        .toList(growable: false);
    final combined = [...state.comments, ...extra];
    state = state.copyWith(
      comments: List<TrackCommentEntity>.unmodifiable(combined),
      page: nextPage,
      hasMore: nextPage * 2 < all.length,
      clearAccountError: true,
    );
  }

  void toggleReplies(String commentId) {
    if (!mounted) return;
    final next = Set<String>.from(state.expandedReplyIds);
    if (!next.add(commentId)) {
      next.remove(commentId);
    }
    state = state.copyWith(
      expandedReplyIds: Set<String>.unmodifiable(next),
    );
  }

  bool toggleLikeComment(String commentId) {
    if (!mounted) return false;
    if (!_readIsSignedIn()) {
      state = state.copyWith(
        accountErrorMessage:
            'Account signed out — sign in to like or post comments.',
        clearNotice: true,
      );
      return false;
    }
    final updated = [
      for (final c in state.comments)
        if (c.id == commentId)
          c.copyWith(
            isLiked: !c.isLiked,
            likeCount: c.isLiked ? (c.likeCount - 1).clamp(0, 999999) : c.likeCount + 1,
          )
        else
          c,
    ];
    state = state.copyWith(
      comments: List<TrackCommentEntity>.unmodifiable(updated),
      clearAccountError: true,
    );
    return true;
  }

  bool postComment(String rawBody) {
    if (!mounted) return false;
    if (!_readIsSignedIn()) {
      state = state.copyWith(
        accountErrorMessage:
            'Account signed out — sign in to like or post comments.',
        clearNotice: true,
      );
      return false;
    }
    final clean = rawBody.trim();
    if (clean.isEmpty) {
      state = state.copyWith(
        accountErrorMessage: 'Comment text cannot be empty.',
        clearNotice: true,
      );
      return false;
    }
    final wasTruncated = clean.length > 400;
    final body = wasTruncated ? clean.substring(0, 400) : clean;
    final created = TrackCommentEntity(
      id: 'user_c_${_commentSeq++}',
      authorName: _readAccountName(),
      body: body,
      publishedLabel: 'Just now',
      likeCount: 0,
    );
    state = state.copyWith(
      comments: List<TrackCommentEntity>.unmodifiable([
        created,
        ...state.comments,
      ]),
      clearAccountError: true,
      noticeMessage: wasTruncated
          ? 'Comment posted (trimmed to 400 characters).'
          : 'Comment posted.',
    );
    return true;
  }

  void dismissBanner() {
    if (!mounted) return;
    state = state.copyWith(clearAccountError: true, clearNotice: true);
  }
}

/// Hoisted comment composer draft so switching tabs or collapsing Now Playing
/// preserves unsent text while clearing automatically on track switch.
final nowPlayingCommentDraftProvider = StateProvider<String>((ref) {
  ref.listen<String?>(
    playbackProvider.select((p) => p.currentTrack?.id),
    (prev, next) {
      if (prev != next) {
        ref.controller.state = '';
      }
    },
  );
  return '';
});

final nowPlayingCommentsProvider =
    StateNotifierProvider<NowPlayingCommentsController, CommentsUiState>((ref) {
      final ctrl = NowPlayingCommentsController(
        readIsSignedIn: () =>
            ref.read(libraryControllerProvider).snapshot.accountIdentity.isSignedIn,
        readAccountName: () {
          final id = ref
              .read(libraryControllerProvider)
              .snapshot
              .accountIdentity;
          return id.displayName ?? id.handle ?? 'Account Listener';
        },
      );
      ref.listen<String?>(
        playbackProvider.select((p) => p.currentTrack?.id),
        (_, trackId) => ctrl.bindTrack(trackId),
        fireImmediately: true,
      );
      ref.listen<bool>(
        libraryControllerProvider.select(
          (s) => s.snapshot.accountIdentity.isSignedIn,
        ),
        (prev, next) {
          if (prev == false && next == true) {
            ctrl.dismissBanner();
          }
        },
      );
      return ctrl;
    });
