/// « Jeu affiché en boutique » (1.1.5, point 20).
library;

import '/backend/schema/enums/enums.dart';

const String kShownInStoreSwitchLabel = 'Jeu affiché en boutique';
const String kShownInStoreSwitchHelp =
    'Indiquez si l’affiche de ce jeu est posée dans votre boutique. '
    'Les joueurs verront que le jeu est affiché en boutique.';
const String kShownInStorePlayerNotice =
    'Ce jeu est affiché en boutique : scannez son QR code sur place pour une '
    'chance supplémentaire par jour.';
const String kPrintPosterAfterCreation =
    'Imprimez l’affiche de votre jeu et posez-la en boutique';

/// Mention joueur : jeu déclaré affiché par le commerçant, jamais pour un jeu
/// « QR uniquement » (il ne se joue qu'en boutique, pas de chance « en plus »).
bool shouldShowShownInStoreNotice({
  required bool shownInStore,
  required AccessMode accessMode,
}) =>
    shownInStore && accessMode != AccessMode.qr_only;
