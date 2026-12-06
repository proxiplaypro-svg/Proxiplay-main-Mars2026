// Destination au clic d'une publicite (bandeaux Home, publicite d'ouverture).
//
// L'Admin propose deux sortes de destination, toutes deux stockees dans
// `destination_url` :
// - une page web (http/https), ouverte hors de l'app, comme avant ;
// - un ecran de l'app, stocke sous la forme
//   proxiplay://proxiplay.com/<routePath> (ex. parrainageCommercantPage).
//   Ce lien est ouvert ici directement par le routeur, sans passer par le
//   systeme. Une version de l'app anterieure a ce fichier le confie au
//   telephone, qui rouvre ProxiPlay sur cet ecran (intent-filter
//   proxiplay://proxiplay.com cote Android, schema proxiplay cote iOS).
//
// La liste doit rester synchronisee avec l'Admin (lib/admin/adCampaign.ts,
// AD_APP_SCREENS). Un ecran inconnu (Admin plus recent, valeur malformee)
// ne fait rien : jamais de navigation vers une route non listee.

import 'package:flutter/widgets.dart';

import '/flutter_flow/flutter_flow_util.dart';

const String kAdAppDestinationScheme = 'proxiplay';
const String kAdAppDestinationHost = 'proxiplay.com';

/// Chemin stocke par l'Admin -> nom de route go_router. Uniquement des
/// ecrans joueur qui s'ouvrent sans parametre.
const Map<String, String> kAdAppScreens = {
  'parrainageCommercantPage': 'ParrainageCommercantPage',
  'parrainageJoueurPage': 'ParrainageJoueurPage',
  'lotsJoueurPage': 'LotsJoueurPage',
  'favorisJoueurPage': 'FavorisJoueurPage',
  'profilJoueurPage': 'ProfilJoueurPage',
};

enum AdDestinationKind { none, appScreen, external }

class AdDestination {
  const AdDestination._(this.kind, {this.routeName, this.url});

  const AdDestination.none() : this._(AdDestinationKind.none);
  const AdDestination.appScreen(String routeName)
      : this._(AdDestinationKind.appScreen, routeName: routeName);
  const AdDestination.external(String url)
      : this._(AdDestinationKind.external, url: url);

  final AdDestinationKind kind;
  final String? routeName;
  final String? url;
}

/// Decide quoi faire au clic, sans naviguer. Tout lien `proxiplay:` est
/// traite dans l'app (ecran liste) ou ignore, jamais confie au systeme ;
/// toute autre valeur garde le comportement historique (ouverte hors de
/// l'app).
AdDestination resolveAdDestination(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return const AdDestination.none();
  final uri = Uri.tryParse(value);
  if (uri == null) return const AdDestination.none();
  if (uri.scheme.toLowerCase() != kAdAppDestinationScheme) {
    return AdDestination.external(value);
  }
  if (uri.host != kAdAppDestinationHost ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.pathSegments.length != 1) {
    return const AdDestination.none();
  }
  final routeName = kAdAppScreens[uri.pathSegments.single];
  return routeName == null
      ? const AdDestination.none()
      : AdDestination.appScreen(routeName);
}

/// Ouvre la destination d'une publicite. Ne leve jamais : une destination
/// mal configuree ne doit pas faire planter l'ecran qui affiche la pub.
Future<void> openAdDestination(BuildContext context, String raw) async {
  final destination = resolveAdDestination(raw);
  try {
    switch (destination.kind) {
      case AdDestinationKind.none:
        return;
      case AdDestinationKind.appScreen:
        // Ecrans proteges : sans session, le routeur passe par la connexion
        // puis revient sur cet ecran.
        context.pushNamed(destination.routeName!);
        return;
      case AdDestinationKind.external:
        await launchURL(destination.url!);
        return;
    }
  } catch (_) {}
}
