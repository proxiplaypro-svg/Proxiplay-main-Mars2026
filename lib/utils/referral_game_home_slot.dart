/// Rubrique « Le jeu du parrainage » de l'accueil (1.1.5, point 13) : quel
/// jeu tiré afficher. Seul le dernier jeu terminé compte (le plus récent
/// `drawn_at` parmi les jeux `ended` et `ended_hidden`), et seulement s'il a
/// un gagnant (`draw_status == 'completed'`) et reste visible
/// (`status == 'ended'`). Masqué depuis l'Admin, ou clos sans ticket
/// (`no_eligible_entries`) : rien, et jamais un ancien jeu à sa place.
/// Affiché pendant [kDrawnReferralGameDisplayDays] jours après le tirage.
library;

import 'package:cloud_firestore/cloud_firestore.dart';

/// Durée d'affichage d'un jeu tiré sur l'accueil, en jours.
const int kDrawnReferralGameDisplayDays = 14;

/// Statuts d'un jeu terminé, visible ou masqué depuis l'Admin.
const List<String> kTerminatedReferralGameStatuses = ['ended', 'ended_hidden'];

DateTime _drawnAt(Map<String, dynamic> data) {
  final value = data['drawn_at'];
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return DateTime.fromMillisecondsSinceEpoch(0);
}

/// Position du jeu à afficher dans [games] (données des documents tirés),
/// ou null quand il n'y a rien à afficher.
int? lastDrawnReferralGameIndex(List<Map<String, dynamic>> games,
    {required DateTime now}) {
  int? latest;
  for (var i = 0; i < games.length; i++) {
    if (latest == null || _drawnAt(games[i]).isAfter(_drawnAt(games[latest]))) {
      latest = i;
    }
  }
  if (latest == null ||
      games[latest]['status'] != 'ended' ||
      games[latest]['draw_status'] != 'completed' ||
      now.difference(_drawnAt(games[latest])).inDays >=
          kDrawnReferralGameDisplayDays) {
    return null;
  }
  return latest;
}

QueryDocumentSnapshot<Map<String, dynamic>>? pickLastDrawnReferralGame(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    {required DateTime now}) {
  final index = lastDrawnReferralGameIndex(
      docs.map((doc) => doc.data()).toList(growable: false),
      now: now);
  return index == null ? null : docs[index];
}
