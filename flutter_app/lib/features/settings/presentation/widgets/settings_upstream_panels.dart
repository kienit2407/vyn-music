import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/design_system.dart';
import '../../../audio/data/services/sing_vocal_service.dart';
import '../../../audio/domain/entities/sing_entities.dart';
import '../../domain/entities/advanced_upstream_settings.dart';
import '../providers/settings_providers.dart';

/// 3 Quick Visual Looks (`aeri-mobile Look.kt`: Pure Black / Material You /
/// Liquid Glass) placed cleanly above the 30 bundled JSON theme presets.
class VynQuickLookSelector extends ConsumerWidget {
  const VynQuickLookSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final activeLook = ref.watch(
      advancedUpstreamSettingsProvider.select((s) => s.quickLook),
    );
    final upstreamCtrl = ref.read(advancedUpstreamSettingsProvider.notifier);
    final settingsCtrl = ref.read(settingsControllerProvider.notifier);

    return Column(
      key: const Key('vyn-quick-look-selector'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('Quick look', style: theme.typography.songTitle),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final look in VynQuickLook.values)
              VynPressable(
                key: Key('quick-look-${look.name}'),
                selected: activeLook == look,
                semanticLabel: '${look.label}: ${look.subtitle}',
                borderRadius: 12,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                onPressed: () {
                  VynHaptics.selection();
                  upstreamCtrl.setQuickLook(look);
                  settingsCtrl.setThemePreset(look.defaultPresetId);
                },
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: activeLook == look
                        ? theme.colors.accent.withValues(alpha: 0.18)
                        : theme.colors.surfaceElevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: activeLook == look
                          ? theme.colors.accent
                          : theme.colors.divider,
                      width: activeLook == look ? 1.5 : 1.0,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          look.label,
                          style: theme.typography.songTitle.copyWith(
                            fontSize: 13.5,
                            color: activeLook == look
                                ? theme.colors.accent
                                : theme.colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          look.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.caption,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
      ],
    );
  }
}

/// Instant App Language Picker (`aeri-mobile #132`, zero restart required).
class VynLanguagePickerCard extends ConsumerWidget {
  const VynLanguagePickerCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final selected = ref.watch(
      advancedUpstreamSettingsProvider.select((s) => s.appLanguageCode),
    );
    final ctrl = ref.read(advancedUpstreamSettingsProvider.notifier);

    return DecoratedBox(
      key: const Key('vyn-language-picker-card'),
      decoration: BoxDecoration(
        color: theme.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colors.divider),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('App language', style: theme.typography.songTitle),
            const SizedBox(height: 4),
            Text(
              'Applies immediately without restarting Vyn.',
              style: theme.typography.caption,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final lang in VynLanguageOption.supported)
                  VynPressable(
                    key: Key('lang-option-${lang.code}'),
                    selected: selected == lang.code,
                    semanticLabel: 'Language ${lang.nativeLabel}',
                    borderRadius: 999,
                    onPressed: () {
                      VynHaptics.selection();
                      ctrl.setLanguage(lang.code);
                    },
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: selected == lang.code
                            ? theme.colors.accent.withValues(alpha: 0.2)
                            : theme.colors.surfaceElevated,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: selected == lang.code
                              ? theme.colors.accent
                              : theme.colors.divider,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Text(
                          lang.nativeLabel,
                          style: theme.typography.bodySmall.copyWith(
                            color: selected == lang.code
                                ? theme.colors.accent
                                : theme.colors.textPrimary,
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

/// Consolidated panel for merged Desktop + Mobile opt-in features:
/// Sing (Vocal Reduction), Podcasts toggle, Smart Shuffle, Prefetch, Visualizer,
/// Animated Video Covers (Wi-Fi only), BYOS Custom Audio Sources & Proxy/VPN.
class VynAdvancedUpstreamControlsCard extends ConsumerWidget {
  const VynAdvancedUpstreamControlsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final s = ref.watch(advancedUpstreamSettingsProvider);
    final ctrl = ref.read(advancedUpstreamSettingsProvider.notifier);
    final sing = ref.watch(singVocalControllerProvider);
    final singCtrl = ref.read(singVocalControllerProvider.notifier);

    Widget toggleRow({
      required Key key,
      required String title,
      required String subtitle,
      required bool value,
      required ValueChanged<bool> onChanged,
    }) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: VynPressable(
          key: key,
          selected: value,
          semanticLabel: '$title: ${value ? "On" : "Off"}',
          borderRadius: 12,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          onPressed: () {
            VynHaptics.selection();
            onChanged(!value);
          },
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: theme.typography.songTitle),
                    const SizedBox(height: 2),
                    Text(subtitle, style: theme.typography.caption),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                value ? 'ON' : 'OFF',
                style: theme.typography.caption.copyWith(
                  color: value
                      ? theme.colors.accent
                      : theme.colors.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return DecoratedBox(
      key: const Key('vyn-advanced-upstream-panel'),
      decoration: BoxDecoration(
        color: theme.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colors.divider),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Unified Desktop + Mobile Features',
              style: theme.typography.songTitle,
            ),
            const SizedBox(height: 10),
            toggleRow(
              key: const Key('toggle-show-podcasts'),
              title: 'Show Podcasts tab in Library',
              subtitle: 'Hidden by default; enable to browse shows & episodes.',
              value: s.showPodcastsTab,
              onChanged: ctrl.setShowPodcastsTab,
            ),
            toggleRow(
              key: const Key('toggle-smart-shuffle'),
              title: 'Smart Shuffle',
              subtitle: 'Interleave similar recommended tracks into shuffled queues.',
              value: s.smartShuffleEnabled,
              onChanged: ctrl.setSmartShuffleEnabled,
            ),
            toggleRow(
              key: const Key('toggle-prefetch-next'),
              title: 'Prefetch next track',
              subtitle: 'Pre-resolve the next stream for instant skips.',
              value: s.prefetchNextTrack,
              onChanged: ctrl.setPrefetchNextTrack,
            ),
            toggleRow(
              key: const Key('toggle-visualizer'),
              title: 'Now Playing audio visualizer',
              subtitle: 'Opt-in; pauses automatically when idle or Reduce Motion is on.',
              value: s.visualizerEnabled,
              onChanged: ctrl.setVisualizerEnabled,
            ),
            toggleRow(
              key: const Key('toggle-animated-covers'),
              title: 'Animated video covers (Wi-Fi only)',
              subtitle: 'Off by default to conserve battery and mobile data.',
              value: s.animatedVideoCovers,
              onChanged: ctrl.setAnimatedVideoCovers,
            ),
            toggleRow(
              key: const Key('toggle-vpn-backup-stream'),
              title: 'VPN Backup Stream',
              subtitle: 'Fallback stream negotiation when YouTube blocks VPNs.',
              value: s.vpnBackupStreamEnabled,
              onChanged: ctrl.setVpnBackupStreamEnabled,
            ),
            const SizedBox(height: 8),
            Text(
              'Sing · Vocal Reduction (${sing.vocalLevelPercent}% vocal)',
              style: theme.typography.songTitle,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final mode in SingVocalMode.values)
                  VynPressable(
                    key: Key('sing-mode-${mode.name}'),
                    selected: sing.mode == mode,
                    semanticLabel: 'Sing mode ${mode.label}',
                    borderRadius: 999,
                    onPressed: () {
                      VynHaptics.selection();
                      singCtrl.setMode(mode);
                    },
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: sing.mode == mode
                            ? theme.colors.accent.withValues(alpha: 0.2)
                            : theme.colors.surfaceElevated,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: sing.mode == mode
                              ? theme.colors.accent
                              : theme.colors.divider,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Text(mode.label, style: theme.typography.bodySmall),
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
