import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proxi_play/backend/schema/enums/enums.dart';
import 'package:proxi_play/backend/schema/games_record.dart';
import 'package:proxi_play/components/shown_in_store_notice.dart';
import 'package:proxi_play/components/shown_in_store_switch_card.dart';
import 'package:proxi_play/utils/game_shown_in_store.dart';

class _Firestore extends Fake implements FirebaseFirestore {}

class _Reference extends Fake implements DocumentReference<Map<String, dynamic>> {
  _Reference(this.id);
  @override
  final String id;
  @override
  String get path => 'games/$id';
  @override
  FirebaseFirestore get firestore => _Firestore();
}

GamesRecord _game(Map<String, dynamic> data) =>
    GamesRecord.getDocumentFromData(data, _Reference('g1'));

void main() {
  test('champ absent = non ; lu depuis shown_in_store', () {
    expect(_game({}).shownInStore, isFalse);
    expect(_game({'shown_in_store': true}).shownInStore, isTrue);
    expect(_game({'shown_in_store': 'oui'}).shownInStore, isFalse);
  });

  test('mention joueur : seulement si affiché, jamais pour un jeu QR uniquement', () {
    expect(shouldShowShownInStoreNotice(shownInStore: true, accessMode: AccessMode.public), isTrue);
    expect(shouldShowShownInStoreNotice(shownInStore: false, accessMode: AccessMode.public), isFalse);
    expect(shouldShowShownInStoreNotice(shownInStore: true, accessMode: AccessMode.qr_only), isFalse);
  });

  test('textes validés', () {
    expect(kShownInStorePlayerNotice,
        'Ce jeu est affiché en boutique : scannez son QR code sur place pour une chance supplémentaire par jour.');
    expect(kPrintPosterAfterCreation, 'Imprimez l’affiche de votre jeu et posez-la en boutique');
    expect(kShownInStoreSwitchLabel, 'Jeu affiché en boutique');
  });

  testWidgets('encart joueur', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ShownInStoreNotice())));
    expect(find.text(kShownInStorePlayerNotice), findsOneWidget);
  });

  testWidgets('interrupteur commerçant : non → oui enregistré', (tester) async {
    final calls = <List<Object>>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ShownInStoreSwitchCard(
                game: _game({}), save: (id, shown) async => calls.add([id, shown])))));
    expect(find.text('Non'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Oui'), findsOneWidget);
    expect(calls, [
      ['g1', true]
    ]);
  });

  testWidgets('interrupteur commerçant : échec serveur, retour à la valeur précédente', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ShownInStoreSwitchCard(
                game: _game({'shown_in_store': true}),
                save: (id, shown) async => throw Exception('refusé')))));
    expect(find.text('Oui'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Oui'), findsOneWidget);
    expect(find.text('Enregistrement impossible. Réessayez.'), findsOneWidget);
  });

  test('branchements : fiche joueur, fiche commerçant, fenêtre après création', () {
    String compact(String path) => File(path).readAsStringSync().replaceAll(RegExp(r'\s+'), '');
    final player = compact('lib/pages/joueur/jeu_detail_joueur_page/jeu_detail_joueur_page_widget.dart');
    expect('constShownInStoreNotice()'.allMatches(player).length, 2);
    expect(player, contains('shouldShowShownInStoreNotice(shownInStore:gameDoc.shownInStore,accessMode:gameDoc.accessMode)'));
    final merchant = compact('lib/pages/commercant/jeu_detail_commercant_page/jeu_detail_commercant_page_widget.dart');
    expect(merchant, contains('ShownInStoreSwitchCard(game:game)'));
    final creation = compact('lib/pages/commercant/add_game_commercant_page/add_game_commercant_page_widget.dart');
    expect(creation, contains('content:constText(kPrintPosterAfterCreation'));
    expect(creation, contains("Text('Imprimerl’affiche')"));
  });
}
