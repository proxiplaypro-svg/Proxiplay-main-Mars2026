import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proxi_play/utils/referral_game_home_slot.dart';

Map<String, dynamic> game(String status, String drawStatus, DateTime drawnAt) => {
      'status': status,
      'draw_status': drawStatus,
      'drawn_at': Timestamp.fromDate(drawnAt),
    };

void main() {
  final now = DateTime(2027, 1, 20, 12);
  final old = DateTime(2026, 10, 30); // le jeu « test »
  final recent = now.subtract(const Duration(days: 3));
  final latest = now.subtract(const Duration(days: 1));

  int? pick(List<Map<String, dynamic>> games, {DateTime? at}) =>
      lastDrawnReferralGameIndex(games, now: at ?? now);

  test('le dernier jeu tiré et visible est affiché', () {
    expect(pick([game('ended', 'completed', recent)]), 0);
    expect(pick([game('ended', 'completed', recent), game('ended', 'completed', latest)]), 1);
  });

  test('disparition 14 jours après le tirage', () {
    final drawn = DateTime(2027, 1, 1, 18);
    final games = [game('ended', 'completed', drawn)];
    expect(pick(games, at: drawn.add(const Duration(days: 13, hours: 23))), 0);
    expect(pick(games, at: drawn.add(const Duration(days: 14))), isNull);
    expect(kDrawnReferralGameDisplayDays, 14);
  });

  test('dernier jeu masqué : rien, et l\'ancien jeu « test » ne réapparaît pas', () {
    expect(pick([game('ended', 'completed', old), game('ended_hidden', 'completed', recent)]),
        isNull);
  });

  test('réaffiché depuis l\'Admin : il revient (dans les 14 jours)', () {
    expect(pick([game('ended', 'completed', old), game('ended', 'completed', recent)]), 1);
  });

  test('dernier jeu clos sans ticket : rien, pas l\'ancien jeu', () {
    expect(pick([game('ended', 'completed', recent), game('ended', 'no_eligible_entries', latest)]),
        isNull);
  });

  test('aucun jeu terminé', () {
    expect(pick([]), isNull);
  });

  test('la requête porte sur les jeux terminés, visibles ou masqués', () {
    expect(kTerminatedReferralGameStatuses, ['ended', 'ended_hidden']);
  });
}
