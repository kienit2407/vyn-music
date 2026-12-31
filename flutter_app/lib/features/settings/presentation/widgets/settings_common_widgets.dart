import 'package:flutter/widgets.dart';

import '../../../../design_system/design_system.dart';

/// Composites any translucent settings surface over the opaque screen
/// background and guarantees WCAG AA (>= 4.5:1) — or AAA (>= 7.0:1) under
/// High Contrast — ink contrast across every composited surface.
///
/// Zero Material/Cupertino; pure [VynContrastUtils] math.
Color vynSettingsReadableInk(
  Color desired,
  List<Color> surfaces,
  VynThemeData theme,
) {
  final base = Color.alphaBlend(
    theme.colors.surface,
    theme.colors.background,
  );
  final composited = <Color>[
    for (final surface in surfaces) Color.alphaBlend(surface, base),
  ];
  return VynContrastUtils.ensureContrastOverAll(
    desired,
    composited,
    minRatio: theme.highContrast ? 7.0 : 4.5,
  );
}

/// Convenience wrapper enforcing AA/AAA ink contrast over every standard
/// settings surface (`background`, `surface`, `surfaceElevated`) plus optional
/// tonal surfaces (`accentMuted`, `disabledSurface`) that a control may occupy.
Color vynSettingsInk(
  VynThemeData theme,
  Color desired, {
  bool onAccentMuted = false,
  bool onDisabled = false,
}) {
  return vynSettingsReadableInk(desired, [
    theme.colors.background,
    theme.colors.surface,
    theme.colors.surfaceElevated,
    if (onAccentMuted) theme.colors.accentMuted,
    if (onDisabled) theme.colors.disabledSurface,
  ], theme);
}

/// Clean Settings section title: no kicker/eyebrow, no `01/02/03` numbering,
/// generous top spacing (`MIGRATION_PLAN.md` §10.2 Settings Hub).
class SettingsSectionHeading extends StatelessWidget {
  const SettingsSectionHeading({
    super.key,
    required this.title,
    this.subtitle,
  });

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final titleInk = vynSettingsInk(theme, theme.colors.textPrimary);
    final subtitleInk = vynSettingsInk(theme, theme.colors.textSecondary);
    return Padding(
      padding: const EdgeInsets.only(top: 24.0, bottom: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.typography.sectionTitle.copyWith(color: titleInk),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: theme.typography.bodySmall.copyWith(color: subtitleInk),
            ),
          ],
        ],
      ),
    );
  }
}

/// Accessible settings toggle row: full-row [VynPressable] with a non-color-only
/// state badge (`VynIconId.check` + `On`/`Off` text), `ExcludeSemantics` around
/// all inner text, and `Expanded` text columns so it never overflows at
/// 320px width with 2.0x text scale or long Vietnamese strings.
class SettingsToggleRow extends StatelessWidget {
  const SettingsToggleRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.semanticLabel,
  });

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;
  final String? subtitle;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final titleInk = vynSettingsInk(theme, theme.colors.textPrimary);
    final subtitleInk = vynSettingsInk(theme, theme.colors.textSecondary);
    final badgeInk = vynSettingsInk(
      theme,
      value ? theme.colors.accent : theme.colors.textSecondary,
      onAccentMuted: true,
      onDisabled: true,
    );

    return VynPressable(
      semanticLabel: semanticLabel ?? '$title, ${value ? 'On' : 'Off'}',
      selected: value,
      borderRadius: theme.radii.panel.clamp(10.0, 18.0),
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 10.0),
      onPressed: () => onChanged(!value),
      child: ExcludeSemantics(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.typography.body.copyWith(
                      color: titleInk,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: theme.typography.bodySmall.copyWith(
                        color: subtitleInk,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                color: value
                    ? theme.colors.accentMuted
                    : const Color(0x00000000),
                borderRadius: BorderRadius.circular(999.0),
                border: Border.all(color: theme.colors.divider, width: 1.0),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8.0,
                  vertical: 4.0,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    VynIcon.id(
                      VynIconId.check,
                      size: 14.0,
                      color: badgeInk,
                      excludeFromSemantics: true,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      value ? 'On' : 'Off',
                      style: theme.typography.caption.copyWith(
                        color: badgeInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Accessible settings action row: leading icon, title + subtitle, trailing
/// action pill label and chevron. Never overflows because the text column is
/// `Expanded` and the pill uses `mainAxisSize.min`.
class SettingsActionRow extends StatelessWidget {
  const SettingsActionRow({
    super.key,
    required this.title,
    required this.actionLabel,
    required this.onPressed,
    this.subtitle,
    this.iconId = VynIconId.chevronRight,
    this.semanticLabel,
  });

  final String title;
  final String? subtitle;
  final String actionLabel;
  final VoidCallback onPressed;
  final VynIconId iconId;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final titleInk = vynSettingsInk(theme, theme.colors.textPrimary);
    final subtitleInk = vynSettingsInk(theme, theme.colors.textSecondary);
    final pillInk = vynSettingsInk(
      theme,
      theme.colors.accent,
      onAccentMuted: true,
    );

    return VynPressable(
      semanticLabel: semanticLabel ?? title,
      borderRadius: theme.radii.panel.clamp(10.0, 18.0),
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 10.0),
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: Row(
          children: [
            VynIcon.id(
              iconId,
              size: 20.0,
              color: titleInk,
              excludeFromSemantics: true,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.typography.body.copyWith(
                      color: titleInk,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: theme.typography.bodySmall.copyWith(
                        color: subtitleInk,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colors.accentMuted,
                borderRadius: BorderRadius.circular(999.0),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10.0,
                  vertical: 4.0,
                ),
                child: Text(
                  actionLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.caption.copyWith(
                    color: pillInk,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            VynIcon.id(
              VynIconId.chevronRight,
              size: 18.0,
              color: subtitleInk,
              excludeFromSemantics: true,
            ),
          ],
        ),
      ),
    );
  }
}

/// Wrap of accessible selectable chips with a `VynIconId.check` marker when
/// selected and composited WCAG AA/AAA ink contrast over every surface the
/// chip can sit on.
class SettingsChoiceChipGroup<T> extends StatelessWidget {
  const SettingsChoiceChipGroup({
    super.key,
    required this.options,
    required this.labelFor,
    required this.selected,
    required this.onSelected,
    this.isSelectedFor,
  });

  final List<T> options;
  final String Function(T option) labelFor;
  final T? selected;
  final ValueChanged<T> onSelected;

  /// Optional multi-select predicate overriding [selected] equality.
  final bool Function(T option)? isSelectedFor;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final idleInk = vynSettingsInk(theme, theme.colors.textPrimary);
    final selectedInk = vynSettingsInk(
      theme,
      theme.colors.accent,
      onAccentMuted: true,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxChipWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : double.infinity;
        return Wrap(
          spacing: 8.0,
          runSpacing: 8.0,
          children: [
            for (final option in options)
              Builder(
                builder: (context) {
                  final isSelected =
                      isSelectedFor?.call(option) ?? (selected == option);
                  final label = labelFor(option);
                  return ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxChipWidth),
                    child: VynPressable(
                      semanticLabel: '$label${isSelected ? ', selected' : ''}',
                      selected: isSelected,
                      borderRadius: 999.0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12.0,
                        vertical: 8.0,
                      ),
                      onPressed: () => onSelected(option),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: isSelected
                              ? theme.colors.accentMuted
                              : const Color(0x00000000),
                          borderRadius: BorderRadius.circular(999.0),
                          border: Border.all(
                            color: isSelected
                                ? theme.colors.accent
                                : theme.colors.divider,
                            width: isSelected ? 1.5 : 1.0,
                          ),
                        ),
                        child: ExcludeSemantics(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (isSelected) ...[
                                VynIcon.id(
                                  VynIconId.check,
                                  size: 14.0,
                                  color: selectedInk,
                                  excludeFromSemantics: true,
                                ),
                                const SizedBox(width: 6),
                              ],
                              Flexible(
                                child: Text(
                                  label,
                                  style: theme.typography.body.copyWith(
                                    color: isSelected ? selectedInk : idleInk,
                                    fontWeight: isSelected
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
                },
              ),
          ],
        );
      },
    );
  }
}

/// Honest status / error / policy banner with an optional dismiss action.
/// Full-perimeter border (never a one-sided accent bar), no nested cards.
enum SettingsBannerTone { info, error, policy }

class SettingsInlineBanner extends StatelessWidget {
  const SettingsInlineBanner({
    super.key,
    required this.message,
    this.tone = SettingsBannerTone.info,
    this.onDismiss,
  });

  final String message;
  final SettingsBannerTone tone;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final accentColor = switch (tone) {
      SettingsBannerTone.info => theme.colors.accent,
      SettingsBannerTone.error => theme.colors.error,
      SettingsBannerTone.policy => theme.colors.textSecondary,
    };
    final iconId = switch (tone) {
      SettingsBannerTone.info => VynIconId.sparkles,
      SettingsBannerTone.error => VynIconId.x,
      SettingsBannerTone.policy => VynIconId.settingsInfo,
    };
    final ink = vynSettingsInk(theme, theme.colors.textPrimary);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colors.surface,
        borderRadius: BorderRadius.circular(theme.radii.card.clamp(12.0, 20.0)),
        border: Border.all(color: theme.colors.divider, width: 1.0),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 10.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            VynIcon.id(
              iconId,
              size: 18.0,
              color: accentColor,
              excludeFromSemantics: true,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ExcludeSemantics(
                child: Text(
                  message,
                  style: theme.typography.bodySmall.copyWith(color: ink),
                ),
              ),
            ),
            if (onDismiss != null) ...[
              const SizedBox(width: 8),
              VynPressable(
                semanticLabel: 'Dismiss message',
                borderRadius: 999.0,
                onPressed: onDismiss,
                child: VynIcon.id(
                  VynIconId.x,
                  size: 16.0,
                  color: ink,
                  excludeFromSemantics: true,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}