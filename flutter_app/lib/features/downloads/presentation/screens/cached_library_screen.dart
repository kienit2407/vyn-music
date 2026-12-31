import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../controllers/downloads_controller.dart';
import '../providers/downloads_providers.dart';

/// Isolated Cached Library screen (`/library/cached`) (`MIGRATION_PLAN.md` §9,
/// §10.3–10.4; `FEATURE_PARITY.md` `Dialog::ConfirmClearCache`).
///
/// Strictly separated from Downloads and Local Imports: clearing cache NEVER
/// deletes user Downloads or Local Imports.
class CachedLibraryScreen extends ConsumerWidget {
  const CachedLibraryScreen({
    super.key,
    required this.onBack,
  });

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dlState = ref.watch(downloadsControllerProvider);
    final controller = ref.read(downloadsControllerProvider.notifier);
    final actions = ref.read(playbackActionsProvider.notifier);
    final parentTheme = VynTheme.of(context);
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('screen-cached-library'),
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
                            key: const Key('cached-back-btn'),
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
                              'Cached Library',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.sectionTitle,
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
                        dlState: dlState,
                        controller: controller,
                        onPlayCached: (index) {
                          final tracks = dlState.vault.cachedEntries
                              .map((e) => e.track)
                              .toList(growable: false);
                          unawaited(
                            actions.playTrackList(tracks, startIndex: index),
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
    required DownloadsUiState dlState,
    required DownloadsController controller,
    required ValueChanged<int> onPlayCached,
  }) {
    final useVerticalHingeSplit = hinge.hasVerticalSplit &&
        hinge.leftPaneWidth >= 200.0 &&
        hinge.rightPaneWidth >= 200.0;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final overview = _buildOverviewPane(
      theme: theme,
      hPad: hPad,
      dlState: dlState,
      controller: controller,
    );
    final entriesList = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 24),
      child: _buildCachedList(
        theme: theme,
        dlState: dlState,
        onPlayCached: onPlayCached,
      ),
    );

    if (useVerticalHingeSplit) {
      final startPane = SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: overview,
      );
      final endPane = SingleChildScrollView(child: entriesList);
      final physicalLeft = isRtl ? endPane : startPane;
      final physicalRight = isRtl ? startPane : endPane;

      return Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
          SizedBox(
            key: const Key('cached-hinge-spacer'),
            width: hinge.hingeWidth,
          ),
          SizedBox(width: hinge.rightPaneWidth, child: physicalRight),
        ],
      );
    }

    return SingleChildScrollView(
      key: const Key('cached-scroll-view'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          overview,
          entriesList,
        ],
      ),
    );
  }

  Widget _buildOverviewPane({
    required VynThemeData theme,
    required double hPad,
    required DownloadsUiState dlState,
    required DownloadsController controller,
  }) {
    final colors = theme.colors;
    final vault = dlState.vault;

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          VynGlassSurface(
            key: const Key('cached-storage-card'),
            role: VynGlassRole.floatingControl,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Cache usage: ${_formatBytes(vault.totalCacheBytes)} (${vault.cachedEntries.length} track(s))',
                  style: theme.typography.songTitle.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Evictable playback cache only. Clearing cache NEVER removes your Downloads (${vault.downloads.length}) or Local Imports (${vault.protectedLocalImportIds.length}).',
                  style: theme.typography.bodySmall,
                ),
                const SizedBox(height: 12),
                VynPressable(
                  key: const Key('cached-clear-request-btn'),
                  enabled: vault.cachedEntries.isNotEmpty,
                  semanticLabel: 'Clear playback cache',
                  borderRadius: 999,
                  onPressed: vault.cachedEntries.isNotEmpty
                      ? controller.requestClearCache
                      : null,
                  child: ExcludeSemantics(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: vault.cachedEntries.isNotEmpty
                            ? colors.surfaceElevated
                            : colors.disabledSurface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: vault.cachedEntries.isNotEmpty
                              ? colors.error
                              : colors.divider,
                          width: 1.5,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            VynIcon.id(
                              VynIconId.trash2,
                              size: 16,
                              color: vault.cachedEntries.isNotEmpty
                                  ? colors.error
                                  : colors.disabledForeground,
                              excludeFromSemantics: true,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Clear cache',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.typography.bodySmall.copyWith(
                                  color: vault.cachedEntries.isNotEmpty
                                      ? colors.textPrimary
                                      : colors.disabledForeground,
                                  fontWeight: FontWeight.w600,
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
            ),
          ),

          if (dlState.confirmClearCacheOpen) ...[
            const SizedBox(height: 10),
            VynGlassSurface(
              key: const Key('cached-confirm-clear-panel'),
              role: VynGlassRole.sheet,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Clear playback cache?',
                    style: theme.typography.songTitle,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Frees ${_formatBytes(vault.totalCacheBytes)} of evictable cached audio. Your Downloads and Local Imports stay completely untouched.',
                    style: theme.typography.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      _CacheActionPill(
                        key: const Key('cached-confirm-cancel'),
                        icon: VynIconId.x,
                        label: 'Cancel',
                        onPressed: controller.cancelClearCache,
                      ),
                      _CacheActionPill(
                        key: const Key('cached-confirm-clear-submit'),
                        icon: VynIconId.trash2,
                        label: 'Clear cache now',
                        destructive: true,
                        onPressed: () =>
                            unawaited(controller.confirmClearCache()),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],

          if (dlState.errorMessage != null) ...[
            const SizedBox(height: 10),
            DecoratedBox(
              key: const Key('cached-error-banner'),
              decoration: BoxDecoration(
                color: colors.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: colors.error,
                  width: theme.highContrast ? 1.5 : 1.0,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        dlState.errorMessage!,
                        style: theme.typography.bodySmall.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    VynPressable(
                      semanticLabel: 'Dismiss error message',
                      borderRadius: 999,
                      onPressed: controller.dismissNotice,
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
            ),
          ] else if (dlState.noticeMessage != null) ...[
            const SizedBox(height: 10),
            DecoratedBox(
              key: const Key('cached-notice-banner'),
              decoration: BoxDecoration(
                color: colors.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.accent),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        dlState.noticeMessage!,
                        style: theme.typography.bodySmall.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    VynPressable(
                      semanticLabel: 'Dismiss notice',
                      borderRadius: 999,
                      onPressed: controller.dismissNotice,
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
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCachedList({
    required VynThemeData theme,
    required DownloadsUiState dlState,
    required ValueChanged<int> onPlayCached,
  }) {
    final entries = dlState.vault.cachedEntries;
    final colors = theme.colors;

    if (entries.isEmpty) {
      return DecoratedBox(
        key: const Key('cached-empty-state'),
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
                VynIconId.disc3,
                size: 24,
                color: colors.accent,
                excludeFromSemantics: true,
              ),
              const SizedBox(height: 8),
              Text('Cache is empty', style: theme.typography.sectionTitle),
              const SizedBox(height: 4),
              Text(
                'Temporary playback cache entries appear here separately from Downloads and Local Imports.',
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
        for (var i = 0; i < entries.length; i++) ...[
          DecoratedBox(
            key: Key('cached-row-${entries[i].id}'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.divider),
            ),
            child: VynPressable(
              semanticLabel:
                  'Play cached ${entries[i].track.title}, ${_formatBytes(entries[i].sizeBytes)}',
              borderRadius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              onPressed: () => onPlayCached(i),
              child: ExcludeSemantics(
                child: Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color(entries[i].accentArgb),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Center(
                          child: VynIcon.id(
                            VynIconId.disc3,
                            size: 20,
                            color: VynContrastUtils.onColorFor(
                              Color(entries[i].accentArgb),
                              highContrast: theme.highContrast,
                            ),
                            excludeFromSemantics: true,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entries[i].track.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.songTitle,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${entries[i].formatLabel} · ${_formatBytes(entries[i].sizeBytes)}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.caption.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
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

class _CacheActionPill extends StatelessWidget {
  const _CacheActionPill({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.destructive = false,
  });

  final VynIconId icon;
  final String label;
  final VoidCallback onPressed;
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
              color: destructive ? colors.error : colors.divider,
              width: destructive ? 1.5 : 1.0,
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
                  color: destructive ? colors.error : colors.textPrimary,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.bodySmall.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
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
