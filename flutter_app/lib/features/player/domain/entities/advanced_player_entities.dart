/// Pure-Dart advanced player entities for Phase 10 (`MIGRATION_PLAN.md` §2.5,
/// §9, §10.2, §10.4, §12 Phase 10; `FEATURE_PARITY.md` Video/PiP & Player rows).
///
/// Zero `package:flutter/` or Riverpod imports. Strictly enforces:
/// - Music/Video switch ONLY when an authorized verified video variant exists.
/// - Capability-gated native PiP (never falsely claims PiP when unsupported).
/// - Single playback owner & generation fence across Music/Video/Fullscreen/PiP.
/// - Honest audio quality & format disclosure (never fabricates bitrate/lossless).
library;

import 'playback_state.dart';

/// Platform & source capability gate for native Picture-in-Picture
/// (`MIGRATION_PLAN.md` §2.5: "không giả báo đã có PiP").
enum PipCapabilityStatus {
  supported,
  unsupportedPlatformOrHardware,
  unsupportedMediaSource,
  disabledByPolicy;

  bool get isSupported => this == PipCapabilityStatus.supported;

  String get explanation => switch (this) {
    PipCapabilityStatus.supported => 'Native Picture-in-Picture ready.',
    PipCapabilityStatus.unsupportedPlatformOrHardware =>
      'Native PiP is unavailable on this device or OS version; staying in standard player.',
    PipCapabilityStatus.unsupportedMediaSource =>
      'This track does not provide an authorized PiP-capable video layer.',
    PipCapabilityStatus.disabledByPolicy =>
      'Picture-in-Picture is disabled in system settings.',
  };
}

/// Lifecycle state of the verified Music Video variant under the single owner.
enum VideoVariantLoadStatus {
  unavailable,
  idle,
  loading,
  ready,
  error,
}

/// Verified authorized Music Video surface descriptor for a single track.
class AuthorizedVideoVariantEntity {
  const AuthorizedVideoVariantEntity({
    required this.trackId,
    required this.title,
    required this.resolutionLabel,
    required this.durationMs,
    required this.accentArgb,
    this.isAuthorized = true,
    this.supportsNativePip = false,
  });

  final String trackId;
  final String title;
  final String resolutionLabel;
  final int durationMs;
  final int accentArgb;
  final bool isAuthorized;
  final bool supportsNativePip;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthorizedVideoVariantEntity &&
          other.trackId == trackId &&
          other.title == title &&
          other.resolutionLabel == resolutionLabel &&
          other.durationMs == durationMs &&
          other.accentArgb == accentArgb &&
          other.isAuthorized == isAuthorized &&
          other.supportsNativePip == supportsNativePip;

  @override
  int get hashCode => Object.hash(
    trackId,
    title,
    resolutionLabel,
    durationMs,
    accentArgb,
    isAuthorized,
    supportsNativePip,
  );
}

/// Active MV presentation mode under the single playback owner.
enum VideoPresentationMode {
  inline,
  fullscreen,
  pictureInPicture,
}

/// Sleep timer options (`MIGRATION_PLAN.md` §10.4).
enum SleepTimerPreset {
  off('Off', null),
  minutes15('15 min', 15),
  minutes30('30 min', 30),
  minutes45('45 min', 45),
  endOfTrack('End of track', -1);

  const SleepTimerPreset(this.label, this.minutes);

  final String label;

  /// `null` = off, `-1` = stop at end of current track, `> 0` = minutes.
  final int? minutes;
}

/// Honest user-facing streaming quality preference (never fabricates bitrate).
enum AudioQualityPreference {
  auto('Auto', 'Adapts to current network path'),
  dataSaver('Data saver', 'Lower bandwidth on metered connections'),
  standard('Standard', 'Balanced quality for everyday listening'),
  high('High', 'Highest authorized source available');

  const AudioQualityPreference(this.label, this.description);

  final String label;
  final String description;
}

/// Pure-Dart state for A–B Repeat loop (`Action::LoopStart`, `LoopEnd`, `LoopClear`).
class AbRepeatRangeEntity {
  const AbRepeatRangeEntity({
    required this.trackId,
    required this.startMs,
    this.endMs,
  });

  final String trackId;
  final int startMs;
  final int? endMs;

  bool get isActiveLoop => endMs != null && endMs! > startMs;

  /// Evaluates whether [positionMs] has reached/passed B and should wrap to A.
  bool shouldWrapAt(int positionMs) => isActiveLoop && positionMs >= endMs!;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AbRepeatRangeEntity &&
          other.trackId == trackId &&
          other.startMs == startMs &&
          other.endMs == endMs;

  @override
  int get hashCode => Object.hash(trackId, startMs, endMs);
}

/// Immutable advanced playback controls snapshot.
class AdvancedPlaybackStateEntity {
  const AdvancedPlaybackStateEntity({
    this.activeVariant = MediaVariant.music,
    this.videoStatus = VideoVariantLoadStatus.unavailable,
    this.videoVariant,
    this.videoMode = VideoPresentationMode.inline,
    this.pipCapability = PipCapabilityStatus.unsupportedPlatformOrHardware,
    this.boundGeneration = 0,
    this.boundTrackId,
    this.abRepeat,
    this.sleepTimer = SleepTimerPreset.off,
    this.sleepTimerFadeOut = true,
    this.sleepTimerRemainingSeconds,
    this.skipSilence = false,
    this.gaplessPlayback = true,
    this.crossfadeSeconds = 0,
    this.qualityPreference = AudioQualityPreference.auto,
    this.meteredDataSaver = false,
    this.keepScreenOn = false,
    this.hideSecondaryMetadata = false,
    this.statusNotice,
    this.errorMessage,
  });

  final MediaVariant activeVariant;
  final VideoVariantLoadStatus videoStatus;
  final AuthorizedVideoVariantEntity? videoVariant;
  final VideoPresentationMode videoMode;
  final PipCapabilityStatus pipCapability;

  /// Playback owner generation fence so late video resolves for previous tracks
  /// are discarded deterministically (`MIGRATION_PLAN.md` §2.5).
  final int boundGeneration;
  final String? boundTrackId;

  final AbRepeatRangeEntity? abRepeat;
  final SleepTimerPreset sleepTimer;
  final bool sleepTimerFadeOut;
  final int? sleepTimerRemainingSeconds;

  final bool skipSilence;
  final bool gaplessPlayback;
  final int crossfadeSeconds;
  final AudioQualityPreference qualityPreference;
  final bool meteredDataSaver;

  /// Keep the screen awake during playback (`SettingsTab::Playback`).
  final bool keepScreenOn;

  /// Optional Now Playing clutter reduction (`MIGRATION_PLAN.md` §10.2).
  final bool hideSecondaryMetadata;

  final String? statusNotice;
  final String? errorMessage;

  bool get canSwitchToVideo =>
      videoVariant != null &&
      videoVariant!.isAuthorized &&
      videoStatus != VideoVariantLoadStatus.unavailable;

  bool get isShowingVideo =>
      activeVariant == MediaVariant.video &&
      videoStatus == VideoVariantLoadStatus.ready;

  bool get isInFullscreen =>
      isShowingVideo && videoMode == VideoPresentationMode.fullscreen;

  bool get isInPip =>
      isShowingVideo &&
      videoMode == VideoPresentationMode.pictureInPicture &&
      pipCapability.isSupported;

  AdvancedPlaybackStateEntity copyWith({
    MediaVariant? activeVariant,
    VideoVariantLoadStatus? videoStatus,
    AuthorizedVideoVariantEntity? videoVariant,
    bool clearVideoVariant = false,
    VideoPresentationMode? videoMode,
    PipCapabilityStatus? pipCapability,
    int? boundGeneration,
    String? boundTrackId,
    bool clearBoundTrackId = false,
    AbRepeatRangeEntity? abRepeat,
    bool clearAbRepeat = false,
    SleepTimerPreset? sleepTimer,
    bool? sleepTimerFadeOut,
    int? sleepTimerRemainingSeconds,
    bool clearSleepRemaining = false,
    bool? skipSilence,
    bool? gaplessPlayback,
    int? crossfadeSeconds,
    AudioQualityPreference? qualityPreference,
    bool? meteredDataSaver,
    bool? keepScreenOn,
    bool? hideSecondaryMetadata,
    String? statusNotice,
    bool clearStatusNotice = false,
    String? errorMessage,
    bool clearErrorMessage = false,
  }) {
    return AdvancedPlaybackStateEntity(
      activeVariant: activeVariant ?? this.activeVariant,
      videoStatus: videoStatus ?? this.videoStatus,
      videoVariant: clearVideoVariant
          ? null
          : (videoVariant ?? this.videoVariant),
      videoMode: videoMode ?? this.videoMode,
      pipCapability: pipCapability ?? this.pipCapability,
      boundGeneration: boundGeneration ?? this.boundGeneration,
      boundTrackId: clearBoundTrackId
          ? null
          : (boundTrackId ?? this.boundTrackId),
      abRepeat: clearAbRepeat ? null : (abRepeat ?? this.abRepeat),
      sleepTimer: sleepTimer ?? this.sleepTimer,
      sleepTimerFadeOut: sleepTimerFadeOut ?? this.sleepTimerFadeOut,
      sleepTimerRemainingSeconds: clearSleepRemaining
          ? null
          : (sleepTimerRemainingSeconds ?? this.sleepTimerRemainingSeconds),
      skipSilence: skipSilence ?? this.skipSilence,
      gaplessPlayback: gaplessPlayback ?? this.gaplessPlayback,
      crossfadeSeconds: (crossfadeSeconds ?? this.crossfadeSeconds).clamp(
        0,
        12,
      ),
      qualityPreference: qualityPreference ?? this.qualityPreference,
      meteredDataSaver: meteredDataSaver ?? this.meteredDataSaver,
      keepScreenOn: keepScreenOn ?? this.keepScreenOn,
      hideSecondaryMetadata:
          hideSecondaryMetadata ?? this.hideSecondaryMetadata,
      statusNotice: clearStatusNotice
          ? null
          : (statusNotice ?? this.statusNotice),
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AdvancedPlaybackStateEntity &&
          other.activeVariant == activeVariant &&
          other.videoStatus == videoStatus &&
          other.videoVariant == videoVariant &&
          other.videoMode == videoMode &&
          other.pipCapability == pipCapability &&
          other.boundGeneration == boundGeneration &&
          other.boundTrackId == boundTrackId &&
          other.abRepeat == abRepeat &&
          other.sleepTimer == sleepTimer &&
          other.sleepTimerFadeOut == sleepTimerFadeOut &&
          other.sleepTimerRemainingSeconds == sleepTimerRemainingSeconds &&
          other.skipSilence == skipSilence &&
          other.gaplessPlayback == gaplessPlayback &&
          other.crossfadeSeconds == crossfadeSeconds &&
          other.qualityPreference == qualityPreference &&
          other.meteredDataSaver == meteredDataSaver &&
          other.keepScreenOn == keepScreenOn &&
          other.hideSecondaryMetadata == hideSecondaryMetadata &&
          other.statusNotice == statusNotice &&
          other.errorMessage == errorMessage;

  @override
  int get hashCode => Object.hashAll([
    activeVariant,
    videoStatus,
    videoVariant,
    videoMode,
    pipCapability,
    boundGeneration,
    boundTrackId,
    abRepeat,
    sleepTimer,
    sleepTimerFadeOut,
    sleepTimerRemainingSeconds,
    skipSilence,
    gaplessPlayback,
    crossfadeSeconds,
    qualityPreference,
    meteredDataSaver,
    keepScreenOn,
    hideSecondaryMetadata,
    statusNotice,
    errorMessage,
  ]);
}
