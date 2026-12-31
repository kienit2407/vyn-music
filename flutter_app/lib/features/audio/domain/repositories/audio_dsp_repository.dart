/// Pure-Dart Audio DSP persistence repository contract.
library;

import '../entities/audio_dsp_entities.dart';

abstract class AudioDspRepository {
  Future<AudioDspSnapshotEntity> loadSnapshot();

  Future<AudioDspSnapshotEntity> saveSnapshot(AudioDspSnapshotEntity snapshot);
}
