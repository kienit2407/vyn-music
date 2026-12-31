/// Pure-Dart appearance and launcher app-icon settings for Phase 11 [47].
///
/// Zero `package:flutter/` imports. Maps losslessly to design-system
/// `VynThemePreferences` and the native Android/iOS launcher icon hosts.
library;

/// Brightness override chosen by the user (defaults to dark).
enum SettingsBrightnessMode {
  dark,
  light;

  String get label => switch (this) {
    SettingsBrightnessMode.dark => 'Dark',
    SettingsBrightnessMode.light => 'Light',
  };
}

/// The five original bundled Vyn typeface choices (`MIGRATION_PLAN.md` §5.1).
enum SettingsFontChoice {
  inter('Inter'),
  dmSans('DM Sans'),
  figtree('Figtree'),
  googleSansFlex('Google Sans Flex'),
  instrumentSans('Instrument Sans');

  const SettingsFontChoice(this.displayName);

  final String displayName;
}

/// Pure-Dart appearance preferences persisted in [SettingsSnapshotEntity].
class AppearanceSettingsEntity {
  const AppearanceSettingsEntity({
    this.selectedThemePresetId = defaultThemePresetId,
    this.fontOverride,
    this.brightnessMode = SettingsBrightnessMode.dark,
    this.reducedTransparency = false,
    this.highContrast = false,
    this.reduceMotion = false,
    this.animationSpeed = 1.0,
    this.appFontScale = 1.0,
    this.customThemeJson = const [],
  });

  static const String defaultThemePresetId = 'ytm-rs';
  static const double minAnimationSpeed = 0.0;
  static const double maxAnimationSpeed = 2.0;
  static const double minAppFontScale = 0.85;
  static const double maxAppFontScale = 1.5;

  final String selectedThemePresetId;

  /// `null` follows the active theme preset's `app.font`.
  final SettingsFontChoice? fontOverride;
  final SettingsBrightnessMode brightnessMode;
  final bool reducedTransparency;
  final bool highContrast;
  final bool reduceMotion;
  final double animationSpeed;
  final double appFontScale;

  /// Losslessly stored custom theme JSON payloads (canonical JSON strings).
  final List<String> customThemeJson;

  bool isCustomPreset(String id) {
    if (id.trim().isEmpty) return false;
    for (final raw in customThemeJson) {
      if (_peekId(raw) == id) return true;
    }
    return false;
  }

  AppearanceSettingsEntity copyWith({
    String? selectedThemePresetId,
    SettingsFontChoice? fontOverride,
    bool clearFontOverride = false,
    SettingsBrightnessMode? brightnessMode,
    bool? reducedTransparency,
    bool? highContrast,
    bool? reduceMotion,
    double? animationSpeed,
    double? appFontScale,
    List<String>? customThemeJson,
  }) {
    final speed = animationSpeed ?? this.animationSpeed;
    final scale = appFontScale ?? this.appFontScale;
    return AppearanceSettingsEntity(
      selectedThemePresetId:
          selectedThemePresetId ?? this.selectedThemePresetId,
      fontOverride: clearFontOverride
          ? null
          : (fontOverride ?? this.fontOverride),
      brightnessMode: brightnessMode ?? this.brightnessMode,
      reducedTransparency: reducedTransparency ?? this.reducedTransparency,
      highContrast: highContrast ?? this.highContrast,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      animationSpeed: speed.isFinite
          ? speed.clamp(minAnimationSpeed, maxAnimationSpeed)
          : 1.0,
      appFontScale: scale.isFinite
          ? scale.clamp(minAppFontScale, maxAppFontScale)
          : 1.0,
      customThemeJson: customThemeJson != null
          ? List<String>.unmodifiable(customThemeJson)
          : this.customThemeJson,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppearanceSettingsEntity &&
          other.selectedThemePresetId == selectedThemePresetId &&
          other.fontOverride == fontOverride &&
          other.brightnessMode == brightnessMode &&
          other.reducedTransparency == reducedTransparency &&
          other.highContrast == highContrast &&
          other.reduceMotion == reduceMotion &&
          other.animationSpeed == animationSpeed &&
          other.appFontScale == appFontScale &&
          _listEquals(other.customThemeJson, customThemeJson);

  @override
  int get hashCode => Object.hash(
    selectedThemePresetId,
    fontOverride,
    brightnessMode,
    reducedTransparency,
    highContrast,
    reduceMotion,
    animationSpeed,
    appFontScale,
    Object.hashAll(customThemeJson),
  );

  static String? _peekId(String raw) {
    final match = RegExp(r'"id"\s*:\s*"([^"]+)"').firstMatch(raw);
    return match?.group(1);
  }
}

/// Result of attempting to change the active launcher icon on the host OS.
enum AppIconApplyStatus {
  applied,
  alreadyApplied,

  /// The platform host (or device) does not support alternate launcher icons.
  unsupported,

  /// The OS rejected the change; the previous icon remains active.
  failed,
}

/// One canonical Vyn launcher icon identity matching `mobile/src/mobile_icon.rs`.
class AppIconOptionEntity {
  const AppIconOptionEntity({
    required this.id,
    required this.displayName,
    required this.assetPath,
  });

  /// Stable saved ID (`vyn`, `classic`, ... `retro_meter`).
  final String id;
  final String displayName;

  /// Bundled 128px preview asset (also the source for native icon resources).
  final String assetPath;

  /// Android launcher alias component suffix (`.Launcher_<id>`).
  String get androidAlias => '.Launcher_$id';

  /// iOS `setAlternateIconName` key, or `null` for the primary icon (`vyn`).
  String? get iosAlternateName => id == AppIconCatalog.primaryId ? null : id;

  bool get isPrimary => id == AppIconCatalog.primaryId;
}

/// Canonical 14-entry launcher icon catalog:
/// primary `vyn` + 10 desktop variants + 3 retro variants.
///
/// Android declares 14 `.Launcher_<id>` activity aliases; iOS declares 13
/// alternate icons plus the primary icon.
abstract final class AppIconCatalog {
  static const String primaryId = 'vyn';
  static const String primaryAndroidAlias = '.Launcher_vyn';

  static const List<AppIconOptionEntity> all = [
    AppIconOptionEntity(
      id: 'vyn',
      displayName: 'Vyn',
      assetPath: 'assets/app_icons/vyn.png',
    ),
    AppIconOptionEntity(
      id: 'classic',
      displayName: 'Classic',
      assetPath: 'assets/app_icons/classic.png',
    ),
    AppIconOptionEntity(
      id: 'official',
      displayName: 'Official',
      assetPath: 'assets/app_icons/official.png',
    ),
    AppIconOptionEntity(
      id: 'smilering',
      displayName: 'Smile ring',
      assetPath: 'assets/app_icons/smilering.png',
    ),
    AppIconOptionEntity(
      id: 'gear',
      displayName: 'Rust gear',
      assetPath: 'assets/app_icons/gear.png',
    ),
    AppIconOptionEntity(
      id: 'wave',
      displayName: 'Waveform',
      assetPath: 'assets/app_icons/wave.png',
    ),
    AppIconOptionEntity(
      id: 'vinyl',
      displayName: 'Record',
      assetPath: 'assets/app_icons/vinyl.png',
    ),
    AppIconOptionEntity(
      id: 'lyrics',
      displayName: 'Lit line',
      assetPath: 'assets/app_icons/lyrics.png',
    ),
    AppIconOptionEntity(
      id: 'duet',
      displayName: 'Duet',
      assetPath: 'assets/app_icons/duet.png',
    ),
    AppIconOptionEntity(
      id: 'kawarp',
      displayName: 'Warp',
      assetPath: 'assets/app_icons/kawarp.png',
    ),
    AppIconOptionEntity(
      id: 'fluent',
      displayName: 'Fluent',
      assetPath: 'assets/app_icons/fluent.png',
    ),
    AppIconOptionEntity(
      id: 'retro_disc',
      displayName: 'Vyn Ember',
      assetPath: 'assets/app_icons/retro_disc.png',
    ),
    AppIconOptionEntity(
      id: 'retro_tape',
      displayName: 'Vyn Cassette',
      assetPath: 'assets/app_icons/retro_tape.png',
    ),
    AppIconOptionEntity(
      id: 'retro_meter',
      displayName: 'Vyn Retro CRT',
      assetPath: 'assets/app_icons/retro_meter.png',
    ),
  ];

  static final Map<String, AppIconOptionEntity> _byId = {
    for (final option in all) option.id: option,
  };

  static List<AppIconOptionEntity> get iosAlternates =>
      [for (final o in all) if (!o.isPrimary) o];

  /// Normalizes a stored ID (`.Launcher_classic`, `classic`, `.Launcher_vyn`)
  /// to a catalog option; returns `null` for unknown IDs.
  static AppIconOptionEntity? byId(String? raw) {
    if (raw == null) return null;
    var key = raw.trim();
    if (key.startsWith('.Launcher_')) {
      key = key.substring('.Launcher_'.length);
    } else if (key.startsWith('Launcher_')) {
      key = key.substring('Launcher_'.length);
    }
    return _byId[key];
  }

  static AppIconOptionEntity resolve(String? raw) =>
      byId(raw) ?? _byId[primaryId]!;

  static String toPersistedId(String rawId) =>
      (byId(rawId) ?? _byId[primaryId]!).androidAlias;
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
