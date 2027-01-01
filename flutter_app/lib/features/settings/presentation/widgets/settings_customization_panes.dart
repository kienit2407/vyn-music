import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/design_system.dart';
import '../../domain/entities/settings_appearance.dart';
import '../controllers/theme_library.dart';
import '../providers/settings_providers.dart';
import 'settings_common_widgets.dart';
import 'settings_upstream_panels.dart';

// ---- Themes ----------------------------------------------------------------

/// `SettingsTab::Themes` — 30 bundled Vyn presets, custom selection, and
/// lossless JSON import/export with honest marketplace policy.
class ThemesSettingsPane extends ConsumerStatefulWidget {
  const ThemesSettingsPane({super.key});

  @override
  ConsumerState<ThemesSettingsPane> createState() => _ThemesSettingsPaneState();
}

class _ThemesSettingsPaneState extends ConsumerState<ThemesSettingsPane> {
  late final TextEditingController _importController;
  late final FocusNode _importFocus;
  String? _localMessage;
  bool _localError = false;

  @override
  void initState() {
    super.initState();
    _importController = TextEditingController();
    _importFocus = FocusNode();
  }

  @override
  void dispose() {
    _importFocus.dispose();
    _importController.dispose();
    super.dispose();
  }

  void _showLocal(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _localMessage = message;
      _localError = error;
    });
  }

  Future<void> _copyThemeJson(VynThemePreset preset) async {
    final json = preset.toExportJson();
    try {
      await Clipboard.setData(ClipboardData(text: json));
      _showLocal(
        'Copied ${preset.name} JSON (${json.length} characters) to the clipboard.',
      );
    } catch (_) {
      _showLocal(
        'Clipboard is unavailable in this environment. The lossless theme JSON '
        'is preserved by the theme library.',
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final uiState = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final appearance = uiState.snapshot.appearance;
    final bundledAsync = ref.watch(bundledPresetsProvider);
    final bundled = bundledAsync.valueOrNull ?? [VynThemePreset.fallbackDefault];
    final customPresets = ThemeLibrary.customPresets(
      appearance.customThemeJson,
    );
    final allPresets = ThemeLibrary.combined(
      bundled: bundled,
      customThemeJson: appearance.customThemeJson,
    );
    final active = ThemeLibrary.resolve(
      appearance.selectedThemePresetId,
      bundled: bundled,
      customThemeJson: appearance.customThemeJson,
    );
    final activeIsCustom = !VynPresetRegistry.bundledPresetIds.contains(
      active.id,
    );

    final titleInk = vynSettingsInk(theme, theme.colors.textPrimary);
    final bodyInk = vynSettingsInk(theme, theme.colors.textSecondary);
    final inputInk = vynSettingsInk(theme, theme.colors.textPrimary);
    final activeAccent = _presetSwatch(active, theme);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const VynQuickLookSelector(),
        const SettingsSectionHeading(
          title: 'Active theme',
          subtitle: 'Every preset is preserved losslessly, including unknown and community fields.',
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colors.surface,
            borderRadius: BorderRadius.circular(
              theme.radii.card.clamp(12.0, 20.0),
            ),
            border: Border.all(color: theme.colors.divider, width: 1.0),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: activeAccent,
                        borderRadius: BorderRadius.circular(10.0),
                        border: Border.all(
                          color: theme.colors.divider,
                          width: 1.0,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Semantics(
                        container: true,
                        label:
                            'Active theme: ${active.name}'
                            '${active.creators.isNotEmpty ? ' by ${active.creators.join(', ')}' : ''}',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              active.name,
                              style: theme.typography.body.copyWith(
                                color: titleInk,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${active.id}'
                              '${active.creators.isNotEmpty ? ' · ${active.creators.join(', ')}' : ''}',
                              style: theme.typography.caption.copyWith(
                                color: bodyInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (activeIsCustom) ...[
                      const SizedBox(width: 8),
                      const _TinyBadge(label: 'Custom'),
                    ],
                  ],
                ),
                if (active.blurb.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    active.blurb,
                    style: theme.typography.bodySmall.copyWith(color: bodyInk),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8.0,
                  runSpacing: 8.0,
                  children: [
                    _PaneButton(
                      buttonKey: const Key('settings-theme-export-button'),
                      label: 'Copy theme JSON',
                      semanticLabel: 'Copy active theme JSON losslessly',
                      filled: true,
                      onPressed: () => _copyThemeJson(active),
                    ),
                    if (activeIsCustom)
                      _PaneButton(
                        buttonKey: const Key('settings-theme-edit-custom'),
                        label: 'Edit JSON',
                        semanticLabel: 'Load custom theme JSON for editing',
                        onPressed: () {
                          _importController.text = active.toExportJson();
                          _showLocal(
                            'Loaded ${active.id} JSON into the editor. Import to '
                            'save your changes.',
                          );
                          _importFocus.requestFocus();
                        },
                      ),
                    if (activeIsCustom)
                      _PaneButton(
                        buttonKey: const Key('settings-theme-delete-custom'),
                        label: 'Delete custom',
                        semanticLabel: 'Delete custom theme ${active.id}',
                        onPressed: () async {
                          final ok = await controller.deleteCustomTheme(
                            active.id,
                          );
                          if (!mounted) return;
                          if (ok) _importController.clear();
                        },
                      ),
                  ],
                ),
                if (_localMessage != null) ...[
                  const SizedBox(height: 12),
                  SettingsInlineBanner(
                    message: _localMessage!,
                    tone: _localError
                        ? SettingsBannerTone.error
                        : SettingsBannerTone.info,
                    onDismiss: () => setState(() => _localMessage = null),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const SettingsInlineBanner(
          message:
              'Theme Marketplace is not available offline in this build. You can '
              'import theme JSON you already have and export any installed theme '
              'without losing fields.',
          tone: SettingsBannerTone.policy,
        ),
        SettingsSectionHeading(
          title: 'Theme presets',
          subtitle:
              '30 bundled Vyn presets plus ${customPresets.length} custom '
              '${customPresets.length == 1 ? 'theme' : 'themes'}.',
        ),
        for (final preset in allPresets)
          Padding(
            padding: const EdgeInsets.only(bottom: 6.0),
            child: _ThemePresetTile(
              preset: preset,
              selected: preset.id == active.id,
              custom: !VynPresetRegistry.bundledPresetIds.contains(preset.id),
              swatch: _presetSwatch(preset, theme),
              onTap: () => controller.setThemePreset(preset.id),
            ),
          ),
        const SettingsSectionHeading(
          title: 'Import & edit JSON',
          subtitle:
              'Paste a theme JSON object. Custom IDs must be unique and not '
              'shadow bundled presets. Unknown fields are kept on export.',
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colors.surface,
            borderRadius: BorderRadius.circular(12.0),
            border: Border.all(color: theme.colors.divider, width: 1.0),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10.0),
            child: Semantics(
              label: 'Theme JSON editor',
              textField: true,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 112.0),
                child: EditableText(
                  key: const Key('settings-theme-import-field'),
                  controller: _importController,
                  focusNode: _importFocus,
                  maxLines: 6,
                  style: theme.typography.bodySmall.copyWith(color: inputInk),
                  cursorColor: theme.colors.accent,
                  backgroundCursorColor: theme.colors.surfaceElevated,
                  selectionColor: theme.colors.accent.withValues(alpha: 0.30),
                  keyboardAppearance: theme.colors.brightness,
                  onChanged: (_) {
                    if (_localMessage != null) {
                      setState(() => _localMessage = null);
                    }
                  },
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8.0,
          runSpacing: 8.0,
          children: [
            _PaneButton(
              buttonKey: const Key('settings-theme-import-button'),
              label: 'Import theme JSON',
              semanticLabel: 'Import theme JSON and select it',
              filled: true,
              onPressed: () async {
                final ok = await controller.importCustomTheme(
                  _importController.text,
                );
                if (!mounted) return;
                if (ok) {
                  _importController.clear();
                  _showLocal('Imported theme JSON losslessly.');
                } else {
                  setState(() => _localMessage = null);
                }
              },
            ),
            _PaneButton(
              buttonKey: const Key('settings-theme-clear-button'),
              label: 'Clear editor',
              semanticLabel: 'Clear theme JSON editor',
              onPressed: () {
                _importController.clear();
                setState(() => _localMessage = null);
              },
            ),
          ],
        ),
      ],
    );
  }
}

Color _presetSwatch(VynThemePreset preset, VynThemeData theme) {
  final accent = preset.accent.trim();
  if (accent.startsWith('#')) {
    final parsed = VynContrastUtils.parseHex(accent);
    if (parsed != null) return parsed;
  }
  final solid = VynContrastUtils.parseHex(preset.background.solid);
  return solid ?? theme.colors.accent;
}

class _ThemePresetTile extends StatelessWidget {
  const _ThemePresetTile({
    required this.preset,
    required this.selected,
    required this.custom,
    required this.swatch,
    required this.onTap,
  });

  final VynThemePreset preset;
  final bool selected;
  final bool custom;
  final Color swatch;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final titleInk = vynSettingsInk(
      theme,
      theme.colors.textPrimary,
      onAccentMuted: true,
    );
    final bodyInk = vynSettingsInk(
      theme,
      theme.colors.textSecondary,
      onAccentMuted: true,
    );
    final checkInk = vynSettingsInk(
      theme,
      theme.colors.accent,
      onAccentMuted: true,
    );
    final radius = theme.radii.panel.clamp(10.0, 18.0);

    return VynPressable(
      key: Key('settings-theme-preset-${preset.id}'),
      semanticLabel: '${preset.name} theme${custom ? ', custom' : ''}',
      selected: selected,
      borderRadius: radius,
      padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 3.0),
      onPressed: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? theme.colors.accentMuted : const Color(0x00000000),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: selected ? theme.colors.accent : theme.colors.divider,
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10.0),
          child: ExcludeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: swatch,
                    borderRadius: BorderRadius.circular(8.0),
                    border: Border.all(color: theme.colors.divider, width: 1.0),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Flexible(
                            child: Text(
                              preset.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.body.copyWith(
                                color: titleInk,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                          if (custom) ...[
                            const SizedBox(width: 6),
                            const _TinyBadge(label: 'Custom'),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${preset.id}'
                        '${preset.creators.isNotEmpty ? ' · ${preset.creators.join(', ')}' : ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.caption.copyWith(
                          color: bodyInk,
                        ),
                      ),
                      if (preset.blurb.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          preset.blurb,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.caption.copyWith(
                            color: bodyInk,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 8),
                  VynIcon.id(
                    VynIconId.check,
                    size: 18.0,
                    color: checkInk,
                    excludeFromSemantics: true,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TinyBadge extends StatelessWidget {
  const _TinyBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final ink = vynSettingsInk(
      theme,
      theme.colors.accent,
      onAccentMuted: true,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colors.accentMuted,
        borderRadius: BorderRadius.circular(999.0),
        border: Border.all(color: theme.colors.divider, width: 1.0),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7.0, vertical: 2.0),
        child: ExcludeSemantics(
          child: Text(
            label,
            style: theme.typography.caption.copyWith(
              color: ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

// ---- Appearance ------------------------------------------------------------

/// `SettingsTab::Appearance` — five original fonts, brightness, Liquid Glass
/// transparency, High Contrast, Reduce Motion, animation speed, font scale,
/// and Now Playing layout preferences.
class AppearanceSettingsPane extends ConsumerWidget {
  const AppearanceSettingsPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uiState = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final appearance = uiState.snapshot.appearance;
    final nowPlaying = uiState.snapshot.nowPlayingAppearance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeading(
          title: 'Typeface',
          subtitle:
              'Five original Vyn font families. Theme font follows the active '
              'preset; licenses are bundled with the app.',
        ),
        SettingsChoiceChipGroup<SettingsFontChoice?>(
          options: <SettingsFontChoice?>[
            null,
            ...SettingsFontChoice.values,
          ],
          labelFor: (font) => font?.displayName ?? 'Theme font',
          selected: appearance.fontOverride,
          onSelected: (font) => controller.setFontOverride(font),
        ),
        const SettingsSectionHeading(
          title: 'Brightness',
          subtitle: 'Choose the palette brightness for Vyn.',
        ),
        SettingsChoiceChipGroup<SettingsBrightnessMode>(
          options: SettingsBrightnessMode.values,
          labelFor: (mode) => mode.label,
          selected: appearance.brightnessMode,
          onSelected: controller.setBrightnessMode,
        ),
        const SettingsSectionHeading(
          title: 'Transparency, contrast & motion',
          subtitle:
              'Liquid Glass transparency, WCAG AAA contrast, and animation '
              'preferences. OS accessibility settings still apply on top.',
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 6.0),
          child: SettingsToggleRow(
            key: const Key('settings-toggle-reduced-transparency'),
            title: 'Reduced Transparency',
            subtitle:
                'Use solid surfaces instead of Liquid Glass translucency',
            value: appearance.reducedTransparency,
            onChanged: controller.setReducedTransparency,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 6.0),
          child: SettingsToggleRow(
            key: const Key('settings-toggle-high-contrast'),
            title: 'High Contrast',
            subtitle: 'Target WCAG AAA (7:1) contrast on every surface',
            value: appearance.highContrast,
            onChanged: controller.setHighContrast,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 6.0),
          child: SettingsToggleRow(
            key: const Key('settings-toggle-reduce-motion'),
            title: 'Reduce Motion',
            subtitle: 'Minimize transitions and decorative animation',
            value: appearance.reduceMotion,
            onChanged: controller.setReduceMotion,
          ),
        ),
        const SettingsSectionHeading(
          title: 'Animation speed',
          subtitle: 'Scales Vyn motion; Reduce Motion always takes precedence.',
        ),
        SettingsChoiceChipGroup<double>(
          options: const [0.5, 0.75, 1.0, 1.25, 1.5],
          labelFor: (speed) => '${speed}x',
          selected: appearance.animationSpeed,
          onSelected: controller.setAnimationSpeed,
        ),
        const SettingsSectionHeading(
          title: 'Font scale',
          subtitle:
              'Applies once to app typography; OS accessibility text scaling '
              'still stacks on top without compounding.',
        ),
        SettingsChoiceChipGroup<double>(
          options: const [0.85, 1.0, 1.15, 1.3, 1.5],
          labelFor: (scale) =>
              scale == 1.0 ? 'Default (1.0x)' : '${scale}x',
          selected: appearance.appFontScale,
          onSelected: controller.setAppFontScale,
        ),
        const SettingsSectionHeading(
          title: 'Now Playing',
          subtitle: 'Layout and metadata on the Now Playing screen.',
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 6.0),
          child: SettingsToggleRow(
            key: const Key('settings-toggle-hide-secondary'),
            title: 'Hide secondary metadata',
            subtitle: 'Show only the primary title line while playing',
            value: nowPlaying.hideSecondaryMetadata,
            onChanged: controller.setHideSecondaryMetadata,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 6.0),
          child: SettingsToggleRow(
            key: const Key('settings-toggle-wrap-long-titles'),
            title: 'Wrap long titles',
            subtitle: 'Allow long track titles to wrap instead of truncating',
            value: nowPlaying.wrapLongTitles,
            onChanged: controller.setWrapLongTitles,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 6.0),
          child: SettingsToggleRow(
            key: const Key('settings-toggle-show-playback-source'),
            title: 'Show playback source',
            subtitle: 'Display where the current stream is playing from',
            value: nowPlaying.showPlaybackSource,
            onChanged: controller.setShowPlaybackSource,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 6.0),
          child: SettingsToggleRow(
            key: const Key('settings-toggle-compact-density'),
            title: 'Compact density',
            subtitle: 'Tighten spacing in Now Playing controls',
            value: nowPlaying.compactDensity,
            onChanged: controller.setCompactDensity,
          ),
        ),
      ],
    );
  }
}

// ---- App Icon --------------------------------------------------------------

/// `SettingsTab::AppIcon` — 14 Android launcher aliases and 13 iOS alternate
/// icons plus the primary icon, with honest fallback when the host cannot
/// switch icons and rollback to the previous selection on failure.
class AppIconSettingsPane extends ConsumerWidget {
  const AppIconSettingsPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final uiState = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final selected = AppIconCatalog.resolve(
      uiState.snapshot.selectedAppIconId,
    );
    final titleInk = vynSettingsInk(theme, theme.colors.textPrimary);
    final bodyInk = vynSettingsInk(theme, theme.colors.textSecondary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeading(
          title: 'Active icon',
          subtitle:
              '14 Android launcher aliases and 13 iOS alternate icons plus the '
              'primary Vyn icon.',
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colors.surface,
            borderRadius: BorderRadius.circular(
              theme.radii.card.clamp(12.0, 20.0),
            ),
            border: Border.all(color: theme.colors.divider, width: 1.0),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14.0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _AppIconPreview(
                  assetPath: selected.assetPath,
                  fallbackInk: titleInk,
                  size: 52.0,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Semantics(
                    container: true,
                    label:
                        'Active icon: ${selected.displayName}, '
                        'saved ID ${selected.androidAlias}, '
                        'iOS alternate '
                        '${selected.iosAlternateName ?? 'primary (no alternate)'}',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          selected.displayName,
                          style: theme.typography.body.copyWith(
                            color: titleInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Saved ID: ${selected.androidAlias}',
                          style: theme.typography.caption.copyWith(
                            color: bodyInk,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'iOS alternate: '
                          '${selected.iosAlternateName ?? 'Primary (no alternate)'}',
                          style: theme.typography.caption.copyWith(
                            color: bodyInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const SettingsInlineBanner(
          message:
              'Changing the Home Screen icon uses the native platform host. '
              'If alternate icons are unsupported or fail, Vyn keeps your '
              'previous icon and explains why.',
          tone: SettingsBannerTone.policy,
        ),
        const SettingsSectionHeading(
          title: 'Choose an icon',
          subtitle:
              'Tap an icon to apply it. Your selection is remembered across '
              'upgrades. Some launchers refresh after a moment; iOS shows a '
              'system confirmation alert.',
        ),
        for (final option in AppIconCatalog.all)
          Padding(
            padding: const EdgeInsets.only(bottom: 6.0),
            child: _AppIconTile(
              option: option,
              selected: option.id == selected.id,
              onTap: () async {
                await controller.applyAppIcon(option.id);
              },
            ),
          ),
      ],
    );
  }
}

class _AppIconTile extends StatelessWidget {
  const _AppIconTile({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final AppIconOptionEntity option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final titleInk = vynSettingsInk(
      theme,
      theme.colors.textPrimary,
      onAccentMuted: true,
    );
    final bodyInk = vynSettingsInk(
      theme,
      theme.colors.textSecondary,
      onAccentMuted: true,
    );
    final checkInk = vynSettingsInk(
      theme,
      theme.colors.accent,
      onAccentMuted: true,
    );
    final radius = theme.radii.panel.clamp(10.0, 18.0);

    return VynPressable(
      key: Key('settings-app-icon-${option.id}'),
      semanticLabel: '${option.displayName} app icon',
      selected: selected,
      borderRadius: radius,
      padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 3.0),
      onPressed: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? theme.colors.accentMuted : const Color(0x00000000),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: selected ? theme.colors.accent : theme.colors.divider,
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10.0),
          child: ExcludeSemantics(
            child: Row(
              children: [
                _AppIconPreview(
                  assetPath: option.assetPath,
                  fallbackInk: titleInk,
                  size: 44.0,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        option.displayName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.copyWith(
                          color: titleInk,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${option.id} · ${option.androidAlias}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.caption.copyWith(
                          color: bodyInk,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        option.iosAlternateName == null
                            ? 'iOS: primary icon'
                            : 'iOS alternate: ${option.iosAlternateName}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.caption.copyWith(
                          color: bodyInk,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 8),
                  VynIcon.id(
                    VynIconId.check,
                    size: 18.0,
                    color: checkInk,
                    excludeFromSemantics: true,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AppIconPreview extends StatelessWidget {
  const _AppIconPreview({
    required this.assetPath,
    required this.fallbackInk,
    required this.size,
  });

  final String assetPath;
  final Color fallbackInk;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(10.0),
      child: Image.asset(
        assetPath,
        width: size,
        height: size,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (context, error, stackTrace) => DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colors.disabledSurface,
            borderRadius: BorderRadius.circular(10.0),
            border: Border.all(color: theme.colors.divider, width: 1.0),
          ),
          child: SizedBox(
            width: size,
            height: size,
            child: Center(
              child: VynIcon.id(
                VynIconId.settingsImage,
                size: size * 0.5,
                color: fallbackInk,
                excludeFromSemantics: true,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---- Shared controls -------------------------------------------------------

class _PaneButton extends StatelessWidget {
  const _PaneButton({
    this.buttonKey,
    required this.label,
    required this.semanticLabel,
    required this.onPressed,
    this.filled = false,
  });

  final Key? buttonKey;
  final String label;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final enabled = onPressed != null;
    final enabledInk = vynSettingsReadableInk(
      filled ? theme.colors.onAccent : theme.colors.accent,
      [
        theme.colors.background,
        theme.colors.surface,
        theme.colors.accent,
        theme.colors.accentMuted,
      ],
      theme,
    );
    final disabledInk = vynSettingsInk(
      theme,
      theme.colors.textSecondary,
      onDisabled: true,
    );

    return VynPressable(
      key: buttonKey,
      semanticLabel: semanticLabel,
      enabled: enabled,
      borderRadius: 999.0,
      onPressed: onPressed,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: !enabled
              ? theme.colors.disabledSurface
              : filled
              ? theme.colors.accent
              : theme.colors.accentMuted,
          borderRadius: BorderRadius.circular(999.0),
          border: Border.all(
            color: enabled && filled
                ? theme.colors.accent
                : theme.colors.divider,
            width: 1.0,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 9.0),
          child: ExcludeSemantics(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: theme.typography.body.copyWith(
                color: enabled ? enabledInk : disabledInk,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
