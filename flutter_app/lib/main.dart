import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'app/bootstrap/bootstrap.dart';
import 'app/providers/core_providers.dart';
import 'features/settings/data/services/settings_disk_store.dart';
import 'features/settings/presentation/providers/settings_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final gateway = await bootstrapCore();
  // Settings persist to the app documents directory on real devices; the
  // in-memory default only applies in tests and sandboxes.
  final settingsDiskStore = await _resolveSettingsDiskStore();
  runApp(
    ProviderScope(
      overrides: [
        coreGatewayProvider.overrideWithValue(gateway),
        settingsDiskStoreProvider.overrideWithValue(settingsDiskStore),
      ],
      child: const VynApp(),
    ),
  );
}

Future<SettingsDiskStore> _resolveSettingsDiskStore() async {
  try {
    final documents = await getApplicationDocumentsDirectory();
    return FileSettingsDiskStore(documents);
  } catch (_) {
    return InMemorySettingsDiskStore();
  }
}