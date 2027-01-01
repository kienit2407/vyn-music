import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/bridge/core_gateway.dart';

/// Immutable UI state for the Spotify → YouTube Music transfer page.
class SpotifyTransferUiState {
  const SpotifyTransferUiState({
    this.account = const SpotifyAccountEntity.signedOut(),
    this.job,
    this.resumable,
    this.lookup,
    this.selectedSourceId,
    this.destKind = 'playlist',
    this.destName = '',
    this.syncEnabled = false,
    this.busy = false,
    this.error,
  });

  final SpotifyAccountEntity account;
  final TransferJobEntity? job;
  final TransferResumableEntity? resumable;
  final TransferLookupEntity? lookup;

  /// The chosen source: a playlist id, or `'liked'`.
  final String? selectedSourceId;
  final String destKind;
  final String destName;

  /// Keeps the created YouTube Music playlist in sync with the Spotify source.
  final bool syncEnabled;
  final bool busy;
  final String? error;

  SpotifyTransferUiState copyWith({
    SpotifyAccountEntity? account,
    TransferJobEntity? job,
    bool clearJob = false,
    TransferResumableEntity? resumable,
    bool clearResumable = false,
    TransferLookupEntity? lookup,
    bool clearLookup = false,
    String? selectedSourceId,
    bool clearSource = false,
    String? destKind,
    String? destName,
    bool? syncEnabled,
    bool? busy,
    String? error,
    bool clearError = false,
  }) {
    return SpotifyTransferUiState(
      account: account ?? this.account,
      job: clearJob ? null : (job ?? this.job),
      resumable: clearResumable ? null : (resumable ?? this.resumable),
      lookup: clearLookup ? null : (lookup ?? this.lookup),
      selectedSourceId:
          clearSource ? null : (selectedSourceId ?? this.selectedSourceId),
      destKind: destKind ?? this.destKind,
      destName: destName ?? this.destName,
      syncEnabled: syncEnabled ?? this.syncEnabled,
      busy: busy ?? this.busy,
      error: clearError ? null : (error ?? this.error),
    );
  }
}
/// Drives the Spotify → YouTube Music transfer page against the Rust core.
class SpotifyTransferController extends StateNotifier<SpotifyTransferUiState> {
  SpotifyTransferController({required CoreGateway gateway})
      : _gateway = gateway,
        super(const SpotifyTransferUiState()) {
    unawaited(load());
  }

  final CoreGateway _gateway;
  Timer? _poll;

  @override
  void dispose() {
    _cancelPoll();
    super.dispose();
  }

  void _cancelPoll() {
    _poll?.cancel();
    _poll = null;
  }

  /// Reads the account, job, resumable and lookup state, and polls while
  /// something is in flight.
  Future<void> load() async {
    await _refreshAccount();
    if (!mounted) return;
    await _refreshJob();
    if (!mounted) return;
    _schedulePoll();
  }

  Future<void> _refreshAccount() async {
    try {
      final account = await _gateway.spotifyAccount();
      if (!mounted) return;
      state = state.copyWith(account: account, clearError: true);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(error: '$e');
    }
  }

  Future<void> _refreshJob() async {
    try {
      final job = await _gateway.transferJob();
      if (!mounted) return;
      final resumable = await _gateway.transferResumable();
      if (!mounted) return;
      final lookupLink = state.lookup?.link;
      final lookup = lookupLink == null
          ? null
          : await _gateway.spotifyLookup(lookupLink);
      if (!mounted) return;
      state = state.copyWith(
        job: job,
        clearJob: job == null,
        resumable: resumable,
        clearResumable: resumable == null,
        lookup: lookup,
      );
    } catch (_) {
      // The page keeps showing the last known state.
    }
  }

  void _schedulePoll() {
    _cancelPoll();
    if (!mounted) return;
    final job = state.job;
    final account = state.account;
    final inFlight = (job?.running ?? false) ||
        account.loading ||
        (state.lookup != null &&
            state.lookup!.entry == null &&
            state.lookup!.error == null);
    if (!inFlight) return;
    _poll = Timer(const Duration(milliseconds: 700), () async {
      if (!mounted) return;
      await _refreshJob();
      if (!mounted) return;
      if (state.account.loading) await _refreshAccount();
      if (mounted) _schedulePoll();
    });
  }

  /// Saves the pasted `sp_dc` cookie and reloads the account.
  Future<void> setCookie(String cookie) async {
    if (!mounted) return;
    state = state.copyWith(busy: true, clearError: true);
    try {
      final account = await _gateway.spotifySetCookie(cookie);
      if (!mounted) return;
      state = state.copyWith(account: account, busy: false);
      _schedulePoll();
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(busy: false, error: '$e');
    }
  }

  /// Clears the Spotify sign-in.
  Future<void> signOutSpotify() async {
    if (!mounted) return;
    _cancelPoll();
    state = state.copyWith(busy: true, clearError: true);
    try {
      final account = await _gateway.spotifySetCookie(null);
      if (!mounted) return;
      state = state.copyWith(
        account: account,
        busy: false,
        clearSource: true,
        clearJob: true,
        clearResumable: true,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(busy: false, error: '$e');
    }
  }

  void selectSource(String? id) {
    if (id == null) {
      state = state.copyWith(clearSource: true);
      return;
    }
    var nextDestName = state.destName;
    if (nextDestName.trim().isEmpty) {
      for (final entry in state.account.library) {
        if (entry.id == id) {
          nextDestName = entry.name;
          break;
        }
      }
      if (nextDestName.trim().isEmpty && state.lookup?.entry?.id == id) {
        nextDestName = state.lookup!.entry!.name;
      }
    }
    state = state.copyWith(selectedSourceId: id, destName: nextDestName);
  }

  void setDest({required String kind, String name = ''}) {
    state = state.copyWith(destKind: kind, destName: name);
  }

  void setDestName(String name) {
    state = state.copyWith(destName: name);
  }

  void toggleSyncEnabled() {
    state = state.copyWith(syncEnabled: !state.syncEnabled);
  }

  /// Looks up a pasted public playlist link (works even when signed out) and
  /// automatically selects it once resolved.
  Future<void> lookupLink(String link) async {
    if (!mounted) return;
    if (link.trim().isEmpty) {
      state = state.copyWith(clearLookup: true);
      return;
    }
    try {
      final lookup = await _gateway.spotifyLookup(link.trim());
      if (!mounted) return;
      final resolved = lookup?.entry;
      state = state.copyWith(
        lookup: lookup,
        selectedSourceId: resolved?.id ?? state.selectedSourceId,
        destName: (resolved != null && state.destName.trim().isEmpty)
            ? resolved.name
            : state.destName,
      );
      _schedulePoll();
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(error: '$e');
    }
  }

  /// Starts or resumes a transfer. When [resume] is `true` and a saved
  /// [TransferResumableEntity] exists, resumes directly from its saved source
  /// and destination without requiring the user to re-pick them.
  Future<void> start({bool resume = false}) async {
    if (!mounted) return;
    final resumable = state.resumable;
    final String? sourceId;
    final String sourceKind;
    final String destKind;
    final String? destName;

    if (resume && resumable != null) {
      sourceId = resumable.sourceId;
      sourceKind = resumable.sourceKind;
      destKind = resumable.destKind;
      destName = resumable.destKind == 'playlist'
          ? (resumable.destName ?? resumable.name)
          : null;
    } else {
      sourceId = state.selectedSourceId;
      if (sourceId == null) return;
      if (state.destKind == 'playlist' && state.destName.trim().isEmpty) return;
      sourceKind = sourceId == 'liked' ? 'liked' : 'playlist';
      destKind = state.destKind;
      destName = state.destKind == 'playlist' ? state.destName.trim() : null;
    }

    state = state.copyWith(busy: true, clearError: true);
    try {
      await _gateway.transferStart(
        sourceKind: sourceKind,
        sourceId: sourceId,
        destKind: destKind,
        destName: destName,
        resume: resume,
      );
      if (!mounted) return;
      state = state.copyWith(busy: false);
      await _refreshJob();
      if (!mounted) return;
      _schedulePoll();
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(busy: false, error: '$e');
    }
  }

  Future<void> decide({
    required int index,
    required String decision,
    int? pick,
  }) async {
    try {
      await _gateway.transferDecide(
          index: index, decision: decision, pick: pick);
      if (!mounted) return;
      await _refreshJob();
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(error: '$e');
    }
  }

  Future<void> setPaused(bool paused) async {
    try {
      await _gateway.transferSetPaused(paused);
      if (!mounted) return;
      await _refreshJob();
      if (!mounted) return;
      _schedulePoll();
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(error: '$e');
    }
  }

  Future<void> cancel() async {
    try {
      await _gateway.transferCancel();
      if (!mounted) return;
      await _refreshJob();
      if (!mounted) return;
      _schedulePoll();
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(error: '$e');
    }
  }

  Future<void> finishReview() async {
    try {
      await _gateway.transferFinishReview();
      if (!mounted) return;
      await _refreshJob();
      if (!mounted) return;
      _schedulePoll();
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(error: '$e');
    }
  }

  Future<void> dismiss() async {
    try {
      _cancelPoll();
      await _gateway.transferDismiss();
      if (!mounted) return;
      state = state.copyWith(clearJob: true);
      await _refreshJob();
      if (!mounted) return;
      _schedulePoll();
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(error: '$e');
    }
  }

  Future<void> discardResumable() async {
    final r = state.resumable;
    if (r == null) return;
    try {
      await _gateway.transferDiscard(
          sourceKind: r.sourceKind, sourceId: r.sourceId);
      if (!mounted) return;
      state = state.copyWith(clearResumable: true);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(error: '$e');
    }
  }
}
