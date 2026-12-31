import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/domain/entities/library_entities.dart';
import '../../domain/entities/settings_preferences.dart';
import '../../domain/entities/settings_tab.dart';
import '../../domain/repositories/settings_repository.dart';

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
  });

  final SettingsSnapshotEntity snapshot;
  final SettingsTabKind selectedTab;
  final bool mobileShowingDetail;
  final String searchQuery;
  final bool pendingSignOutConfirmation;
  final String? noticeMessage;
  final String? errorMessage;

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
          other.errorMessage == errorMessage;

  @override
  int get hashCode => Object.hash(
    snapshot,
    selectedTab,
    mobileShowingDetail,
    searchQuery,
    pendingSignOutConfirmation,
    noticeMessage,
    errorMessage,
  );
}

/// Side-effect hooks keeping the controller free of provider lookups.
class SettingsEffects {
  const SettingsEffects({
    required this.syncLibraryIdentity,
    required this.applyPlayback,
    required this.applyNowPlayingAppearance,
  });

  final Future<void> Function(LibraryAccountIdentity identity)
  syncLibraryIdentity;
  final void Function(PlaybackSettingsEntity playback) applyPlayback;
  final void Function(NowPlayingAppearancePrefsEntity prefs)
  applyNowPlayingAppearance;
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
}
