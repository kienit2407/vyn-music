import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../domain/entities/lyrics_advanced_entities.dart';
import '../../domain/entities/lyrics_document.dart';
import '../controllers/lyrics_controller.dart';

/// Timed Lyrics / Karaoke pane (`MIGRATION_PLAN.md` §2.5, §7.5, §12).
///
/// Architecture guarantees:
/// - **Single audio clock**: subscribes exclusively to `playbackPositionProvider`
///   inside `_KaraokeLinesViewport` (zero second timer, zero duplicate clock).
///   List-level rebuilds fire ONLY when `activeLineIndex` changes; intra-line
///   10 Hz word sweep ticks rebuild strictly the single active line widget.
/// - **Word-by-word karaoke sweep** for Enhanced-LRC (`<mm:ss.xx>`) and clean
///   line-level highlight for standard `[mm:ss.xx]` LRC.
/// - **Manual scroll detachment**: scrolling manually pauses auto-follow and
///   reveals a floating Liquid Glass `"Back to current line"` pill without
///   fighting the listener's gesture.
/// - **Per-track timing nudger** (`-0.1s` / reset / `+0.1s`) + tap-line-to-seek.
/// - **Honest missing/unsynced states**: never fabricates placeholder lyrics.
class KaraokeLyricsPane extends ConsumerStatefulWidget {
  const KaraokeLyricsPane({super.key});

  @override
  ConsumerState<KaraokeLyricsPane> createState() => _KaraokeLyricsPaneState();
}

class _KaraokeLyricsPaneState extends ConsumerState<KaraokeLyricsPane> {
  String? _manualError;
  String? _importNotice;
  String? _sharePreview;
  late final TextEditingController _manualController;
  final FocusNode _manualFocus = FocusNode();
  final GlobalKey<EditableTextState> _manualEditableKey =
      GlobalKey<EditableTextState>();

  @override
  void initState() {
    super.initState();
    _manualController = TextEditingController(
      text: ref.read(karaokeManualDraftProvider),
    );
  }

  @override
  void dispose() {
    _manualController.dispose();
    _manualFocus.dispose();
    super.dispose();
  }

  void _syncDraft(String value) {
    if (ref.read(karaokeManualDraftProvider) != value) {
      ref.read(karaokeManualDraftProvider.notifier).state = value;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(
      playbackProvider.select((p) => p.currentTrack?.id),
      (prev, next) {
        if (prev != next) {
          _manualController.clear();
          _syncDraft('');
          if (mounted) {
            setState(() {
              _manualError = null;
              _importNotice = null;
              _sharePreview = null;
            });
          }
        }
      },
    );

    final theme = VynTheme.of(context);
    final optionsOpen = ref.watch(karaokeOptionsOpenProvider);
    final currentTrack = ref.watch(
      playbackProvider.select((p) => p.currentTrack),
    );
    final trackId = currentTrack?.id;
    final bundle = ref.watch(activeLyricsBundleProvider);
    final doc = bundle?.document;
    final perTrackOffsetMs = ref.watch(
      lyricsOffsetProvider.select(
        (map) => trackId == null ? 0 : (map[trackId] ?? 0),
      ),
    );
    final prefs = ref.watch(lyricsPreferencesProvider);
    final effectiveOffsetMs = (perTrackOffsetMs + prefs.globalOffsetMs).clamp(
      -LrcParser.maxOffsetMs,
      LrcParser.maxOffsetMs,
    );

    if (trackId == null) {
      return const _KaraokeEmptyMessage(
        key: Key('karaoke-no-track-state'),
        icon: VynIconId.micVocal,
        title: 'No track playing',
        subtitle: 'Start a track from Home to follow live synced lyrics.',
      );
    }

    void toggleOptions() {
      ref.read(karaokeOptionsOpenProvider.notifier).state = !optionsOpen;
    }

    final optionsPanel = optionsOpen
        ? Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _KaraokeOptionsPanel(
              trackId: trackId,
              trackTitle: currentTrack?.title ?? '',
              artistLine: currentTrack?.artistLine ?? '',
              bundle: bundle,
              prefs: prefs,
              manualController: _manualController,
              manualFocus: _manualFocus,
              manualEditableKey: _manualEditableKey,
              manualError: _manualError,
              importNotice: _importNotice,
              sharePreview: _sharePreview,
              onDraftChanged: _syncDraft,
              onImportSubmit: () {
                final err = ref
                    .read(manualImportedLyricsProvider.notifier)
                    .importManualLrc(
                      trackId: trackId,
                      rawLrc: _manualController.text,
                    );
                setState(() {
                  _manualError = err;
                  _sharePreview = null;
                  _importNotice = err == null
                      ? 'Imported manual LRC for this track.'
                      : null;
                });
              },
              onClearManual: () {
                ref
                    .read(manualImportedLyricsProvider.notifier)
                    .clearTrackImport(trackId);
                _manualController.clear();
                _syncDraft('');
                setState(() {
                  _manualError = null;
                  _importNotice = null;
                  _sharePreview = null;
                });
              },
              onShareExcerpt: () {
                final excerpt = bundle?.buildAuthorizedExcerpt(
                  trackTitle: currentTrack?.title ?? '',
                  artistLine: currentTrack?.artistLine ?? '',
                );
                setState(() {
                  _importNotice = null;
                  if (excerpt == null) {
                    _manualError =
                        'Lyrics sharing is unavailable or not authorized for this source.';
                    _sharePreview = null;
                  } else {
                    _manualError = null;
                    _sharePreview = excerpt;
                  }
                });
              },
              onClose: () =>
                  ref.read(karaokeOptionsOpenProvider.notifier).state = false,
            ),
          )
        : const SizedBox.shrink();

    if (doc == null || !doc.isUsable) {
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: _OffsetChipButton(
                key: const Key('karaoke-options-toggle'),
                label: optionsOpen ? 'Close options' : 'Import / Options',
                semanticLabel: 'Toggle manual lyrics import and options',
                active: optionsOpen,
                onPressed: toggleOptions,
              ),
            ),
            if (optionsOpen) optionsPanel,
            const _KaraokeEmptyMessage(
              key: Key('karaoke-empty-state'),
              icon: VynIconId.micVocal,
              title: 'No lyrics available',
              subtitle:
                  'This local studio track does not include embedded LRC lyrics.',
            ),
          ],
        ),
      );
    }

    final showTrans = prefs.shouldTranslateLanguage(bundle?.languageCode);
    final showRom = prefs.shouldRomanizeLanguage(bundle?.languageCode);
    final header = _KaraokeHeaderBar(
      trackId: trackId,
      syncKind: doc.syncKind,
      perTrackOffsetMs: perTrackOffsetMs,
      globalOffsetMs: prefs.globalOffsetMs,
      effectiveOffsetMs: effectiveOffsetMs,
      optionsOpen: optionsOpen,
      onToggleOptions: toggleOptions,
    );
    final linesViewport = _KaraokeLinesViewport(
      document: doc,
      offsetMs: effectiveOffsetMs,
      romanizedByLine: showRom
          ? (bundle?.romanizedByLine ?? const {})
          : const {},
      translatedByLine: showTrans
          ? (bundle?.translatedByLine ?? const {})
          : const {},
    );

    return LayoutBuilder(
      key: const Key('karaoke-lyrics-pane'),
      builder: (context, constraints) {
        // On compact heights (e.g. 320x568@2.0x or landscape phone) with options
        // open, scroll header + options + a usable lyrics viewport together so
        // the options panel never starves or overflows the column.
        final isCompactWithOptions =
            optionsOpen && constraints.maxHeight < 380.0;
        if (isCompactWithOptions) {
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                SizedBox(height: theme.spacing.xs),
                optionsPanel,
                SizedBox(height: theme.spacing.xs),
                SizedBox(
                  height: math.max(160.0, constraints.maxHeight * 0.6),
                  child: linesViewport,
                ),
              ],
            ),
          );
        }

        final optionsCap = math.max(
          110.0,
          math.min(260.0, constraints.maxHeight * 0.44),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            if (optionsOpen) ...[
              SizedBox(height: theme.spacing.xs),
              Flexible(
                flex: 0,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: optionsCap),
                  child: SingleChildScrollView(child: optionsPanel),
                ),
              ),
            ],
            SizedBox(height: theme.spacing.xs),
            Expanded(child: linesViewport),
          ],
        );
      },
    );
  }
}

class _KaraokeHeaderBar extends ConsumerWidget {
  const _KaraokeHeaderBar({
    required this.trackId,
    required this.syncKind,
    required this.perTrackOffsetMs,
    required this.globalOffsetMs,
    required this.effectiveOffsetMs,
    required this.optionsOpen,
    required this.onToggleOptions,
  });

  final String trackId;
  final LyricsSyncKind syncKind;
  final int perTrackOffsetMs;
  final int globalOffsetMs;
  final int effectiveOffsetMs;
  final bool optionsOpen;
  final VoidCallback onToggleOptions;

  static String _formatSec(int ms) {
    final sec = ms / 1000.0;
    return '${ms > 0 ? '+' : ''}${sec.toStringAsFixed(1)}s';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final isSynced = syncKind != LyricsSyncKind.unsynced;
    final badgeLabel = switch (syncKind) {
      LyricsSyncKind.word => 'Word-synced Karaoke',
      LyricsSyncKind.line => 'Line-synced Lyrics',
      LyricsSyncKind.unsynced => 'Unsynced Lyrics',
    };
    final hasAnyOffset = perTrackOffsetMs != 0 || globalOffsetMs != 0;
    final String offsetLabel;
    if (globalOffsetMs == 0) {
      offsetLabel = perTrackOffsetMs == 0
          ? 'Sync 0.0s'
          : 'Sync ${_formatSec(perTrackOffsetMs)}';
    } else if (perTrackOffsetMs == 0) {
      offsetLabel = 'Sync ${_formatSec(globalOffsetMs)} (Global)';
    } else {
      offsetLabel =
          'Sync ${_formatSec(effectiveOffsetMs)} (T ${_formatSec(perTrackOffsetMs)} · G ${_formatSec(globalOffsetMs)})';
    }

    final headerBackdrop = _karaokeBackdropColor(theme);
    final syncedInk = VynContrastUtils.ensureContrastOverAll(
      theme.colors.accent,
      [headerBackdrop, theme.colors.surface, theme.colors.background],
      minRatio: theme.highContrast ? 7.0 : 4.5,
    );

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            VynIcon.id(
              VynIconId.micVocal,
              variant: isSynced
                  ? VynIconVariant.selected
                  : VynIconVariant.outline,
              size: 16.0,
              color: isSynced ? syncedInk : theme.colors.textSecondary,
              excludeFromSemantics: true,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                badgeLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.caption.copyWith(
                  color: isSynced ? syncedInk : theme.colors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        if (isSynced)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 4,
            children: [
              _OffsetChipButton(
                key: const Key('karaoke-offset-minus'),
                label: '-0.1s',
                semanticLabel: 'Shift track lyrics 0.1 seconds earlier',
                onPressed: () =>
                    ref.read(lyricsOffsetProvider.notifier).nudge(trackId, -100),
              ),
              _OffsetChipButton(
                key: const Key('karaoke-offset-reset'),
                label: offsetLabel,
                semanticLabel: hasAnyOffset
                    ? 'Reset track and global lyrics sync offset to 0.0s ($offsetLabel)'
                    : 'Lyrics sync offset is 0.0s',
                active: hasAnyOffset,
                onPressed: () {
                  ref.read(lyricsOffsetProvider.notifier).reset(trackId);
                  if (globalOffsetMs != 0) {
                    ref
                        .read(lyricsPreferencesProvider.notifier)
                        .resetGlobalOffset();
                  }
                },
              ),
              _OffsetChipButton(
                key: const Key('karaoke-offset-plus'),
                label: '+0.1s',
                semanticLabel: 'Shift track lyrics 0.1 seconds later',
                onPressed: () =>
                    ref.read(lyricsOffsetProvider.notifier).nudge(trackId, 100),
              ),
              _OffsetChipButton(
                key: const Key('karaoke-options-toggle'),
                label: optionsOpen ? 'Done' : 'Options',
                semanticLabel: 'Toggle lyrics source, translation, and import options',
                active: optionsOpen,
                onPressed: onToggleOptions,
              ),
            ],
          )
        else
          _OffsetChipButton(
            key: const Key('karaoke-options-toggle'),
            label: optionsOpen ? 'Done' : 'Options',
            semanticLabel: 'Toggle lyrics source, translation, and import options',
            active: optionsOpen,
            onPressed: onToggleOptions,
          ),
      ],
    );
  }
}

class _KaraokeOptionsPanel extends ConsumerWidget {
  const _KaraokeOptionsPanel({
    required this.trackId,
    required this.trackTitle,
    required this.artistLine,
    required this.bundle,
    required this.prefs,
    required this.manualController,
    required this.manualFocus,
    required this.manualEditableKey,
    required this.manualError,
    required this.importNotice,
    required this.sharePreview,
    required this.onDraftChanged,
    required this.onImportSubmit,
    required this.onClearManual,
    required this.onShareExcerpt,
    required this.onClose,
  });

  final String trackId;
  final String trackTitle;
  final String artistLine;
  final ResolvedLyricsBundleEntity? bundle;
  final LyricsPreferencesEntity prefs;
  final TextEditingController manualController;
  final FocusNode manualFocus;
  final GlobalKey<EditableTextState> manualEditableKey;
  final String? manualError;
  final String? importNotice;
  final String? sharePreview;
  final ValueChanged<String> onDraftChanged;
  final VoidCallback onImportSubmit;
  final VoidCallback onClearManual;
  final VoidCallback onShareExcerpt;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final prefsCtrl = ref.read(lyricsPreferencesProvider.notifier);
    final minTarget = VynTouchTarget.minForContext(context);
    final placeholderColor = VynContrastUtils.ensureContrast(
      colors.textSecondary,
      colors.surface,
      minRatio: theme.highContrast ? 7.0 : 4.5,
    );

    return VynGlassSurface(
      key: const Key('karaoke-options-panel'),
      role: VynGlassRole.sheet,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Lyrics Source & Display',
            style: theme.typography.songTitle,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _OffsetChipButton(
                key: const Key('karaoke-toggle-translation'),
                label: prefs.showTranslation
                    ? 'Translation: On'
                    : 'Translation: Off',
                semanticLabel: 'Toggle lyrics translation',
                active: prefs.showTranslation,
                onPressed: () =>
                    prefsCtrl.setShowTranslation(!prefs.showTranslation),
              ),
              _OffsetChipButton(
                key: const Key('karaoke-toggle-romanization'),
                label: prefs.showRomanization
                    ? 'Romanization: On'
                    : 'Romanization: Off',
                semanticLabel: 'Toggle lyrics romanization',
                active: prefs.showRomanization,
                onPressed: () =>
                    prefsCtrl.setShowRomanization(!prefs.showRomanization),
              ),
              for (final lang in const ['vi', 'en'])
                _OffsetChipButton(
                  key: Key('karaoke-dnt-$lang'),
                  label: prefs.doNotTranslateLanguages.contains(lang)
                      ? 'Skip $lang: On'
                      : 'Skip $lang: Off',
                  semanticLabel: 'Do not translate $lang lyrics',
                  active: prefs.doNotTranslateLanguages.contains(lang),
                  onPressed: () => prefsCtrl.toggleDoNotTranslate(lang),
                ),
              for (final lang in const ['vi', 'ja'])
                _OffsetChipButton(
                  key: Key('karaoke-no-rom-$lang'),
                  label: prefs.noRomanizeLanguages.contains(lang)
                      ? 'Keep script $lang: On'
                      : 'Keep script $lang: Off',
                  semanticLabel: 'Do not romanize $lang lyrics',
                  active: prefs.noRomanizeLanguages.contains(lang),
                  onPressed: () => prefsCtrl.toggleNoRomanize(lang),
                ),
              _OffsetChipButton(
                key: const Key('karaoke-share-btn'),
                label: 'Share excerpt',
                semanticLabel: 'Copy or share authorized lyrics excerpt',
                onPressed: onShareExcerpt,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Global sync offset',
            style: theme.typography.caption.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _OffsetChipButton(
                key: const Key('karaoke-global-offset-minus'),
                label: 'Global -0.1s',
                semanticLabel: 'Shift global lyrics offset 0.1 seconds earlier',
                onPressed: () => prefsCtrl.nudgeGlobalOffset(-100),
              ),
              _OffsetChipButton(
                key: const Key('karaoke-global-offset-reset'),
                label: prefs.globalOffsetMs == 0
                    ? 'Global 0.0s'
                    : 'Global ${prefs.globalOffsetMs > 0 ? '+' : ''}${(prefs.globalOffsetMs / 1000.0).toStringAsFixed(1)}s',
                semanticLabel: 'Reset global lyrics offset',
                active: prefs.globalOffsetMs != 0,
                onPressed: prefsCtrl.resetGlobalOffset,
              ),
              _OffsetChipButton(
                key: const Key('karaoke-global-offset-plus'),
                label: 'Global +0.1s',
                semanticLabel: 'Shift global lyrics offset 0.1 seconds later',
                onPressed: () => prefsCtrl.nudgeGlobalOffset(100),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Source priority (active: ${bundle?.source.label ?? "None"})',
            style: theme.typography.caption.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (var i = 0; i < prefs.sourcePriority.length; i++)
                _OffsetChipButton(
                  key: Key('karaoke-source-${prefs.sourcePriority[i].name}'),
                  label: '${i + 1}. ${prefs.sourcePriority[i].label}',
                  semanticLabel: i > 0
                      ? 'Move ${prefs.sourcePriority[i].label} higher in priority'
                      : '${prefs.sourcePriority[i].label}, highest priority',
                  active: bundle?.source == prefs.sourcePriority[i],
                  onPressed: i > 0 ? () => prefsCtrl.moveSource(i, -1) : null,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Semantics(
            textField: true,
            label: 'Import manual LRC lyrics',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                manualFocus.requestFocus();
                manualEditableKey.currentState?.requestKeyboard();
              },
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: minTarget),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: colors.divider,
                      width: theme.highContrast ? 1.5 : 1.0,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: manualController,
                      builder: (context, val, _) => Stack(
                        alignment: AlignmentDirectional.topStart,
                        children: [
                          if (val.text.isEmpty)
                            ExcludeSemantics(
                              child: IgnorePointer(
                                child: Text(
                                  'Paste authorized [00:00.00] LRC lines...',
                                  style: theme.typography.caption.copyWith(
                                    color: placeholderColor,
                                  ),
                                ),
                              ),
                            ),
                          KeyedSubtree(
                            key: const Key('karaoke-manual-lrc-input'),
                            child: EditableText(
                              key: manualEditableKey,
                              controller: manualController,
                              focusNode: manualFocus,
                              style: theme.typography.bodySmall.copyWith(
                                color: colors.textPrimary,
                              ),
                              cursorColor: VynContrastUtils.ensureContrast(
                                colors.accent,
                                colors.surface,
                                minRatio: theme.highContrast ? 7.0 : 4.5,
                              ),
                              backgroundCursorColor: colors.divider,
                              maxLines: 3,
                              textInputAction: TextInputAction.newline,
                              onChanged: onDraftChanged,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _OffsetChipButton(
                key: const Key('karaoke-manual-lrc-submit'),
                label: 'Import manual LRC',
                semanticLabel: 'Save imported manual LRC lyrics',
                active: true,
                onPressed: onImportSubmit,
              ),
              _OffsetChipButton(
                key: const Key('karaoke-manual-lrc-clear'),
                label: 'Clear manual LRC',
                semanticLabel: 'Remove manual imported lyrics for this track',
                onPressed: onClearManual,
              ),
            ],
          ),
          if (manualError != null) ...[
            const SizedBox(height: 6),
            Text(
              manualError!,
              key: const Key('karaoke-options-error'),
              style: theme.typography.caption.copyWith(
                color: VynContrastUtils.ensureContrast(
                  colors.error,
                  colors.surface,
                  minRatio: theme.highContrast ? 7.0 : 4.5,
                ),
              ),
            ),
          ],
          if (importNotice != null) ...[
            const SizedBox(height: 6),
            Text(
              importNotice!,
              key: const Key('karaoke-import-notice'),
              style: theme.typography.caption.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ],
          if (sharePreview != null) ...[
            const SizedBox(height: 6),
            Text(
              sharePreview!,
              key: const Key('karaoke-share-preview'),
              style: theme.typography.caption.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OffsetChipButton extends StatelessWidget {
  const _OffsetChipButton({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.onPressed,
    this.active = false,
  });

  final String label;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final colors = theme.colors;
    final enabled = onPressed != null;
    final rawBg = active
        ? colors.surfaceElevated
        : (enabled ? colors.surface : colors.disabledSurface);
    // Composite translucent tokens (such as disabledSurface) onto an opaque
    // sheet backdrop before contrast adjustment so ensureContrast never strips
    // alpha and flips polarity.
    final bg = Color.alphaBlend(rawBg, colors.surfaceElevated);
    final textColor = VynContrastUtils.ensureContrastOverAll(
      enabled ? colors.textPrimary : colors.textSecondary,
      [bg, Color.alphaBlend(rawBg, colors.surface)],
      minRatio: theme.highContrast ? 7.0 : 4.5,
    );
    return VynPressable(
      semanticLabel: semanticLabel,
      selected: active,
      enabled: enabled,
      borderRadius: 999.0,
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999.0),
            border: Border.all(
              color: active
                  ? (theme.highContrast ? colors.textPrimary : colors.accent)
                  : colors.divider,
              width: (active || theme.highContrast) ? 1.5 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: theme.typography.timestamp.copyWith(
                color: textColor,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _KaraokeLinesViewport extends ConsumerStatefulWidget {
  const _KaraokeLinesViewport({
    required this.document,
    required this.offsetMs,
    this.romanizedByLine = const {},
    this.translatedByLine = const {},
  });

  final LyricsDocumentEntity document;
  final int offsetMs;
  final Map<int, String> romanizedByLine;
  final Map<int, String> translatedByLine;

  @override
  ConsumerState<_KaraokeLinesViewport> createState() =>
      _KaraokeLinesViewportState();
}

class _KaraokeLinesViewportState extends ConsumerState<_KaraokeLinesViewport> {
  final ScrollController _scrollController = ScrollController();
  List<GlobalKey> _lineKeys = const [];
  bool _manualScroll = false;
  int? _lastFollowedLine;

  @override
  void initState() {
    super.initState();
    _rebuildKeys();
  }

  @override
  void didUpdateWidget(covariant _KaraokeLinesViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document.trackId != widget.document.trackId ||
        oldWidget.document.lines.length != widget.document.lines.length) {
      _rebuildKeys();
      _manualScroll = false;
      _lastFollowedLine = null;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    }
  }

  void _rebuildKeys() {
    _lineKeys = List<GlobalKey>.generate(
      widget.document.lines.length,
      (_) => GlobalKey(),
      growable: false,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToLine(int lineIndex) {
    if (lineIndex < 0 || lineIndex >= _lineKeys.length) return;
    final lineContext = _lineKeys[lineIndex].currentContext;
    if (lineContext == null || !mounted) return;
    final dur = VynMotion.resolveDuration(
      context,
      VynMotionTokens.contentCrossfade,
    );
    unawaited(
      Scrollable.ensureVisible(
        lineContext,
        alignment: 0.35,
        duration: dur,
        curve: VynCurves.standard,
      ),
    );
  }

  void _backToCurrentLine(int? activeLineIndex) {
    if (_manualScroll) {
      setState(() => _manualScroll = false);
    }
    if (activeLineIndex != null) {
      _lastFollowedLine = activeLineIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToLine(activeLineIndex);
      });
    }
  }

  void _seekToLine(int lineIndex, LyricsLineEntity line) {
    if (!widget.document.isSynced) return;
    final durationMs = ref.read(playbackPositionProvider).durationMs;
    final rawTarget = line.startMs + widget.offsetMs;
    final targetMs = durationMs > 0
        ? rawTarget.clamp(0, durationMs)
        : (rawTarget < 0 ? 0 : rawTarget);
    if (_manualScroll) {
      setState(() => _manualScroll = false);
    }
    // Re-center even when tapping the already-active line after manual scrolling.
    _lastFollowedLine = lineIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_manualScroll) _scrollToLine(lineIndex);
    });
    unawaited(ref.read(playbackActionsProvider.notifier).seekTo(targetMs));
  }

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    // Select ONLY `activeLineIndex` at the list level so intra-line 10 Hz word
    // ticks do NOT rebuild all N inactive lyric rows.
    final activeLineIndex = ref.watch(
      playbackPositionProvider.select(
        (pos) => widget.document
            .cursorAt(pos.positionMs, offsetMs: widget.offsetMs)
            ?.lineIndex,
      ),
    );

    if (!_manualScroll &&
        activeLineIndex != null &&
        activeLineIndex != _lastFollowedLine) {
      _lastFollowedLine = activeLineIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_manualScroll) {
          _scrollToLine(activeLineIndex);
        }
      });
    }

    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            final isManualGesture =
                (notification is UserScrollNotification &&
                    notification.direction != ScrollDirection.idle) ||
                (notification is ScrollUpdateNotification &&
                    notification.dragDetails != null);
            if (widget.document.isSynced && isManualGesture && !_manualScroll) {
              setState(() => _manualScroll = true);
            }
            return false;
          },
          child: KeyedSubtree(
            key: const Key('karaoke-scroll-view'),
            child: SingleChildScrollView(
              key: PageStorageKey<String>(
                'karaoke-scroll-storage-${widget.document.trackId}',
              ),
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.only(
                top: theme.spacing.sm,
                bottom: _manualScroll ? 76.0 : theme.spacing.xl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < widget.document.lines.length; i++)
                    _KaraokeLineRow(
                      key: _lineKeys[i],
                      lineIndex: i,
                      document: widget.document,
                      offsetMs: widget.offsetMs,
                      line: widget.document.lines[i],
                      romanizedLine: widget.romanizedByLine[i],
                      translatedLine: widget.translatedByLine[i],
                      isSynced: widget.document.isSynced,
                      isActive: activeLineIndex == i,
                      isPast: activeLineIndex != null && i < activeLineIndex,
                      onTap: widget.document.isSynced
                          ? () => _seekToLine(i, widget.document.lines[i])
                          : null,
                    ),
                ],
              ),
            ),
          ),
        ),
        if (_manualScroll && widget.document.isSynced)
          Positioned(
            left: 0,
            right: 0,
            bottom: 8,
            child: Center(
              child: VynPressable(
                key: const Key('karaoke-back-to-current'),
                semanticLabel: 'Back to current line',
                borderRadius: 999.0,
                onPressed: () => _backToCurrentLine(activeLineIndex),
                child: ExcludeSemantics(
                  child: VynGlassSurface(
                    role: VynGlassRole.floatingControl,
                    borderRadius: BorderRadius.circular(999.0),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        VynIcon.id(
                          VynIconId.sparkles,
                          variant: VynIconVariant.selected,
                          size: 16.0,
                          color: theme.colors.accent,
                          excludeFromSemantics: true,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Back to current line',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.songTitle.copyWith(
                              fontSize: 13.5,
                              color: theme.colors.textPrimary,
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
      ],
    );
  }
}

/// Worst-case opaque backdrop behind karaoke rows (matches `NowPlayingScreen`
/// top gradient tint so contrast calculations remain accurate on Light & Dark).
Color _karaokeBackdropColor(VynThemeData theme) {
  final seed = theme.artworkAccent ?? theme.colors.accent;
  return theme.highContrast
      ? theme.colors.background
      : Color.lerp(seed, theme.colors.background, 0.84)!;
}

/// Opaque composite background for the highlighted active lyric row.
Color _karaokeActiveRowBackdrop(VynThemeData theme, Color baseBackdrop) {
  return Color.alphaBlend(
    theme.colors.accent.withValues(alpha: theme.highContrast ? 0.16 : 0.10),
    baseBackdrop,
  );
}

class _KaraokeLineRow extends StatelessWidget {
  const _KaraokeLineRow({
    super.key,
    required this.lineIndex,
    required this.document,
    required this.offsetMs,
    required this.line,
    this.romanizedLine,
    this.translatedLine,
    required this.isSynced,
    required this.isActive,
    required this.isPast,
    required this.onTap,
  });

  final int lineIndex;
  final LyricsDocumentEntity document;
  final int offsetMs;
  final LyricsLineEntity line;
  final String? romanizedLine;
  final String? translatedLine;
  final bool isSynced;
  final bool isActive;
  final bool isPast;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final lineKey = Key('karaoke-line-$lineIndex');
    final minRatio = theme.highContrast ? 7.0 : 4.5;
    final baseBackdrop = _karaokeBackdropColor(theme);
    final activeBackdrop = _karaokeActiveRowBackdrop(theme, baseBackdrop);
    final backdrops = <Color>[
      baseBackdrop,
      activeBackdrop,
      theme.colors.background,
      theme.colors.surface,
    ];

    if (line.instrumental || line.text.trim().isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(
          '• • •',
          key: lineKey,
          style: theme.typography.bodySmall.copyWith(
            color: VynContrastUtils.ensureContrastOverAll(
              theme.colors.textSecondary,
              backdrops,
              minRatio: minRatio,
            ),
          ),
        ),
      );
    }

    final inactiveSeed = Color.lerp(
      theme.colors.textPrimary,
      baseBackdrop,
      theme.highContrast ? 0.16 : (isPast ? 0.30 : 0.22),
    )!;
    final inactiveColor = VynContrastUtils.ensureContrastOverAll(
      inactiveSeed,
      backdrops,
      minRatio: minRatio,
    );
    final activeAccentInk = VynContrastUtils.ensureContrastOverAll(
      theme.colors.accent,
      backdrops,
      minRatio: minRatio,
    );

    final baseStyle = isActive
        ? theme.typography.sectionTitle.copyWith(
            fontWeight: FontWeight.w700,
            color: VynContrastUtils.ensureContrastOverAll(
              theme.colors.textPrimary,
              backdrops,
              minRatio: minRatio,
            ),
            height: 1.35,
          )
        : theme.typography.songTitle.copyWith(
            fontSize: 17,
            fontWeight: FontWeight.w500,
            height: 1.4,
            color: isSynced ? inactiveColor : theme.colors.textPrimary,
          );

    final Widget primaryLineBody = isActive && line.words.isNotEmpty
        ? _ActiveWordSyncedLineContent(
            document: document,
            offsetMs: offsetMs,
            line: line,
            baseStyle: baseStyle,
            activeAccentInk: activeAccentInk,
            backdrops: backdrops,
          )
        : Text(
            line.text,
            style: isActive
                ? baseStyle.copyWith(color: activeAccentInk)
                : baseStyle,
          );

    final hasRomanized =
        romanizedLine != null && romanizedLine!.trim().isNotEmpty;
    final hasTranslated =
        translatedLine != null && translatedLine!.trim().isNotEmpty;
    final secondaryColor = VynContrastUtils.ensureContrastOverAll(
      theme.colors.textSecondary,
      backdrops,
      minRatio: minRatio,
    );

    final Widget lineBody = (hasRomanized || hasTranslated)
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              primaryLineBody,
              if (hasRomanized) ...[
                const SizedBox(height: 3),
                Text(
                  romanizedLine!,
                  key: Key('karaoke-romanized-$lineIndex'),
                  style: theme.typography.caption.copyWith(
                    color: secondaryColor,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
              if (hasTranslated) ...[
                const SizedBox(height: 3),
                Text(
                  translatedLine!,
                  key: Key('karaoke-translated-$lineIndex'),
                  style: theme.typography.caption.copyWith(
                    color: isActive
                        ? VynContrastUtils.ensureContrastOverAll(
                            theme.colors.textPrimary,
                            backdrops,
                            minRatio: minRatio,
                          )
                        : secondaryColor,
                    fontWeight: isActive ? FontWeight.w500 : FontWeight.w400,
                  ),
                ),
              ],
            ],
          )
        : primaryLineBody;

    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        color: isActive
            ? theme.colors.accent.withValues(
                alpha: theme.highContrast ? 0.16 : 0.10,
              )
            : const Color(0x00000000),
        borderRadius: BorderRadius.circular(14),
        border: isActive && theme.highContrast
            ? Border.all(color: theme.colors.accent, width: 1.5)
            : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: lineBody,
      ),
    );

    if (onTap == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: KeyedSubtree(key: lineKey, child: decorated),
      );
    }

    // Single authoritative Semantics node via VynPressable (`selected: isActive`)
    // with inner text excluded so TalkBack/VoiceOver never double-announces or
    // reports conflicting `selected: false`.
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: VynPressable(
        key: lineKey,
        selected: isActive,
        semanticLabel: isActive
            ? 'Current lyric line: ${line.text}'
            : '${line.text}, seek to line',
        borderRadius: 14.0,
        onPressed: onTap,
        child: ExcludeSemantics(child: decorated),
      ),
    );
  }
}

/// Strictly isolated 10 Hz subscriber for the single active Enhanced-LRC line.
class _ActiveWordSyncedLineContent extends ConsumerWidget {
  const _ActiveWordSyncedLineContent({
    required this.document,
    required this.offsetMs,
    required this.line,
    required this.baseStyle,
    required this.activeAccentInk,
    required this.backdrops,
  });

  final LyricsDocumentEntity document;
  final int offsetMs;
  final LyricsLineEntity line;
  final TextStyle baseStyle;
  final Color activeAccentInk;
  final List<Color> backdrops;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = VynTheme.of(context);
    final pos = ref.watch(playbackPositionProvider);
    final cursor = document.cursorAt(pos.positionMs, offsetMs: offsetMs);
    final activeWordIndex = cursor?.wordIndex;
    final wordProgress = cursor?.progress ?? 0.0;
    final minRatio = theme.highContrast ? 7.0 : 4.5;
    final upcomingWordColor = VynContrastUtils.ensureContrastOverAll(
      Color.lerp(
        theme.colors.textPrimary,
        backdrops.first,
        theme.highContrast ? 0.16 : 0.28,
      )!,
      backdrops,
      minRatio: minRatio,
    );
    final barColor = VynContrastUtils.ensureContrastOverAll(
      theme.colors.accent,
      backdrops,
      minRatio: theme.highContrast ? 4.5 : 3.0,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(
            children: [
              for (var w = 0; w < line.words.length; w++)
                _buildWordSpan(
                  theme: theme,
                  word: line.words[w],
                  wordIndex: w,
                  activeWordIndex: activeWordIndex,
                  wordProgress: wordProgress,
                  upcomingWordColor: upcomingWordColor,
                ),
            ],
          ),
        ),
        if (activeWordIndex != null && line.words.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: _KaraokeWordProgressBar(
              wordIndex: activeWordIndex,
              wordCount: line.words.length,
              wordProgress: wordProgress,
              barColor: barColor,
            ),
          ),
      ],
    );
  }

  TextSpan _buildWordSpan({
    required VynThemeData theme,
    required LyricsWordEntity word,
    required int wordIndex,
    required int? activeWordIndex,
    required double wordProgress,
    required Color upcomingWordColor,
  }) {
    final isPastWord = activeWordIndex != null && wordIndex < activeWordIndex;
    final isCurrentWord =
        activeWordIndex != null && wordIndex == activeWordIndex;

    if (isCurrentWord) {
      // Upstream `#1624`: split active word strictly at grapheme-cluster
      // boundaries so Vietnamese combining marks and Telugu conjuncts stay intact.
      final split = VynGraphemeUtils.highlightPrefixByProgress(
        word.text,
        wordProgress,
      );
      final activeStyle = baseStyle.copyWith(
        color: activeAccentInk,
        fontWeight: FontWeight.w800,
        decoration: theme.highContrast
            ? TextDecoration.underline
            : TextDecoration.none,
        decorationColor: activeAccentInk,
      );
      if (split.remaining.isEmpty) {
        return TextSpan(text: word.text, style: activeStyle);
      }
      return TextSpan(
        children: [
          if (split.highlighted.isNotEmpty)
            TextSpan(text: split.highlighted, style: activeStyle),
          TextSpan(
            text: split.remaining,
            style: baseStyle.copyWith(
              color: upcomingWordColor,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      );
    }
    if (isPastWord) {
      return TextSpan(
        text: word.text,
        style: baseStyle.copyWith(
          color: baseStyle.color,
          fontWeight: FontWeight.w700,
        ),
      );
    }
    return TextSpan(
      text: word.text,
      style: baseStyle.copyWith(
        color: upcomingWordColor,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

/// Subtle single-clock sweep bar under the active word-synced line.
class _KaraokeWordProgressBar extends StatelessWidget {
  const _KaraokeWordProgressBar({
    required this.wordIndex,
    required this.wordCount,
    required this.wordProgress,
    required this.barColor,
  });

  final int wordIndex;
  final int wordCount;
  final double wordProgress;
  final Color barColor;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final totalFraction = wordCount <= 0
        ? 0.0
        : ((wordIndex + wordProgress.clamp(0.0, 1.0)) / wordCount).clamp(
            0.0,
            1.0,
          );
    return SizedBox(
      height: 2.5,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 0.0;
          return ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: Stack(
              children: [
                ColoredBox(
                  color: theme.colors.textPrimary.withValues(alpha: 0.14),
                  child: const SizedBox.expand(),
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ColoredBox(
                    color: barColor,
                    child: SizedBox(
                      width: w * totalFraction,
                      height: 2.5,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _KaraokeEmptyMessage extends StatelessWidget {
  const _KaraokeEmptyMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final VynIconId icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(theme.spacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            VynIcon.id(
              icon,
              size: 28.0,
              color: theme.colors.textSecondary,
              excludeFromSemantics: true,
            ),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.typography.sectionTitle.copyWith(fontSize: 18),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: theme.typography.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
