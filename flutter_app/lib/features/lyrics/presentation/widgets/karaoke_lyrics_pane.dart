import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../domain/entities/lyrics_document.dart';
import '../controllers/lyrics_controller.dart';

/// Timed Lyrics / Karaoke pane (`MIGRATION_PLAN.md` §2.5, §7.5, §12).
///
/// Architecture guarantees:
/// - **Single audio clock**: subscribes exclusively to `playbackPositionProvider`
///   inside `_KaraokeLinesViewport` (zero second timer, zero duplicate clock).
///   List-level rebuilds fire ONLY when `activeLineIndex` changes; intra-line
///   10 Hz word sweep ticks rebuild strictly the single active line widget.
/// - **Word-by-word karaoke sweep** for Enhanced-LRC (`<mm:ss.xx>`) and clean
///   line-level highlight for standard `[mm:ss.xx]` LRC.
/// - **Manual scroll detachment**: scrolling manually pauses auto-follow and
///   reveals a floating Liquid Glass `"Back to current line"` pill without
///   fighting the listener's gesture.
/// - **Per-track timing nudger** (`-0.1s` / reset / `+0.1s`) + tap-line-to-seek.
/// - **Honest missing/unsynced states**: never fabricates placeholder lyrics.
class KaraokeLyricsPane extends ConsumerWidget {
  const KaraokeLyricsPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final trackId = ref.watch(
      playbackProvider.select((p) => p.currentTrack?.id),
    );
    final doc = ref.watch(activeLyricsDocumentProvider);
    final offsetMs = ref.watch(
      lyricsOffsetProvider.select(
        (map) => trackId == null ? 0 : (map[trackId] ?? 0),
      ),
    );

    if (trackId == null) {
      return const _KaraokeEmptyMessage(
        key: Key('karaoke-no-track-state'),
        icon: VynIconId.micVocal,
        title: 'No track playing',
        subtitle: 'Start a track from Home to follow live synced lyrics.',
      );
    }

    if (doc == null || !doc.isUsable) {
      return const _KaraokeEmptyMessage(
        key: Key('karaoke-empty-state'),
        icon: VynIconId.micVocal,
        title: 'No lyrics available',
        subtitle:
            'This local studio track does not include embedded LRC lyrics.',
      );
    }

    return Column(
      key: const Key('karaoke-lyrics-pane'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _KaraokeHeaderBar(
          trackId: trackId,
          syncKind: doc.syncKind,
          offsetMs: offsetMs,
        ),
        SizedBox(height: theme.spacing.xs),
        Expanded(
          child: _KaraokeLinesViewport(
            document: doc,
            offsetMs: offsetMs,
          ),
        ),
      ],
    );
  }
}

class _KaraokeHeaderBar extends ConsumerWidget {
  const _KaraokeHeaderBar({
    required this.trackId,
    required this.syncKind,
    required this.offsetMs,
  });

  final String trackId;
  final LyricsSyncKind syncKind;
  final int offsetMs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final isSynced = syncKind != LyricsSyncKind.unsynced;
    final badgeLabel = switch (syncKind) {
      LyricsSyncKind.word => 'Word-synced Karaoke',
      LyricsSyncKind.line => 'Line-synced Lyrics',
      LyricsSyncKind.unsynced => 'Unsynced Lyrics',
    };
    final offsetSec = offsetMs / 1000.0;
    final offsetLabel = offsetMs == 0
        ? 'Sync 0.0s'
        : 'Sync ${offsetSec > 0 ? '+' : ''}${offsetSec.toStringAsFixed(1)}s';

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            VynIcon.id(
              VynIconId.micVocal,
              variant: isSynced
                  ? VynIconVariant.selected
                  : VynIconVariant.outline,
              size: 16.0,
              color: isSynced
                  ? theme.colors.accent
                  : theme.colors.textSecondary,
              excludeFromSemantics: true,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                badgeLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.caption.copyWith(
                  color: isSynced
                      ? theme.colors.accent
                      : theme.colors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        if (isSynced)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              _OffsetChipButton(
                key: const Key('karaoke-offset-minus'),
                label: '-0.1s',
                semanticLabel: 'Shift lyrics 0.1 seconds earlier',
                onPressed: () =>
                    ref.read(lyricsOffsetProvider.notifier).nudge(trackId, -100),
              ),
              _OffsetChipButton(
                key: const Key('karaoke-offset-reset'),
                label: offsetLabel,
                semanticLabel: 'Reset lyrics sync offset ($offsetLabel)',
                active: offsetMs != 0,
                onPressed: () =>
                    ref.read(lyricsOffsetProvider.notifier).reset(trackId),
              ),
              _OffsetChipButton(
                key: const Key('karaoke-offset-plus'),
                label: '+0.1s',
                semanticLabel: 'Shift lyrics 0.1 seconds later',
                onPressed: () =>
                    ref.read(lyricsOffsetProvider.notifier).nudge(trackId, 100),
              ),
            ],
          ),
      ],
    );
  }
}

class _OffsetChipButton extends StatelessWidget {
  const _OffsetChipButton({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.onPressed,
    this.active = false,
  });

  final String label;
  final String semanticLabel;
  final VoidCallback onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return VynPressable(
      semanticLabel: semanticLabel,
      borderRadius: 999.0,
      onPressed: onPressed,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: active
              ? theme.colors.accent.withValues(alpha: 0.18)
              : theme.colors.surfaceElevated,
          borderRadius: BorderRadius.circular(999.0),
          border: Border.all(
            color: active ? theme.colors.accent : theme.colors.divider,
            width: theme.highContrast ? 1.5 : 1.0,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: theme.typography.timestamp.copyWith(
              color: active ? theme.colors.accent : theme.colors.textPrimary,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _KaraokeLinesViewport extends ConsumerStatefulWidget {
  const _KaraokeLinesViewport({
    required this.document,
    required this.offsetMs,
  });

  final LyricsDocumentEntity document;
  final int offsetMs;

  @override
  ConsumerState<_KaraokeLinesViewport> createState() =>
      _KaraokeLinesViewportState();
}

class _KaraokeLinesViewportState extends ConsumerState<_KaraokeLinesViewport> {
  final ScrollController _scrollController = ScrollController();
  List<GlobalKey> _lineKeys = const [];
  bool _manualScroll = false;
  int? _lastFollowedLine;

  @override
  void initState() {
    super.initState();
    _rebuildKeys();
  }

  @override
  void didUpdateWidget(covariant _KaraokeLinesViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document.trackId != widget.document.trackId ||
        oldWidget.document.lines.length != widget.document.lines.length) {
      _rebuildKeys();
      _manualScroll = false;
      _lastFollowedLine = null;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    }
  }

  void _rebuildKeys() {
    _lineKeys = List<GlobalKey>.generate(
      widget.document.lines.length,
      (_) => GlobalKey(),
      growable: false,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToLine(int lineIndex) {
    if (lineIndex < 0 || lineIndex >= _lineKeys.length) return;
    final lineContext = _lineKeys[lineIndex].currentContext;
    if (lineContext == null || !mounted) return;
    final dur = VynMotion.resolveDuration(
      context,
      VynMotionTokens.contentCrossfade,
    );
    unawaited(
      Scrollable.ensureVisible(
        lineContext,
        alignment: 0.35,
        duration: dur,
        curve: VynCurves.standard,
      ),
    );
  }

  void _backToCurrentLine(int? activeLineIndex) {
    if (_manualScroll) {
      setState(() => _manualScroll = false);
    }
    if (activeLineIndex != null) {
      _lastFollowedLine = activeLineIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToLine(activeLineIndex);
      });
    }
  }

  void _seekToLine(int lineIndex, LyricsLineEntity line) {
    if (!widget.document.isSynced) return;
    final durationMs = ref.read(playbackPositionProvider).durationMs;
    final rawTarget = line.startMs + widget.offsetMs;
    final targetMs = durationMs > 0
        ? rawTarget.clamp(0, durationMs)
        : (rawTarget < 0 ? 0 : rawTarget);
    if (_manualScroll) {
      setState(() => _manualScroll = false);
    }
    // Re-center even when tapping the already-active line after manual scrolling.
    _lastFollowedLine = lineIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_manualScroll) _scrollToLine(lineIndex);
    });
    unawaited(ref.read(playbackActionsProvider.notifier).seekTo(targetMs));
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    // Select ONLY `activeLineIndex` at the list level so intra-line 10 Hz word
    // ticks do NOT rebuild all N inactive lyric rows.
    final activeLineIndex = ref.watch(
      playbackPositionProvider.select(
        (pos) => widget.document
            .cursorAt(pos.positionMs, offsetMs: widget.offsetMs)
            ?.lineIndex,
      ),
    );

    if (!_manualScroll &&
        activeLineIndex != null &&
        activeLineIndex != _lastFollowedLine) {
      _lastFollowedLine = activeLineIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_manualScroll) {
          _scrollToLine(activeLineIndex);
        }
      });
    }

    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            final isManualGesture =
                (notification is UserScrollNotification &&
                    notification.direction != ScrollDirection.idle) ||
                (notification is ScrollUpdateNotification &&
                    notification.dragDetails != null);
            if (widget.document.isSynced && isManualGesture && !_manualScroll) {
              setState(() => _manualScroll = true);
            }
            return false;
          },
          child: SingleChildScrollView(
            key: const Key('karaoke-scroll-view'),
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.only(
              top: theme.spacing.sm,
              bottom: _manualScroll ? 76.0 : theme.spacing.xl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < widget.document.lines.length; i++)
                  _KaraokeLineRow(
                    key: _lineKeys[i],
                    lineIndex: i,
                    document: widget.document,
                    offsetMs: widget.offsetMs,
                    line: widget.document.lines[i],
                    isSynced: widget.document.isSynced,
                    isActive: activeLineIndex == i,
                    isPast: activeLineIndex != null && i < activeLineIndex,
                    onTap: widget.document.isSynced
                        ? () => _seekToLine(i, widget.document.lines[i])
                        : null,
                  ),
              ],
            ),
          ),
        ),
        if (_manualScroll && widget.document.isSynced)
          Positioned(
            left: 0,
            right: 0,
            bottom: 8,
            child: Center(
              child: VynPressable(
                key: const Key('karaoke-back-to-current'),
                semanticLabel: 'Back to current line',
                borderRadius: 999.0,
                onPressed: () => _backToCurrentLine(activeLineIndex),
                child: VynGlassSurface(
                  role: VynGlassRole.floatingControl,
                  borderRadius: BorderRadius.circular(999.0),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      VynIcon.id(
                        VynIconId.sparkles,
                        variant: VynIconVariant.selected,
                        size: 16.0,
                        color: theme.colors.accent,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Back to current line',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.songTitle.copyWith(
                            fontSize: 13.5,
                            color: theme.colors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _KaraokeLineRow extends StatelessWidget {
  const _KaraokeLineRow({
    super.key,
    required this.lineIndex,
    required this.document,
    required this.offsetMs,
    required this.line,
    required this.isSynced,
    required this.isActive,
    required this.isPast,
    required this.onTap,
  });

  final int lineIndex;
  final LyricsDocumentEntity document;
  final int offsetMs;
  final LyricsLineEntity line;
  final bool isSynced;
  final bool isActive;
  final bool isPast;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final lineKey = Key('karaoke-line-$lineIndex');

    if (line.instrumental || line.text.trim().isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(
          '• • •',
          key: lineKey,
          style: theme.typography.bodySmall.copyWith(
            color: theme.colors.textSecondary,
          ),
        ),
      );
    }

    final baseStyle = isActive
        ? theme.typography.sectionTitle.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colors.textPrimary,
            height: 1.35,
          )
        : theme.typography.songTitle.copyWith(
            fontSize: 17,
            fontWeight: FontWeight.w500,
            height: 1.4,
            color: isSynced
                ? theme.colors.textPrimary.withValues(
                    alpha: theme.highContrast
                        ? 0.80
                        : (isPast ? 0.44 : 0.60),
                  )
                : theme.colors.textPrimary,
          );

    final Widget lineBody = isActive && line.words.isNotEmpty
        ? _ActiveWordSyncedLineContent(
            document: document,
            offsetMs: offsetMs,
            line: line,
            baseStyle: baseStyle,
          )
        : Text(
            line.text,
            style: isActive
                ? baseStyle.copyWith(color: theme.colors.accent)
                : baseStyle,
          );

    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        color: isActive
            ? theme.colors.accent.withValues(
                alpha: theme.highContrast ? 0.16 : 0.10,
              )
            : const Color(0x00000000),
        borderRadius: BorderRadius.circular(14),
        border: isActive && theme.highContrast
            ? Border.all(color: theme.colors.accent, width: 1.5)
            : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: lineBody,
      ),
    );

    if (onTap == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: KeyedSubtree(key: lineKey, child: decorated),
      );
    }

    // Single authoritative Semantics node via VynPressable (`selected: isActive`)
    // with inner text excluded so TalkBack/VoiceOver never double-announces or
    // reports conflicting `selected: false`.
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: VynPressable(
        key: lineKey,
        selected: isActive,
        semanticLabel: isActive
            ? 'Current lyric line: ${line.text}'
            : '${line.text}, seek to line',
        borderRadius: 14.0,
        onPressed: onTap,
        child: ExcludeSemantics(child: decorated),
      ),
    );
  }
}

/// Strictly isolated 10 Hz subscriber for the single active Enhanced-LRC line.
class _ActiveWordSyncedLineContent extends ConsumerWidget {
  const _ActiveWordSyncedLineContent({
    required this.document,
    required this.offsetMs,
    required this.line,
    required this.baseStyle,
  });

  final LyricsDocumentEntity document;
  final int offsetMs;
  final LyricsLineEntity line;
  final TextStyle baseStyle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final pos = ref.watch(playbackPositionProvider);
    final cursor = document.cursorAt(pos.positionMs, offsetMs: offsetMs);
    final activeWordIndex = cursor?.wordIndex;
    final wordProgress = cursor?.progress ?? 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(
            children: [
              for (var w = 0; w < line.words.length; w++)
                _buildWordSpan(
                  theme: theme,
                  word: line.words[w],
                  wordIndex: w,
                  activeWordIndex: activeWordIndex,
                ),
            ],
          ),
        ),
        if (activeWordIndex != null && line.words.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: _KaraokeWordProgressBar(
              wordIndex: activeWordIndex,
              wordCount: line.words.length,
              wordProgress: wordProgress,
            ),
          ),
      ],
    );
  }

  TextSpan _buildWordSpan({
    required VynThemeData theme,
    required LyricsWordEntity word,
    required int wordIndex,
    required int? activeWordIndex,
  }) {
    final isPastWord = activeWordIndex != null && wordIndex < activeWordIndex;
    final isCurrentWord =
        activeWordIndex != null && wordIndex == activeWordIndex;

    if (isCurrentWord) {
      return TextSpan(
        text: word.text,
        style: baseStyle.copyWith(
          color: theme.colors.accent,
          fontWeight: FontWeight.w800,
          decoration: theme.highContrast
              ? TextDecoration.underline
              : TextDecoration.none,
          decorationColor: theme.colors.accent,
        ),
      );
    }
    if (isPastWord) {
      return TextSpan(
        text: word.text,
        style: baseStyle.copyWith(
          color: theme.colors.textPrimary,
          fontWeight: FontWeight.w700,
        ),
      );
    }
    return TextSpan(
      text: word.text,
      style: baseStyle.copyWith(
        color: theme.colors.textPrimary.withValues(
          alpha: theme.highContrast ? 0.72 : 0.48,
        ),
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

/// Subtle single-clock sweep bar under the active word-synced line.
class _KaraokeWordProgressBar extends StatelessWidget {
  const _KaraokeWordProgressBar({
    required this.wordIndex,
    required this.wordCount,
    required this.wordProgress,
  });

  final int wordIndex;
  final int wordCount;
  final double wordProgress;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final totalFraction = wordCount <= 0
        ? 0.0
        : ((wordIndex + wordProgress.clamp(0.0, 1.0)) / wordCount).clamp(
            0.0,
            1.0,
          );
    return SizedBox(
      height: 2.5,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 0.0;
          return ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: Stack(
              children: [
                ColoredBox(
                  color: theme.colors.textPrimary.withValues(alpha: 0.12),
                  child: const SizedBox.expand(),
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ColoredBox(
                    color: theme.colors.accent,
                    child: SizedBox(
                      width: w * totalFraction,
                      height: 2.5,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _KaraokeEmptyMessage extends StatelessWidget {
  const _KaraokeEmptyMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final VynIconId icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(theme.spacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            VynIcon.id(
              icon,
              size: 28.0,
              color: theme.colors.textSecondary,
              excludeFromSemantics: true,
            ),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.typography.sectionTitle.copyWith(fontSize: 18),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: theme.typography.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
