/// Pure-Dart repository interface for Vyn Settings persistence.
library;

import '../entities/settings_preferences.dart';

abstract interface class SettingsRepository {
  Future<SettingsSnapshotEntity> loadSnapshot();

  Future<SettingsSnapshotEntity> saveSnapshot(SettingsSnapshotEntity snapshot);
}
