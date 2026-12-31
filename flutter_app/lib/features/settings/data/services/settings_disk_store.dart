/// On-device persistence seam for the Settings snapshot (Phase 11 `[48]`).
///
/// The repository writes the versioned, checksummed backup envelope here on
/// every save and reads it back on hydration. The default store is
/// in-memory (tests, sandboxes); a file-backed store is injectable for real
/// devices without adding a platform dependency to the pure-Dart layer.
library;

import 'dart:io' show Directory, File;

/// Synchronous key-value persistence for one settings file.
abstract interface class SettingsDiskStore {
  /// Returns the stored envelope, or `null` when nothing is stored yet.
  String? readSettingsFile();

  /// Persists [contents] atomically via write-to-temp + rename.
  void writeSettingsFile(String contents);
}

/// Default store: process-lifetime memory only.
class InMemorySettingsDiskStore implements SettingsDiskStore {
  String? _contents;

  @override
  String? readSettingsFile() => _contents;

  @override
  void writeSettingsFile(String contents) => _contents = contents;
}

/// File-backed store rooted at [directory] (e.g. the app documents folder).
class FileSettingsDiskStore implements SettingsDiskStore {
  const FileSettingsDiskStore(this.directory);

  final Directory directory;

  File get _file => File('${directory.path}/settings_backup.json');
  File get _tmpFile => File('${directory.path}/settings_backup.json.tmp');

  @override
  String? readSettingsFile() {
    final file = _file;
    if (!file.existsSync()) return null;
    try {
      return file.readAsStringSync();
    } catch (_) {
      return null;
    }
  }

  @override
  void writeSettingsFile(String contents) {
    if (!directory.existsSync()) {
      directory.createSync(recursive: true);
    }
    final tmp = _tmpFile;
    try {
      tmp.writeAsStringSync(contents, flush: true);
      tmp.renameSync(_file.path);
    } catch (_) {
      if (tmp.existsSync()) {
        try {
          tmp.deleteSync();
        } catch (_) {}
      }
      rethrow;
    }
  }
}
