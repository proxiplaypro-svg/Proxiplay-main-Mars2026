import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:proxi_play/widgets/referral_game_card.dart';

void main() {
  test('jeu terminé : image grisée ; jeu actif : image en couleur', () {
    expect(isReferralGameEnded({'status': 'active'}), isFalse);
    expect(isReferralGameEnded({'status': 'ended'}), isTrue);
    expect(isReferralGameEnded({'status': 'ended_hidden'}), isTrue);
    expect(isReferralGameEnded({'status': 'active'}, winnerLabel: 'Gagné par Léa'), isTrue);
  });

  test('la carte applique le gris au seul cas terminé', () {
    final source = File('lib/widgets/referral_game_card.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'\s+'), '');
    final wide = source.indexOf('?(isEnded');
    expect(wide, greaterThan(-1));
    expect(source.indexOf('ColorFiltered(', wide), greaterThan(wide));
    expect(source, contains('BlendMode.saturation'));
    expect(source, contains('isEnded:isEnded,'));
    expect('desaturateImage:isEnded,'.allMatches(source).length, 2);
  });
}
