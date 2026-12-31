/// Pure-Dart catalog covering all 19 legacy `SettingsTab` variants from
/// `docs/migration/FEATURE_PARITY.md` (`src/ui/pages.rs:4254-4273`).
///
/// Zero `package:flutter/` or Riverpod imports.
/// Explicitly distinguishes:
/// - Mobile-native tabs (16)
/// - Mobile-adapted `SettingsTab::Videos` (hides desktop legacy window options;
///   routes to mobile Song/Video & PiP settings)
/// - Honest desktop-only N/A policies (`SettingsTab::Mini` & `SettingsTab::Discord`)
///   so mobile never fabricates desktop IPC screens.
library;

/// All 19 `SettingsTab` variants tracked in `docs/migration/FEATURE_PARITY.md`.
enum SettingsTabKind {
  playback,
  sound,
  equalizer,
  lyrics,
  videos,
  content,
  themes,
  appearance,
  mini,
  appIcon,
  account,
  connections,
  discord,
  general,
  downloads,
  shortcuts,
  advanced,
  updates,
  about,
}

/// Visual grouping for the Settings Hub navigation list (`Operate` mode).
enum SettingsCategoryGroup {
  accountIdentity,
  playbackMedia,
  personalization,
  contentGeneral,
  systemData,
  desktopUnavailable,
}

extension SettingsCategoryGroupLabel on SettingsCategoryGroup {
  String get displayName => switch (this) {
    SettingsCategoryGroup.accountIdentity => 'Account & Connections',
    SettingsCategoryGroup.playbackMedia => 'Playback & Audio',
    SettingsCategoryGroup.personalization => 'Themes & Appearance',
    SettingsCategoryGroup.contentGeneral => 'Content & General',
    SettingsCategoryGroup.systemData => 'Data & System',
    SettingsCategoryGroup.desktopUnavailable => 'Desktop-only (Not on Mobile)',
  };
}

/// Pure-Dart descriptor for a single `SettingsTabKind` entry.
class SettingsTabDescriptor {
  const SettingsTabDescriptor({
    required this.kind,
    required this.legacySymbol,
    required this.title,
    required this.subtitle,
    required this.group,
    required this.iconAssetId,
    required this.isAvailableOnMobile,
    required this.isAdaptedForMobile,
    required this.searchableTerms,
    this.mobilePolicyNote,
  });

  final SettingsTabKind kind;
  final String legacySymbol;
  final String title;
  final String subtitle;
  final SettingsCategoryGroup group;

  /// Canonical `VynIconId.assetId` (`vyn.*` in `ICON_INVENTORY.md`).
  final String iconAssetId;

  /// False only for `SettingsTab::Mini` and `SettingsTab::Discord` (desktop IPC N/A).
  final bool isAvailableOnMobile;

  /// True when adapted specifically for mobile rather than ported literally (`Videos`).
  final bool isAdaptedForMobile;

  /// Transparent policy explanation shown for adapted or N/A entries.
  final String? mobilePolicyNote;

  /// Keywords including action button labels inside rows (`MIGRATION_PLAN.md` §10.2).
  final List<String> searchableTerms;

  bool matchesQuery(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (title.toLowerCase().contains(q) ||
        subtitle.toLowerCase().contains(q) ||
        legacySymbol.toLowerCase().contains(q)) {
      return true;
    }
    if (mobilePolicyNote != null &&
        mobilePolicyNote!.toLowerCase().contains(q)) {
      return true;
    }
    for (final term in searchableTerms) {
      if (term.toLowerCase().contains(q)) return true;
    }
    return false;
  }
}

/// Complete registry of all 19 `SettingsTab` descriptors.
abstract final class SettingsTabCatalog {
  static const List<SettingsTabDescriptor> all = [
    // --- Account & Connections ---
    SettingsTabDescriptor(
      kind: SettingsTabKind.account,
      legacySymbol: 'SettingsTab::Account',
      title: 'Account',
      subtitle: 'Official OAuth sign-in, session status, and device-local isolation',
      group: SettingsCategoryGroup.accountIdentity,
      iconAssetId: 'vyn.circle-user',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        'Sign in',
        'Sign out',
        'Google OAuth',
        'Device-local',
        'Guest library',
        'Account status',
        'Đăng nhập',
        'Đăng xuất',
      ],
    ),
    SettingsTabDescriptor(
      kind: SettingsTabKind.connections,
      legacySymbol: 'SettingsTab::Connections',
      title: 'Connections',
      subtitle: 'Entitlement-gated external integrations and data disclosures',
      group: SettingsCategoryGroup.accountIdentity,
      iconAssetId: 'vyn.settings.gamepad',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        'Last.fm',
        'ListenBrainz',
        'Spotify',
        'Aeri Link',
        'Connect',
        'Scrobble',
        'Integrations',
      ],
    ),

    // --- Playback & Audio ---
    SettingsTabDescriptor(
      kind: SettingsTabKind.playback,
      legacySymbol: 'SettingsTab::Playback',
      title: 'Playback',
      subtitle: 'Crossfade, gapless playback, data saver, skip silence, keep screen on',
      group: SettingsCategoryGroup.playbackMedia,
      iconAssetId: 'vyn.play',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        'Crossfade',
        'Gapless',
        'Data saver',
        'Metered quality',
        'Skip silence',
        'Keep screen on',
        'Auto quality',
      ],
    ),
    SettingsTabDescriptor(
      kind: SettingsTabKind.sound,
      legacySymbol: 'SettingsTab::Sound',
      title: 'Sound & Output',
      subtitle: 'Audio routing, normalization, speed, effects, and live codec details',
      group: SettingsCategoryGroup.playbackMedia,
      iconAssetId: 'vyn.volume-2',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        'Open Audio DSP',
        'Output device',
        'Normalization',
        'Reverb',
        'Crossfeed',
        'Audio details',
      ],
    ),
    SettingsTabDescriptor(
      kind: SettingsTabKind.equalizer,
      legacySymbol: 'SettingsTab::Equalizer',
      title: 'Equalizer',
      subtitle: '10-band EQ, presets, per-output and per-song sound profiles',
      group: SettingsCategoryGroup.playbackMedia,
      iconAssetId: 'vyn.settings.sliders',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        'Open Equalizer',
        '10-band EQ',
        'Per-output profile',
        'Per-song profile',
        'Reset EQ',
      ],
    ),
    SettingsTabDescriptor(
      kind: SettingsTabKind.lyrics,
      legacySymbol: 'SettingsTab::Lyrics',
      title: 'Lyrics & Karaoke',
      subtitle: 'Source priority, global timing offset, translation, and romanization',
      group: SettingsCategoryGroup.playbackMedia,
      iconAssetId: 'vyn.mic-vocal',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        'Source priority',
        'Global offset',
        'Reset offset',
        'Show translation',
        'Show romanization',
        'Do not translate',
        'Karaoke',
      ],
    ),
    SettingsTabDescriptor(
      kind: SettingsTabKind.videos,
      legacySymbol: 'SettingsTab::Videos',
      title: 'Music Video & PiP',
      subtitle: 'Adapted for mobile: Song/Video switch, fullscreen, and native PiP',
      group: SettingsCategoryGroup.playbackMedia,
      iconAssetId: 'vyn.settings.clapperboard',
      isAvailableOnMobile: true,
      isAdaptedForMobile: true,
      mobilePolicyNote:
          'Legacy desktop video window and external decoder toggles are hidden '
          'on mobile. Use the Song/Video switch and capability-gated native PiP '
          'inside Now Playing.',
      searchableTerms: [
        'Open Now Playing',
        'Song/Video switch',
        'Picture in Picture',
        'PiP',
        'Fullscreen MV',
        'Desktop legacy hidden',
      ],
    ),
    SettingsTabDescriptor(
      kind: SettingsTabKind.downloads,
      legacySymbol: 'SettingsTab::Downloads',
      title: 'Downloads & Cache',
      subtitle: 'Offline download queue, opt-in Smart Downloads, and isolated cache',
      group: SettingsCategoryGroup.playbackMedia,
      iconAssetId: 'vyn.download',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        'Open Downloads',
        'Open Cached Library',
        'Smart Downloads',
        'Wi-Fi only',
        'Offline storage',
      ],
    ),

    // --- Themes & Appearance ---
    SettingsTabDescriptor(
      kind: SettingsTabKind.themes,
      legacySymbol: 'SettingsTab::Themes',
      title: 'Themes',
      subtitle: '30 bundled Vyn presets, lossless JSON import/export, and marketplace',
      group: SettingsCategoryGroup.personalization,
      iconAssetId: 'vyn.settings.palette',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        'Export theme JSON',
        'Import theme JSON',
        'Theme Marketplace',
        'Presets',
        'ytm-rs',
        'Lossless theme',
      ],
    ),
    SettingsTabDescriptor(
      kind: SettingsTabKind.appearance,
      legacySymbol: 'SettingsTab::Appearance',
      title: 'Appearance',
      subtitle: '5 original fonts, Liquid Glass, Reduce Motion, High Contrast, Now Playing',
      group: SettingsCategoryGroup.personalization,
      iconAssetId: 'vyn.settings.paintbrush',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        'Inter',
        'DM Sans',
        'Figtree',
        'Google Sans Flex',
        'Instrument Sans',
        'Reduced Transparency',
        'High Contrast',
        'Reduce Motion',
        'Animation speed',
        'Font scale',
        'Hide secondary metadata',
        'Wrap long titles',
      ],
    ),
    SettingsTabDescriptor(
      kind: SettingsTabKind.appIcon,
      legacySymbol: 'SettingsTab::AppIcon',
      title: 'App Icon',
      subtitle: '14 Android launcher aliases and 13 iOS alternate icons plus primary',
      group: SettingsCategoryGroup.personalization,
      iconAssetId: 'vyn.settings.image',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        'Launcher icon',
        'Alternate icon',
        'Apply icon',
        'Retro disc',
        'Vinyl',
      ],
    ),

    // --- Content & General ---
    SettingsTabDescriptor(
      kind: SettingsTabKind.content,
      legacySymbol: 'SettingsTab::Content',
      title: 'Content & Safety',
      subtitle: 'Explicit filter, hidden tracks, and hidden artists within scope',
      group: SettingsCategoryGroup.contentGeneral,
      iconAssetId: 'vyn.settings.shield',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        'Hide explicit',
        'Unhide song',
        'Unhide artist',
        'Hidden tracks',
        'Hidden artists',
      ],
    ),
    SettingsTabDescriptor(
      kind: SettingsTabKind.general,
      legacySymbol: 'SettingsTab::General',
      title: 'General & Home Layout',
      subtitle: 'Interface language, Speed Dial, and Home section visibility/order',
      group: SettingsCategoryGroup.contentGeneral,
      iconAssetId: 'vyn.settings',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        'Language',
        'Tiếng Việt',
        'English',
        'Speed Dial',
        'Home sections',
        'Move up',
        'Move down',
      ],
    ),
    SettingsTabDescriptor(
      kind: SettingsTabKind.shortcuts,
      legacySymbol: 'SettingsTab::Shortcuts',
      title: 'Keyboard Shortcuts',
      subtitle: 'Hardware keyboard bindings for iPad and tablet layouts',
      group: SettingsCategoryGroup.contentGeneral,
      iconAssetId: 'vyn.settings.keyboard',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        'iPad keyboard',
        'Play/Pause',
        'Space',
        'Search shortcut',
        'Hardware keyboard',
      ],
    ),

    // --- Data & System ---
    SettingsTabDescriptor(
      kind: SettingsTabKind.advanced,
      legacySymbol: 'SettingsTab::Advanced',
      title: 'Advanced & Backup',
      subtitle: 'Versioned backup/restore, legacy app.ron migration, and diagnostics',
      group: SettingsCategoryGroup.systemData,
      iconAssetId: 'vyn.settings.wrench',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        'Export backup',
        'Import backup',
        'Weekly backup',
        'app.ron',
        'Legacy migration',
        'Rollback',
        'Restore',
      ],
    ),
    SettingsTabDescriptor(
      kind: SettingsTabKind.updates,
      legacySymbol: 'SettingsTab::Updates',
      title: 'Updates & Sideload',
      subtitle: 'Store vs Sideload channel, ABI/OS check, and downgrade protection',
      group: SettingsCategoryGroup.systemData,
      iconAssetId: 'vyn.history',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        'Check for updates',
        'Dismiss once',
        'Manual check',
        'Sideload',
        'Store channel',
        'Stable',
        'Pre-release',
        'Downgrade blocked',
      ],
    ),
    SettingsTabDescriptor(
      kind: SettingsTabKind.about,
      legacySymbol: 'SettingsTab::About',
      title: 'About Vyn',
      subtitle: 'Version 1.1.0, GPL-3.0 license, 5 original font attributions, build info',
      group: SettingsCategoryGroup.systemData,
      iconAssetId: 'vyn.settings.info',
      isAvailableOnMobile: true,
      isAdaptedForMobile: false,
      searchableTerms: [
        '1.1.0',
        'GPL-3.0',
        'License',
        'Font licenses',
        'Build status',
      ],
    ),

    // --- Desktop-only N/A policies (explicit, never fabricated on mobile) ---
    SettingsTabDescriptor(
      kind: SettingsTabKind.mini,
      legacySymbol: 'SettingsTab::Mini',
      title: 'Desktop Mini Window (N/A)',
      subtitle: 'Not applicable on mobile: desktop always-on-top mini window',
      group: SettingsCategoryGroup.desktopUnavailable,
      iconAssetId: 'vyn.shrink',
      isAvailableOnMobile: false,
      isAdaptedForMobile: false,
      mobilePolicyNote:
          'SettingsTab::Mini controls a floating desktop OS window and tray '
          'IPC on Windows/macOS/Linux. On mobile, Vyn provides the floating '
          'Mini Player dock and capability-gated native PiP instead.',
      searchableTerms: [
        'Mini window',
        'Desktop N/A',
        'Not applicable',
        'Always on top',
      ],
    ),
    SettingsTabDescriptor(
      kind: SettingsTabKind.discord,
      legacySymbol: 'SettingsTab::Discord',
      title: 'Discord Desktop IPC (N/A)',
      subtitle: 'Not applicable on mobile: local Discord RPC desktop socket',
      group: SettingsCategoryGroup.desktopUnavailable,
      iconAssetId: 'vyn.link',
      isAvailableOnMobile: false,
      isAdaptedForMobile: false,
      mobilePolicyNote:
          'SettingsTab::Discord relies on local desktop Rich Presence IPC '
          'sockets that do not exist on Android or iOS. Vyn does not fabricate '
          'a fake Discord connection on mobile.',
      searchableTerms: [
        'Discord',
        'Rich Presence',
        'Desktop IPC',
        'Not applicable',
      ],
    ),
  ];

  static final Map<SettingsTabKind, SettingsTabDescriptor> _byKind = {
    for (final spec in all) spec.kind: spec,
  };

  static SettingsTabDescriptor of(SettingsTabKind kind) => _byKind[kind]!;

  /// Filters all 19 tab specs matching title, subtitle, policy note, and
  /// nested action button labels (`MIGRATION_PLAN.md` §10.2).
  static List<SettingsTabDescriptor> filter(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return all;
    return List<SettingsTabDescriptor>.unmodifiable(
      all.where((spec) => spec.matchesQuery(trimmed)),
    );
  }
}
