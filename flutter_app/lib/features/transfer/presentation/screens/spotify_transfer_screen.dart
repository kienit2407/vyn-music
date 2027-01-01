import 'dart:async';

import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/bridge/core_gateway.dart';
import '../../../../design_system/design_system.dart';
import '../../../settings/presentation/widgets/settings_account_widgets.dart';
import '../controllers/spotify_transfer_controller.dart';
import '../providers/spotify_transfer_providers.dart';

/// Spotify → YouTube Music transfer screen (`/spotify-transfer`).
///
/// Widgets-only (zero Material/Cupertino imports), using Vyn design tokens:
/// - Public Spotify playlist links work without signing in.
/// - Signed-in Spotify sessions (via `sp_dc` paste or InAppWebView) list
///   private playlists and Liked Songs.
/// - Supports resume banner for interrupted transfers, live progress with
///   pause/cancel, doubtful-match review (keep/pick/skip), Sync toggle, and
///   honest completion summary.
class SpotifyTransferScreen extends ConsumerStatefulWidget {
  const SpotifyTransferScreen({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  ConsumerState<SpotifyTransferScreen> createState() =>
      _SpotifyTransferScreenState();
}

class _SpotifyTransferScreenState extends ConsumerState<SpotifyTransferScreen> {
  final TextEditingController _linkController = TextEditingController();
  final FocusNode _linkFocus = FocusNode();
  final GlobalKey<EditableTextState> _linkKey = GlobalKey<EditableTextState>();

  final TextEditingController _destNameController = TextEditingController();
  final FocusNode _destNameFocus = FocusNode();
  final GlobalKey<EditableTextState> _destNameKey =
      GlobalKey<EditableTextState>();

  @override
  void dispose() {
    _linkController.dispose();
    _linkFocus.dispose();
    _destNameController.dispose();
    _destNameFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String>(
      spotifyTransferControllerProvider.select((s) => s.destName),
      (_, next) {
        if (_destNameController.text != next) {
          _destNameController.value = TextEditingValue(
            text: next,
            selection: TextSelection.collapsed(offset: next.length),
          );
        }
      },
    );

    final state = ref.watch(spotifyTransferControllerProvider);
    final controller = ref.read(spotifyTransferControllerProvider.notifier);
    final parentTheme = VynTheme.of(context);
    final safePadding = MediaQuery.paddingOf(context);
    final safeOrigin = Offset(safePadding.left, safePadding.top);

    return ColoredBox(
      key: const Key('screen-spotify-transfer'),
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
                        hPad > 12 ? hPad - 4 : 8,
                        10,
                        hPad,
                        6,
                      ),
                      child: Row(
                        children: [
                          VynPressable(
                            key: const Key('spotify-transfer-back'),
                            semanticLabel: 'Back',
                            borderRadius: 999,
                            onPressed: widget.onBack,
                            child: ExcludeSemantics(
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: VynIcon.id(
                                  VynIconId.chevronLeft,
                                  size: 22,
                                  color: theme.colors.textPrimary,
                                  excludeFromSemantics: true,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Spotify transfer',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.typography.pageTitle.copyWith(
                                color: theme.colors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (state.error != null)
                      Padding(
                        padding: EdgeInsetsDirectional.fromSTEB(
                          hPad,
                          4,
                          hPad,
                          8,
                        ),
                        child: DecoratedBox(
                          key: const Key('spotify-transfer-error'),
                          decoration: BoxDecoration(
                            color: theme.highContrast
                                ? theme.colors.surface
                                : theme.colors.error.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: theme.colors.error,
                              width: theme.highContrast ? 1.5 : 1.0,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Text(
                              state.error!,
                              style: theme.typography.bodySmall.copyWith(
                                color: theme.colors.textPrimary,
                              ),
                            ),
                          ),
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
                          return _buildResponsiveBody(
                            context,
                            state: state,
                            controller: controller,
                            theme: theme,
                            hinge: bodyHinge,
                            layout: layout,
                            hPad: hPad,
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

  Widget _buildResponsiveBody(
    BuildContext context, {
    required SpotifyTransferUiState state,
    required SpotifyTransferController controller,
    required VynThemeData theme,
    required VynHingeGeometry hinge,
    required VynLayoutClass layout,
    required double hPad,
  }) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final useVerticalHingeSplit =
        hinge.hasVerticalSplit &&
        hinge.leftPaneWidth >= 200.0 &&
        hinge.rightPaneWidth >= 200.0;
    final useHorizontalHingeSplit =
        hinge.hasHorizontalSplit &&
        hinge.topPaneHeight >= 140.0 &&
        hinge.bottomPaneHeight >= 140.0;

    if (state.job != null) {
      final jobContent = Padding(
        padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 28),
        child: _buildJobView(state, controller, theme),
      );
      if (useVerticalHingeSplit) {
        final useRight = hinge.rightPaneWidth >= hinge.leftPaneWidth;
        final scrollPane = SingleChildScrollView(child: jobContent);
        return Row(
          textDirection: TextDirection.ltr,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: hinge.leftPaneWidth,
              child: useRight ? const SizedBox.shrink() : scrollPane,
            ),
            SizedBox(
              key: const Key('spotify-transfer-hinge-spacer'),
              width: hinge.hingeWidth,
            ),
            SizedBox(
              width: hinge.rightPaneWidth,
              child: useRight ? scrollPane : const SizedBox.shrink(),
            ),
          ],
        );
      }
      if (useHorizontalHingeSplit) {
        final useBottom = hinge.bottomPaneHeight >= hinge.topPaneHeight;
        final scrollPane = SingleChildScrollView(child: jobContent);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: hinge.topPaneHeight,
              child: useBottom ? const SizedBox.shrink() : scrollPane,
            ),
            SizedBox(
              key: const Key('spotify-transfer-horizontal-hinge-spacer'),
              height: hinge.horizontalHingeHeight,
            ),
            SizedBox(
              height: hinge.bottomPaneHeight,
              child: useBottom ? scrollPane : const SizedBox.shrink(),
            ),
          ],
        );
      }
      return SingleChildScrollView(
        key: const Key('spotify-transfer-scroll-view'),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: layout.maxReadableWidth),
            child: jobContent,
          ),
        ),
      );
    }

    final accountAndSourcePane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 12),
      child: _buildAccountAndSourceColumn(context, state, controller, theme),
    );
    final destinationPane = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(hPad, 8, hPad, 28),
      child: _buildDestinationColumn(state, controller, theme),
    );

    if (useVerticalHingeSplit) {
      final startPane = SingleChildScrollView(child: accountAndSourcePane);
      final endPane = SingleChildScrollView(child: destinationPane);
      final physicalLeft = isRtl ? endPane : startPane;
      final physicalRight = isRtl ? startPane : endPane;
      return Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: hinge.leftPaneWidth, child: physicalLeft),
          SizedBox(
            key: const Key('spotify-transfer-hinge-spacer'),
            width: hinge.hingeWidth,
          ),
          SizedBox(width: hinge.rightPaneWidth, child: physicalRight),
        ],
      );
    }

    if (useHorizontalHingeSplit) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: hinge.topPaneHeight,
            child: SingleChildScrollView(child: accountAndSourcePane),
          ),
          SizedBox(
            key: const Key('spotify-transfer-horizontal-hinge-spacer'),
            height: hinge.horizontalHingeHeight,
          ),
          SizedBox(
            height: hinge.bottomPaneHeight,
            child: SingleChildScrollView(child: destinationPane),
          ),
        ],
      );
    }

    return SingleChildScrollView(
      key: const Key('spotify-transfer-scroll-view'),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: layout.maxReadableWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [accountAndSourcePane, destinationPane],
          ),
        ),
      ),
    );
  }

  Widget _buildAccountAndSourceColumn(
    BuildContext context,
    SpotifyTransferUiState state,
    SpotifyTransferController controller,
    VynThemeData theme,
  ) {
    final account = state.account;
    final resumable = state.resumable;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Spotify Account Card (optional for public links, required for private/Liked)
        _CardBox(
          theme: theme,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    account.signedIn
                        ? (account.name == null || account.name!.isEmpty
                              ? 'Signed in to Spotify'
                              : 'Signed in as ${account.name}')
                        : 'Spotify account (optional for public links)',
                    style: theme.typography.songTitle.copyWith(
                      color: theme.colors.textPrimary,
                    ),
                  ),
                  if (account.signedIn)
                    _ActionPill(
                      key: const Key('spotify-transfer-signout'),
                      label: 'Sign out',
                      semanticLabel: 'Sign out of Spotify',
                      enabled: !state.busy,
                      onPressed: () => unawaited(controller.signOutSpotify()),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                account.signedIn
                    ? 'Private playlists and Liked Songs are loaded locally on demand.'
                    : 'Sign in to access private playlists & Liked Songs, or paste any public Spotify playlist link below without signing in.',
                style: theme.typography.bodySmall.copyWith(
                  color: theme.colors.textSecondary,
                ),
              ),
              if (!account.signedIn) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _ActionPill(
                      key: const Key('spotify-transfer-signin-cookie'),
                      label: state.busy ? 'Signing in…' : 'Sign in with cookie',
                      semanticLabel: 'Sign in to Spotify with sp_dc cookie',
                      emphasized: true,
                      enabled: !state.busy,
                      onPressed: () async {
                        final cookie =
                            await showSpotifyCookiePasteDialog(context);
                        if (cookie == null) return;
                        await controller.setCookie(cookie);
                      },
                    ),
                    _ActionPill(
                      key: const Key('spotify-transfer-signin-webview'),
                      label: 'Sign in with Spotify',
                      semanticLabel: 'Sign in to Spotify in an in-app webview',
                      enabled: !state.busy,
                      onPressed: () async {
                        final cookie = await showSpotifyWebviewSignIn(context);
                        if (cookie == null) return;
                        await controller.setCookie(cookie);
                      },
                    ),
                  ],
                ),
              ],
              if (account.failed != null) ...[
                const SizedBox(height: 8),
                Text(
                  account.failed!,
                  style: theme.typography.bodySmall.copyWith(
                    color: theme.highContrast
                        ? theme.colors.textPrimary
                        : theme.colors.error,
                  ),
                ),
              ],
              if (account.loading) ...[
                const SizedBox(height: 10),
                _ProgressStrip(progress: 0.4, color: theme.colors.accent),
              ],
            ],
          ),
        ),

        // 2. Resumable Transfer Banner
        if (resumable != null) ...[
          const SizedBox(height: 12),
          _CardBox(
            key: const Key('spotify-transfer-resumable'),
            theme: theme,
            borderColor: theme.colors.accent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Interrupted transfer found',
                  style: theme.typography.songTitle.copyWith(
                    color: theme.colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${resumable.name} (${resumable.searched}/${resumable.total} tracks matched). '
                  'Resume where you left off without repeating searches.',
                  style: theme.typography.bodySmall.copyWith(
                    color: theme.colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _ActionPill(
                      key: const Key('spotify-transfer-resume'),
                      label: 'Resume transfer',
                      semanticLabel: 'Resume interrupted Spotify transfer',
                      emphasized: true,
                      enabled: !state.busy,
                      onPressed: () =>
                          unawaited(controller.start(resume: true)),
                    ),
                    _ActionPill(
                      key: const Key('spotify-transfer-resume-discard'),
                      label: 'Discard',
                      semanticLabel: 'Discard saved transfer progress',
                      enabled: !state.busy,
                      onPressed: () => unawaited(controller.discardResumable()),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],

        // 3. Source Picker (Library when signed in + Public Link always available)
        const SizedBox(height: 14),
        Text(
          'Source',
          style: theme.typography.sectionTitle.copyWith(
            color: theme.colors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        if (account.signedIn && account.library.isNotEmpty) ...[
          for (final entry in account.library) ...[
            _SelectableRow(
              key: Key('spotify-transfer-source-${entry.id}'),
              title: entry.name,
              subtitle: entry.count == null ? null : '${entry.count} tracks',
              selected: state.selectedSourceId == entry.id,
              onTap: () => controller.selectSource(entry.id),
            ),
            const SizedBox(height: 6),
          ],
        ],
        _VynTextInput(
          editableKey: _linkKey,
          inputKey: const Key('spotify-transfer-link'),
          controller: _linkController,
          focusNode: _linkFocus,
          placeholder: 'Paste a public Spotify playlist link or URI…',
          semanticLabel: 'Spotify playlist link',
          onSubmitted: (val) => unawaited(controller.lookupLink(val)),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: _ActionPill(
            key: const Key('spotify-transfer-lookup-btn'),
            label: 'Look up link',
            semanticLabel: 'Look up pasted Spotify playlist link',
            enabled: !state.busy,
            onPressed: () =>
                unawaited(controller.lookupLink(_linkController.text)),
          ),
        ),
        if (state.lookup != null) ...[
          const SizedBox(height: 8),
          if (state.lookup!.error != null)
            Text(
              state.lookup!.error!,
              style: theme.typography.bodySmall.copyWith(
                color: theme.highContrast
                    ? theme.colors.textPrimary
                    : theme.colors.error,
              ),
            )
          else if (state.lookup!.entry != null)
            _SelectableRow(
              key: Key('spotify-transfer-lookup-${state.lookup!.entry!.id}'),
              title: state.lookup!.entry!.name,
              subtitle: state.lookup!.entry!.count == null
                  ? 'Public playlist'
                  : 'Public playlist · ${state.lookup!.entry!.count} tracks',
              selected: state.selectedSourceId == state.lookup!.entry!.id,
              onTap: () => controller.selectSource(state.lookup!.entry!.id),
            )
          else
            Text(
              'Looking up playlist…',
              style: theme.typography.bodySmall.copyWith(
                color: theme.colors.textSecondary,
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildDestinationColumn(
    SpotifyTransferUiState state,
    SpotifyTransferController controller,
    VynThemeData theme,
  ) {
    final canStart =
        state.selectedSourceId != null &&
        (state.destKind == 'liked' || state.destName.trim().isNotEmpty) &&
        !state.busy;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 4. Destination & Sync Mode
        Text(
          'Destination on YouTube Music',
          style: theme.typography.sectionTitle.copyWith(
            color: theme.colors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _ActionPill(
              key: const Key('spotify-transfer-dest-playlist'),
              label: 'New private playlist',
              semanticLabel: 'Save to a new private YouTube Music playlist',
              emphasized: state.destKind == 'playlist',
              selected: state.destKind == 'playlist',
              onPressed: () =>
                  controller.setDest(kind: 'playlist', name: state.destName),
            ),
            _ActionPill(
              key: const Key('spotify-transfer-dest-liked'),
              label: 'Liked Music',
              semanticLabel: 'Add matched songs to Liked Music',
              emphasized: state.destKind == 'liked',
              selected: state.destKind == 'liked',
              onPressed: () => controller.setDest(kind: 'liked'),
            ),
          ],
        ),
        if (state.destKind == 'playlist') ...[
          const SizedBox(height: 10),
          _VynTextInput(
            editableKey: _destNameKey,
            inputKey: const Key('spotify-transfer-dest-name'),
            controller: _destNameController,
            focusNode: _destNameFocus,
            placeholder: 'Playlist name on YouTube Music',
            semanticLabel: 'Destination playlist name',
            onChanged: controller.setDestName,
          ),
          const SizedBox(height: 10),
          _SelectableRow(
            key: const Key('spotify-transfer-sync-toggle'),
            title: 'Keep playlist in sync',
            subtitle: state.syncEnabled
                ? 'On — future checks will sync newly added Spotify tracks.'
                : 'Off — one-time copy only.',
            selected: state.syncEnabled,
            onTap: controller.toggleSyncEnabled,
          ),
        ],

        const SizedBox(height: 16),
        _ActionPill(
          key: const Key('spotify-transfer-start'),
          label: state.busy ? 'Starting…' : 'Start transfer',
          semanticLabel: 'Start Spotify to YouTube Music transfer',
          emphasized: true,
          enabled: canStart,
          onPressed: () => unawaited(controller.start()),
        ),
      ],
    );
  }

  Widget _buildJobView(
    SpotifyTransferUiState state,
    SpotifyTransferController controller,
    VynThemeData theme,
  ) {
    final job = state.job!;
    final phase = job.phase;

    if (phase == 'review') {
      return _buildReviewView(job, controller, theme);
    }

    if (phase == 'done') {
      final s = job.summary;
      return _CardBox(
        key: const Key('spotify-transfer-done'),
        theme: theme,
        borderColor: theme.colors.success,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Transfer complete',
              style: theme.typography.sectionTitle.copyWith(
                color: theme.colors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              s == null
                  ? 'Finished transferring ${job.name}.'
                  : 'Added ${s.added} track(s)'
                        '${s.already > 0 ? ' · ${s.already} already present' : ''}'
                        '${s.duplicates > 0 ? ' · ${s.duplicates} duplicates skipped' : ''}'
                        '${s.playlists.isNotEmpty ? ' · ${s.playlists.length} playlist(s) created' : ''}.',
              style: theme.typography.bodySmall.copyWith(
                color: theme.colors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: _ActionPill(
                key: const Key('spotify-transfer-dismiss'),
                label: 'Done',
                semanticLabel: 'Close transfer summary',
                emphasized: true,
                onPressed: () => unawaited(controller.dismiss()),
              ),
            ),
          ],
        ),
      );
    }

    if (phase == 'failed') {
      return _CardBox(
        key: const Key('spotify-transfer-failed'),
        theme: theme,
        borderColor: theme.colors.error,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Transfer stopped',
              style: theme.typography.sectionTitle.copyWith(
                color: theme.colors.error,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              job.failed ?? 'The transfer could not complete.',
              style: theme.typography.bodySmall.copyWith(
                color: theme.colors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: _ActionPill(
                key: const Key('spotify-transfer-dismiss'),
                label: 'Back to transfer',
                semanticLabel: 'Return to transfer setup',
                onPressed: () => unawaited(controller.dismiss()),
              ),
            ),
          ],
        ),
      );
    }

    final total = job.readTotal > 0
        ? job.readTotal
        : (job.savingTotal > 0 ? job.savingTotal : 1);
    final done = switch (phase) {
      'reading' => job.readDone,
      'saving' => job.savingDone,
      _ => job.found + job.unsure + job.missing + job.skipped,
    };
    final fraction = (done / total).clamp(0.0, 1.0);
    final phaseLabel = switch (phase) {
      'reading' => 'Reading Spotify tracks (${job.readDone}/${job.readTotal})',
      'searching' =>
        'Matching on YouTube Music (${job.found} matched, ${job.unsure} to review, ${job.missing} missing)',
      'checking' => 'Checking doubtful matches…',
      'saving' => 'Saving to YouTube Music (${job.savingDone}/${job.savingTotal})',
      _ => 'Working…',
    };

    return _CardBox(
      key: const Key('spotify-transfer-progress'),
      theme: theme,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            job.name.isEmpty ? 'Transferring…' : job.name,
            style: theme.typography.sectionTitle.copyWith(
              color: theme.colors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            job.paused ? 'Paused — $phaseLabel' : phaseLabel,
            style: theme.typography.bodySmall.copyWith(
              color: theme.colors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          _ProgressStrip(progress: fraction, color: theme.colors.accent),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _ActionPill(
                key: const Key('spotify-transfer-pause'),
                label: job.paused ? 'Resume' : 'Pause',
                semanticLabel: job.paused ? 'Resume transfer' : 'Pause transfer',
                onPressed: () => unawaited(controller.setPaused(!job.paused)),
              ),
              _ActionPill(
                key: const Key('spotify-transfer-cancel'),
                label: 'Cancel',
                semanticLabel: 'Cancel transfer and discard progress',
                onPressed: () => unawaited(controller.cancel()),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildReviewView(
    TransferJobEntity job,
    SpotifyTransferController controller,
    VynThemeData theme,
  ) {
    return Column(
      key: const Key('spotify-transfer-review'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Review doubtful matches (${job.doubts.length})',
          style: theme.typography.sectionTitle.copyWith(
            color: theme.colors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Confirm or skip tracks that did not match with high confidence before creating the playlist.',
          style: theme.typography.bodySmall.copyWith(
            color: theme.colors.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        for (final doubt in job.doubts) ...[
          _CardBox(
            key: Key('spotify-review-item-${doubt.index}'),
            theme: theme,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  doubt.title,
                  style: theme.typography.songTitle.copyWith(
                    color: theme.colors.textPrimary,
                  ),
                ),
                if (doubt.artists.isNotEmpty)
                  Text(
                    doubt.artists.join(', '),
                    style: theme.typography.caption.copyWith(
                      color: theme.colors.textSecondary,
                    ),
                  ),
                if (doubt.candidates.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Best match: ${doubt.candidates.first.title}',
                    style: theme.typography.bodySmall.copyWith(
                      color: theme.colors.textPrimary,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _ActionPill(
                      key: Key('spotify-review-keep-${doubt.index}'),
                      label: doubt.decision == 'keep' ? 'Kept' : 'Keep',
                      semanticLabel: 'Keep match for ${doubt.title}',
                      selected: doubt.decision == 'keep',
                      emphasized: doubt.decision == 'keep',
                      onPressed: () => unawaited(
                        controller.decide(index: doubt.index, decision: 'keep'),
                      ),
                    ),
                    _ActionPill(
                      key: Key('spotify-review-skip-${doubt.index}'),
                      label: doubt.decision == 'skip' ? 'Skipped' : 'Skip',
                      semanticLabel: 'Skip ${doubt.title}',
                      selected: doubt.decision == 'skip',
                      onPressed: () => unawaited(
                        controller.decide(index: doubt.index, decision: 'skip'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 8),
        _ActionPill(
          key: const Key('spotify-transfer-finish-review'),
          label: 'Finish review & save',
          semanticLabel: 'Finish review and save playlist to YouTube Music',
          emphasized: true,
          onPressed: () => unawaited(controller.finishReview()),
        ),
      ],
    );
  }
}

class _CardBox extends StatelessWidget {
  const _CardBox({
    super.key,
    required this.theme,
    required this.child,
    this.borderColor,
  });

  final VynThemeData theme;
  final Widget child;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: borderColor ?? theme.colors.divider,
          width: theme.highContrast ? 1.5 : 1.0,
        ),
      ),
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    );
  }
}

class _ProgressStrip extends StatelessWidget {
  const _ProgressStrip({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: ColoredBox(
        color: theme.colors.surfaceElevated,
        child: SizedBox(
          height: 6,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: FractionallySizedBox(
              widthFactor: progress.clamp(0.05, 1.0),
              child: ColoredBox(color: color, child: const SizedBox.expand()),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.onPressed,
    this.emphasized = false,
    this.selected = false,
    this.enabled = true,
  });

  final String label;
  final String semanticLabel;
  final VoidCallback onPressed;
  final bool emphasized;
  final bool selected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final bg = !enabled
        ? theme.colors.disabledSurface
        : (emphasized ? theme.colors.accent : theme.colors.surfaceElevated);
    final fg = !enabled
        ? theme.colors.disabledForeground
        : (emphasized ? theme.colors.onAccent : theme.colors.textPrimary);

    return VynPressable(
      semanticLabel: semanticLabel,
      selected: selected,
      enabled: enabled,
      borderRadius: 999,
      onPressed: enabled ? onPressed : null,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected || emphasized
                  ? theme.colors.accent
                  : theme.colors.divider,
              width: theme.highContrast ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Text(
              label,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.bodySmall.copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectableRow extends StatelessWidget {
  const _SelectableRow({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return VynPressable(
      semanticLabel: subtitle == null ? title : '$title, $subtitle',
      selected: selected,
      borderRadius: 12,
      onPressed: onTap,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected
                ? theme.colors.accent.withValues(alpha: 0.14)
                : theme.colors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? theme.colors.accent : theme.colors.divider,
              width: (selected || theme.highContrast) ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                VynIcon.id(
                  selected ? VynIconId.check : VynIconId.disc3,
                  size: 18,
                  color: selected
                      ? theme.colors.accent
                      : theme.colors.textSecondary,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.songTitle.copyWith(
                          color: theme.colors.textPrimary,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.caption.copyWith(
                            color: theme.colors.textSecondary,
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
    );
  }
}

class _VynTextInput extends StatelessWidget {
  const _VynTextInput({
    required this.editableKey,
    required this.inputKey,
    required this.controller,
    required this.focusNode,
    required this.placeholder,
    required this.semanticLabel,
    this.onChanged,
    this.onSubmitted,
  });

  final GlobalKey<EditableTextState> editableKey;
  final Key inputKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String placeholder;
  final String semanticLabel;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final minTarget = VynTouchTarget.minForContext(context);
    return Semantics(
      textField: true,
      label: semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          focusNode.requestFocus();
          editableKey.currentState?.requestKeyboard();
        },
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minTarget),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colors.surfaceElevated,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: theme.colors.divider,
                width: theme.highContrast ? 1.5 : 1.0,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (context, val, _) => Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: [
                    if (val.text.isEmpty)
                      ExcludeSemantics(
                        child: IgnorePointer(
                          child: Text(
                            placeholder,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.bodySmall.copyWith(
                              color: theme.colors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    KeyedSubtree(
                      key: inputKey,
                      child: EditableText(
                        key: editableKey,
                        controller: controller,
                        focusNode: focusNode,
                        autofocus: false,
                        maxLines: 1,
                        textInputAction: TextInputAction.done,
                        style: theme.typography.body.copyWith(
                          color: theme.colors.textPrimary,
                        ),
                        cursorColor: theme.colors.accent,
                        backgroundCursorColor: theme.colors.divider,
                        onChanged: onChanged,
                        onSubmitted: onSubmitted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
