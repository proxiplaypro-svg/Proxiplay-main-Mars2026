import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '/backend/firebase_analytics/analytics.dart';
import 'merchant_cgv.dart';

/// CGV commerçant, travail de fond qui ne doit jamais retarder l'ouverture
/// de l'app :
/// - [MerchantCgvStatusProvider] : état de l'écran CGV (interrupteur et
///   version en vigueur) mis en cache localement, demandé au serveur au plus
///   une fois par 24 h ;
/// - [MerchantCgvPendingQueue] : acceptation cochée à l'inscription mais non
///   enregistrée par le serveur, renvoyée aux lancements suivants.

typedef MerchantCgvPrefsProvider = Future<SharedPreferences> Function();
typedef MerchantCgvClock = DateTime Function();

/// Événement de suivi (Firebase Analytics par défaut) ; injectable.
typedef MerchantCgvEventLogger = void Function(
    String name, Map<String, Object?> parameters);

void _defaultEventLogger(String name, Map<String, Object?> parameters) {
  try {
    logFirebaseEvent(name, parameters: parameters);
  } catch (error) {
    debugPrint('[MerchantCgv][Event] $name not logged: ${error.runtimeType}');
  }
}

DateTime _systemClock() => DateTime.now();

/// Durée pendant laquelle un état reçu du serveur est réutilisé sans appel.
const kMerchantCgvStatusMaxAge = Duration(hours: 24);

/// Après un appel en échec, délai avant un nouvel essai.
const kMerchantCgvStatusRetryAfterFailure = Duration(hours: 1);

/// Attente maximale du serveur, seulement quand le dernier état connu est
/// « écran ouvert » et qu'il a plus de 24 h.
const kMerchantCgvStatusOpenWait = Duration(seconds: 2);

/// Dernier état reçu et dernier essai, lus dans SharedPreferences.
class CachedMerchantCgvStatus {
  const CachedMerchantCgvStatus({
    this.status,
    this.fetchedAt,
    this.lastAttemptAt,
  });

  final MerchantCgvStatus? status;
  final DateTime? fetchedAt;
  final DateTime? lastAttemptAt;
}

class MerchantCgvStatusCache {
  MerchantCgvStatusCache({MerchantCgvPrefsProvider? prefs})
      : _prefs = prefs ?? SharedPreferences.getInstance;

  static const storageKey = 'merchant_cgv_status_v1';

  final MerchantCgvPrefsProvider _prefs;

  Future<CachedMerchantCgvStatus?> read() async {
    try {
      final raw = (await _prefs()).getString(storageKey);
      if (raw == null) return null;
      final json = jsonDecode(raw);
      if (json is! Map) return null;
      DateTime? date(Object? value) =>
          value is int ? DateTime.fromMillisecondsSinceEpoch(value) : null;
      final fetchedAt = date(json['fetchedAtMs']);
      return CachedMerchantCgvStatus(
        status: fetchedAt == null
            ? null
            : MerchantCgvStatus(
                gateEnabled: json['gateEnabled'] == true,
                currentVersion: json['currentVersion'] is String
                    ? json['currentVersion'] as String
                    : '',
              ),
        fetchedAt: fetchedAt,
        lastAttemptAt: date(json['lastAttemptMs']),
      );
    } catch (error) {
      debugPrint('[MerchantCgv][Cache] unreadable: ${error.runtimeType}');
      return null;
    }
  }

  Future<void> _write(Map<String, Object?> json) async {
    try {
      await (await _prefs()).setString(storageKey, jsonEncode(json));
    } catch (error) {
      debugPrint('[MerchantCgv][Cache] not saved: ${error.runtimeType}');
    }
  }

  Future<void> writeSuccess(MerchantCgvStatus status, DateTime at) => _write({
        'gateEnabled': status.gateEnabled,
        'currentVersion': status.currentVersion,
        'fetchedAtMs': at.millisecondsSinceEpoch,
        'lastAttemptMs': at.millisecondsSinceEpoch,
      });

  /// Échec : l'état précédent est gardé, seule l'heure de l'essai change.
  Future<void> writeFailure(CachedMerchantCgvStatus? previous, DateTime at) =>
      _write({
        if (previous?.status != null) ...{
          'gateEnabled': previous!.status!.gateEnabled,
          'currentVersion': previous.status!.currentVersion,
          'fetchedAtMs': previous.fetchedAt!.millisecondsSinceEpoch,
        },
        'lastAttemptMs': at.millisecondsSinceEpoch,
      });
}

/// État de l'écran CGV pour le routage, sans délai perceptible :
/// - état reçu il y a moins de 24 h : réutilisé, aucun appel ;
/// - aucun état, ou dernier état « fermé » : réponse immédiate (fermé),
///   l'appel part en arrière-plan et met le cache à jour ;
/// - dernier état « ouvert » de plus de 24 h : attente de 2 s au plus, puis
///   écran fermé si le serveur n'a pas répondu (l'appel continue en
///   arrière-plan) ;
/// - échec il y a moins d'une heure : aucun nouvel appel, écran fermé.
/// Un changement de l'interrupteur atteint donc l'app en 24 h au plus
/// (au lancement suivant l'expiration).
class MerchantCgvStatusProvider {
  MerchantCgvStatusProvider({
    Future<MerchantCgvStatus?> Function()? fetch,
    MerchantCgvStatusCache? cache,
    MerchantCgvClock? now,
    this.maxAge = kMerchantCgvStatusMaxAge,
    this.retryAfterFailure = kMerchantCgvStatusRetryAfterFailure,
    this.openWait = kMerchantCgvStatusOpenWait,
  })  : _fetch = fetch ?? fetchMerchantCgvStatusOrNull,
        _cache = cache ?? MerchantCgvStatusCache(),
        _now = now ?? _systemClock;

  final Future<MerchantCgvStatus?> Function() _fetch;
  final MerchantCgvStatusCache _cache;
  final MerchantCgvClock _now;
  final Duration maxAge;
  final Duration retryAfterFailure;
  final Duration openWait;

  Future<MerchantCgvStatus?>? _inFlight;

  /// Appel en cours, s'il y en a un (tests).
  Future<MerchantCgvStatus?>? get inFlight => _inFlight;

  Future<MerchantCgvStatus> statusForRouting() async {
    final cached = await _cache.read();
    final now = _now();
    final lastKnown = cached?.status;
    final fetchedAt = cached?.fetchedAt;
    if (lastKnown != null &&
        fetchedAt != null &&
        now.difference(fetchedAt) < maxAge) {
      return lastKnown;
    }
    final lastAttemptAt = cached?.lastAttemptAt;
    final failedRecently = lastAttemptAt != null &&
        (fetchedAt == null || lastAttemptAt.isAfter(fetchedAt)) &&
        now.difference(lastAttemptAt) < retryAfterFailure;
    if (failedRecently) {
      return MerchantCgvStatus.closed;
    }
    final refresh = _refresh(cached);
    if (lastKnown?.gateEnabled == true) {
      final fresh = await refresh.timeout(openWait, onTimeout: () => null);
      return fresh ?? MerchantCgvStatus.closed;
    }
    unawaited(refresh);
    return MerchantCgvStatus.closed;
  }

  Future<MerchantCgvStatus?> _refresh(CachedMerchantCgvStatus? previous) {
    return _inFlight ??= () async {
      try {
        final status = await _fetch();
        final at = _now();
        if (status != null) {
          await _cache.writeSuccess(status, at);
        } else {
          await _cache.writeFailure(previous, at);
        }
        return status;
      } finally {
        _inFlight = null;
      }
    }();
  }
}

final merchantCgvStatusProvider = MerchantCgvStatusProvider();

/// Chargeur par défaut du routage (resolveAuthenticatedHome).
Future<MerchantCgvStatus> loadMerchantCgvStatusForRouting() =>
    merchantCgvStatusProvider.statusForRouting();

/// Acceptation cochée mais pas encore enregistrée par le serveur.
class PendingMerchantCgvAcceptance {
  const PendingMerchantCgvAcceptance({
    required this.uid,
    required this.version,
    required this.source,
    required this.acceptedAtMs,
    required this.attempts,
  });

  final String uid;

  /// Version dont l'app a affiché le texte quand la case a été cochée.
  final String version;
  final MerchantCgvSource source;

  /// Heure de l'appareil quand la case a été cochée.
  final int acceptedAtMs;

  /// Renvois déjà tentés depuis la file.
  final int attempts;

  Map<String, Object?> toJson() => {
        'uid': uid,
        'version': version,
        'source': source.name,
        'acceptedAtMs': acceptedAtMs,
        'attempts': attempts,
      };

  static PendingMerchantCgvAcceptance? fromJson(Object? json) {
    if (json is! Map) return null;
    final uid = json['uid'];
    final version = json['version'];
    final source = MerchantCgvSource.values
        .where((value) => value.name == json['source'])
        .firstOrNull;
    final acceptedAtMs = json['acceptedAtMs'];
    final attempts = json['attempts'];
    if (uid is! String || uid.isEmpty) return null;
    if (version is! String || version.isEmpty) return null;
    if (source == null || acceptedAtMs is! int || attempts is! int) {
      return null;
    }
    return PendingMerchantCgvAcceptance(
      uid: uid,
      version: version,
      source: source,
      acceptedAtMs: acceptedAtMs,
      attempts: attempts,
    );
  }

  PendingMerchantCgvAcceptance withAttempts(int value) =>
      PendingMerchantCgvAcceptance(
        uid: uid,
        version: version,
        source: source,
        acceptedAtMs: acceptedAtMs,
        attempts: value,
      );
}

/// Envoi d'une acceptation en attente ; [attempt] commence à 2 (le premier
/// essai est celui de l'inscription).
typedef MerchantCgvPendingSender = Future<void> Function(
    PendingMerchantCgvAcceptance pending, int attempt);

Future<void> _defaultPendingSender(
        PendingMerchantCgvAcceptance pending, int attempt) =>
    recordMerchantCgvAcceptance(
      pending.source,
      version: pending.version,
      clientAcceptedAtMs: pending.acceptedAtMs,
      attempt: attempt,
    );

enum MerchantCgvFlushOutcome {
  /// Rien en attente pour ce compte.
  none,

  /// Enregistrée par le serveur, retirée de la file.
  confirmed,

  /// Échec, gardée pour le lancement suivant.
  retained,

  /// Abandonnée : essais épuisés, ou CGV affichées plus en vigueur.
  dropped,

  /// Un renvoi est déjà en cours pour ce compte.
  busy,
}

/// File locale (une entrée par compte, SharedPreferences) des acceptations
/// à renvoyer. Chaque renvoi est déclenché sans être attendu par le routage
/// (lancements suivants) ; [maxAttempts] renvois au plus, puis abandon
/// signalé par un événement.
class MerchantCgvPendingQueue {
  MerchantCgvPendingQueue({
    MerchantCgvPrefsProvider? prefs,
    MerchantCgvPendingSender? send,
    MerchantCgvEventLogger? logEvent,
    MerchantCgvClock? now,
    this.maxAttempts = 5,
  })  : _prefs = prefs ?? SharedPreferences.getInstance,
        _send = send ?? _defaultPendingSender,
        _logEvent = logEvent ?? _defaultEventLogger,
        _now = now ?? _systemClock;

  static String storageKeyFor(String uid) => 'merchant_cgv_pending_v1_$uid';

  final MerchantCgvPrefsProvider _prefs;
  final MerchantCgvPendingSender _send;
  final MerchantCgvEventLogger _logEvent;
  final MerchantCgvClock _now;
  final int maxAttempts;
  final Set<String> _flushing = <String>{};
  final Set<String> _attemptedThisLaunch = <String>{};

  /// Un seul renvoi par lancement de l'app et par compte : le routage
  /// s'exécute plusieurs fois par session, et un appareil hors ligne
  /// épuiserait sinon tous ses essais en une seule ouverture.
  Future<MerchantCgvFlushOutcome> flushOncePerLaunch(String uid) async {
    if (uid.isEmpty || !_attemptedThisLaunch.add(uid)) {
      return MerchantCgvFlushOutcome.none;
    }
    return flush(uid);
  }

  Future<void> enqueue({
    required String uid,
    required String version,
    required MerchantCgvSource source,
  }) async {
    if (uid.isEmpty) return;
    await _save(PendingMerchantCgvAcceptance(
      uid: uid,
      version: version,
      source: source,
      acceptedAtMs: _now().millisecondsSinceEpoch,
      attempts: 0,
    ));
  }

  Future<PendingMerchantCgvAcceptance?> read(String uid) async {
    try {
      final raw = (await _prefs()).getString(storageKeyFor(uid));
      if (raw == null) return null;
      final pending = PendingMerchantCgvAcceptance.fromJson(jsonDecode(raw));
      return pending?.uid == uid ? pending : null;
    } catch (error) {
      debugPrint('[MerchantCgv][Pending] unreadable: ${error.runtimeType}');
      return null;
    }
  }

  Future<void> _save(PendingMerchantCgvAcceptance pending) async {
    try {
      await (await _prefs())
          .setString(storageKeyFor(pending.uid), jsonEncode(pending.toJson()));
    } catch (error) {
      debugPrint('[MerchantCgv][Pending] not saved: ${error.runtimeType}');
    }
  }

  Future<void> _remove(String uid) async {
    try {
      await (await _prefs()).remove(storageKeyFor(uid));
    } catch (error) {
      debugPrint('[MerchantCgv][Pending] not removed: ${error.runtimeType}');
    }
  }

  Future<MerchantCgvFlushOutcome> flush(String uid) async {
    if (uid.isEmpty) return MerchantCgvFlushOutcome.none;
    if (!_flushing.add(uid)) return MerchantCgvFlushOutcome.busy;
    try {
      final pending = await read(uid);
      if (pending == null) return MerchantCgvFlushOutcome.none;
      final attempt = pending.attempts + 1;
      try {
        // +1 : le premier essai a eu lieu à l'inscription.
        await _send(pending, attempt + 1);
        await _remove(uid);
        _logEvent('merchant_cgv_pending_confirmed', {'attempt': attempt});
        return MerchantCgvFlushOutcome.confirmed;
      } catch (error) {
        final kind = classifyMerchantCgvError(error);
        if (kind == MerchantCgvErrorKind.outdatedApp) {
          // Les CGV affichées ne sont plus en vigueur : cette acceptation ne
          // peut plus être enregistrée, l'écran CGV la redemandera.
          await _remove(uid);
          _logEvent('merchant_cgv_pending_dropped',
              {'reason': 'outdated_version', 'attempt': attempt});
          return MerchantCgvFlushOutcome.dropped;
        }
        if (attempt >= maxAttempts) {
          await _remove(uid);
          _logEvent('merchant_cgv_pending_dropped',
              {'reason': 'max_attempts', 'kind': kind.name, 'attempt': attempt});
          return MerchantCgvFlushOutcome.dropped;
        }
        await _save(pending.withAttempts(attempt));
        _logEvent('merchant_cgv_pending_retry_failed',
            {'kind': kind.name, 'attempt': attempt});
        return MerchantCgvFlushOutcome.retained;
      }
    } finally {
      _flushing.remove(uid);
    }
  }
}

final merchantCgvPendingQueue = MerchantCgvPendingQueue();

/// Renvoi par défaut, déclenché par le routage d'un commerçant (une fois par
/// lancement).
Future<void> flushPendingMerchantCgvAcceptance(String uid) async {
  await merchantCgvPendingQueue.flushOncePerLaunch(uid);
}

/// Inscription commerçant, une fois le compte et la fiche créés :
/// enregistre l'acceptation des CGV ; en cas d'échec, la met en attente pour
/// les lancements suivants (sans bloquer l'inscription) et le signale.
/// Renvoie true si le serveur l'a enregistrée tout de suite.
Future<bool> recordMerchantCgvAcceptanceAtSignup({
  required String uid,
  Future<void> Function()? record,
  MerchantCgvPendingQueue? queue,
  MerchantCgvEventLogger? logEvent,
}) async {
  try {
    await (record ??
        () => recordMerchantCgvAcceptance(MerchantCgvSource.signup))();
    return true;
  } catch (error) {
    final kind = classifyMerchantCgvError(error);
    debugPrint('[MerchantCgv][Signup] record failed: kind=${kind.name}');
    await (queue ?? merchantCgvPendingQueue).enqueue(
      uid: uid,
      version: kMerchantCgvVersion,
      source: MerchantCgvSource.signup,
    );
    (logEvent ?? _defaultEventLogger)(
        'merchant_cgv_signup_record_failed', {'kind': kind.name});
    return false;
  }
}
