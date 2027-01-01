import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/design_system.dart';
import '../../domain/entities/collaborate_entities.dart';
import '../providers/collaborate_providers.dart';

/// Entitlement-gated `Dialog::Collaborate` (`FEATURE_PARITY.md` `Dialog::Collaborate`,
/// `Action::Collaborate`).
///
/// - Never fabricates collaboration invite links when `denied`, `unconfigured`,
///   or `unavailable`.
/// - Zero `playbackPositionProvider` subscription.
/// - Close button always tappable (`>= 44pt/48dp`), `ExcludeSemantics` on every
///   `VynPressable` with `semanticLabel`.
class VynCollaborateDialog extends ConsumerStatefulWidget {
  const VynCollaborateDialog({
    super.key,
    required this.playlistId,
    required this.playlistTitle,
    required this.onClose,
  });

  final String playlistId;
  final String playlistTitle;
  final VoidCallback onClose;

  @override
  ConsumerState<VynCollaborateDialog> createState() =>
      _VynCollaborateDialogState();
}

class _VynCollaborateDialogState extends ConsumerState<VynCollaborateDialog> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref
            .read(collaborateControllerProvider.notifier)
            .openForPlaylist(
              playlistId: widget.playlistId,
              playlistTitle: widget.playlistTitle,
            ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(collaborateControllerProvider);
    final controller = ref.read(collaborateControllerProvider.notifier);
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final invite = state.invite;

    return VynGlassSurface(
      key: const Key('dialog-collaborate'),
      role: VynGlassRole.sheet,
      padding: const EdgeInsets.all(16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          Row(
            children: [
              VynIcon.id(
                VynIconId.users,
                size: 20,
                color: colors.accent,
                excludeFromSemantics: true,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Collaborate: ${widget.playlistTitle}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.sectionTitle,
                ),
              ),
              VynPressable(
                key: const Key('collaborate-close-btn'),
                semanticLabel: 'Close collaborate dialog',
                borderRadius: 999,
                onPressed: widget.onClose,
                child: ExcludeSemantics(
                  child: VynIcon.id(
                    VynIconId.x,
                    size: 18,
                    color: colors.textPrimary,
                    excludeFromSemantics: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (state.errorMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                state.errorMessage!,
                key: const Key('collaborate-error-text'),
                style: theme.typography.bodySmall.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
          if (state.entitlement != CollaborateEntitlementStatus.authorized)
            DecoratedBox(
              key: const Key('collaborate-entitlement-gate'),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.divider),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  switch (state.entitlement) {
                    CollaborateEntitlementStatus.denied =>
                      'You do not have permission to manage collaborators on this playlist.',
                    CollaborateEntitlementStatus.unavailable =>
                      'Collaboration service is currently unavailable.',
                    _ =>
                      'Playlist collaboration requires an authorized account endpoint.',
                  },
                  style: theme.typography.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
            )
          else if (invite == null)
            VynPressable(
              key: const Key('collaborate-create-invite-btn'),
              semanticLabel: 'Create collaboration invite link',
              borderRadius: 999,
              onPressed: state.isLoading
                  ? null
                  : () => unawaited(
                      controller.createInvite(
                        playlistId: widget.playlistId,
                        playlistTitle: widget.playlistTitle,
                      ),
                    ),
              child: ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceElevated,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: theme.highContrast
                          ? colors.textPrimary
                          : colors.accent,
                      width: 1.5,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Text(
                      state.isLoading
                          ? 'Creating invite…'
                          : 'Create invite link',
                      textAlign: TextAlign.center,
                      style: theme.typography.bodySmall.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DecoratedBox(
                  key: const Key('collaborate-invite-box'),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.divider),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${invite.collaboratorCount} collaborator(s) · ${invite.allowEdits ? 'Can edit' : 'View only'}',
                          style: theme.typography.caption.copyWith(
                            color: colors.textSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (invite.inviteUrl != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            invite.inviteUrl!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.bodySmall.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                VynPressable(
                  key: const Key('collaborate-revoke-btn'),
                  semanticLabel: 'Revoke collaboration invite',
                  borderRadius: 999,
                  onPressed: () =>
                      unawaited(controller.revokeInvite(widget.playlistId)),
                  child: ExcludeSemantics(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.surfaceElevated,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: colors.error, width: 1.5),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Text(
                          'Revoke invite',
                          textAlign: TextAlign.center,
                          style: theme.typography.bodySmall.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
