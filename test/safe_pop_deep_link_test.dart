// Régression : sur un écran ouvert par lien profond (pub d'ouverture vers
// « Parrainage commerçant » en 1.1.4/1.1.5), le retour réaffichait la page de
// connexion à un joueur toujours connecté, ce qui ressemblait à une
// déconnexion. Voir shouldSafePopPop (account_routing_logic.dart).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:proxi_play/auth/firebase_auth/account_routing_logic.dart';

const _login = 'Page de connexion';
const _home = 'Accueil joueur';
const _referral = 'Parrainage commerçant';

/// Same shape as the app router: '/' always shows the login page and every
/// screen is a sub-route of it.
GoRouter _router() => GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => const Scaffold(body: Text(_login)),
        routes: [
          GoRoute(
            path: 'homeJoueurPage',
            builder: (_, __) => const Scaffold(body: Text(_home)),
          ),
          GoRoute(
            path: 'parrainageCommercantPage',
            builder: (_, __) => const Scaffold(body: Text(_referral)),
          ),
        ],
      ),
    ]);

List<String> _stack(GoRouter router) => router
    .routerDelegate.currentConfiguration.matches
    .map((match) => match.matchedLocation)
    .toList();

void main() {
  group('shouldSafePopPop', () {
    test('nothing to pop: never pops', () {
      expect(shouldSafePopPop(canPop: false, isLoggedIn: true, stackLocations: const ['/']), isFalse);
      expect(shouldSafePopPop(canPop: false, isLoggedIn: false, stackLocations: const ['/']), isFalse);
    });

    test('signed in, the screen sits directly on the login page: does not pop', () {
      expect(
          shouldSafePopPop(canPop: true, isLoggedIn: true,
              stackLocations: const ['/', '/parrainageCommercantPage']),
          isFalse);
    });

    test('signed in, a screen pushed over the Home: pops back to it', () {
      expect(
          shouldSafePopPop(canPop: true, isLoggedIn: true,
              stackLocations: const ['/', '/homeJoueurPage', '/parrainageCommercantPage']),
          isTrue);
    });

    test('signed out: pops, back to the login page as before', () {
      expect(
          shouldSafePopPop(canPop: true, isLoggedIn: false,
              stackLocations: const ['/', '/inscriptionPage']),
          isTrue);
    });
  });

  testWidgets('a deep link replaces the stack: the login page is right below the screen',
      (tester) async {
    final router = _router();
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    router.go('/homeJoueurPage');
    await tester.pumpAndSettle();

    // What Android (onNewIntent) and iOS (openURL) hand to Flutter.
    await tester.binding.handlePushRoute('/parrainageCommercantPage');
    await tester.pumpAndSettle();
    expect(find.text(_referral), findsOneWidget);
    expect(_stack(router), ['/', '/parrainageCommercantPage'],
        reason: 'the Home is gone, the login page is right below');
    expect(router.canPop(), isTrue,
        reason: 'safePop used to pop here, onto the login page');
    expect(shouldSafePopPop(canPop: router.canPop(), isLoggedIn: true,
        stackLocations: _stack(router)), isFalse);
  });

  testWidgets('the screen pushed from the app (ads in this version, push, Home button) pops back to the Home',
      (tester) async {
    final router = _router();
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    router.go('/homeJoueurPage');
    await tester.pumpAndSettle();
    router.push('/parrainageCommercantPage');
    await tester.pumpAndSettle();
    expect(find.text(_referral), findsOneWidget);
    expect(shouldSafePopPop(canPop: router.canPop(), isLoggedIn: true,
        stackLocations: _stack(router)), isTrue);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text(_home), findsOneWidget);
  });
}
