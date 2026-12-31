import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../data/repositories/authorized_local_audio_dsp_repository.dart';
import '../../domain/entities/audio_dsp_entities.dart';
import '../../domain/repositories/audio_dsp_repository.dart';
import '../controllers/audio_dsp_controller.dart';

final audioDspRepositoryProvider = Provider<AudioDspRepository>(
  (ref) => AuthorizedLocalAudioDspRepository(),
);

final audioDspInitialSnapshotProvider = Provider<AudioDspSnapshotEntity>(
  (ref) => const AudioDspSnapshotEntity(),
);

final audioDspControllerProvider =
    StateNotifierProvider<AudioDspController, AudioDspUiState>((ref) {
      final controller = AudioDspController(
        repository: ref.watch(audioDspRepositoryProvider),
        initialSnapshot: ref.watch(audioDspInitialSnapshotProvider),
        readCurrentTrackId: () => ref.read(playbackProvider).currentTrack?.id,
      );
      unawaited(controller.hydrateFromRepository());
      return controller;
    });
