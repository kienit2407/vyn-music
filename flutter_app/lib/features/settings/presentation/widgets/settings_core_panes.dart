import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_router.dart';
import '../../../../design_system/design_system.dart';
import '../../../audio/presentation/controllers/audio_dsp_controller.dart';
import '../../../audio/presentation/providers/audio_dsp_providers.dart';
import '../../../downloads/domain/entities/download_entities.dart';
import '../../../downloads/presentation/controllers/downloads_controller.dart';
import '../../../downloads/presentation/providers/downloads_providers.dart';
import '../../../integrations/presentation/controllers/integrations_controller.dart';
import '../../../integrations/presentation/providers/integrations_providers.dart';
import '../../../transfer/presentation/providers/spotify_transfer_providers.dart';
import '../../../library/domain/entities/library_entities.dart';
import '../../../library/presentation/providers/library_providers.dart';
import '../../../lyrics/presentation/controllers/lyrics_controller.dart';
import '../../../player/domain/entities/advanced_player_entities.dart';
import '../../../player/presentation/providers/advanced_player_providers.dart';
import '../../domain/entities/settings_preferences.dart';
import '../../domain/entities/settings_tab.dart';
import '../controllers/settings_controller.dart';
import '../providers/settings_providers.dart';
import 'settings_upstream_panels.dart';
import 'settings_account_widgets.dart';
import 'settings_common_widgets.dart';
import 'settings_customization_panes.dart';
import 'settings_system_panes.dart';

/// Detail pane for the Settings Hub. Switches cleanly on [SettingsTabKind] and
/// renders one of the 19 legacy `SettingsTab` variants with honest, live-wired
/// controls (`MIGRATION_PLAN.md` §10.2, `FEATURE_PARITY.md` Settings rows).
///
/// - Zero `playbackPositionProvider` coupling.
/// - Zero Material/Cupertino imports; 100% Vyn vector icons.
/// - Desktop-only tabs (`Mini`, `Discord`) render an explicit N/A policy view —
///   never fabricated desktop IPC controls.
class SettingsDetailPane extends ConsumerWidget {
  const SettingsDetailPane({
    super.key,
    required this.tab,
    required this.onOpenAudioDsp,
    required this.onOpenDownloads,
    required this.onOpenCached,
    required this.onOpenNowPlaying,
  });

  final SettingsTabKind tab;
  final VoidCallback onOpenAudioDsp;
  final VoidCallback onOpenDownloads;
  final VoidCallback onOpenCached;
  final VoidCallback onOpenNowPlaying;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uiState = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final spec = SettingsTabCatalog.of(tab);

    final Widget body = switch (tab) {
      SettingsTabKind.account => _AccountPane(
        spec: spec,
        uiState: uiState,
        controller: controller,
      ),
      SettingsTabKind.connections => _ConnectionsPane(
        uiState: uiState,
        controller: controller,
      ),
      SettingsTabKind.playback => _PlaybackPane(
        uiState: uiState,
        controller: controller,
      ),
      SettingsTabKind.sound || SettingsTabKind.equalizer => _AudioPane(
        spec: spec,
        dspState: ref.watch(audioDspControllerProvider),
        onOpenAudioDsp: onOpenAudioDsp,
      ),
      SettingsTabKind.lyrics => const _LyricsPane(),
      SettingsTabKind.videos => _VideosPane(
        spec: spec,
        advanced: ref.watch(advancedPlaybackProvider),
        onOpenNowPlaying: onOpenNowPlaying,
      ),
      SettingsTabKind.downloads => _DownloadsPane(
        downloadsState: ref.watch(downloadsControllerProvider),
        onOpenDownloads: onOpenDownloads,
        onOpenCached: onOpenCached,
      ),
      SettingsTabKind.content => _ContentPane(
        uiState: uiState,
        controller: controller,
      ),
      SettingsTabKind.general => _GeneralPane(
        uiState: uiState,
        controller: controller,
      ),
      SettingsTabKind.shortcuts => const _ShortcutsPane(),
      SettingsTabKind.mini || SettingsTabKind.discord => _DesktopNAPane(
        spec: spec,
      ),
      SettingsTabKind.themes => const ThemesSettingsPane(),
      SettingsTabKind.appearance => const AppearanceSettingsPane(),
      SettingsTabKind.appIcon => const AppIconSettingsPane(),
      SettingsTabKind.advanced => const AdvancedSettingsPane(),
      SettingsTabKind.updates => const UpdatesSettingsPane(),
      SettingsTabKind.about => const AboutSettingsPane(),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (uiState.errorMessage != null) ...[
          SettingsInlineBanner(
            message: uiState.errorMessage!,
            tone: SettingsBannerTone.error,
            onDismiss: controller.dismissNotice,
          ),
          const SizedBox(height: 12),
        ],
        if (uiState.noticeMessage != null) ...[
          SettingsInlineBanner(
            message: uiState.noticeMessage!,
            tone: SettingsBannerTone.policy,
            onDismiss: controller.dismissNotice,
          ),
          const SizedBox(height: 12),
        ],
        body,
      ],
    );
  }
}

// ---- Account ----------------------------------------------------------------

class _AccountPane extends StatelessWidget {
  const _AccountPane({
    required this.spec,
    required this.uiState,
    required this.controller,
  });

  final SettingsTabDescriptor spec;
  final SettingsUiState uiState;
  final SettingsController controller;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final account = uiState.snapshot.account;
    final titleInk = vynSettingsInk(theme, theme.colors.textPrimary);
    final bodyInk = vynSettingsInk(theme, theme.colors.textSecondary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeading(
          title: 'Account status',
          subtitle: 'Google session and device-local isolation',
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
                VynIcon.id(
                  account.isSignedIn
                      ? VynIconId.circleUser
                      : VynIconId.user,
                  size: 24.0,
                  color: account.isSignedIn
                      ? vynSettingsInk(theme, theme.colors.accent)
                      : bodyInk,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          account.isSignedIn
                              ? 'Signed in as ${account.displayName ?? account.handle ?? 'Vyn member'}'
                              : 'Signed out',
                          style: theme.typography.body.copyWith(
                            color: titleInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (account.isSignedIn && account.handle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            account.handle!,
                            style: theme.typography.bodySmall.copyWith(
                              color: bodyInk,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          account.entitlementNote,
                          style: theme.typography.bodySmall.copyWith(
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
              'Device-local saves, downloads, and cache always stay on this '
              'device. Signing in never uploads, merges, or deletes them.',
          tone: SettingsBannerTone.policy,
        ),
        const SizedBox(height: 16),
        if (!account.isSignedIn) ...[
          _SettingsPillButton(
            key: const Key('settings-account-signin-cookie'),
            label: 'Sign in with cookie',
            semanticLabel: 'Sign in with a pasted Google session cookie',
            enabled: true,
            onPressed: () async {
              final cookie = await showCookiePasteDialog(context);
              if (cookie == null) return;
              await controller.signInWithCookie(cookie);
            },
          ),
          const SizedBox(height: 8),
          _SettingsPillButton(
            key: const Key('settings-account-signin-webview'),
            label: 'Sign in with Google',
            semanticLabel: 'Sign in with Google in an in-app webview',
            enabled: true,
            onPressed: () async {
              final cookie = await showGoogleWebviewSignIn(context);
              if (cookie == null) return;
              await controller.signInWithCookie(cookie);
            },
          ),
        ] else ...[
          if (!uiState.pendingSignOutConfirmation)
            _SettingsPillButton(
              key: const Key('settings-account-signout'),
              label: 'Sign out',
              semanticLabel: 'Sign out',
              enabled: true,
              onPressed: controller.requestSignOut,
            )
          else
            DecoratedBox(
              key: const Key('settings-account-signout-confirm'),
              decoration: BoxDecoration(
                color: theme.colors.surfaceElevated,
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
                    ExcludeSemantics(
                      child: Text(
                        'Sign out of the Google session? '
                        'Device-local saves, downloads, and cache stay '
                        'untouched on this device.',
                        style: theme.typography.body.copyWith(color: titleInk),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _SettingsPillButton(
                            key: const Key('settings-account-signout-cancel'),
                            label: 'Cancel',
                            semanticLabel: 'Cancel sign out',
                            enabled: true,
                            onPressed: controller.cancelSignOut,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _SettingsPillButton(
                            key: const Key(
                              'settings-account-signout-confirm-button',
                            ),
                            label: 'Sign out',
                            semanticLabel: 'Confirm sign out',
                            enabled: true,
                            filled: true,
                            onPressed: controller.confirmSignOut,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
        const SizedBox(height: 8),
        ExcludeSemantics(
          child: Text(
            spec.subtitle,
            style: theme.typography.caption.copyWith(color: bodyInk),
          ),
        ),
      ],
    );
  }
}

// ---- Connections ------------------------------------------------------------

class _ConnectionsPane extends ConsumerWidget {
  const _ConnectionsPane({
    required this.uiState,
    required this.controller,
  });

  final SettingsUiState uiState;
  final SettingsController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final spotifyState = ref.watch(spotifyTransferControllerProvider);
    final spotifyCtrl = ref.read(spotifyTransferControllerProvider.notifier);
    final spotifyAccount = spotifyState.account;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeading(
          title: 'External integrations',
          subtitle:
              'Honest authorization states — Vyn never fakes a connected '
              'service without an authorized flow.',
        ),
        for (final svc in uiState.snapshot.connections) ...[
          if (svc.kind == ConnectionServiceKind.spotifyTransfer)
            _SpotifyConnectionCard(
              svc: svc,
              spotifyAccount: spotifyAccount,
              busy: spotifyState.busy,
              error: spotifyState.error ?? spotifyAccount.failed,
              onSignInCookie: () async {
                final cookie = await showSpotifyCookiePasteDialog(context);
                if (cookie == null) return;
                await spotifyCtrl.setCookie(cookie);
              },
              onSignInWebview: () async {
                final cookie = await showSpotifyWebviewSignIn(context);
                if (cookie == null) return;
                await spotifyCtrl.setCookie(cookie);
              },
              onFetchLibrary: () => unawaited(spotifyCtrl.load()),
              onSignOut: () => unawaited(spotifyCtrl.signOutSpotify()),
              onOpenTransfer: () =>
                  GoRouter.of(context).go(AppRoutes.spotifyTransfer),
            )
          else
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
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final title = Row(
                          children: [
                            VynIcon.id(
                              VynIconId.link,
                              size: 20.0,
                              color: vynSettingsInk(
                                theme,
                                svc.isConnected
                                    ? theme.colors.success
                                    : theme.colors.textSecondary,
                              ),
                              excludeFromSemantics: true,
                            ),
                            const SizedBox(width: 10),
                            Expanded(child: _PaneLabel(text: svc.name)),
                          ],
                        );
                        final badge = _StatusBadge(
                          label: switch (svc.status) {
                            ConnectionServiceStatus.authorizedConnected =>
                              'Connected',
                            ConnectionServiceStatus.disconnected =>
                              'Not connected',
                            ConnectionServiceStatus.unconfiguredUnavailable =>
                              'Unavailable',
                          },
                          connected: svc.isConnected,
                        );
                        if (constraints.maxWidth < 460.0) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              title,
                              const SizedBox(height: 6),
                              badge,
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: title),
                            const SizedBox(width: 8),
                            badge,
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    ExcludeSemantics(
                      child: Text(
                        svc.statusReason,
                        style: theme.typography.bodySmall.copyWith(
                          color: vynSettingsInk(
                            theme,
                            theme.colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    ExcludeSemantics(
                      child: Text(
                        'Data shared: ${svc.dataDisclosure}',
                        style: theme.typography.caption.copyWith(
                          color: vynSettingsInk(
                            theme,
                            theme.colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    if (!svc.isConnected) ...[
                      const SizedBox(height: 10),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: _SettingsPillButton(
                          key: Key('settings-connect-${svc.kind.name}'),
                          label: 'Connect',
                          semanticLabel: 'Connect ${svc.name}',
                          enabled: true,
                          onPressed: () => controller.requestConnect(svc.kind),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 6),
        const _LiveIntegrationsOptInSection(),
      ],
    );
  }
}

class _SpotifyConnectionCard extends StatelessWidget {
  const _SpotifyConnectionCard({
    required this.svc,
    required this.spotifyAccount,
    required this.busy,
    required this.error,
    required this.onSignInCookie,
    required this.onSignInWebview,
    required this.onFetchLibrary,
    required this.onSignOut,
    required this.onOpenTransfer,
  });

  final ConnectionServiceEntity svc;
  final dynamic spotifyAccount;
  final bool busy;
  final String? error;
  final VoidCallback onSignInCookie;
  final VoidCallback onSignInWebview;
  final VoidCallback onFetchLibrary;
  final VoidCallback onSignOut;
  final VoidCallback onOpenTransfer;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final signedIn = spotifyAccount.signedIn as bool;
    final displayName = spotifyAccount.name as String?;
    final loading = spotifyAccount.loading as bool;
    final library = spotifyAccount.library as List;

    final statusReason = signedIn
        ? (displayName != null && displayName.isNotEmpty
              ? 'Signed in as $displayName. Reads your Spotify library and Liked Songs only when you refresh or start a transfer.'
              : 'Signed in to Spotify via local sp_dc session. Reads playlists only on demand.')
        : 'Not signed in. Sign in to read private playlists & Liked Songs, or open Transfer to import any public Spotify playlist link without signing in.';

    return DecoratedBox(
      key: const Key('settings-spotify-connection-card'),
      decoration: BoxDecoration(
        color: theme.colors.surface,
        borderRadius: BorderRadius.circular(theme.radii.card.clamp(12.0, 20.0)),
        border: Border.all(color: theme.colors.divider, width: 1.0),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final title = Row(
                  children: [
                    VynIcon.id(
                      VynIconId.link,
                      size: 20.0,
                      color: vynSettingsInk(
                        theme,
                        signedIn
                            ? theme.colors.success
                            : theme.colors.textSecondary,
                      ),
                      excludeFromSemantics: true,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: _PaneLabel(text: svc.name)),
                  ],
                );
                final badge = _StatusBadge(
                  label: signedIn ? 'Connected' : 'Not connected',
                  connected: signedIn,
                );
                if (constraints.maxWidth < 460.0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [title, const SizedBox(height: 6), badge],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: title),
                    const SizedBox(width: 8),
                    badge,
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Text(
              statusReason,
              key: const Key('settings-spotify-status-reason'),
              style: theme.typography.bodySmall.copyWith(
                color: vynSettingsInk(theme, theme.colors.textSecondary),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Data shared: ${svc.dataDisclosure}',
              style: theme.typography.caption.copyWith(
                color: vynSettingsInk(theme, theme.colors.textSecondary),
              ),
            ),
            if (error != null && error!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                error!,
                key: const Key('settings-spotify-error'),
                style: theme.typography.bodySmall.copyWith(
                  color: vynSettingsInk(theme, theme.colors.error),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!signedIn) ...[
                  _SettingsPillButton(
                    key: const Key('settings-spotify-signin-cookie'),
                    label: 'Sign in with cookie',
                    semanticLabel: 'Sign in to Spotify with sp_dc cookie',
                    enabled: !busy,
                    onPressed: onSignInCookie,
                  ),
                  _SettingsPillButton(
                    key: const Key('settings-spotify-signin-webview'),
                    label: 'Sign in with Spotify',
                    semanticLabel: 'Sign in to Spotify in an in-app webview',
                    enabled: !busy,
                    onPressed: onSignInWebview,
                  ),
                ] else ...[
                  _SettingsPillButton(
                    key: const Key('settings-spotify-fetch-library'),
                    label: loading ? 'Fetching…' : 'Fetch library',
                    semanticLabel: 'Fetch Spotify playlists and Liked Songs',
                    enabled: !busy && !loading,
                    onPressed: onFetchLibrary,
                  ),
                  _SettingsPillButton(
                    key: const Key('settings-spotify-signout'),
                    label: 'Sign out',
                    semanticLabel: 'Sign out of Spotify',
                    enabled: !busy,
                    onPressed: onSignOut,
                  ),
                ],
                _SettingsPillButton(
                  key: const Key('settings-spotify-open-transfer'),
                  label: 'Open transfer',
                  semanticLabel: 'Open Spotify to YouTube Music transfer',
                  enabled: true,
                  onPressed: onOpenTransfer,
                ),
              ],
            ),
            if (signedIn && library.isNotEmpty) ...[
              const SizedBox(height: 10),
              Column(
                key: const Key('settings-spotify-library-list'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final entry in library.take(8))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        entry.count == null
                            ? '• ${entry.name}'
                            : '• ${entry.name} (${entry.count} tracks)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.bodySmall.copyWith(
                          color: vynSettingsInk(theme, theme.colors.textPrimary),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LiveIntegrationsOptInSection extends ConsumerWidget {
  const _LiveIntegrationsOptInSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(integrationsControllerProvider);
    final ctrl = ref.read(integrationsControllerProvider.notifier);
    final theme = VynTheme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeading(
          title: 'Scrobbling & release alerts (opt-in)',
          subtitle:
              'All external submissions and release notifications are off by '
              'default. Vyn never syncs or uploads automatically.',
        ),
        if (state.errorMessage != null) ...[
          DecoratedBox(
            key: const Key('integrations-error-banner'),
            decoration: BoxDecoration(
              color: theme.colors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: theme.colors.error,
                width: theme.highContrast ? 1.5 : 1.0,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                state.errorMessage!,
                style: theme.typography.caption.copyWith(
                  color: theme.colors.textPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ] else if (state.statusMessage != null) ...[
          Text(
            state.statusMessage!,
            key: const Key('integrations-status-banner'),
            style: theme.typography.caption.copyWith(
              color: vynSettingsInk(theme, theme.colors.textSecondary),
            ),
          ),
          const SizedBox(height: 8),
        ],
        SettingsToggleRow(
          key: const Key('integrations-lastfm-optin'),
          title: 'Last.fm scrobbling',
          subtitle: IntegrationsUiState.lastFmDisclosure,
          value: state.lastFmOptIn,
          onChanged: (v) => unawaited(ctrl.setLastFmOptIn(v)),
        ),
        const SizedBox(height: 8),
        SettingsToggleRow(
          key: const Key('integrations-listenbrainz-optin'),
          title: 'ListenBrainz submissions',
          subtitle: IntegrationsUiState.listenBrainzDisclosure,
          value: state.listenBrainzOptIn,
          onChanged: (v) => unawaited(ctrl.setListenBrainzOptIn(v)),
        ),
        const SizedBox(height: 8),
        SettingsToggleRow(
          key: const Key('integrations-release-alerts-optin'),
          title: 'Followed artist release notifications',
          subtitle: IntegrationsUiState.releaseNotificationsDisclosure,
          value: state.releaseNotificationsOptIn,
          onChanged: (v) => unawaited(ctrl.setReleaseNotificationsOptIn(v)),
        ),
      ],
    );
  }
}

// ---- Playback ---------------------------------------------------------------

class _PlaybackPane extends StatelessWidget {
  const _PlaybackPane({
    required this.uiState,
    required this.controller,
  });

  final SettingsUiState uiState;
  final SettingsController controller;

  @override
  Widget build(BuildContext context) {
    final playback = uiState.snapshot.playback;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeading(
          title: 'Crossfade',
          subtitle: 'Blend the end of one track into the next',
        ),
        SettingsChoiceChipGroup<int>(
          options: const [0, 3, 6, 12],
          labelFor: (s) => s == 0 ? 'Off' : '${s}s',
          selected: playback.crossfadeSeconds,
          onSelected: controller.setCrossfade,
        ),
        const SettingsSectionHeading(title: 'Gapless & silence'),
        SettingsToggleRow(
          title: 'Gapless playback',
          subtitle: 'Remove silence between consecutive tracks',
          value: playback.gaplessPlayback,
          onChanged: controller.setGapless,
        ),
        SettingsToggleRow(
          title: 'Skip silence',
          subtitle: 'Auto-advance through tracks of pure silence',
          value: playback.skipSilence,
          onChanged: controller.setSkipSilence,
        ),
        const SettingsSectionHeading(title: 'Data & network'),
        SettingsToggleRow(
          title: 'Data Saver',
          subtitle: 'Reduce streaming bitrate on cellular networks',
          value: playback.dataSaverEnabled,
          onChanged: controller.setDataSaver,
        ),
        const SizedBox(height: 12),
        const SettingsSectionHeading(title: 'Metered quality'),
        SettingsChoiceChipGroup<MeteredQualityPolicy>(
          options: MeteredQualityPolicy.values,
          labelFor: (p) => p.label,
          selected: playback.meteredQuality,
          onSelected: controller.setMeteredQuality,
        ),
        const SettingsSectionHeading(title: 'Display'),
        SettingsToggleRow(
          title: 'Keep screen on',
          subtitle: 'Prevent the display from sleeping during playback',
          value: playback.keepScreenOn,
          onChanged: controller.setKeepScreenOn,
        ),
      ],
    );
  }
}

// ---- Sound & Equalizer ------------------------------------------------------

class _AudioPane extends StatelessWidget {
  const _AudioPane({
    required this.spec,
    required this.dspState,
    required this.onOpenAudioDsp,
  });

  final SettingsTabDescriptor spec;
  final AudioDspUiState dspState;
  final VoidCallback onOpenAudioDsp;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final snapshot = dspState.snapshot;
    final profile = snapshot.resolveEffectiveProfile();
    final presetLabel = profile.activePresetId ?? 'Custom';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeading(
          title: spec.title,
          subtitle: spec.subtitle,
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
                _SummaryLine(
                  label: 'Active output',
                  value: snapshot.activeOutputRoute.label,
                ),
                const SizedBox(height: 6),
                _SummaryLine(
                  label: 'Equalizer',
                  value: profile.eqEnabled ? 'Enabled' : 'Disabled',
                ),
                const SizedBox(height: 6),
                _SummaryLine(label: 'EQ preset', value: presetLabel),
                const SizedBox(height: 6),
                _SummaryLine(
                  label: 'Profile scope',
                  value: snapshot
                      .resolveActiveSourceScope()
                      .label,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        _SettingsPillButton(
          key: const Key('settings-open-audio-dsp'),
          label: 'Open Audio DSP & Equalizer',
          semanticLabel: 'Open Audio DSP and Equalizer screen',
          enabled: true,
          filled: true,
          onPressed: onOpenAudioDsp,
        ),
      ],
    );
  }
}

// ---- Lyrics -----------------------------------------------------------------

class _LyricsPane extends ConsumerWidget {
  const _LyricsPane();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final prefs = ref.watch(lyricsPreferencesProvider);
    final controller = ref.read(lyricsPreferencesProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeading(
          title: 'Lyrics display',
          subtitle: 'Translation, romanization, and timing offset',
        ),
        SettingsToggleRow(
          title: 'Show translation',
          subtitle: 'Display translated lines beneath the original',
          value: prefs.showTranslation,
          onChanged: controller.setShowTranslation,
        ),
        SettingsToggleRow(
          title: 'Show romanization',
          subtitle: 'Display romanized lines for non-Latin lyrics',
          value: prefs.showRomanization,
          onChanged: controller.setShowRomanization,
        ),
        const SettingsSectionHeading(title: 'Global timing offset'),
        DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colors.surface,
            borderRadius: BorderRadius.circular(
              theme.radii.card.clamp(12.0, 20.0),
            ),
            border: Border.all(color: theme.colors.divider, width: 1.0),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Text(
                    'Current: ${prefs.globalOffsetMs}ms',
                    style: theme.typography.body.copyWith(
                      color: vynSettingsInk(theme, theme.colors.textPrimary),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _MiniPillButton(
                      key: const Key('settings-lyrics-offset-minus'),
                      label: '-250ms',
                      semanticLabel: 'Shift lyrics 250 milliseconds earlier',
                      onPressed: () => controller.nudgeGlobalOffset(-250),
                    ),
                    _MiniPillButton(
                      key: const Key('settings-lyrics-offset-reset'),
                      label: 'Reset',
                      semanticLabel: 'Reset global lyrics offset',
                      onPressed: controller.resetGlobalOffset,
                    ),
                    _MiniPillButton(
                      key: const Key('settings-lyrics-offset-plus'),
                      label: '+250ms',
                      semanticLabel: 'Shift lyrics 250 milliseconds later',
                      onPressed: () => controller.nudgeGlobalOffset(250),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SettingsSectionHeading(
          title: 'Source priority',
          subtitle: 'Order lyrics sources are resolved in',
        ),
        for (var i = 0; i < prefs.sourcePriority.length; i++) ...[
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
                vertical: 8.0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: ExcludeSemantics(
                      child: Text(
                        '${i + 1}. ${prefs.sourcePriority[i].label}',
                        style: theme.typography.body.copyWith(
                          color: vynSettingsInk(theme, theme.colors.textPrimary),
                        ),
                      ),
                    ),
                  ),
                  VynPressable(
                    key: Key('settings-lyrics-source-up-$i'),
                    semanticLabel: 'Move ${prefs.sourcePriority[i].label} up',
                    borderRadius: 999.0,
                    enabled: i > 0,
                    onPressed: () => controller.moveSource(i, -1),
                    child: VynIcon.id(
                      VynIconId.chevronUp,
                      size: 18.0,
                      excludeFromSemantics: true,
                    ),
                  ),
                  const SizedBox(width: 4),
                  VynPressable(
                    key: Key('settings-lyrics-source-down-$i'),
                    semanticLabel:
                        'Move ${prefs.sourcePriority[i].label} down',
                    borderRadius: 999.0,
                    enabled: i < prefs.sourcePriority.length - 1,
                    onPressed: () => controller.moveSource(i, 1),
                    child: VynIcon.id(
                      VynIconId.chevronDown,
                      size: 18.0,
                      excludeFromSemantics: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
        ],
        const SettingsSectionHeading(
          title: 'Do not translate',
          subtitle: 'These languages are never auto-translated',
        ),
        SettingsChoiceChipGroup<String>(
          options: const ['en', 'vi', 'ja'],
          labelFor: (code) => switch (code) {
            'en' => 'English',
            'vi' => 'Tiếng Việt',
            _ => '日本語',
          },
          selected: null,
          isSelectedFor: (code) => prefs.doNotTranslateLanguages.contains(code),
          onSelected: controller.toggleDoNotTranslate,
        ),
      ],
    );
  }
}

// ---- Videos -----------------------------------------------------------------

class _VideosPane extends StatelessWidget {
  const _VideosPane({
    required this.spec,
    required this.advanced,
    required this.onOpenNowPlaying,
  });

  final SettingsTabDescriptor spec;
  final AdvancedPlaybackStateEntity advanced;
  final VoidCallback onOpenNowPlaying;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeading(
          title: 'Music Video & PiP',
          subtitle: spec.subtitle,
        ),
        SettingsInlineBanner(
          message: spec.mobilePolicyNote ??
              'Desktop legacy video window options are hidden on mobile.',
          tone: SettingsBannerTone.policy,
        ),
        const SizedBox(height: 12),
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
                _SummaryLine(
                  label: 'Current media',
                  value: advanced.isShowingVideo ? 'Video' : 'Song',
                ),
                const SizedBox(height: 6),
                _SummaryLine(
                  label: 'Picture in Picture',
                  value: advanced.pipCapability.explanation,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        _SettingsPillButton(
          key: const Key('settings-open-now-playing'),
          label: 'Open Now Playing',
          semanticLabel: 'Open Now Playing to switch Song or Video',
          enabled: true,
          filled: true,
          onPressed: onOpenNowPlaying,
        ),
      ],
    );
  }
}

// ---- Downloads --------------------------------------------------------------

class _DownloadsPane extends StatelessWidget {
  const _DownloadsPane({
    required this.downloadsState,
    required this.onOpenDownloads,
    required this.onOpenCached,
  });

  final DownloadsUiState downloadsState;
  final VoidCallback onOpenDownloads;
  final VoidCallback onOpenCached;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final vault = downloadsState.vault;
    final completed = vault.downloads
        .where((d) => d.status == DownloadTaskStatus.completed)
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeading(
          title: 'Downloads & cache',
          subtitle: 'Offline queue, opt-in Smart Downloads, isolated cache',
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
                _SummaryLine(
                  label: 'Completed downloads',
                  value: '$completed',
                ),
                const SizedBox(height: 6),
                _SummaryLine(
                  label: 'Cached entries',
                  value: '${vault.cachedEntries.length}',
                ),
                const SizedBox(height: 6),
                _SummaryLine(
                  label: 'Smart Downloads',
                  value: vault.smartConfig.enabled ? 'Opted in' : 'Off',
                ),
                const SizedBox(height: 6),
                _SummaryLine(
                  label: 'Wi-Fi only',
                  value: vault.smartConfig.wifiOnly ? 'On' : 'Off',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        _SettingsPillButton(
          key: const Key('settings-open-downloads'),
          label: 'Open Downloads',
          semanticLabel: 'Open Downloads screen',
          enabled: true,
          filled: true,
          onPressed: onOpenDownloads,
        ),
        const SizedBox(height: 8),
        _SettingsPillButton(
          key: const Key('settings-open-cached'),
          label: 'Open Cached Library',
          semanticLabel: 'Open Cached Library screen',
          enabled: true,
          onPressed: onOpenCached,
        ),
      ],
    );
  }
}

// ---- Content & Safety -------------------------------------------------------

class _ContentPane extends ConsumerWidget {
  const _ContentPane({
    required this.uiState,
    required this.controller,
  });

  final SettingsUiState uiState;
  final SettingsController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final content = uiState.snapshot.content;
    final library = ref.watch(libraryControllerProvider);
    final snapshot = library.snapshot;
    final scope = library.activeScope;
    final scopeLabel = scope == LibraryIdentityScope.deviceLocal
        ? 'Device-local library'
        : 'Account library';

    final trackNames = <String, String>{
      for (final saved in snapshot.deviceSavedTracks)
        saved.track.id: saved.track.title,
      for (final saved in snapshot.accountSavedTracks)
        saved.track.id: saved.track.title,
      for (final upload in snapshot.uploads)
        upload.track.id: upload.track.title,
    };
    final scopedTracks = <String, String>{
      for (final saved in snapshot.savedTracksFor(scope))
        saved.track.id: saved.track.title,
      for (final upload in snapshot.uploadsFor(scope))
        upload.track.id: upload.track.title,
    };
    final artistNames = <String, String>{
      for (final artist in snapshot.deviceArtists) artist.id: artist.name,
      for (final artist in snapshot.accountArtists) artist.id: artist.name,
    };
    final scopedArtists = <String, String>{
      for (final artist in snapshot.artistsFor(scope)) artist.id: artist.name,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeading(
          title: 'Explicit content',
          subtitle: 'Filter explicit tracks across the whole library',
        ),
        SettingsToggleRow(
          title: 'Hide explicit content',
          subtitle: 'Hide tracks marked explicit from all shelves',
          value: content.hideExplicitContent,
          onChanged: controller.setHideExplicit,
        ),
        SettingsSectionHeading(
          title: 'Hidden tracks',
          subtitle: 'Tracks hidden in $scopeLabel',
        ),
        _HiddenList(
          hiddenIds: content.hiddenTrackIds,
          available: {
            for (final entry in scopedTracks.entries)
              if (!content.hiddenTrackIds.contains(entry.key))
                entry.key: entry.value,
          },
          labelFor: (id) => trackNames[id] ?? id,
          hideLabel: 'Hide',
          unhideLabel: 'Unhide',
          emptyAvailableMessage:
              'No other saved tracks in the $scopeLabel to hide.',
          hide: controller.hideTrack,
          unhide: controller.unhideTrack,
        ),
        SettingsSectionHeading(
          title: 'Hidden artists',
          subtitle: 'Artists hidden in $scopeLabel',
        ),
        _HiddenList(
          hiddenIds: content.hiddenArtistIds,
          available: {
            for (final entry in scopedArtists.entries)
              if (!content.hiddenArtistIds.contains(entry.key))
                entry.key: entry.value,
          },
          labelFor: (id) => artistNames[id] ?? id,
          hideLabel: 'Hide',
          unhideLabel: 'Unhide',
          emptyAvailableMessage:
              'No other saved artists in the $scopeLabel to hide.',
          hide: controller.hideArtist,
          unhide: controller.unhideArtist,
        ),
        const SizedBox(height: 8),
        ExcludeSemantics(
          child: Text(
            'Hidden items stay hidden until you unhide them here.',
            style: theme.typography.caption.copyWith(
              color: vynSettingsInk(theme, theme.colors.textSecondary),
            ),
          ),
        ),
      ],
    );
  }
}

class _HiddenList extends StatelessWidget {
  const _HiddenList({
    required this.hiddenIds,
    required this.available,
    required this.labelFor,
    required this.hideLabel,
    required this.unhideLabel,
    required this.emptyAvailableMessage,
    required this.hide,
    required this.unhide,
  });

  final List<String> hiddenIds;
  final Map<String, String> available;
  final String Function(String id) labelFor;
  final String hideLabel;
  final String unhideLabel;
  final String emptyAvailableMessage;
  final Future<void> Function(String id) hide;
  final Future<void> Function(String id) unhide;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final captionInk = vynSettingsInk(theme, theme.colors.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hiddenIds.isEmpty)
          ExcludeSemantics(
            child: Text(
              'Nothing hidden yet.',
              style: theme.typography.caption.copyWith(color: captionInk),
            ),
          ),
        for (final id in hiddenIds) ...[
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
                vertical: 8.0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: ExcludeSemantics(
                      child: Text(
                        labelFor(id),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.copyWith(
                          color: vynSettingsInk(
                            theme,
                            theme.colors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _MiniPillButton(
                    key: Key('settings-unhide-$id'),
                    label: unhideLabel,
                    semanticLabel: '$unhideLabel ${labelFor(id)}',
                    onPressed: () => unhide(id),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
        ],
        const SizedBox(height: 4),
        if (available.isEmpty)
          ExcludeSemantics(
            child: Text(
              emptyAvailableMessage,
              style: theme.typography.caption.copyWith(color: captionInk),
            ),
          )
        else
          for (final entry in available.entries) ...[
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
                  vertical: 8.0,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: ExcludeSemantics(
                        child: Text(
                          entry.value,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.body.copyWith(
                            color: vynSettingsInk(
                              theme,
                              theme.colors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _MiniPillButton(
                      key: Key('settings-hide-${entry.key}'),
                      label: hideLabel,
                      semanticLabel: '$hideLabel ${entry.value}',
                      onPressed: () => hide(entry.key),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],
      ],
    );
  }
}

// ---- General & Home Layout --------------------------------------------------

class _GeneralPane extends StatelessWidget {
  const _GeneralPane({
    required this.uiState,
    required this.controller,
  });

  final SettingsUiState uiState;
  final SettingsController controller;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final general = uiState.snapshot.general;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeading(title: 'Interface language'),
        SettingsChoiceChipGroup<String>(
          options: [for (final o in InterfaceLanguageOption.supported) o.code],
          labelFor: InterfaceLanguageOption.labelFor,
          selected: general.languageCode,
          onSelected: controller.setLanguage,
        ),
        const SettingsSectionHeading(title: 'Home layout'),
        SettingsToggleRow(
          title: 'Speed Dial',
          subtitle: 'Show the Speed Dial shelf on Home',
          value: general.speedDialEnabled,
          onChanged: controller.setSpeedDial,
        ),
        const SettingsSectionHeading(
          title: 'Home sections',
          subtitle: 'Toggle visibility and reorder shelves',
        ),
        for (var i = 0; i < general.homeSections.length; i++) ...[
          _homeSectionRow(theme, general.homeSections, i),
          const SizedBox(height: 6),
        ],
        const SizedBox(height: 12),
        const VynLanguagePickerCard(),
        const SizedBox(height: 12),
        const VynAdvancedUpstreamControlsCard(),
      ],
    );
  }

  Widget _homeSectionRow(
    VynThemeData theme,
    List<HomeSectionPrefEntity> sections,
    int i,
  ) {
    final section = sections[i];
    return Builder(
      builder: (context) {
        return DecoratedBox(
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
                vertical: 8.0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: ExcludeSemantics(
                      child: Text(
                        section.label,
                        style: theme.typography.body.copyWith(
                          color: vynSettingsInk(theme, theme.colors.textPrimary),
                        ),
                      ),
                    ),
                  ),
                  VynPressable(
                    key: Key('settings-home-visible-${section.id}'),
                    semanticLabel:
                        '${section.label}, ${section.visible ? 'visible' : 'hidden'}',
                    selected: section.visible,
                    borderRadius: 999.0,
                    onPressed: () =>
                        controller.setHomeSectionVisible(section.id, !section.visible),
                    child: ExcludeSemantics(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          VynIcon.id(
                            VynIconId.check,
                            size: 14.0,
                            color: section.visible
                                ? vynSettingsInk(
                                    theme,
                                    theme.colors.accent,
                                    onAccentMuted: true,
                                  )
                                : vynSettingsInk(
                                    theme,
                                    theme.colors.textSecondary,
                                  ),
                            excludeFromSemantics: true,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            section.visible ? 'On' : 'Off',
                            style: theme.typography.caption.copyWith(
                              color: section.visible
                                  ? vynSettingsInk(
                                      theme,
                                      theme.colors.accent,
                                      onAccentMuted: true,
                                    )
                                  : vynSettingsInk(
                                      theme,
                                      theme.colors.textSecondary,
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  VynPressable(
                    key: Key('settings-home-up-${section.id}'),
                    semanticLabel: 'Move ${section.label} up',
                    borderRadius: 999.0,
                    enabled: i > 0,
                    onPressed: () => controller.moveHomeSection(section.id, -1),
                    child: VynIcon.id(
                      VynIconId.chevronUp,
                      size: 18.0,
                      excludeFromSemantics: true,
                    ),
                  ),
                  const SizedBox(width: 4),
                  VynPressable(
                    key: Key('settings-home-down-${section.id}'),
                    semanticLabel: 'Move ${section.label} down',
                    borderRadius: 999.0,
                    enabled: i < sections.length - 1,
                    onPressed: () => controller.moveHomeSection(section.id, 1),
                    child: VynIcon.id(
                      VynIconId.chevronDown,
                      size: 18.0,
                      excludeFromSemantics: true,
                    ),
                  ),
                ],
              ),
            ),
        );
      },
    );
  }
}

// ---- Keyboard Shortcuts -----------------------------------------------------

class _ShortcutsPane extends StatelessWidget {
  const _ShortcutsPane();

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final categories = <String>{
      for (final s in KeyboardShortcutEntity.tabletDefaults) s.category,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsSectionHeading(
          title: 'Hardware keyboard shortcuts',
          subtitle: 'Bindings for iPad and tablet hardware keyboards',
        ),
        for (final category in categories) ...[
          ExcludeSemantics(
            child: Text(
              category,
              style: theme.typography.bodySmall.copyWith(
                color: vynSettingsInk(theme, theme.colors.textSecondary),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 6),
          for (final shortcut in KeyboardShortcutEntity.tabletDefaults)
            if (shortcut.category == category) ...[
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
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final action = ExcludeSemantics(
                        child: Text(
                          shortcut.actionLabel,
                          style: theme.typography.body.copyWith(
                            color: vynSettingsInk(
                              theme,
                              theme.colors.textPrimary,
                            ),
                          ),
                        ),
                      );
                      final chord = DecoratedBox(
                        decoration: BoxDecoration(
                          color: theme.colors.accentMuted,
                          borderRadius: BorderRadius.circular(8.0),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8.0,
                            vertical: 4.0,
                          ),
                          child: ExcludeSemantics(
                            child: Text(
                              shortcut.chordLabel,
                              style: theme.typography.caption.copyWith(
                                color: vynSettingsInk(
                                  theme,
                                  theme.colors.accent,
                                  onAccentMuted: true,
                                ),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      );
                      if (constraints.maxWidth < 460.0) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            action,
                            const SizedBox(height: 6),
                            chord,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: action),
                          const SizedBox(width: 8),
                          chord,
                        ],
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 6),
            ],
        ],
      ],
    );
  }
}

// ---- Desktop-only N/A policies ----------------------------------------------

class _DesktopNAPane extends StatelessWidget {
  const _DesktopNAPane({required this.spec});

  final SettingsTabDescriptor spec;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeading(
          title: spec.title,
          subtitle: spec.subtitle,
        ),
        SettingsInlineBanner(
          message:
              spec.mobilePolicyNote ??
              'This setting is desktop-only and not applicable on mobile.',
          tone: SettingsBannerTone.policy,
        ),
        const SizedBox(height: 12),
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
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Legacy symbol: ${spec.legacySymbol}',
                    style: theme.typography.bodySmall.copyWith(
                      color: vynSettingsInk(theme, theme.colors.textSecondary),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Not applicable on mobile — no desktop IPC controls are '
                    'fabricated here.',
                    style: theme.typography.caption.copyWith(
                      color: vynSettingsInk(theme, theme.colors.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---- Shared small pieces ----------------------------------------------------

class _PaneLabel extends StatelessWidget {
  const _PaneLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return ExcludeSemantics(
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.typography.body.copyWith(
          color: vynSettingsInk(theme, theme.colors.textPrimary),
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.connected});

  final String label;
  final bool connected;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final tint = connected
        ? theme.colors.success.withValues(alpha: 0.14)
        : theme.colors.disabledSurface;
    final ink = vynSettingsReadableInk(
      connected ? theme.colors.success : theme.colors.textSecondary,
      [theme.colors.background, theme.colors.surface, tint],
      theme,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(999.0),
        border: Border.all(color: theme.colors.divider, width: 1.0),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 3.0),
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

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: ExcludeSemantics(
            child: Text(
              label,
              style: theme.typography.bodySmall.copyWith(
                color: vynSettingsInk(theme, theme.colors.textSecondary),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 3,
          child: ExcludeSemantics(
            child: Text(
              value,
              style: theme.typography.body.copyWith(
                color: vynSettingsInk(theme, theme.colors.textPrimary),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SettingsPillButton extends StatelessWidget {
  const _SettingsPillButton({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.enabled,
    required this.onPressed,
    this.filled = false,
  });

  final String label;
  final String semanticLabel;
  final bool enabled;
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
    final disabledInk = vynSettingsInk(
      theme,
      theme.colors.textSecondary,
      onDisabled: true,
    );
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: VynPressable(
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
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 10.0,
            ),
            child: ExcludeSemantics(
              child: Text(
                label,
                style: theme.typography.body.copyWith(
                  color: enabled ? enabledInk : disabledInk,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniPillButton extends StatelessWidget {
  const _MiniPillButton({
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
    final ink = vynSettingsInk(theme, theme.colors.textPrimary);
    return VynPressable(
      semanticLabel: semanticLabel,
      borderRadius: 999.0,
      onPressed: onPressed,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colors.surfaceElevated,
          borderRadius: BorderRadius.circular(999.0),
          border: Border.all(color: theme.colors.divider, width: 1.0),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 6.0),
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
      ),
    );
  }
}