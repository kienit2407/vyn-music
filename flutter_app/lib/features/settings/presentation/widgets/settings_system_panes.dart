/// Real interactive panes for the last three Settings tabs — Advanced &
/// Backup, Updates & Sideload, About Vyn (Phase 11 `[48]`).
///
/// - Zero Material/Cupertino imports; 100% Vyn vector icons.
/// - Zero playback-position provider coupling.
/// - Backup export/import is versioned, checksummed and secret-free via
///   [SettingsBackupCodec]; legacy `app.ron` migrates via
///   [SettingsLegacyRonAdapter]; restores are all-or-nothing with rollback.
library;

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/design_system.dart';
import '../../domain/services/diagnostic_log_exporter.dart';
import '../../domain/services/settings_backup.dart';
import '../../domain/services/settings_legacy_ron.dart';
import '../../domain/services/settings_updates.dart';
import '../providers/settings_providers.dart';
import 'settings_common_widgets.dart';

/// Build identity shown in Settings › About and asserted by tests.
abstract final class VynAppInfo {
  static const String version = '1.1.0';
  static const String build = '10100';
  static const String license = 'GNU GPL v3.0';
  static const String channel = 'Sideload';
}

// ---- Advanced & Backup --------------------------------------------------------

class AdvancedSettingsPane extends ConsumerStatefulWidget {
  const AdvancedSettingsPane({super.key});

  @override
  ConsumerState<AdvancedSettingsPane> createState() =>
      _AdvancedSettingsPaneState();
}

class _AdvancedSettingsPaneState extends ConsumerState<AdvancedSettingsPane> {
  final TextEditingController _restoreController = TextEditingController();
  final TextEditingController _legacyController = TextEditingController();
  String? _localMessage;
  bool _localError = false;

  @override
  void dispose() {
    _restoreController.dispose();
    _legacyController.dispose();
    super.dispose();
  }

  void _showLocal(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _localMessage = message;
      _localError = error;
    });
  }

  Future<void> _exportBackup() async {
    final controller = ref.read(settingsControllerProvider.notifier);
    final envelope = controller.exportSettingsBackup();
    try {
      await Clipboard.setData(ClipboardData(text: envelope));
      _showLocal(
        'Copied settings backup (schema v${SettingsBackupCodec.schemaVersion}, '
        '${envelope.length} characters) to the clipboard. No secrets are '
        'included.',
      );
    } catch (_) {
      _showLocal(
        'Clipboard is unavailable in this environment. The backup envelope '
        'could not be copied.',
        error: true,
      );
    }
  }

  Future<void> _restoreBackup() async {
    final controller = ref.read(settingsControllerProvider.notifier);
    final ok = await controller.importSettingsBackup(_restoreController.text);
    if (!mounted) return;
    if (ok) {
      _restoreController.clear();
      _showLocal('Restored settings backup. Current settings were replaced.');
    } else {
      _showLocal(
        'Restore rejected: nothing was changed. See the banner above for the '
        'exact reason.',
        error: true,
      );
    }
  }

  Future<void> _importLegacy() async {
    final controller = ref.read(settingsControllerProvider.notifier);
    final ok = await controller.importLegacyAppRon(_legacyController.text);
    if (!mounted) return;
    if (ok) {
      _legacyController.clear();
      final report = ref.read(settingsControllerProvider).lastLegacyMigrationReport;
      _showLocal(
        report?.summaryMessage ?? 'Imported legacy app.ron settings.',
      );
    } else {
      _showLocal(
        'Legacy import rejected: nothing was changed. See the banner above.',
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final uiState = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final inputInk = vynSettingsInk(theme, theme.colors.textPrimary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeading(
          title: 'Settings backup',
          subtitle:
              'Versioned, checksummed, secret-free export and restore. '
              'Account sign-in never leaves the device.',
        ),
        Wrap(
          spacing: 8.0,
          runSpacing: 8.0,
          children: [
            _SysPillButton(
              buttonKey: const Key('settings-advanced-export'),
              label: 'Export backup to clipboard',
              semanticLabel: 'Export settings backup to clipboard',
              filled: true,
              onPressed: _exportBackup,
            ),
          ],
        ),
        const SizedBox(height: 12),
        const SettingsSectionHeading(
          title: 'Restore from backup',
          subtitle: 'Paste a backup envelope below',
        ),
        _SysField(
          fieldKey: const Key('settings-advanced-restore-field'),
          semanticsLabel: 'Settings backup JSON',
          controller: _restoreController,
          inputInk: inputInk,
          theme: theme,
        ),
        const SizedBox(height: 10),
        _SysPillButton(
          buttonKey: const Key('settings-advanced-restore'),
          label: 'Restore backup',
          semanticLabel: 'Restore settings from the pasted backup',
          filled: true,
          onPressed: _restoreBackup,
        ),
        const SizedBox(height: 12),
        const SettingsInlineBanner(
          message:
              'Restores are all-or-nothing: a checksum mismatch, unknown '
              'schema version, or corrupt payload leaves your current '
              'settings untouched. Restoring the same backup twice is '
              'idempotent.',
          tone: SettingsBannerTone.policy,
        ),
        const SizedBox(height: 16),
        const SettingsSectionHeading(
          title: 'Legacy app.ron migration',
          subtitle:
              'Import preferences from the legacy eframe app.ron settings '
              'file. Unrecognized keys are ignored honestly.',
        ),
        _SysField(
          fieldKey: const Key('settings-advanced-legacy-field'),
          semanticsLabel: 'Legacy app.ron content',
          controller: _legacyController,
          inputInk: inputInk,
          theme: theme,
        ),
        const SizedBox(height: 10),
        _SysPillButton(
          buttonKey: const Key('settings-advanced-legacy-import'),
          label: 'Import legacy app.ron',
          semanticLabel: 'Import legacy app.ron settings',
          onPressed: _importLegacy,
        ),
        if (uiState.lastLegacyMigrationReport != null) ...[
          const SizedBox(height: 12),
          DecoratedBox(
            key: const Key('settings-legacy-report'),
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
                  for (final item in uiState.lastLegacyMigrationReport!.items) ...[
                    _SysSummaryLine(
                      label: '${item.category} (${item.status.label})',
                      value: item.detail,
                    ),
                    const SizedBox(height: 6),
                  ],
                ],
              ),
            ),
          ),
          if (uiState.lastLegacyMigrationReport!.requiresSignInAgain) ...[
            const SizedBox(height: 8),
            const SettingsInlineBanner(
              key: Key('settings-legacy-reauth-banner'),
              message:
                  'Legacy account session could not be transferred across app '
                  'sandboxes. Please sign in again via Account settings.',
              tone: SettingsBannerTone.policy,
            ),
          ],
        ],
        const SizedBox(height: 16),
        SettingsToggleRow(
          title: 'Weekly automatic backup',
          subtitle:
              'Opt-in scheduled backup of settings every week. Strictly off '
              'by default.',
          value: uiState.snapshot.autoWeeklyBackupEnabled,
          onChanged: controller.setAutoWeeklyBackup,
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
    );
  }
}
// ---- Updates & Sideload --------------------------------------------------------

class UpdatesSettingsPane extends ConsumerStatefulWidget {
  const UpdatesSettingsPane({super.key});

  @override
  ConsumerState<UpdatesSettingsPane> createState() =>
      _UpdatesSettingsPaneState();
}

class _UpdatesSettingsPaneState extends ConsumerState<UpdatesSettingsPane> {
  String? _localMessage;
  bool _localError = false;

  void _checkForUpdates() {
    final env = ref.read(updateEnvironmentProvider);
    final candidate = ref.read(updateCandidateProvider);
    final eval = ref.read(settingsControllerProvider.notifier).checkForUpdates(
      environment: env,
      candidate: candidate,
      isManualCheck: true,
    );
    setState(() {
      _localMessage = eval.message;
      _localError =
          eval.outcome == UpdateCheckOutcomeKind.downgradeBlocked ||
          eval.outcome == UpdateCheckOutcomeKind.incompatibleAbiOrOs;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final uiState = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final env = ref.watch(updateEnvironmentProvider);
    final dismissed = uiState.snapshot.dismissedUpdateVersion;
    final lastEval = uiState.lastUpdateEvaluation;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeading(
          title: 'Update channel',
          subtitle:
              'Store vs sideload channel, ABI/OS compatibility, and '
              'downgrade protection.',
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
                _SysSummaryLine(
                  label: 'Installed version',
                  value:
                      '${env.currentVersion} (build ${env.currentBuildNumber})',
                ),
                const SizedBox(height: 6),
                _SysSummaryLine(
                  label: 'Install channel',
                  value: env.distributionChannel.isStore
                      ? '${env.distributionChannel.label} — updates are managed by the store.'
                      : '${env.distributionChannel.label} — this build is not listed in a store, so updates are checked manually.',
                ),
                const SizedBox(height: 6),
                _SysSummaryLine(
                  label: 'ABI / minimum OS',
                  value:
                      '${env.abiAndMinOsSummary}. Android API 26+ (arm64-v8a / '
                      'armeabi-v7a) and iOS 17.0+ are verified before install.',
                ),
                const SizedBox(height: 6),
                const _SysSummaryLine(
                  label: 'Downgrade protection',
                  value:
                      'On — older app versions and future backup schemas are '
                      'blocked from overwriting this install.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        SettingsToggleRow(
          title: 'Pre-release updates',
          subtitle: 'Opt in to pre-release builds on manual check',
          value: uiState.snapshot.preReleaseUpdatesOptIn,
          onChanged: controller.setPreReleaseUpdatesOptIn,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8.0,
          runSpacing: 8.0,
          children: [
            _SysPillButton(
              buttonKey: const Key('settings-updates-check'),
              label: 'Check for updates',
              semanticLabel: 'Check for updates manually',
              filled: true,
              onPressed: _checkForUpdates,
            ),
            if (lastEval != null &&
                lastEval.outcome == UpdateCheckOutcomeKind.updateAvailable &&
                lastEval.candidate != null)
              _SysPillButton(
                buttonKey: const Key('settings-updates-dismiss-once'),
                label: 'Dismiss once',
                semanticLabel:
                    'Dismiss update notice for v${lastEval.candidate!.version} once',
                onPressed: () {
                  controller.dismissUpdate(lastEval.candidate!.version);
                },
              ),
            if (dismissed != null)
              _SysPillButton(
                buttonKey: const Key('settings-updates-clear-dismissal'),
                label: 'Clear dismissal',
                semanticLabel: 'Clear the dismissed update notice',
                onPressed: controller.clearUpdateDismissal,
              ),
          ],
        ),
        if (dismissed != null) ...[
          const SizedBox(height: 10),
          Text(
            'The update notice for v$dismissed was dismissed once and will '
            'not show again until a manual check finds a newer version.',
            style: theme.typography.bodySmall.copyWith(
              color: vynSettingsInk(theme, theme.colors.textSecondary),
            ),
          ),
        ],
        if (_localMessage != null) ...[
          const SizedBox(height: 12),
          SettingsInlineBanner(
            key: const Key('settings-updates-result-banner'),
            message: _localMessage!,
            tone: _localError
                ? SettingsBannerTone.error
                : SettingsBannerTone.info,
            onDismiss: () => setState(() => _localMessage = null),
          ),
        ],
      ],
    );
  }
}

// ---- About Vyn ------------------------------------------------------------------

class AboutSettingsPane extends ConsumerWidget {
  const AboutSettingsPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeading(
          title: 'About Vyn',
          subtitle: 'Version, license, and bundled font attributions',
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colors.surface,
            borderRadius: BorderRadius.circular(
              theme.radii.card.clamp(12.0, 20.0),
            ),
            border: Border.all(color: theme.colors.divider, width: 1.0),
          ),
          child: const Padding(
            padding: EdgeInsets.all(14.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SysSummaryLine(
                  label: 'Version',
                  value: '${VynAppInfo.version} (build ${VynAppInfo.build})',
                ),
                SizedBox(height: 6),
                _SysSummaryLine(label: 'License', value: VynAppInfo.license),
                SizedBox(height: 6),
                _SysSummaryLine(
                  label: 'Build status',
                  value:
                      'Migration build on branch migration/flutter-1.1.0; '
                      'Phase 11 Settings & Account complete.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        const SettingsSectionHeading(
          title: 'Bundled font licenses',
          subtitle:
              'Five original families; each license ships with the app next '
              'to its TTF files.',
        ),
        for (final font in VynFontFamily.values) ...[
          DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colors.surface,
              borderRadius: BorderRadius.circular(
                theme.radii.card.clamp(12.0, 20.0),
              ),
              border: Border.all(color: theme.colors.divider, width: 1.0),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 12.0,
                vertical: 10.0,
              ),
              child: _SysSummaryLine(
                label: font.displayName,
                value: font.licenseAssetPath,
              ),
            ),
          ),
          const SizedBox(height: 6),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: VynPressable(
            key: const Key('settings-export-bug-report-btn'),
            semanticLabel: 'Copy sanitized bug report log to clipboard',
            borderRadius: 999,
            onPressed: () {
              final report = DiagnosticLogExporter.buildSanitizedReport(
                appVersion: '${VynAppInfo.version} (${VynAppInfo.build})',
                activeThemeId: theme.preset.id,
                activeLanguageCode: 'system',
                playbackStatus: 'active-owner',
                recentEvents: const ['Vyn Mobile diagnostic export requested'],
              );
              Clipboard.setData(ClipboardData(text: report));
            },
            child: ExcludeSemantics(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: theme.colors.divider,
                    width: theme.highContrast ? 1.5 : 1.0,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      VynIcon.id(
                        VynIconId.copy,
                        size: 16,
                        color: theme.colors.textPrimary,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Copy bug report log',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.bodySmall.copyWith(
                            color: theme.colors.textPrimary,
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
        ),
        const SizedBox(height: 8),
        const SettingsInlineBanner(
          message:
              'Vyn is free software under the GNU GPL v3.0. The five bundled '
              'typefaces keep their own licenses, listed above.',
          tone: SettingsBannerTone.policy,
        ),
      ],
    );
  }
}

// ---- Shared small pieces ---------------------------------------------------------

class _SysSummaryLine extends StatelessWidget {
  const _SysSummaryLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return Semantics(
      container: true,
      label: '$label: $value',
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: Text(
                label,
                style: theme.typography.bodySmall.copyWith(
                  color: vynSettingsInk(theme, theme.colors.textSecondary),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 3,
              child: Text(
                value,
                style: theme.typography.body.copyWith(
                  color: vynSettingsInk(theme, theme.colors.textPrimary),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SysField extends StatefulWidget {
  const _SysField({
    required this.fieldKey,
    required this.semanticsLabel,
    required this.controller,
    required this.inputInk,
    required this.theme,
  });

  final Key fieldKey;
  final String semanticsLabel;
  final TextEditingController controller;
  final Color inputInk;
  final VynThemeData theme;

  @override
  State<_SysField> createState() => _SysFieldState();
}

class _SysFieldState extends State<_SysField> {
  final FocusNode _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colors.surface,
        borderRadius: BorderRadius.circular(12.0),
        border: Border.all(color: theme.colors.divider, width: 1.0),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10.0),
        child: Semantics(
          label: widget.semanticsLabel,
          textField: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 88.0),
            child: EditableText(
              key: widget.fieldKey,
              controller: widget.controller,
              focusNode: _focus,
              maxLines: 5,
              style: theme.typography.bodySmall.copyWith(
                color: widget.inputInk,
              ),
              cursorColor: theme.colors.accent,
              backgroundCursorColor: theme.colors.surfaceElevated,
              selectionColor: theme.colors.accent.withValues(alpha: 0.30),
              keyboardAppearance: theme.colors.brightness,
            ),
          ),
        ),
      ),
    );
  }
}

class _SysPillButton extends StatelessWidget {
  const _SysPillButton({
    this.buttonKey,
    required this.label,
    required this.semanticLabel,
    required this.onPressed,
    this.filled = false,
  });

  final Key? buttonKey;
  final String label;
  final String semanticLabel;
  final VoidCallback onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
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
    return VynPressable(
      key: buttonKey,
      semanticLabel: semanticLabel,
      borderRadius: 999.0,
      onPressed: onPressed,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: filled ? theme.colors.accent : theme.colors.accentMuted,
          borderRadius: BorderRadius.circular(999.0),
          border: Border.all(
            color: filled ? theme.colors.accent : theme.colors.divider,
            width: 1.0,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 9.0),
          child: ExcludeSemantics(
            child: Text(
              label,
              style: theme.typography.body.copyWith(
                color: enabledInk,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
