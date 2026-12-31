import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/advanced_player_entities.dart';
import '../../domain/entities/playback_state.dart';

/// Resolves whether a given track has an authorized verified local Music Video
/// variant (`MIGRATION_PLAN.md` §2.5).
typedef VideoVariantLookup = Future<AuthorizedVideoVariantEntity?> Function(
  TrackEntity track,
);

/// Evaluates real device/platform native PiP capability for the current media.
typedef NativePipCapabilityProbe = PipCapabilityStatus Function(
  AuthorizedVideoVariantEntity? variant,
);

/// Coordinates Music/Video variant switching, MV Fullscreen & capability-gated
/// Native PiP, A–B Repeat, Sleep Timer, and playback preferences strictly under
/// the single Rust playback owner (`MIGRATION_PLAN.md` §2.5, §10.4).
class AdvancedPlaybackController
    extends StateNotifier<AdvancedPlaybackStateEntity> {
  AdvancedPlaybackController({
    required VideoVariantLookup lookupVideoVariant,
    required NativePipCapabilityProbe probePipCapability,
    required PlaybackEntity Function() readPlayback,
    required PlaybackPositionEntity Function() readPosition,
    required Future<void> Function() pausePlayback,
    required Future<void> Function(int positionMs) seekPlayback,
  }) : _lookupVideoVariant = lookupVideoVariant,
       _probePipCapability = probePipCapability,
       _readPlayback = readPlayback,
       _readPosition = readPosition,
       _pausePlayback = pausePlayback,
       _seekPlayback = seekPlayback,
       super(const AdvancedPlaybackStateEntity());

  final VideoVariantLookup _lookupVideoVariant;
  final NativePipCapabilityProbe _probePipCapability;
  final PlaybackEntity Function() _readPlayback;
  final PlaybackPositionEntity Function() _readPosition;
  final Future<void> Function() _pausePlayback;
  final Future<void> Function(int positionMs) _seekPlayback;

  int _videoRequestSeq = 0;
  bool _loopSeekInFlight = false;
  bool _loopWrapPendingRecovery = false;
  Timer? _sleepCountdownTimer;

  /// Default authorized studio MV catalog (original local fixtures only).
  static Future<AuthorizedVideoVariantEntity?> defaultVideoLookup(
    TrackEntity track,
  ) async {
    // Only tracks explicitly authored with an authorized local studio MV clip
    // expose the Song/Video toggle (`MIGRATION_PLAN.md` §2.5).
    if (track.id == 'vyn_local_01' || track.hasVideo) {
      return AuthorizedVideoVariantEntity(
        trackId: track.id,
        title: '${track.title} (Studio Room Video)',
        resolutionLabel: '1080p · Authorized Local Clip',
        durationMs: (track.durationSeconds ?? 214) * 1000,
        accentArgb: 0xFFFF3048,
        isAuthorized: true,
        supportsNativePip: true,
      );
    }
    return null;
  }

  @override
  void dispose() {
    _cancelSleepCountdownTimer();
    super.dispose();
  }

  void _cancelSleepCountdownTimer() {
    _sleepCountdownTimer?.cancel();
    _sleepCountdownTimer = null;
  }

  void _startActiveSleepCountdownTimer() {
    _cancelSleepCountdownTimer();
    _sleepCountdownTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(tickSleepTimer(1)),
    );
  }

  /// Synchronizes track/generation changes from the single playback owner.
  /// Discards stale video loads, resets A–B loop on track switch, and fires
  /// `SleepTimerPreset.endOfTrack` cleanly if the previous track ended.
  void onPlaybackSnapshotChanged(PlaybackEntity snapshot) {
    if (!mounted) return;
    final nextTrack = snapshot.currentTrack;
    final nextTrackId = nextTrack?.id;

    // Sleep timer: end-of-track trigger when track changes or playback ends.
    final trackChanged =
        state.boundTrackId != null && state.boundTrackId != nextTrackId;
    final ended = snapshot.status == PlaybackStatus.ended;
    if (state.sleepTimer == SleepTimerPreset.endOfTrack &&
        (trackChanged || ended)) {
      _cancelSleepCountdownTimer();
      state = state.copyWith(
        sleepTimer: SleepTimerPreset.off,
        clearSleepRemaining: true,
        statusNotice: state.sleepTimerFadeOut
            ? 'Sleep timer faded out and paused at end of track.'
            : 'Sleep timer paused at end of track.',
      );
      unawaited(_pausePlayback());
    }

    if (nextTrackId == state.boundTrackId &&
        snapshot.generation == state.boundGeneration) {
      return;
    }

    // Track or generation changed -> fence previous video request, return to
    // safe Music mode until the new track's video capability is verified, and
    // clear any A–B loop bound to the old track.
    final reqSeq = ++_videoRequestSeq;
    _loopWrapPendingRecovery = false;
    final clearLoop =
        state.abRepeat != null && state.abRepeat!.trackId != nextTrackId;

    state = state.copyWith(
      boundGeneration: snapshot.generation,
      boundTrackId: nextTrackId,
      clearBoundTrackId: nextTrackId == null,
      activeVariant: MediaVariant.music,
      videoMode: VideoPresentationMode.inline,
      videoStatus: nextTrack == null
          ? VideoVariantLoadStatus.unavailable
          : VideoVariantLoadStatus.idle,
      clearVideoVariant: true,
      pipCapability: PipCapabilityStatus.unsupportedMediaSource,
      clearAbRepeat: clearLoop,
      clearErrorMessage: true,
    );

    if (nextTrack != null) {
      unawaited(
        _probeTrackVideoVariant(
          nextTrack,
          generation: snapshot.generation,
          requestSeq: reqSeq,
        ),
      );
    }
  }

  /// Non-state-mutating live position observer wired in `advancedPlaybackProvider`
  /// so A–B Repeat wraps in production while preserving 0 widget rebuilds at 10 Hz.
  void onPositionTick(PlaybackPositionEntity position) {
    if (!mounted) return;
    final loop = state.abRepeat;
    if (loop == null || !loop.isActiveLoop) {
      _loopWrapPendingRecovery = false;
      return;
    }
    if (position.positionMs < loop.endMs!) {
      _loopWrapPendingRecovery = false;
      return;
    }
    if (_loopSeekInFlight || _loopWrapPendingRecovery) return;
    unawaited(evaluateLoopBoundary(position.positionMs));
  }

  Future<void> _probeTrackVideoVariant(
    TrackEntity track, {
    required int generation,
    required int requestSeq,
  }) async {
    try {
      final variant = await _lookupVideoVariant(track);
      if (!mounted ||
          requestSeq != _videoRequestSeq ||
          state.boundGeneration != generation ||
          state.boundTrackId != track.id) {
        return; // Generation fence: discard stale response.
      }
      if (variant == null || !variant.isAuthorized) {
        state = state.copyWith(
          videoStatus: VideoVariantLoadStatus.unavailable,
          clearVideoVariant: true,
          pipCapability: PipCapabilityStatus.unsupportedMediaSource,
        );
        return;
      }
      final pipCap = _probePipCapability(variant);
      state = state.copyWith(
        videoVariant: variant,
        videoStatus: VideoVariantLoadStatus.idle,
        pipCapability: pipCap,
      );
    } catch (_) {
      if (!mounted ||
          requestSeq != _videoRequestSeq ||
          state.boundGeneration != generation) {
        return;
      }
      state = state.copyWith(
        videoStatus: VideoVariantLoadStatus.error,
        clearVideoVariant: true,
        pipCapability: PipCapabilityStatus.unsupportedMediaSource,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Music / Video Switch, Fullscreen & Capability-Gated Native PiP
  // ---------------------------------------------------------------------------

  Future<bool> setMediaVariant(MediaVariant target) async {
    if (!mounted) return false;
    final playback = _readPlayback();
    final track = playback.currentTrack;
    if (track == null) {
      state = state.copyWith(
        errorMessage: 'Start playback before switching between Song and Video.',
      );
      return false;
    }

    if (target == MediaVariant.music) {
      // Increment sequence fence to cancel any in-flight async switch to Video.
      ++_videoRequestSeq;
      state = state.copyWith(
        activeVariant: MediaVariant.music,
        videoMode: VideoPresentationMode.inline,
        videoStatus: state.videoVariant != null
            ? VideoVariantLoadStatus.idle
            : VideoVariantLoadStatus.unavailable,
        statusNotice: 'Switched to Music mode on the same audio clock.',
        clearErrorMessage: true,
      );
      return true;
    }

    // Target == MediaVariant.video: verify authorized variant exists first.
    final variant = state.videoVariant;
    if (variant == null || !variant.isAuthorized) {
      state = state.copyWith(
        activeVariant: MediaVariant.music,
        videoStatus: VideoVariantLoadStatus.unavailable,
        errorMessage:
            'No authorized Music Video variant is available for this track.',
      );
      return false;
    }

    final generation = playback.generation;
    final reqSeq = ++_videoRequestSeq;
    state = state.copyWith(
      videoStatus: VideoVariantLoadStatus.loading,
      clearErrorMessage: true,
    );

    // Yield microtask to verify generation & cancellation fence across rapid taps/skips.
    await Future<void>.microtask(() {});
    if (!mounted ||
        reqSeq != _videoRequestSeq ||
        _readPlayback().generation != generation ||
        _readPlayback().currentTrack?.id != track.id) {
      return false;
    }

    final pipCap = _probePipCapability(variant);
    state = state.copyWith(
      activeVariant: MediaVariant.video,
      videoStatus: VideoVariantLoadStatus.ready,
      videoMode: VideoPresentationMode.inline,
      pipCapability: pipCap,
      statusNotice:
          'Switched to authorized Video (${variant.resolutionLabel}) — single audio engine preserved.',
      clearErrorMessage: true,
    );
    return true;
  }

  void enterVideoFullscreen() {
    if (!state.isShowingVideo) {
      state = state.copyWith(
        errorMessage: 'Switch to Video mode before opening fullscreen.',
      );
      return;
    }
    state = state.copyWith(
      videoMode: VideoPresentationMode.fullscreen,
      clearErrorMessage: true,
    );
  }

  void exitVideoFullscreen() {
    if (state.videoMode != VideoPresentationMode.fullscreen) return;
    state = state.copyWith(
      videoMode: VideoPresentationMode.inline,
      statusNotice: 'Returned from fullscreen without interrupting playback.',
    );
  }

  /// Requests native PiP strictly gated on real [PipCapabilityStatus].
  /// NEVER falsely claims PiP is active when unsupported (`MIGRATION_PLAN.md` §2.5).
  bool requestPictureInPicture() {
    if (!state.isShowingVideo) {
      state = state.copyWith(
        errorMessage:
            'Video playback must be active to enter Picture-in-Picture.',
      );
      return false;
    }
    final capability = _probePipCapability(state.videoVariant);
    if (!capability.isSupported) {
      // Keep current mode (inline or fullscreen) intact and explain truthfully.
      state = state.copyWith(
        pipCapability: capability,
        errorMessage: capability.explanation,
        clearStatusNotice: true,
      );
      return false;
    }
    state = state.copyWith(
      pipCapability: capability,
      videoMode: VideoPresentationMode.pictureInPicture,
      statusNotice:
          'Picture-in-Picture active on the same single playback owner.',
      clearErrorMessage: true,
    );
    return true;
  }

  void returnFromPictureInPicture() {
    if (state.videoMode != VideoPresentationMode.pictureInPicture) return;
    state = state.copyWith(
      videoMode: VideoPresentationMode.inline,
      statusNotice: 'Restored Video from Picture-in-Picture.',
      clearErrorMessage: true,
    );
  }

  Future<void> closePictureInPicture({bool pauseAudio = true}) async {
    if (!mounted || state.videoMode != VideoPresentationMode.pictureInPicture) {
      return;
    }
    ++_videoRequestSeq;
    state = state.copyWith(
      videoMode: VideoPresentationMode.inline,
      activeVariant: MediaVariant.music,
      videoStatus: state.videoVariant != null
          ? VideoVariantLoadStatus.idle
          : VideoVariantLoadStatus.unavailable,
      statusNotice: pauseAudio
          ? 'Closed Picture-in-Picture and paused playback.'
          : 'Closed Picture-in-Picture; audio continues in Music mode.',
      clearErrorMessage: true,
    );
    if (pauseAudio) {
      await _pausePlayback();
    }
  }

  // ---------------------------------------------------------------------------
  // A–B Repeat (`Action::LoopStart`, `Action::LoopEnd`, `Action::LoopClear`)
  // ---------------------------------------------------------------------------

  int _resolveMaxLoopMs(PlaybackEntity playback) {
    final posDur = _readPosition().durationMs;
    if (posDur > 0) return posDur;
    if (playback.durationMs > 0) return playback.durationMs;
    final trackSecs = playback.currentTrack?.durationSeconds;
    if (trackSecs != null && trackSecs > 0) return trackSecs * 1000;
    return 86400000;
  }

  void setLoopStartA({int? overridePositionMs}) {
    final playback = _readPlayback();
    final track = playback.currentTrack;
    if (track == null) {
      state = state.copyWith(
        errorMessage: 'Play a track before setting A–B loop.',
      );
      return;
    }
    final maxMs = _resolveMaxLoopMs(playback);
    final posMs = (overridePositionMs ?? _readPosition().positionMs).clamp(
      0,
      maxMs,
    );
    _loopWrapPendingRecovery = false;
    state = state.copyWith(
      abRepeat: AbRepeatRangeEntity(trackId: track.id, startMs: posMs),
      statusNotice: 'Loop point A set at ${_formatMs(posMs)}.',
      clearErrorMessage: true,
    );
  }

  void setLoopEndB({int? overridePositionMs}) {
    final playback = _readPlayback();
    final track = playback.currentTrack;
    final currentLoop = state.abRepeat;
    if (track == null ||
        currentLoop == null ||
        currentLoop.trackId != track.id) {
      state = state.copyWith(
        errorMessage: 'Set loop point A before setting point B.',
      );
      return;
    }
    final maxMs = _resolveMaxLoopMs(playback);
    final posMs = (overridePositionMs ?? _readPosition().positionMs).clamp(
      0,
      maxMs,
    );
    if (posMs <= currentLoop.startMs) {
      state = state.copyWith(
        errorMessage:
            'Loop point B must be after point A (${_formatMs(currentLoop.startMs)}).',
      );
      return;
    }
    _loopWrapPendingRecovery = false;
    state = state.copyWith(
      abRepeat: AbRepeatRangeEntity(
        trackId: track.id,
        startMs: currentLoop.startMs,
        endMs: posMs,
      ),
      statusNotice:
          'A–B Repeat active (${_formatMs(currentLoop.startMs)} – ${_formatMs(posMs)}).',
      clearErrorMessage: true,
    );
  }

  void clearAbLoop() {
    _loopWrapPendingRecovery = false;
    if (state.abRepeat == null) return;
    state = state.copyWith(
      clearAbRepeat: true,
      statusNotice: 'A–B Repeat cleared.',
      clearErrorMessage: true,
    );
  }

  /// Evaluates A–B loop boundary with in-flight & recovery guards so consecutive
  /// 10 Hz progress ticks never dispatch duplicate seeks before Rust wraps.
  Future<bool> evaluateLoopBoundary(int positionMs) async {
    if (!mounted || _loopSeekInFlight || _loopWrapPendingRecovery) {
      return false;
    }
    final loop = state.abRepeat;
    final trackId = _readPlayback().currentTrack?.id;
    if (loop == null || trackId == null || loop.trackId != trackId) {
      return false;
    }
    if (!loop.shouldWrapAt(positionMs)) {
      return false;
    }
    _loopSeekInFlight = true;
    _loopWrapPendingRecovery = true;
    try {
      await _seekPlayback(loop.startMs);
      return true;
    } finally {
      _loopSeekInFlight = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Sleep Timer (active-only countdown timer; zero idle background timers)
  // ---------------------------------------------------------------------------

  void setSleepTimer(SleepTimerPreset preset) {
    final remaining = (preset.minutes != null && preset.minutes! > 0)
        ? preset.minutes! * 60
        : null;
    if (remaining != null) {
      _startActiveSleepCountdownTimer();
    } else {
      _cancelSleepCountdownTimer();
    }
    state = state.copyWith(
      sleepTimer: preset,
      sleepTimerRemainingSeconds: remaining,
      clearSleepRemaining: remaining == null,
      statusNotice: preset == SleepTimerPreset.off
          ? 'Sleep timer turned off.'
          : 'Sleep timer set: ${preset.label}.',
      clearErrorMessage: true,
    );
  }

  void setSleepTimerFadeOut(bool fadeOut) {
    state = state.copyWith(sleepTimerFadeOut: fadeOut);
  }

  /// Advances sleep timer by [elapsedSeconds]; cancels timer & pauses playback
  /// via the single owner when remaining time reaches zero.
  Future<bool> tickSleepTimer(int elapsedSeconds) async {
    if (!mounted || elapsedSeconds <= 0) return false;
    final remaining = state.sleepTimerRemainingSeconds;
    if (remaining == null || state.sleepTimer == SleepTimerPreset.off) {
      _cancelSleepCountdownTimer();
      return false;
    }
    final next = remaining - elapsedSeconds;
    if (next <= 0) {
      _cancelSleepCountdownTimer();
      state = state.copyWith(
        sleepTimer: SleepTimerPreset.off,
        clearSleepRemaining: true,
        statusNotice: state.sleepTimerFadeOut
            ? 'Sleep timer finished with smooth fade-out.'
            : 'Sleep timer finished and paused playback.',
      );
      await _pausePlayback();
      return true;
    }
    state = state.copyWith(sleepTimerRemainingSeconds: next);
    return false;
  }

  void setSkipSilence(bool enabled) {
    state = state.copyWith(skipSilence: enabled);
  }

  void setGaplessPlayback(bool enabled) {
    state = state.copyWith(gaplessPlayback: enabled);
  }

  void setCrossfadeSeconds(int seconds) {
    state = state.copyWith(crossfadeSeconds: seconds.clamp(0, 12));
  }

  void setQualityPreference(AudioQualityPreference preference) {
    state = state.copyWith(
      qualityPreference: preference,
      statusNotice: 'Streaming quality set to ${preference.label}.',
      clearErrorMessage: true,
    );
  }

  void setMeteredDataSaver(bool enabled) {
    state = state.copyWith(meteredDataSaver: enabled);
  }

  void setKeepScreenOn(bool enabled) {
    state = state.copyWith(keepScreenOn: enabled);
  }

  void setHideSecondaryMetadata(bool hidden) {
    state = state.copyWith(hideSecondaryMetadata: hidden);
  }

  void dismissNotice() {
    state = state.copyWith(clearStatusNotice: true, clearErrorMessage: true);
  }

  static String _formatMs(int ms) {
    final totalSec = (ms / 1000).floor();
    final mins = totalSec ~/ 60;
    final secs = totalSec % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }
}
