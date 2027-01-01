import 'dart:async' show scheduleMicrotask;
import 'dart:ui' show Brightness;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers/core_providers.dart';
import '../../../../design_system/design_system.dart';
import '../../../library/presentation/providers/library_providers.dart';
import '../../../player/domain/entities/advanced_player_entities.dart';
import '../../../player/presentation/providers/advanced_player_providers.dart';
import '../../data/repositories/local_settings_repository.dart';
import '../../data/services/app_icon_platform_bridge.dart';
import '../../data/services/settings_disk_store.dart';
import '../../domain/entities/settings_appearance.dart';
import '../../domain/entities/settings_preferences.dart';
import '../../domain/repositories/settings_repository.dart';
import '../../domain/services/settings_updates.dart';
import '../controllers/settings_controller.dart';
import '../controllers/theme_library.dart';

/// On-device persistence seam. Tests override this with an in-memory or fake
/// file store; the default keeps settings for the process lifetime.
final settingsDiskStoreProvider = Provider<SettingsDiskStore>(
  (ref) => InMemorySettingsDiskStore(),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => LocalSettingsRepository(
    diskStore: ref.watch(settingsDiskStoreProvider),
  ),
);

/// Hydrates the initial snapshot from the repository (disk-backed when a
/// file store is injected); falls back to the honest default snapshot.
final settingsInitialSnapshotProvider = Provider<SettingsSnapshotEntity>(
  (ref) {
    final repo = ref.watch(settingsRepositoryProvider);
    if (repo is LocalSettingsRepository) return repo.loadSnapshotSync();
    return LocalSettingsRepository.buildDefaultSnapshot();
  },
);

/// Defaults to `unconfigured`: no OAuth client ships in this build. Tests or a
/// future real OAuth integration override it.
final accountOAuthEntitlementProvider = Provider<AccountAuthEntitlement>(
  (ref) => AccountAuthEntitlement.unconfigured,
);

/// Native launcher icon bridge (`vyn/app_icon` MethodChannel). Tests override
/// this provider with a fake implementation.
final appIconPlatformBridgeProvider = Provider<AppIconPlatformBridge>(
  (ref) => const MethodChannelAppIconBridge(),
);

/// Installed distribution/ABI/OS environment for honest update policy checks.
final updateEnvironmentProvider = Provider<DeviceUpdateEnvironment>(
  (ref) => const DeviceUpdateEnvironment(),
);

/// Latest release candidate from an authorized update feed (`null` when no
/// external update endpoint is configured in this build).
final updateCandidateProvider = Provider<ReleaseCandidateEntity?>(
  (ref) => null,
);

VynFontFamily? _vynFont(SettingsFontChoice? choice) => switch (choice) {
  null => null,
  SettingsFontChoice.inter => VynFontFamily.inter,
  SettingsFontChoice.dmSans => VynFontFamily.dmSans,
  SettingsFontChoice.figtree => VynFontFamily.figtree,
  SettingsFontChoice.googleSansFlex => VynFontFamily.googleSansFlex,
  SettingsFontChoice.instrumentSans => VynFontFamily.instrumentSans,
};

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
        applyAppearance: (appearance, customPresets) {
          ref
              .read(themePreferencesProvider.notifier)
              .applyAppearance(
                presetId: appearance.selectedThemePresetId,
                brightnessOverride:
                    appearance.brightnessMode == SettingsBrightnessMode.light
                    ? Brightness.light
                    : Brightness.dark,
                fontOverride: _vynFont(appearance.fontOverride),
                reducedTransparency: appearance.reducedTransparency,
                highContrast: appearance.highContrast,
                reduceMotion: appearance.reduceMotion,
                animationSpeed: appearance.animationSpeed,
                appFontScale: appearance.appFontScale,
                customPresets: customPresets,
              );
        },
        applyAppIcon: (option) =>
            ref.read(appIconPlatformBridgeProvider).apply(option),
        signInWithCookie: (cookie) =>
            ref.read(coreGatewayProvider).signInWithCookie(cookie),
        signOutCore: () => ref.read(coreGatewayProvider).signOutAccount(),
      );
      final initialSnapshot = ref.watch(settingsInitialSnapshotProvider);
      final controller = SettingsController(
        repository: ref.watch(settingsRepositoryProvider),
        initialSnapshot: initialSnapshot,
        entitlement: ref.watch(accountOAuthEntitlementProvider),
        effects: effects,
      );
      // Persisted appearance is the source of truth at first load: sync it
      // into the live design-system theme once per controller build. Deferred
      // to a microtask because Riverpod forbids mutating another provider
      // during initialization.
      scheduleMicrotask(() {
        effects.applyAppearance(
          initialSnapshot.appearance,
          ThemeLibrary.customPresets(
            initialSnapshot.appearance.customThemeJson,
          ),
        );
      });
      return controller;
    });


