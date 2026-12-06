import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:proxi_play/app_state.dart';
import 'package:proxi_play/index.dart';
import 'package:proxi_play/services/ad_system_service.dart';
import 'package:proxi_play/utils/ad_destination.dart';
import 'package:proxi_play/widgets/ad_banner_zone.dart';
import 'package:proxi_play/widgets/open_ad_gate.dart';

final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=');

const _referral = 'proxiplay://proxiplay.com/parrainageCommercantPage';
const _referralScreenText = 'Écran parrainage commerçant';

class _FakeAds extends AdSystemService {
  _FakeAds(this.config);
  final AdPlacementConfig config;
  final events = <String>[];

  @override
  Future<AdPlacementConfig> getDisplayablePlacement(String placement,
          {required bool signedIn}) async =>
      config;
  @override
  Future<void> recordImpression(String placement, {String campaignId = ''}) async =>
      events.add('impression:$placement:$campaignId');
  @override
  Future<void> recordClick(String placement, {String campaignId = ''}) async =>
      events.add('click:$placement:$campaignId');
}

AdPlacementConfig _ad(String destination) => AdPlacementConfig(
      enabled: true,
      imageUrl: 'https://ads.example/creative.png',
      destinationUrl: destination,
      startAt: null,
      endAt: null,
      frequencyCapHours: 0,
      campaignId: 'c1',
    );

/// The real route names, at the real paths, with a stand-in screen.
GoRouter _router(Widget home) => GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, __) => home, routes: [
          GoRoute(
            name: ParrainageCommercantPageWidget.routeName,
            path: ParrainageCommercantPageWidget.routePath,
            builder: (_, __) =>
                const Scaffold(body: Text(_referralScreenText)),
          ),
        ]),
      ],
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

void main() {
  group('resolveAdDestination', () {
    test('the merchant referral screen saved by the Admin opens in the app', () {
      final destination = resolveAdDestination(_referral);
      expect(destination.kind, AdDestinationKind.appScreen);
      expect(destination.routeName, ParrainageCommercantPageWidget.routeName);
      expect(resolveAdDestination('  $_referral  ').routeName,
          ParrainageCommercantPageWidget.routeName);
    });

    test('a web page keeps opening outside the app', () {
      final destination = resolveAdDestination('https://example.org/offre');
      expect(destination.kind, AdDestinationKind.external);
      expect(destination.url, 'https://example.org/offre');
    });

    test('empty: no action', () {
      expect(resolveAdDestination('').kind, AdDestinationKind.none);
      expect(resolveAdDestination('   ').kind, AdDestinationKind.none);
    });

    test('an unlisted or malformed app link does nothing and is never handed to the phone', () {
      for (final value in [
        'proxiplay://proxiplay.com/homeAdminPage',
        'proxiplay://proxiplay.com/',
        'proxiplay://proxiplay.com/parrainageCommercantPage/x',
        'proxiplay://proxiplay.com/parrainageCommercantPage?x=1',
        'proxiplay://proxiplay.com/parrainageCommercantPage#x',
        'proxiplay://game/parrainageCommercantPage',
        'PROXIPLAY://evil.example/parrainageCommercantPage',
      ]) {
        expect(resolveAdDestination(value).kind, AdDestinationKind.none,
            reason: value);
      }
    });

    test('every listed screen matches a real player route', () {
      final routes = {
        ParrainageCommercantPageWidget.routePath:
            ParrainageCommercantPageWidget.routeName,
        ParrainageJoueurPageWidget.routePath:
            ParrainageJoueurPageWidget.routeName,
        LotsJoueurPageWidget.routePath: LotsJoueurPageWidget.routeName,
        FavorisJoueurPageWidget.routePath: FavorisJoueurPageWidget.routeName,
        ProfilJoueurPageWidget.routePath: ProfilJoueurPageWidget.routeName,
      };
      expect(kAdAppScreens, routes);
      for (final path in kAdAppScreens.keys) {
        expect(
            resolveAdDestination('proxiplay://proxiplay.com/$path').routeName,
            routes[path]);
      }
    });
  });

  testWidgets('tapping a Home banner set to the referral screen opens it in the app',
      (tester) async {
    final ads = _FakeAds(_ad(_referral));
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: _router(Scaffold(
        body: ListView(children: [
          AdBannerZone(
            placement: 'home_banner',
            configFuture: Future.value(_ad(_referral)),
            service: ads,
            imageProviderFor: (_) => MemoryImage(_png),
          ),
        ]),
      )),
    ));
    await _settle(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Image));
    await tester.pumpAndSettle();
    expect(find.text(_referralScreenText), findsOneWidget);
    expect(ads.events, contains('click:home_banner:c1'));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('tapping the opening ad set to the referral screen closes it and opens the screen',
      (tester) async {
    OpenAdGate.resetAttemptForTest();
    FFAppState().adOpenLastShownAt = null;
    final ads = _FakeAds(_ad(_referral));
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: _router(OpenAdGate(
        service: ads,
        signedIn: true,
        imageProviderFor: (_) => MemoryImage(_png),
        child: const Scaffold(body: Text('Accueil joueur')),
      )),
    ));
    await _settle(tester);
    final overlay = find.byKey(const ValueKey('open-ad-overlay'));
    expect(overlay, findsOneWidget);
    await tester.tap(find.descendant(of: overlay, matching: find.byType(Image)));
    await tester.pumpAndSettle();
    expect(find.text(_referralScreenText), findsOneWidget);
    expect(overlay, findsNothing);
    expect(ads.events, contains('click:open:c1'));
  });
}
