import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers/core_providers.dart';
import '../../features/downloads/data/repositories/live_downloads_repository.dart';
import '../../features/integrations/data/services/live_scrobble_service.dart';
import '../../features/library/data/services/recap_png_exporter.dart';
import '../../features/lyrics/data/services/live_online_lyrics_service.dart';
import '../../features/player/data/services/live_playback_coordinator.dart';
import '../../features/settings/data/services/live_updates_service.dart';
import '../network/live_ytm_client.dart';
import '../platform/vyn_native_bridge.dart';

final vynNativeBridgeProvider = Provider<VynNativeBridge>(
  (ref) => const VynNativeBridge(),
);

final liveYtmClientProvider = Provider<LiveYtmClient>(
  (ref) => LiveYtmClient(),
);

final liveOnlineLyricsServiceProvider = Provider<LiveOnlineLyricsService>(
  (ref) => LiveOnlineLyricsService(),
);

final liveScrobbleServiceProvider = Provider<LiveScrobbleService>(
  (ref) => LiveScrobbleService(),
);

final liveUpdatesServiceProvider = Provider<LiveUpdatesService>(
  (ref) => LiveUpdatesService(),
);

final recapPngExporterProvider = Provider<RecapPngExporter>(
  (ref) => const RecapPngExporter(),
);

final liveDownloadsDirProvider = Provider<Directory?>(
  (ref) => null,
);

/// Bridges confirmed Rust playback snapshots to the native audio/video engine.
final livePlaybackCoordinatorProvider = Provider<LivePlaybackCoordinator>((ref) {
  final dir = ref.watch(liveDownloadsDirProvider);
  final client = ref.watch(liveYtmClientProvider);
  final bridge = ref.watch(vynNativeBridgeProvider);
  final downloads = dir == null
      ? null
      : LiveDownloadsRepository(client: client, downloadsDir: dir);
  final coordinator = LivePlaybackCoordinator(
    ytmClient: client,
    nativeBridge: bridge,
    downloadsRepository: downloads,
  );
  ref.listen(playbackProvider, (_, next) {
    coordinator.onPlaybackSnapshot(next);
  });
  return coordinator;
});
