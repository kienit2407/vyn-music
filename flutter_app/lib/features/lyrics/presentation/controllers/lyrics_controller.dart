import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../domain/entities/lyrics_advanced_entities.dart';
import '../../domain/entities/lyrics_document.dart';

/// Per-track lyrics timing offsets (milliseconds), clamped to `±60,000 ms`
/// matching `vyn_core::lyrics::MAX_OFFSET_MS`.
///
/// Positive offset displays lyrics later (subtracted from the single audio clock).
class LyricsOffsetController extends StateNotifier<Map<String, int>> {
  LyricsOffsetController() : super(const {});

  int offsetFor(String? trackId) =>
      trackId == null ? 0 : (state[trackId] ?? 0);

  void nudge(String trackId, int deltaMs) {
    if (!mounted || trackId.isEmpty) return;
    final current = state[trackId] ?? 0;
    final next = (current + deltaMs).clamp(
      -LrcParser.maxOffsetMs,
      LrcParser.maxOffsetMs,
    );
    if (next == current) return;
    final updated = Map<String, int>.from(state);
    if (next == 0) {
      updated.remove(trackId);
    } else {
      updated[trackId] = next;
    }
    state = Map<String, int>.unmodifiable(updated);
  }

  void reset(String trackId) {
    if (!mounted || !state.containsKey(trackId)) return;
    final updated = Map<String, int>.from(state)..remove(trackId);
    state = Map<String, int>.unmodifiable(updated);
  }
}

final lyricsOffsetProvider =
    StateNotifierProvider<LyricsOffsetController, Map<String, int>>(
      (ref) => LyricsOffsetController(),
    );

/// Controls source priority, global sync offset, translation/romanization, and
/// do-not-translate languages (`MIGRATION_PLAN.md` §10.2 & §10.4).
class LyricsPreferencesController
    extends StateNotifier<LyricsPreferencesEntity> {
  LyricsPreferencesController() : super(const LyricsPreferencesEntity());

  void moveSource(int index, int delta) {
    if (!mounted) return;
    state = state.moveSource(index, delta);
  }

  void nudgeGlobalOffset(int deltaMs) {
    if (!mounted) return;
    state = state.copyWith(globalOffsetMs: state.globalOffsetMs + deltaMs);
  }

  void resetGlobalOffset() {
    if (!mounted || state.globalOffsetMs == 0) return;
    state = state.copyWith(globalOffsetMs: 0);
  }

  void setShowTranslation(bool show) {
    if (!mounted) return;
    state = state.copyWith(showTranslation: show);
  }

  void setShowRomanization(bool show) {
    if (!mounted) return;
    state = state.copyWith(showRomanization: show);
  }

  void toggleDoNotTranslate(String languageCode) {
    if (!mounted) return;
    state = state.toggleDoNotTranslate(languageCode);
  }

  void toggleNoRomanize(String languageCode) {
    if (!mounted) return;
    state = state.toggleNoRomanize(languageCode);
  }
}

final lyricsPreferencesProvider =
    StateNotifierProvider<LyricsPreferencesController, LyricsPreferencesEntity>(
      (ref) => LyricsPreferencesController(),
    );

/// Stores authorized user-imported manual LRC documents per track ID
/// (`Dialog::ManualLyrics` parity).
class ManualImportedLyricsController extends StateNotifier<Map<String, String>> {
  ManualImportedLyricsController() : super(const {});

  /// Validates [rawLrc] through [LrcParser.parse] before saving.
  /// Returns an error string on invalid/empty/oversized input, or `null` on success.
  String? importManualLrc({required String trackId, required String rawLrc}) {
    if (!mounted || trackId.isEmpty) {
      return 'No active track selected for manual lyrics import.';
    }
    if (rawLrc.trim().isEmpty) {
      return 'Manual lyrics input is empty.';
    }
    if (rawLrc.length > LrcParser.maxLyricsChars) {
      return 'Lyrics file exceeds the 1 MiB safety limit.';
    }
    final parsed = LrcParser.parse(rawLrc, trackId: trackId);
    if (!parsed.isUsable) {
      return 'No usable lyric lines found in the imported text.';
    }
    final updated = Map<String, String>.from(state)..[trackId] = rawLrc;
    state = Map<String, String>.unmodifiable(updated);
    return null;
  }

  void clearTrackImport(String trackId) {
    if (!mounted || !state.containsKey(trackId)) return;
    final updated = Map<String, String>.from(state)..remove(trackId);
    state = Map<String, String>.unmodifiable(updated);
  }
}

final manualImportedLyricsProvider =
    StateNotifierProvider<ManualImportedLyricsController, Map<String, String>>(
      (ref) => ManualImportedLyricsController(),
    );

/// Hoisted manual LRC composer draft & options drawer state so switching tabs
/// or collapsing Now Playing preserves the user's draft (`FEATURE_PARITY.md`),
/// while automatically clearing when the active track changes.
final karaokeOptionsOpenProvider = StateProvider<bool>((ref) => false);

final karaokeManualDraftProvider = StateProvider<String>((ref) {
  ref.listen<String?>(
    playbackProvider.select((p) => p.currentTrack?.id),
    (prev, next) {
      if (prev != next) {
        ref.controller.state = '';
      }
    },
  );
  return '';
});

/// Authorized supplemental romanization & translation metadata for original
/// studio tracks (never calls external translation APIs or proxies).
const Map<
  String,
  ({
    String languageCode,
    Map<int, String> romanized,
    Map<int, String> translated,
  })
>
_kAuthorizedLyricsSupplements = {
  'vyn_local_01': (
    languageCode: 'en',
    romanized: {},
    translated: {
      0: 'Kim đĩa nhẹ nhàng lướt trên rãnh ấm',
      1: 'Ánh đèn thủy tinh trôi qua con phố tĩnh lặng',
      2: 'Từng hợp âm đứng vững giữa màn đêm',
    },
  ),
  'vyn_local_02': (
    languageCode: 'vi',
    romanized: {
      0: 'Mua roi nhe tren mai ngoi xua',
      1: 'Anh den vang soi bong hang cay',
      2: 'Tieng dan ngan vang giua dem dai',
    },
    translated: {
      0: 'Gentle rain falls across the old tiled roofs',
      1: 'Warm streetlamps cast shadows through the trees',
      2: 'Acoustic strings echo through the long night',
    },
  ),
};

/// Selects the highest-ranked bundle applying `#1582` `qqMusicAccentPenalty`
/// so ASCII-only QQ Music copies are demoted behind properly accented sources.
ResolvedLyricsBundleEntity? selectBestLyricsBundle(
  List<({String providerKey, ResolvedLyricsBundleEntity bundle})> candidates,
) {
  ResolvedLyricsBundleEntity? bestPenalized;
  for (final candidate in candidates) {
    final sampleText = candidate.bundle.document.lines
        .take(16)
        .map((l) => l.text)
        .join(' ');
    final penalty = LyricsPreferencesEntity.qqMusicAccentPenalty(
      candidate.providerKey,
      sampleText,
    );
    if (penalty == 0) {
      return candidate.bundle;
    }
    bestPenalized ??= candidate.bundle;
  }
  return bestPenalized;
}

/// Resolves the active lyrics bundle strictly following user source priority &
/// fallback order (with `#1582` QQ Music accent penalty). Never watches
/// `playbackPositionProvider`, so 10 Hz playback ticks never re-parse LRC text.
final activeLyricsBundleProvider = Provider<ResolvedLyricsBundleEntity?>((ref) {
  final trackId = ref.watch(playbackProvider.select((p) => p.currentTrack?.id));
  if (trackId == null || trackId.isEmpty) return null;

  final priority = ref.watch(
    lyricsPreferencesProvider.select((p) => p.sourcePriority),
  );
  final manualRaw = ref.watch(
    manualImportedLyricsProvider.select((map) => map[trackId]),
  );
  final catalogRaw = ref.watch(
    catalogItemsByIdProvider.select((map) => map[trackId]?.lrcLyrics),
  );

  final supplement = _kAuthorizedLyricsSupplements[trackId];
  final lang = supplement?.languageCode ?? 'en';
  final candidates =
      <({String providerKey, ResolvedLyricsBundleEntity bundle})>[];

  for (final source in priority) {
    switch (source) {
      case LyricsSourceKind.manualImported:
        if (manualRaw != null && manualRaw.trim().isNotEmpty) {
          final doc = LrcParser.parse(manualRaw, trackId: trackId);
          if (doc.isUsable) {
            candidates.add((
              providerKey: 'local-synced',
              bundle: ResolvedLyricsBundleEntity(
                document: doc,
                source: LyricsSourceKind.manualImported,
                languageCode: lang,
                isShareAuthorized: true,
              ),
            ));
          }
        }
      case LyricsSourceKind.embeddedLocal:
      case LyricsSourceKind.syncedStudio:
        if (catalogRaw != null && catalogRaw.trim().isNotEmpty) {
          final doc = LrcParser.parse(catalogRaw, trackId: trackId);
          if (doc.isUsable) {
            candidates.add((
              providerKey: source == LyricsSourceKind.embeddedLocal
                  ? 'local-synced'
                  : 'lrclib-synced',
              bundle: ResolvedLyricsBundleEntity(
                document: doc,
                source: source,
                languageCode: lang,
                isShareAuthorized: true,
                romanizedByLine: supplement?.romanized ?? const {},
                translatedByLine: supplement?.translated ?? const {},
              ),
            ));
          }
        }
      case LyricsSourceKind.plainFallback:
        if (catalogRaw != null && catalogRaw.trim().isNotEmpty) {
          final parsed = LrcParser.parse(catalogRaw, trackId: trackId);
          if (parsed.isUsable) {
            final plainDoc = LyricsDocumentEntity(
              trackId: trackId,
              syncKind: LyricsSyncKind.unsynced,
              lines: List<LyricsLineEntity>.unmodifiable([
                for (final l in parsed.lines)
                  if (!l.instrumental && l.text.trim().isNotEmpty)
                    LyricsLineEntity(startMs: 0, text: l.text),
              ]),
            );
            if (plainDoc.isUsable) {
              candidates.add((
                providerKey: 'local-plain',
                bundle: ResolvedLyricsBundleEntity(
                  document: plainDoc,
                  source: LyricsSourceKind.plainFallback,
                  languageCode: lang,
                  isShareAuthorized: true,
                ),
              ));
            }
          }
        }
    }
  }

  return selectBestLyricsBundle(candidates);
});

/// Parses local authorized lyrics ONLY when the active track ID or priority changes.
/// Preserves full Phase 7 API compatibility (`activeLyricsDocumentProvider`).
final activeLyricsDocumentProvider = Provider<LyricsDocumentEntity?>((ref) {
  return ref.watch(activeLyricsBundleProvider.select((b) => b?.document));
});
