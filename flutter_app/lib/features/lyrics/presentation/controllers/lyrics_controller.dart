import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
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

/// Parses local authorized lyrics ONLY when the active track ID changes.
/// Never watches `playbackPositionProvider`, so 10 Hz playback ticks never
/// re-parse LRC text. Returns `null` honestly when a track has no lyrics.
final activeLyricsDocumentProvider = Provider<LyricsDocumentEntity?>((ref) {
  final trackId = ref.watch(playbackProvider.select((p) => p.currentTrack?.id));
  if (trackId == null || trackId.isEmpty) return null;

  final rawLrc = ref.watch(
    catalogItemsByIdProvider.select((map) => map[trackId]?.lrcLyrics),
  );
  if (rawLrc == null || rawLrc.trim().isEmpty) return null;

  final doc = LrcParser.parse(rawLrc, trackId: trackId);
  return doc.isUsable ? doc : null;
});
