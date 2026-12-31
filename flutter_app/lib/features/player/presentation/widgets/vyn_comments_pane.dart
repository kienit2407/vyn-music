import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/design_system.dart';
import '../controllers/now_playing_social_controller.dart';

/// Now Playing `Comments` pane (`NpTab::Comments`, `FEATURE_PARITY.md`).
///
/// - Reading, expandable replies, pagination (`Load more comments`), and
///   account-gated likes/posting with explicit, honest signed-out error banners.
/// - Zero `playbackPositionProvider` coupling (0 rebuilds under 10 Hz ticks).
class VynCommentsPane extends ConsumerStatefulWidget {
  const VynCommentsPane({super.key});

  @override
  ConsumerState<VynCommentsPane> createState() => _VynCommentsPaneState();
}

class _VynCommentsPaneState extends ConsumerState<VynCommentsPane> {
  late final TextEditingController _composerController;
  final FocusNode _composerFocus = FocusNode();
  final GlobalKey<EditableTextState> _composerKey =
      GlobalKey<EditableTextState>();

  @override
  void initState() {
    super.initState();
    _composerController = TextEditingController(
      text: ref.read(nowPlayingCommentDraftProvider),
    );
  }

  @override
  void dispose() {
    _composerController.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  void _syncDraft(String value) {
    if (ref.read(nowPlayingCommentDraftProvider) != value) {
      ref.read(nowPlayingCommentDraftProvider.notifier).state = value;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(
      nowPlayingCommentsProvider.select((s) => s.trackId),
      (prev, next) {
        if (prev != next) {
          _composerController.clear();
          _syncDraft('');
        }
      },
    );
    final cState = ref.watch(nowPlayingCommentsProvider);
    final controller = ref.read(nowPlayingCommentsProvider.notifier);
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final minTarget = VynTouchTarget.minForContext(context);
    final placeholderColor = VynContrastUtils.ensureContrast(
      colors.textSecondary,
      colors.surface,
      minRatio: theme.highContrast ? 7.0 : 4.5,
    );

    if (cState.trackId == null) {
      return Center(
        key: const Key('comments-no-track-state'),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            'Play a track to read listener comments.',
            textAlign: TextAlign.center,
            style: theme.typography.bodySmall,
          ),
        ),
      );
    }

    return KeyedSubtree(
      key: const Key('comments-scroll-view'),
      child: SingleChildScrollView(
        key: PageStorageKey<String>('comments-scroll-storage-${cState.trackId}'),
        physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (cState.accountErrorMessage != null) ...[
            DecoratedBox(
              key: const Key('comments-account-error'),
              decoration: BoxDecoration(
                color: colors.surfaceElevated,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: colors.error,
                  width: theme.highContrast ? 1.5 : 1.0,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        cState.accountErrorMessage!,
                        style: theme.typography.caption.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    VynPressable(
                      semanticLabel: 'Dismiss comment account error',
                      borderRadius: 999,
                      onPressed: controller.dismissBanner,
                      child: VynIcon.id(
                        VynIconId.x,
                        size: 15,
                        color: colors.textPrimary,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (cState.noticeMessage != null) ...[
            DecoratedBox(
              key: const Key('comments-notice-banner'),
              decoration: BoxDecoration(
                color: colors.surfaceElevated,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: theme.highContrast ? colors.textPrimary : colors.accent,
                  width: theme.highContrast ? 1.5 : 1.0,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        cState.noticeMessage!,
                        style: theme.typography.caption.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    VynPressable(
                      semanticLabel: 'Dismiss comment notice',
                      borderRadius: 999,
                      onPressed: controller.dismissBanner,
                      child: VynIcon.id(
                        VynIconId.x,
                        size: 15,
                        color: colors.textPrimary,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],

          // Composer row (requires signed-in Account to post).
          Semantics(
            textField: true,
            label: 'Write a comment',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                _composerFocus.requestFocus();
                _composerKey.currentState?.requestKeyboard();
              },
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: minTarget),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: colors.divider,
                      width: theme.highContrast ? 1.5 : 1.0,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _composerController,
                      builder: (context, val, _) => Stack(
                        alignment: AlignmentDirectional.topStart,
                        children: [
                          if (val.text.isEmpty)
                            ExcludeSemantics(
                              child: IgnorePointer(
                                child: Text(
                                  'Add a comment (requires signed-in Account)...',
                                  style: theme.typography.bodySmall.copyWith(
                                    color: placeholderColor,
                                  ),
                                ),
                              ),
                            ),
                          KeyedSubtree(
                            key: const Key('comments-composer-input'),
                            child: EditableText(
                              key: _composerKey,
                              controller: _composerController,
                              focusNode: _composerFocus,
                              style: theme.typography.bodySmall.copyWith(
                                color: colors.textPrimary,
                              ),
                              cursorColor: VynContrastUtils.ensureContrast(
                                colors.accent,
                                colors.surface,
                                minRatio: theme.highContrast ? 7.0 : 4.5,
                              ),
                              backgroundCursorColor: colors.divider,
                              maxLines: 3,
                              textInputAction: TextInputAction.send,
                              onChanged: _syncDraft,
                              onSubmitted: (text) {
                                if (controller.postComment(text)) {
                                  _composerController.clear();
                                  _syncDraft('');
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: _CommentPill(
              key: const Key('comments-post-btn'),
              label: 'Post comment',
              emphasized: true,
              onPressed: () {
                if (controller.postComment(_composerController.text)) {
                  _composerController.clear();
                  _syncDraft('');
                }
              },
            ),
          ),
          const SizedBox(height: 10),

          for (final comment in cState.comments) ...[
            DecoratedBox(
              key: Key('comment-row-${comment.id}'),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: colors.divider,
                  width: theme.highContrast ? 1.5 : 1.0,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${comment.authorName} · ${comment.publishedLabel}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.caption.copyWith(
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      comment.body,
                      style: theme.typography.bodySmall.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _CommentPill(
                          key: Key('comment-like-${comment.id}'),
                          label: comment.isLiked
                              ? 'Liked (${comment.likeCount})'
                              : 'Like (${comment.likeCount})',
                          icon: VynIconId.heart,
                          selected: comment.isLiked,
                          emphasized: comment.isLiked,
                          onPressed: () =>
                              controller.toggleLikeComment(comment.id),
                        ),
                        if (comment.replies.isNotEmpty)
                          _CommentPill(
                            key: Key('comment-replies-toggle-${comment.id}'),
                            label: cState.expandedReplyIds.contains(comment.id)
                                ? 'Hide replies (${comment.replies.length})'
                                : 'View replies (${comment.replies.length})',
                            selected: cState.expandedReplyIds.contains(
                              comment.id,
                            ),
                            onPressed: () =>
                                controller.toggleReplies(comment.id),
                          ),
                      ],
                    ),
                    if (cState.expandedReplyIds.contains(comment.id) &&
                        comment.replies.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      for (final reply in comment.replies) ...[
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                            start: 12,
                            top: 4,
                          ),
                          child: DecoratedBox(
                            key: Key('comment-reply-${reply.id}'),
                            decoration: BoxDecoration(
                              color: colors.surfaceElevated,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: colors.divider,
                                width: theme.highContrast ? 1.5 : 1.0,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${reply.authorName} · ${reply.publishedLabel}',
                                    style: theme.typography.caption.copyWith(
                                      color: colors.textSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    reply.body,
                                    style: theme.typography.caption.copyWith(
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],

          if (cState.hasMore)
            Center(
              child: _CommentPill(
                key: const Key('comments-load-more-btn'),
                label: 'Load more comments',
                emphasized: true,
                onPressed: controller.loadNextPage,
              ),
            ),
        ],
      ),
      ),
    );
  }
}

class _CommentPill extends StatelessWidget {
  const _CommentPill({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.selected = false,
    this.emphasized = false,
  });

  final String label;
  final VoidCallback onPressed;
  final VynIconId? icon;
  final bool selected;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final bg = emphasized ? colors.surfaceElevated : colors.surface;
    final ink = VynContrastUtils.ensureContrast(
      colors.textPrimary,
      bg,
      minRatio: theme.highContrast ? 7.0 : 4.5,
    );
    return VynPressable(
      semanticLabel: label,
      selected: selected,
      borderRadius: 999,
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: emphasized
                  ? (theme.highContrast ? colors.textPrimary : colors.accent)
                  : colors.divider,
              width: (emphasized || theme.highContrast) ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  VynIcon.id(
                    icon!,
                    variant: selected
                        ? VynIconVariant.selected
                        : VynIconVariant.outline,
                    size: 14,
                    color: selected
                        ? VynContrastUtils.ensureContrast(
                            colors.accent,
                            bg,
                            minRatio: theme.highContrast ? 7.0 : 4.5,
                          )
                        : ink,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.caption.copyWith(
                      color: ink,
                      fontWeight: emphasized
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
