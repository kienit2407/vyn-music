import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/design_system.dart';
import '../../domain/entities/output_device_entities.dart';
import '../providers/output_device_providers.dart';

/// Liquid Glass Output Device & Casting panel (`MIGRATION_PLAN.md` §9, §10.4,
/// §12 Phase 12).
///
/// - Displays real local output and capability-gated AirPlay / Chromecast /
///   DLNA / FCast status honestly (never fakes a connected remote device when
///   no native platform cast host is bound).
/// - Zero `playbackPositionProvider` subscription (0 rebuilds under 10 Hz ticks).
/// - Non-color-only active state (`Active` badge + border + Semantics `selected`).
class VynOutputDevicePanel extends ConsumerStatefulWidget {
  const VynOutputDevicePanel({
    super.key,
    required this.onClose,
  });

  final VoidCallback onClose;

  @override
  ConsumerState<VynOutputDevicePanel> createState() =>
      _VynOutputDevicePanelState();
}

class _VynOutputDevicePanelState extends ConsumerState<VynOutputDevicePanel> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final state = ref.read(outputDeviceControllerProvider);
      if (state.devices.isEmpty && state.capabilities.isEmpty) {
        unawaited(
          ref.read(outputDeviceControllerProvider.notifier).refreshDevices(),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(outputDeviceControllerProvider);
    final controller = ref.read(outputDeviceControllerProvider.notifier);
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final active = state.activeDevice;
    final isScanning = state.phase == OutputConnectionPhase.scanning;

    return VynGlassSurface(
      key: const Key('now-playing-output-panel'),
      role: VynGlassRole.sheet,
      padding: const EdgeInsets.all(14),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Output & Casting',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.sectionTitle,
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  flex: 0,
                  child: VynPressable(
                    key: const Key('output-device-scan-btn'),
                    semanticLabel: 'Scan for output devices',
                    borderRadius: 999,
                    onPressed: isScanning
                        ? null
                        : () => unawaited(controller.refreshDevices()),
                    child: ExcludeSemantics(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: colors.divider,
                            width: theme.highContrast ? 1.5 : 1.0,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          child: Text(
                            isScanning ? 'Scanning…' : 'Scan',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.caption.copyWith(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                VynPressable(
                  key: const Key('output-device-close-btn'),
                  semanticLabel: 'Close output device picker',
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
          const SizedBox(height: 8),

          Text(
            active != null
                ? 'Active route: ${active.name} (${active.protocol.displayLabel})'
                : 'Active route: This device',
            key: const Key('output-active-route-text'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.typography.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          ),

          if (state.isCastingRemotely) ...[
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: VynPressable(
                key: const Key('output-disconnect-btn'),
                semanticLabel: 'Disconnect remote cast and play on this device',
                borderRadius: 999,
                onPressed: () => unawaited(controller.disconnectToLocal()),
                child: ExcludeSemantics(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surfaceElevated,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: colors.error,
                        width: theme.highContrast ? 1.5 : 1.0,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      child: Text(
                        'Switch to this device',
                        style: theme.typography.caption.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],

          if (state.errorMessage != null) ...[
            const SizedBox(height: 8),
            DecoratedBox(
              key: const Key('output-error-text'),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: colors.error,
                  width: theme.highContrast ? 1.5 : 1.0,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text(
                  state.errorMessage!,
                  style: theme.typography.caption.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ),
          ] else if (state.noticeMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              state.noticeMessage!,
              key: const Key('output-notice-text'),
              style: theme.typography.caption.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],

          const SizedBox(height: 10),
          Text('Available devices', style: theme.typography.songTitle),
          const SizedBox(height: 6),

          if (state.devices.isEmpty)
            Text(
              isScanning
                  ? 'Searching for nearby audio outputs…'
                  : 'No output devices reported yet. Tap Scan to refresh.',
              style: theme.typography.caption.copyWith(
                color: colors.textSecondary,
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final device in state.devices) ...[
                  _OutputDeviceRow(
                    device: device,
                    isActive:
                        device.id == state.activeDeviceId && device.isConnected,
                    isPending: device.id == state.pendingDeviceId,
                    onPressed: () =>
                        unawaited(controller.selectDevice(device.id)),
                  ),
                  const SizedBox(height: 6),
                ],
              ],
            ),

          if (state.capabilities.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Casting protocols',
              key: const Key('output-capabilities-section'),
              style: theme.typography.songTitle,
            ),
            const SizedBox(height: 6),
            for (final cap in state.capabilities.where(
              (c) => c.protocol != OutputProtocol.localDevice,
            )) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    VynIcon.id(
                      _iconForProtocol(cap.protocol),
                      size: 16,
                      color: cap.isSupportedOnPlatform && cap.isSdkReady
                          ? colors.accent
                          : colors.textSecondary,
                      excludeFromSemantics: true,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        cap.isSupportedOnPlatform && cap.isSdkReady
                            ? '${cap.protocol.displayLabel}: Ready'
                            : '${cap.protocol.displayLabel}: ${cap.reasonIfUnavailable ?? 'Unavailable on this device'}',
                        style: theme.typography.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    ),
    );
  }
}

class _OutputDeviceRow extends StatelessWidget {
  const _OutputDeviceRow({
    required this.device,
    required this.isActive,
    required this.isPending,
    required this.onPressed,
  });

  final OutputDeviceEntity device;
  final bool isActive;
  final bool isPending;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final statusBadge = isPending
        ? 'Connecting…'
        : (isActive
              ? 'Active'
              : (device.isAvailable ? 'Available' : 'Unavailable'));

    return VynPressable(
      key: Key('output-device-${device.id}'),
      selected: isActive,
      semanticLabel:
          '${device.name}, ${device.protocol.displayLabel}, $statusBadge',
      borderRadius: 12,
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: isActive ? colors.surfaceElevated : colors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isActive
                  ? (theme.highContrast ? colors.textPrimary : colors.accent)
                  : colors.divider,
              width: (isActive || theme.highContrast) ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                VynIcon.id(
                  _iconForProtocol(device.protocol),
                  size: 18,
                  color: isActive ? colors.accent : colors.textPrimary,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        device.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.bodySmall.copyWith(
                          color: colors.textPrimary,
                          fontWeight: isActive
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                      if (device.detailLabel != null &&
                          device.detailLabel!.isNotEmpty)
                        Text(
                          device.detailLabel!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.caption.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  flex: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: isActive
                            ? (theme.highContrast
                                  ? colors.textPrimary
                                  : colors.accent)
                            : colors.divider,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      child: Text(
                        statusBadge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.caption.copyWith(
                          color: colors.textPrimary,
                          fontWeight: isActive
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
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

VynIconId _iconForProtocol(OutputProtocol protocol) => switch (protocol) {
  OutputProtocol.localDevice => VynIconId.monitorSpeaker,
  OutputProtocol.bluetooth => VynIconId.headphones,
  OutputProtocol.airPlay => VynIconId.airplay,
  OutputProtocol.chromecast ||
  OutputProtocol.dlna ||
  OutputProtocol.fCast => VynIconId.cast,
};
