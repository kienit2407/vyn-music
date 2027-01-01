// Pure-Dart playback & queue domain entities (zero Flutter, Riverpod, or FRB imports).

enum PlaybackStatus { idle, buffering, playing, paused, ended, error }

enum PlaybackRepeatMode { off, all, one }

enum MobileShuffleMode { off, random, balanced }

enum MediaVariant { music, video }

enum OwnerLifecycle { created, active, closing, closed }

enum CommandOrigin {
  ui,
  mediaSession,
  controlCenter,
  headset,
  notification,
  remote,
  system,
}

enum CommandAckStatus { accepted, duplicate, rejected }

enum AppLifecycleSignal {
  foreground,
  background,
  lockScreen,
  uiAttached,
  uiDetached,
  audioInterruptionBegan,
  audioInterruptionEndedResume,
  audioInterruptionEndedNoResume,
  routeDisconnected,
  androidRecentsSwiped,
}

class ArtistLinkEntity {
  const ArtistLinkEntity({required this.name, this.id});

  final String name;
  final String? id;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ArtistLinkEntity && name == other.name && id == other.id;

  @override
  int get hashCode => Object.hash(name, id);
}

class TrackEntity {
  const TrackEntity({
    required this.id,
    required this.title,
    this.artists = const [],
    this.albumName,
    this.durationSeconds,
    this.hasVideo = false,
    this.explicit = false,
    this.artworkUrl,
  });

  final String id;
  final String title;
  final List<ArtistLinkEntity> artists;
  final String? albumName;
  final int? durationSeconds;
  final bool hasVideo;
  final bool explicit;
  final String? artworkUrl;

  String get artistLine => artists.map((a) => a.name).join(', ');

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TrackEntity &&
          id == other.id &&
          title == other.title &&
          albumName == other.albumName &&
          durationSeconds == other.durationSeconds &&
          hasVideo == other.hasVideo &&
          explicit == other.explicit &&
          artworkUrl == other.artworkUrl &&
          _listEquals(artists, other.artists);

  @override
  int get hashCode => Object.hash(
        id,
        title,
        albumName,
        durationSeconds,
        hasVideo,
        explicit,
        artworkUrl,
        Object.hashAll(artists),
      );
}

class QueueItemEntity {
  const QueueItemEntity({
    required this.index,
    required this.trackId,
    required this.title,
    this.jamOccurrenceId,
  });

  final int index;
  final String trackId;
  final String title;
  final String? jamOccurrenceId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is QueueItemEntity &&
          index == other.index &&
          trackId == other.trackId &&
          title == other.title &&
          jamOccurrenceId == other.jamOccurrenceId;

  @override
  int get hashCode => Object.hash(index, trackId, title, jamOccurrenceId);
}

class AbLoopEntity {
  const AbLoopEntity({required this.startMs, this.endMs});

  final int startMs;
  final int? endMs;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AbLoopEntity && startMs == other.startMs && endMs == other.endMs;

  @override
  int get hashCode => Object.hash(startMs, endMs);
}

class PlaybackPositionEntity {
  const PlaybackPositionEntity({
    required this.generation,
    required this.positionMs,
    required this.durationMs,
    required this.observedMonotonicMs,
    required this.rate,
    required this.isPlaying,
  });

  const PlaybackPositionEntity.zero()
      : generation = 0,
        positionMs = 0,
        durationMs = 0,
        observedMonotonicMs = 0,
        rate = 1.0,
        isPlaying = false;

  final int generation;
  final int positionMs;
  final int durationMs;
  final int observedMonotonicMs;
  final double rate;
  final bool isPlaying;

  /// Interpolates display position locally ONLY while playing (`BRIDGE_CONTRACT.md`).
  /// Re-anchors immediately whenever Rust emits a seek, pause, stall, or rate change.
  int interpolatedPositionMs(int nowMonotonicMs) {
    if (!isPlaying || nowMonotonicMs <= observedMonotonicMs) {
      return _clampPosition(positionMs);
    }
    final elapsed = nowMonotonicMs - observedMonotonicMs;
    final safeRate = rate.isFinite ? rate.clamp(0.25, 4.0) : 1.0;
    final projected = positionMs + (elapsed * safeRate).round();
    return _clampPosition(projected);
  }

  int _clampPosition(int value) {
    if (value < 0) return 0;
    if (durationMs > 0 && value > durationMs) return durationMs;
    return value;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackPositionEntity &&
          generation == other.generation &&
          positionMs == other.positionMs &&
          durationMs == other.durationMs &&
          observedMonotonicMs == other.observedMonotonicMs &&
          rate == other.rate &&
          isPlaying == other.isPlaying;

  @override
  int get hashCode => Object.hash(
        generation,
        positionMs,
        durationMs,
        observedMonotonicMs,
        rate,
        isPlaying,
      );
}

class PlaybackEntity {
  const PlaybackEntity({
    required this.revision,
    required this.lifecycle,
    required this.generation,
    required this.trackEpoch,
    required this.status,
    required this.currentIndex,
    required this.currentTrack,
    required this.variant,
    required this.positionMs,
    required this.durationMs,
    required this.observedMonotonicMs,
    required this.rate,
    required this.volume,
    required this.repeat,
    required this.shuffled,
    required this.abLoop,
    required this.artworkRevision,
    required this.artworkRef,
    required this.uiAttached,
    required this.lastError,
  });

  const PlaybackEntity.initial()
      : revision = 0,
        lifecycle = OwnerLifecycle.created,
        generation = 0,
        trackEpoch = 0,
        status = PlaybackStatus.idle,
        currentIndex = null,
        currentTrack = null,
        variant = MediaVariant.music,
        positionMs = 0,
        durationMs = 0,
        observedMonotonicMs = 0,
        rate = 1.0,
        volume = 1.0,
        repeat = PlaybackRepeatMode.off,
        shuffled = false,
        abLoop = null,
        artworkRevision = 0,
        artworkRef = null,
        uiAttached = true,
        lastError = null;

  final int revision;
  final OwnerLifecycle lifecycle;
  final int generation;
  final int trackEpoch;
  final PlaybackStatus status;
  final int? currentIndex;
  final TrackEntity? currentTrack;
  final MediaVariant variant;
  final int positionMs;
  final int durationMs;
  final int observedMonotonicMs;
  final double rate;
  final double volume;
  final PlaybackRepeatMode repeat;
  final bool shuffled;
  final AbLoopEntity? abLoop;
  final int artworkRevision;
  final String? artworkRef;
  final bool uiAttached;
  final String? lastError;

  PlaybackPositionEntity toPosition() => PlaybackPositionEntity(
        generation: generation,
        positionMs: positionMs,
        durationMs: durationMs,
        observedMonotonicMs: observedMonotonicMs,
        rate: rate,
        isPlaying: status == PlaybackStatus.playing,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackEntity &&
          revision == other.revision &&
          lifecycle == other.lifecycle &&
          generation == other.generation &&
          trackEpoch == other.trackEpoch &&
          status == other.status &&
          currentIndex == other.currentIndex &&
          currentTrack == other.currentTrack &&
          variant == other.variant &&
          positionMs == other.positionMs &&
          durationMs == other.durationMs &&
          observedMonotonicMs == other.observedMonotonicMs &&
          rate == other.rate &&
          volume == other.volume &&
          repeat == other.repeat &&
          shuffled == other.shuffled &&
          abLoop == other.abLoop &&
          artworkRevision == other.artworkRevision &&
          artworkRef == other.artworkRef &&
          uiAttached == other.uiAttached &&
          lastError == other.lastError;

  @override
  int get hashCode => Object.hashAll([
        revision,
        lifecycle,
        generation,
        trackEpoch,
        status,
        currentIndex,
        currentTrack,
        variant,
        positionMs,
        durationMs,
        observedMonotonicMs,
        rate,
        volume,
        repeat,
        shuffled,
        abLoop,
        artworkRevision,
        artworkRef,
        uiAttached,
        lastError,
      ]);
}

class QueueEntity {
  const QueueEntity({
    required this.revision,
    required this.currentIndex,
    required this.repeat,
    required this.shuffled,
    required this.items,
  });

  const QueueEntity.empty()
      : revision = 0,
        currentIndex = null,
        repeat = PlaybackRepeatMode.off,
        shuffled = false,
        items = const [];

  final int revision;
  final int? currentIndex;
  final PlaybackRepeatMode repeat;
  final bool shuffled;
  final List<QueueItemEntity> items;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is QueueEntity &&
          revision == other.revision &&
          currentIndex == other.currentIndex &&
          repeat == other.repeat &&
          shuffled == other.shuffled &&
          _listEquals(items, other.items);

  @override
  int get hashCode => Object.hash(
        revision,
        currentIndex,
        repeat,
        shuffled,
        Object.hashAll(items),
      );
}

class CommandAckEntity {
  const CommandAckEntity({
    required this.status,
    required this.revision,
    this.generation,
    this.rejectReason,
  });

  final CommandAckStatus status;
  final int revision;
  final int? generation;
  final String? rejectReason;
}

class SessionBootstrapEntity {
  const SessionBootstrapEntity({
    required this.apiVersion,
    required this.sessionGeneration,
    required this.alreadyInitialized,
    required this.playback,
    required this.queue,
  });

  final int apiVersion;
  final int sessionGeneration;
  final bool alreadyInitialized;
  final PlaybackEntity playback;
  final QueueEntity queue;
}

sealed class CoreDomainEvent {
  const CoreDomainEvent();
}

final class PlaybackEvent extends CoreDomainEvent {
  const PlaybackEvent(this.snapshot);
  final PlaybackEntity snapshot;
}

final class QueueEvent extends CoreDomainEvent {
  const QueueEvent(this.snapshot);
  final QueueEntity snapshot;
}

final class ProgressEvent extends CoreDomainEvent {
  const ProgressEvent({
    required this.revision,
    required this.generation,
    required this.positionMs,
    required this.durationMs,
    required this.observedMonotonicMs,
  });

  final int revision;
  final int generation;
  final int positionMs;
  final int durationMs;
  final int observedMonotonicMs;
}

final class ResyncRequiredEvent extends CoreDomainEvent {
  const ResyncRequiredEvent({required this.revision});
  final int revision;
}

final class ShutdownCompleteEvent extends CoreDomainEvent {
  const ShutdownCompleteEvent({required this.revision});
  final int revision;
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
