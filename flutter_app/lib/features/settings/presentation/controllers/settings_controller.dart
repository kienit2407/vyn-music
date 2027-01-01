import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/bridge/core_gateway.dart';
import '../../../../core/errors/app_failure.dart';
import '../../../../design_system/colors/vyn_preset_registry.dart';
import '../../../../design_system/colors/vyn_theme_preset.dart';
import '../../../library/domain/entities/library_entities.dart';
import '../../domain/entities/settings_appearance.dart';
import '../../domain/entities/settings_preferences.dart';
import '../../domain/entities/settings_tab.dart';
import '../../domain/repositories/settings_repository.dart';
import '../../domain/services/settings_backup.dart';
import '../../domain/services/settings_legacy_ron.dart';
import '../../domain/services/settings_updates.dart';
import 'theme_library.dart';

@immutable
class SettingsUiState {
  const SettingsUiState({
    required this.snapshot,
    this.selectedTab = SettingsTabKind.account,
    this.mobileShowingDetail = false,
    this.searchQuery = '',
    this.pendingSignOutConfirmation = false,
    this.noticeMessage,
    this.errorMessage,
    this.lastLegacyMigrationReport,
    this.lastUpdateEvaluation,
  });

  final SettingsSnapshotEntity snapshot;
  final SettingsTabKind selectedTab;
  final bool mobileShowingDetail;
  final String searchQuery;
  final bool pendingSignOutConfirmation;
  final String? noticeMessage;
  final String? errorMessage;
  final LegacyRonMigrationReport? lastLegacyMigrationReport;
  final UpdateEvaluationResult? lastUpdateEvaluation;

  SettingsUiState copyWith({
    SettingsSnapshotEntity? snapshot,
    SettingsTabKind? selectedTab,
    bool? mobileShowingDetail,
    String? searchQuery,
    bool? pendingSignOutConfirmation,
    String? noticeMessage,
    bool clearNotice = false,
    String? errorMessage,
    bool clearError = false,
    LegacyRonMigrationReport? lastLegacyMigrationReport,
    bool clearLegacyMigrationReport = false,
    UpdateEvaluationResult? lastUpdateEvaluation,
    bool clearUpdateEvaluation = false,
  }) {
    return SettingsUiState(
      snapshot: snapshot ?? this.snapshot,
      selectedTab: selectedTab ?? this.selectedTab,
      mobileShowingDetail: mobileShowingDetail ?? this.mobileShowingDetail,
      searchQuery: searchQuery ?? this.searchQuery,
      pendingSignOutConfirmation:
          pendingSignOutConfirmation ?? this.pendingSignOutConfirmation,
      noticeMessage: clearNotice ? null : (noticeMessage ?? this.noticeMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      lastLegacyMigrationReport: clearLegacyMigrationReport
          ? null
          : (lastLegacyMigrationReport ?? this.lastLegacyMigrationReport),
      lastUpdateEvaluation: clearUpdateEvaluation
          ? null
          : (lastUpdateEvaluation ?? this.lastUpdateEvaluation),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SettingsUiState &&
          other.snapshot == snapshot &&
          other.selectedTab == selectedTab &&
          other.mobileShowingDetail == mobileShowingDetail &&
          other.searchQuery == searchQuery &&
          other.pendingSignOutConfirmation == pendingSignOutConfirmation &&
          other.noticeMessage == noticeMessage &&
          other.errorMessage == errorMessage &&
          other.lastLegacyMigrationReport == lastLegacyMigrationReport &&
          other.lastUpdateEvaluation == lastUpdateEvaluation;

  @override
  int get hashCode => Object.hash(
    snapshot,
    selectedTab,
    mobileShowingDetail,
    searchQuery,
    pendingSignOutConfirmation,
    noticeMessage,
    errorMessage,
    lastLegacyMigrationReport,
    lastUpdateEvaluation,
  );
}

/// Side-effect hooks keeping the controller free of provider lookups.
class SettingsEffects {
  const SettingsEffects({
    required this.syncLibraryIdentity,
    required this.applyPlayback,
    required this.applyNowPlayingAppearance,
    required this.applyAppearance,
    required this.applyAppIcon,
    required this.signInWithCookie,
    required this.signOutCore,
  });

  final Future<void> Function(LibraryAccountIdentity identity)
  syncLibraryIdentity;
  final void Function(PlaybackSettingsEntity playback) applyPlayback;
  final void Function(NowPlayingAppearancePrefsEntity prefs)
  applyNowPlayingAppearance;
  final void Function(
    AppearanceSettingsEntity appearance,
    List<VynThemePreset> customPresets,
  )
  applyAppearance;
  final Future<AppIconApplyStatus> Function(AppIconOptionEntity option)
  applyAppIcon;

  /// Cookie sign-in seam: hands a raw Google `Cookie` header to the Rust core.
  final Future<AccountStatusEntity> Function(String cookie) signInWithCookie;

  /// Clears the persisted core-side cookie session on sign-out.
  final Future<void> Function() signOutCore;
}

class SettingsController extends StateNotifier<SettingsUiState> {
  SettingsController({
    required SettingsRepository repository,
    required SettingsSnapshotEntity initialSnapshot,
    required AccountAuthEntitlement entitlement,
    required SettingsEffects effects,
  }) : _repository = repository,
       _effects = effects,
       _entitlement = entitlement,
       _lastPersistedSnapshot = initialSnapshot.copyWith(
         account: initialSnapshot.account.copyWith(
           entitlement: entitlement,
         ),
       ),
       super(
         SettingsUiState(
           snapshot: initialSnapshot.copyWith(
             account: initialSnapshot.account.copyWith(
               entitlement: entitlement,
             ),
           ),
         ),
       );

  final SettingsRepository _repository;
  final SettingsEffects _effects;
  final AccountAuthEntitlement _entitlement;
  SettingsSnapshotEntity _lastPersistedSnapshot;
  int _mutationSeq = 0;
  Future<void> _persistChain = Future<void>.value();

  // ---- Navigation ----------------------------------------------------------

  void selectTab(SettingsTabKind tab) {
    final spec = SettingsTabCatalog.of(tab);
    state = state.copyWith(
      selectedTab: tab,
      mobileShowingDetail: true,
      clearError: true,
      clearNotice: true,
    );
    if (!spec.isAvailableOnMobile) {
      state = state.copyWith(noticeMessage: spec.mobilePolicyNote);
    }
  }

  void backToCategoryList() {
    state = state.copyWith(mobileShowingDetail: false);
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void dismissNotice() {
    state = state.copyWith(clearNotice: true, clearError: true);
  }

  // ---- Persistence ---------------------------------------------------------

  Future<bool> _commit(
    SettingsSnapshotEntity next, {
    String? notice,
  }) {
    final seq = ++_mutationSeq;
    state = state.copyWith(snapshot: next, clearError: true);

    Future<bool> perform() async {
      try {
        final saved = await _repository.saveSnapshot(next);
        if (!mounted) return false;
        _lastPersistedSnapshot = saved;
        if (seq == _mutationSeq) {
          state = state.copyWith(snapshot: saved, noticeMessage: notice);
        }
        return true;
      } catch (_) {
        if (!mounted) return false;
        if (seq == _mutationSeq) {
          state = state.copyWith(
            snapshot: _lastPersistedSnapshot,
            errorMessage:
                'Could not save settings. Your previous choice was kept.',
          );
        }
        return false;
      }
    }

    final result = _persistChain.then((_) => perform());
    _persistChain = result.then((_) {});
    return result;
  }

  // ---- Account -------------------------------------------------------------

  /// Completes sign-in ONLY when an authorized official OAuth flow is
  /// configured. Never stores tokens; never touches Device-local saves.
  Future<bool> signIn({
    required String displayName,
    required String handle,
    required String accountId,
  }) async {
    if (_entitlement != AccountAuthEntitlement.authorizedOfficialOAuth) {
      state = state.copyWith(
        errorMessage:
            'Sign-in is unavailable: official OAuth is not configured in this build.',
      );
      return false;
    }
    if (accountId.trim().isEmpty) {
      state = state.copyWith(errorMessage: 'Sign-in did not return an account.');
      return false;
    }
    final account = state.snapshot.account.copyWith(
      status: AccountSessionStatusKind.signedIn,
      displayName: displayName,
      handle: handle,
      accountId: accountId,
      entitlementNote:
          'Signed in through official OAuth. Raw tokens and cookies are '
          'never shown or stored in app preferences.',
    );
    final ok = await _commit(
      state.snapshot.copyWith(account: account),
      notice: 'Signed in as $handle. Device-local saves were not uploaded.',
    );
    if (ok) {
      await _effects.syncLibraryIdentity(
        LibraryAccountIdentity(
          status: AccountSessionStatus.signedIn,
          displayName: displayName,
          handle: handle,
          accountId: accountId,
        ),
      );
    }
    return ok;
  }

  /// Entry point used by the Account pane's OAuth button. The native OAuth
  /// host flow has not returned an account yet, so Vyn never fabricates an
  /// identity here; only a real OAuth result passed to [signIn] completes it.
  void requestOfficialOAuthSignIn() {
    if (_entitlement != AccountAuthEntitlement.authorizedOfficialOAuth) {
      state = state.copyWith(
        errorMessage:
            'Sign-in is unavailable: official OAuth is not configured in this build.',
      );
      return;
    }
    state = state.copyWith(
      errorMessage:
          'Official OAuth host flow has not returned an account yet. No '
          'session was created.',
    );
  }

  void requestSignOut() {
    if (!state.snapshot.account.isSignedIn) return;
    state = state.copyWith(pendingSignOutConfirmation: true);
  }

  /// Signs in with a harvested Google session cookie (Aeri-style flow).
  /// The Rust core validates the `SAPISID` cookie and persists the session;
  /// UI state mirrors the result. Raw cookies never enter app preferences.
  Future<bool> signInWithCookie(String cookie) async {
    if (cookie.trim().isEmpty) {
      state = state.copyWith(
        errorMessage: 'Paste the full Cookie header first.',
      );
      return false;
    }
    final AccountStatusEntity status;
    try {
      status = await _effects.signInWithCookie(cookie);
    } on AppFailure catch (failure) {
      state = state.copyWith(errorMessage: failure.message);
      return false;
    }
    if (!status.signedIn) {
      state = state.copyWith(errorMessage: 'cookie sign-in rejected');
      return false;
    }
    final account = state.snapshot.account.copyWith(
      status: AccountSessionStatusKind.signedIn,
      displayName: status.displayName,
      handle: status.handle,
      accountId: status.accountId,
      entitlementNote:
          'Signed in with a Google session cookie. Raw cookies stay in the '
          'app-private data directory and never appear in app preferences.',
    );
    final ok = await _commit(
      state.snapshot.copyWith(account: account),
      notice: 'Signed in. Device-local saves were not uploaded.',
    );
    if (ok) {
      await _effects.syncLibraryIdentity(
        LibraryAccountIdentity(
          status: AccountSessionStatus.signedIn,
          displayName: status.displayName,
          handle: status.handle,
          accountId: status.accountId ?? '',
        ),
      );
    }
    return ok;
  }

  void cancelSignOut() {
    state = state.copyWith(pendingSignOutConfirmation: false);
  }

  Future<void> confirmSignOut() async {
    if (!state.pendingSignOutConfirmation) return;
    final account = SettingsAccountEntity.signedOut(
      entitlement: _entitlement,
    );
    state = state.copyWith(pendingSignOutConfirmation: false);
    final ok = await _commit(
      state.snapshot.copyWith(account: account),
      notice: 'Signed out. Device-local saves stay on this device.',
    );
    if (ok) {
      try {
        await _effects.signOutCore();
      } on AppFailure {
        // Core may be uninitialized; UI sign-out still stands.
      }
      await _effects.syncLibraryIdentity(
        const LibraryAccountIdentity.signedOut(),
      );
    }
  }

  // ---- Playback ------------------------------------------------------------

  Future<void> updatePlayback(PlaybackSettingsEntity playback) async {
    final ok = await _commit(state.snapshot.copyWith(playback: playback));
    if (ok) _effects.applyPlayback(state.snapshot.playback);
  }

  Future<void> setCrossfade(int seconds) => updatePlayback(
    state.snapshot.playback.copyWith(crossfadeSeconds: seconds),
  );

  Future<void> setGapless(bool v) =>
      updatePlayback(state.snapshot.playback.copyWith(gaplessPlayback: v));

  Future<void> setDataSaver(bool v) =>
      updatePlayback(state.snapshot.playback.copyWith(dataSaverEnabled: v));

  Future<void> setMeteredQuality(MeteredQualityPolicy v) =>
      updatePlayback(state.snapshot.playback.copyWith(meteredQuality: v));

  Future<void> setSkipSilence(bool v) =>
      updatePlayback(state.snapshot.playback.copyWith(skipSilence: v));

  Future<void> setKeepScreenOn(bool v) =>
      updatePlayback(state.snapshot.playback.copyWith(keepScreenOn: v));

  // ---- Content -------------------------------------------------------------

  Future<void> setHideExplicit(bool v) => _commit(
    state.snapshot.copyWith(
      content: state.snapshot.content.copyWith(hideExplicitContent: v),
    ),
  );

  Future<void> hideTrack(String id) {
    final c = state.snapshot.content;
    if (id.trim().isEmpty || c.hiddenTrackIds.contains(id)) {
      return Future.value();
    }
    return _commit(
      state.snapshot.copyWith(
        content: c.copyWith(hiddenTrackIds: [...c.hiddenTrackIds, id]),
      ),
    );
  }

  Future<void> unhideTrack(String id) {
    final c = state.snapshot.content;
    return _commit(
      state.snapshot.copyWith(
        content: c.copyWith(
          hiddenTrackIds: c.hiddenTrackIds.where((e) => e != id).toList(),
        ),
      ),
    );
  }

  Future<void> hideArtist(String id) {
    final c = state.snapshot.content;
    if (id.trim().isEmpty || c.hiddenArtistIds.contains(id)) {
      return Future.value();
    }
    return _commit(
      state.snapshot.copyWith(
        content: c.copyWith(hiddenArtistIds: [...c.hiddenArtistIds, id]),
      ),
    );
  }

  Future<void> unhideArtist(String id) {
    final c = state.snapshot.content;
    return _commit(
      state.snapshot.copyWith(
        content: c.copyWith(
          hiddenArtistIds: c.hiddenArtistIds.where((e) => e != id).toList(),
        ),
      ),
    );
  }

  // ---- General -------------------------------------------------------------

  Future<void> setLanguage(String code) {
    final known = InterfaceLanguageOption.supported.any((o) => o.code == code);
    if (!known) return Future.value();
    return _commit(
      state.snapshot.copyWith(
        general: state.snapshot.general.copyWith(languageCode: code),
      ),
    );
  }

  Future<void> setSpeedDial(bool v) => _commit(
    state.snapshot.copyWith(
      general: state.snapshot.general.copyWith(speedDialEnabled: v),
    ),
  );

  Future<void> setHomeSectionVisible(String id, bool visible) {
    final g = state.snapshot.general;
    return _commit(
      state.snapshot.copyWith(
        general: g.copyWith(
          homeSections: [
            for (final s in g.homeSections)
              s.id == id ? s.copyWith(visible: visible) : s,
          ],
        ),
      ),
    );
  }

  Future<void> moveHomeSection(String id, int delta) {
    final g = state.snapshot.general;
    final list = [...g.homeSections];
    final from = list.indexWhere((s) => s.id == id);
    final to = from + delta;
    if (from < 0 || to < 0 || to >= list.length) return Future.value();
    final item = list.removeAt(from);
    list.insert(to, item);
    return _commit(
      state.snapshot.copyWith(general: g.copyWith(homeSections: list)),
    );
  }

  // ---- Connections ---------------------------------------------------------

  /// Honest: refuses unless the service is actually authorized.
  void requestConnect(ConnectionServiceKind kind) {
    final matches = state.snapshot.connections.where((c) => c.kind == kind);
    if (matches.isEmpty) {
      state = state.copyWith(
        errorMessage:
            '$kind is unavailable: this build has no authorized connection '
            'for it.',
      );
      return;
    }
    final svc = matches.first;
    if (svc.status == ConnectionServiceStatus.unconfiguredUnavailable) {
      state = state.copyWith(
        errorMessage: '${svc.name} is unavailable: ${svc.statusReason}',
      );
      return;
    }
    state = state.copyWith(
      errorMessage: '${svc.name} needs an authorized sign-in flow first.',
    );
  }

  // ---- Now Playing appearance ---------------------------------------------

  Future<void> updateNowPlayingAppearance(
    NowPlayingAppearancePrefsEntity prefs,
  ) async {
    final ok = await _commit(
      state.snapshot.copyWith(nowPlayingAppearance: prefs),
    );
    if (ok) _effects.applyNowPlayingAppearance(prefs);
  }

  Future<void> setHideSecondaryMetadata(bool value) =>
      updateNowPlayingAppearance(
        state.snapshot.nowPlayingAppearance.copyWith(
          hideSecondaryMetadata: value,
        ),
      );

  Future<void> setWrapLongTitles(bool value) => updateNowPlayingAppearance(
    state.snapshot.nowPlayingAppearance.copyWith(wrapLongTitles: value),
  );

  Future<void> setShowPlaybackSource(bool value) => updateNowPlayingAppearance(
    state.snapshot.nowPlayingAppearance.copyWith(showPlaybackSource: value),
  );

  Future<void> setCompactDensity(bool value) => updateNowPlayingAppearance(
    state.snapshot.nowPlayingAppearance.copyWith(compactDensity: value),
  );

  // ---- Appearance & Themes -------------------------------------------------

  Future<bool> _updateAppearance(
    AppearanceSettingsEntity appearance, {
    String? notice,
  }) async {
    final ok = await _commit(
      state.snapshot.copyWith(appearance: appearance),
      notice: notice,
    );
    if (ok) {
      _effects.applyAppearance(
        appearance,
        ThemeLibrary.customPresets(appearance.customThemeJson),
      );
    }
    return ok;
  }

  Future<void> updateAppearance(AppearanceSettingsEntity appearance) =>
      _updateAppearance(appearance);

  Future<void> setThemePreset(String id) async {
    final appearance = state.snapshot.appearance;
    final isBundled = VynPresetRegistry.bundledPresetIds.contains(id);
    final isCustom = ThemeLibrary.customPresets(
      appearance.customThemeJson,
    ).any((preset) => preset.id == id);
    if (!isBundled && !isCustom) {
      state = state.copyWith(
        errorMessage: 'Theme "$id" is not installed in this build.',
      );
      return;
    }
    if (appearance.selectedThemePresetId == id) return;
    await _updateAppearance(
      appearance.copyWith(selectedThemePresetId: id),
      notice: 'Theme changed to $id.',
    );
  }

  Future<void> setFontOverride(SettingsFontChoice? font) => _updateAppearance(
    state.snapshot.appearance.copyWith(
      fontOverride: font,
      clearFontOverride: font == null,
    ),
  );

  Future<void> setBrightnessMode(SettingsBrightnessMode mode) =>
      _updateAppearance(state.snapshot.appearance.copyWith(brightnessMode: mode));

  Future<void> setReducedTransparency(bool enabled) => _updateAppearance(
    state.snapshot.appearance.copyWith(reducedTransparency: enabled),
  );

  Future<void> setHighContrast(bool enabled) => _updateAppearance(
    state.snapshot.appearance.copyWith(highContrast: enabled),
  );

  Future<void> setReduceMotion(bool enabled) => _updateAppearance(
    state.snapshot.appearance.copyWith(reduceMotion: enabled),
  );

  Future<void> setAnimationSpeed(double speed) => _updateAppearance(
    state.snapshot.appearance.copyWith(animationSpeed: speed),
  );

  Future<void> setAppFontScale(double scale) => _updateAppearance(
    state.snapshot.appearance.copyWith(appFontScale: scale),
  );

  /// Validates and stores a custom theme JSON payload losslessly.
  ///
  /// Importing an existing custom ID replaces (edits) that custom theme while
  /// keeping every field and unknown value intact.
  Future<bool> importCustomTheme(String rawJson, {bool select = true}) async {
    final validation = ThemeLibrary.validateImport(rawJson);
    if (!validation.isAccepted) {
      state = state.copyWith(
        errorMessage: validation.error,
        clearNotice: true,
      );
      return false;
    }
    final preset = validation.preset!;
    final appearance = state.snapshot.appearance;
    final custom = <String>[];
    var replaced = false;
    for (final existing in appearance.customThemeJson) {
      final parsed = VynThemePreset.tryParseJsonString(existing);
      if (parsed?.id == preset.id) {
        replaced = true;
        continue;
      }
      custom.add(existing);
    }
    if (!replaced && custom.length >= ThemeLibrary.maxCustomThemes) {
      state = state.copyWith(
        errorMessage:
            'Custom theme limit reached (${ThemeLibrary.maxCustomThemes}). '
            'Delete an existing custom theme before importing another.',
        clearNotice: true,
      );
      return false;
    }
    custom.add(validation.canonicalJson!);
    final next = appearance.copyWith(
      customThemeJson: custom,
      selectedThemePresetId: select
          ? preset.id
          : appearance.selectedThemePresetId,
    );
    return _updateAppearance(
      next,
      notice:
          '${replaced ? 'Updated' : 'Imported'} custom theme "${preset.name}" '
          '(${preset.id}).',
    );
  }

  /// Deletes a custom theme and falls back to `ytm-rs` if it was active.
  Future<bool> deleteCustomTheme(String id) async {
    final appearance = state.snapshot.appearance;
    final custom = <String>[];
    var removed = false;
    for (final existing in appearance.customThemeJson) {
      final parsed = VynThemePreset.tryParseJsonString(existing);
      if (parsed?.id == id) {
        removed = true;
        continue;
      }
      custom.add(existing);
    }
    if (!removed) return false;
    final next = appearance.copyWith(
      customThemeJson: custom,
      selectedThemePresetId:
          appearance.selectedThemePresetId == id
          ? AppearanceSettingsEntity.defaultThemePresetId
          : appearance.selectedThemePresetId,
    );
    return _updateAppearance(
      next,
      notice: 'Deleted custom theme "$id".',
    );
  }

  // ---- App Icon ------------------------------------------------------------

  /// Switches the OS launcher icon through [SettingsEffects.applyAppIcon].
  ///
  /// Persists first, applies natively, and rolls the persisted selection back
  /// to the previous icon if the platform host is unsupported or fails.
  Future<bool> applyAppIcon(String rawId) async {
    final option = AppIconCatalog.byId(rawId);
    if (option == null) {
      state = state.copyWith(
        errorMessage: 'Unknown app icon "$rawId".',
        clearNotice: true,
      );
      return false;
    }
    final previous = state.snapshot.selectedAppIconId;
    final nextAlias = option.androidAlias;
    if (previous == nextAlias) {
      state = state.copyWith(
        noticeMessage: '${option.displayName} is already the active app icon.',
        clearError: true,
      );
      return true;
    }
    final saved = await _commit(
      state.snapshot.copyWith(selectedAppIconId: nextAlias),
    );
    if (!saved) return false;

    AppIconApplyStatus status;
    try {
      status = await _effects.applyAppIcon(option);
    } catch (_) {
      status = AppIconApplyStatus.failed;
    }
    if (status == AppIconApplyStatus.applied ||
        status == AppIconApplyStatus.alreadyApplied) {
      state = state.copyWith(
        noticeMessage: 'Home Screen icon changed to ${option.displayName}.',
        clearError: true,
      );
      return true;
    }

    // Native switch was unsupported/failed: restore the previous selection.
    final restored = await _commit(
      state.snapshot.copyWith(selectedAppIconId: previous),
    );
    state = state.copyWith(
      errorMessage: !restored
          ? 'Could not change the Home Screen icon, and the saved selection '
                'could not be restored either. Try again.'
          : status == AppIconApplyStatus.unsupported
          ? 'Alternate app icons are not supported by this platform host. '
                'Your previous icon was kept.'
          : 'Could not change the Home Screen icon. Your previous icon was kept.',
      clearNotice: true,
    );
    return false;
  }

  // ---- Backup & Restore ----------------------------------------------------

  /// Exports the current snapshot as a versioned, checksummed, secret-free
  /// backup envelope (never contains account tokens or cookies).
  String exportSettingsBackup() => SettingsBackupCodec.encode(state.snapshot);

  /// Restores a backup envelope. Idempotent: restoring the same backup twice
  /// leaves the state identical. Rejects (honestly, without partial apply) on
  /// bad JSON, wrong app, future schema version, or checksum mismatch.
  Future<bool> importSettingsBackup(String source) async {
    final result = SettingsBackupCodec.decode(source);
    return switch (result) {
      SettingsBackupAccepted(:final snapshot, :final schemaVersion) =>
        _applyRestored(snapshot,
            notice:
                'Restored settings backup (schema v$schemaVersion). '
                'Account sign-in was not part of the backup.'),
      SettingsBackupRejected(:final reason) => _rejectImport(reason),
    };
  }

  /// Imports a legacy eframe `app.ron` settings file, producing an honest
  /// per-category [LegacyRonMigrationReport] and requiring re-authentication
  /// whenever legacy session/auth keys are detected (never transfers legacy
  /// cookies/tokens across sandboxes).
  Future<bool> importLegacyAppRon(String source) async {
    final report = SettingsLegacyRonAdapter.migrate(source);
    if (report == null) {
      return _rejectImport(
        'Could not read this legacy app.ron file: no recognizable settings.',
      );
    }
    final ok = await _applyRestored(
      report.snapshot,
      notice: report.summaryMessage,
    );
    if (!ok) return false;
    state = state.copyWith(lastLegacyMigrationReport: report);
    return true;
  }

  Future<bool> _applyRestored(
    SettingsSnapshotEntity restored, {
    required String notice,
  }) async {
    // The backup never carries secrets: the live account stays authoritative.
    final next = restored.copyWith(account: state.snapshot.account);
    final ok = await _commit(next, notice: notice);
    if (!ok) return false;
    // Apply effects from the snapshot that was just committed, not from a
    // possibly newer state a concurrent mutation may have produced.
    _effects.applyPlayback(next.playback);
    _effects.applyNowPlayingAppearance(next.nowPlayingAppearance);
    _effects.applyAppearance(
      next.appearance,
      ThemeLibrary.customPresets(next.appearance.customThemeJson),
    );
    return true;
  }

  Future<bool> _rejectImport(String reason) async {
    state = state.copyWith(errorMessage: reason, clearNotice: true);
    return false;
  }

  /// Toggles the strictly opt-in weekly scheduled backup (§11.1).
  Future<void> setAutoWeeklyBackup(bool enabled) => _commit(
    state.snapshot.copyWith(autoWeeklyBackupEnabled: enabled),
    notice: enabled
        ? 'Weekly settings backup enabled.'
        : 'Weekly settings backup disabled.',
  );

  // ---- Updates --------------------------------------------------------------

  /// Evaluates [candidate] against [environment] enforcing Store vs Sideload
  /// labeling, ABI/min-OS compatibility, stable vs pre-release filtering,
  /// dismiss-once vs manual-check rules, and hard downgrade blocking.
  UpdateEvaluationResult checkForUpdates({
    required DeviceUpdateEnvironment environment,
    required ReleaseCandidateEntity? candidate,
    required bool isManualCheck,
  }) {
    final result = UpdatePolicyEvaluator.evaluate(
      environment: environment,
      candidate: candidate,
      preReleaseOptIn: state.snapshot.preReleaseUpdatesOptIn,
      dismissedVersion: state.snapshot.dismissedUpdateVersion,
      isManualCheck: isManualCheck,
    );
    state = state.copyWith(lastUpdateEvaluation: result);
    return result;
  }

  /// Dismisses the update notice for [version] once (never again auto-shown
  /// for that version; a manual check still surfaces it).
  Future<void> dismissUpdate(String version) => _commit(
    state.snapshot.copyWith(dismissedUpdateVersion: version),
  );

  /// Clears a once-dismissed update notice so it can surface again.
  Future<void> clearUpdateDismissal() => _commit(
    state.snapshot.copyWith(clearDismissedUpdateVersion: true),
  );

  Future<void> setPreReleaseUpdatesOptIn(bool enabled) => _commit(
    state.snapshot.copyWith(preReleaseUpdatesOptIn: enabled),
    notice: enabled
        ? 'Pre-release updates enabled.'
        : 'Pre-release updates disabled.',
  );
}
