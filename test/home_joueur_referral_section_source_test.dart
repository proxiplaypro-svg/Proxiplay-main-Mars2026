import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// "LE JEU DU PARRAINAGE" (27/10/2026): the referral game left "Jeux à la une"
/// for its own section, in this strict order on the displayed Home:
/// À la une, ad, Le jeu du parrainage, Nouveautés, Bientôt finis, Jeux terminés,
/// ad. Same convention as home_joueur_referral_guest_gate_source_test.dart:
/// the page depends on Firebase, so its wiring is checked from the source.
void main() {
  final source = File(
    'lib/pages/joueur/home_joueur_page/home_joueur_page_widget.dart',
  ).readAsStringSync();
  final compact = source.replaceAll(RegExp(r'\s+'), '');

  String methodBody(String signature) {
    final start = compact.indexOf(signature);
    expect(start, greaterThan(-1), reason: '$signature not found');
    // Ends at the next method or at the doc comment that precedes it.
    final ends = [
      compact.indexOf('Widget_build', start + signature.length),
      compact.indexOf('///', start + signature.length),
    ].where((index) => index > start);
    return compact.substring(
        start, ends.isEmpty ? compact.length : ends.reduce((a, b) => a < b ? a : b));
  }

  test('"Jeux à la une" no longer shows the referral game', () {
    final carousel = methodBody('Widget_buildFeaturedGamesCarousel(');
    expect(carousel, isNot(contains('ReferralGameCard')));
    expect(carousel, isNot(contains('_activeReferralGamesStream')));
    expect(compact, isNot(contains('showReferralGameCard')));
  });

  test('the referral card is built in one place only: its section', () {
    expect('ReferralGameCard('.allMatches(compact).length, 1);
    final section = methodBody('Widget_referralGameSection(');
    expect(section, contains("'LEJEUDUPARRAINAGE'"));
    expect(section, contains('ReferralGameCard(gameSnapshot:game,wide:true,winnerLabel:winnerLabel,)'));
    final zone = methodBody('Widget_buildReferralGamesZone(BuildContextcontext)');
    expect(zone, contains('return_referralGameSection(context,active,'));
  });

  test('the explanation promises a chance, never a win', () {
    final zone = methodBody('Widget_buildReferralGamesZone(BuildContextcontext)');
    expect(source, contains(
        "'Parrainez vos amis, obtenez des tickets et tentez votre chance\\u00A0!'"));
    expect(zone.toLowerCase(), isNot(contains('gagnez')));
  });

  test('priority slot: the active game only, never for a guest', () {
    final zone = methodBody('Widget_buildReferralGamesZone(BuildContextcontext)');
    final guard = zone.indexOf('if(isGuestOrAnonymous||currentUserUid.isEmpty){returnconstSizedBox.shrink();}');
    final listen = zone.indexOf('_listenActiveReferralGames();');
    expect(guard, greaterThan(-1));
    expect(listen, greaterThan(guard), reason: 'no query before the guest guard');
    expect(zone, contains('if(active==null){returnconstSizedBox.shrink();}'));
    expect(zone, isNot(contains('_loadLastDrawnReferralGame')));
  });

  test('drawn slot (1.1.5): only without an active game, last game only, never for a guest', () {
    final zone = methodBody('Widget_buildDrawnReferralGameZone(BuildContextcontext)');
    final guard = zone.indexOf('if(isGuestOrAnonymous||currentUserUid.isEmpty){returnconstSizedBox.shrink();}');
    final listen = zone.indexOf('_listenActiveReferralGames();');
    final noActive = zone.indexOf('if(!_activeReferralGamesLoaded||_activeReferralGame!=null){returnconstSizedBox.shrink();}');
    final drawn = zone.indexOf('_lastDrawnReferralGameFuture??=_loadLastDrawnReferralGame();');
    expect(guard, greaterThan(-1));
    expect(listen, greaterThan(guard));
    expect(noActive, greaterThan(listen), reason: 'never both an active and a drawn game');
    expect(drawn, greaterThan(noActive));
    expect(zone, contains('if(drawn==null){returnconstSizedBox.shrink();}'));
    expect(zone, contains('winnerLabel:drawn.winnerLabel'));
    expect(zone, contains("'Letirageaeulieu,mercià touslesparrains\\u00A0!'".replaceAll(' ', '')));
    // Public projection only (first name and city), never users/{winner}.
    expect(compact, contains('winnerLabel:awaitfetchReferralGameWinnerLabel(last.id)'));
    // No 14-day limit any more; the last terminated game only.
    expect(compact, isNot(contains('_drawnReferralGameDisplayDays')));
    expect(compact, contains(".where('status',whereIn:kTerminatedReferralGameStatuses)"));
    expect(compact, contains('pickLastDrawnReferralGame(snapshot.docs)'));
  });

  test('one listener of _activeReferralGamesStream, cancelled on dispose', () {
    expect('_activeReferralGamesStream.listen('.allMatches(compact).length, 1);
    expect(compact, contains('_activeReferralGamesSubscription?.cancel();'));
  });

  test('pull-to-refresh forgets the cached drawn game (Admin hiding taken into account)', () {
    final refresh = compact.substring(compact.indexOf('Future<void>_refreshHomeContent()async{'));
    final body = refresh.substring(0, refresh.indexOf('voiddidChangeAppLifecycleState'));
    expect(body, contains('_lastDrawnReferralGameFuture=null;'));
  });

  test('prize-filtered Home: drawn slot after the games, before merchant referral and ad', () {
    final start = compact.indexOf("branchName:'prize_value_filtered'");
    expect(start, greaterThan(-1));
    final branch = compact.substring(start);
    final drawn = branch.indexOf('_buildDrawnReferralGameZone(context)');
    final merchant = branch.indexOf('_buildMerchantReferralZone(context)');
    final ad = branch.indexOf('_buildAdHomeReferralBannerZone(context)');
    expect(drawn, greaterThan(-1));
    expect(merchant, greaterThan(drawn));
    expect(ad, greaterThan(merchant));
    expect(branch.indexOf('_buildReferralGamesZone(context)'), lessThan(drawn));
  });

  test('minor Home: no referral game section at all', () {
    final start = compact.indexOf("branchName:'minor_filtered'");
    final end = compact.indexOf("branchName:'prize_value_filtered'");
    final branch = compact.substring(start, end);
    expect(branch, isNot(contains('_buildReferralGamesZone(')));
    expect(branch, isNot(contains('_buildDrawnReferralGameZone(')));
  });

  test('displayed Home order: une, ad, parrainage actif, nouveautés, bientôt finis, terminés, parrainage tiré, parrainage commerçant, ad', () {
    final start = compact.indexOf('if(_showsFullGameCatalog){');
    final end = compact.indexOf("branchName:'minor_filtered'", start);
    expect(start, greaterThan(-1));
    expect(end, greaterThan(start));
    final branch = compact.substring(start, end);
    final markers = <String>[
      "'JEUX\\u00C0LAUNE'",
      '_buildAdHomeBannerZone(context)',
      '_buildReferralGamesZone(context)',
      "'NOUVEAUT\\u00C9S'",
      "'BIENT\\u00D4TFINIS'",
      "'JEUXTERMIN\\u00C9S'",
      '_buildDrawnReferralGameZone(context)',
      '_buildMerchantReferralZone(context)',
      '_buildAdHomeReferralBannerZone(context)',
    ];
    var previous = -1;
    for (final marker in markers) {
      expect(marker.allMatches(branch).length, 1, reason: '$marker once');
      final position = branch.indexOf(marker);
      expect(position, greaterThan(previous), reason: '$marker out of order');
      previous = position;
    }
  });
}
