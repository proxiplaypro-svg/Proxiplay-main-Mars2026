import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proxi_play/utils/merchant_cgv.dart';
import 'package:proxi_play/utils/merchant_cgv_background.dart';
import 'package:shared_preferences/shared_preferences.dart';

const open21 = MerchantCgvStatus(gateEnabled: true, currentVersion: '2.1');
const closed21 = MerchantCgvStatus(gateEnabled: false, currentVersion: '2.1');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('fetchMerchantCgvStatusOrNull', () {
    test('réponse valide : état lu', () async {
      final status = await fetchMerchantCgvStatusOrNull(
          call: () async => {'gateEnabled': true, 'currentVersion': '2.1'});
      expect(status!.gateEnabled, isTrue);
      expect(status.currentVersion, '2.1');
    });

    test('réponse inattendue : écran fermé (pas un échec)', () async {
      final status = await fetchMerchantCgvStatusOrNull(call: () async => 'oops');
      expect(status, isNotNull);
      expect(status!.gateEnabled, isFalse);
    });

    test('erreur (fonction absente) : null, et fermé pour fetchMerchantCgvStatus', () async {
      Future<Object?> missing() async =>
          throw FirebaseFunctionsException(code: 'not-found', message: 'NOT_FOUND');
      expect(await fetchMerchantCgvStatusOrNull(call: missing), isNull);
      expect((await fetchMerchantCgvStatus(call: missing)).gateEnabled, isFalse);
    });

    test('délai dépassé : null, sans attendre la réponse', () async {
      final never = Completer<Object?>();
      final watch = Stopwatch()..start();
      final status = await fetchMerchantCgvStatusOrNull(
          call: () => never.future, timeout: const Duration(milliseconds: 50));
      expect(status, isNull);
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    });
  });

  group('MerchantCgvStatusProvider', () {
    late DateTime now;
    late int calls;
    late Completer<MerchantCgvStatus?> server;

    MerchantCgvStatusProvider provider({Duration openWait = kMerchantCgvStatusOpenWait}) =>
        MerchantCgvStatusProvider(
          fetch: () {
            calls++;
            return server.future;
          },
          now: () => now,
          openWait: openWait,
        );

    Future<void> seed(Map<String, Object?> json) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(MerchantCgvStatusCache.storageKey, jsonEncode(json));
    }

    Future<CachedMerchantCgvStatus?> cached() => MerchantCgvStatusCache().read();

    setUp(() {
      now = DateTime(2026, 12, 1, 9);
      calls = 0;
      server = Completer<MerchantCgvStatus?>();
    });

    test('constantes : 24 h de cache, 2 s d\'attente au plus', () {
      expect(kMerchantCgvStatusMaxAge, const Duration(hours: 24));
      expect(kMerchantCgvStatusOpenWait, const Duration(seconds: 2));
    });

    test('aucun état connu : fermé tout de suite, appel en arrière-plan, cache rempli', () async {
      final p = provider();
      final watch = Stopwatch()..start();
      final status = await p.statusForRouting();
      expect(status.gateEnabled, isFalse);
      expect(watch.elapsed, lessThan(const Duration(milliseconds: 500)),
          reason: 'le serveur n\'a pas encore répondu');
      expect(calls, 1);
      server.complete(open21);
      await p.inFlight;
      final saved = await cached();
      expect(saved!.status!.gateEnabled, isTrue);
      expect(saved.fetchedAt, now);
    });

    test('état de moins de 24 h : réutilisé sans appel (fermé comme ouvert)', () async {
      for (final gate in [false, true]) {
        await seed({
          'gateEnabled': gate,
          'currentVersion': '2.1',
          'fetchedAtMs': now.subtract(const Duration(hours: 23)).millisecondsSinceEpoch,
          'lastAttemptMs': now.subtract(const Duration(hours: 23)).millisecondsSinceEpoch,
        });
        final status = await provider().statusForRouting();
        expect(status.gateEnabled, gate);
      }
      expect(calls, 0);
    });

    test('dernier état fermé de plus de 24 h : fermé tout de suite, rafraîchi en arrière-plan', () async {
      await seed({
        'gateEnabled': false,
        'currentVersion': '2.1',
        'fetchedAtMs': now.subtract(const Duration(hours: 25)).millisecondsSinceEpoch,
        'lastAttemptMs': now.subtract(const Duration(hours: 25)).millisecondsSinceEpoch,
      });
      final p = provider();
      final status = await p.statusForRouting();
      expect(status.gateEnabled, isFalse);
      expect(calls, 1);
      server.complete(open21);
      await p.inFlight;
      expect((await cached())!.status!.gateEnabled, isTrue);
    });

    test('dernier état ouvert de plus de 24 h : attend la réponse (moins de 2 s)', () async {
      await seed({
        'gateEnabled': true,
        'currentVersion': '2.1',
        'fetchedAtMs': now.subtract(const Duration(hours: 25)).millisecondsSinceEpoch,
        'lastAttemptMs': now.subtract(const Duration(hours: 25)).millisecondsSinceEpoch,
      });
      final p = provider();
      final pending = p.statusForRouting();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      server.complete(closed21);
      expect((await pending).gateEnabled, isFalse);
      expect(calls, 1);
      expect((await cached())!.status!.gateEnabled, isFalse);
    });

    test('dernier état ouvert, serveur muet : fermé au bout de l\'attente maximale', () async {
      await seed({
        'gateEnabled': true,
        'currentVersion': '2.1',
        'fetchedAtMs': now.subtract(const Duration(hours: 25)).millisecondsSinceEpoch,
        'lastAttemptMs': now.subtract(const Duration(hours: 25)).millisecondsSinceEpoch,
      });
      final p = provider(openWait: const Duration(milliseconds: 80));
      final watch = Stopwatch()..start();
      final status = await p.statusForRouting();
      expect(status.gateEnabled, isFalse);
      expect(watch.elapsed, lessThan(const Duration(milliseconds: 800)));
      expect(watch.elapsed, greaterThanOrEqualTo(const Duration(milliseconds: 70)));
      server.complete(open21);
      await p.inFlight;
      expect((await cached())!.fetchedAt, now, reason: 'la réponse tardive met le cache à jour');
    });

    test('échec : rien mis en cache comme état, pas de nouvel appel pendant 1 h', () async {
      final p = provider();
      await p.statusForRouting();
      server.complete(null);
      await p.inFlight;
      final saved = await cached();
      expect(saved!.status, isNull);
      expect(saved.lastAttemptAt, now);

      now = now.add(const Duration(minutes: 30));
      server = Completer<MerchantCgvStatus?>();
      expect((await provider().statusForRouting()).gateEnabled, isFalse);
      expect(calls, 1, reason: 'pas de nouvel essai avant 1 h');

      now = now.add(const Duration(minutes: 31));
      await provider().statusForRouting();
      expect(calls, 2);
    });

    test('un seul appel à la fois', () async {
      final p = provider();
      await p.statusForRouting();
      await p.statusForRouting();
      expect(calls, 1);
      server.complete(closed21);
      await p.inFlight;
    });

    test('cache illisible : traité comme absent', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(MerchantCgvStatusCache.storageKey, '{oops');
      expect((await provider().statusForRouting()).gateEnabled, isFalse);
      expect(calls, 1);
    });
  });

  group('MerchantCgvPendingQueue', () {
    late List<(PendingMerchantCgvAcceptance, int)> sent;
    late List<(String, Map<String, Object?>)> events;
    late Object? failWith;

    MerchantCgvPendingQueue queue({int maxAttempts = 5}) => MerchantCgvPendingQueue(
          send: (pending, attempt) async {
            sent.add((pending, attempt));
            if (failWith != null) throw failWith!;
          },
          logEvent: (name, parameters) => events.add((name, parameters)),
          now: () => DateTime.fromMillisecondsSinceEpoch(1000),
          maxAttempts: maxAttempts,
        );

    setUp(() {
      sent = [];
      events = [];
      failWith = null;
    });

    Future<void> enqueue(MerchantCgvPendingQueue q, [String uid = 'u1']) =>
        q.enqueue(uid: uid, version: '2.1', source: MerchantCgvSource.signup);

    test('rien en attente : aucun envoi', () async {
      expect(await queue().flush('u1'), MerchantCgvFlushOutcome.none);
      expect(sent, isEmpty);
    });

    test('mise en attente : version affichée, source signup, heure du clic', () async {
      final q = queue();
      await enqueue(q);
      final pending = await q.read('u1');
      expect(pending!.version, '2.1');
      expect(pending.source, MerchantCgvSource.signup);
      expect(pending.acceptedAtMs, 1000);
      expect(pending.attempts, 0);
    });

    test('renvoi réussi : envoyé avec l\'essai n°2, retiré de la file', () async {
      final q = queue();
      await enqueue(q);
      expect(await q.flush('u1'), MerchantCgvFlushOutcome.confirmed);
      expect(sent.single.$1.version, '2.1');
      expect(sent.single.$2, 2);
      expect(await q.read('u1'), isNull);
      expect(events.single.$1, 'merchant_cgv_pending_confirmed');
    });

    test('échec réseau : gardé, compteur augmenté, puis abandon après le maximum', () async {
      final q = queue(maxAttempts: 3);
      await enqueue(q);
      failWith = FirebaseFunctionsException(code: 'unavailable', message: 'x');
      expect(await q.flush('u1'), MerchantCgvFlushOutcome.retained);
      expect((await q.read('u1'))!.attempts, 1);
      expect(await q.flush('u1'), MerchantCgvFlushOutcome.retained);
      expect(await q.flush('u1'), MerchantCgvFlushOutcome.dropped);
      expect(await q.read('u1'), isNull);
      expect(sent.map((entry) => entry.$2), [2, 3, 4]);
      expect(events.last.$1, 'merchant_cgv_pending_dropped');
      expect(events.last.$2['reason'], 'max_attempts');
      expect(await q.flush('u1'), MerchantCgvFlushOutcome.none);
    });

    test('CGV affichées plus en vigueur : abandon immédiat', () async {
      final q = queue();
      await enqueue(q);
      failWith = FirebaseFunctionsException(
          code: 'failed-precondition',
          message: 'x',
          details: {'reason': 'cgv_version_mismatch', 'currentVersion': '2.2'});
      expect(await q.flush('u1'), MerchantCgvFlushOutcome.dropped);
      expect(await q.read('u1'), isNull);
      expect(events.single.$2['reason'], 'outdated_version');
    });

    test('une entrée par compte : un autre compte ne renvoie pas celle de u1', () async {
      final q = queue();
      await enqueue(q, 'u1');
      expect(await q.flush('u2'), MerchantCgvFlushOutcome.none);
      expect(sent, isEmpty);
      expect(await q.read('u1'), isNotNull);
    });

    test('deux renvois simultanés : un seul envoi', () async {
      final gate = Completer<void>();
      final q = MerchantCgvPendingQueue(
        send: (pending, attempt) async {
          sent.add((pending, attempt));
          await gate.future;
        },
        logEvent: (_, __) {},
      );
      await enqueue(q);
      final first = q.flush('u1');
      await Future<void>.delayed(Duration.zero);
      expect(await q.flush('u1'), MerchantCgvFlushOutcome.busy);
      gate.complete();
      expect(await first, MerchantCgvFlushOutcome.confirmed);
      expect(sent.length, 1);
    });

    test('un seul renvoi par lancement et par compte', () async {
      final q = queue();
      await enqueue(q, 'u1');
      await enqueue(q, 'u2');
      failWith = FirebaseFunctionsException(code: 'unavailable', message: 'x');
      expect(await q.flushOncePerLaunch('u1'), MerchantCgvFlushOutcome.retained);
      expect(await q.flushOncePerLaunch('u1'), MerchantCgvFlushOutcome.none);
      expect(await q.flushOncePerLaunch('u2'), MerchantCgvFlushOutcome.retained);
      expect(sent.length, 2);
      expect((await q.read('u1'))!.attempts, 1, reason: 'un seul essai consommé');
      // Lancement suivant = nouvelle file (nouveau processus), même stockage.
      final next = queue();
      failWith = null;
      expect(await next.flushOncePerLaunch('u1'), MerchantCgvFlushOutcome.confirmed);
      expect(sent.last.$2, 3);
    });

    test('entrée illisible ou d\'un autre compte : ignorée', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(MerchantCgvPendingQueue.storageKeyFor('u1'), '{oops');
      expect(await queue().flush('u1'), MerchantCgvFlushOutcome.none);
      await prefs.setString(
          MerchantCgvPendingQueue.storageKeyFor('u1'),
          jsonEncode({'uid': 'u2', 'version': '2.1', 'source': 'signup', 'acceptedAtMs': 1, 'attempts': 0}));
      expect(await queue().flush('u1'), MerchantCgvFlushOutcome.none);
      expect(sent, isEmpty);
    });
  });

  group('recordMerchantCgvAcceptanceAtSignup', () {
    test('succès : rien en attente, aucun événement', () async {
      final events = <String>[];
      final q = MerchantCgvPendingQueue(logEvent: (_, __) {});
      expect(
          await recordMerchantCgvAcceptanceAtSignup(
            uid: 'u1',
            record: () async {},
            queue: q,
            logEvent: (name, _) => events.add(name),
          ),
          isTrue);
      expect(await q.read('u1'), isNull);
      expect(events, isEmpty);
    });

    test('échec : mise en attente (2.1, signup) et événement, sans exception', () async {
      final events = <(String, Map<String, Object?>)>[];
      final q = MerchantCgvPendingQueue(logEvent: (_, __) {});
      expect(
          await recordMerchantCgvAcceptanceAtSignup(
            uid: 'u1',
            record: () async => throw FirebaseFunctionsException(code: 'not-found', message: 'x'),
            queue: q,
            logEvent: (name, parameters) => events.add((name, parameters)),
          ),
          isFalse);
      final pending = await q.read('u1');
      expect(pending!.version, kMerchantCgvVersion);
      expect(pending.source, MerchantCgvSource.signup);
      expect(events.single.$1, 'merchant_cgv_signup_record_failed');
      expect(events.single.$2['kind'], 'unavailable');
    });

    test('branchement : l\'inscription commerçant passe par cette étape, après la fiche', () {
      final page = File('lib/pages/auth/inscription_page/inscription_page_widget.dart')
          .readAsStringSync();
      final call = page.indexOf('await recordMerchantCgvAcceptanceAtSignup(');
      expect(call, greaterThan(0));
      expect(page.indexOf('recordMerchantCgvAcceptanceAtSignup('),
          page.lastIndexOf('recordMerchantCgvAcceptanceAtSignup('),
          reason: 'un seul appel');
      expect(page.contains('await recordMerchantCgvAcceptance('), isFalse,
          reason: 'plus d\'appel direct sans file d\'attente');
      final profileWrite = page.lastIndexOf('kCurrentUserProfileSchemaVersion', call);
      final navigation = page.indexOf('InscriptionInformationsPageWidget', call);
      expect(profileWrite, greaterThan(0), reason: 'fiche écrite avant');
      expect(navigation, greaterThan(call), reason: 'navigation après');
    });
  });
}
