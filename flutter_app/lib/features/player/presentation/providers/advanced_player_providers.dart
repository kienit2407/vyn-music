import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../domain/entities/advanced_player_entities.dart';
import '../../domain/entities/playback_state.dart';
import '../controllers/advanced_playback_controller.dart';

/// Overridable lookup for authorized local studio Music Video variants.
final videoVariantLookupProvider = Provider<VideoVariantLookup>(
  (ref) => AdvancedPlaybackController.defaultVideoLookup,
);

/// Overridable platform native PiP capability probe (`MIGRATION_PLAN.md` §2.5).
///
/// Defaults strictly and honestly to [PipCapabilityStatus.unsupportedPlatformOrHardware]
/// until a real native Android (`supportsPictureInPicture` + Activity channel) or
/// iOS (`AVPictureInPictureController` host) integration confirms hardware & OS
/// support. Never falsely claims PiP is available based on `TargetPlatform` alone.
final nativePipCapabilityProbeProvider = Provider<NativePipCapabilityProbe>(
  (ref) => (AuthorizedVideoVariantEntity? variant) {
    if (variant == null ||
        !variant.isAuthorized ||
        !variant.supportsNativePip) {
      return PipCapabilityStatus.unsupportedMediaSource;
    }
    return PipCapabilityStatus.unsupportedPlatformOrHardware;
  },
);

/// App-lifetime coordinator for Phase 10 Video/PiP, A–B Repeat, Sleep Timer,
/// and playback preferences bound to the single Rust playback owner.
final advancedPlaybackProvider =
    StateNotifierProvider<AdvancedPlaybackController, AdvancedPlaybackStateEntity>(
      (ref) {
        final controller = AdvancedPlaybackController(
          lookupVideoVariant: ref.watch(videoVariantLookupProvider),
          probePipCapability: ref.watch(nativePipCapabilityProbeProvider),
          readPlayback: () => ref.read(playbackProvider),
          readPosition: () => ref.read(playbackPositionProvider),
          pausePlayback: () async {
            await ref.read(pauseUseCaseProvider).call();
          },
          seekPlayback: (posMs) async {
            await ref.read(seekTrackUseCaseProvider).call(posMs);
          },
        );

        ref.listen<PlaybackEntity>(
          playbackProvider,
          (_, next) => controller.onPlaybackSnapshotChanged(next),
          fireImmediately: true,
        );

        // Non-state-mutating live position hook so A–B Repeat wraps in production
        // without causing any widget rebuilds under 10 Hz ticks.
        ref.listen<PlaybackPositionEntity>(
          playbackPositionProvider,
          (_, pos) => controller.onPositionTick(pos),
        );

        return controller;
      },
    );
