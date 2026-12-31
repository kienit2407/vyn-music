import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/authorized_local_library_repository.dart';
import '../../domain/entities/library_entities.dart';
import '../../domain/repositories/library_repository.dart';
import '../controllers/library_controller.dart';

/// Overridable Library repository provider (`MIGRATION_PLAN.md` §3.2, §12 Phase 9).
final libraryRepositoryProvider = Provider<LibraryRepository>(
  (ref) => AuthorizedLocalLibraryRepository(),
);

/// Overridable initial Library snapshot provider for tests and offline cold boot.
final libraryInitialSnapshotProvider = Provider<LibrarySnapshotEntity>(
  (ref) => AuthorizedLocalLibraryRepository.buildDefaultSnapshot(),
);

/// App-lifetime Library controller separating Device-local saves from Account library.
final libraryControllerProvider =
    StateNotifierProvider<LibraryController, LibraryUiState>((ref) {
      final controller = createLibraryController(
        ref,
        ref.watch(libraryRepositoryProvider),
        ref.watch(libraryInitialSnapshotProvider),
      );
      unawaited(controller.syncFromRepositoryIfUnchanged());
      return controller;
    });
