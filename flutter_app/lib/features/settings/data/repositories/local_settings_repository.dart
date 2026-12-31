import '../../domain/entities/settings_preferences.dart';
import '../../domain/repositories/settings_repository.dart';
import '../../domain/services/settings_backup.dart';
import '../services/settings_disk_store.dart';

/// Deterministic local repository for Vyn Settings & Account state.
///
/// Keeps all preferences isolated on-device, defaults to signed-out with
/// opt-in backups disabled, and never calls unauthorized network endpoints.
///
/// Persistence (Phase 11 `[48]`): every save writes the versioned,
/// checksummed, secret-free backup envelope to the injected [SettingsDiskStore];
/// hydration reads it back and rejects corrupt or future-schema files honestly
/// by falling back to the default snapshot (the file itself is left untouched
/// until the next save).
class LocalSettingsRepository implements SettingsRepository {
  LocalSettingsRepository({
    SettingsSnapshotEntity? seed,
    SettingsDiskStore? diskStore,
  }) : _diskStore = diskStore ?? InMemorySettingsDiskStore(),
       _current = seed ?? buildDefaultSnapshot() {
    final stored = _diskStore.readSettingsFile();
    if (stored != null) {
      final result = SettingsBackupCodec.decode(stored);
      if (result is SettingsBackupAccepted) {
        // The backup never carries secrets: the live account stays default.
        _current = result.snapshot.copyWith(account: _current.account);
      }
    }
  }

  final SettingsDiskStore _diskStore;
  SettingsSnapshotEntity _current;

  static SettingsSnapshotEntity buildDefaultSnapshot({
    AccountAuthEntitlement entitlement = AccountAuthEntitlement.unconfigured,
  }) {
    return SettingsSnapshotEntity(
      account: SettingsAccountEntity.signedOut(entitlement: entitlement),
    );
  }

  /// Synchronous hydration used by the provider layer at controller build.
  SettingsSnapshotEntity loadSnapshotSync() => _current;

  @override
  Future<SettingsSnapshotEntity> loadSnapshot() async => _current;

  @override
  Future<SettingsSnapshotEntity> saveSnapshot(
    SettingsSnapshotEntity snapshot,
  ) async {
    // Write first: a failed write must leave _current and the disk in sync.
    _diskStore.writeSettingsFile(SettingsBackupCodec.encode(snapshot));
    _current = snapshot;
    return _current;
  }
}