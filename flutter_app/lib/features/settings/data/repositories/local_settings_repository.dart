import '../../domain/entities/settings_preferences.dart';
import '../../domain/repositories/settings_repository.dart';

/// Deterministic local repository for Vyn Settings & Account state.
///
/// Keeps all preferences isolated on-device, defaults to signed-out with
/// opt-in backups disabled, and never calls unauthorized network endpoints.
class LocalSettingsRepository implements SettingsRepository {
  LocalSettingsRepository({SettingsSnapshotEntity? seed})
    : _current = seed ?? buildDefaultSnapshot();

  SettingsSnapshotEntity _current;

  static SettingsSnapshotEntity buildDefaultSnapshot({
    AccountAuthEntitlement entitlement = AccountAuthEntitlement.unconfigured,
  }) {
    return SettingsSnapshotEntity(
      account: SettingsAccountEntity.signedOut(entitlement: entitlement),
    );
  }

  @override
  Future<SettingsSnapshotEntity> loadSnapshot() async => _current;

  @override
  Future<SettingsSnapshotEntity> saveSnapshot(
    SettingsSnapshotEntity snapshot,
  ) async {
    _current = snapshot;
    return _current;
  }
}
