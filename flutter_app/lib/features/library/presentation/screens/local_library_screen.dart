import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../domain/entities/device_library_entities.dart';
import '../controllers/device_library_controller.dart';
import '../providers/device_library_providers.dart';

/// Local Device Library screen (`/library/local`) (`MIGRATION_PLAN.md` §9, §10.4;
/// `FEATURE_PARITY.md` Device Library row).
///
/// - Lists authorized user-imported local audio files separate from Cache & Cloud.
/// - Importing deduplicates by fingerprint & normalized path (never double-counts).
/// - Missing source files are reported honestly (`Missing file`) and never pretend
///   to start playback.
/// - Valid local files play offline directly through the single Rust playback owner.
class LocalLibraryScreen extends ConsumerWidget {
  const LocalLibraryScreen({
    super.key,
    required this.onBack,
  });

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(deviceLibraryControllerProvider);
    final controller = ref.read(deviceLibraryControllerProvider.notifier);
    final actions = ref.read(playbackActionsProvider.notifier);
    final parentTheme = VynTheme.of(context);
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('screen-local-library'),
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
                            key: const Key('local-library-back-btn'),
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
                              'Local Device Library',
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
                        state: state,
                        controller: controller,
                        onTryPlayFile: (file) {
                          final verified =
                              controller.resolveForOfflinePlayback(file.id);
                          if (verified != null) {
                            unawaited(actions.playTrackList([verified.track]));
                          }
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
    required DeviceLibraryUiState state,
    required DeviceLibraryController controller,
    required ValueChanged<LocalAudioFileEntity> onTryPlayFile,
  }) {
    final useVerticalHingeSplit = hinge.hasVerticalSplit &&
        hinge.leftPaneWidth >= 200.0 &&
        hinge.rightPaneWidth >= 200.0;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final overview = _buildHeaderPane(
      theme: theme,
      hPad: hPad,
      state: state,
      controller: controller,
    );
    final listPane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 24),
      child: _buildFilesList(
        theme: theme,
        state: state,
        controller: controller,
        onTryPlayFile: onTryPlayFile,
      ),
    );

    if (useVerticalHingeSplit) {
      final startPane = SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: overview,
      );
      final endPane = SingleChildScrollView(child: listPane);
      final physicalLeft = isRtl ? endPane : startPane;
      final physicalRight = isRtl ? startPane : endPane;

      return Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
          SizedBox(
            key: const Key('local-library-hinge-spacer'),
            width: hinge.hingeWidth,
          ),
          SizedBox(width: hinge.rightPaneWidth, child: physicalRight),
        ],
      );
    }

    return SingleChildScrollView(
      key: const Key('local-library-scroll-view'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [overview, listPane],
      ),
    );
  }

  Widget _buildHeaderPane({
    required VynThemeData theme,
    required double hPad,
    required DeviceLibraryUiState state,
    required DeviceLibraryController controller,
  }) {
    final readyCount = state.localFiles
        .where((f) => f.status == LocalAudioFileStatus.ready)
        .length;
    final missingCount = state.localFiles
        .where((f) => f.status == LocalAudioFileStatus.missingFile)
        .length;

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          VynGlassSurface(
            key: const Key('local-library-summary'),
            role: VynGlassRole.floatingControl,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$readyCount ready offline${missingCount > 0 ? " · $missingCount missing" : ""}',
                  style: theme.typography.songTitle.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Authorized files imported from this device. Protected from cache eviction and played directly offline through the single audio engine.',
                  style: theme.typography.bodySmall,
                ),
                const SizedBox(height: 10),
                _LocalActionButton(
                  key: const Key('local-import-btn'),
                  icon: VynIconId.folderOpen,
                  label: 'Import authorized local file',
                  emphasized: true,
                  onPressed: () {
                    controller.importAuthorizedFiles([
                      DeviceLibraryController.buildSampleAuthorizedCandidate(),
                    ]);
                  },
                ),
              ],
            ),
          ),
          if (state.errorMessage != null) ...[
            const SizedBox(height: 10),
            _LocalBanner(
              key: const Key('local-error-banner'),
              message: state.errorMessage!,
              isError: true,
              onDismiss: controller.dismissNotice,
            ),
          ] else if (state.noticeMessage != null) ...[
            const SizedBox(height: 10),
            _LocalBanner(
              key: const Key('local-notice-banner'),
              message: state.noticeMessage!,
              isError: false,
              onDismiss: controller.dismissNotice,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilesList({
    required VynThemeData theme,
    required DeviceLibraryUiState state,
    required DeviceLibraryController controller,
    required ValueChanged<LocalAudioFileEntity> onTryPlayFile,
  }) {
    final colors = theme.colors;
    if (state.localFiles.isEmpty) {
      return DecoratedBox(
        key: const Key('local-library-empty'),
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
                VynIconId.folderOpen,
                size: 24,
                color: colors.accent,
                excludeFromSemantics: true,
              ),
              const SizedBox(height: 8),
              Text('No local files imported', style: theme.typography.sectionTitle),
              const SizedBox(height: 4),
              Text(
                'Pick authorized audio files from your device to play offline without uploading them to any account.',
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
        for (final file in state.localFiles) ...[
          _LocalFileCard(
            file: file,
            onPlay: () => onTryPlayFile(file),
            onRemove: () => controller.removeLocalFile(file.id),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _LocalFileCard extends StatelessWidget {
  const _LocalFileCard({
    required this.file,
    required this.onPlay,
    required this.onRemove,
  });

  final LocalAudioFileEntity file;
  final VoidCallback onPlay;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final isUnavailable = !file.canPlayOffline;
    final unavailableActionLabel =
        file.status == LocalAudioFileStatus.missingFile
        ? 'Check missing file'
        : 'Format unsupported';

    return DecoratedBox(
      key: Key('local-file-card-${file.id}'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isUnavailable ? colors.error : colors.divider,
          width: (isUnavailable || theme.highContrast) ? 1.5 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              file.track.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.songTitle,
            ),
            const SizedBox(height: 2),
            Text(
              '${file.track.artistLine} · ${file.formatLabel}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.artist,
            ),
            const SizedBox(height: 4),
            Text(
              file.filePath,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.caption.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            DecoratedBox(
              key: Key('local-file-status-${file.id}'),
              decoration: BoxDecoration(
                color: colors.surfaceElevated,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: isUnavailable ? colors.error : colors.success,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                child: Text(
                  file.status.displayLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.caption.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _LocalActionButton(
                  key: Key('local-file-play-${file.id}'),
                  icon: isUnavailable ? VynIconId.x : VynIconId.play,
                  label: isUnavailable ? unavailableActionLabel : 'Play offline',
                  emphasized: !isUnavailable,
                  destructive: isUnavailable,
                  onPressed: onPlay,
                ),
                _LocalActionButton(
                  key: Key('local-file-remove-${file.id}'),
                  icon: VynIconId.trash2,
                  label: 'Remove',
                  destructive: true,
                  onPressed: onRemove,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LocalActionButton extends StatelessWidget {
  const _LocalActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.emphasized = false,
    this.destructive = false,
  });

  final VynIconId icon;
  final String label;
  final VoidCallback onPressed;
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

class _LocalBanner extends StatelessWidget {
  const _LocalBanner({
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
