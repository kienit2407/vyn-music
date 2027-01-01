import 'dart:async';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../errors/app_failure.dart';
import 'core_gateway.dart';
import 'generated/frb_api.dart' as api;
import 'generated/frb_generated.dart';

/// The ONLY Dart file allowed to import FRB-generated code (`MIGRATION_PLAN.md` §3.2).
class FrbCoreGateway implements CoreGateway {
  FrbCoreGateway({ExternalLibrary? externalLibrary})
      : _externalLibrary = externalLibrary;

  final ExternalLibrary? _externalLibrary;
  static bool _libReady = false;

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on api.FrbBridgeError catch (e) {
      throw _mapError(e);
    } on AppFailure {
      rethrow;
    } catch (_) {
      throw const UnknownCoreFailure();
    }
  }

  AppFailure _mapError(api.FrbBridgeError err) {
    return switch (err.code) {
      'not_initialized' => NotInitializedFailure(err.detail),
      'already_initialized' => AlreadyInitializedFailure(err.detail),
      'session_closed' => SessionClosedFailure(err.detail),
      'command_rejected' => CommandRejectedFailure(
          reason: err.detail,
          recoverable: err.recoverable,
          message: err.detail,
        ),
      'storage_error' => StorageFailure(
          recoverable: err.recoverable,
          message: err.detail,
        ),
      'playback_error' => PlaybackFailure(
          recoverable: err.recoverable,
          message: err.detail,
        ),
      'sound_profile_error' => SoundProfileFailure(
          recoverable: err.recoverable,
          message: err.detail,
        ),
      'playlist_io_error' => PlaylistIoFailure(
          recoverable: err.recoverable,
          message: err.detail,
        ),
      'invalid_argument' => InvalidInputFailure(err.detail),
      _ => UnknownCoreFailure(err.detail, err.code, err.recoverable),
    };
  }

  AppFailure _normalizeStreamError(Object error) {
    if (error is api.FrbBridgeError) return _mapError(error);
    if (error is AppFailure) return error;
    return const UnknownCoreFailure();
  }

  @override
  Future<SessionBootstrapEntity> initializeSession({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  }) =>
      _guard(() async {
        if (!_libReady) {
          final lib = _externalLibrary ??
              (Platform.isIOS
                  ? ExternalLibrary.process(iKnowHowToUseIt: true)
                  : null);
          await VynRustLib.init(externalLibrary: lib);
          _libReady = true;
        }
        final info = await api.frbInitialize(
          config: api.FrbInitConfig(
            dataDir: dataDir,
            localMediaDir: localMediaDir,
            decodeChunkPaceMs: decodeChunkPaceMs,
          ),
        );
        return SessionBootstrapEntity(
          apiVersion: info.apiVersion,
          sessionGeneration: info.sessionGeneration.toInt(),
          alreadyInitialized: info.alreadyInitialized,
          playback: _mapPlayback(info.playback),
          queue: _mapQueue(info.queue),
        );
      });

  @override
  Future<void> initialize({
    required String dataDir,
    String? localMediaDir,
    int? decodeChunkPaceMs,
  }) async {
    await initializeSession(
      dataDir: dataDir,
      localMediaDir: localMediaDir,
      decodeChunkPaceMs: decodeChunkPaceMs,
    );
  }

  @override
  Future<CommandAckEntity> restoreSession({int cmdId = 0}) => _guard(
        () async => _mapAck(await api.frbRestoreSession(cmdId: cmdId)),
      );

  @override
  Future<PlaybackEntity> getPlaybackSnapshot() => _guard(
        () async => _mapPlayback(await api.frbGetPlaybackSnapshot()),
      );

  @override
  Future<QueueEntity> getQueueSnapshot() => _guard(
        () async => _mapQueue(await api.frbGetQueueSnapshot()),
      );

  @override
  Future<CommandAckEntity> playTracks(
    List<TrackEntity> tracks, {
    int startIndex = 0,
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
    int? expectedRevision,
  }) =>
      _guard(() async {
        final ack = await api.frbPlayTracks(
          cmdId: cmdId,
          tracks: tracks.map(_toFrbTrack).toList(growable: false),
          startIndex: startIndex,
          source: _toFrbSource(source),
          expectedRevision: expectedRevision,
        );
        return _mapAck(ack);
      });

  @override
  Future<CommandAckEntity> play({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) =>
      _guard(
        () async => _mapAck(
          await api.frbPlay(cmdId: cmdId, source: _toFrbSource(source)),
        ),
      );

  @override
  Future<CommandAckEntity> pause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) =>
      _guard(
        () async => _mapAck(
          await api.frbPause(cmdId: cmdId, source: _toFrbSource(source)),
        ),
      );

  @override
  Future<CommandAckEntity> togglePlayPause({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) =>
      _guard(
        () async => _mapAck(
          await api.frbTogglePlayPause(
            cmdId: cmdId,
            source: _toFrbSource(source),
          ),
        ),
      );

  @override
  Future<CommandAckEntity> seek(
    int positionMs, {
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) =>
      _guard(
        () async => _mapAck(
          await api.frbSeek(
            cmdId: cmdId,
            positionMs: positionMs,
            source: _toFrbSource(source),
          ),
        ),
      );

  @override
  Future<CommandAckEntity> nextTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) =>
      _guard(
        () async => _mapAck(
          await api.frbNextTrack(cmdId: cmdId, source: _toFrbSource(source)),
        ),
      );

  @override
  Future<CommandAckEntity> previousTrack({
    int cmdId = 0,
    CommandOrigin source = CommandOrigin.ui,
  }) =>
      _guard(
        () async => _mapAck(
          await api.frbPreviousTrack(
            cmdId: cmdId,
            source: _toFrbSource(source),
          ),
        ),
      );

  @override
  Future<CommandAckEntity> moveTrack({
    required int from,
    required int gap,
    int cmdId = 0,
    int? expectedRevision,
  }) =>
      _guard(
        () async => _mapAck(
          await api.frbMoveTrack(
            cmdId: cmdId,
            from: from,
            gap: gap,
            expectedRevision: expectedRevision,
          ),
        ),
      );

  @override
  Future<CommandAckEntity> removeTrack({
    required int index,
    int cmdId = 0,
    int? expectedRevision,
  }) =>
      _guard(
        () async => _mapAck(
          await api.frbRemoveTrack(
            cmdId: cmdId,
            index: index,
            expectedRevision: expectedRevision,
          ),
        ),
      );

  @override
  Future<CommandAckEntity> setRepeat(PlaybackRepeatMode mode, {int cmdId = 0}) =>
      _guard(
        () async => _mapAck(
          await api.frbSetRepeat(cmdId: cmdId, repeat: _toFrbRepeat(mode)),
        ),
      );

  @override
  Future<CommandAckEntity> setMobileShuffle(
    MobileShuffleMode mode, {
    required int seed,
    int cmdId = 0,
  }) =>
      _guard(
        () async => _mapAck(
          await api.frbSetMobileShuffle(
            cmdId: cmdId,
            mode: _toFrbShuffle(mode),
            seed: seed,
          ),
        ),
      );

  @override
  Future<CommandAckEntity> sendLifecycle(
    AppLifecycleSignal signal, {
    int cmdId = 0,
  }) =>
      _guard(
        () async => _mapAck(
          await api.frbSendLifecycleEvent(
            cmdId: cmdId,
            event: _toFrbLifecycle(signal),
          ),
        ),
      );

  @override
  Future<CommandAckEntity> saveSession({int cmdId = 0}) => _guard(
        () async => _mapAck(await api.frbSaveSession(cmdId: cmdId)),
      );

  @override
  Future<int> observedPcmFrames() => _guard(
        () async => (await api.frbObservedPcmFrames()).toInt(),
      );

  @override
  Stream<CoreDomainEvent> watchEvents({int capacity = 64}) {
    return api.frbWatchEvents(capacity: capacity).transform(
      StreamTransformer<api.FrbCoreEvent, CoreDomainEvent>.fromHandlers(
        handleData: (ev, sink) => sink.add(_mapEvent(ev)),
        handleError: (error, stackTrace, sink) =>
            sink.addError(_normalizeStreamError(error), stackTrace),
      ),
    );
  }

  @override
  Stream<CoreSnapshot> watch() {
    var current = const CoreSnapshot.initial();
    return watchEvents(capacity: 32).transform(
      StreamTransformer<CoreDomainEvent, CoreSnapshot>.fromHandlers(
        handleData: (ev, sink) {
          switch (ev) {
            case PlaybackEvent(:final snapshot):
              current = CoreSnapshot(
                status: snapshot.status,
                positionMs: snapshot.positionMs,
                durationMs: snapshot.durationMs,
                queueLength: current.queueLength,
                currentTitle: snapshot.currentTrack?.title,
              );
              sink.add(current);
            case QueueEvent(:final snapshot):
              current = current.copyWith(queueLength: snapshot.items.length);
              sink.add(current);
            case ProgressEvent(:final positionMs, :final durationMs):
              current = current.copyWith(
                positionMs: positionMs,
                durationMs: durationMs,
              );
              sink.add(current);
            case ResyncRequiredEvent():
            case ShutdownCompleteEvent():
              break;
          }
        },
      ),
    );
  }

  @override
  Future<bool> shutdown() => _guard(api.frbShutdown);

  @override
  Future<AccountStatusEntity> signInWithCookie(String cookie) => _guard(() async {
        final status = await api.frbSignInWithCookie(cookie: cookie);
        return _mapAccount(status);
      });

  @override
  Future<AccountStatusEntity> signOutAccount() => _guard(() async {
        final status = await api.frbSignOut();
        return _mapAccount(status);
      });

  @override
  Future<AccountStatusEntity> accountStatus() => _guard(() async {
        final status = await api.frbAccountStatus();
        return _mapAccount(status);
      });

  static AccountStatusEntity _mapAccount(api.FrbAccountStatus status) => AccountStatusEntity(
        signedIn: status.signedIn,
        displayName: status.displayName,
        handle: status.handle,
        accountId: status.accountId,
      );

  // --- Spotify → YouTube Music transfer ---

  @override
  Future<SpotifyAccountEntity> spotifyAccount() => _guard(() async => _mapSpotifyAccount(
        await api.frbSpotifyAccount(),
      ));

  @override
  Future<SpotifyAccountEntity> spotifySetCookie(String? cookie) => _guard(() async =>
      _mapSpotifyAccount(await api.frbSpotifySetCookie(cookie: cookie)));

  @override
  Future<TransferLookupEntity?> spotifyLookup(String link) => _guard(() async {
        final l = await api.frbSpotifyLookup(link: link);
        return l == null ? null : _mapLookup(l);
      });

  @override
  Future<void> transferStart({
    required String sourceKind,
    required String sourceId,
    required String destKind,
    String? destName,
    bool resume = false,
  }) =>
      _guard(
        () async => api.frbTransferStart(
          sourceKind: sourceKind,
          sourceId: sourceId,
          destKind: destKind,
          destName: destName,
          resume: resume,
        ),
      );

  @override
  Future<TransferJobEntity?> transferJob() => _guard(() async {
        final j = await api.frbTransferJob();
        return j == null ? null : _mapJob(j);
      });

  @override
  Future<TransferResumableEntity?> transferResumable() => _guard(() async {
        final r = await api.frbTransferResumable();
        return r == null ? null : _mapResumable(r);
      });

  @override
  Future<void> transferDecide({
    required int index,
    required String decision,
    int? pick,
  }) =>
      _guard(
        () async => api.frbTransferDecide(
          index: index,
          decision: decision,
          pick: pick,
        ),
      );

  @override
  Future<void> transferCancel() => _guard(api.frbTransferCancel);

  @override
  Future<void> transferSetPaused(bool paused) =>
      _guard(() async => api.frbTransferSetPaused(paused: paused));

  @override
  Future<void> transferFinishReview() => _guard(api.frbTransferFinishReview);

  @override
  Future<void> transferDismiss() => _guard(api.frbTransferDismiss);

  @override
  Future<void> transferDiscard({
    required String sourceKind,
    required String sourceId,
  }) =>
      _guard(
        () async => api.frbTransferDiscard(
          sourceKind: sourceKind,
          sourceId: sourceId,
        ),
      );

  static SpotifyAccountEntity _mapSpotifyAccount(api.FrbSpotifyAccount a) =>
      SpotifyAccountEntity(
        signedIn: a.signedIn,
        loading: a.loading,
        failed: a.failed,
        name: a.name,
        library: a.library_.map(_mapLibraryEntry).toList(growable: false),
      );

  static SpotifyLibraryEntity _mapLibraryEntry(api.FrbSpotifyLibraryEntry e) =>
      SpotifyLibraryEntity(
        kind: e.kind,
        id: e.id,
        name: e.name,
        owner: e.owner,
        count: e.count?.toInt(),
        art: e.art,
      );

  static TransferLookupEntity _mapLookup(api.FrbTransferLookup l) =>
      TransferLookupEntity(
        link: l.link,
        entry: l.entry == null ? null : _mapLibraryEntry(l.entry!),
        error: l.error,
      );

  static TransferResumableEntity _mapResumable(api.FrbTransferResumable r) =>
      TransferResumableEntity(
        sourceKind: r.sourceKind,
        sourceId: r.sourceId,
        name: r.name,
        destKind: r.destKind,
        destName: r.destName,
        searched: r.searched.toInt(),
        total: r.total.toInt(),
      );

  static TransferJobEntity _mapJob(api.FrbTransferJob j) => TransferJobEntity(
        phase: j.phase,
        failed: j.failed,
        name: j.name,
        sourceKind: j.sourceKind,
        sourceId: j.sourceId,
        destKind: j.destKind,
        destName: j.destName,
        readDone: j.readDone.toInt(),
        readTotal: j.readTotal.toInt(),
        readSecs: j.readSecs,
        etaSecs: j.etaSecs?.toInt(),
        found: j.found.toInt(),
        unsure: j.unsure.toInt(),
        missing: j.missing.toInt(),
        skipped: j.skipped.toInt(),
        doubts: j.doubts.map(_mapDoubt).toList(growable: false),
        savingDone: j.savingDone.toInt(),
        savingTotal: j.savingTotal.toInt(),
        redoDone: j.redoDone?.toInt(),
        redoTotal: j.redoTotal?.toInt(),
        summary: j.summary == null
            ? null
            : TransferSummaryEntity(
                added: j.summary!.added.toInt(),
                duplicates: j.summary!.duplicates.toInt(),
                already: j.summary!.already.toInt(),
                playlists: j.summary!.playlists,
                elapsedSecs: j.summary!.elapsedSecs.toInt(),
              ),
        paused: j.paused,
        art: j.art,
      );

  static TransferDoubtEntity _mapDoubt(api.FrbTransferDoubt d) =>
      TransferDoubtEntity(
        index: d.index.toInt(),
        title: d.title,
        artists: d.artists,
        art: d.art,
        candidates:
            d.candidates.map(_mapTrack).toList(growable: false),
        videos: d.videos,
        decision: d.decision,
        pick: d.pick?.toInt(),
        loading: d.loading,
      );

  // --- Mappers ---

  static api.FrbTrack _toFrbTrack(TrackEntity t) => api.FrbTrack(
        id: t.id,
        title: t.title,
        artists: t.artists
            .map((a) => api.FrbLink(name: a.name, id: a.id))
            .toList(growable: false),
        album: t.albumName == null ? null : api.FrbLink(name: t.albumName!),
        durationSeconds: t.durationSeconds,
        thumbs: const [],
        musicVideo: t.hasVideo,
        video: t.hasVideo,
        explicit: t.explicit,
      );

  static TrackEntity _mapTrack(api.FrbTrack t) => TrackEntity(
        id: t.id,
        title: t.title,
        artists: t.artists
            .map((a) => ArtistLinkEntity(name: a.name, id: a.id))
            .toList(growable: false),
        albumName: t.album?.name,
        durationSeconds: t.durationSeconds,
        hasVideo: t.video || t.musicVideo,
        explicit: t.explicit,
      );

  static api.FrbCommandSource _toFrbSource(CommandOrigin s) => switch (s) {
        CommandOrigin.ui => api.FrbCommandSource.ui,
        CommandOrigin.mediaSession => api.FrbCommandSource.mediaSession,
        CommandOrigin.controlCenter => api.FrbCommandSource.controlCenter,
        CommandOrigin.headset => api.FrbCommandSource.headset,
        CommandOrigin.notification => api.FrbCommandSource.notification,
        CommandOrigin.remote => api.FrbCommandSource.remote,
        CommandOrigin.system => api.FrbCommandSource.system,
      };

  static api.FrbRepeatMode _toFrbRepeat(PlaybackRepeatMode r) => switch (r) {
        PlaybackRepeatMode.off => api.FrbRepeatMode.off,
        PlaybackRepeatMode.all => api.FrbRepeatMode.all,
        PlaybackRepeatMode.one => api.FrbRepeatMode.one,
      };

  static api.FrbMobileShuffle _toFrbShuffle(MobileShuffleMode m) => switch (m) {
        MobileShuffleMode.off => api.FrbMobileShuffle.off,
        MobileShuffleMode.random => api.FrbMobileShuffle.random,
        MobileShuffleMode.balanced => api.FrbMobileShuffle.balanced,
      };

  static api.FrbLifecycleEvent _toFrbLifecycle(AppLifecycleSignal s) =>
      switch (s) {
        AppLifecycleSignal.foreground => const api.FrbLifecycleEvent.foreground(),
        AppLifecycleSignal.background => const api.FrbLifecycleEvent.background(),
        AppLifecycleSignal.lockScreen => const api.FrbLifecycleEvent.lockScreen(),
        AppLifecycleSignal.uiAttached => const api.FrbLifecycleEvent.uiAttached(),
        AppLifecycleSignal.uiDetached => const api.FrbLifecycleEvent.uiDetached(),
        AppLifecycleSignal.audioInterruptionBegan =>
          const api.FrbLifecycleEvent.audioInterruptionBegan(),
        AppLifecycleSignal.audioInterruptionEndedResume =>
          const api.FrbLifecycleEvent.audioInterruptionEnded(
            shouldResume: true,
          ),
        AppLifecycleSignal.audioInterruptionEndedNoResume =>
          const api.FrbLifecycleEvent.audioInterruptionEnded(
            shouldResume: false,
          ),
        AppLifecycleSignal.routeDisconnected =>
          const api.FrbLifecycleEvent.routeDisconnected(),
        AppLifecycleSignal.androidRecentsSwiped =>
          const api.FrbLifecycleEvent.androidRecentsSwiped(),
      };

  static CommandAckStatus _mapAckStatus(api.FrbCommandAckStatus s) =>
      switch (s) {
        api.FrbCommandAckStatus.accepted => CommandAckStatus.accepted,
        api.FrbCommandAckStatus.duplicate => CommandAckStatus.duplicate,
        api.FrbCommandAckStatus.rejected => CommandAckStatus.rejected,
      };

  static OwnerLifecycle _mapLifecycle(api.FrbOwnerLifecycle l) => switch (l) {
        api.FrbOwnerLifecycle.created => OwnerLifecycle.created,
        api.FrbOwnerLifecycle.active => OwnerLifecycle.active,
        api.FrbOwnerLifecycle.closing => OwnerLifecycle.closing,
        api.FrbOwnerLifecycle.closed => OwnerLifecycle.closed,
      };

  static PlaybackStatus _mapStatus(api.FrbPlaybackState s) => switch (s) {
        api.FrbPlaybackState.idle => PlaybackStatus.idle,
        api.FrbPlaybackState.buffering => PlaybackStatus.buffering,
        api.FrbPlaybackState.playing => PlaybackStatus.playing,
        api.FrbPlaybackState.paused => PlaybackStatus.paused,
        api.FrbPlaybackState.ended => PlaybackStatus.ended,
        api.FrbPlaybackState.error => PlaybackStatus.error,
      };

  static MediaVariant _mapVariant(api.FrbMediaVariant v) => switch (v) {
        api.FrbMediaVariant.music => MediaVariant.music,
        api.FrbMediaVariant.video => MediaVariant.video,
      };

  static PlaybackRepeatMode _mapRepeat(api.FrbRepeatMode r) => switch (r) {
        api.FrbRepeatMode.off => PlaybackRepeatMode.off,
        api.FrbRepeatMode.all => PlaybackRepeatMode.all,
        api.FrbRepeatMode.one => PlaybackRepeatMode.one,
      };

  static CommandAckEntity _mapAck(api.FrbCommandAck ack) => CommandAckEntity(
        status: _mapAckStatus(ack.status),
        revision: ack.revision.toInt(),
        generation: ack.generation?.toInt(),
        rejectReason: ack.rejectReason,
      );

  static PlaybackEntity _mapPlayback(api.FrbPlaybackSnapshot s) =>
      PlaybackEntity(
        revision: s.revision.toInt(),
        lifecycle: _mapLifecycle(s.lifecycle),
        generation: s.generation.toInt(),
        trackEpoch: s.trackEpoch.toInt(),
        status: _mapStatus(s.state),
        currentIndex: s.currentIndex?.toInt(),
        currentTrack:
            s.currentTrack == null ? null : _mapTrack(s.currentTrack!),
        variant: _mapVariant(s.variant),
        positionMs: s.positionMs.toInt(),
        durationMs: s.durationMs.toInt(),
        observedMonotonicMs: s.observedMonotonicMs.toInt(),
        rate: s.rate,
        volume: s.volume,
        repeat: _mapRepeat(s.repeat),
        shuffled: s.shuffled,
        abLoop: s.abLoop == null
            ? null
            : AbLoopEntity(
                startMs: s.abLoop!.startMs.toInt(),
                endMs: s.abLoop!.endMs?.toInt(),
              ),
        artworkRevision: s.artworkRevision.toInt(),
        artworkRef: s.artworkRef,
        uiAttached: s.uiAttached,
        lastError: s.lastError,
      );

  static QueueEntity _mapQueue(api.FrbQueueSnapshot q) => QueueEntity(
        revision: q.revision.toInt(),
        currentIndex: q.currentIndex?.toInt(),
        repeat: _mapRepeat(q.repeat),
        shuffled: q.shuffled,
        items: q.items
            .map(
              (item) => QueueItemEntity(
                index: item.index.toInt(),
                trackId: item.trackId,
                title: item.title,
                jamOccurrenceId: item.jamOccurrenceId,
              ),
            )
            .toList(growable: false),
      );

  static CoreDomainEvent _mapEvent(api.FrbCoreEvent ev) => switch (ev) {
        api.FrbCoreEvent_Playback(:final snapshot) =>
          PlaybackEvent(_mapPlayback(snapshot)),
        api.FrbCoreEvent_Queue(:final snapshot) =>
          QueueEvent(_mapQueue(snapshot)),
        api.FrbCoreEvent_Progress(
          :final revision,
          :final generation,
          :final positionMs,
          :final durationMs,
          :final observedMonotonicMs,
        ) =>
          ProgressEvent(
            revision: revision.toInt(),
            generation: generation.toInt(),
            positionMs: positionMs.toInt(),
            durationMs: durationMs.toInt(),
            observedMonotonicMs: observedMonotonicMs.toInt(),
          ),
        api.FrbCoreEvent_ResyncRequired(:final revision) =>
          ResyncRequiredEvent(revision: revision.toInt()),
        api.FrbCoreEvent_ShutdownComplete(:final revision) =>
          ShutdownCompleteEvent(revision: revision.toInt()),
      };
}
