import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:proxi_play/utils/prize_claim_instruction.dart';

void main() {
  test('lot remis par le commerçant : présenter le code au commerçant', () {
    expect(prizeClaimInstruction('merchant'), 'Présentez ce code au commerçant');
  });

  test('lot remis par ProxiPlay : jamais renvoyé vers le commerçant (point 10)', () {
    final text = prizeClaimInstruction('platform');
    expect(text, 'Communiquez ce code à ProxiPlay pour recevoir votre lot');
    expect(text.toLowerCase(), isNot(contains('commerçant')));
  });

  test('partenaire ou à vérifier : consigne neutre, sans commerçant', () {
    for (final type in ['partner', 'review', '']) {
      expect(prizeClaimInstruction(type).toLowerCase(), isNot(contains('commerçant')), reason: type);
    }
  });

  test('la fiche du lot utilise la consigne selon qui remet le lot', () {
    final source = File('lib/pages/joueur/lot_detail_joueur_page/lot_detail_joueur_page_widget.dart')
        .readAsStringSync();
    expect(source, contains('prizeClaimInstruction(prize.fulfillmentType)'));
    expect(source, isNot(contains("const Text('Présentez ce code au commerçant'")));
  });
}
