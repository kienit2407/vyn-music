/// Pure-Dart timed lyrics domain, LRC / Enhanced-LRC word-timing parser, and
/// O(log n) single-clock karaoke cursor lookup.
///
/// Mirrors `crates/vyn_core/src/lyrics.rs` semantics 1:1 with zero Flutter imports
/// (`MIGRATION_PLAN.md` §3.2).
library;

/// Synchronization precision of a parsed lyrics document
/// (mirrors `vyn_core::lyrics::SyncKind`).
enum LyricsSyncKind { word, line, unsynced }

/// Single timed word/syllable span inside an Enhanced-LRC line.
class LyricsWordEntity {
  const LyricsWordEntity({
    required this.text,
    required this.startMs,
    this.endMs,
  });

  final String text;
  final int startMs;
  final int? endMs;

  LyricsWordEntity copyWith({
    String? text,
    int? startMs,
    int? endMs,
  }) {
    return LyricsWordEntity(
      text: text ?? this.text,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsWordEntity &&
          other.text == text &&
          other.startMs == startMs &&
          other.endMs == endMs;

  @override
  int get hashCode => Object.hash(text, startMs, endMs);
}

/// One timed or plain line of lyrics.
class LyricsLineEntity {
  const LyricsLineEntity({
    required this.startMs,
    this.endMs,
    required this.text,
    this.words = const [],
    this.instrumental = false,
  });

  final int startMs;
  final int? endMs;
  final String text;
  final List<LyricsWordEntity> words;
  final bool instrumental;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsLineEntity &&
          other.startMs == startMs &&
          other.endMs == endMs &&
          other.text == text &&
          other.instrumental == instrumental &&
          _listEquals(other.words, words);

  @override
  int get hashCode => Object.hash(
    startMs,
    endMs,
    text,
    instrumental,
    Object.hashAll(words),
  );
}

/// Active karaoke cursor at a single audio-clock timestamp (O(log n)).
class LyricsCursorEntity {
  const LyricsCursorEntity({
    required this.lineIndex,
    this.wordIndex,
    required this.progress,
  });

  final int lineIndex;
  final int? wordIndex;

  /// Normalized fill progress in `[0.0, 1.0]` for the active word or line.
  final double progress;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsCursorEntity &&
          other.lineIndex == lineIndex &&
          other.wordIndex == wordIndex &&
          other.progress == progress;

  @override
  int get hashCode => Object.hash(lineIndex, wordIndex, progress);
}

/// Parsed lyrics document ready for O(log n) single-clock karaoke rendering.
class LyricsDocumentEntity {
  const LyricsDocumentEntity({
    required this.trackId,
    required this.syncKind,
    required this.lines,
  });

  final String trackId;
  final LyricsSyncKind syncKind;
  final List<LyricsLineEntity> lines;

  bool get isSynced => syncKind != LyricsSyncKind.unsynced;

  bool get isUsable =>
      lines.any((line) => !line.instrumental && line.text.trim().isNotEmpty);

  /// Computes the active line and optional word cursor at [positionMs].
  ///
  /// Matches `vyn_core::lyrics` offset semantics: positive [offsetMs] displays
  /// lyrics later (subtracted from the live audio clock).
  LyricsCursorEntity? cursorAt(int positionMs, {int offsetMs = 0}) {
    if (!isSynced || lines.isEmpty) return null;
    final effectiveMs = positionMs - offsetMs;
    if (effectiveMs < 0) return null;

    final nextIdx = _upperBoundLines(effectiveMs);
    if (nextIdx == 0) return null;
    final lineIndex = nextIdx - 1;
    final line = lines[lineIndex];
    final lineEnd =
        line.endMs ??
        (lineIndex + 1 < lines.length ? lines[lineIndex + 1].startMs : null);

    if (line.words.isNotEmpty) {
      final wordNext = _upperBoundWords(line.words, effectiveMs);
      if (wordNext > 0) {
        final wordIndex = wordNext - 1;
        final word = line.words[wordIndex];
        final wordEnd =
            word.endMs ??
            (wordIndex + 1 < line.words.length
                ? line.words[wordIndex + 1].startMs
                : null) ??
            lineEnd;
        return LyricsCursorEntity(
          lineIndex: lineIndex,
          wordIndex: wordIndex,
          progress: _spanProgress(effectiveMs, word.startMs, wordEnd),
        );
      }
    }

    return LyricsCursorEntity(
      lineIndex: lineIndex,
      progress: _spanProgress(effectiveMs, line.startMs, lineEnd),
    );
  }

  int _upperBoundLines(int clockMs) {
    var low = 0;
    var high = lines.length;
    while (low < high) {
      final mid = low + ((high - low) >> 1);
      if (lines[mid].startMs <= clockMs) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  static int _upperBoundWords(List<LyricsWordEntity> words, int clockMs) {
    var low = 0;
    var high = words.length;
    while (low < high) {
      final mid = low + ((high - low) >> 1);
      if (words[mid].startMs <= clockMs) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  static double _spanProgress(int clockMs, int startMs, int? endMs) {
    if (endMs == null) return 1.0;
    final span = endMs - startMs;
    if (span <= 0) return 1.0;
    final elapsed = (clockMs - startMs).clamp(0, span);
    return (elapsed / span).clamp(0.0, 1.0);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsDocumentEntity &&
          other.trackId == trackId &&
          other.syncKind == syncKind &&
          _listEquals(other.lines, lines);

  @override
  int get hashCode => Object.hash(trackId, syncKind, Object.hashAll(lines));
}

/// Pure-Dart LRC & Enhanced-LRC (`<mm:ss.xx>`) parser aligned 1:1 with
/// `crates/vyn_core/src/lyrics.rs`:
/// - Enforces input size (1 MiB), expanded size (4 MiB), and line count (10,000) bounds.
/// - Applies clamped file-level `[offset:±ms]` header tags to lines and words.
/// - Disallows inline word timing on multi-timestamp lines (`timestamps.length == 1`).
/// - Preserves leading untimed text before the first `<mm:ss.xx>` tag, preserves
///   literal `<` (e.g. `<3`), strips trailing-only tags, and enforces monotonic
///   `word.startMs` for binary search correctness.
abstract final class LrcParser {
  static const int maxLyricsChars = 1024 * 1024;
  static const int maxExpandedLyricsChars = 4 * maxLyricsChars;
  static const int maxLyricsLines = 10000;
  static const int maxInlineTagChars = 24;
  static const int maxOffsetMs = 60000;

  static LyricsDocumentEntity parse(String raw, {required String trackId}) {
    if (raw.isEmpty || raw.length > maxLyricsChars) {
      return LyricsDocumentEntity(
        trackId: trackId,
        syncKind: LyricsSyncKind.unsynced,
        lines: const [],
      );
    }

    final text = raw.startsWith('\u{feff}') ? raw.substring(1) : raw;
    final rawLines = text.split(RegExp(r'\r?\n'));
    final rawEntries =
        <({int rawTs, int order, bool allowWordTags, String body})>[];
    final plainLines = <LyricsLineEntity>[];

    var fileOffsetMs = 0;
    var expandedChars = 0;

    for (var lineIdx = 0; lineIdx < rawLines.length; lineIdx++) {
      final trimmed = rawLines[lineIdx].trim();
      if (trimmed.isEmpty) continue;

      var rest = trimmed;
      final timestamps = <int>[];
      var consumedMetadataTag = false;

      while (rest.startsWith('[')) {
        final closePos = rest.indexOf(']', 1);
        if (closePos < 0) break;
        final tag = rest.substring(1, closePos);
        final ts = _parseTimestampMs(tag);
        if (ts != null) {
          timestamps.add(ts);
          rest = rest.substring(closePos + 1);
        } else {
          // Only treat `[...]` as a metadata tag when no line timestamps precede it;
          // once timestamps were parsed, `[Chorus]` / `[All]` is literal lyric text.
          if (timestamps.isEmpty) {
            final colon = tag.indexOf(':');
            if (colon > 0) {
              consumedMetadataTag = true;
              final key = tag.substring(0, colon).trim().toLowerCase();
              final val = tag.substring(colon + 1).trim();
              if (key == 'offset') {
                final parsedOffset = int.tryParse(val);
                if (parsedOffset != null) {
                  fileOffsetMs = parsedOffset.clamp(-maxOffsetMs, maxOffsetMs);
                }
              }
            }
            rest = rest.substring(closePos + 1);
          }
          break;
        }
      }

      if (timestamps.isEmpty) {
        if (!consumedMetadataTag) {
          final cleanPlain = _sanitizeText(trimmed);
          if (cleanPlain.isNotEmpty && plainLines.length < maxLyricsLines) {
            plainLines.add(LyricsLineEntity(startMs: 0, text: cleanPlain));
          }
        }
        continue;
      }

      if (rawEntries.length + timestamps.length > maxLyricsLines) {
        return LyricsDocumentEntity(
          trackId: trackId,
          syncKind: LyricsSyncKind.unsynced,
          lines: const [],
        );
      }

      final body = _sanitizeText(rest);
      final addedChars = body.length * timestamps.length;
      expandedChars += addedChars;
      if (expandedChars > maxExpandedLyricsChars) {
        return LyricsDocumentEntity(
          trackId: trackId,
          syncKind: LyricsSyncKind.unsynced,
          lines: const [],
        );
      }

      // Only attach absolute inline word tags when the line has a single line timestamp.
      final allowWordTags = timestamps.length == 1;
      for (final ts in timestamps) {
        rawEntries.add((
          rawTs: ts,
          order: lineIdx,
          allowWordTags: allowWordTags,
          body: body,
        ));
      }
    }

    if (rawEntries.isEmpty) {
      return LyricsDocumentEntity(
        trackId: trackId,
        syncKind: LyricsSyncKind.unsynced,
        lines: List<LyricsLineEntity>.unmodifiable(plainLines),
      );
    }

    rawEntries.sort((a, b) {
      final cmp = a.rawTs.compareTo(b.rawTs);
      return cmp != 0 ? cmp : a.order.compareTo(b.order);
    });

    final mutableLines = <_MutableLine>[];
    var hasWordSync = false;

    for (final entry in rawEntries) {
      final startMs = _applyLrcOffset(entry.rawTs, fileOffsetMs);
      final parsed = _parseEnhancedWords(
        entry.body,
        lineStartMs: startMs,
        fileOffsetMs: fileOffsetMs,
        keepWords: entry.allowWordTags,
      );
      if (parsed.words.isNotEmpty) {
        hasWordSync = true;
      }
      final instrumental =
          parsed.cleanText.isEmpty ||
          parsed.cleanText == '♪' ||
          parsed.cleanText == '♫';
      mutableLines.add(
        _MutableLine(
          startMs: startMs,
          text: parsed.cleanText,
          words: parsed.words,
          instrumental: instrumental,
        ),
      );
    }

    for (var i = 0; i < mutableLines.length; i++) {
      if (i + 1 < mutableLines.length) {
        final nextStart = mutableLines[i + 1].startMs;
        if (nextStart >= mutableLines[i].startMs) {
          mutableLines[i].endMs = nextStart;
          if (mutableLines[i].words.isNotEmpty) {
            final lastWord = mutableLines[i].words.last;
            if (lastWord.endMs == null && nextStart >= lastWord.startMs) {
              mutableLines[i].words[mutableLines[i].words.length - 1] =
                  lastWord.copyWith(endMs: nextStart);
            }
          }
        }
      }
    }

    return LyricsDocumentEntity(
      trackId: trackId,
      syncKind: hasWordSync ? LyricsSyncKind.word : LyricsSyncKind.line,
      lines: List<LyricsLineEntity>.unmodifiable([
        for (final line in mutableLines)
          LyricsLineEntity(
            startMs: line.startMs,
            endMs: line.endMs,
            text: line.text,
            words: List<LyricsWordEntity>.unmodifiable(line.words),
            instrumental: line.instrumental,
          ),
      ]),
    );
  }

  /// Parses `[mm:ss]`, `[mm:ss.xx]`, `[mm:ss:ff]`, and upstream `#1584`
  /// hour-precision timestamps `[HH:MM:SS.xx]` / `[H:MM:SS.xxx]`.
  static int? _parseTimestampMs(String tag) {
    final trimmed = tag.trim();
    if (trimmed.isEmpty) return null;

    var decIdx = -1;
    for (var i = 0; i < trimmed.length; i++) {
      final ch = trimmed.codeUnitAt(i);
      if (ch == 0x2E || ch == 0x2C) {
        // '.' or ','
        decIdx = i;
        break;
      }
    }

    if (decIdx >= 0) {
      final timePart = trimmed.substring(0, decIdx);
      final fracStr = trimmed.substring(decIdx + 1);
      if (fracStr.isEmpty || fracStr.length > 3 || !_isAsciiDigits(fracStr)) {
        return null;
      }
      final rawF = int.tryParse(fracStr);
      if (rawF == null) return null;
      final fracMs = switch (fracStr.length) {
        1 => rawF * 100,
        2 => rawF * 10,
        3 => rawF,
        _ => 0,
      };
      final parts = timePart.split(':');
      if (parts.length == 2) {
        final minStr = parts[0];
        final secStr = parts[1];
        if (!_isAsciiDigits(minStr) ||
            secStr.isEmpty ||
            secStr.length > 2 ||
            !_isAsciiDigits(secStr)) {
          return null;
        }
        final mins = int.tryParse(minStr);
        final secs = int.tryParse(secStr);
        if (mins == null || secs == null || secs >= 60) return null;
        return mins * 60000 + secs * 1000 + fracMs;
      }
      if (parts.length == 3) {
        final hourStr = parts[0];
        final minStr = parts[1];
        final secStr = parts[2];
        if (hourStr.isEmpty ||
            hourStr.length > 3 ||
            !_isAsciiDigits(hourStr) ||
            minStr.isEmpty ||
            minStr.length > 2 ||
            !_isAsciiDigits(minStr) ||
            secStr.isEmpty ||
            secStr.length > 2 ||
            !_isAsciiDigits(secStr)) {
          return null;
        }
        final hours = int.tryParse(hourStr);
        final mins = int.tryParse(minStr);
        final secs = int.tryParse(secStr);
        if (hours == null ||
            mins == null ||
            secs == null ||
            mins >= 60 ||
            secs >= 60) {
          return null;
        }
        return hours * 3600000 + mins * 60000 + secs * 1000 + fracMs;
      }
      return null;
    }

    // Legacy `mm:ss` or `mm:ss:ff` (colon-separated centiseconds).
    final colon = trimmed.indexOf(':');
    if (colon <= 0) return null;
    final minStr = trimmed.substring(0, colon);
    final secPart = trimmed.substring(colon + 1);
    if (!_isAsciiDigits(minStr)) return null;
    final mins = int.tryParse(minStr);
    if (mins == null) return null;

    final secondColon = secPart.indexOf(':');
    final String secStr;
    var fracMs = 0;
    if (secondColon >= 0) {
      secStr = secPart.substring(0, secondColon);
      final fracStr = secPart.substring(secondColon + 1);
      if (fracStr.isEmpty || fracStr.length > 3 || !_isAsciiDigits(fracStr)) {
        return null;
      }
      final rawF = int.tryParse(fracStr);
      if (rawF == null) return null;
      fracMs = switch (fracStr.length) {
        1 => rawF * 100,
        2 => rawF * 10,
        3 => rawF,
        _ => 0,
      };
    } else {
      secStr = secPart;
    }

    if (secStr.isEmpty || secStr.length > 2 || !_isAsciiDigits(secStr)) {
      return null;
    }
    final secs = int.tryParse(secStr);
    if (secs == null || secs >= 60) return null;
    return mins * 60000 + secs * 1000 + fracMs;
  }

  static bool _isAsciiDigits(String value) {
    if (value.isEmpty) return false;
    for (var i = 0; i < value.length; i++) {
      final code = value.codeUnitAt(i);
      if (code < 0x30 || code > 0x39) return false;
    }
    return true;
  }

  static int _applyLrcOffset(int tsMs, int offsetMs) {
    if (offsetMs >= 0) {
      return tsMs > offsetMs ? tsMs - offsetMs : 0;
    }
    return tsMs + (-offsetMs);
  }

  static String _sanitizeText(String input) {
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      final isControl = (rune < 0x20 && rune != 0x20) || (rune >= 0x7F && rune <= 0x9F);
      if (!isControl) {
        buffer.writeCharCode(rune);
      }
    }
    return buffer.toString().trim();
  }

  static int? _findBoundedTagEnd(String afterOpen) {
    final limit = afterOpen.length < maxInlineTagChars
        ? afterOpen.length
        : maxInlineTagChars;
    for (var i = 0; i < limit; i++) {
      final code = afterOpen.codeUnitAt(i);
      if (code == 0x3E) return i; // '>'
      if (code == 0x3C) return null; // '<'
    }
    return null;
  }

  /// Strictly O(N) Enhanced-LRC word parser matching `vyn_core::lyrics::parse_enhanced_words`.
  static ({String cleanText, List<LyricsWordEntity> words}) _parseEnhancedWords(
    String body, {
    required int lineStartMs,
    required int fileOffsetMs,
    required bool keepWords,
  }) {
    if (!body.contains('<')) {
      return (cleanText: body, words: <LyricsWordEntity>[]);
    }

    final words = <LyricsWordEntity>[];
    final plain = StringBuffer();
    final pending = StringBuffer();
    var rest = body;
    int? currentStart;
    var lastWordTs = 0;
    var sawValidTag = false;

    while (true) {
      final open = rest.indexOf('<');
      if (open < 0) break;

      final before = rest.substring(0, open);
      final afterOpen = rest.substring(open + 1);
      final close = _findBoundedTagEnd(afterOpen);
      final rawTs = close != null
          ? _parseTimestampMs(afterOpen.substring(0, close))
          : null;

      if (close != null && rawTs != null) {
        sawValidTag = true;
        pending.write(before);
        final tsRaw = _applyLrcOffset(rawTs, fileOffsetMs);
        final ts = tsRaw > lastWordTs ? tsRaw : lastWordTs;

        if (pending.isNotEmpty) {
          final segment = pending.toString();
          plain.write(segment);
          pending.clear();
          if (keepWords) {
            final baseStart = currentStart ?? lineStartMs;
            final wordStart = baseStart > lastWordTs ? baseStart : lastWordTs;
            final wordEnd = ts > wordStart ? ts : wordStart;
            words.add(
              LyricsWordEntity(
                text: segment,
                startMs: wordStart,
                endMs: wordEnd,
              ),
            );
          }
        } else if (keepWords &&
            words.isNotEmpty &&
            words.last.endMs == null) {
          final prev = words.last;
          final wordEnd = ts > prev.startMs ? ts : prev.startMs;
          words[words.length - 1] = prev.copyWith(endMs: wordEnd);
        }
        currentStart = ts;
        lastWordTs = ts;
        rest = afterOpen.substring(close + 1);
      } else {
        // Literal '<' (e.g. "<3" or "a < b"): keep inside pending without dropping prefix.
        pending.write(rest.substring(0, open + 1));
        rest = afterOpen;
      }
    }

    pending.write(rest);
    if (pending.isNotEmpty) {
      final segment = pending.toString();
      plain.write(segment);
      if (keepWords && sawValidTag) {
        final baseStart = currentStart ?? lineStartMs;
        final wordStart = baseStart > lastWordTs ? baseStart : lastWordTs;
        words.add(
          LyricsWordEntity(
            text: segment,
            startMs: wordStart,
          ),
        );
      }
    }

    if (!sawValidTag) {
      return (cleanText: body, words: <LyricsWordEntity>[]);
    }
    return (
      cleanText: plain.toString().trim(),
      words: keepWords ? words : <LyricsWordEntity>[],
    );
  }
}

class _MutableLine {
  _MutableLine({
    required this.startMs,
    required this.text,
    required this.words,
    required this.instrumental,
  });

  final int startMs;
  int? endMs;
  final String text;
  final List<LyricsWordEntity> words;
  final bool instrumental;
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Upstream `#1624`: grapheme-cluster-safe splitting for karaoke highlight and
/// line wrapping so Vietnamese NFD combining marks, Telugu/Indic matras &
/// virama conjuncts, variation selectors, and ZWJ sequences are never broken.
abstract final class VynGraphemeUtils {
  static bool _isExtendingCodePoint(int cp) {
    return (cp >= 0x0300 && cp <= 0x036F) || // Combining Diacritical Marks
        (cp >= 0x1AB0 && cp <= 0x1AFF) ||
        (cp >= 0x1DC0 && cp <= 0x1DFF) ||
        (cp >= 0x20D0 && cp <= 0x20FF) ||
        (cp >= 0xFE20 && cp <= 0xFE2F) ||
        (cp >= 0xFE00 && cp <= 0xFE0F) || // Variation Selectors
        cp == 0x200C ||
        cp == 0x200D || // ZWNJ / ZWJ
        (cp >= 0x0900 && cp <= 0x0903) ||
        (cp >= 0x093A && cp <= 0x094F) ||
        (cp >= 0x0951 && cp <= 0x0957) ||
        (cp >= 0x0962 && cp <= 0x0963) ||
        (cp >= 0x0C00 && cp <= 0x0C04) || // Telugu signs
        (cp >= 0x0C3E && cp <= 0x0C56) || // Telugu vowel signs & virama
        (cp >= 0x0C62 && cp <= 0x0C63);
  }

  static List<String> splitClusters(String text) {
    if (text.isEmpty) return const [];
    final clusters = <String>[];
    final current = StringBuffer();
    var prevWasJoiner = false;

    for (final rune in text.runes) {
      if (current.isEmpty) {
        current.writeCharCode(rune);
        prevWasJoiner = rune == 0x200D || rune == 0x0C4D || rune == 0x094D;
        continue;
      }
      final extendsPrev = _isExtendingCodePoint(rune) || prevWasJoiner;
      if (!extendsPrev) {
        clusters.add(current.toString());
        current.clear();
      }
      current.writeCharCode(rune);
      prevWasJoiner = rune == 0x200D || rune == 0x0C4D || rune == 0x094D;
    }
    if (current.isNotEmpty) {
      clusters.add(current.toString());
    }
    return List<String>.unmodifiable(clusters);
  }

  static ({String highlighted, String remaining}) highlightPrefixByProgress(
    String text,
    double progress,
  ) {
    if (text.isEmpty) return (highlighted: '', remaining: '');
    final clamped = progress.clamp(0.0, 1.0);
    if (clamped <= 0.0) return (highlighted: '', remaining: text);
    if (clamped >= 1.0) return (highlighted: text, remaining: '');
    final clusters = splitClusters(text);
    final takeCount = (clusters.length * clamped).round().clamp(
      0,
      clusters.length,
    );
    return (
      highlighted: clusters.take(takeCount).join(),
      remaining: clusters.skip(takeCount).join(),
    );
  }
}
