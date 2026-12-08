import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proxi_play/components/game_prize_deadline_rule.dart';
import 'package:proxi_play/utils/merchant_referral_reward.dart';
import 'package:proxi_play/utils/prize_value_format.dart';

// Lot du parrainage commercant (app_config/merchant_referral.reward) : meme
// structure que le lot d'un jeu, lu sans nouvelle version de l'app.
void main() {
  final now = DateTime.utc(2026, 11, 25, 22, 30); // 23 h 30 a Paris

  Map<String, dynamic> config(Map<String, dynamic>? reward) =>
      {'enabled': true, if (reward != null) 'reward': reward};

  group('readMerchantReferralReward', () {
    test('lot valide sans date limite', () {
      final reward = readMerchantReferralReward(
          config({'prize_description': ' Carte cadeau de 50 € ', 'prize_value': 50, 'version': 1}),
          now: now);
      expect(reward, isNotNull);
      expect(reward!.description, 'Carte cadeau de 50 €');
      expect(reward.value, 50);
      expect(reward.deadline, isNull);
      expect(reward.valueText, '50 €');
    });

    test('date limite du jour meme encore valide, date passee = aucun lot', () {
      final today = Timestamp.fromDate(DateTime.utc(2026, 11, 25, 22, 59, 59));
      final yesterday = Timestamp.fromDate(DateTime.utc(2026, 11, 24, 22, 59, 59));
      final valid = readMerchantReferralReward(
          config({'prize_description': 'Bon', 'prize_value': 12.5, 'prize_usage_deadline': today}),
          now: now);
      expect(valid?.deadline, today.toDate());
      expect(valid?.valueText, '12,5 €');
      expect(
          readMerchantReferralReward(
              config({'prize_description': 'Bon', 'prize_value': 50, 'prize_usage_deadline': yesterday}),
              now: now),
          isNull);
    });

    test('absent ou incomplet = aucun lot (texte de secours)', () {
      for (final raw in <Map<String, dynamic>?>[
        null,
        {'prize_value': 50},
        {'prize_description': 'Bon'},
        {'prize_description': 'Bon', 'prize_value': '50'},
        {'prize_description': 'Bon', 'prize_value': 0},
        {'prize_description': 'Bon', 'prize_value': 50, 'prize_usage_deadline': 'demain'},
      ]) {
        expect(readMerchantReferralReward(config(raw), now: now), isNull, reason: '$raw');
      }
      expect(readMerchantReferralReward(null), isNull);
      expect(merchantReferralRewardHeadline(null), kMerchantReferralRewardFallback);
      expect(
          merchantReferralRewardHeadline(
              const MerchantReferralReward(description: 'Carte cadeau', value: 50)),
          '50 € : Carte cadeau');
    });
  });

  test('format de la valeur : meme rendu que les autres lots', () {
    expect(formatEuroPrizeValue(50), '50 €');
    expect(formatEuroPrizeValue(12.5), '12,5 €');
    expect(formatEuroPrizeValue(19.99), '19,99 €');
    expect(formatEuroPrizeValue('7,5'), '7,5 €');
    expect(formatEuroPrizeValue(0), '');
    expect(formatEuroPrizeValue(null), '');
  });

  testWidgets('date limite : meme mention que les autres lots, rien sans date', (tester) async {
    final reward = MerchantReferralReward(
        description: 'Carte cadeau', value: 50, deadline: DateTime(2030, 6, 30, 23, 59, 59));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          GamePrizeDeadlineRule(deadline: reward.deadline, style: const TextStyle()),
          const GamePrizeDeadlineRule(deadline: null, style: TextStyle()),
        ]),
      ),
    ));
    expect(find.text('Lot à retirer ou utiliser avant le 30/06/2030'), findsOneWidget);
    expect(find.byType(Text), findsOneWidget);
  });

  test('plus aucun montant en dur dans l accueil et la page de parrainage commercant', () {
    for (final path in [
      'lib/pages/joueur/home_joueur_page/home_joueur_page_widget.dart',
      'lib/pages/joueur/parrainage_commercant_page/parrainage_commercant_page_widget.dart',
    ]) {
      final source = File(path).readAsStringSync();
      expect(source, isNot(contains('50 €')), reason: path);
      expect(source, isNot(contains('50 euros')), reason: path);
      expect(source, contains('readMerchantReferralReward('), reason: path);
      expect(source, contains('GamePrizeDeadlineRule('), reason: path);
      expect(source, contains('kMerchantReferralRewardFallback'), reason: path);
    }
  });
}
