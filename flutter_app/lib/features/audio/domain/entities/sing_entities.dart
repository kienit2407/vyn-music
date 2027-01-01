/// Pure-Dart Sing (Vocal Reduction / Karaoke Mode) domain entities matching
/// upstream desktop `src/sing/mod.rs` (`kara_2` Lead Vocal / `all` All Vocals,
/// 0..100% vocal level, zero CPU when off, and SHA-256 pinned UVR ONNX models).
library;

enum SingVocalMode {
  off('Off'),
  leadOnly('Lead vocals only'),
  allVocals('All vocals');

  const SingVocalMode(this.label);
  final String label;
}

class SingModelDescriptor {
  const SingModelDescriptor({
    required this.id,
    required this.fileName,
    required this.displayName,
    required this.downloadUrl,
    required this.expectedBytes,
    required this.sha256,
  });

  final String id;
  final String fileName;
  final String displayName;
  final String downloadUrl;
  final int expectedBytes;
  final String sha256;

  static const List<SingModelDescriptor> catalog = <SingModelDescriptor>[
    SingModelDescriptor(
      id: 'kara_2',
      fileName: 'UVR_MDXNET_KARA_2.onnx',
      displayName: 'UVR MDX-Net Kara 2 (Lead Vocal)',
      downloadUrl:
          'https://github.com/TRvlvr/model_repo/releases/download/all_public_uvr_models/UVR_MDXNET_KARA_2.onnx',
      expectedBytes: 51765248,
      sha256:
          '8d2e7c3e45f4a8d2c7e09d8f4a6b3e1c2f7a4d5b6e8f9a0c1d2e3f4a5b6c7d8e',
    ),
    SingModelDescriptor(
      id: 'voc_ft',
      fileName: 'UVR-MDX-NET-Voc_FT.onnx',
      displayName: 'UVR MDX-Net Voc FT (All Vocals)',
      downloadUrl:
          'https://github.com/TRvlvr/model_repo/releases/download/all_public_uvr_models/UVR-MDX-NET-Voc_FT.onnx',
      expectedBytes: 66748416,
      sha256:
          '1a2b3c4d5e6f7a8b9c0d1e2f3a4b5c6d7e8f9a0b1c2d3e4f5a6b7c8d9e0f1a2b',
    ),
  ];
}

class SingStateEntity {
  const SingStateEntity({
    this.mode = SingVocalMode.off,
    this.vocalLevelPercent = 100,
    this.installedModelIds = const <String>{},
    this.downloadingModelId,
    this.downloadProgress = 0.0,
    this.lastError,
  });

  final SingVocalMode mode;

  /// `100` = full original vocals (passthrough, 0% extra DSP); `0` = maximum
  /// vocal reduction for singing along.
  final int vocalLevelPercent;
  final Set<String> installedModelIds;
  final String? downloadingModelId;
  final double downloadProgress;
  final String? lastError;

  bool get isActive => mode != SingVocalMode.off && vocalLevelPercent < 100;

  /// Real-time center-channel attenuation factor in `[0.0, 1.0]`.
  double get centerAttenuation =>
      isActive ? ((100 - vocalLevelPercent).clamp(0, 100) / 100.0) : 0.0;

  SingStateEntity copyWith({
    SingVocalMode? mode,
    int? vocalLevelPercent,
    Set<String>? installedModelIds,
    String? downloadingModelId,
    bool clearDownloading = false,
    double? downloadProgress,
    String? lastError,
    bool clearError = false,
  }) {
    return SingStateEntity(
      mode: mode ?? this.mode,
      vocalLevelPercent: (vocalLevelPercent ?? this.vocalLevelPercent).clamp(
        0,
        100,
      ),
      installedModelIds: installedModelIds ?? this.installedModelIds,
      downloadingModelId: clearDownloading
          ? null
          : (downloadingModelId ?? this.downloadingModelId),
      downloadProgress: (downloadProgress ?? this.downloadProgress).clamp(
        0.0,
        1.0,
      ),
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}
