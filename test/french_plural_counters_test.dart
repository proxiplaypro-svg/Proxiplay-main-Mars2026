import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:proxi_play/utils/french_plural.dart';

void main() {
  test('singulier pour 0 et 1, pluriel à partir de 2', () {
    expect(frenchCount(0, 'lot'), '0 lot');
    expect(frenchCount(1, 'lot'), '1 lot');
    expect(frenchCount(2, 'lot'), '2 lots');
    expect(frenchCount(0, 'jeu', 'jeux'), '0 jeu');
    expect(frenchCount(1, 'jeu', 'jeux'), '1 jeu');
    expect(frenchCount(2, 'jeu', 'jeux'), '2 jeux');
    expect(frenchPlural(0, 'retiré'), 'retiré');
    expect(frenchPlural(1, 'expiré'), 'expiré');
    expect(frenchPlural(2, 'expiré'), 'expirés');
    expect(frenchPlural(1.5, 'jour'), 'jour');
    expect(frenchPlural(2.0, 'jour'), 'jours');
  });

  test('tranches des statistiques du défi', () {
    expect(dayBucketLabel('0'), '0 jour');
    expect(dayBucketLabel('1'), '1 jour');
    expect(dayBucketLabel('2'), '2 jours');
    expect(dayBucketLabel('2-5'), '2-5 jours');
    expect(dayBucketLabel('10+'), '10+ jours');
  });

  final sources = <String, List<String>>{
    'lib/pages/joueur/lots_joueur_page/lots_joueur_page_widget.dart': [
      "frenchCount(items.length, 'lot')",
      "frenchPlural(claimed, 'retiré')",
      "frenchPlural(expired, 'expiré')",
    ],
    'lib/pages/commercant/jeu_detail_commercant_page/jeu_detail_commercant_page_widget.dart': [
      "frenchPlural(int.tryParse(count) ?? 2, 'lot')",
    ],
    'lib/components/bonus_game_card_widget.dart': ["frenchCount(state.targetDays, 'jour')"],
    'lib/components/monthly_challenge_banner_widget.dart': [
      "frenchCount(state.targetDays, 'jour')",
      "frenchPlural(state.targetDays, 'différent')",
    ],
    'lib/delete_comm_admin_page/delete_comm_admin_page_widget.dart': [
      "frenchCount(columnCount, 'jeu', 'jeux')",
    ],
    'lib/pages/admin/monthly_challenge_stats_admin_page/monthly_challenge_stats_admin_page_widget.dart': [
      "frenchCount(targetDays, 'jour')",
      'dayBucketLabel(bucket.label)',
    ],
  };
  test('chaque compteur corrigé utilise la règle commune', () {
    sources.forEach((path, needles) {
      final source = File(path).readAsStringSync();
      for (final needle in needles) {
        expect(source, contains(needle), reason: path);
      }
      expect(source, isNot(contains("== 1 ? '' : 's'")), reason: path);
      expect(source, isNot(contains("== '1' ? '' : 's'")), reason: path);
    });
  });
}
