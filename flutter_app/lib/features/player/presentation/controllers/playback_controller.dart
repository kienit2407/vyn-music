import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/playback_state.dart';
import '../../domain/repositories/player_repository.dart';

/// Immutable app-session state owned by the single Rust playback owner.
class CoreSessionState {
  const CoreSessionState({
    required this.connected,
    required this.resyncCount,
    this.lastError,
  });

  const CoreSessionState.initial()
      : connected = false,
        resyncCount = 0,
        lastError = null;

  final bool connected;
  final int resyncCount;
  final Object? lastError;

  CoreSessionState copyWith({
    bool? connected,
    int? resyncCount,
    Object? lastError,
    bool clearError = false,
  }) {
    return CoreSessionState(
      connected: connected ?? this.connected,
      resyncCount: resyncCount ?? this.resyncCount,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CoreSessionState &&
          connected == other.connected &&
          resyncCount == other.resyncCount &&
          lastError == other.lastError;

  @override
  int get hashCode => Object.hash(connected, resyncCount, lastError);
}

/// Manages a SINGLE event stream subscription from Rust and fans out updates to
/// independent slices (`playback`, `position`, `queue`) so 4–10 Hz progress ticks
/// NEVER rebuild the queue list or full screen (`MIGRATION_PLAN.md` §4.2).
class CoreEventDispatcher {
  CoreEventDispatcher({
    required PlayerRepository repository,
    required void Function(PlaybackEntity) onPlayback,
    required void Function(PlaybackPositionEntity) onPosition,
    required void Function(QueueEntity) onQueue,
    required void Function(CoreSessionState) onSession,
  })  : _repository = repository,
        _onPlayback = onPlayback,
        _onPosition = onPosition,
        _onQueue = onQueue,
        _onSession = onSession;

  final PlayerRepository _repository;
  final void Function(PlaybackEntity) _onPlayback;
  final void Function(PlaybackPositionEntity) _onPosition;
  final void Function(QueueEntity) _onQueue;
  final void Function(CoreSessionState) _onSession;

  StreamSubscription<CoreDomainEvent>? _sub;
  PlaybackEntity _latestPlayback = const PlaybackEntity.initial();
  int _latestQueueRevision = 0;
  CoreSessionState _session = const CoreSessionState.initial();
  bool _disposed = false;

  void start({int capacity = 64}) {
    if (_disposed || _sub != null) return;
    _session = _session.copyWith(connected: true, clearError: true);
    scheduleMicrotask(() {
      if (!_disposed) {
        _onSession(_session);
      }
    });
    _sub = _repository.watchEvents(capacity: capacity).listen(
      _handleEvent,
      onError: (Object error, StackTrace _) {
        if (_disposed) return;
        _session = _session.copyWith(connected: false, lastError: error);
        _onSession(_session);
      },
      onDone: () {
        if (_disposed) return;
        _session = _session.copyWith(connected: false);
        _onSession(_session);
      },
    );
  }

  void _markHealthyIfNeeded() {
    if (!_session.connected || _session.lastError != null) {
      _session = _session.copyWith(connected: true, clearError: true);
      _onSession(_session);
    }
  }

  void _handleEvent(CoreDomainEvent event) {
    if (_disposed) return;
    switch (event) {
      case PlaybackEvent(:final snapshot):
        // Ignore stale revisions from out-of-order deliveries.
        if (snapshot.revision < _latestPlayback.revision) return;
        _latestPlayback = snapshot;
        _markHealthyIfNeeded();
        _onPlayback(snapshot);
        _onPosition(snapshot.toPosition());
      case QueueEvent(:final snapshot):
        // Ignore stale queue revisions from out-of-order deliveries.
        if (snapshot.revision < _latestQueueRevision) return;
        _latestQueueRevision = snapshot.revision;
        _markHealthyIfNeeded();
        _onQueue(snapshot);
      case ProgressEvent(
        :final revision,
        :final generation,
        :final positionMs,
        :final durationMs,
        :final observedMonotonicMs,
      ):
        // Drop progress ticks from older generations or older revisions (e.g. pre-seek/pre-pause).
        if (generation < _latestPlayback.generation ||
            revision < _latestPlayback.revision) {
          return;
        }
        _markHealthyIfNeeded();
        _onPosition(
          PlaybackPositionEntity(
            generation: generation,
            positionMs: positionMs,
            durationMs: durationMs,
            observedMonotonicMs: observedMonotonicMs,
            rate: _latestPlayback.rate,
            isPlaying: _latestPlayback.status == PlaybackStatus.playing,
          ),
        );
      case ResyncRequiredEvent():
        _session = _session.copyWith(resyncCount: _session.resyncCount + 1);
        _onSession(_session);
      case ShutdownCompleteEvent():
        _session = _session.copyWith(connected: false, clearError: true);
        _onSession(_session);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await _sub?.cancel();
    _sub = null;
  }
}

class PlaybackStateNotifier extends StateNotifier<PlaybackEntity> {
  PlaybackStateNotifier() : super(const PlaybackEntity.initial());

  void apply(PlaybackEntity next) {
    if (mounted && state != next) {
      state = next;
    }
  }
}

class PlaybackPositionNotifier extends StateNotifier<PlaybackPositionEntity> {
  PlaybackPositionNotifier() : super(const PlaybackPositionEntity.zero());

  void apply(PlaybackPositionEntity next) {
    if (mounted && state != next) {
      state = next;
    }
  }
}

class QueueStateNotifier extends StateNotifier<QueueEntity> {
  QueueStateNotifier() : super(const QueueEntity.empty());

  void apply(QueueEntity next) {
    if (mounted && state != next) {
      state = next;
    }
  }
}

class CoreSessionNotifier extends StateNotifier<CoreSessionState> {
  CoreSessionNotifier() : super(const CoreSessionState.initial());

  void apply(CoreSessionState next) {
    if (mounted && state != next) {
      state = next;
    }
  }
}
