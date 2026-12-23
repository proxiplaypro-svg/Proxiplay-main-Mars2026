import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proxi_play/components/out_of_plays_popup_dialog.dart';
import 'package:proxi_play/utils/out_of_plays_popup.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    resetOutOfPlaysPopupSessionForTesting();
  });

  test('textes validés (point 12)', () {
    expect(kOutOfPlaysPopupTitle, 'À demain !');
    expect(kOutOfPlaysPopupBody,
        'Vous avez joué toutes vos parties du jour. Revenez demain pour de nouvelles chances !');
    expect(kOutOfPlaysPopupButton, "J'ai compris");
    expect(kOutOfPlaysPopupOptOut, 'Ne plus afficher ce message');
  });

  test('au plus une fois par jour, même après un redémarrage de l\'app', () async {
    final prefs = await SharedPreferences.getInstance();
    final day1 = DateTime(2027, 1, 5, 21, 0);
    expect(await takeOutOfPlaysPopup('u1', day1, prefs: prefs), isTrue);
    expect(await takeOutOfPlaysPopup('u1', day1, prefs: prefs), isFalse);
    resetOutOfPlaysPopupSessionForTesting(); // nouvelle session de l'app
    expect(await takeOutOfPlaysPopup('u1', day1.add(const Duration(hours: 2)), prefs: prefs),
        isFalse);
    expect(await takeOutOfPlaysPopup('u1', DateTime(2027, 1, 6, 9), prefs: prefs), isTrue);
  });

  test('par compte : un autre joueur sur le même appareil la voit', () async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime(2027, 1, 5, 21);
    expect(await takeOutOfPlaysPopup('u1', now, prefs: prefs), isTrue);
    expect(await takeOutOfPlaysPopup('u2', now, prefs: prefs), isTrue);
  });

  test('« Ne plus afficher ce message » : plus jamais pour ce compte', () async {
    final prefs = await SharedPreferences.getInstance();
    await optOutOfOutOfPlaysPopup('u1', prefs: prefs);
    for (var d = 1; d <= 10; d++) {
      resetOutOfPlaysPopupSessionForTesting();
      expect(await takeOutOfPlaysPopup('u1', DateTime(2027, 2, d), prefs: prefs), isFalse);
    }
    expect(await takeOutOfPlaysPopup('u2', DateTime(2027, 2, 1), prefs: prefs), isTrue);
  });

  test('compte vide, invité, commerçant ou admin : jamais', () async {
    expect(await takeOutOfPlaysPopup('', DateTime(2027, 1, 5)), isFalse);
    expect(isOutOfPlaysPopupAudience(accountId: 'u1', isGuestOrAnonymous: false), isTrue);
    expect(isOutOfPlaysPopupAudience(accountId: 'u1', isGuestOrAnonymous: true), isFalse);
    expect(isOutOfPlaysPopupAudience(accountId: 'u1', isGuestOrAnonymous: false, userRole: 'commercant'),
        isFalse);
    expect(isOutOfPlaysPopupAudience(accountId: 'u1', isGuestOrAnonymous: false, userRole: 'admin'),
        isFalse);
    expect(isOutOfPlaysPopupAudience(accountId: '', isGuestOrAnonymous: false), isFalse);
  });

  Future<bool?> openDialog(WidgetTester tester) async {
    bool? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showDialog<bool>(
                context: context, builder: (_) => const OutOfPlaysPopupDialog());
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('À demain !'), findsOneWidget);
    expect(find.text(kOutOfPlaysPopupBody), findsOneWidget);
    expect(find.text('Ne plus afficher ce message'), findsOneWidget);
    return result;
  }

  testWidgets('« J\'ai compris » sans cocher : la popup pourra revenir', (tester) async {
    bool? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showDialog<bool>(
                context: context, builder: (_) => const OutOfPlaysPopupDialog());
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text("J'ai compris"));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(find.text('À demain !'), findsNothing);
  });

  testWidgets('case cochée puis « J\'ai compris » : ne plus afficher', (tester) async {
    bool? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showDialog<bool>(
                context: context, builder: (_) => const OutOfPlaysPopupDialog());
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ne plus afficher ce message'));
    await tester.pump();
    await tester.tap(find.text("J'ai compris"));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('la popup affiche titre, texte et case', (tester) async {
    await openDialog(tester);
  });

  test('branchée sur l\'accueil et la fiche du jeu, hors partie QR encore possible', () {
    final home = File('lib/pages/joueur/home_joueur_page/home_joueur_page_widget.dart').readAsStringSync();
    expect(home, contains('presentOutOfPlaysPopupIfNeeded(context)'));
    final detail =
        File('lib/pages/joueur/jeu_detail_joueur_page/jeu_detail_joueur_page_widget.dart').readAsStringSync();
    expect(detail, contains('presentOutOfPlaysPopupIfNeeded(context)'));
    expect(detail, contains('noRemainingParts && !shopPlayStillPossible'));
  });
}
