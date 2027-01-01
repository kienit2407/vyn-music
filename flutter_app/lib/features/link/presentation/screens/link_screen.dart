import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/design_system.dart';
import '../../domain/entities/link_entities.dart';
import '../controllers/link_controller.dart';
import '../providers/link_providers.dart';

/// Aeri Link screen (`/link`, `vyn://link`) (`MIGRATION_PLAN.md` §9, §12
/// Phase 12; `FEATURE_PARITY.md` Transfer/Link/Jam row).
///
/// - Supports pairing code generation/entry, cancel pairing, forget device,
///   honest `stale`/`disconnected`/`unconfigured` states, and safe settings
///   sync that strictly strips secrets, tokens, cookies, and file paths.
/// - Zero `playbackPositionProvider` subscription (0 rebuilds under 10 Hz ticks).
/// - Responsive down to `320×568 @ 2.0x` + High Contrast + long Vietnamese +
///   RTL + Reduce Motion + foldable vertical hinge.
class LinkScreen extends ConsumerStatefulWidget {
  const LinkScreen({
    super.key,
    required this.onBack,
  });

  final VoidCallback onBack;

  @override
  ConsumerState<LinkScreen> createState() => _LinkScreenState();
}

class _LinkScreenState extends ConsumerState<LinkScreen> {
  final TextEditingController _pairCodeController = TextEditingController();
  final FocusNode _pairCodeFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(linkControllerProvider.notifier).checkConfiguration());
    });
  }

  @override
  void dispose() {
    _pairCodeController.dispose();
    _pairCodeFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(linkControllerProvider);
    final controller = ref.read(linkControllerProvider.notifier);
    final parentTheme = VynTheme.of(context);
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('screen-link'),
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
                            key: const Key('link-back-btn'),
                            semanticLabel: 'Close Aeri Link',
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
                            VynIconId.link,
                            size: 20,
                            color: theme.colors.accent,
                            excludeFromSemantics: true,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Aeri Link',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.sectionTitle,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, bodyConstraints) {
                          final topBarHeight =
                              (constraints.maxHeight -
                                      bodyConstraints.maxHeight)
                                  .clamp(0.0, constraints.maxHeight);
                          final bodyHinge = VynHingeGeometry.fromContext(
                            context,
                            bodyConstraints,
                            containerOrigin: Offset(
                              safeOrigin.dx,
                              safeOrigin.dy + topBarHeight,
                            ),
                          );
                          return _buildBody(
                            context,
                            theme: theme,
                            hinge: bodyHinge,
                            hPad: hPad,
                            state: state,
                            controller: controller,
                          );
                        },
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
    required LinkUiState state,
    required LinkController controller,
  }) {
    final useVerticalHingeSplit =
        hinge.hasVerticalSplit &&
        hinge.leftPaneWidth >= 200.0 &&
        hinge.rightPaneWidth >= 200.0;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final pairingPane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 12),
      child: _buildPairingPane(theme, state, controller),
    );

    final devicesPane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 24),
      child: _buildDevicesPane(theme, state, controller),
    );

    if (useVerticalHingeSplit) {
      final startPane = SingleChildScrollView(child: pairingPane);
      final endPane = SingleChildScrollView(child: devicesPane);
      final physicalLeft = isRtl ? endPane : startPane;
      final physicalRight = isRtl ? startPane : endPane;

      return Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
          SizedBox(
            key: const Key('link-hinge-spacer'),
            width: hinge.hingeWidth,
          ),
          SizedBox(width: hinge.rightPaneWidth, child: physicalRight),
        ],
      );
    }

    if (hinge.hasHorizontalSplit &&
        hinge.topPaneHeight >= 140.0 &&
        hinge.bottomPaneHeight >= 140.0) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: hinge.topPaneHeight,
            child: SingleChildScrollView(child: pairingPane),
          ),
          SizedBox(
            key: const Key('link-horizontal-hinge-spacer'),
            height: hinge.horizontalHingeHeight,
          ),
          SizedBox(
            height: hinge.bottomPaneHeight,
            child: SingleChildScrollView(child: devicesPane),
          ),
        ],
      );
    }

    return SingleChildScrollView(
      key: const Key('link-scroll-view'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [pairingPane, devicesPane],
      ),
    );
  }

  Widget _buildPairingPane(
    VynThemeData theme,
    LinkUiState state,
    LinkController controller,
  ) {
    final colors = theme.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.errorMessage != null) ...[
          DecoratedBox(
            key: const Key('link-error-banner'),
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
            key: const Key('link-status-banner'),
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

        if (!state.isConfigured &&
            state.connectionState == LinkConnectionState.unconfigured)
          DecoratedBox(
            key: const Key('link-unconfigured-gate'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.divider),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Aeri Link relay not configured',
                    style: theme.typography.songTitle,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Configure an authorized Link relay before pairing devices. Vyn never connects to hidden relays and never syncs account secrets or tokens.',
                    style: theme.typography.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          VynGlassSurface(
            role: VynGlassRole.floatingControl,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Pair a companion device',
                  style: theme.typography.songTitle,
                ),
                const SizedBox(height: 4),
                Text(
                  'Link provides metadata control and safe UI preference sync only — audio stays on the active owner and secrets/tokens are never sent.',
                  style: theme.typography.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                if (state.activePairingCode != null) ...[
                  DecoratedBox(
                    key: const Key('link-active-code-box'),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: theme.highContrast
                            ? colors.textPrimary
                            : colors.accent,
                        width: 1.5,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pairing code',
                            style: theme.typography.caption.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            state.activePairingCode!,
                            style: theme.typography.sectionTitle.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _LinkPillBtn(
                    key: const Key('link-cancel-pairing-btn'),
                    icon: VynIconId.x,
                    label: 'Cancel pairing',
                    destructive: true,
                    onPressed: () => unawaited(controller.cancelPairing()),
                  ),
                ] else
                  _LinkPillBtn(
                    key: const Key('link-generate-code-btn'),
                    icon: VynIconId.link,
                    label: 'Generate pairing code',
                    emphasized: true,
                    onPressed: () => unawaited(controller.startPairing()),
                  ),
                const SizedBox(height: 12),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.divider),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: EditableText(
                      key: const Key('link-code-input'),
                      controller: _pairCodeController,
                      focusNode: _pairCodeFocus,
                      style: theme.typography.body.copyWith(
                        color: colors.textPrimary,
                      ),
                      cursorColor: colors.accent,
                      backgroundCursorColor: colors.surfaceElevated,
                      autofocus: false,
                      onSubmitted: (code) =>
                          unawaited(controller.pairWithCode(code)),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _LinkPillBtn(
                  key: const Key('link-pair-submit-btn'),
                  icon: VynIconId.check,
                  label: 'Pair device',
                  onPressed: () => unawaited(
                    controller.pairWithCode(_pairCodeController.text),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildDevicesPane(
    VynThemeData theme,
    LinkUiState state,
    LinkController controller,
  ) {
    final colors = theme.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Paired devices', style: theme.typography.songTitle),
        const SizedBox(height: 6),
        if (state.pairedDevices.isEmpty)
          Text(
            'No paired devices yet.',
            key: const Key('link-empty-devices'),
            style: theme.typography.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          )
        else
          for (final device in state.pairedDevices) ...[
            DecoratedBox(
              key: Key('link-device-${device.deviceId}'),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: device.connectionState == LinkConnectionState.connected
                      ? (theme.highContrast
                            ? colors.textPrimary
                            : colors.accent)
                      : colors.divider,
                  width:
                      (device.connectionState ==
                              LinkConnectionState.connected ||
                          theme.highContrast)
                      ? 1.5
                      : 1.0,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            device.deviceName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.songTitle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          device.connectionState.displayLabel,
                          key: Key('link-device-state-${device.deviceId}'),
                          style: theme.typography.caption.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      device.platformLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.caption.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _LinkPillBtn(
                          key: Key('link-refresh-${device.deviceId}'),
                          icon: VynIconId.check,
                          label: 'Refresh status',
                          onPressed: () => unawaited(
                            controller.refreshDeviceStatus(device.deviceId),
                          ),
                        ),
                        _LinkPillBtn(
                          key: Key('link-sync-${device.deviceId}'),
                          icon: VynIconId.upload,
                          label: 'Sync safe settings',
                          emphasized:
                              device.connectionState ==
                              LinkConnectionState.connected,
                          onPressed: () => unawaited(
                            controller.syncSafeSettings(
                              deviceId: device.deviceId,
                              rawSettings: const {
                                'themePresetId': 'ytm-rs',
                                'highContrast': false,
                                'reduceMotion': false,
                                'gaplessPlayback': true,
                                'skipSilence': false,
                              },
                            ),
                          ),
                        ),
                        _LinkPillBtn(
                          key: Key('link-forget-${device.deviceId}'),
                          icon: VynIconId.trash2,
                          label: 'Forget device',
                          destructive: true,
                          onPressed: () => unawaited(
                            controller.forgetDevice(device.deviceId),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}

class _LinkPillBtn extends StatelessWidget {
  const _LinkPillBtn({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.emphasized = false,
    this.destructive = false,
  });

  final VynIconId icon;
  final String label;
  final VoidCallback? onPressed;
  final bool emphasized;
  final bool destructive;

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
              color: destructive
                  ? colors.error
                  : (emphasized
                        ? (theme.highContrast
                              ? colors.textPrimary
                              : colors.accent)
                        : colors.divider),
              width: (emphasized || destructive || theme.highContrast)
                  ? 1.5
                  : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VynIcon.id(
                  icon,
                  size: 16,
                  color: destructive
                      ? colors.error
                      : (emphasized ? colors.accent : colors.textPrimary),
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 6),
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
