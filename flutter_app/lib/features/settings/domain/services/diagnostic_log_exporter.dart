/// Pure-Dart diagnostic bug-report log builder (Upstream `#126` / `#78`).
///
/// Zero `package:flutter/` or Riverpod imports. Strictly redacts secrets,
/// tokens, cookies, API keys, and private filesystem paths before export.
library;

abstract final class DiagnosticLogExporter {
  static final RegExp _secretLinePattern = RegExp(
    r'(token|secret|cookie|password|authorization|api[_-]?key|sp_dc)\s*[:=]\s*(?:Bearer\s+)?\S+|Bearer\s+\S+',
    caseSensitive: false,
  );

  static final RegExp _privatePathPattern = RegExp(
    r'(/Users/[^\s/]+|/home/[^\s/]+|C:\\Users\\[^\s\\]+)',
    caseSensitive: false,
  );

  /// Sanitizes a single diagnostic log line so no secret or user path leaks.
  static String redactLine(String line) {
    return line
        .replaceAllMapped(
          _secretLinePattern,
          (m) => m.group(1) != null ? '${m.group(1)}=[REDACTED]' : '[REDACTED]',
        )
        .replaceAll(_privatePathPattern, '[REDACTED_PATH]');
  }

  /// Builds a clean, human-readable Vyn bug-report summary ready for sharing.
  static String buildSanitizedReport({
    required String appVersion,
    required String activeThemeId,
    required String activeLanguageCode,
    required String playbackStatus,
    required List<String> recentEvents,
  }) {
    final buf = StringBuffer()
      ..writeln('Vyn Mobile Bug Report')
      ..writeln('Version: $appVersion')
      ..writeln('Theme: $activeThemeId')
      ..writeln('Language: $activeLanguageCode')
      ..writeln('Playback: $playbackStatus')
      ..writeln('--- Recent Events (sanitized) ---');
    for (final line in recentEvents.take(50)) {
      buf.writeln(redactLine(line));
    }
    return buf.toString().trim();
  }
}
