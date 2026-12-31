import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/presentation/providers/library_providers.dart';
import '../../../player/domain/entities/advanced_player_entities.dart';
import '../../../player/presentation/providers/advanced_player_providers.dart';
import '../../data/repositories/local_settings_repository.dart';
import '../../domain/entities/settings_preferences.dart';
import '../../domain/repositories/settings_repository.dart';
import '../controllers/settings_controller.dart';

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => LocalSettingsRepository(),
);

final settingsInitialSnapshotProvider = Provider<SettingsSnapshotEntity>(
  (ref) => LocalSettingsRepository.buildDefaultSnapshot(),
);

/// Defaults to `unconfigured`: no OAuth client ships in this build. Tests or a
/// future real OAuth integration override it.
final accountOAuthEntitlementProvider = Provider<AccountAuthEntitlement>(
  (ref) => AccountAuthEntitlement.unconfigured,
);

final settingsControllerProvider =
    StateNotifierProvider<SettingsController, SettingsUiState>((ref) {
      final effects = SettingsEffects(
        syncLibraryIdentity: (identity) => ref
            .read(libraryControllerProvider.notifier)
            .syncAccountIdentity(identity),
        applyPlayback: (p) {
          final adv = ref.read(advancedPlaybackProvider.notifier);
          adv.setSkipSilence(p.skipSilence);
          adv.setGaplessPlayback(p.gaplessPlayback);
          adv.setCrossfadeSeconds(p.crossfadeSeconds);
          adv.setMeteredDataSaver(p.dataSaverEnabled);
          adv.setKeepScreenOn(p.keepScreenOn);
          adv.setQualityPreference(switch (p.meteredQuality) {
            MeteredQualityPolicy.auto => AudioQualityPreference.auto,
            MeteredQualityPolicy.dataSaver => AudioQualityPreference.dataSaver,
            MeteredQualityPolicy.standard => AudioQualityPreference.standard,
            MeteredQualityPolicy.high => AudioQualityPreference.high,
          });
        },
        applyNowPlayingAppearance: (prefs) => ref
            .read(advancedPlaybackProvider.notifier)
            .setHideSecondaryMetadata(prefs.hideSecondaryMetadata),
      );
      return SettingsController(
        repository: ref.watch(settingsRepositoryProvider),
        initialSnapshot: ref.watch(settingsInitialSnapshotProvider),
        entitlement: ref.watch(accountOAuthEntitlementProvider),
        effects: effects,
      );
    });
