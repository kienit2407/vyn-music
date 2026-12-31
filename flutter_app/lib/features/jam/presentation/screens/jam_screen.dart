import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../domain/entities/jam_entities.dart';
import '../controllers/jam_controller.dart';
import '../providers/jam_providers.dart';

/// Jam screen (`Page::Jam`, `/jam`, `vyn://jam`) (`MIGRATION_PLAN.md` §9, §12
/// Phase 12; `FEATURE_PARITY.md` `Page::Jam`).
///
/// - Strictly gated by entitlement/service: clearly renders `denied`,
///   `unconfigured`, and `unavailable` states without using any unapproved
///   upstream server/key or fabricating rooms.
/// - Dispatches playback through the single `playbackActionsProvider` owner.
/// - Zero `playbackPositionProvider` subscription (0 rebuilds under 10 Hz ticks).
/// - Responsive down to `320×568 @ 2.0x` + High Contrast + long Vietnamese +
///   RTL + Reduce Motion + foldable vertical hinge.
class JamScreen extends ConsumerStatefulWidget {
  const JamScreen({
    super.key,
    required this.onBack,
  });

  final VoidCallback onBack;

  @override
  ConsumerState<JamScreen> createState() => _JamScreenState();
}

class _JamScreenState extends ConsumerState<JamScreen> {
  final TextEditingController _roomCodeController = TextEditingController();
  final FocusNode _roomCodeFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(jamControllerProvider.notifier).refreshEntitlement());
    });
  }

  @override
  void dispose() {
    _roomCodeController.dispose();
    _roomCodeFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(jamControllerProvider);
    final controller = ref.read(jamControllerProvider.notifier);
    final parentTheme = VynTheme.of(context);
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('screen-jam'),
      color: parentTheme.colors.background,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hinge = VynHingeGeometry.fromContext(
              context,
              constraints,
              containerOrigin: safeOrigin,
            );
            final layout = hinge.layoutClass;
            final theme = parentTheme.withTabletMetrics(layout.isTablet);
            final hPad = layout.horizontalPadding;

            return VynTheme(
              data: theme,
              child: DefaultTextStyle(
                style: theme.typography.body,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        hPad,
                        8,
                        hPad,
                        8,
                      ),
                      child: Row(
                        children: [
                          VynPressable(
                            key: const Key('jam-back-btn'),
                            semanticLabel: 'Close Jam session',
                            borderRadius: 999,
                            onPressed: widget.onBack,
                            child: ExcludeSemantics(
                              child: VynIcon.id(
                                VynIconId.x,
                                size: 20,
                                color: theme.colors.textPrimary,
                                excludeFromSemantics: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          VynIcon.id(
                            VynIconId.users,
                            size: 20,
                            color: theme.colors.accent,
                            excludeFromSemantics: true,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Jam',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.sectionTitle,
                            ),
                          ),
                          if (state.activeRoom != null)
                            VynPressable(
                              key: const Key('jam-leave-btn'),
                              semanticLabel: 'Leave Jam room',
                              borderRadius: 999,
                              onPressed: () =>
                                  unawaited(controller.leaveRoom()),
                              child: ExcludeSemantics(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: theme.colors.surfaceElevated,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: theme.colors.error,
                                      width: theme.highContrast ? 1.5 : 1.0,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    child: Text(
                                      'Leave',
                                      style: theme.typography.caption.copyWith(
                                        color: theme.colors.textPrimary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _buildBody(
                        context,
                        theme: theme,
                        hinge: hinge,
                        hPad: hPad,
                        state: state,
                        controller: controller,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required VynThemeData theme,
    required VynHingeGeometry hinge,
    required double hPad,
    required JamUiState state,
    required JamController controller,
  }) {
    final useVerticalHingeSplit =
        hinge.hasVerticalSplit &&
        hinge.leftPaneWidth >= 200.0 &&
        hinge.rightPaneWidth >= 200.0;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final controlsPane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 12),
      child: _buildSessionControls(theme, state, controller),
    );

    final roomPane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 24),
      child: _buildRoomContent(theme, state, controller),
    );

    if (useVerticalHingeSplit) {
      final startPane = SingleChildScrollView(child: controlsPane);
      final endPane = SingleChildScrollView(child: roomPane);
      final physicalLeft = isRtl ? endPane : startPane;
      final physicalRight = isRtl ? startPane : endPane;

      return Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
          SizedBox(
            key: const Key('jam-hinge-spacer'),
            width: hinge.hingeWidth,
          ),
          SizedBox(width: hinge.rightPaneWidth, child: physicalRight),
        ],
      );
    }

    return SingleChildScrollView(
      key: const Key('jam-scroll-view'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [controlsPane, roomPane],
      ),
    );
  }

  Widget _buildSessionControls(
    VynThemeData theme,
    JamUiState state,
    JamController controller,
  ) {
    final colors = theme.colors;
    final room = state.activeRoom;
    final isGated =
        state.phase == JamSessionPhase.denied ||
        state.phase == JamSessionPhase.unconfigured ||
        state.phase == JamSessionPhase.unavailable;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.errorMessage != null) ...[
          DecoratedBox(
            key: const Key('jam-error-banner'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: colors.error,
                width: theme.highContrast ? 1.5 : 1.0,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                state.errorMessage!,
                style: theme.typography.bodySmall.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ] else if (state.statusMessage != null) ...[
          DecoratedBox(
            key: const Key('jam-status-banner'),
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
              child: Text(
                state.statusMessage!,
                style: theme.typography.bodySmall.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],

        if (isGated)
          DecoratedBox(
            key: const Key('jam-entitlement-gate'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: colors.divider,
                width: theme.highContrast ? 1.5 : 1.0,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _gateTitle(state.phase),
                    style: theme.typography.songTitle,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _gateDescription(state.phase),
                    style: theme.typography.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _JamPillButton(
                    key: const Key('jam-recheck-entitlement-btn'),
                    icon: VynIconId.check,
                    label: 'Check service status',
                    onPressed: () =>
                        unawaited(controller.refreshEntitlement()),
                  ),
                ],
              ),
            ),
          )
        else if (room == null)
          VynGlassSurface(
            role: VynGlassRole.floatingControl,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Listen together',
                  style: theme.typography.songTitle,
                ),
                const SizedBox(height: 4),
                Text(
                  'Start a room or enter an invite code to share the playback queue through your authorized Jam endpoint.',
                  style: theme.typography.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                _JamPillButton(
                  key: const Key('jam-create-room-btn'),
                  icon: VynIconId.users,
                  label: state.phase == JamSessionPhase.creating
                      ? 'Creating room…'
                      : 'Create Jam room',
                  emphasized: true,
                  onPressed: state.phase == JamSessionPhase.creating
                      ? null
                      : () => unawaited(controller.createRoom()),
                ),
                const SizedBox(height: 12),
                DecoratedBox(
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
                    child: EditableText(
                      key: const Key('jam-code-input'),
                      controller: _roomCodeController,
                      focusNode: _roomCodeFocus,
                      style: theme.typography.body.copyWith(
                        color: colors.textPrimary,
                      ),
                      cursorColor: colors.accent,
                      backgroundCursorColor: colors.surfaceElevated,
                      autofocus: false,
                      onSubmitted: (code) => unawaited(
                        controller.joinRoom(roomCode: code),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _JamPillButton(
                  key: const Key('jam-join-room-btn'),
                  icon: VynIconId.check,
                  label: state.phase == JamSessionPhase.joining
                      ? 'Joining…'
                      : 'Join with room code',
                  onPressed: state.phase == JamSessionPhase.joining
                      ? null
                      : () => unawaited(
                          controller.joinRoom(
                            roomCode: _roomCodeController.text,
                          ),
                        ),
                ),
              ],
            ),
          )
        else
          VynGlassSurface(
            key: const Key('jam-active-room-card'),
            role: VynGlassRole.floatingControl,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Room ${room.roomCode}',
                  style: theme.typography.sectionTitle.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Host: ${room.hostName} · ${room.members.length} member(s) · Rev ${room.revision}',
                  style: theme.typography.caption.copyWith(
                    color: colors.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _JamPillButton(
                      key: const Key('jam-toggle-playback-btn'),
                      icon: room.isPlaying ? VynIconId.pause : VynIconId.play,
                      label: room.isPlaying ? 'Pause room' : 'Play room',
                      emphasized: true,
                      onPressed: () {
                        unawaited(controller.togglePlayback());
                        unawaited(
                          ref
                              .read(playbackActionsProvider.notifier)
                              .togglePlayPause(),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildRoomContent(
    VynThemeData theme,
    JamUiState state,
    JamController controller,
  ) {
    final colors = theme.colors;
    final room = state.activeRoom;
    if (room == null) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Members', style: theme.typography.songTitle),
        const SizedBox(height: 6),
        for (final member in room.members) ...[
          DecoratedBox(
            key: Key('jam-member-${member.id}'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.divider),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  VynIcon.id(
                    member.role == JamMemberRole.host
                        ? VynIconId.crown
                        : VynIconId.user,
                    size: 16,
                    color: member.role == JamMemberRole.host
                        ? colors.accent
                        : colors.textPrimary,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      member.displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.bodySmall.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    member.role == JamMemberRole.host ? 'Host' : 'Guest',
                    style: theme.typography.caption.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
        ],
        const SizedBox(height: 10),
        Text('Shared queue', style: theme.typography.songTitle),
        const SizedBox(height: 6),
        if (room.queue.isEmpty)
          Text(
            'Queue is empty. Add songs to listen together.',
            style: theme.typography.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          )
        else
          for (var i = 0; i < room.queue.length; i++) ...[
            DecoratedBox(
              key: Key('jam-queue-item-${room.queue[i].id}'),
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
                      room.queue[i].track.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.songTitle,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${room.queue[i].track.artistLine} · Added by ${room.queue[i].addedByName}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.caption.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _JamPillButton(
                      key: Key('jam-play-queue-${room.queue[i].id}'),
                      icon: VynIconId.play,
                      label: 'Play now',
                      onPressed: () {
                        final tracks = room.queue
                            .map((e) => e.track)
                            .toList(growable: false);
                        unawaited(
                          ref
                              .read(playbackActionsProvider.notifier)
                              .playTrackList(tracks, startIndex: i),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],
      ],
    );
  }

  static String _gateTitle(JamSessionPhase phase) => switch (phase) {
    JamSessionPhase.denied => 'Jam access denied',
    JamSessionPhase.unconfigured => 'Jam service not configured',
    JamSessionPhase.unavailable => 'Jam service unavailable',
    _ => 'Jam unavailable',
  };

  static String _gateDescription(JamSessionPhase phase) => switch (phase) {
    JamSessionPhase.denied =>
      'Your current account or entitlement does not allow Jam sessions. Sign in with an entitled account to host or join rooms.',
    JamSessionPhase.unconfigured =>
      'No authorized Jam endpoint is configured in this build. Vyn never connects to unapproved third-party relay servers.',
    JamSessionPhase.unavailable =>
      'The configured Jam service is temporarily unreachable. Check your connection and try again.',
    _ => 'Jam is currently unavailable.',
  };
}

class _JamPillButton extends StatelessWidget {
  const _JamPillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.emphasized = false,
  });

  final VynIconId icon;
  final String label;
  final VoidCallback? onPressed;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    return VynPressable(
      semanticLabel: label,
      borderRadius: 999,
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceElevated,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: emphasized
                  ? (theme.highContrast ? colors.textPrimary : colors.accent)
                  : colors.divider,
              width: (emphasized || theme.highContrast) ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VynIcon.id(
                  icon,
                  size: 16,
                  color: emphasized ? colors.accent : colors.textPrimary,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.bodySmall.copyWith(
                      color: colors.textPrimary,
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
