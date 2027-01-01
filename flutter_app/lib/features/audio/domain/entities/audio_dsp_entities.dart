/// Pure-Dart Audio DSP, 10-Band Equalizer, Sound Effects, Per-Output &
/// Per-Song Profiles, and Honest Stream Details (`MIGRATION_PLAN.md` §9, §10.4;
/// `FEATURE_PARITY.md` Audio quality / effects / per-song row).
///
/// Zero `package:flutter/` or Riverpod imports. Strictly enforces:
/// - 10-band ISO EQ (`32 Hz .. 16 kHz`) clamped to `[-12.0, +12.0] dB`.
/// - Precedence: Per-Song override > Per-Output Device profile > Global default.
/// - Honest format disclosure: NEVER fabricates bitrate or claims lossless when
///   not genuinely measured from the active audio decoder.
/// - Missing output route unmasks failure cleanly without pretending playback.
library;

/// Canonical 10-band ISO equalizer center frequencies (Hz).
const List<int> kEqBandFrequenciesHz = <int>[
  32,
  64,
  125,
  250,
  500,
  1000,
  2000,
  4000,
  8000,
  16000,
];

/// Active physical or wireless audio output route.
enum AudioOutputRouteKind {
  builtInSpeaker('Built-in Speaker'),
  wiredHeadphones('Wired Headphones'),
  bluetoothAudio('Bluetooth Audio'),
  airPlayOrCast('AirPlay / Cast'),
  missingOutput('No Audio Output');

  const AudioOutputRouteKind(this.label);

  final String label;

  bool get isAvailable => this != AudioOutputRouteKind.missingOutput;
}

/// Which profile tier is currently being edited by the user.
enum AudioProfileScope {
  globalDefault('Global'),
  perOutputDevice('This output'),
  perTrack('This song');

  const AudioProfileScope(this.label);

  final String label;
}

/// Loudness normalization modes (`MIGRATION_PLAN.md` §10.4).
enum AudioNormalizationMode {
  off('Off'),
  replayGainTrack('Track gain'),
  replayGainAlbum('Album gain'),
  loudnessTarget('Loudness (-14 LUFS)');

  const AudioNormalizationMode(this.label);

  final String label;
}

/// Built-in 10-band equalizer preset.
class EqPresetEntity {
  const EqPresetEntity({
    required this.id,
    required this.name,
    required this.gainsDb,
  });

  final String id;
  final String name;
  final List<double> gainsDb;

  static const List<EqPresetEntity> builtInPresets = <EqPresetEntity>[
    EqPresetEntity(
      id: 'flat',
      name: 'Flat',
      gainsDb: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    ),
    EqPresetEntity(
      id: 'warm_vinyl',
      name: 'Warm Vinyl',
      gainsDb: [2.5, 2.0, 1.0, 0.5, 0.0, -0.5, 0.5, 1.0, 0.5, -1.0],
    ),
    EqPresetEntity(
      id: 'studio_vocal',
      name: 'Studio Vocal',
      gainsDb: [-1.0, -0.5, 0.0, 1.0, 2.5, 3.0, 2.0, 1.0, 0.0, -0.5],
    ),
    EqPresetEntity(
      id: 'deep_bass',
      name: 'Deep Bass',
      gainsDb: [4.5, 4.0, 2.5, 1.0, 0.0, 0.0, 0.5, 1.0, 1.0, 0.5],
    ),
    EqPresetEntity(
      id: 'acoustic_air',
      name: 'Acoustic Air',
      gainsDb: [0.5, 1.0, 1.0, 0.5, 0.5, 1.0, 1.5, 2.0, 2.5, 2.0],
    ),
    EqPresetEntity(
      id: 'late_night',
      name: 'Late Night',
      gainsDb: [-2.0, -1.0, 0.5, 1.0, 1.5, 1.0, 0.5, -0.5, -1.5, -2.0],
    ),
  ];

  /// Built-in AutoEq headphone target curves (upstream aeri-mobile parity).
  static const List<EqPresetEntity> autoEqHeadphonePresets = <EqPresetEntity>[
    EqPresetEntity(
      id: 'autoeq_airpods_pro_2',
      name: 'AutoEq · AirPods Pro 2',
      gainsDb: [1.0, 0.5, -0.5, -1.0, 0.0, 0.5, 1.5, 1.0, 0.5, 1.5],
    ),
    EqPresetEntity(
      id: 'autoeq_sony_xm5',
      name: 'AutoEq · Sony WH-1000XM5',
      gainsDb: [-2.5, -3.0, -2.0, -0.5, 1.0, 1.5, 2.0, 1.0, 0.5, 1.0],
    ),
    EqPresetEntity(
      id: 'autoeq_sony_xm4',
      name: 'AutoEq · Sony WH-1000XM4',
      gainsDb: [-3.0, -3.5, -2.5, -1.0, 0.5, 1.5, 2.5, 1.5, 1.0, 0.5],
    ),
    EqPresetEntity(
      id: 'autoeq_buds2_pro',
      name: 'AutoEq · Galaxy Buds2 Pro',
      gainsDb: [-0.5, -0.5, 0.0, 0.5, 0.5, 0.0, -1.0, -1.5, 0.0, 0.5],
    ),
    EqPresetEntity(
      id: 'autoeq_hd600',
      name: 'AutoEq · Sennheiser HD 600',
      gainsDb: [4.0, 2.5, 1.0, -0.5, -0.5, 0.0, -1.0, 0.5, 1.0, 1.5],
    ),
    EqPresetEntity(
      id: 'autoeq_moondrop_chu2',
      name: 'AutoEq · Moondrop Chu II',
      gainsDb: [0.5, 0.0, -0.5, 0.0, 0.5, 0.5, -0.5, 0.0, -1.0, 0.5],
    ),
  ];

  static List<EqPresetEntity> get allPresets => <EqPresetEntity>[
    ...builtInPresets,
    ...autoEqHeadphonePresets,
  ];

  static EqPresetEntity? byId(String? id) {
    if (id == null) return null;
    for (final p in allPresets) {
      if (p.id == id) return p;
    }
    return null;
  }
}

/// Complete immutable DSP & sound effects profile.
class AudioProfileEntity {
  const AudioProfileEntity({
    this.eqEnabled = false,
    this.activePresetId = 'flat',
    this.bandGainsDb = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    this.preampDb = 0.0,
    this.speed = 1.0,
    this.pitchSemitones = 0.0,
    this.reverbMix = 0.0,
    this.crossfeed = 0.0,
    this.monoAudio = false,
    this.balance = 0.0,
    this.nightMode = false,
    this.normalization = AudioNormalizationMode.off,
  });

  static const double minBandDb = -12.0;
  static const double maxBandDb = 12.0;
  static const double minSpeed = 0.5;
  static const double maxSpeed = 2.0;
  // Upstream desktop & mobile parity: full ±1 octave (±12 semitones) transpose.
  static const double minPitch = -12.0;
  static const double maxPitch = 12.0;

  final bool eqEnabled;
  final String? activePresetId;
  final List<double> bandGainsDb;
  final double preampDb;
  final double speed;
  final double pitchSemitones;
  final double reverbMix;
  final double crossfeed;
  final bool monoAudio;

  /// Stereo balance in `[-1.0 (Full Left), +1.0 (Full Right)]`.
  final double balance;
  final bool nightMode;
  final AudioNormalizationMode normalization;

  static double _clampFinite(double value, double min, double max, double fallback) {
    if (!value.isFinite) return fallback;
    return value.clamp(min, max).toDouble();
  }

  static List<double> _normalizeBands(List<double> raw) {
    return List<double>.unmodifiable(
      List<double>.generate(
        kEqBandFrequenciesHz.length,
        (i) => _clampFinite(
          i < raw.length ? raw[i] : 0.0,
          minBandDb,
          maxBandDb,
          0.0,
        ),
      ),
    );
  }

  AudioProfileEntity withBandGain(int bandIndex, double gainDb) {
    if (bandIndex < 0 || bandIndex >= kEqBandFrequenciesHz.length) return this;
    final next = List<double>.from(_normalizeBands(bandGainsDb));
    next[bandIndex] = _clampFinite(gainDb, minBandDb, maxBandDb, 0.0);
    return copyWith(
      eqEnabled: true,
      activePresetId: null,
      clearActivePresetId: true,
      bandGainsDb: List<double>.unmodifiable(next),
    );
  }

  AudioProfileEntity applyPreset(EqPresetEntity preset) {
    return copyWith(
      eqEnabled: true,
      activePresetId: preset.id,
      bandGainsDb: _normalizeBands(preset.gainsDb),
    );
  }

  AudioProfileEntity copyWith({
    bool? eqEnabled,
    String? activePresetId,
    bool clearActivePresetId = false,
    List<double>? bandGainsDb,
    double? preampDb,
    double? speed,
    double? pitchSemitones,
    double? reverbMix,
    double? crossfeed,
    bool? monoAudio,
    double? balance,
    bool? nightMode,
    AudioNormalizationMode? normalization,
  }) {
    return AudioProfileEntity(
      eqEnabled: eqEnabled ?? this.eqEnabled,
      activePresetId: clearActivePresetId
          ? null
          : (activePresetId ?? this.activePresetId),
      bandGainsDb: bandGainsDb != null
          ? _normalizeBands(bandGainsDb)
          : this.bandGainsDb,
      preampDb: _clampFinite(preampDb ?? this.preampDb, -6.0, 6.0, 0.0),
      speed: _clampFinite(speed ?? this.speed, minSpeed, maxSpeed, 1.0),
      pitchSemitones: _clampFinite(
        pitchSemitones ?? this.pitchSemitones,
        minPitch,
        maxPitch,
        0.0,
      ),
      reverbMix: _clampFinite(reverbMix ?? this.reverbMix, 0.0, 1.0, 0.0),
      crossfeed: _clampFinite(crossfeed ?? this.crossfeed, 0.0, 1.0, 0.0),
      monoAudio: monoAudio ?? this.monoAudio,
      balance: _clampFinite(balance ?? this.balance, -1.0, 1.0, 0.0),
      nightMode: nightMode ?? this.nightMode,
      normalization: normalization ?? this.normalization,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioProfileEntity &&
          other.eqEnabled == eqEnabled &&
          other.activePresetId == activePresetId &&
          _listEquals(other.bandGainsDb, bandGainsDb) &&
          other.preampDb == preampDb &&
          other.speed == speed &&
          other.pitchSemitones == pitchSemitones &&
          other.reverbMix == reverbMix &&
          other.crossfeed == crossfeed &&
          other.monoAudio == monoAudio &&
          other.balance == balance &&
          other.nightMode == nightMode &&
          other.normalization == normalization;

  @override
  int get hashCode => Object.hash(
    eqEnabled,
    activePresetId,
    Object.hashAll(bandGainsDb),
    preampDb,
    speed,
    pitchSemitones,
    reverbMix,
    crossfeed,
    monoAudio,
    balance,
    nightMode,
    normalization,
  );
}

/// Truthful decoder format & signal details (`MIGRATION_PLAN.md` §10.4:
/// "không tuyên bố mức bitrate hoặc lossless nếu chưa đo").
class ActualAudioStreamDetailsEntity {
  const ActualAudioStreamDetailsEntity({
    this.codecLabel,
    this.measuredBitrateKbps,
    this.sampleRateHz,
    this.bitDepth,
    this.channels,
    this.isMeasured = false,
  });

  const ActualAudioStreamDetailsEntity.unmeasured()
    : codecLabel = null,
      measuredBitrateKbps = null,
      sampleRateHz = null,
      bitDepth = null,
      channels = null,
      isMeasured = false;

  final String? codecLabel;
  final int? measuredBitrateKbps;
  final int? sampleRateHz;
  final int? bitDepth;
  final int? channels;

  /// Must be `true` ONLY when values were actually measured by the decoder.
  final bool isMeasured;

  String get honestFormatSummary {
    if (!isMeasured || codecLabel == null || codecLabel!.trim().isEmpty) {
      return 'Audio format not yet measured by decoder';
    }
    final parts = <String>[codecLabel!.trim()];
    if (sampleRateHz != null && sampleRateHz! > 0) {
      final khz = (sampleRateHz! / 1000.0).toStringAsFixed(1);
      parts.add('$khz kHz');
    }
    if (bitDepth != null && bitDepth! > 0) {
      parts.add('$bitDepth-bit');
    }
    if (measuredBitrateKbps != null && measuredBitrateKbps! > 0) {
      parts.add('$measuredBitrateKbps kbps');
    }
    if (channels != null && channels! > 0) {
      parts.add(channels == 1 ? 'Mono' : '${channels}ch');
    }
    return parts.join(' · ');
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ActualAudioStreamDetailsEntity &&
          other.codecLabel == codecLabel &&
          other.measuredBitrateKbps == measuredBitrateKbps &&
          other.sampleRateHz == sampleRateHz &&
          other.bitDepth == bitDepth &&
          other.channels == channels &&
          other.isMeasured == isMeasured;

  @override
  int get hashCode => Object.hash(
    codecLabel,
    measuredBitrateKbps,
    sampleRateHz,
    bitDepth,
    channels,
    isMeasured,
  );
}

/// Persisted snapshot of all DSP profiles and active output state.
///
/// Ephemeral live decoder telemetry ([ActualAudioStreamDetailsEntity]) is kept
/// outside persisted state so restarts never falsely advertise stale measured
/// codecs or bitrates.
class AudioDspSnapshotEntity {
  const AudioDspSnapshotEntity({
    this.globalProfile = const AudioProfileEntity(),
    this.perOutputProfiles = const {},
    this.perTrackProfiles = const {},
    this.activeOutputRoute = AudioOutputRouteKind.builtInSpeaker,
  });

  final AudioProfileEntity globalProfile;
  final Map<AudioOutputRouteKind, AudioProfileEntity> perOutputProfiles;
  final Map<String, AudioProfileEntity> perTrackProfiles;
  final AudioOutputRouteKind activeOutputRoute;

  /// Resolves the effective DSP profile for [trackId] and [activeOutputRoute]
  /// with deterministic precedence: Per-Song > Per-Output (if available) > Global default.
  AudioProfileEntity resolveEffectiveProfile({String? trackId}) {
    if (trackId != null && perTrackProfiles.containsKey(trackId)) {
      return perTrackProfiles[trackId]!;
    }
    if (activeOutputRoute.isAvailable &&
        perOutputProfiles.containsKey(activeOutputRoute)) {
      return perOutputProfiles[activeOutputRoute]!;
    }
    return globalProfile;
  }

  AudioProfileScope resolveActiveSourceScope({String? trackId}) {
    if (trackId != null && perTrackProfiles.containsKey(trackId)) {
      return AudioProfileScope.perTrack;
    }
    if (activeOutputRoute.isAvailable &&
        perOutputProfiles.containsKey(activeOutputRoute)) {
      return AudioProfileScope.perOutputDevice;
    }
    return AudioProfileScope.globalDefault;
  }

  AudioDspSnapshotEntity copyWith({
    AudioProfileEntity? globalProfile,
    Map<AudioOutputRouteKind, AudioProfileEntity>? perOutputProfiles,
    Map<String, AudioProfileEntity>? perTrackProfiles,
    AudioOutputRouteKind? activeOutputRoute,
  }) {
    return AudioDspSnapshotEntity(
      globalProfile: globalProfile ?? this.globalProfile,
      perOutputProfiles: perOutputProfiles ?? this.perOutputProfiles,
      perTrackProfiles: perTrackProfiles ?? this.perTrackProfiles,
      activeOutputRoute: activeOutputRoute ?? this.activeOutputRoute,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioDspSnapshotEntity &&
          other.globalProfile == globalProfile &&
          _mapEquals(other.perOutputProfiles, perOutputProfiles) &&
          _mapEquals(other.perTrackProfiles, perTrackProfiles) &&
          other.activeOutputRoute == activeOutputRoute;

  @override
  int get hashCode => Object.hash(
    globalProfile,
    Object.hashAllUnordered(
      perOutputProfiles.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAllUnordered(
      perTrackProfiles.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    activeOutputRoute,
  );
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _mapEquals<K, V>(Map<K, V> a, Map<K, V> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) {
      return false;
    }
  }
  return true;
}
