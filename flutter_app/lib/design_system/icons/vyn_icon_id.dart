/// Semantic categories matching `docs/migration/MIGRATION_PLAN.md` §5.2
/// and `docs/migration/ICON_INVENTORY.md`.
enum VynIconCategory {
  navigation,
  playback,
  queue,
  audio,
  reaction,
  device,
  library,
  offline,
  actions,
  account,
  status,
  settings,
}

/// Complete catalog of all 65 first-party Vyn vector icons enumerated in
/// `docs/migration/ICON_INVENTORY.md` (55 core controls + 10 settings icons).
///
/// Every icon is 100% originally drawn on Vyn's 24×24 optical vector grid.
/// Zero Material, Cupertino, Lucide, Phosphor, Font Awesome, or SF Symbol glyphs.
enum VynIconId {
  // --- Legacy semantic controls (55) ---
  house('vyn.house', 'Home', VynIconCategory.navigation),
  compass('vyn.compass', 'Explore', VynIconCategory.navigation),
  library('vyn.library', 'Library', VynIconCategory.navigation),
  search('vyn.search', 'Search', VynIconCategory.navigation),
  chevronLeft(
    'vyn.chevron-left',
    'Back',
    VynIconCategory.navigation,
    isDirectional: true,
  ),
  chevronRight(
    'vyn.chevron-right',
    'Forward',
    VynIconCategory.navigation,
    isDirectional: true,
  ),
  chevronUp('vyn.chevron-up', 'Collapse', VynIconCategory.navigation),
  chevronDown('vyn.chevron-down', 'Expand', VynIconCategory.navigation),
  play('vyn.play', 'Play', VynIconCategory.playback),
  pause('vyn.pause', 'Pause', VynIconCategory.playback),
  skipBack('vyn.skip-back', 'Previous track', VynIconCategory.playback),
  skipForward('vyn.skip-forward', 'Next track', VynIconCategory.playback),
  shuffle('vyn.shuffle', 'Shuffle', VynIconCategory.queue),
  repeat('vyn.repeat', 'Repeat', VynIconCategory.queue),
  repeat1('vyn.repeat-1', 'Repeat one', VynIconCategory.queue),
  volume2(
    'vyn.volume-2',
    'Volume high',
    VynIconCategory.audio,
    isDirectional: true,
  ),
  volume1(
    'vyn.volume-1',
    'Volume low',
    VynIconCategory.audio,
    isDirectional: true,
  ),
  volumeX(
    'vyn.volume-x',
    'Muted',
    VynIconCategory.audio,
    isDirectional: true,
  ),
  heart('vyn.heart', 'Like', VynIconCategory.reaction),
  thumbsDown('vyn.thumbs-down', 'Dislike', VynIconCategory.reaction),
  listMusic(
    'vyn.list-music',
    'Up next queue',
    VynIconCategory.queue,
    isDirectional: true,
  ),
  monitorSpeaker(
    'vyn.monitor-speaker',
    'Output device',
    VynIconCategory.device,
  ),
  airplay('vyn.airplay', 'AirPlay', VynIconCategory.device),
  cast('vyn.cast', 'Cast to device', VynIconCategory.device),
  micVocal('vyn.mic-vocal', 'Recognize music', VynIconCategory.audio),
  x('vyn.x', 'Close', VynIconCategory.actions),
  history('vyn.history', 'Listening history', VynIconCategory.library),
  trash2('vyn.trash-2', 'Delete', VynIconCategory.actions),
  ellipsisVertical(
    'vyn.ellipsis-vertical',
    'More options',
    VynIconCategory.actions,
  ),
  listPlus(
    'vyn.list-plus',
    'Add to queue',
    VynIconCategory.queue,
    isDirectional: true,
  ),
  listMinus(
    'vyn.list-minus',
    'Remove from queue',
    VynIconCategory.queue,
    isDirectional: true,
  ),
  listChecks('vyn.list-checks', 'Select items', VynIconCategory.actions),
  radio('vyn.radio', 'Start radio', VynIconCategory.playback),
  disc3('vyn.disc-3', 'Album disc', VynIconCategory.library),
  user('vyn.user', 'Artist profile', VynIconCategory.account),
  settings('vyn.settings', 'Settings', VynIconCategory.settings),
  logOut(
    'vyn.log-out',
    'Sign out',
    VynIconCategory.account,
    isDirectional: true,
  ),
  music('vyn.music', 'Song', VynIconCategory.library),
  sparkles('vyn.sparkles', 'Smart recommendations', VynIconCategory.status),
  check('vyn.check', 'Confirmed', VynIconCategory.status),
  circleUser('vyn.circle-user', 'Account', VynIconCategory.account),
  expand('vyn.expand', 'Expand player', VynIconCategory.actions),
  shrink('vyn.shrink', 'Shrink player', VynIconCategory.actions),
  upload('vyn.upload', 'Uploads', VynIconCategory.library),
  users('vyn.users', 'Jam session', VynIconCategory.account),
  copy('vyn.copy', 'Copy link', VynIconCategory.actions),
  link('vyn.link', 'Aeri Link', VynIconCategory.device),
  crown('vyn.crown', 'Top charts', VynIconCategory.status),
  headphones('vyn.headphones', 'Headphones', VynIconCategory.device),
  download('vyn.download', 'Download offline', VynIconCategory.offline),
  folderOpen('vyn.folder-open', 'Local files', VynIconCategory.offline),
  pin('vyn.pin', 'Pin item', VynIconCategory.reaction),
  pinOff('vyn.pin-off', 'Unpin item', VynIconCategory.reaction),
  pictureInPicture(
    'vyn.picture-in-picture',
    'Picture in picture',
    VynIconCategory.playback,
  ),
  maximize2('vyn.maximize-2', 'Fullscreen', VynIconCategory.playback),

  // --- Settings supplement (10) ---
  settingsSliders(
    'vyn.settings.sliders',
    'Audio and equalizer settings',
    VynIconCategory.settings,
  ),
  settingsClapperboard(
    'vyn.settings.clapperboard',
    'Playback and video settings',
    VynIconCategory.settings,
  ),
  settingsShield(
    'vyn.settings.shield',
    'Privacy and security settings',
    VynIconCategory.settings,
  ),
  settingsPalette(
    'vyn.settings.palette',
    'Theme settings',
    VynIconCategory.settings,
  ),
  settingsPaintbrush(
    'vyn.settings.paintbrush',
    'Appearance customization',
    VynIconCategory.settings,
  ),
  settingsImage(
    'vyn.settings.image',
    'Artwork and background settings',
    VynIconCategory.settings,
  ),
  settingsGamepad(
    'vyn.settings.gamepad',
    'Integrations and connected apps',
    VynIconCategory.settings,
  ),
  settingsKeyboard(
    'vyn.settings.keyboard',
    'Shortcuts and input settings',
    VynIconCategory.settings,
  ),
  settingsWrench(
    'vyn.settings.wrench',
    'Advanced diagnostics settings',
    VynIconCategory.settings,
  ),
  settingsInfo(
    'vyn.settings.info',
    'About Vyn',
    VynIconCategory.settings,
  );

  const VynIconId(
    this.assetId,
    this.defaultSemanticLabel,
    this.category, {
    this.isDirectional = false,
  });

  /// Canonical inventory identifier (`vyn.*` in `docs/migration/ICON_INVENTORY.md`).
  final String assetId;

  /// Default TalkBack/VoiceOver label when a call site does not supply a custom one.
  final String defaultSemanticLabel;

  final VynIconCategory category;

  /// Whether the glyph mirrors horizontally in RTL layouts.
  final bool isDirectional;

  static final Map<String, VynIconId> _byAssetId = {
    for (final id in VynIconId.values) id.assetId: id,
  };

  static VynIconId? fromAssetId(String assetId) => _byAssetId[assetId];
}
