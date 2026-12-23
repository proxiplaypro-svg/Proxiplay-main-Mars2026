import '/backend/schema/enums/enums.dart';

const loginRoutePath = '/loginPage';
const homeJoueurRoutePath = '/homeJoueurPage';
const homeAdminRoutePath = '/homeAdminPage';

/// Extrait l'id de jeu d'un deep link, sous ses deux formes :
/// - lien https (https://.../j/<id> ou https://.../game/<id>) : "j"/"game"
///   est le premier segment du CHEMIN ;
/// - lien a schema personnalise (customScheme://game/<id>, voir
///   buildGameDeepLink dans share_links.dart et l'intent-filter
///   scheme=customScheme host="game" de AndroidManifest.xml) : "game" est
///   le HOST de l'URI, pas un segment du chemin -- pathSegments ne contient
///   alors que l'id seul. Les deux formes doivent etre traitees separement.
String? extractDeepLinkGameId(Uri uri, {required String customScheme}) {
  if (uri.scheme == customScheme && uri.host == 'game') {
    final segments = uri.pathSegments;
    if (segments.isEmpty) {
      return null;
    }
    final gameId = segments.first.trim();
    return gameId.isEmpty ? null : gameId;
  }

  final segments = uri.pathSegments;
  if (segments.length >= 2 &&
      (segments.first == 'j' || segments.first == 'game')) {
    final gameId = segments[1].trim();
    return gameId.isEmpty ? null : gameId;
  }
  return null;
}

/// Home de repli quand safePop() ne peut pas depiler (aucune route
/// precedente dans la pile) pour un utilisateur connecte. HomeJoueurPage
/// n'a qu'un garde requireAuth (pas de garde de role), donc y renvoyer
/// systematiquement laisserait un commercant ou un admin atterrir sur le
/// mauvais home.
enum SafePopFallbackHome { joueur, commercant, admin }

/// Whether safePop() may simply pop. '/' always shows the login page, and a
/// screen opened by a deep link sits directly on it (go_router treats a
/// platform route as a `go`, which replaces the stack). Popping there would
/// show the login form to a signed-in user, which looks like a logout: then
/// safePop() goes to the user's home instead. A signed-out user still pops
/// (e.g. from the signup back to the login page).
///
/// [stackLocations]: matched location of each entry of the current stack,
/// bottom first (routerDelegate.currentConfiguration.matches).
bool shouldSafePopPop({
  required bool canPop,
  required bool isLoggedIn,
  required List<String> stackLocations,
}) {
  if (!canPop) return false;
  if (!isLoggedIn) return true;
  final revealsInitialRoute = stackLocations.length >= 2 &&
      stackLocations[stackLocations.length - 2] == '/';
  return !revealsInitialRoute;
}

SafePopFallbackHome resolveSafePopFallbackHome(Roles? role) {
  switch (role) {
    case Roles.commercant:
      return SafePopFallbackHome.commercant;
    case Roles.admin:
      return SafePopFallbackHome.admin;
    case Roles.joueur:
    case null:
      return SafePopFallbackHome.joueur;
  }
}

/// Pre-selects InscriptionPage's "Professionnel" tab when a prospective
/// merchant is routed there directly via `?role=commercant` (e.g. the
/// "Créer un compte" entry point on the login screen), instead
/// of always defaulting new visitors to the "Joueur" tab. Any other value,
/// including an absent param, keeps the existing default (null -> joueur
/// tab), so the player signup entry point is unaffected.
Roles? resolveInitialSignupRole(String? roleQueryParam) =>
    roleQueryParam == 'commercant' ? Roles.commercant : null;

AuthenticatedHomeTarget resolveTargetFromResolvedRole({
  required bool documentExists,
  required Roles? effectiveRole,
  required List<String> playerSignals,
  required AccountStatus? accountStatus,
}) {
  if (!documentExists) {
    return AuthenticatedHomeTarget.routingIssue;
  }
  if (hasMerchantPlayerSignalConflict(
    role: effectiveRole,
    playerSignals: playerSignals,
  )) {
    return AuthenticatedHomeTarget.routingIssue;
  }
  if (effectiveRole == null) {
    return AuthenticatedHomeTarget.routingIssue;
  }
  if (effectiveRole == Roles.admin) {
    return AuthenticatedHomeTarget.adminHome;
  }
  if (effectiveRole == Roles.commercant) {
    if (accountStatus == AccountStatus.rejected) {
      return AuthenticatedHomeTarget.rejected;
    }
    if (accountStatus == AccountStatus.pendingValidation) {
      return AuthenticatedHomeTarget.waitingValidation;
    }
    return AuthenticatedHomeTarget.commercantHome;
  }
  if (accountStatus == AccountStatus.rejected) {
    return AuthenticatedHomeTarget.rejected;
  }
  return AuthenticatedHomeTarget.joueurHome;
}

/// Cibles que l'écran CGV commerçant peut précéder : l'espace commerçant,
/// l'attente de validation et l'écran de refus. Permet de ne lire l'état de
/// l'écran (appel serveur) que lorsqu'il peut s'appliquer.
bool merchantCgvRequirementMayApply({
  required AuthenticatedHomeTarget target,
  required Roles? effectiveRole,
}) {
  if (effectiveRole != Roles.commercant) {
    return false;
  }
  switch (target) {
    case AuthenticatedHomeTarget.commercantHome:
    case AuthenticatedHomeTarget.waitingValidation:
    case AuthenticatedHomeTarget.rejected:
      return true;
    case AuthenticatedHomeTarget.login:
    case AuthenticatedHomeTarget.joueurHome:
    case AuthenticatedHomeTarget.adminHome:
    case AuthenticatedHomeTarget.pendingInfo:
    case AuthenticatedHomeTarget.merchantCgvRequired:
    case AuthenticatedHomeTarget.routingIssue:
      return false;
  }
}

/// CGV commerçant : un commerçant dont cgv_accepted_version (users/{uid})
/// n'est pas la version en vigueur passe d'abord par l'écran CGV, avant son
/// espace, l'attente de validation ou l'écran de refus.
///
/// Uniquement si l'écran est ouvert ([gateEnabled], interrupteur
/// app_config/merchant_cgv_gate.enabled lu par le serveur) et qu'une
/// version en vigueur est connue. Écran fermé ou version inconnue : routage
/// habituel. Sans effet pour les joueurs et l'admin.
AuthenticatedHomeTarget applyMerchantCgvRequirement({
  required AuthenticatedHomeTarget target,
  required Roles? effectiveRole,
  required String? cgvAcceptedVersion,
  required bool gateEnabled,
  required String? currentVersion,
}) {
  if (!gateEnabled) {
    return target;
  }
  final current = (currentVersion ?? '').trim();
  if (current.isEmpty) {
    return target;
  }
  if (!merchantCgvRequirementMayApply(
      target: target, effectiveRole: effectiveRole)) {
    return target;
  }
  if ((cgvAcceptedVersion ?? '').trim() == current) {
    return target;
  }
  return AuthenticatedHomeTarget.merchantCgvRequired;
}

bool hasMerchantPlayerSignalConflict({
  required Roles? role,
  required List<String> playerSignals,
  List<String> merchantSignals = const <String>[],
}) =>
    role == Roles.commercant &&
    playerSignals.isNotEmpty &&
    merchantSignals.isEmpty;

String? resolveCachedRoleGuardRedirectPathForRole({
  required bool requireAdmin,
  required bool requireMerchant,
  required Roles? role,
  required bool hasMerchantConflict,
}) {
  if (requireAdmin) {
    return role == Roles.admin ? null : loginRoutePath;
  }
  if (!requireMerchant) {
    return null;
  }
  if (hasMerchantConflict) {
    return loginRoutePath;
  }
  if (role == Roles.commercant) {
    return null;
  }
  if (role == Roles.joueur) {
    return homeJoueurRoutePath;
  }
  if (role == Roles.admin) {
    return homeAdminRoutePath;
  }
  return loginRoutePath;
}

String? resolveProtectedRouteGuardRedirectPath({
  required bool hasResolvedAuthState,
  required bool loggedIn,
  required bool requireAuth,
  required bool requireAdmin,
  required bool requireMerchant,
  required bool hasUserDocument,
  required Roles? role,
  required bool hasMerchantConflict,
  required bool isDeepLinkRoute,
  required String currentPath,
}) {
  if (!hasResolvedAuthState) {
    return null;
  }

  const publicPaths = <String>{
    '/',
    '/loginPage',
    '/inscriptionPage',
    '/resetPassword',
    '/legalPage',
    // Player referral link (play.proxiplay.fr/i?ref=CODE): opened signed
    // out, it must reach its page, which then opens the signup.
    '/i',
  };

  if (!loggedIn && !publicPaths.contains(currentPath) && !isDeepLinkRoute) {
    return loginRoutePath;
  }

  if (requireAuth && !loggedIn) {
    return loginRoutePath;
  }

  if ((requireAdmin || requireMerchant) && loggedIn && !hasUserDocument) {
    return null;
  }

  return resolveCachedRoleGuardRedirectPathForRole(
    requireAdmin: requireAdmin,
    requireMerchant: requireMerchant,
    role: role,
    hasMerchantConflict: hasMerchantConflict,
  );
}

enum AuthenticatedHomeTarget {
  login,
  joueurHome,
  commercantHome,
  adminHome,
  pendingInfo,
  waitingValidation,
  rejected,
  merchantCgvRequired,
  routingIssue,
}
