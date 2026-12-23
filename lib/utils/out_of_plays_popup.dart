/// Popup « À demain ! » (1.1.5, point 12) : affichée quand le joueur n'a plus
/// aucune partie jouable, parties du jour et réserve bonus comprises.
///
/// Mémorisation locale, par compte (uid) et par appareil, sans écriture
/// serveur :
///  - au plus une fois par jour (date de l'appareil) ;
///  - jamais plus après « Ne plus afficher ce message ».
/// Elle ne change aucune règle de jeu.
library;

import 'package:shared_preferences/shared_preferences.dart';

const String kOutOfPlaysPopupTitle = 'À demain !';
const String kOutOfPlaysPopupBody =
    'Vous avez joué toutes vos parties du jour. '
    'Revenez demain pour de nouvelles chances !';
const String kOutOfPlaysPopupButton = "J'ai compris";
const String kOutOfPlaysPopupOptOut = 'Ne plus afficher ce message';

String outOfPlaysPopupShownDayKey(String accountId) =>
    'out_of_plays_popup_shown_day/$accountId';
String outOfPlaysPopupOptOutKey(String accountId) =>
    'out_of_plays_popup_opt_out/$accountId';

String outOfPlaysPopupDayKey(DateTime now) =>
    '${now.year.toString().padLeft(4, '0')}-'
    '${now.month.toString().padLeft(2, '0')}-'
    '${now.day.toString().padLeft(2, '0')}';

// Déjà présentée pendant cette session de l'app, pour ce compte et ce jour :
// évite un double affichage si l'écran est reconstruit avant l'écriture.
final Set<String> _presentedThisSession = {};

/// Comptes concernés : joueurs connectés (ni invité, ni commerçant, ni admin).
bool isOutOfPlaysPopupAudience({
  required String accountId,
  required bool isGuestOrAnonymous,
  String? userRole,
}) =>
    accountId.isNotEmpty &&
    !isGuestOrAnonymous &&
    userRole != 'commercant' &&
    userRole != 'admin';

/// Indique si la popup doit être présentée maintenant, et l'enregistre comme
/// vue pour aujourd'hui. Stockage indisponible : pas d'affichage.
Future<bool> takeOutOfPlaysPopup(String accountId, DateTime now,
    {SharedPreferences? prefs}) async {
  final day = outOfPlaysPopupDayKey(now);
  if (accountId.isEmpty || !_presentedThisSession.add('$accountId|$day')) {
    return false;
  }
  try {
    final store = prefs ?? await SharedPreferences.getInstance();
    if (store.getBool(outOfPlaysPopupOptOutKey(accountId)) == true) {
      return false;
    }
    final shownKey = outOfPlaysPopupShownDayKey(accountId);
    if (store.getString(shownKey) == day) {
      return false;
    }
    await store.setString(shownKey, day);
    return true;
  } catch (_) {
    return false;
  }
}

/// « Ne plus afficher ce message » : la popup ne revient plus pour ce compte
/// sur cet appareil.
Future<void> optOutOfOutOfPlaysPopup(String accountId,
    {SharedPreferences? prefs}) async {
  if (accountId.isEmpty) return;
  try {
    final store = prefs ?? await SharedPreferences.getInstance();
    await store.setBool(outOfPlaysPopupOptOutKey(accountId), true);
  } catch (_) {}
}

/// Réservé aux tests : oublie les affichages de la session en cours.
void resetOutOfPlaysPopupSessionForTesting() => _presentedThisSession.clear();
