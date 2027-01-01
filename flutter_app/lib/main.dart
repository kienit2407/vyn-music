import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'app/bootstrap/bootstrap.dart';
import 'app/providers/core_providers.dart';
import 'core/network/live_ytm_client.dart';
import 'core/platform/vyn_native_bridge.dart';
import 'core/providers/live_services_providers.dart';
import 'features/audio/data/repositories/live_audio_dsp_repository.dart';
import 'features/audio/presentation/providers/audio_dsp_providers.dart';
import 'features/casting/data/services/live_output_device_gateway.dart';
import 'features/casting/presentation/providers/output_device_providers.dart';
import 'features/discovery/data/repositories/live_ytm_discovery_repository.dart';
import 'features/discovery/presentation/providers/discovery_providers.dart';
import 'features/downloads/data/repositories/live_downloads_repository.dart';
import 'features/downloads/presentation/providers/downloads_providers.dart';
import 'features/home/data/repositories/live_ytm_home_repository.dart';
import 'features/link/data/services/live_link_gateway.dart';
import 'features/link/presentation/providers/link_providers.dart';
import 'features/recognition/data/services/live_recognition_gateway.dart';
import 'features/recognition/presentation/providers/recognition_providers.dart';
import 'features/settings/data/services/live_updates_service.dart';
import 'features/settings/data/services/settings_disk_store.dart';
import 'features/settings/presentation/providers/settings_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final gateway = await bootstrapCore();
  final documents = await _resolveDocumentsDir();
  final settingsDiskStore = documents != null
      ? FileSettingsDiskStore(documents)
      : InMemorySettingsDiskStore();
  final downloadsDir = documents != null
      ? Directory('${documents.path}/vyn_downloads')
      : Directory('${Directory.systemTemp.path}/vyn_downloads');

  const nativeBridge = VynNativeBridge();
  final ytmClient = LiveYtmClient();
  final liveDownloadsRepo = LiveDownloadsRepository(
    client: ytmClient,
    downloadsDir: downloadsDir,
  );
  final latestCandidate = await LiveUpdatesService().fetchLatestRelease();

  runApp(
    ProviderScope(
      overrides: <Override>[
        coreGatewayProvider.overrideWithValue(gateway),
        vynNativeBridgeProvider.overrideWithValue(nativeBridge),
        liveYtmClientProvider.overrideWithValue(ytmClient),
        liveDownloadsDirProvider.overrideWithValue(downloadsDir),
        settingsDiskStoreProvider.overrideWithValue(settingsDiskStore),
        homeFeedRepositoryProvider.overrideWithValue(
          LiveYtmHomeRepository(client: ytmClient),
        ),
        discoveryRepositoryProvider.overrideWithValue(
          LiveYtmDiscoveryRepository(client: ytmClient),
        ),
        audioDspRepositoryProvider.overrideWithValue(
          LiveAudioDspRepository(bridge: nativeBridge),
        ),
        downloadsRepositoryProvider.overrideWithValue(liveDownloadsRepo),
        outputDeviceGatewayProvider.overrideWithValue(
          LiveOutputDeviceGateway(bridge: nativeBridge),
        ),
        recognitionGatewayProvider.overrideWithValue(
          LiveRecognitionGateway(bridge: nativeBridge),
        ),
        linkGatewayProvider.overrideWithValue(LiveLinkGateway()),
        if (latestCandidate != null)
          updateCandidateProvider.overrideWithValue(latestCandidate),
      ],
      child: const _LiveCoordinatorBootstrapper(child: VynApp()),
    ),
  );
}

class _LiveCoordinatorBootstrapper extends ConsumerWidget {
  const _LiveCoordinatorBootstrapper({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keep the live audio/video playback coordinator active for the app lifetime.
    ref.watch(livePlaybackCoordinatorProvider);
    return child;
  }
}

Future<Directory?> _resolveDocumentsDir() async {
  try {
    return await getApplicationDocumentsDirectory();
  } catch (_) {
    return null;
  }
}
