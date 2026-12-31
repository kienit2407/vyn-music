import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/bootstrap/bootstrap.dart';
import 'app/providers/core_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final gateway = await bootstrapCore();
  runApp(
    ProviderScope(
      overrides: [coreGatewayProvider.overrideWithValue(gateway)],
      child: const VynApp(),
    ),
  );
}
