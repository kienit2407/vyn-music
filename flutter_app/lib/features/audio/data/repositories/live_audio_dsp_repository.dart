import '../../../../core/platform/vyn_native_bridge.dart';
import '../../domain/entities/audio_dsp_entities.dart';
import '../../domain/repositories/audio_dsp_repository.dart';
import 'authorized_local_audio_dsp_repository.dart';

/// Live Audio DSP repository that persists DSP snapshots and pushes real
/// 10-band EQ, speed/pitch, reverb, crossfeed, mono, balance, night mode, and
/// loudness normalization parameters to the native audio engine via
/// [VynNativeBridge].
class LiveAudioDspRepository implements AudioDspRepository {
  LiveAudioDspRepository({
    required VynNativeBridge bridge,
    AudioDspRepository? persistence,
  }) : _bridge = bridge,
       _persistence = persistence ?? AuthorizedLocalAudioDspRepository();

  final VynNativeBridge _bridge;
  final AudioDspRepository _persistence;

  @override
  Future<AudioDspSnapshotEntity> loadSnapshot() async {
    final snapshot = await _persistence.loadSnapshot();
    await _pushToNative(snapshot);
    return snapshot;
  }

  @override
  Future<AudioDspSnapshotEntity> saveSnapshot(
    AudioDspSnapshotEntity snapshot,
  ) async {
    final saved = await _persistence.saveSnapshot(snapshot);
    await _pushToNative(saved);
    return saved;
  }

  Future<void> _pushToNative(AudioDspSnapshotEntity snapshot) async {
    final profile = snapshot.resolveEffectiveProfile();
    await _bridge.applyDsp(
      eqEnabled: profile.eqEnabled,
      bandGainsDb: profile.bandGainsDb,
      preampDb: profile.preampDb,
      speed: profile.speed,
      pitchSemitones: profile.pitchSemitones,
      reverbWet: profile.reverbMix,
      crossfeedEnabled: profile.crossfeed > 0,
      monoEnabled: profile.monoAudio,
      balance: profile.balance,
      nightMode: profile.nightMode,
      loudnessNormalization:
          profile.normalization != AudioNormalizationMode.off,
    );
  }
}
