import 'vyn_icon_data.dart';
import 'vyn_icon_id.dart';
import 'vyn_icon_paths_library.dart';
import 'vyn_icon_paths_playback.dart';
import 'vyn_icon_paths_settings.dart';

/// Lazily caches every first-party `(VynIconId, VynIconVariant)` vector geometry
/// on Vyn's canonical 24×24 optical grid (at most `65 × 3 = 195` immutable entries).
abstract final class VynIconRegistry {
  static final Map<(VynIconId, VynIconVariant), VynIconGeometry> _cache = {};

  /// Resolves the cached [VynIconGeometry] for [id] and [variant].
  static VynIconGeometry resolve(
    VynIconId id, {
    VynIconVariant variant = VynIconVariant.outline,
  }) {
    final key = (id, variant);
    return _cache.putIfAbsent(key, () => _buildExhaustive(id, variant));
  }

  /// Clears cached paths (intended for deterministic unit tests only).
  static void clearCacheForTesting() => _cache.clear();

  static VynIconGeometry _buildExhaustive(
    VynIconId id,
    VynIconVariant variant,
  ) {
    final geometry = switch (id) {
      VynIconId.house ||
      VynIconId.compass ||
      VynIconId.library ||
      VynIconId.search ||
      VynIconId.chevronLeft ||
      VynIconId.chevronRight ||
      VynIconId.chevronUp ||
      VynIconId.chevronDown ||
      VynIconId.play ||
      VynIconId.pause ||
      VynIconId.skipBack ||
      VynIconId.skipForward ||
      VynIconId.shuffle ||
      VynIconId.repeat ||
      VynIconId.repeat1 ||
      VynIconId.volume2 ||
      VynIconId.volume1 ||
      VynIconId.volumeX ||
      VynIconId.heart ||
      VynIconId.thumbsDown ||
      VynIconId.listMusic ||
      VynIconId.listPlus ||
      VynIconId.listMinus ||
      VynIconId.micVocal ||
      VynIconId.radio ||
      VynIconId.pin ||
      VynIconId.pinOff ||
      VynIconId.pictureInPicture ||
      VynIconId.maximize2 =>
        buildPlaybackAndNavGeometry(id, variant),
      VynIconId.monitorSpeaker ||
      VynIconId.airplay ||
      VynIconId.cast ||
      VynIconId.x ||
      VynIconId.history ||
      VynIconId.trash2 ||
      VynIconId.ellipsisVertical ||
      VynIconId.listChecks ||
      VynIconId.disc3 ||
      VynIconId.user ||
      VynIconId.settings ||
      VynIconId.logOut ||
      VynIconId.music ||
      VynIconId.sparkles ||
      VynIconId.check ||
      VynIconId.circleUser ||
      VynIconId.expand ||
      VynIconId.shrink ||
      VynIconId.upload ||
      VynIconId.users ||
      VynIconId.copy ||
      VynIconId.link ||
      VynIconId.crown ||
      VynIconId.headphones ||
      VynIconId.download ||
      VynIconId.folderOpen =>
        buildLibraryAndDeviceGeometry(id, variant),
      VynIconId.settingsSliders ||
      VynIconId.settingsClapperboard ||
      VynIconId.settingsShield ||
      VynIconId.settingsPalette ||
      VynIconId.settingsPaintbrush ||
      VynIconId.settingsImage ||
      VynIconId.settingsGamepad ||
      VynIconId.settingsKeyboard ||
      VynIconId.settingsWrench ||
      VynIconId.settingsInfo =>
        buildSettingsGeometry(id, variant),
    };

    assert(geometry != null && !geometry.isEmpty, 'Missing geometry for $id');
    return geometry!;
  }
}
