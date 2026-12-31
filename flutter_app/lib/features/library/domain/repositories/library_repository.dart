/// Pure-Dart Library repository contract (`MIGRATION_PLAN.md` §3.2, §9, §10.4).
library;

import '../entities/library_entities.dart';

/// Repository abstraction for reading and mutating Library state while enforcing
/// strict separation between `deviceLocal` and `account` namespaces.
abstract class LibraryRepository {
  Future<LibrarySnapshotEntity> loadLibrary();

  Future<LibrarySnapshotEntity> saveSnapshot(LibrarySnapshotEntity snapshot);
}
