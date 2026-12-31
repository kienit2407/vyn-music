/// Pure-Dart domain entities for Vyn Settings & Account (Phase 11).
///
/// Zero `package:flutter/` or Riverpod imports.
/// Security invariant (`MIGRATION_PLAN.md` §10.4, §11.1):
/// - Never store raw OAuth access tokens, refresh tokens, cookies, or secrets
///   inside UI preferences or default exports.
/// - Never silently upload, merge, or delete Device-local library data on sign-in
///   or sign-out.
library;

import 'settings_appearance.dart';

/// Whether the current build has an authorized official OAuth configuration.
enum AccountAuthEntitlement {
  /// No official OAuth client/entitlement configured in this build/test sandbox.
  unconfigured,

  /// Authorized official Google/Account OAuth flow is available.
  authorizedOfficialOAuth,
}

/// Honest authentication status for Vyn's Account namespace.
enum AccountSessionStatusKind {
  signedOut,
  signedIn,
}

/// Account metadata displayed in `SettingsTab::Account` (strictly secret-free).
class SettingsAccountEntity {
  const SettingsAccountEntity({
    required this.status,
    this.entitlement = AccountAuthEntitlement.unconfigured,
    this.displayName,
    this.handle,
    this.accountId,
    this.entitlementNote =
        'Official OAuth is not configured in this local build. Device-local '
        'library and playback remain fully usable offline.',
  });

  const SettingsAccountEntity.signedOut({
    this.entitlement = AccountAuthEntitlement.unconfigured,
    String? entitlementNote,
  }) : status = AccountSessionStatusKind.signedOut,
       displayName = null,
       handle = null,
       accountId = null,
       entitlementNote =
           entitlementNote ??
           (entitlement == AccountAuthEntitlement.authorizedOfficialOAuth
               ? 'Ready to sign in via official OAuth. Device-local saves stay separate unless you explicitly promote them.'
               : 'Official OAuth is not configured in this local build. Device-local library and playback remain fully usable offline.');

  final AccountSessionStatusKind status;
  final AccountAuthEntitlement entitlement;
  final String? displayName;
  final String? handle;
  final String? accountId;
  final String entitlementNote;

  bool get isSignedIn =>
      status == AccountSessionStatusKind.signedIn &&
      accountId != null &&
      accountId!.trim().isNotEmpty;

  SettingsAccountEntity copyWith({
    AccountSessionStatusKind? status,
    AccountAuthEntitlement? entitlement,
    String? displayName,
    bool clearIdentity = false,
    String? handle,
    String? accountId,
    String? entitlementNote,
  }) {
    return SettingsAccountEntity(
      status: status ?? this.status,
      entitlement: entitlement ?? this.entitlement,
      displayName: clearIdentity ? null : (displayName ?? this.displayName),
      handle: clearIdentity ? null : (handle ?? this.handle),
      accountId: clearIdentity ? null : (accountId ?? this.accountId),
      entitlementNote: entitlementNote ?? this.entitlementNote,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SettingsAccountEntity &&
          other.status == status &&
          other.entitlement == entitlement &&
          other.displayName == displayName &&
          other.handle == handle &&
          other.accountId == accountId &&
          other.entitlementNote == entitlementNote;

  @override
  int get hashCode => Object.hash(
    status,
    entitlement,
    displayName,
    handle,
    accountId,
    entitlementNote,
  );
}

/// Cellular / metered network streaming quality preference.
enum MeteredQualityPolicy {
  auto('Auto (Adaptive)'),
  dataSaver('Data Saver'),
  standard('Standard'),
  high('High');

  const MeteredQualityPolicy(this.label);
  final String label;
}

/// Playback preferences managed in `SettingsTab::Playback`.
class PlaybackSettingsEntity {
  const PlaybackSettingsEntity({
    this.crossfadeSeconds = 0,
    this.gaplessPlayback = true,
    this.meteredQuality = MeteredQualityPolicy.auto,
    this.dataSaverEnabled = false,
    this.skipSilence = false,
    this.keepScreenOn = false,
  });

  static const int maxCrossfadeSeconds = 12;

  final int crossfadeSeconds;
  final bool gaplessPlayback;
  final MeteredQualityPolicy meteredQuality;
  final bool dataSaverEnabled;
  final bool skipSilence;
  final bool keepScreenOn;

  PlaybackSettingsEntity copyWith({
    int? crossfadeSeconds,
    bool? gaplessPlayback,
    MeteredQualityPolicy? meteredQuality,
    bool? dataSaverEnabled,
    bool? skipSilence,
    bool? keepScreenOn,
  }) {
    return PlaybackSettingsEntity(
      crossfadeSeconds: (crossfadeSeconds ?? this.crossfadeSeconds).clamp(
        0,
        maxCrossfadeSeconds,
      ),
      gaplessPlayback: gaplessPlayback ?? this.gaplessPlayback,
      meteredQuality: meteredQuality ?? this.meteredQuality,
      dataSaverEnabled: dataSaverEnabled ?? this.dataSaverEnabled,
      skipSilence: skipSilence ?? this.skipSilence,
      keepScreenOn: keepScreenOn ?? this.keepScreenOn,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackSettingsEntity &&
          other.crossfadeSeconds == crossfadeSeconds &&
          other.gaplessPlayback == gaplessPlayback &&
          other.meteredQuality == meteredQuality &&
          other.dataSaverEnabled == dataSaverEnabled &&
          other.skipSilence == skipSilence &&
          other.keepScreenOn == keepScreenOn;

  @override
  int get hashCode => Object.hash(
    crossfadeSeconds,
    gaplessPlayback,
    meteredQuality,
    dataSaverEnabled,
    skipSilence,
    keepScreenOn,
  );
}

/// Explicit content filtering & hidden tracks/artists (`SettingsTab::Content`).
class ContentSettingsEntity {
  const ContentSettingsEntity({
    this.hideExplicitContent = false,
    this.hiddenTrackIds = const [],
    this.hiddenArtistIds = const [],
  });

  final bool hideExplicitContent;
  final List<String> hiddenTrackIds;
  final List<String> hiddenArtistIds;

  /// Pure-Dart visibility policy applied by shelves that render user library
  /// content so hidden/ explicit filtering is consistent and testable.
  bool hidesTrack(String trackId, {bool isExplicit = false}) {
    if (hiddenTrackIds.contains(trackId)) return true;
    return hideExplicitContent && isExplicit;
  }

  bool hidesArtist(String artistId) => hiddenArtistIds.contains(artistId);

  ContentSettingsEntity copyWith({
    bool? hideExplicitContent,
    List<String>? hiddenTrackIds,
    List<String>? hiddenArtistIds,
  }) {
    return ContentSettingsEntity(
      hideExplicitContent: hideExplicitContent ?? this.hideExplicitContent,
      hiddenTrackIds: hiddenTrackIds != null
          ? List<String>.unmodifiable(hiddenTrackIds)
          : this.hiddenTrackIds,
      hiddenArtistIds: hiddenArtistIds != null
          ? List<String>.unmodifiable(hiddenArtistIds)
          : this.hiddenArtistIds,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ContentSettingsEntity &&
          other.hideExplicitContent == hideExplicitContent &&
          _listEq(other.hiddenTrackIds, hiddenTrackIds) &&
          _listEq(other.hiddenArtistIds, hiddenArtistIds);

  @override
  int get hashCode => Object.hash(
    hideExplicitContent,
    Object.hashAll(hiddenTrackIds),
    Object.hashAll(hiddenArtistIds),
  );
}

/// Configurable Home shelves (`MIGRATION_PLAN.md` §10.4 Discovery/Search/Artist).
class HomeSectionPrefEntity {
  const HomeSectionPrefEntity({
    required this.id,
    required this.label,
    required this.visible,
  });

  final String id;
  final String label;
  final bool visible;

  HomeSectionPrefEntity copyWith({bool? visible}) {
    return HomeSectionPrefEntity(
      id: id,
      label: label,
      visible: visible ?? this.visible,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HomeSectionPrefEntity &&
          other.id == id &&
          other.label == label &&
          other.visible == visible;

  @override
  int get hashCode => Object.hash(id, label, visible);
}

/// Supported UI language options (`SettingsTab::General`).
class InterfaceLanguageOption {
  const InterfaceLanguageOption({
    required this.code,
    required this.displayName,
  });

  final String code;
  final String displayName;

  static const List<InterfaceLanguageOption> supported = [
    InterfaceLanguageOption(code: 'system', displayName: 'System Default'),
    InterfaceLanguageOption(code: 'en', displayName: 'English'),
    InterfaceLanguageOption(code: 'vi', displayName: 'Tiếng Việt'),
    InterfaceLanguageOption(code: 'ja', displayName: '日本語'),
    InterfaceLanguageOption(code: 'ar', displayName: 'العربية (RTL)'),
  ];

  static String labelFor(String code) {
    for (final opt in supported) {
      if (opt.code == code) return opt.displayName;
    }
    return 'System Default';
  }
}

/// General & Home customization preferences (`SettingsTab::General`).
class GeneralSettingsEntity {
  const GeneralSettingsEntity({
    this.languageCode = 'system',
    this.speedDialEnabled = true,
    this.homeSections = defaultHomeSections,
  });

  static const List<HomeSectionPrefEntity> defaultHomeSections = [
    HomeSectionPrefEntity(
      id: 'listen_again',
      label: 'Listen Again',
      visible: true,
    ),
    HomeSectionPrefEntity(
      id: 'speed_dial',
      label: 'Speed Dial',
      visible: true,
    ),
    HomeSectionPrefEntity(
      id: 'quick_picks',
      label: 'Quick Picks',
      visible: true,
    ),
    HomeSectionPrefEntity(
      id: 'moods',
      label: 'Moods & Genres',
      visible: true,
    ),
  ];

  final String languageCode;
  final bool speedDialEnabled;
  final List<HomeSectionPrefEntity> homeSections;

  GeneralSettingsEntity copyWith({
    String? languageCode,
    bool? speedDialEnabled,
    List<HomeSectionPrefEntity>? homeSections,
  }) {
    return GeneralSettingsEntity(
      languageCode: languageCode ?? this.languageCode,
      speedDialEnabled: speedDialEnabled ?? this.speedDialEnabled,
      homeSections: homeSections != null
          ? List<HomeSectionPrefEntity>.unmodifiable(homeSections)
          : this.homeSections,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GeneralSettingsEntity &&
          other.languageCode == languageCode &&
          other.speedDialEnabled == speedDialEnabled &&
          _listEq(other.homeSections, homeSections);

  @override
  int get hashCode => Object.hash(
    languageCode,
    speedDialEnabled,
    Object.hashAll(homeSections),
  );
}

/// Supported external service integrations (`SettingsTab::Connections`).
enum ConnectionServiceKind {
  lastFm,
  listenBrainz,
  spotifyTransfer,
  aeriLink,
}

/// Honest authorization state for an external connection.
enum ConnectionServiceStatus {
  /// No authorized API client/endpoint configured; never faked as connected.
  unconfiguredUnavailable,
  disconnected,
  authorizedConnected,
}

class ConnectionServiceEntity {
  const ConnectionServiceEntity({
    required this.kind,
    required this.name,
    required this.status,
    required this.dataDisclosure,
    required this.statusReason,
  });

  final ConnectionServiceKind kind;
  final String name;
  final ConnectionServiceStatus status;
  final String dataDisclosure;
  final String statusReason;

  bool get isConnected => status == ConnectionServiceStatus.authorizedConnected;

  static const List<ConnectionServiceEntity> defaultCatalog = [
    ConnectionServiceEntity(
      kind: ConnectionServiceKind.lastFm,
      name: 'Last.fm Scrobbling',
      status: ConnectionServiceStatus.unconfiguredUnavailable,
      dataDisclosure: 'Sends played track title, artist, and timestamp only after explicit opt-in.',
      statusReason: 'Requires an authorized Last.fm API client configuration.',
    ),
    ConnectionServiceEntity(
      kind: ConnectionServiceKind.listenBrainz,
      name: 'ListenBrainz',
      status: ConnectionServiceStatus.unconfiguredUnavailable,
      dataDisclosure: 'Submits listening events to your authorized ListenBrainz token.',
      statusReason: 'Not connected. Configure an authorized ListenBrainz endpoint first.',
    ),
    ConnectionServiceEntity(
      kind: ConnectionServiceKind.spotifyTransfer,
      name: 'Playlist Transfer',
      status: ConnectionServiceStatus.unconfiguredUnavailable,
      dataDisclosure: 'Reads authorized playlist metadata only during user-triggered transfers.',
      statusReason: 'Transfer service requires explicit OAuth entitlement (Phase 12).',
    ),
    ConnectionServiceEntity(
      kind: ConnectionServiceKind.aeriLink,
      name: 'Aeri Link Pairing',
      status: ConnectionServiceStatus.unconfiguredUnavailable,
      dataDisclosure: 'Pairs only with devices you explicitly approve on your local network.',
      statusReason: 'No active paired device. Pairing flow ships in Phase 12.',
    ),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConnectionServiceEntity &&
          other.kind == kind &&
          other.name == name &&
          other.status == status &&
          other.dataDisclosure == dataDisclosure &&
          other.statusReason == statusReason;

  @override
  int get hashCode =>
      Object.hash(kind, name, status, dataDisclosure, statusReason);
}

/// Hardware keyboard shortcut row for iPad / tablet (`SettingsTab::Shortcuts`).
class KeyboardShortcutEntity {
  const KeyboardShortcutEntity({
    required this.id,
    required this.actionLabel,
    required this.chordLabel,
    required this.category,
  });

  final String id;
  final String actionLabel;
  final String chordLabel;
  final String category;

  static const List<KeyboardShortcutEntity> tabletDefaults = [
    KeyboardShortcutEntity(
      id: 'play_pause',
      actionLabel: 'Play or Pause',
      chordLabel: 'Space',
      category: 'Playback',
    ),
    KeyboardShortcutEntity(
      id: 'next_track',
      actionLabel: 'Next track',
      chordLabel: 'Cmd / Ctrl + Right',
      category: 'Playback',
    ),
    KeyboardShortcutEntity(
      id: 'prev_track',
      actionLabel: 'Previous track',
      chordLabel: 'Cmd / Ctrl + Left',
      category: 'Playback',
    ),
    KeyboardShortcutEntity(
      id: 'focus_search',
      actionLabel: 'Open Search',
      chordLabel: 'Cmd / Ctrl + K',
      category: 'Navigation',
    ),
    KeyboardShortcutEntity(
      id: 'open_queue',
      actionLabel: 'Toggle Up Next Queue',
      chordLabel: 'Cmd / Ctrl + U',
      category: 'Navigation',
    ),
    KeyboardShortcutEntity(
      id: 'open_settings',
      actionLabel: 'Open Settings',
      chordLabel: 'Cmd / Ctrl + ,',
      category: 'Navigation',
    ),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KeyboardShortcutEntity &&
          other.id == id &&
          other.actionLabel == actionLabel &&
          other.chordLabel == chordLabel &&
          other.category == category;

  @override
  int get hashCode => Object.hash(id, actionLabel, chordLabel, category);
}

/// Now Playing presentation toggles managed under `SettingsTab::Appearance`.
class NowPlayingAppearancePrefsEntity {
  const NowPlayingAppearancePrefsEntity({
    this.hideSecondaryMetadata = false,
    this.wrapLongTitles = true,
    this.showPlaybackSource = true,
    this.compactDensity = false,
  });

  final bool hideSecondaryMetadata;
  final bool wrapLongTitles;
  final bool showPlaybackSource;
  final bool compactDensity;

  NowPlayingAppearancePrefsEntity copyWith({
    bool? hideSecondaryMetadata,
    bool? wrapLongTitles,
    bool? showPlaybackSource,
    bool? compactDensity,
  }) {
    return NowPlayingAppearancePrefsEntity(
      hideSecondaryMetadata:
          hideSecondaryMetadata ?? this.hideSecondaryMetadata,
      wrapLongTitles: wrapLongTitles ?? this.wrapLongTitles,
      showPlaybackSource: showPlaybackSource ?? this.showPlaybackSource,
      compactDensity: compactDensity ?? this.compactDensity,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NowPlayingAppearancePrefsEntity &&
          other.hideSecondaryMetadata == hideSecondaryMetadata &&
          other.wrapLongTitles == wrapLongTitles &&
          other.showPlaybackSource == showPlaybackSource &&
          other.compactDensity == compactDensity;

  @override
  int get hashCode => Object.hash(
    hideSecondaryMetadata,
    wrapLongTitles,
    showPlaybackSource,
    compactDensity,
  );
}

/// Root persisted Settings snapshot (pure-Dart, secret-free).
class SettingsSnapshotEntity {
  const SettingsSnapshotEntity({
    this.account = const SettingsAccountEntity.signedOut(),
    this.playback = const PlaybackSettingsEntity(),
    this.content = const ContentSettingsEntity(),
    this.general = const GeneralSettingsEntity(),
    this.connections = ConnectionServiceEntity.defaultCatalog,
    this.nowPlayingAppearance = const NowPlayingAppearancePrefsEntity(),
    this.appearance = const AppearanceSettingsEntity(),
    this.selectedAppIconId = '.Launcher_vyn',
    this.autoWeeklyBackupEnabled = false,
    this.dismissedUpdateVersion,
    this.preReleaseUpdatesOptIn = false,
  });

  final SettingsAccountEntity account;
  final PlaybackSettingsEntity playback;
  final ContentSettingsEntity content;
  final GeneralSettingsEntity general;
  final List<ConnectionServiceEntity> connections;
  final NowPlayingAppearancePrefsEntity nowPlayingAppearance;
  final AppearanceSettingsEntity appearance;
  final String selectedAppIconId;

  /// Opt-in weekly scheduled backup (strictly OFF by default per `MIGRATION_PLAN.md` §11.1).
  final bool autoWeeklyBackupEnabled;
  final String? dismissedUpdateVersion;
  final bool preReleaseUpdatesOptIn;

  SettingsSnapshotEntity copyWith({
    SettingsAccountEntity? account,
    PlaybackSettingsEntity? playback,
    ContentSettingsEntity? content,
    GeneralSettingsEntity? general,
    List<ConnectionServiceEntity>? connections,
    NowPlayingAppearancePrefsEntity? nowPlayingAppearance,
    AppearanceSettingsEntity? appearance,
    String? selectedAppIconId,
    bool? autoWeeklyBackupEnabled,
    String? dismissedUpdateVersion,
    bool clearDismissedUpdateVersion = false,
    bool? preReleaseUpdatesOptIn,
  }) {
    return SettingsSnapshotEntity(
      account: account ?? this.account,
      playback: playback ?? this.playback,
      content: content ?? this.content,
      general: general ?? this.general,
      connections: connections != null
          ? List<ConnectionServiceEntity>.unmodifiable(connections)
          : this.connections,
      nowPlayingAppearance: nowPlayingAppearance ?? this.nowPlayingAppearance,
      appearance: appearance ?? this.appearance,
      selectedAppIconId: selectedAppIconId ?? this.selectedAppIconId,
      autoWeeklyBackupEnabled:
          autoWeeklyBackupEnabled ?? this.autoWeeklyBackupEnabled,
      dismissedUpdateVersion: clearDismissedUpdateVersion
          ? null
          : (dismissedUpdateVersion ?? this.dismissedUpdateVersion),
      preReleaseUpdatesOptIn:
          preReleaseUpdatesOptIn ?? this.preReleaseUpdatesOptIn,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SettingsSnapshotEntity &&
          other.account == account &&
          other.playback == playback &&
          other.content == content &&
          other.general == general &&
          _listEq(other.connections, connections) &&
          other.nowPlayingAppearance == nowPlayingAppearance &&
          other.appearance == appearance &&
          other.selectedAppIconId == selectedAppIconId &&
          other.autoWeeklyBackupEnabled == autoWeeklyBackupEnabled &&
          other.dismissedUpdateVersion == dismissedUpdateVersion &&
          other.preReleaseUpdatesOptIn == preReleaseUpdatesOptIn;

  @override
  int get hashCode => Object.hash(
    account,
    playback,
    content,
    general,
    Object.hashAll(connections),
    nowPlayingAppearance,
    appearance,
    selectedAppIconId,
    autoWeeklyBackupEnabled,
    dismissedUpdateVersion,
    preReleaseUpdatesOptIn,
  );
}

bool _listEq<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
