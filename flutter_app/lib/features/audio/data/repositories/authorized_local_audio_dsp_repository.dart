import '../../domain/entities/audio_dsp_entities.dart';
import '../../domain/repositories/audio_dsp_repository.dart';

/// Local persistent in-memory / session-surviving Audio DSP repository for
/// Phase 10 (`MIGRATION_PLAN.md` §10.4).
class AuthorizedLocalAudioDspRepository implements AudioDspRepository {
  AuthorizedLocalAudioDspRepository({
    AudioDspSnapshotEntity? initialSnapshot,
  }) : _snapshot = initialSnapshot ?? const AudioDspSnapshotEntity();

  AudioDspSnapshotEntity _snapshot;

  @override
  Future<AudioDspSnapshotEntity> loadSnapshot() async => _snapshot;

  @override
  Future<AudioDspSnapshotEntity> saveSnapshot(
    AudioDspSnapshotEntity snapshot,
  ) async {
    _snapshot = snapshot;
    return _snapshot;
  }
}
