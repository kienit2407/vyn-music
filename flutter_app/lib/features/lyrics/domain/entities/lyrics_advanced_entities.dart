/// Pure-Dart advanced Lyrics & Karaoke domain entities (`MIGRATION_PLAN.md`
/// §9, §10.2, §10.4; `FEATURE_PARITY.md` `Dialog::ManualLyrics`, Karaoke row).
///
/// Zero `package:flutter/` or Riverpod imports.
library;

import 'lyrics_document.dart';

/// Ordered lyrics source providers supporting user priority & fallback.
enum LyricsSourceKind {
  manualImported('Manual LRC'),
  embeddedLocal('Embedded local'),
  syncedStudio('Studio synced'),
  plainFallback('Plain text');

  const LyricsSourceKind(this.label);

  final String label;
}

/// User lyrics preferences: source priority, global sync offset, translation /
/// romanization toggles, and do-not-translate language exclusions.
class LyricsPreferencesEntity {
  const LyricsPreferencesEntity({
    this.sourcePriority = const [
      LyricsSourceKind.manualImported,
      LyricsSourceKind.embeddedLocal,
      LyricsSourceKind.syncedStudio,
      LyricsSourceKind.plainFallback,
    ],
    this.globalOffsetMs = 0,
    this.showTranslation = false,
    this.showRomanization = false,
    this.doNotTranslateLanguages = const {'en'},
    this.noRomanizeLanguages = const {},
  });

  final List<LyricsSourceKind> sourcePriority;
  final int globalOffsetMs;
  final bool showTranslation;
  final bool showRomanization;

  /// ISO-639-1 language codes that must NEVER be auto-translated even when
  /// [showTranslation] is enabled (`MIGRATION_PLAN.md` §10.2 & §10.4).
  final Set<String> doNotTranslateLanguages;

  /// Upstream `#1531`: ISO-639-1 language codes whose original script is preserved
  /// without romanization even when [showRomanization] is enabled.
  final Set<String> noRomanizeLanguages;

  static String _normalizePrimaryLanguage(String languageCode) {
    final trimmed = languageCode.trim().toLowerCase();
    if (trimmed.isEmpty) return '';
    return trimmed.split(RegExp('[-_]')).first;
  }

  /// Upstream `#1582`: mirrors `vyn_core::lyrics::qq_music_accent_penalty` so
  /// ASCII-only QQ Music copies that lost diacritics are demoted behind accented
  /// sources.
  static int qqMusicAccentPenalty(String providerKey, String text) {
    final lower = providerKey.trim().toLowerCase();
    if (lower != 'qqmusic' && lower != 'qq_music') {
      return 0;
    }
    final hasNonAscii = text.runes.any((r) => r > 0x7F);
    return hasNonAscii ? 0 : -1;
  }

  bool shouldTranslateLanguage(String? languageCode) {
    if (!showTranslation) return false;
    if (languageCode == null || languageCode.trim().isEmpty) return true;
    final primary = _normalizePrimaryLanguage(languageCode);
    if (primary.isEmpty) return true;
    return !doNotTranslateLanguages.any(
      (code) => _normalizePrimaryLanguage(code) == primary,
    );
  }

  /// Upstream `#1531`: mirrors `vyn_core::lyrics::should_romanize`.
  bool shouldRomanizeLanguage(String? languageCode) {
    if (!showRomanization) return false;
    if (languageCode == null || languageCode.trim().isEmpty) return true;
    final primary = _normalizePrimaryLanguage(languageCode);
    if (primary.isEmpty) return true;
    return !noRomanizeLanguages.any(
      (code) => _normalizePrimaryLanguage(code) == primary,
    );
  }

  LyricsPreferencesEntity moveSource(int index, int delta) {
    final target = index + delta;
    if (index < 0 ||
        index >= sourcePriority.length ||
        target < 0 ||
        target >= sourcePriority.length) {
      return this;
    }
    final next = List<LyricsSourceKind>.from(sourcePriority);
    final item = next.removeAt(index);
    next.insert(target, item);
    return copyWith(
      sourcePriority: List<LyricsSourceKind>.unmodifiable(next),
    );
  }

  LyricsPreferencesEntity toggleDoNotTranslate(String languageCode) {
    final code = _normalizePrimaryLanguage(languageCode);
    if (code.isEmpty) return this;
    final next = Set<String>.from(doNotTranslateLanguages);
    if (!next.add(code)) {
      next.remove(code);
    }
    return copyWith(
      doNotTranslateLanguages: Set<String>.unmodifiable(next),
    );
  }

  LyricsPreferencesEntity toggleNoRomanize(String languageCode) {
    final code = _normalizePrimaryLanguage(languageCode);
    if (code.isEmpty) return this;
    final next = Set<String>.from(noRomanizeLanguages);
    if (!next.add(code)) {
      next.remove(code);
    }
    return copyWith(
      noRomanizeLanguages: Set<String>.unmodifiable(next),
    );
  }

  LyricsPreferencesEntity copyWith({
    List<LyricsSourceKind>? sourcePriority,
    int? globalOffsetMs,
    bool? showTranslation,
    bool? showRomanization,
    Set<String>? doNotTranslateLanguages,
    Set<String>? noRomanizeLanguages,
  }) {
    return LyricsPreferencesEntity(
      sourcePriority: sourcePriority == null
          ? this.sourcePriority
          : List<LyricsSourceKind>.unmodifiable(sourcePriority),
      globalOffsetMs: (globalOffsetMs ?? this.globalOffsetMs).clamp(
        -LrcParser.maxOffsetMs,
        LrcParser.maxOffsetMs,
      ),
      showTranslation: showTranslation ?? this.showTranslation,
      showRomanization: showRomanization ?? this.showRomanization,
      doNotTranslateLanguages: doNotTranslateLanguages == null
          ? this.doNotTranslateLanguages
          : Set<String>.unmodifiable(doNotTranslateLanguages),
      noRomanizeLanguages: noRomanizeLanguages == null
          ? this.noRomanizeLanguages
          : Set<String>.unmodifiable(noRomanizeLanguages),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsPreferencesEntity &&
          _listEquals(other.sourcePriority, sourcePriority) &&
          other.globalOffsetMs == globalOffsetMs &&
          other.showTranslation == showTranslation &&
          other.showRomanization == showRomanization &&
          _setEquals(other.doNotTranslateLanguages, doNotTranslateLanguages) &&
          _setEquals(other.noRomanizeLanguages, noRomanizeLanguages);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(sourcePriority),
    globalOffsetMs,
    showTranslation,
    showRomanization,
    Object.hashAllUnordered(doNotTranslateLanguages),
    Object.hashAllUnordered(noRomanizeLanguages),
  );
}

/// Resolved active lyrics bundle including provenance, language, optional
/// authorized translation/romanization, and sharing entitlement.
class ResolvedLyricsBundleEntity {
  const ResolvedLyricsBundleEntity({
    required this.document,
    required this.source,
    required this.languageCode,
    this.isShareAuthorized = true,
    this.romanizedByLine = const {},
    this.translatedByLine = const {},
  });

  final LyricsDocumentEntity document;
  final LyricsSourceKind source;
  final String languageCode;
  final bool isShareAuthorized;
  final Map<int, String> romanizedByLine;
  final Map<int, String> translatedByLine;

  /// Builds a shareable excerpt (up to 4 lines) ONLY when [isShareAuthorized]
  /// is true (`MIGRATION_PLAN.md` §10.4: "copy/share phần lời khi được phép").
  String? buildAuthorizedExcerpt({
    required String trackTitle,
    required String artistLine,
    int maxLines = 4,
  }) {
    if (!isShareAuthorized) return null;
    final usable = document.lines
        .where((l) => !l.instrumental && l.text.trim().isNotEmpty)
        .take(maxLines.clamp(1, 6))
        .map((l) => l.text.trim())
        .toList(growable: false);
    if (usable.isEmpty) return null;
    final header = artistLine.isEmpty ? trackTitle : '$trackTitle — $artistLine';
    return '$header\n${usable.join('\n')}\n(Source: ${source.label})';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ResolvedLyricsBundleEntity &&
          other.document == document &&
          other.source == source &&
          other.languageCode == languageCode &&
          other.isShareAuthorized == isShareAuthorized &&
          _mapEquals(other.romanizedByLine, romanizedByLine) &&
          _mapEquals(other.translatedByLine, translatedByLine);

  @override
  int get hashCode => Object.hash(
    document,
    source,
    languageCode,
    isShareAuthorized,
    Object.hashAllUnordered(
      romanizedByLine.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAllUnordered(
      translatedByLine.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _setEquals<T>(Set<T> a, Set<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  return a.containsAll(b);
}

bool _mapEquals<K, V>(Map<K, V> a, Map<K, V> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final e in a.entries) {
    if (!b.containsKey(e.key) || b[e.key] != e.value) return false;
  }
  return true;
}
