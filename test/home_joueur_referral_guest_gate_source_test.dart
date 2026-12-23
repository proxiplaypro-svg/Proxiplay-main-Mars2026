import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Regression guard for finding #1 (mini-audit): an unauthenticated guest
/// (FFAppState().isGuest, no Firebase session at all) could reach
/// HomeJoueurPageWidget - requireAuth only checks appStateNotifier.loggedIn,
/// which is also true for a local guest flag - and the referral_games
/// StreamBuilder ran its query unconditionally, hitting Firestore with
/// request.auth == null (referral_games requires request.auth != null).
/// Reproduced with a rules-emulator test during the mini-audit: the read was
/// denied (no data leak), but it fired a permission-denied error on a live
/// listener for nothing.
///
/// Same convention as test/play_joueur_ticket_gate_source_test.dart: this
/// FlutterFlow widget depends on Firebase/GamesRecord/FirebaseAuth not
/// available in this environment, so the call-site wiring is guarded
/// directly from the source text instead of a full widget test.
void main() {
  final source = File(
    'lib/pages/joueur/home_joueur_page/home_joueur_page_widget.dart',
  ).readAsStringSync();

  // The referral game has its own section since 27/10/2026
  // (_buildReferralGamesZone); the guard now opens that method.
  final zoneStart =
      source.indexOf('Widget _buildReferralGamesZone(BuildContext context)');
  final guardStart = zoneStart >= 0
      ? source.indexOf('if (isGuestOrAnonymous ||', zoneStart)
      : -1;
  // The single listener is opened only after the guard (1.1.5).
  const streamCall = '_listenActiveReferralGames();';
  final guardEnd =
      guardStart >= 0 ? source.indexOf(streamCall, guardStart) : -1;

  setUpAll(() {
    expect(guardStart, greaterThan(-1),
        reason: 'the referral-games guard clause was not found - has this '
            'call site moved or been rewritten?');
    expect(guardEnd, greaterThan(guardStart));
  });

  group('home_joueur_page referral_games guest gate (regression)', () {
    test('the drawn-game slot has the same guard before any query (1.1.5)', () {
      final drawnStart = source
          .indexOf('Widget _buildDrawnReferralGameZone(BuildContext context)');
      expect(drawnStart, greaterThan(-1));
      final guard = source.indexOf('if (isGuestOrAnonymous ||', drawnStart);
      final listen = source.indexOf(streamCall, drawnStart);
      final load = source.indexOf('_loadLastDrawnReferralGame()', drawnStart);
      expect(guard, greaterThan(drawnStart));
      expect(listen, greaterThan(guard));
      expect(load, greaterThan(listen));
      expect(source.substring(guard, listen),
          contains('return const SizedBox.shrink();'));
    });

    test(
        'the guard ahead of the referral_games query rejects a guest '
        'before it fires', () {
      final block = source.substring(guardStart, guardEnd);
      expect(block, contains('isGuestOrAnonymous'));
      expect(block, contains('currentUserUid.isEmpty'));
    });

    test(
        'the guard hides the whole section (no space) instead of '
        'building the StreamBuilder', () {
      final block = source.substring(guardStart, guardEnd);
      expect(block, contains('return const SizedBox.shrink();'));
    });
  });
}
