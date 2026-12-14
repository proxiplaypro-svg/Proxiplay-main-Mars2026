import '/models/share_promo_models.dart';

/// Decides whether the "Aide un ami..." invite banner on the Home page
/// should be shown, based on `showBanner` as computed by the
/// getSharePromoState Cloud Function from app_config/share_promo
/// (enabled/isDraft/dates, or shareState rewardAvailable/pendingCount — see
/// firebase/functions/src/share_promo).
///
/// Fail-closed by design: this is a server-driven promotional banner, so it
/// only shows on an explicit, successfully fetched `showBanner == true`.
/// A `null` state — config not loaded yet, still loading, or the fetch
/// failed — hides it, same as a confirmed `showBanner == false`.
bool shouldShowHomeInviteBanner(SharePromoStateViewModel? state) {
  return state?.showBanner == true;
}

/// Tells when the server state of the invite banner must be read again.
///
/// The banner shows only to a player without any play left (daily and
/// bonus). The play count is live, but `showBanner` was read once, when the
/// Home was loaded: an answer given while a referral game was active kept
/// the banner hidden once the last play was used. The state is therefore
/// read again when the player runs out of plays, and when the active
/// referral game starts or stops while the player has none.
class HomeInviteBannerRefresh {
  String? _uid;
  int? _plays;
  bool _activeGameKnown = false;
  String? _activeGameId;

  /// [playableParts]: daily plays plus bonus reserve of the loaded player.
  /// [loadedForUid]: account the last state was requested for.
  bool onPlaysChanged({
    required String uid,
    required int playableParts,
    required String? loadedForUid,
  }) {
    final previous = _uid == uid ? _plays : null;
    _uid = uid;
    _plays = playableParts;
    if (playableParts > 0) return false;
    // First value for this account: the state requested when the Home was
    // loaded is recent enough, unless it was for another account or a guest.
    return previous == null ? loadedForUid != uid : previous > 0;
  }

  /// [gameId]: active referral game, null without one.
  bool onActiveGameChanged(String? gameId) {
    final changed = _activeGameKnown && gameId != _activeGameId;
    _activeGameKnown = true;
    _activeGameId = gameId;
    final plays = _plays;
    return changed && plays != null && plays <= 0;
  }
}

/// Calls [load] again after a failure, so that a short network loss does not
/// hide the banner until the next refresh. Null after the last failure, or
/// as soon as [isCurrent] is false (newer request, other account).
Future<T?> loadWithRetries<T>(
  Future<T> Function() load, {
  required bool Function() isCurrent,
  List<Duration> delays = const [Duration(seconds: 2), Duration(seconds: 6)],
}) async {
  for (var attempt = 0; isCurrent(); attempt++) {
    try {
      final value = await load();
      return isCurrent() ? value : null;
    } catch (_) {
      if (attempt >= delays.length) return null;
      await Future<void>.delayed(delays[attempt]);
    }
  }
  return null;
}
