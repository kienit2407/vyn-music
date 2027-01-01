import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../domain/entities/recognition_entities.dart';
import '../controllers/recognition_controller.dart';
import '../providers/recognition_providers.dart';

/// Music Recognition screen (`/recognize`, `vyn://recognize`)
/// (`MIGRATION_PLAN.md` §9, §10.4, §12 Phase 12; `FEATURE_PARITY.md` Recognition).
///
/// - Uses `VynIconId.micVocal` (distinct from generic search/voice mic).
/// - Zero `playbackPositionProvider` subscription (0 rebuilds under 10 Hz ticks).
/// - Handles permission grant/deny, OS Settings return, cancel mid-listen,
///   3+ consecutive attempts, and honest no-match/error states without ever
///   fabricating a recognized track.
/// - Responsive down to `320×568 @ 2.0x` + High Contrast + long Vietnamese +
///   RTL + Reduce Motion + foldable vertical hinge.
class RecognitionScreen extends ConsumerStatefulWidget {
  const RecognitionScreen({
    super.key,
    required this.onBack,
    this.onOpenHistory,
  });

  final VoidCallback onBack;
  final VoidCallback? onOpenHistory;

  @override
  ConsumerState<RecognitionScreen> createState() => _RecognitionScreenState();
}

class _RecognitionScreenState extends ConsumerState<RecognitionScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      final recState = ref.read(recognitionControllerProvider);
      if (recState.openedSettingsPendingReturn ||
          recState.phase == RecognitionPhase.permanentlyDenied) {
        unawaited(
          ref
              .read(recognitionControllerProvider.notifier)
              .refreshPermissionAfterSettings(),
        );
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulseController.dispose();
    super.dispose();
  }

  void _syncPulseAnimation(
    BuildContext context,
    RecognitionPhase phase,
    bool reducedMotion,
  ) {
    final active =
        phase == RecognitionPhase.listening ||
        phase == RecognitionPhase.matching;
    final resolved = VynMotion.resolveDuration(
      context,
      const Duration(milliseconds: 1400),
    );
    if (active && !reducedMotion && resolved > Duration.zero) {
      if (_pulseController.duration != resolved) {
        _pulseController.duration = resolved;
      }
      if (!_pulseController.isAnimating) {
        _pulseController.repeat(reverse: true);
      }
    } else {
      if (_pulseController.isAnimating) {
        _pulseController.stop();
      }
      if (_pulseController.value != 0.0) {
        _pulseController.value = 0.0;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(recognitionControllerProvider);
    final controller = ref.read(recognitionControllerProvider.notifier);
    final reducedMotion = VynMotion.isReduced(context);
    _syncPulseAnimation(context, state.phase, reducedMotion);

    final parentTheme = VynTheme.of(context);
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('screen-recognition'),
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
                            key: const Key('recognition-back-btn'),
                            semanticLabel: 'Close music recognition',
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
                          Expanded(
                            child: Text(
                              'Recognize Music',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.sectionTitle,
                            ),
                          ),
                          if (widget.onOpenHistory != null)
                            VynPressable(
                              key: const Key('recognition-history-btn'),
                              semanticLabel: 'Open recognized history',
                              borderRadius: 999,
                              onPressed: widget.onOpenHistory,
                              child: ExcludeSemantics(
                                child: VynIcon.id(
                                  VynIconId.history,
                                  size: 20,
                                  color: theme.colors.textPrimary,
                                  excludeFromSemantics: true,
                                ),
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
                            reducedMotion: reducedMotion,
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
    required RecognitionUiState state,
    required RecognitionController controller,
    required bool reducedMotion,
  }) {
    final useVerticalHingeSplit =
        hinge.hasVerticalSplit &&
        hinge.leftPaneWidth >= 200.0 &&
        hinge.rightPaneWidth >= 200.0;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final emblemPane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 16, hPad, 12),
      child: _AcousticEmblemStage(
        theme: theme,
        state: state,
        pulseAnimation: _pulseController,
        reducedMotion: reducedMotion,
        onTapPrimary: () {
          if (state.phase == RecognitionPhase.listening ||
              state.phase == RecognitionPhase.matching ||
              state.phase == RecognitionPhase.requestingPermission) {
            unawaited(controller.cancelRecognition());
          } else {
            unawaited(controller.startRecognition());
          }
        },
      ),
    );

    final controlsPane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 24),
      child: _RecognitionDetailPanel(
        theme: theme,
        state: state,
        controller: controller,
        onPlayMatch: () {
          final entry = state.lastMatchedEntry;
          if (entry == null) return;
          unawaited(
            ref
                .read(playbackActionsProvider.notifier)
                .playTrackList([entry.track]),
          );
        },
        onOpenHistory: widget.onOpenHistory,
      ),
    );

    if (useVerticalHingeSplit) {
      final startPane = SingleChildScrollView(child: emblemPane);
      final endPane = SingleChildScrollView(child: controlsPane);
      final physicalLeft = isRtl ? endPane : startPane;
      final physicalRight = isRtl ? startPane : endPane;

      return Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
          SizedBox(
            key: const Key('recognition-hinge-spacer'),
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
            child: SingleChildScrollView(child: emblemPane),
          ),
          SizedBox(
            key: const Key('recognition-horizontal-hinge-spacer'),
            height: hinge.horizontalHingeHeight,
          ),
          SizedBox(
            height: hinge.bottomPaneHeight,
            child: SingleChildScrollView(child: controlsPane),
          ),
        ],
      );
    }

    return SingleChildScrollView(
      key: const Key('recognition-scroll-view'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [emblemPane, controlsPane],
      ),
    );
  }
}

class _AcousticEmblemStage extends StatelessWidget {
  const _AcousticEmblemStage({
    required this.theme,
    required this.state,
    required this.pulseAnimation,
    required this.reducedMotion,
    required this.onTapPrimary,
  });

  final VynThemeData theme;
  final RecognitionUiState state;
  final Animation<double> pulseAnimation;
  final bool reducedMotion;
  final VoidCallback onTapPrimary;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    final isActive =
        state.phase == RecognitionPhase.listening ||
        state.phase == RecognitionPhase.matching;
    final ringBaseColor = isActive
        ? (theme.highContrast ? colors.textPrimary : colors.accent)
        : colors.divider;

    final semanticLabel = isActive
        ? 'Stop listening for music'
        : 'Start listening for music';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: pulseAnimation,
          builder: (context, child) {
            final t = (isActive && !reducedMotion) ? pulseAnimation.value : 0.0;
            final outerScale = 1.0 + (t * 0.08);
            final outerColor = Color.alphaBlend(
              ringBaseColor.withValues(alpha: isActive ? 0.16 : 0.08),
              colors.surface,
            );
            final middleColor = Color.alphaBlend(
              ringBaseColor.withValues(alpha: isActive ? 0.24 : 0.12),
              colors.surfaceElevated,
            );

            return Transform.scale(
              scale: outerScale,
              child: Container(
                width: 148,
                height: 148,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: outerColor,
                  border: Border.all(
                    color: ringBaseColor,
                    width: theme.highContrast ? 2.0 : 1.25,
                  ),
                ),
                child: Container(
                  width: 108,
                  height: 108,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: middleColor,
                    border: Border.all(
                      color: isActive ? ringBaseColor : colors.divider,
                      width: 1.25,
                    ),
                  ),
                  child: child,
                ),
              ),
            );
          },
          child: VynPressable(
            key: const Key('recognition-emblem-btn'),
            semanticLabel: semanticLabel,
            selected: isActive,
            borderRadius: 999,
            onPressed: onTapPrimary,
            child: ExcludeSemantics(
              child: Container(
                width: 68,
                height: 68,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.surfaceElevated,
                  border: Border.all(
                    color: isActive
                        ? (theme.highContrast
                              ? colors.textPrimary
                              : colors.accent)
                        : colors.divider,
                    width: theme.highContrast || isActive ? 2.0 : 1.25,
                  ),
                ),
                child: VynIcon.id(
                  VynIconId.micVocal,
                  size: 30,
                  color: isActive ? colors.accent : colors.textPrimary,
                  excludeFromSemantics: true,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          _phaseHeading(state.phase),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.typography.sectionTitle,
        ),
        if (state.attemptCount > 0) ...[
          const SizedBox(height: 4),
          Text(
            'Attempt ${state.attemptCount} · Route restored ${state.routeRestoredCount}x',
            key: const Key('recognition-attempt-meta'),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.typography.caption.copyWith(
              color: colors.textSecondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }

  static String _phaseHeading(RecognitionPhase phase) => switch (phase) {
    RecognitionPhase.idle => 'Tap to identify a song',
    RecognitionPhase.requestingPermission => 'Checking microphone access…',
    RecognitionPhase.permissionDenied => 'Microphone access is off',
    RecognitionPhase.permanentlyDenied => 'Enable microphone in OS Settings',
    RecognitionPhase.listening => 'Listening…',
    RecognitionPhase.matching => 'Matching audio fingerprint…',
    RecognitionPhase.matched => 'Song recognized',
    RecognitionPhase.noMatch => 'No match found',
    RecognitionPhase.cancelled => 'Recognition cancelled',
    RecognitionPhase.error => 'Recognition unavailable',
  };
}

class _RecognitionDetailPanel extends StatelessWidget {
  const _RecognitionDetailPanel({
    required this.theme,
    required this.state,
    required this.controller,
    required this.onPlayMatch,
    this.onOpenHistory,
  });

  final VynThemeData theme;
  final RecognitionUiState state;
  final RecognitionController controller;
  final VoidCallback onPlayMatch;
  final VoidCallback? onOpenHistory;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    final matched = state.lastMatchedEntry;
    final isBusy =
        state.phase == RecognitionPhase.listening ||
        state.phase == RecognitionPhase.matching ||
        state.phase == RecognitionPhase.requestingPermission;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.errorMessage != null) ...[
          DecoratedBox(
            key: const Key('recognition-error-text'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: colors.error,
                width: theme.highContrast ? 2.0 : 1.25,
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
            key: const Key('recognition-status-text'),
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

        if (state.phase == RecognitionPhase.matched && matched != null) ...[
          DecoratedBox(
            key: const Key('recognition-match-card'),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: theme.highContrast ? colors.textPrimary : colors.accent,
                width: 1.5,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    matched.track.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.songTitle,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    matched.track.artistLine,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.artist,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${matched.sourceLabel} · ${matched.confidencePercent}% match',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.caption.copyWith(
                      color: colors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _RecActionPill(
                        key: const Key('recognition-play-match-btn'),
                        icon: VynIconId.play,
                        label: 'Play track',
                        emphasized: true,
                        onPressed: onPlayMatch,
                      ),
                      if (onOpenHistory != null)
                        _RecActionPill(
                          key: const Key('recognition-open-history-cta'),
                          icon: VynIconId.history,
                          label: 'Recognized History',
                          onPressed: onOpenHistory!,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],

        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            if (isBusy)
              _RecActionPill(
                key: const Key('recognition-cancel-btn'),
                icon: VynIconId.x,
                label: 'Cancel',
                destructive: true,
                onPressed: () => unawaited(controller.cancelRecognition()),
              )
            else if (state.phase == RecognitionPhase.permissionDenied)
              _RecActionPill(
                key: const Key('recognition-retry-permission-btn'),
                icon: VynIconId.micVocal,
                label: 'Allow microphone',
                emphasized: true,
                onPressed: () => unawaited(controller.startRecognition()),
              )
            else if (state.phase == RecognitionPhase.permanentlyDenied) ...[
              _RecActionPill(
                key: const Key('recognition-open-settings-btn'),
                icon: VynIconId.settings,
                label: 'Open OS Settings',
                emphasized: true,
                onPressed: () => unawaited(controller.openOsSettings()),
              ),
              _RecActionPill(
                key: const Key('recognition-recheck-permission-btn'),
                icon: VynIconId.check,
                label: 'Recheck permission',
                onPressed: () =>
                    unawaited(controller.refreshPermissionAfterSettings()),
              ),
            ] else
              _RecActionPill(
                key: const Key('recognition-start-btn'),
                icon: VynIconId.micVocal,
                label: state.attemptCount == 0
                    ? 'Listen for music'
                    : 'Listen again',
                emphasized: true,
                onPressed: () => unawaited(controller.startRecognition()),
              ),
          ],
        ),

        const SizedBox(height: 14),
        Text(
          'Vyn restores your original audio route and playback state automatically when listening finishes or is cancelled. Only verified matches are saved to Recognized History.',
          style: theme.typography.caption.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}

class _RecActionPill extends StatelessWidget {
  const _RecActionPill({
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
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VynIcon.id(
                  icon,
                  size: 18,
                  color: destructive
                      ? colors.error
                      : (emphasized ? colors.accent : colors.textPrimary),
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
