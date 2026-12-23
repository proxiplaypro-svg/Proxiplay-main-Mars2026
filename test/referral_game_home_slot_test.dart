import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proxi_play/utils/referral_game_home_slot.dart';

Map<String, dynamic> game(String status, String drawStatus, DateTime drawnAt) => {
      'status': status,
      'draw_status': drawStatus,
      'drawn_at': Timestamp.fromDate(drawnAt),
    };

void main() {
  final oct = DateTime(2026, 10, 30);
  final dec = DateTime(2026, 12, 10);
  final jan = DateTime(2027, 1, 18);

  test('le dernier jeu tiré et visible est affiché, sans limite de durée', () {
    expect(lastDrawnReferralGameIndex([game('ended', 'completed', oct)]), 0);
    expect(
        lastDrawnReferralGameIndex([
          game('ended', 'completed', oct),
          game('ended', 'completed', dec),
        ]),
        1);
  });

  test('dernier jeu masqué : rien, et l\'ancien jeu « test » ne réapparaît pas', () {
    expect(
        lastDrawnReferralGameIndex([
          game('ended', 'completed', oct),
          game('ended_hidden', 'completed', dec),
        ]),
        isNull);
  });

  test('réaffiché depuis l\'Admin : il revient', () {
    expect(
        lastDrawnReferralGameIndex([
          game('ended', 'completed', oct),
          game('ended', 'completed', dec),
        ]),
        1);
  });

  test('dernier jeu clos sans ticket : rien, pas l\'ancien jeu', () {
    expect(
        lastDrawnReferralGameIndex([
          game('ended', 'completed', dec),
          game('ended', 'no_eligible_entries', jan),
        ]),
        isNull);
  });

  test('aucun jeu terminé ou date absente', () {
    expect(lastDrawnReferralGameIndex([]), isNull);
    expect(lastDrawnReferralGameIndex([{'status': 'ended', 'draw_status': 'completed'}]), 0);
    expect(
        lastDrawnReferralGameIndex([
          {'status': 'ended_hidden', 'draw_status': 'completed'},
          game('ended', 'completed', oct),
        ]),
        1);
  });

  test('la requête porte sur les jeux terminés, visibles ou masqués', () {
    expect(kTerminatedReferralGameStatuses, ['ended', 'ended_hidden']);
  });
}
