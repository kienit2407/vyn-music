import 'package:flutter/widgets.dart';

import '../../features/player/domain/entities/playback_state.dart';
import '../glass/vyn_glass_surface.dart';
import '../icons/vyn_icon.dart';
import '../icons/vyn_icon_id.dart';
import '../motion/vyn_haptics.dart';
import '../motion/vyn_pressable.dart';
import '../theme/vyn_theme_data.dart';

/// Swipe-right-to-Play-Next wrapper for track rows (`aeri-mobile Gestures.kt`).
/// Distinguishes horizontal swipes cleanly from vertical list scrolling.
class VynSwipePlayNextTile extends StatefulWidget {
  const VynSwipePlayNextTile({
    super.key,
    required this.child,
    required this.onPlayNext,
    this.onLongPress,
  });

  final Widget child;
  final VoidCallback onPlayNext;
  final VoidCallback? onLongPress;

  @override
  State<VynSwipePlayNextTile> createState() => _VynSwipePlayNextTileState();
}

class _VynSwipePlayNextTileState extends State<VynSwipePlayNextTile> {
  double _dragDx = 0.0;
  bool _triggered = false;

  static const double _triggerThreshold = 64.0;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              VynHaptics.medium();
              widget.onLongPress!();
            },
      onHorizontalDragUpdate: (details) {
        final next = (_dragDx + details.delta.dx).clamp(0.0, 96.0);
        if (!_triggered && next >= _triggerThreshold) {
          _triggered = true;
          VynHaptics.selection();
        }
        setState(() => _dragDx = next);
      },
      onHorizontalDragEnd: (_) {
        if (_triggered) {
          widget.onPlayNext();
        }
        setState(() {
          _dragDx = 0.0;
          _triggered = false;
        });
      },
      onHorizontalDragCancel: () {
        setState(() {
          _dragDx = 0.0;
          _triggered = false;
        });
      },
      child: Stack(
        alignment: AlignmentDirectional.centerStart,
        children: <Widget>[
          if (_dragDx > 4.0)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colors.accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: <Widget>[
                      VynIcon.id(
                        VynIconId.listPlus,
                        size: 18,
                        color: theme.colors.accent,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Play next',
                        style: theme.typography.caption.copyWith(
                          color: theme.colors.accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(_dragDx, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

/// Liquid Glass Quick Action Sheet opened via long-press on any track row
/// (Play Next, Add to Queue, Add to Playlist, Download, View Artist, Share).
class VynTrackQuickActionSheet extends StatelessWidget {
  const VynTrackQuickActionSheet({
    super.key,
    required this.track,
    required this.onClose,
    this.onPlayNext,
    this.onAddToQueue,
    this.onAddToPlaylist,
    this.onDownload,
    this.onOpenArtist,
    this.onShare,
  });

  final TrackEntity track;
  final VoidCallback onClose;
  final VoidCallback? onPlayNext;
  final VoidCallback? onAddToQueue;
  final VoidCallback? onAddToPlaylist;
  final VoidCallback? onDownload;
  final VoidCallback? onOpenArtist;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final actions = <(String, VynIconId, VoidCallback?)>[
      ('Play next', VynIconId.listPlus, onPlayNext),
      ('Add to Up Next queue', VynIconId.listMusic, onAddToQueue),
      ('Add to playlist', VynIconId.library, onAddToPlaylist),
      ('Download offline', VynIconId.download, onDownload),
      ('Go to artist', VynIconId.user, onOpenArtist),
      ('Share track', VynIconId.upload, onShare),
    ];

    return VynGlassSurface(
      key: const Key('vyn-track-quick-action-sheet'),
      role: VynGlassRole.sheet,
      padding: const EdgeInsets.all(16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        track.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.songTitle,
                      ),
                      if (track.artistLine.isNotEmpty)
                        Text(
                          track.artistLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.artist,
                        ),
                    ],
                  ),
                ),
                VynPressable(
                  key: const Key('quick-sheet-close'),
                  semanticLabel: 'Close track actions',
                  borderRadius: 999,
                  onPressed: onClose,
                  child: VynIcon.id(
                    VynIconId.x,
                    size: 20,
                    color: theme.colors.textPrimary,
                    excludeFromSemantics: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final (label, icon, cb) in actions)
              if (cb != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: VynPressable(
                    key: Key('quick-action-${label.toLowerCase().replaceAll(' ', '-')}'),
                    semanticLabel: label,
                    borderRadius: 12,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    onPressed: () {
                      VynHaptics.selection();
                      cb();
                      onClose();
                    },
                    child: Row(
                      children: <Widget>[
                        VynIcon.id(
                          icon,
                          size: 20,
                          color: theme.colors.textPrimary,
                          excludeFromSemantics: true,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(label, style: theme.typography.body),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
