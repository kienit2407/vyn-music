import 'dart:async';

import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../../player/domain/entities/playback_state.dart';
import '../../domain/entities/download_entities.dart';
import '../controllers/downloads_controller.dart';
import '../providers/downloads_providers.dart';

/// Downloads Manager screen (`/library/downloads`) for Phase 9 (`MIGRATION_PLAN.md`
/// §9, §10.2–10.4, §12 Phase 9).
///
/// - Real per-item download progress (`queued / downloading / paused / completed /
///   failed / cancelled`) with Pause / Resume / Retry / Cancel / Delete / Play Offline.
/// - Partial-error isolation: a failed track never halts remaining queue items.
/// - Opt-in Smart Downloads settings (OFF by default: Wi-Fi only, auto-download
///   liked tracks, auto-save lyrics with TTL, storage cap).
/// - Zero `playbackPositionProvider` coupling, zero Material/Cupertino imports.
class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({
    super.key,
    required this.onBack,
    this.onOpenCached,
  });

  final VoidCallback onBack;
  final VoidCallback? onOpenCached;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dlState = ref.watch(downloadsControllerProvider);
    final controller = ref.read(downloadsControllerProvider.notifier);
    final actions = ref.read(playbackActionsProvider.notifier);
    final parentTheme = VynTheme.of(context);
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('screen-downloads'),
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
                    _DownloadsTopBar(
                      hPad: hPad,
                      onBack: onBack,
                    ),
                    Expanded(
                      child: _buildBody(
                        context,
                        theme: theme,
                        hinge: hinge,
                        hPad: hPad,
                        dlState: dlState,
                        controller: controller,
                        onPlayOffline: (track) {
                          unawaited(actions.playTrackList([track]));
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
    required DownloadsUiState dlState,
    required DownloadsController controller,
    required ValueChanged<TrackEntity> onPlayOffline,
  }) {
    final useVerticalHingeSplit = hinge.hasVerticalSplit &&
        hinge.leftPaneWidth >= 200.0 &&
        hinge.rightPaneWidth >= 200.0;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final summaryHeader = _buildSummaryAndTabs(
      theme: theme,
      hPad: hPad,
      dlState: dlState,
      controller: controller,
    );

    final sectionContent = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 24),
      child: dlState.activeSection == DownloadsSectionTab.queue
          ? _buildQueueList(
              theme: theme,
              dlState: dlState,
              controller: controller,
              onPlayOffline: onPlayOffline,
            )
          : _buildSmartSettings(
              theme: theme,
              dlState: dlState,
              controller: controller,
            ),
    );

    if (useVerticalHingeSplit) {
      final startPane = SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: summaryHeader,
      );
      final endPane = SingleChildScrollView(child: sectionContent);
      final physicalLeft = isRtl ? endPane : startPane;
      final physicalRight = isRtl ? startPane : endPane;

      return Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
          SizedBox(
            key: const Key('downloads-hinge-spacer'),
            width: hinge.hingeWidth,
          ),
          SizedBox(width: hinge.rightPaneWidth, child: physicalRight),
        ],
      );
    }

    return SingleChildScrollView(
      key: const Key('downloads-scroll-view'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          summaryHeader,
          sectionContent,
        ],
      ),
    );
  }

  Widget _buildSummaryAndTabs({
    required VynThemeData theme,
    required double hPad,
    required DownloadsUiState dlState,
    required DownloadsController controller,
  }) {
    final colors = theme.colors;
    final vault = dlState.vault;
    final completedCount = vault.downloads
        .where((d) => d.status == DownloadTaskStatus.completed)
        .length;
    final queuedCount = vault.downloads
        .where((d) => d.status == DownloadTaskStatus.queued)
        .length;

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          VynGlassSurface(
            key: const Key('downloads-summary-card'),
            role: VynGlassRole.floatingControl,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$completedCount offline · $queuedCount queued · ${_formatBytes(vault.totalDownloadedBytes)}',
                  style: theme.typography.songTitle.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Downloads are stored separately from Cached Library and Local Imports. A failed item never stops the rest of the queue.',
                  style: theme.typography.caption.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _DlPillButton(
                      key: const Key('downloads-process-queue-btn'),
                      icon: VynIconId.download,
                      label: dlState.isProcessingQueue
                          ? 'Processing queue...'
                          : 'Start queue',
                      emphasized: true,
                      enabled: !dlState.isProcessingQueue && queuedCount > 0,
                      onPressed: () => unawaited(controller.processQueue()),
                    ),
                    if (onOpenCached != null)
                      _DlPillButton(
                        key: const Key('downloads-open-cached-btn'),
                        icon: VynIconId.disc3,
                        label:
                            'Cached (${_formatBytes(vault.totalCacheBytes)})',
                        onPressed: onOpenCached!,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _DlSegmentTab(
                  key: const Key('downloads-tab-queue'),
                  label: 'Queue (${vault.downloads.length})',
                  selected: dlState.activeSection == DownloadsSectionTab.queue,
                  onPressed: () =>
                      controller.selectSection(DownloadsSectionTab.queue),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _DlSegmentTab(
                  key: const Key('downloads-tab-smart'),
                  label: vault.smartConfig.enabled
                      ? 'Smart · On'
                      : 'Smart · Off',
                  selected:
                      dlState.activeSection ==
                      DownloadsSectionTab.smartSettings,
                  onPressed: () => controller.selectSection(
                    DownloadsSectionTab.smartSettings,
                  ),
                ),
              ),
            ],
          ),
          if (dlState.errorMessage != null) ...[
            const SizedBox(height: 10),
            _DlBanner(
              key: const Key('downloads-error-banner'),
              message: dlState.errorMessage!,
              isError: true,
              onDismiss: controller.dismissNotice,
            ),
          ] else if (dlState.noticeMessage != null) ...[
            const SizedBox(height: 10),
            _DlBanner(
              key: const Key('downloads-notice-banner'),
              message: dlState.noticeMessage!,
              isError: false,
              onDismiss: controller.dismissNotice,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQueueList({
    required VynThemeData theme,
    required DownloadsUiState dlState,
    required DownloadsController controller,
    required ValueChanged<TrackEntity> onPlayOffline,
  }) {
    final items = dlState.vault.downloads;
    final colors = theme.colors;

    if (items.isEmpty) {
      return DecoratedBox(
        key: const Key('downloads-empty'),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.divider),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              VynIcon.id(
                VynIconId.download,
                size: 24,
                color: colors.accent,
                excludeFromSemantics: true,
              ),
              const SizedBox(height: 8),
              Text('No offline downloads yet', style: theme.typography.sectionTitle),
              const SizedBox(height: 4),
              Text(
                'Authorized tracks you download for offline playback appear here with live progress and retry controls.',
                style: theme.typography.bodySmall,
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in items) ...[
          _DownloadItemCard(
            item: item,
            nowEpochMs: controller.currentEpochMs,
            onPlayOffline: item.isOfflineReady
                ? () => onPlayOffline(item.track)
                : null,
            onPause:
                (item.status == DownloadTaskStatus.queued ||
                    item.status == DownloadTaskStatus.downloading)
                ? () => unawaited(controller.pauseItem(item.id))
                : null,
            onResume: item.status == DownloadTaskStatus.paused
                ? () => unawaited(controller.resumeItem(item.id))
                : null,
            onRetry:
                (item.status == DownloadTaskStatus.failed ||
                    item.status == DownloadTaskStatus.cancelled)
                ? () => unawaited(controller.retryItem(item.id))
                : null,
            onCancel: item.status != DownloadTaskStatus.completed &&
                    item.status != DownloadTaskStatus.cancelled
                ? () => unawaited(controller.cancelItem(item.id))
                : null,
            onDelete: () => unawaited(controller.deleteDownload(item.id)),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildSmartSettings({
    required VynThemeData theme,
    required DownloadsUiState dlState,
    required DownloadsController controller,
  }) {
    final cfg = dlState.vault.smartConfig;
    final colors = theme.colors;

    return DecoratedBox(
      key: const Key('downloads-smart-settings-panel'),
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
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Smart Downloads (Opt-in)', style: theme.typography.sectionTitle),
            const SizedBox(height: 4),
            Text(
              'Off by default. Downloads only authorized sources within your chosen network and storage limits.',
              style: theme.typography.bodySmall,
            ),
            const SizedBox(height: 12),
            _SmartToggleRow(
              rowKey: const Key('smart-toggle-enabled'),
              title: 'Enable Smart Downloads',
              subtitle: cfg.enabled
                  ? 'Active for authorized sources only'
                  : 'Off — manual downloads only',
              value: cfg.enabled,
              onChanged: (v) => unawaited(
                controller.updateSmartConfig(cfg.copyWith(enabled: v)),
              ),
            ),
            const SizedBox(height: 8),
            _SmartToggleRow(
              rowKey: const Key('smart-toggle-wifi'),
              title: 'Wi-Fi only',
              subtitle: 'Pause Smart Downloads on metered cellular connections',
              value: cfg.wifiOnly,
              enabled: cfg.enabled,
              onChanged: (v) => unawaited(
                controller.updateSmartConfig(cfg.copyWith(wifiOnly: v)),
              ),
            ),
            const SizedBox(height: 8),
            _SmartToggleRow(
              rowKey: const Key('smart-toggle-liked'),
              title: 'Auto-download liked tracks',
              subtitle: 'Queue eligible device-liked tracks when opted in',
              value: cfg.autoDownloadLikedTracks,
              enabled: cfg.enabled,
              onChanged: (v) => unawaited(
                controller.updateSmartConfig(
                  cfg.copyWith(autoDownloadLikedTracks: v),
                ),
              ),
            ),
            const SizedBox(height: 8),
            _SmartToggleRow(
              rowKey: const Key('smart-toggle-lyrics'),
              title: 'Auto-save lyrics (${cfg.lyricsTtlDays}d TTL)',
              subtitle: 'Cache authorized timed lyrics with automatic expiry',
              value: cfg.autoSaveLyrics,
              enabled: cfg.enabled,
              onChanged: (v) => unawaited(
                controller.updateSmartConfig(cfg.copyWith(autoSaveLyrics: v)),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Storage cap: ${cfg.storageCapMb} MB',
              style: theme.typography.songTitle.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final cap in const [256, 512, 1024, 2048])
                  _DlPillButton(
                    key: Key('smart-cap-$cap'),
                    icon: cfg.storageCapMb == cap
                        ? VynIconId.check
                        : VynIconId.download,
                    label: '$cap MB',
                    emphasized: cfg.storageCapMb == cap,
                    enabled: cfg.enabled,
                    onPressed: () => unawaited(
                      controller.updateSmartConfig(
                        cfg.copyWith(storageCapMb: cap),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            _CustomDownloadFolderSection(
              dlState: dlState,
              controller: controller,
            ),
            if (dlState.keptPlaylistIds.isNotEmpty) ...[
              const SizedBox(height: 14),
              _KeptPlaylistsSection(
                dlState: dlState,
                controller: controller,
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }
}

class _DownloadsTopBar extends StatelessWidget {
  const _DownloadsTopBar({
    required this.hPad,
    required this.onBack,
  });

  final double hPad;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 8),
      child: Row(
        children: [
          VynPressable(
            key: const Key('downloads-back-btn'),
            semanticLabel: 'Back',
            borderRadius: 999,
            onPressed: onBack,
            child: VynIcon.id(
              VynIconId.chevronLeft,
              size: 22,
              color: theme.colors.textPrimary,
              excludeFromSemantics: true,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Downloads',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.sectionTitle,
            ),
          ),
        ],
      ),
    );
  }
}

class _DownloadItemCard extends StatelessWidget {
  const _DownloadItemCard({
    required this.item,
    required this.nowEpochMs,
    required this.onPlayOffline,
    required this.onPause,
    required this.onResume,
    required this.onRetry,
    required this.onCancel,
    required this.onDelete,
  });

  final DownloadItemEntity item;
  final int nowEpochMs;
  final VoidCallback? onPlayOffline;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onRetry;
  final VoidCallback? onCancel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final pct = (item.progress * 100).round().clamp(0, 100);
    final statusColor = switch (item.status) {
      DownloadTaskStatus.completed => colors.success,
      DownloadTaskStatus.failed => colors.error,
      DownloadTaskStatus.paused => colors.warning,
      DownloadTaskStatus.downloading => colors.accent,
      DownloadTaskStatus.queued ||
      DownloadTaskStatus.cancelled => colors.textSecondary,
    };

    return DecoratedBox(
      key: Key('download-card-${item.id}'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: item.status == DownloadTaskStatus.failed
              ? colors.error
              : colors.divider,
          width: (item.status == DownloadTaskStatus.failed || theme.highContrast)
              ? 1.5
              : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.track.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.songTitle,
                ),
                const SizedBox(height: 2),
                Text(
                  item.track.artistLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.artist,
                ),
                const SizedBox(height: 6),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceElevated,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: statusColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: Text(
                      '${item.status.displayLabel} · $pct%',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.timestamp.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Real progress bar (zero Material LinearProgressIndicator).
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: ColoredBox(
                color: colors.surfaceElevated,
                child: SizedBox(
                  height: 6,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FractionallySizedBox(
                      widthFactor: item.progress.clamp(0.0, 1.0),
                      child: ColoredBox(
                        color: statusColor,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (item.errorMessage != null) ...[
              const SizedBox(height: 6),
              Text(
                item.errorMessage!,
                key: Key('download-error-${item.id}'),
                style: theme.typography.caption.copyWith(color: colors.error),
              ),
            ],
            if (item.hasValidOfflineLyrics(nowEpochMs)) ...[
              const SizedBox(height: 4),
              Text(
                'Timed lyrics saved offline',
                style: theme.typography.caption.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ] else if (item.isLyricsExpired(nowEpochMs)) ...[
              const SizedBox(height: 4),
              Text(
                'Cached lyrics expired (TTL)',
                style: theme.typography.caption.copyWith(
                  color: colors.warning,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (onPlayOffline != null)
                  _DlPillButton(
                    key: Key('download-play-${item.id}'),
                    icon: VynIconId.play,
                    label: 'Play offline',
                    emphasized: true,
                    onPressed: onPlayOffline!,
                  ),
                if (onPause != null)
                  _DlPillButton(
                    key: Key('download-pause-${item.id}'),
                    icon: VynIconId.pause,
                    label: 'Pause',
                    onPressed: onPause!,
                  ),
                if (onResume != null)
                  _DlPillButton(
                    key: Key('download-resume-${item.id}'),
                    icon: VynIconId.play,
                    label: 'Resume',
                    emphasized: true,
                    onPressed: onResume!,
                  ),
                if (onRetry != null)
                  _DlPillButton(
                    key: Key('download-retry-${item.id}'),
                    icon: VynIconId.download,
                    label: 'Retry',
                    emphasized: true,
                    onPressed: onRetry!,
                  ),
                if (onCancel != null)
                  _DlPillButton(
                    key: Key('download-cancel-${item.id}'),
                    icon: VynIconId.x,
                    label: 'Cancel',
                    onPressed: onCancel!,
                  ),
                _DlPillButton(
                  key: Key('download-delete-${item.id}'),
                  icon: VynIconId.trash2,
                  label: 'Delete',
                  destructive: true,
                  onPressed: onDelete,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SmartToggleRow extends StatelessWidget {
  const _SmartToggleRow({
    required this.rowKey,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final Key rowKey;
  final String title;
  final String subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: enabled ? colors.surfaceElevated : colors.disabledSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: value && enabled ? colors.accent : colors.divider,
        ),
      ),
      child: VynPressable(
        key: rowKey,
        enabled: enabled,
        selected: value,
        semanticLabel: '$title, ${value ? "On" : "Off"}',
        borderRadius: 14,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        onPressed: enabled ? () => onChanged(!value) : null,
        child: ExcludeSemantics(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.songTitle.copyWith(
                        color: enabled
                            ? colors.textPrimary
                            : colors.disabledForeground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.caption.copyWith(
                        color: enabled
                            ? colors.textSecondary
                            : colors.disabledForeground,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: value && enabled ? colors.accent : colors.divider,
                    width: 1.5,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: Text(
                    value ? 'On' : 'Off',
                    style: theme.typography.caption.copyWith(
                      color: enabled
                          ? colors.textPrimary
                          : colors.disabledForeground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DlSegmentTab extends StatelessWidget {
  const _DlSegmentTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    return VynPressable(
      selected: selected,
      semanticLabel: label,
      borderRadius: 12,
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? colors.surfaceElevated : colors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? (theme.highContrast ? colors.textPrimary : colors.accent)
                  : colors.divider,
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.bodySmall.copyWith(
                  color: selected ? colors.textPrimary : colors.textSecondary,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DlPillButton extends StatelessWidget {
  const _DlPillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.emphasized = false,
    this.destructive = false,
    this.enabled = true,
  });

  final VynIconId icon;
  final String label;
  final VoidCallback onPressed;
  final bool emphasized;
  final bool destructive;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final borderColor = !enabled
        ? colors.divider
        : (destructive
              ? colors.error
              : (emphasized
                    ? (theme.highContrast ? colors.textPrimary : colors.accent)
                    : colors.divider));
    final fg = enabled ? colors.textPrimary : colors.disabledForeground;

    return VynPressable(
      enabled: enabled,
      semanticLabel: label,
      borderRadius: 999,
      onPressed: enabled ? onPressed : null,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: enabled ? colors.surfaceElevated : colors.disabledSurface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: borderColor,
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
                  color: !enabled
                      ? colors.disabledForeground
                      : (destructive
                            ? colors.error
                            : (emphasized ? colors.accent : fg)),
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.bodySmall.copyWith(
                      color: fg,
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

class _DlBanner extends StatelessWidget {
  const _DlBanner({
    super.key,
    required this.message,
    required this.isError,
    required this.onDismiss,
  });

  final String message;
  final bool isError;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isError ? colors.error : colors.accent,
          width: theme.highContrast ? 1.5 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                message,
                style: theme.typography.bodySmall.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
            VynPressable(
              semanticLabel: 'Dismiss status message',
              borderRadius: 999,
              onPressed: onDismiss,
              child: VynIcon.id(
                VynIconId.x,
                size: 16,
                color: colors.textPrimary,
                excludeFromSemantics: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Upstream `#118`: Custom download folder selector wired to
/// `DownloadsController.setCustomDownloadFolder` with honest path-traversal feedback.
class _CustomDownloadFolderSection extends StatefulWidget {
  const _CustomDownloadFolderSection({
    required this.dlState,
    required this.controller,
  });

  final DownloadsUiState dlState;
  final DownloadsController controller;

  @override
  State<_CustomDownloadFolderSection> createState() =>
      _CustomDownloadFolderSectionState();
}

class _CustomDownloadFolderSectionState
    extends State<_CustomDownloadFolderSection> {
  late final TextEditingController _folderController;
  final FocusNode _folderFocus = FocusNode();
  final GlobalKey<EditableTextState> _folderEditableKey =
      GlobalKey<EditableTextState>();

  @override
  void initState() {
    super.initState();
    _folderController = TextEditingController(
      text: widget.dlState.customDownloadFolder ?? '',
    );
  }

  @override
  void didUpdateWidget(covariant _CustomDownloadFolderSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.dlState.customDownloadFolder ?? '';
    if (oldWidget.dlState.customDownloadFolder !=
            widget.dlState.customDownloadFolder &&
        _folderController.text != next) {
      _folderController.text = next;
    }
  }

  @override
  void dispose() {
    _folderController.dispose();
    _folderFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final minTarget = VynTouchTarget.minForContext(context);
    final currentDest =
        widget.dlState.customDownloadFolder ?? 'Vyn app storage (default)';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Download folder', style: theme.typography.songTitle),
        const SizedBox(height: 4),
        Text(
          'Destination: $currentDest',
          key: const Key('downloads-folder-path'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.typography.caption.copyWith(
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Semantics(
          textField: true,
          label: 'Custom download folder path',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              _folderFocus.requestFocus();
              _folderEditableKey.currentState?.requestKeyboard();
            },
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: minTarget),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: colors.divider,
                    width: theme.highContrast ? 1.5 : 1.0,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  child: KeyedSubtree(
                    key: const Key('downloads-folder-input'),
                    child: EditableText(
                      key: _folderEditableKey,
                      controller: _folderController,
                      focusNode: _folderFocus,
                      autofocus: false,
                      maxLines: 1,
                      textInputAction: TextInputAction.done,
                      style: theme.typography.bodySmall.copyWith(
                        color: colors.textPrimary,
                      ),
                      cursorColor: colors.accent,
                      backgroundCursorColor: colors.divider,
                      onSubmitted: (val) =>
                          widget.controller.setCustomDownloadFolder(val),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _DlPillButton(
              key: const Key('downloads-folder-apply-btn'),
              icon: VynIconId.check,
              label: 'Set folder',
              emphasized: true,
              onPressed: () => widget.controller.setCustomDownloadFolder(
                _folderController.text,
              ),
            ),
            if (widget.dlState.customDownloadFolder != null)
              _DlPillButton(
                key: const Key('downloads-folder-reset-btn'),
                icon: VynIconId.x,
                label: 'Reset default',
                onPressed: () {
                  _folderController.clear();
                  widget.controller.setCustomDownloadFolder(null);
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// Upstream `#61` / `#121`: displays playlists currently kept synchronized offline
/// with one-tap unkeep control.
class _KeptPlaylistsSection extends StatelessWidget {
  const _KeptPlaylistsSection({
    required this.dlState,
    required this.controller,
  });

  final DownloadsUiState dlState;
  final DownloadsController controller;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final keptIds = dlState.keptPlaylistIds.toList()..sort();

    return Column(
      key: const Key('downloads-kept-playlists-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Kept offline playlists (${keptIds.length})',
          style: theme.typography.songTitle,
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final id in keptIds)
              _DlPillButton(
                key: Key('downloads-unkeep-playlist-$id'),
                icon: VynIconId.check,
                label: '$id · Keep offline',
                emphasized: true,
                onPressed: () => controller.toggleKeepPlaylistOffline(id),
              ),
          ],
        ),
      ],
    );
  }
}
