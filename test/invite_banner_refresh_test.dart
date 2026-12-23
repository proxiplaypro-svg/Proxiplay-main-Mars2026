import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:proxi_play/pages/joueur/home_joueur_page/share_promo_banner_logic.dart';
import 'package:proxi_play/utils/play_balance.dart';

// Player chance counter and classic referral banner (14/12/2026).
void main() {
  test('counter word: singular for 0 and 1, plural from 2', () {
    expect([0, 1, 2, 3].map((n) => '$n ${chanceWord(n)}'),
        ['0 chance', '1 chance', '2 chances', '3 chances']);
  });

  group('the invite banner state is read again', () {
    late HomeInviteBannerRefresh refresh;
    setUp(() => refresh = HomeInviteBannerRefresh());

    bool plays(int daily, {int bonus = 0, String uid = 'p', String? loaded = 'p'}) =>
        refresh.onPlaysChanged(
          uid: uid,
          playableParts:
              playablePartsCount(dailyRemaining: daily, bonusPart: bonus),
          loadedForUid: loaded,
        );

    test('once, when the last play is used', () {
      expect([plays(2), plays(1), plays(0), plays(0)],
          [false, false, true, false]);
    });

    test('only once the bonus reserve is used too', () {
      expect(plays(1, bonus: 2), isFalse);
      expect(plays(0, bonus: 2), isFalse);
      expect(plays(0, bonus: 1), isFalse);
      expect(plays(0), isTrue);
    });

    test('again after new plays were received and used', () {
      expect([plays(1), plays(0), plays(3), plays(0)],
          [false, true, false, true]);
    });

    test('not at opening with no play left: the Home has just read it', () {
      expect(plays(0), isFalse);
    });

    test('at opening when it was requested for a guest or another account', () {
      expect(plays(0, loaded: null), isTrue);
      expect(plays(0), isFalse);
      expect(plays(0, uid: 'q', loaded: 'p'), isTrue);
    });

    test('when the active referral game stops or starts with no play left', () {
      plays(0);
      expect(refresh.onActiveGameChanged('morien'), isFalse,
          reason: 'first value');
      expect(refresh.onActiveGameChanged('morien'), isFalse);
      expect(refresh.onActiveGameChanged(null), isTrue, reason: 'game ended');
      expect(refresh.onActiveGameChanged('next'), isTrue, reason: 'new game');
    });

    test('not for a game change while plays remain: it is read at zero', () {
      plays(2);
      refresh.onActiveGameChanged('morien');
      expect(refresh.onActiveGameChanged(null), isFalse);
      expect(plays(0), isTrue);
    });
  });

  group('loadWithRetries', () {
    const noWait = [Duration.zero, Duration.zero];

    test('keeps the first answer after a failure', () async {
      var calls = 0;
      final value = await loadWithRetries<int>(() async {
        if (++calls == 1) throw Exception('offline');
        return 7;
      }, isCurrent: () => true, delays: noWait);
      expect([value, calls], [7, 2]);
    });

    test('gives up (banner hidden) after the last attempt', () async {
      var calls = 0;
      final value = await loadWithRetries<int>(() async {
        calls++;
        throw Exception('offline');
      }, isCurrent: () => true, delays: noWait);
      expect([value, calls], [null, 3]);
    });

    test('drops the answer of an outdated request', () async {
      var current = true;
      final value = await loadWithRetries<int>(() async {
        current = false;
        return 7;
      }, isCurrent: () => current, delays: noWait);
      expect(value, isNull);
    });
  });

  // The Home depends on Firebase: its wiring is checked from the source, as
  // in home_joueur_stream_sharing_source_test.dart.
  group('wiring', () {
    String compact(String path) =>
        File(path).readAsStringSync().replaceAll(RegExp(r'\s+'), '');
    final home = compact(
        'lib/pages/joueur/home_joueur_page/home_joueur_page_widget.dart');

    test('the counter uses the shared word', () {
      expect(compact('lib/components/app_bar_joueur_widget.dart'),
          contains('chanceWord(remainingPart),'));
    });

    test('the banner keeps its condition: no play left, bonus included', () {
      final watch = home.indexOf('_inviteBannerRefresh.onPlaysChanged(');
      final bonus = home.indexOf('if(shouldShowReferralBonusBanner(');
      final gate =
          home.indexOf('if(hasRemainingPart){returnconstSizedBox.shrink();}');
      final banner = home.indexOf('if(!shouldShowHomeInviteBanner(');
      expect(watch, greaterThan(0));
      expect(bonus, greaterThan(watch));
      expect(gate, greaterThan(bonus));
      expect(banner, greaterThan(gate));
    });

    test('running out of plays and a game change both reload the state', () {
      expect('_reloadSharePromoStateAfterBuild();'.allMatches(home).length, 2);
      expect(
          home,
          contains('.onActiveGameChanged(docs.isEmpty?null:docs.first.id)'));
      expect(
          home,
          contains(
              'safeSetState((){_sharePromoFuture=_loadSharePromoState();});'));
    });
  });
}
