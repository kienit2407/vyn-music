import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/authorized_local_downloads_repository.dart';
import '../../domain/entities/download_entities.dart';
import '../../domain/repositories/downloads_repository.dart';
import '../controllers/downloads_controller.dart';

final downloadsRepositoryProvider = Provider<DownloadsRepository>(
  (ref) => AuthorizedLocalDownloadsRepository(),
);

final downloadsInitialVaultProvider = Provider<StorageVaultSnapshotEntity>(
  (ref) => AuthorizedLocalDownloadsRepository.buildDefaultVault(),
);

final downloadsControllerProvider =
    StateNotifierProvider<DownloadsController, DownloadsUiState>((ref) {
      final controller = DownloadsController(
        repository: ref.watch(downloadsRepositoryProvider),
        initialVault: ref.watch(downloadsInitialVaultProvider),
      );
      unawaited(controller.syncFromRepositoryIfUnchanged());
      return controller;
    });
