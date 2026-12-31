import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/design_system.dart';
import '../../domain/entities/advanced_player_entities.dart';
import '../providers/advanced_player_providers.dart';

/// Expandable Liquid Glass playback tools panel inside `NowPlayingScreen`
/// covering A–B Repeat, Sleep Timer, Skip Silence, Gapless, Quality preference,
/// and optional Hide Metadata (`MIGRATION_PLAN.md` §10.2 & §10.4).
///
/// Zero `playbackPositionProvider` subscription: A/B points sample live clock
/// on tap only (`ref.read`), guaranteeing 0 rebuilds under 10 Hz position ticks.
class VynPlaybackToolsPanel extends ConsumerWidget {
  const VynPlaybackToolsPanel({
    super.key,
    required this.onClose,
    this.onOpenAudioDsp,
  });

  final VoidCallback onClose;
  final VoidCallback? onOpenAudioDsp;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final adv = ref.watch(advancedPlaybackProvider);
    final controller = ref.read(advancedPlaybackProvider.notifier);
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final loop = adv.abRepeat;

    return VynGlassSurface(
      key: const Key('now-playing-tools-panel'),
      role: VynGlassRole.sheet,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Playback tools',
                  style: theme.typography.sectionTitle,
                ),
              ),
              VynPressable(
                key: const Key('playback-tools-close'),
                semanticLabel: 'Close playback tools',
                borderRadius: 999,
                onPressed: onClose,
                child: VynIcon.id(
                  VynIconId.x,
                  size: 18,
                  color: colors.textPrimary,
                  excludeFromSemantics: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // A–B Repeat controls (`Action::LoopStart`, `LoopEnd`, `LoopClear`).
          Text('A–B Repeat', style: theme.typography.songTitle),
          const SizedBox(height: 4),
          Text(
            loop == null
                ? 'Loop any section on the current track.'
                : (loop.isActiveLoop
                      ? 'Active loop: ${_fmt(loop.startMs)} – ${_fmt(loop.endMs!)}'
                      : 'Point A set at ${_fmt(loop.startMs)} — tap Set B to start looping.'),
            key: const Key('ab-loop-status-text'),
            style: theme.typography.caption.copyWith(
              color: colors.textSecondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _ToolChip(
                key: const Key('ab-loop-set-a'),
                label: 'Set A',
                selected: loop != null,
                onPressed: controller.setLoopStartA,
              ),
              _ToolChip(
                key: const Key('ab-loop-set-b'),
                label: 'Set B',
                selected: loop?.isActiveLoop ?? false,
                onPressed: controller.setLoopEndB,
              ),
              if (loop != null)
                _ToolChip(
                  key: const Key('ab-loop-clear'),
                  label: 'Clear A–B',
                  selected: false,
                  onPressed: controller.clearAbLoop,
                ),
            ],
          ),

          const SizedBox(height: 12),

          // Sleep Timer presets.
          Text('Sleep timer', style: theme.typography.songTitle),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final preset in SleepTimerPreset.values)
                _ToolChip(
                  key: Key('sleep-timer-${preset.name}'),
                  label: preset.label,
                  selected: adv.sleepTimer == preset,
                  onPressed: () => controller.setSleepTimer(preset),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _ToolChip(
                key: const Key('sleep-timer-fade-toggle'),
                label: adv.sleepTimerFadeOut
                    ? 'Fade out: On'
                    : 'Fade out: Off',
                selected: adv.sleepTimerFadeOut,
                onPressed: () =>
                    controller.setSleepTimerFadeOut(!adv.sleepTimerFadeOut),
              ),
              _ToolChip(
                key: const Key('playback-skip-silence-toggle'),
                label: adv.skipSilence ? 'Skip silence: On' : 'Skip silence: Off',
                selected: adv.skipSilence,
                onPressed: () => controller.setSkipSilence(!adv.skipSilence),
              ),
              _ToolChip(
                key: const Key('playback-gapless-toggle'),
                label: adv.gaplessPlayback ? 'Gapless: On' : 'Gapless: Off',
                selected: adv.gaplessPlayback,
                onPressed: () =>
                    controller.setGaplessPlayback(!adv.gaplessPlayback),
              ),
              _ToolChip(
                key: const Key('playback-hide-meta-toggle'),
                label: adv.hideSecondaryMetadata
                    ? 'Hide details: On'
                    : 'Hide details: Off',
                selected: adv.hideSecondaryMetadata,
                onPressed: () => controller.setHideSecondaryMetadata(
                  !adv.hideSecondaryMetadata,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Honest Audio Quality preference.
          Text('Audio quality preference', style: theme.typography.songTitle),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final q in AudioQualityPreference.values)
                _ToolChip(
                  key: Key('audio-quality-${q.name}'),
                  label: q.label,
                  selected: adv.qualityPreference == q,
                  onPressed: () => controller.setQualityPreference(q),
                ),
            ],
          ),

          if (onOpenAudioDsp != null) ...[
            const SizedBox(height: 12),
            _ToolChip(
              key: const Key('playback-tools-open-dsp'),
              label: 'Equalizer, Effects & Audio Details',
              selected: true,
              onPressed: onOpenAudioDsp!,
            ),
          ],
        ],
      ),
    );
  }

  static String _fmt(int ms) {
    final s = (ms / 1000).floor();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }
}

class _ToolChip extends StatelessWidget {
  const _ToolChip({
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
      borderRadius: 999,
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? colors.surfaceElevated : colors.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? (theme.highContrast ? colors.textPrimary : colors.accent)
                  : colors.divider,
              width: selected ? 1.5 : 1.0,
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
