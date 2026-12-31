import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/app_failure.dart';
import '../../domain/entities/playback_state.dart';
import '../../domain/usecases/player_usecases.dart';

/// Revision-fenced snapshot of a recently removed queue item so Undo can safely
/// restore the exact previous track metadata via the single owner only if the
/// queue has not diverged (`expectedRevision` guard).
@immutable
class RemovedQueueRecord {
  const RemovedQueueRecord({
    required this.item,
    required this.previousQueue,
    required this.previousIndex,
    required this.expectedRevision,
  });

  final QueueItemEntity item;
  final List<TrackEntity> previousQueue;
  final int previousIndex;

  /// Post-removal owner revision required for Undo to avoid clobbering newer edits.
  final int? expectedRevision;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RemovedQueueRecord &&
          other.item == item &&
          other.previousIndex == previousIndex &&
          other.expectedRevision == expectedRevision &&
          listEquals(other.previousQueue, previousQueue);

  @override
  int get hashCode => Object.hash(
    item,
    previousIndex,
    expectedRevision,
    Object.hashAll(previousQueue),
  );
}

/// UI action state for playback mutations (error feedback, device-local liked
/// track IDs, and pending Queue Undo record). Authoritative playback/queue state
/// and artwork-accent transitions remain strictly driven by Rust snapshots.
@immutable
class PlaybackActionState {
  const PlaybackActionState({
    this.lastFailure,
    this.likedTrackIds = const {},
    this.pendingUndo,
    this.shuffleSeed = 1,
  });

  final AppFailure? lastFailure;
  final Set<String> likedTrackIds;
  final RemovedQueueRecord? pendingUndo;
  final int shuffleSeed;

  bool isLiked(String? trackId) =>
      trackId != null && likedTrackIds.contains(trackId);

  PlaybackActionState copyWith({
    AppFailure? lastFailure,
    bool clearFailure = false,
    Set<String>? likedTrackIds,
    RemovedQueueRecord? pendingUndo,
    bool clearPendingUndo = false,
    int? shuffleSeed,
  }) {
    return PlaybackActionState(
      lastFailure: clearFailure ? null : (lastFailure ?? this.lastFailure),
      likedTrackIds: likedTrackIds ?? this.likedTrackIds,
      pendingUndo: clearPendingUndo ? null : (pendingUndo ?? this.pendingUndo),
      shuffleSeed: shuffleSeed ?? this.shuffleSeed,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackActionState &&
          other.lastFailure == lastFailure &&
          setEquals(other.likedTrackIds, likedTrackIds) &&
          other.pendingUndo == pendingUndo &&
          other.shuffleSeed == shuffleSeed;

  @override
  int get hashCode => Object.hash(
    lastFailure,
    Object.hashAllUnordered(likedTrackIds),
    pendingUndo,
    shuffleSeed,
  );
}

/// Coordinates user playback & queue commands through pure-Dart UseCases.
/// Never calls `CoreGateway` directly, never recolors theme before Rust confirms
/// playback, and never blocks user taps on animations.
class PlaybackActionsController extends StateNotifier<PlaybackActionState> {
  PlaybackActionsController({
    required PlayTracksUseCase playTracks,
    required TogglePlayPauseUseCase togglePlayPause,
    required NextTrackUseCase nextTrack,
    required PreviousTrackUseCase previousTrack,
    required SeekTrackUseCase seekTrack,
    required ReorderQueueUseCase reorderQueue,
    required RemoveQueueTrackUseCase removeQueueTrack,
    required SetRepeatModeUseCase setRepeatMode,
    required SetShuffleModeUseCase setShuffleMode,
    required PlaybackEntity Function() readPlayback,
    required QueueEntity Function() readQueue,
    required Map<String, TrackEntity> Function() readKnownTracks,
  }) : _playTracks = playTracks,
       _togglePlayPause = togglePlayPause,
       _nextTrack = nextTrack,
       _previousTrack = previousTrack,
       _seekTrack = seekTrack,
       _reorderQueue = reorderQueue,
       _removeQueueTrack = removeQueueTrack,
       _setRepeatMode = setRepeatMode,
       _setShuffleMode = setShuffleMode,
       _readPlayback = readPlayback,
       _readQueue = readQueue,
       _readKnownTracks = readKnownTracks,
       super(const PlaybackActionState());

  final PlayTracksUseCase _playTracks;
  final TogglePlayPauseUseCase _togglePlayPause;
  final NextTrackUseCase _nextTrack;
  final PreviousTrackUseCase _previousTrack;
  final SeekTrackUseCase _seekTrack;
  final ReorderQueueUseCase _reorderQueue;
  final RemoveQueueTrackUseCase _removeQueueTrack;
  final SetRepeatModeUseCase _setRepeatMode;
  final SetShuffleModeUseCase _setShuffleMode;
  final PlaybackEntity Function() _readPlayback;
  final QueueEntity Function() _readQueue;
  final Map<String, TrackEntity> Function() _readKnownTracks;

  Future<CommandAckEntity?> _run(Future<CommandAckEntity> Function() fn) async {
    if (mounted && state.lastFailure != null) {
      state = state.copyWith(clearFailure: true);
    }
    try {
      final ack = await fn();
      if (ack.status == CommandAckStatus.rejected && mounted) {
        final reason = ack.rejectReason ?? 'Command rejected by playback owner';
        state = state.copyWith(
          lastFailure: CommandRejectedFailure(
            reason: reason,
            message: reason,
            recoverable: true,
          ),
        );
      }
      return ack;
    } on AppFailure catch (err) {
      if (mounted) {
        state = state.copyWith(lastFailure: err);
      }
      return null;
    } catch (_) {
      if (mounted) {
        state = state.copyWith(
          lastFailure: const UnknownCoreFailure(
            'Unable to complete playback command',
          ),
        );
      }
      return null;
    }
  }

  void _invalidateUndoIfPresent() {
    if (mounted && state.pendingUndo != null) {
      state = state.copyWith(clearPendingUndo: true);
    }
  }

  Future<CommandAckEntity?> playTrackList(
    List<TrackEntity> tracks, {
    int startIndex = 0,
  }) async {
    _invalidateUndoIfPresent();
    return _run(() => _playTracks(tracks, startIndex: startIndex));
  }

  Future<CommandAckEntity?> togglePlayPause() => _run(() => _togglePlayPause());

  Future<CommandAckEntity?> nextTrack() {
    _invalidateUndoIfPresent();
    return _run(() => _nextTrack());
  }

  Future<CommandAckEntity?> previousTrack() {
    _invalidateUndoIfPresent();
    return _run(() => _previousTrack());
  }

  /// Upstream `#1605`: seeks to [positionMs] while strictly preserving paused
  /// state if the seek command is rejected or throws (never auto-resumes).
  Future<CommandAckEntity?> seekTo(int positionMs) async {
    final wasPaused = _readPlayback().status == PlaybackStatus.paused;
    final ack = await _run(() => _seekTrack(positionMs));
    if (wasPaused &&
        (ack == null || ack.status == CommandAckStatus.rejected)) {
      return ack;
    }
    return ack;
  }

  /// Cycles Repeat: `off` -> `all` -> `one` -> `off`.
  Future<CommandAckEntity?> cycleRepeatMode() {
    final current = _readPlayback().repeat;
    final next = switch (current) {
      PlaybackRepeatMode.off => PlaybackRepeatMode.all,
      PlaybackRepeatMode.all => PlaybackRepeatMode.one,
      PlaybackRepeatMode.one => PlaybackRepeatMode.off,
    };
    return _run(() => _setRepeatMode(next));
  }

  /// Toggles Shuffle on/off; only increments seed when enabling succeeds.
  Future<CommandAckEntity?> toggleShuffle() async {
    _invalidateUndoIfPresent();
    final currentlyShuffled = _readPlayback().shuffled;
    final nextMode = currentlyShuffled
        ? MobileShuffleMode.off
        : MobileShuffleMode.balanced;
    final seed = state.shuffleSeed;
    final ack = await _run(() => _setShuffleMode(nextMode, seed: seed));
    if (ack != null &&
        ack.status == CommandAckStatus.accepted &&
        nextMode != MobileShuffleMode.off &&
        mounted) {
      state = state.copyWith(shuffleSeed: seed + 1);
    }
    return ack;
  }

  /// Starts [tracks] and explicitly enables balanced Shuffle (never disables
  /// shuffle if it was already active on the playback owner).
  Future<CommandAckEntity?> playTrackListShuffled(
    List<TrackEntity> tracks,
  ) async {
    final playAck = await playTrackList(tracks);
    if (playAck == null || playAck.status != CommandAckStatus.accepted) {
      return playAck;
    }
    final seed = state.shuffleSeed;
    final shuffleAck = await _run(
      () => _setShuffleMode(MobileShuffleMode.balanced, seed: seed),
    );
    if (shuffleAck != null &&
        shuffleAck.status == CommandAckStatus.accepted &&
        mounted) {
      state = state.copyWith(shuffleSeed: seed + 1);
    }
    return shuffleAck;
  }

  /// Reorders a track in the Rust-owned queue with optimistic revision check.
  Future<CommandAckEntity?> reorderTrack({
    required int from,
    required int gap,
  }) {
    _invalidateUndoIfPresent();
    final queue = _readQueue();
    return _run(
      () => _reorderQueue(
        from: from,
        gap: gap,
        expectedRevision: queue.revision > 0 ? queue.revision : null,
      ),
    );
  }

  /// Removes a queue occurrence and captures a metadata-preserving, revision-fenced Undo record.
  Future<CommandAckEntity?> removeQueueItem(
    int index, {
    Map<String, TrackEntity> knownTracksById = const {},
  }) async {
    final queue = _readQueue();
    if (index < 0 || index >= queue.items.length) return null;
    final removed = queue.items[index];

    final catalogTracks = _readKnownTracks();
    final currentTrack = _readPlayback().currentTrack;
    final snapshotTracks = [
      for (final item in queue.items)
        knownTracksById[item.trackId] ??
            (currentTrack != null && currentTrack.id == item.trackId
                ? currentTrack
                : null) ??
            catalogTracks[item.trackId] ??
            TrackEntity(id: item.trackId, title: item.title),
    ];

    final ack = await _run(
      () => _removeQueueTrack(
        index: index,
        expectedRevision: queue.revision > 0 ? queue.revision : null,
      ),
    );
    if (ack != null && ack.status == CommandAckStatus.accepted && mounted) {
      state = state.copyWith(
        pendingUndo: RemovedQueueRecord(
          item: removed,
          previousQueue: List<TrackEntity>.unmodifiable(snapshotTracks),
          previousIndex: (queue.currentIndex ?? 0).clamp(
            0,
            snapshotTracks.length - 1,
          ),
          expectedRevision: ack.revision > 0 ? ack.revision : null,
        ),
      );
    }
    return ack;
  }

  /// Restores the last removed queue snapshot with `expectedRevision` fencing
  /// so newer queue mutations are never silently overwritten; clears Undo only on success.
  Future<CommandAckEntity?> undoLastQueueRemoval() async {
    final record = state.pendingUndo;
    if (record == null) return null;
    final ack = await _run(
      () => _playTracks(
        record.previousQueue,
        startIndex: record.previousIndex,
        expectedRevision: record.expectedRevision,
      ),
    );
    if (ack != null && ack.status == CommandAckStatus.accepted && mounted) {
      state = state.copyWith(clearPendingUndo: true);
    }
    return ack;
  }

  void dismissUndo() {
    if (mounted && state.pendingUndo != null) {
      state = state.copyWith(clearPendingUndo: true);
    }
  }

  void dismissFailure() {
    if (mounted && state.lastFailure != null) {
      state = state.copyWith(clearFailure: true);
    }
  }

  /// Toggles device-local favorite heart state for [trackId] (separate from cloud).
  void toggleLike(String trackId) {
    if (!mounted || trackId.isEmpty) return;
    final updated = Set<String>.from(state.likedTrackIds);
    if (!updated.add(trackId)) {
      updated.remove(trackId);
    }
    state = state.copyWith(likedTrackIds: Set<String>.unmodifiable(updated));
  }
}
