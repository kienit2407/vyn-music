import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/app/providers/core_providers.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/design_system/design_system.dart';
import 'package:vyn_flutter/features/settings/domain/entities/settings_tab.dart';
import 'package:vyn_flutter/features/settings/presentation/providers/settings_providers.dart';
import 'package:vyn_flutter/features/settings/presentation/screens/settings_screen.dart';
import 'package:vyn_flutter/features/transfer/presentation/screens/spotify_transfer_screen.dart';

import 'support/fake_core_gateway.dart';

Widget _wrapApp({
  required Widget child,
  required FakeCoreGateway gateway,
  Size size = const Size(390, 844),
}) {
  final theme = VynThemeData.resolve(
    preset: VynThemePreset.fallbackDefault,
    brightness: Brightness.dark,
  );
  return ProviderScope(
    key: UniqueKey(),
    overrides: [coreGatewayProvider.overrideWithValue(gateway)],
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(size: size),
        child: VynTheme(
          data: theme,
          child: Navigator(
            onGenerateRoute: (_) => PageRouteBuilder<void>(
              pageBuilder: (_, _, _) => child,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('Spotify ⇄ YouTube Music Parity (Connections, Transfer, Review, Resume)', () {
    testWidgets(
      'Connections -> Spotify cookie dialog -> records sp_dc -> signed-in -> lists fixtures',
      (tester) async {
        final gw = FakeCoreGateway();
        addTearDown(gw.dispose);

        await tester.pumpWidget(
          _wrapApp(
            gateway: gw,
            child: Consumer(
              builder: (context, ref, _) {
                // Select Connections tab immediately so the card is visible.
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  ref
                      .read(settingsControllerProvider.notifier)
                      .selectTab(SettingsTabKind.connections);
                });
                return SettingsScreen(onBack: () {});
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('settings-spotify-connection-card')),
          findsOneWidget,
        );
        expect(find.text('Not connected'), findsWidgets);

        // Open Spotify cookie paste dialog.
        await tester.ensureVisible(
          find.byKey(const Key('settings-spotify-signin-cookie')),
        );
        await tester.tap(
          find.byKey(const Key('settings-spotify-signin-cookie')),
        );
        await tester.pumpAndSettle();

        // Paste sp_dc cookie and submit.
        await tester.enterText(
          find.byKey(const Key('spotify-cookie-paste-input')),
          'AQD_test_sp_dc_token_123',
        );
        await tester.tap(find.byKey(const Key('spotify-cookie-paste-submit')));
        await tester.pumpAndSettle();

        expect(gw.recordedSpotifyCookies, contains('AQD_test_sp_dc_token_123'));
        expect(find.textContaining('Signed in as Kien Spotify'), findsOneWidget);
        expect(
          find.byKey(const Key('settings-spotify-fetch-library')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('settings-spotify-library-list')),
          findsOneWidget,
        );
        expect(find.textContaining('Late Night Vinyl (18 tracks)'), findsOneWidget);
      },
    );

    testWidgets(
      'Public link works without sign-in -> Sync toggle -> start -> review -> playlist created',
      (tester) async {
        final gw = FakeCoreGateway();
        addTearDown(gw.dispose);

        await tester.pumpWidget(
          _wrapApp(
            gateway: gw,
            child: SpotifyTransferScreen(onBack: () {}),
          ),
        );
        await tester.pumpAndSettle();

        // Paste public playlist link while signed out.
        await tester.enterText(
          find.byKey(const Key('spotify-transfer-link')),
          'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
        );
        await tester.ensureVisible(
          find.byKey(const Key('spotify-transfer-lookup-btn')),
        );
        await tester.tap(find.byKey(const Key('spotify-transfer-lookup-btn')));
        await tester.pumpAndSettle();

        expect(find.text('Public Chill Mix'), findsWidgets);

        // Enable Sync toggle and start transfer.
        await tester.ensureVisible(
          find.byKey(const Key('spotify-transfer-sync-toggle')),
        );
        await tester.tap(find.byKey(const Key('spotify-transfer-sync-toggle')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('spotify-transfer-start')),
        );
        await tester.tap(find.byKey(const Key('spotify-transfer-start')));
        await tester.pumpAndSettle();

        // Review step appears for doubtful match.
        expect(find.byKey(const Key('spotify-transfer-review')), findsOneWidget);
        await tester.tap(find.byKey(const Key('spotify-review-keep-0')));
        await tester.pumpAndSettle();
        expect(gw.recordedReviewDecisions[0], 'keep');

        // Finish review -> Done summary.
        await tester.tap(
          find.byKey(const Key('spotify-transfer-finish-review')),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('spotify-transfer-done')), findsOneWidget);
        expect(find.textContaining('Added 12 track(s)'), findsOneWidget);
        expect(find.textContaining('1 playlist(s) created'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Interrupted transfer shows resume banner and Resume completes cleanly',
      (tester) async {
        final gw = FakeCoreGateway()
          ..scriptedResumable = const TransferResumableEntity(
            sourceKind: 'playlist',
            sourceId: 'pl_sp_1',
            name: 'Late Night Vinyl',
            destKind: 'playlist',
            destName: 'Late Night Vinyl',
            searched: 7,
            total: 12,
          );
        addTearDown(gw.dispose);

        await tester.pumpWidget(
          _wrapApp(
            gateway: gw,
            child: SpotifyTransferScreen(onBack: () {}),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('spotify-transfer-resumable')),
          findsOneWidget,
        );
        expect(find.textContaining('7/12 tracks matched'), findsOneWidget);

        await tester.tap(find.byKey(const Key('spotify-transfer-resume')));
        await tester.pumpAndSettle();

        expect(gw.lastTransferWasResume, isTrue);
        expect(find.byKey(const Key('spotify-transfer-done')), findsOneWidget);
        expect(find.textContaining('Added 12 track(s)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
