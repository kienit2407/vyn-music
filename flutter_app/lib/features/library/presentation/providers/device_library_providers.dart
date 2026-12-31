import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/device_library_entities.dart';
import '../controllers/device_library_controller.dart';
import 'library_providers.dart';

/// App-lifetime Device Library, Recognized History, and Recap export controller.
final deviceLibraryControllerProvider =
    StateNotifierProvider<DeviceLibraryController, DeviceLibraryUiState>(
      (ref) => DeviceLibraryController(),
    );

/// Real-time Listening Recap computed strictly from actual local listening history.
final listeningRecapProvider = Provider<ListeningRecapEntity>((ref) {
  final history = ref.watch(
    libraryControllerProvider.select((s) => s.snapshot.history),
  );
  return ListeningRecapCalculator.compute(history);
});
