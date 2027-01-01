import 'dart:async';
import 'dart:io';

import '../../../../core/network/live_ytm_client.dart';
import '../../../../core/platform/vyn_native_bridge.dart';
import '../../../downloads/data/repositories/live_downloads_repository.dart';
import '../../domain/entities/playback_state.dart';

/// Bridges confirmed Rust playback snapshots (`PlaybackEntity`) to the native
/// platform audio/video player ([VynNativeBridge]), preferring verified offline
/// downloads first and resolving live YouTube Music Opus/video streams via
/// [LiveYtmClient] when online.
class LivePlaybackCoordinator {
  LivePlaybackCoordinator({
    required LiveYtmClient ytmClient,
    required VynNativeBridge nativeBridge,
    LiveDownloadsRepository? downloadsRepository,
  }) : _ytmClient = ytmClient,
       _nativeBridge = nativeBridge,
       _downloadsRepository = downloadsRepository;

  final LiveYtmClient _ytmClient;
  final VynNativeBridge _nativeBridge;
  final LiveDownloadsRepository? _downloadsRepository;

  int _lastTrackEpoch = -1;
  PlaybackStatus? _lastStatus;
  MediaVariant? _lastVariant;
  int _resolveSeq = 0;
  final Map<String, String> _prefetchedUrls = <String, String>{};

  /// Upstream desktop parity: prefetches the next track's playable stream URL
  /// in the background so Next skips start instantaneously without wait.
  Future<void> prefetchNextTrack(
    TrackEntity? nextTrack, {
    bool preferVideo = false,
  }) async {
    if (nextTrack == null || _prefetchedUrls.containsKey(nextTrack.id)) return;
    final url = await _resolvePlayableSource(
      nextTrack,
      preferVideo: preferVideo,
    );
    if (url != null) {
      if (_prefetchedUrls.length >= 6) {
        _prefetchedUrls.remove(_prefetchedUrls.keys.first);
      }
      _prefetchedUrls[nextTrack.id] = url;
    }
  }

  bool isTrackPrefetched(String trackId) => _prefetchedUrls.containsKey(trackId);

  Future<void> onPlaybackSnapshot(PlaybackEntity snapshot) async {
    final track = snapshot.currentTrack;
    if (track == null || snapshot.status == PlaybackStatus.idle) {
      if (_lastStatus != PlaybackStatus.idle) {
        _lastStatus = PlaybackStatus.idle;
        _lastTrackEpoch = -1;
        await _nativeBridge.stop();
        await _nativeBridge.updateHomeWidget(
          title: 'Nothing playing',
          artist: 'Vyn Mobile',
          isPlaying: false,
        );
      }
      return;
    }

    final trackChanged =
        snapshot.trackEpoch != _lastTrackEpoch ||
        snapshot.variant != _lastVariant;
    _lastVariant = snapshot.variant;

    if (trackChanged) {
      _lastTrackEpoch = snapshot.trackEpoch;
      final seq = ++_resolveSeq;
      final url = await _resolvePlayableSource(
        track,
        preferVideo: snapshot.variant == MediaVariant.video,
      );
      if (seq != _resolveSeq || url == null) return;
      await _nativeBridge.loadAndPlayUrl(
        url: url,
        trackId: track.id,
        title: track.title,
        artist: track.artistLine,
        artworkUrl: track.artworkUrl,
        isVideo: snapshot.variant == MediaVariant.video,
      );
      if (snapshot.status == PlaybackStatus.paused) {
        await _nativeBridge.pause();
      }
    } else if (snapshot.status != _lastStatus) {
      if (snapshot.status == PlaybackStatus.playing) {
        await _nativeBridge.play();
      } else if (snapshot.status == PlaybackStatus.paused) {
        await _nativeBridge.pause();
      }
    }

    _lastStatus = snapshot.status;
    await _nativeBridge.setVolumeAndRate(
      volume: snapshot.volume,
      rate: snapshot.rate,
    );
    await _nativeBridge.updateHomeWidget(
      title: track.title,
      artist: track.artistLine,
      isPlaying: snapshot.status == PlaybackStatus.playing,
    );
  }

  Future<String?> _resolvePlayableSource(
    TrackEntity track, {
    required bool preferVideo,
  }) async {
    // 0) Instant hit from Next-Track prefetch cache.
    final prefetched = _prefetchedUrls.remove(track.id);
    if (prefetched != null && prefetched.isNotEmpty) {
      return prefetched;
    }
    // 1) Local downloaded file takes precedence when verified on disk.
    final File? offlineFile = await _downloadsRepository?.findDownloadedFile(
      track.id,
    );
    if (offlineFile != null) {
      return offlineFile.uri.toString();
    }
    // 2) Live YouTube Music stream via InnerTube /player.
    final resolved = await _ytmClient.resolveStream(
      track.id,
      preferVideo: preferVideo,
    );
    if (resolved == null) return null;
    if (preferVideo && resolved.videoUrl != null) {
      return resolved.videoUrl;
    }
    return resolved.audioUrl;
  }
}
