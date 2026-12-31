import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../domain/entities/audio_dsp_entities.dart';
import '../controllers/audio_dsp_controller.dart';
import '../providers/audio_dsp_providers.dart';

/// Audio Equalizer, Sound Effects, Per-Output/Per-Song Profiles & Honest Stream
/// Details screen (`/audio`, `vyn://audio`) (`MIGRATION_PLAN.md` §9, §10.4;
/// `FEATURE_PARITY.md` Audio quality / effects / per-song row).
///
/// - Zero `playbackPositionProvider` coupling (0 rebuilds under 10 Hz ticks).
/// - Zero Material/Cupertino imports; 100% Vyn vector icons + `ExcludeSemantics`.
/// - Truthful format disclosure (never fabricates bitrate/lossless when unmeasured).
/// - Unmasks missing audio output device failure clearly.
class AudioDspScreen extends ConsumerWidget {
  const AudioDspScreen({
    super.key,
    required this.onBack,
  });

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dspState = ref.watch(audioDspControllerProvider);
    final controller = ref.read(audioDspControllerProvider.notifier);
    final currentTrack = ref.watch(
      playbackProvider.select((p) => p.currentTrack),
    );
    final parentTheme = VynTheme.of(context);
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('screen-audio-dsp'),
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
                            key: const Key('audio-dsp-back-btn'),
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
                              'Audio & Equalizer',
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
                        dspState: dspState,
                        controller: controller,
                        currentTrackId: currentTrack?.id,
                        currentTrackTitle: currentTrack?.title,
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
    required AudioDspUiState dspState,
    required AudioDspController controller,
    required String? currentTrackId,
    required String? currentTrackTitle,
  }) {
    final useVerticalHingeSplit = hinge.hasVerticalSplit &&
        hinge.leftPaneWidth >= 200.0 &&
        hinge.rightPaneWidth >= 200.0;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final profile = dspState.editableProfile(trackId: currentTrackId);

    final outputAndScope = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 8),
      child: _buildOutputAndScopePane(
        theme: theme,
        dspState: dspState,
        controller: controller,
        currentTrackId: currentTrackId,
        currentTrackTitle: currentTrackTitle,
      ),
    );

    final eqAndEffects = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildEqualizerCard(
            theme: theme,
            profile: profile,
            controller: controller,
          ),
          const SizedBox(height: 12),
          _buildEffectsCard(
            theme: theme,
            profile: profile,
            controller: controller,
          ),
        ],
      ),
    );

    if (useVerticalHingeSplit) {
      final startPane = SingleChildScrollView(child: outputAndScope);
      final endPane = SingleChildScrollView(child: eqAndEffects);
      final physicalLeft = isRtl ? endPane : startPane;
      final physicalRight = isRtl ? startPane : endPane;
      return Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
          SizedBox(
            key: const Key('audio-dsp-hinge-spacer'),
            width: hinge.hingeWidth,
          ),
          SizedBox(width: hinge.rightPaneWidth, child: physicalRight),
        ],
      );
    }

    return SingleChildScrollView(
      key: const Key('audio-dsp-scroll-view'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [outputAndScope, eqAndEffects],
      ),
    );
  }

  Widget _buildOutputAndScopePane({
    required VynThemeData theme,
    required AudioDspUiState dspState,
    required AudioDspController controller,
    required String? currentTrackId,
    required String? currentTrackTitle,
  }) {
    final colors = theme.colors;
    final snap = dspState.snapshot;
    final activeSource = snap.resolveActiveSourceScope(trackId: currentTrackId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Output route & honest decoder details card.
        VynGlassSurface(
          key: const Key('audio-details-card'),
          role: VynGlassRole.floatingControl,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Output & Signal Details', style: theme.typography.songTitle),
              const SizedBox(height: 4),
              Text(
                dspState.streamDetails.honestFormatSummary,
                key: const Key('audio-honest-format-summary'),
                style: theme.typography.bodySmall.copyWith(
                  color: colors.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Active profile source: ${activeSource.label} · Output: ${snap.activeOutputRoute.label}',
                style: theme.typography.caption.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final route in AudioOutputRouteKind.values)
                    _DspChip(
                      key: Key('audio-route-${route.name}'),
                      label: route.label,
                      selected: snap.activeOutputRoute == route,
                      destructive: !route.isAvailable,
                      onPressed: () =>
                          unawaited(controller.setActiveOutputRoute(route)),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Profile Scope Switcher (Global | This Output | This Song).
        VynGlassSurface(
          key: const Key('audio-scope-switcher'),
          role: VynGlassRole.floatingControl,
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                dspState.editingScope == AudioProfileScope.perTrack &&
                        currentTrackTitle != null
                    ? 'Editing per-song profile · $currentTrackTitle'
                    : 'Editing profile scope',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.caption.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final scope in AudioProfileScope.values)
                    _DspChip(
                      key: Key('audio-scope-${scope.name}'),
                      label: scope.label,
                      selected: dspState.editingScope == scope,
                      onPressed: () => controller.selectEditingScope(scope),
                    ),
                  _DspChip(
                    key: const Key('audio-clear-scope-btn'),
                    label: 'Reset scope',
                    selected: false,
                    onPressed: () =>
                        unawaited(controller.clearCurrentScopeOverride()),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Persistent failure banner whenever audio output is unavailable —
        // cannot be masked by dismissing notices or editing EQ controls.
        if (dspState.isOutputMissing) ...[
          const SizedBox(height: 10),
          DecoratedBox(
            key: const Key('audio-missing-output-banner'),
            decoration: BoxDecoration(
              color: colors.surfaceElevated,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: colors.error,
                width: theme.highContrast ? 1.5 : 1.0,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Text(
                'No audio output device detected. Reconnect headphones, Bluetooth, or speaker to output audio.',
                style: theme.typography.bodySmall.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
        ],

        if (dspState.errorMessage != null && !dspState.isOutputMissing) ...[
          const SizedBox(height: 10),
          _DspBanner(
            key: const Key('audio-dsp-error-banner'),
            message: dspState.errorMessage!,
            isError: true,
            onDismiss: controller.dismissNotice,
          ),
        ] else if (dspState.noticeMessage != null) ...[
          const SizedBox(height: 10),
          _DspBanner(
            key: const Key('audio-dsp-notice-banner'),
            message: dspState.noticeMessage!,
            isError: false,
            onDismiss: controller.dismissNotice,
          ),
        ],
      ],
    );
  }

  Widget _buildEqualizerCard({
    required VynThemeData theme,
    required AudioProfileEntity profile,
    required AudioDspController controller,
  }) {
    final colors = theme.colors;

    return DecoratedBox(
      key: const Key('audio-eq-card'),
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
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('10-Band Equalizer', style: theme.typography.sectionTitle),
                _DspChip(
                  key: const Key('audio-eq-toggle'),
                  label: profile.eqEnabled ? 'EQ: On' : 'EQ: Off',
                  selected: profile.eqEnabled,
                  onPressed: () => unawaited(controller.toggleEqEnabled()),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final preset in EqPresetEntity.builtInPresets)
                  _DspChip(
                    key: Key('audio-eq-preset-${preset.id}'),
                    label: preset.name,
                    selected:
                        profile.eqEnabled && profile.activePresetId == preset.id,
                    onPressed: () => unawaited(controller.applyEqPreset(preset)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < kEqBandFrequenciesHz.length; i++) ...[
              _EqBandRow(
                bandIndex: i,
                freqHz: kEqBandFrequenciesHz[i],
                gainDb: i < profile.bandGainsDb.length
                    ? profile.bandGainsDb[i]
                    : 0.0,
                eqEnabled: profile.eqEnabled,
                onNudge: (delta) {
                  final current = i < profile.bandGainsDb.length
                      ? profile.bandGainsDb[i]
                      : 0.0;
                  unawaited(controller.setBandGain(i, current + delta));
                },
              ),
              if (i + 1 < kEqBandFrequenciesHz.length) const SizedBox(height: 6),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEffectsCard({
    required VynThemeData theme,
    required AudioProfileEntity profile,
    required AudioDspController controller,
  }) {
    final colors = theme.colors;

    return DecoratedBox(
      key: const Key('audio-effects-card'),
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
            Text('Effects & Normalization', style: theme.typography.sectionTitle),
            const SizedBox(height: 10),
            Text(
              'Playback speed (${profile.speed.toStringAsFixed(2)}×)',
              style: theme.typography.songTitle.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final spd in const [0.75, 1.0, 1.25, 1.5])
                  _DspChip(
                    key: Key('audio-speed-${(spd * 100).round()}'),
                    label: '${spd}x',
                    selected: (profile.speed - spd).abs() < 0.01,
                    onPressed: () => unawaited(
                      controller.mutateActiveProfile(
                        (p) => p.copyWith(speed: spd),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Pitch (${profile.pitchSemitones >= 0 ? "+" : ""}${profile.pitchSemitones.toStringAsFixed(0)} st)',
              style: theme.typography.songTitle.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final st in const [-2.0, -1.0, 0.0, 1.0, 2.0])
                  _DspChip(
                    key: Key('audio-pitch-${st.round()}'),
                    label: '${st > 0 ? "+" : ""}${st.round()} st',
                    selected: (profile.pitchSemitones - st).abs() < 0.01,
                    onPressed: () => unawaited(
                      controller.mutateActiveProfile(
                        (p) => p.copyWith(pitchSemitones: st),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Spatial & Room Controls', style: theme.typography.songTitle),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _DspChip(
                  key: const Key('audio-effect-reverb'),
                  label: profile.reverbMix > 0
                      ? 'Reverb: ${(profile.reverbMix * 100).round()}%'
                      : 'Reverb: Off',
                  selected: profile.reverbMix > 0,
                  onPressed: () => unawaited(
                    controller.mutateActiveProfile(
                      (p) => p.copyWith(reverbMix: p.reverbMix > 0 ? 0.0 : 0.35),
                    ),
                  ),
                ),
                _DspChip(
                  key: const Key('audio-effect-crossfeed'),
                  label: profile.crossfeed > 0
                      ? 'Crossfeed: ${(profile.crossfeed * 100).round()}%'
                      : 'Crossfeed: Off',
                  selected: profile.crossfeed > 0,
                  onPressed: () => unawaited(
                    controller.mutateActiveProfile(
                      (p) => p.copyWith(crossfeed: p.crossfeed > 0 ? 0.0 : 0.4),
                    ),
                  ),
                ),
                _DspChip(
                  key: const Key('audio-effect-mono'),
                  label: profile.monoAudio ? 'Mono: On' : 'Mono: Off',
                  selected: profile.monoAudio,
                  onPressed: () => unawaited(
                    controller.mutateActiveProfile(
                      (p) => p.copyWith(monoAudio: !p.monoAudio),
                    ),
                  ),
                ),
                _DspChip(
                  key: const Key('audio-effect-night'),
                  label: profile.nightMode ? 'Night mode: On' : 'Night mode: Off',
                  selected: profile.nightMode,
                  onPressed: () => unawaited(
                    controller.mutateActiveProfile(
                      (p) => p.copyWith(nightMode: !p.nightMode),
                    ),
                  ),
                ),
                _DspChip(
                  key: const Key('audio-effect-balance'),
                  label: profile.balance == 0
                      ? 'Balance: Center'
                      : (profile.balance < 0
                            ? 'Balance: Left'
                            : 'Balance: Right'),
                  selected: profile.balance != 0,
                  onPressed: () => unawaited(
                    controller.mutateActiveProfile((p) {
                      final next = p.balance < 0
                          ? 0.0
                          : (p.balance == 0 ? 0.5 : -0.5);
                      return p.copyWith(balance: next);
                    }),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Loudness normalization', style: theme.typography.songTitle),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final mode in AudioNormalizationMode.values)
                  _DspChip(
                    key: Key('audio-norm-${mode.name}'),
                    label: mode.label,
                    selected: profile.normalization == mode,
                    onPressed: () => unawaited(
                      controller.mutateActiveProfile(
                        (p) => p.copyWith(normalization: mode),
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

class _EqBandRow extends StatelessWidget {
  const _EqBandRow({
    required this.bandIndex,
    required this.freqHz,
    required this.gainDb,
    required this.eqEnabled,
    required this.onNudge,
  });

  final int bandIndex;
  final int freqHz;
  final double gainDb;
  final bool eqEnabled;
  final ValueChanged<double> onNudge;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final freqLabel = freqHz >= 1000 ? '${freqHz ~/ 1000} kHz' : '$freqHz Hz';
    final dbLabel =
        '${gainDb >= 0 ? "+" : ""}${gainDb.toStringAsFixed(1)} dB';
    final normalized = ((gainDb - AudioProfileEntity.minBandDb) /
            (AudioProfileEntity.maxBandDb - AudioProfileEntity.minBandDb))
        .clamp(0.0, 1.0);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.divider),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '$freqLabel · $dbLabel',
                  style: theme.typography.timestamp.copyWith(
                    color: eqEnabled ? colors.textPrimary : colors.textSecondary,
                  ),
                ),
                Wrap(
                  spacing: 4,
                  children: [
                    _BandStepBtn(
                      key: Key('eq-band-$bandIndex-minus'),
                      label: '-1.5',
                      semanticLabel: 'Decrease $freqLabel by 1.5 dB',
                      onPressed: () => onNudge(-1.5),
                    ),
                    _BandStepBtn(
                      key: Key('eq-band-$bandIndex-plus'),
                      label: '+1.5',
                      semanticLabel: 'Increase $freqLabel by 1.5 dB',
                      onPressed: () => onNudge(1.5),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: ColoredBox(
                color: colors.surface,
                child: SizedBox(
                  height: 5,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FractionallySizedBox(
                      widthFactor: normalized,
                      child: ColoredBox(
                        color: eqEnabled ? colors.accent : colors.divider,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BandStepBtn extends StatelessWidget {
  const _BandStepBtn({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.onPressed,
  });

  final String label;
  final String semanticLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    return VynPressable(
      semanticLabel: semanticLabel,
      borderRadius: 999,
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: colors.divider),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: theme.typography.timestamp.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DspChip extends StatelessWidget {
  const _DspChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.destructive = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final borderColor = destructive && selected
        ? colors.error
        : (selected
              ? (theme.highContrast ? colors.textPrimary : colors.accent)
              : colors.divider);

    return VynPressable(
      selected: selected,
      semanticLabel: label,
      borderRadius: 999,
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? colors.surfaceElevated : colors.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: borderColor,
              width: (selected || theme.highContrast) ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.caption.copyWith(
                color: selected ? colors.textPrimary : colors.textSecondary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DspBanner extends StatelessWidget {
  const _DspBanner({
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
