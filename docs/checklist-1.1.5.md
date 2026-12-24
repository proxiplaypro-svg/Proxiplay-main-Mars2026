# Checklist ProxiPlay 1.1.5

Document de référence de la version 1.1.5. Une case se coche quand le point est développé, testé et validé.
Mise à jour : 23/12/2026.

## Vue d'ensemble

- [ ] 1. Améliorer le message incitant à scanner les QR codes en boutique.
      Développé le 23/12/2026 : 5 messages ajoutés aux 3 existants (8 en rotation), volontairement vagues : ils
      n'annoncent ni QR code ni chance supplémentaire, le QR n'étant pas toujours affiché. Reste : essai sur téléphone.
- [x] 2. Permettre une tentative supplémentaire en boutique via les QR codes existants.
      En ligne (confirmé le 23/12/2026) ; dans le code depuis le 25/10/2026, avec tests.
- [x] 3. Rendre les notifications push cliquables.
      En ligne (confirmé le 23/12/2026) ; dans le code depuis le 06/10/2026, avec tests.
- [x] 4. Intégrer le règlement du parrainage commerçant et les conditions du bon de 50 €.
      En ligne (confirmé le 23/12/2026) ; dans le code depuis novembre 2026.
- [x] 5. Intégrer le consentement newsletter et sa gestion RGPD.
      En ligne (confirmé le 23/12/2026) ; dans le code depuis novembre 2026.
- [x] 6. Afficher automatiquement les dates de début et de fin du défi d'assiduité.
      Couvert par le règlement (décision du 23/12/2026) : les dates sont écrites à la main dans le texte du
      règlement saisi dans l'Admin ; à retoucher si les dates du défi changent.
- [x] 7. Afficher le titre personnalisé du défi renseigné dans l'Admin.
      En ligne (confirmé le 23/12/2026).
- [ ] 8. Afficher correctement les centimes des lots. Précisions ci-dessous.
      Développé le 23/12/2026 : le serveur ne tronque plus les centimes, l'application affiche « 11,90 € ».
      Reste : déploiement des Functions, puis réenregistrer depuis l'Admin les défis déjà saisis avec centimes.
- [x] 9. Améliorer le cadrage des images des lots.
      Sans objet : décision du 23/12/2026, cadrage conservé (deux formats d'image, horizontal et vertical).
- [ ] 10. Adapter les instructions dans « Mes lots » lorsque ProxiPlay remet directement le lot.
      Développé le 23/12/2026 : lot remis par ProxiPlay, « Communiquez ce code à ProxiPlay pour recevoir votre lot ».
- [ ] 11. Vérifier le comportement des mises à jour Android et iOS.
      Mécanisme présent depuis août 2026 ; écran Admin « Mises à jour de l'app » (PR Admin #20). Reste : essai sur
      téléphone, puis procédure de mise à jour obligatoire ci-dessous.
- [ ] 12. Ajouter la popup « À demain ! » lorsque le joueur a épuisé toutes ses parties, bonus compris, avec
      l'option « J'ai compris, ne plus afficher ce message ».
      Développé le 23/12/2026 : accueil et fiche du jeu, une fois par jour au plus. Reste : essai sur téléphone.
- [ ] 13. Placer la rubrique « Le jeu du parrainage » selon le statut réel de la campagne : emplacement actuel si elle
      est active, juste après « Jeux terminés » et avant les bandeaux parrainage commerçant et publicité, une fois le
      tirage effectué. Respecter le masquage Admin,
      conserver la disparition 14 jours après le tirage (décision du 23/12/2026), griser l'image du jeu terminé,
      ne considérer que le dernier jeu tiré sans faire réapparaître
      les anciens jeux masqués et corriger la prise en compte du masquage lors du rafraîchissement de l'accueil.
      Admin en production ; application développée le 23/12/2026, tests automatiques validés. Reste : essais sur
      téléphone. Précisions ci-dessous.
- [ ] 14. Corriger le singulier et le pluriel du compteur de chances (« 0 chance », « 1 chance », « 2 chances ») et des
      autres compteurs de l'application. Précisions ci-dessous.
      Compteur de chances : développé, tests automatiques et émulateur validés. Validation sur téléphone physique : en
      attente. Autres compteurs : développés le 23/12/2026, tests automatiques validés ; notification de fin de jeu
      suivi à déployer avec les Functions. Reste : vérification sur téléphone.
- [ ] 15. Faire réapparaître automatiquement la bannière classique de parrainage dès que le joueur n'a plus aucune partie,
      bonus compris, et qu'aucun jeu de parrainage n'est actif. Précisions ci-dessous.
      Développé, tests automatiques et émulateur validés. Validation sur téléphone physique : en attente.
- [ ] 16. Case « J'accepte les CGV » pour les commerçants : obligatoire à l'inscription pro, demandée une seule fois
      à la connexion d'un commerçant déjà inscrit, trace côté serveur et statut dans la fiche Admin.
      Développé, tests automatiques validés ; fusionné dans la 1.1.5 ; Admin en production. Reste : déploiement et
      essais sur téléphone. Précisions ci-dessous.
- [ ] 17. Fonctions de souscription V2.1 (`phase1-t2b`) réunies dans la 1.1.5, fin des tarifs négociés (remplacés par
      les codes promotionnels de première année). Fusionné ; reste le déploiement. Précisions ci-dessous.
- [ ] 18. Email au gagnant modifiable depuis l'Admin (deux modèles selon qui remet le lot, email propre à un jeu,
      bouton de test) : partie serveur réintégrée dans la 1.1.5 (PR #3) ; l'Admin est en production depuis le
      11/12/2026. Reste le déploiement des Functions. Précisions ci-dessous.
- [ ] 19. Rappel de 18h (parties du jour restantes) : cinq textes en rotation au lieu d'un message unique, sans la
      mention des parties bonus. Développé ; reste le déploiement des Functions. Précisions ci-dessous.
- [ ] 20. « Jeu affiché en boutique » : interrupteur oui/non du commerçant sur la fiche de son jeu, mention côté
      joueur (sauf jeu « QR uniquement »), invitation à imprimer l'affiche après la création d'un jeu. Développé le
      23/12/2026, tests automatiques validés. Reste : déploiement des Functions (`setGameShownInStore`), Admin, essais
      sur téléphone. Précisions ci-dessous.

## 20. Jeu affiché en boutique

Décisions du 23/12/2026 : interrupteur seul (déclaration du commerçant, non vérifiée), texte joueur ci-dessous, aucune
mention pour un jeu « QR uniquement », et invitation à imprimer l'affiche après la création.

- [x] Champ `shown_in_store` (booléen, absent = non) écrit par le serveur seul : Cloud Function `setGameShownInStore`,
      mêmes droits que la génération du QR (commerçant propriétaire d'une boutique non gérée par l'Admin, ou admin).
      Aucune règle Firestore modifiée.
- [x] Commerçant : interrupteur « Jeu affiché en boutique » Oui / Non sur la fiche d'un jeu en cours ; retour à
      l'ancienne valeur si l'enregistrement échoue.
- [x] Joueur : sur la fiche du jeu, « Ce jeu est affiché en boutique : scannez son QR code sur place pour une chance
      supplémentaire par jour. » Jamais pour un jeu « QR uniquement ».
- [x] Après la création d'un jeu : « Jeu créé ! », « Imprimez l'affiche de votre jeu et posez-la en boutique »,
      boutons « Plus tard » / « Imprimer l'affiche » (écran de l'affiche existant).
- [ ] Admin : voir et corriger l'état (PR séparée).
- [ ] Déployer les Functions avant de publier l'application : sans `setGameShownInStore`, l'interrupteur échoue et
      revient à « Non ».
- [ ] Essais sur téléphone : interrupteur oui puis non ; mention visible côté joueur ; jeu QR uniquement sans mention ;
      fenêtre après création et ouverture de l'affiche.

Tests : `firebase/functions/test/game_shown_in_store.test.js` (émulateur, 4) et `test/game_shown_in_store_test.dart` (7).

## Bilan des points 1 à 12 (vérification du code, 23/12/2026)

Vérifié dans le code de `release/proxiplay-1.1.5`. « Présent » veut dire présent dans le code, pas validé sur
téléphone ; la plupart de ces points datent d'avant la 1.1.4. Les versions publiées sur les stores n'ont pas été
vérifiées. Depuis la 1.1.4 (build 76), l'application n'a reçu que : CGV commerçant, publicité ouvrant un écran,
correctif du retour arrière, compteur et bannière de parrainage.

| Point | État | Constat |
|---|---|---|
| 1. Message incitant à scanner les QR | À trancher | 3 messages (`lib/utils/partner_play_messages.dart`), environ une partie perdue sur trois, depuis la 1.1.3. Inchangé. Suffisant ou à réécrire : décision à prendre. |
| 2. Tentative supplémentaire avec le QR en boutique | Présent | Une partie gratuite de plus par jeu et par jour (25/10/2026), tests Functions et Flutter. |
| 3. Notifications push cliquables | Présent | Destination jeu, commerce, écran interne ou URL (06/10/2026), tests. Les rappels automatiques (18h, relance commerçant) n'ont pas de destination : l'appui ouvre l'application. |
| 4. Règlement du parrainage commerçant | Présent | Conditions versionnées, 50 € en bons cadeaux, programme fermé tant que les conditions ne sont pas publiées depuis l'Admin (novembre 2026). |
| 5. Consentement newsletter | Présent | À l'inscription et modifiable dans le profil (novembre 2026). |
| 6. Dates de début et de fin du défi | À développer | `getMonthlyChallengesState` ne renvoie pas `start_date` ni `end_date` ; l'application n'affiche que la date du tirage. |
| 7. Titre personnalisé du défi | Présent | Titre de l'Admin affiché, sinon « Défi du mois » / « Commerçant du mois ». |
| 8. Centimes des lots | À développer | `prizeValue` encore lu en entier dans l'application (voir ci-dessous). |
| 9. Cadrage des images des lots | À développer | Aucun changement depuis la 1.1.4 ; photo recadrée (`BoxFit.cover`) dans la fiche du lot. À juger à l'écran. |
| 10. « Mes lots », lot remis par ProxiPlay | À développer | La fiche affiche « Remise du lot organisée par Proxiplay » et aussi « Présentez ce code au commerçant » (`lot_detail_joueur_page_widget.dart`). |
| 11. Mises à jour Android et iOS | Essai à faire | Mise à jour proposée ou obligatoire selon `app_config/mobile_versioning` (août 2026). Aucun test automatique ; essai sur téléphone non fait. |
| 12. Popup « À demain ! » | À développer | Absente du code. |

Reste à développer pour la 1.1.5 : points 6, 8, 9, 10, 12, 13 (application) et la suite du point 14.

Mise à jour du 23/12/2026 (après le bilan) :
- 1 : 5 messages ajoutés (`lib/utils/partner_play_messages.dart`), même fréquence.
- 8 : `normalizePrizeValue` arrondit au centime côté serveur (`monthly_challenge.js`) ; l'application lit la
  valeur en décimal et l'affiche avec les centimes. Une ancienne version de l'application affiche toujours
  l'entier, sans erreur. Les défis enregistrés avant le déploiement ont été tronqués : les réenregistrer.
- 9 : laissé tel quel (décision).
- 10 : consigne du code selon qui remet le lot (`lib/utils/prize_claim_instruction.dart`).
- 12 : popup « À demain ! » (`lib/utils/out_of_plays_popup.dart`, `lib/components/out_of_plays_popup_dialog.dart`) :
  aucune partie du jour ni bonus, hors bonus de parrainage ; au plus une fois par jour et par compte ; jamais
  après « Ne plus afficher ce message » ; pas sur la fiche d'un jeu tant que la partie QR en boutique reste
  possible. Mémorisation sur l'appareil, aucune écriture serveur.
- 6 : couvert par le règlement (décision).
- 1 : le message existant « Un QR code en boutique, une chance en plus ! » est conservé (décision).
- Reste : 11 (essai sur téléphone), 13 (application), suite du 14.

## 8. Centimes des lots

Pour le défi d'assiduité, le serveur et l'Admin acceptent déjà les centimes. L'application les tronque encore :

- [ ] `lib/models/monthly_challenge_models.dart` : `prizeValue` en `double` dans les deux modèles.
- [ ] `formatChallengePrizeValue` (`lib/components/monthly_challenge_banner_widget.dart`) : « 11,90 € », « 100 € ».
- [ ] Cloud Function `getMonthlyChallengesState` : à déployer avec la 1.1.5, après validation.

## 11. Mises à jour Android et iOS, et mise à jour obligatoire

### Fonctionnement (code de l'application depuis la 1.1.0)

Document `app_config/mobile_versioning`, réglé depuis l'Admin : **Gestion > Mises à jour de l'app**. Vérification à
l'ouverture de l'application et à chaque retour dans l'application.

- `enabled` : active le mécanisme. `false` : aucune fenêtre.
- `latest_version` : en dessous, fenêtre « Mise à jour disponible », fermable, reproposée après `remind_later_hours`
  (24 h par défaut).
- `min_supported_version` : en dessous, fenêtre « Mise à jour requise », impossible à fermer ; seul bouton : ouvrir
  le store. Elle bloque tout le monde, commerçants compris.
- `android_store_url`, `ios_store_url` : obligatoires ; sans lien, la mise à jour obligatoire ne s'affiche pas.
- Les deux versions doivent être renseignées, sinon rien ne s'affiche. Seul le numéro compte (« 1.1.5 », sans le build).
- **Un seul réglage pour Android et iOS** : exiger une version absente d'un des deux stores bloque les utilisateurs
  de ce store sans mise à jour possible.

### Essai sur téléphone (avant la publication)

- [ ] Téléphone de test avec une version installée plus ancienne que celle réglée.
- [ ] Invitation : `latest_version` supérieure à la version installée ; la fenêtre s'affiche, se ferme, revient après
      le délai ; le bouton ouvre le bon store.
- [ ] Obligatoire : `min_supported_version` supérieure à la version installée ; fenêtre impossible à fermer (retour
      Android compris), bouton vers le store.
- [ ] « Désactiver tout de suite » dans l'Admin : au retour dans l'application, plus de fenêtre.
- [ ] Remettre ensuite le réglage dans son état d'origine (noté avant l'essai).

### Procédure pour la 1.1.5

1. [ ] Publier la 1.1.5 sur Google Play **et** sur l'App Store.
2. [ ] Vérifier sur un téléphone de chaque plateforme, avec un compte de test, que la 1.1.5 est téléchargeable depuis
       le store (la diffusion peut prendre plusieurs heures).
3. [ ] Admin : « Dernière version publiée » = 1.1.5, « Version minimale acceptée » inchangée, les deux liens des stores
       renseignés, activer. Les joueurs reçoivent une invitation, sans blocage.
4. [ ] Attendre quelques jours et surveiller : retours des joueurs et des commerçants, erreurs, bonne ouverture de la
       1.1.5.
5. [ ] Admin : « Version minimale acceptée » = 1.1.5. L'écran demande de confirmer que la version est téléchargeable sur
       les deux stores. Les versions plus anciennes sont alors bloquées.
6. [ ] En cas de problème : « Désactiver tout de suite » dans l'Admin débloque tout le monde au retour dans l'application.

## 13. Rubrique « Le jeu du parrainage » sur l'accueil

### Admin (dépôt proxiplay-admin)

- [x] Masquer et réafficher un jeu terminé (`ended` <-> `ended_hidden`), développé et testé
- [x] Déploiement de l'Admin en production le 14/12/2026 (`main` 3e9c3e9)
- [x] Masquage du jeu du Grand Morien, par Pascal depuis l'Admin (14/12/2026)

Aucune Cloud Function ni règle Firestore à déployer. Le masquage agit déjà sur la 1.1.4.

### Application : développée le 23/12/2026

Fichier : `lib/pages/joueur/home_joueur_page/home_joueur_page_widget.dart`

- [x] L'emplacement dépend du statut réel de la campagne (`status` et `draw_status`), jamais d'une date ni d'un
      réglage séparé.
- [x] Jeu actif : emplacement prioritaire actuel inchangé.
- [x] Nouvelle campagne activée, à la main ou automatiquement : retour automatique à l'emplacement prioritaire.
- [x] Tirage effectué, jeu terminé et visible : la rubrique complète passe juste après « JEUX TERMINÉS »,
      avant le parrainage commerçant (`_buildMerchantReferralZone`) et le bandeau publicitaire
      (`_buildAdHomeReferralBannerZone`). Sur l'accueil filtré par valeur de lot (`prize_value_filtered`), sans
      « JEUX TERMINÉS » : après la dernière rubrique de jeux, avant ces deux mêmes bandeaux.
- [x] Rubrique terminée : conserver le visuel du lot, le nom du gagnant et le message « Le tirage a eu lieu, merci
      à tous les parrains ! ».
- [x] Ne pas modifier l'ordre des autres rubriques.
- [x] Jeu masqué (`ended_hidden`) : aucun affichage, aucun espace vide.
- [x] Disparition 14 jours après le tirage conservée (décision du 23/12/2026, `kDrawnReferralGameDisplayDays`).
- [x] Image du jeu terminé grisée, comme les autres jeux terminés (décision du 23/12/2026).
- [x] Ne considérer que **le dernier jeu tiré** : requête sur `status` dans (`ended`, `ended_hidden`), tri par
      `drawn_at`, puis affichage seulement si son `status` est `ended` et son `draw_status` `completed` (un dernier
      jeu clos sans ticket n'affiche rien non plus). En gardant le filtre sur `ended`,
      masquer le dernier jeu ferait réapparaître un ancien jeu (le jeu « test » tiré le 30/10/2026).
- [x] Un jeu actif remplace le jeu terminé : jamais les deux à la fois.
- [x] Une seule écoute de `_activeReferralGamesStream` pour les deux emplacements : un second
      StreamBuilder sur ce flux resterait en attente.
- [x] Remettre `_lastDrawnReferralGameFuture` à null dans `_refreshHomeContent` : aujourd'hui, tirer pour
      rafraîchir ne prend pas en compte un masquage.
- [x] Invité : toujours aucune requête sur `referral_games`.

### Tests

- [x] Adapter `test/home_joueur_referral_section_source_test.dart` et
      `test/home_joueur_stream_sharing_source_test.dart` (ordre des rubriques, flux unique).
- [ ] Sur appareil : actif ; terminé visible et grisé ; terminé tiré depuis plus de 14 jours (disparu) ; masqué ;
      réaffiché ; passage d'actif à tiré (la rubrique descend) ; dernier jeu masqué avec un ancien jeu visible ; nouveau jeu activé après un masquage.
- [ ] Gagnant d'un jeu masqué : le lot reste dans « Mes lots » et peut être retiré.

Développé : `lib/utils/referral_game_home_slot.dart` (choix du jeu tiré), `_buildReferralGamesZone` (jeu actif),
`_buildDrawnReferralGameZone` (jeu tiré), `_listenActiveReferralGames` (écoute unique). Tests :
`test/referral_game_home_slot_test.dart` et les tests de source de l'accueil. L'accueil des mineurs n'affiche toujours
aucune rubrique du jeu du parrainage.

### Avant publication

- [ ] Vérifier que le jeu du Grand Morien est toujours dans l'état voulu (masqué depuis le 14/12/2026).

## 14. Singulier et pluriel des compteurs

Règle en français : singulier pour 0 et 1, pluriel à partir de 2. Dans le code : `n > 1`, jamais `n == 1`.

À corriger côté joueur et commerçant :

- [ ] Compteur de chances, `lib/components/app_bar_joueur_widget.dart` : affichait « 0 chances ». Développé, tests
      automatiques et émulateur validés le 14/12/2026, fusionné dans la 1.1.5 le 16/12/2026 (PR #6). Validation sur
      téléphone physique : en attente.
- [x] « Mes lots », `lots_joueur_page_widget.dart` : « 0 lots gagnés », « 0 retirés », « 0 expirés ».
- [x] Fiche jeu commerçant, `jeu_detail_commercant_page_widget.dart` : « 0 lots ».
- [x] Défi d'assiduité, `bonus_game_card_widget.dart` et `monthly_challenge_banner_widget.dart` : « jours » est fixe,
      d'où « 1 jours » pour un objectif d'un jour.

À corriger dans les écrans d'administration de l'application :

- [x] `delete_comm_admin_page_widget.dart` : « 0 jeux en cours », « 1 jeux en cours ».
- [x] `monthly_challenge_stats_admin_page_widget.dart` : « 1 jours ».

Côté serveur, indépendant de la version mobile :

- [x] Notification de fin de jeu suivi (`firebase/functions/index.js`) : « se termine dans 1 jours » si le délai réglé
      est d'un jour. Cloud Function à déployer séparément, après validation.

Développé le 23/12/2026 : règle commune `lib/utils/french_plural.dart` (`n >= 2`) ; serveur
`formatEndingSoonDelay` ; tests `test/french_plural_counters_test.dart` et
`firebase/functions/test/ending_soon_delay_plural.test.js`.

Déjà corrects : parties du jour et parties bonus, tickets et chances de la fiche jeu, lots à récupérer du profil,
jours restants du défi, nombre de joueurs et de commerçants dans l'administration.

- [x] Test automatique avec 0, 1 et 2 pour chaque compteur corrigé.

## 15. Bannière classique de parrainage sur l'accueil

Règle confirmée le 14/12/2026 : la bannière n'apparaît que si le joueur n'a plus aucune partie, bonus compris, et
qu'aucun jeu de parrainage n'est actif. Cette condition est volontaire et conservée.

### Diagnostic (14/12/2026)

Le masquage du jeu n'est pas en cause : pour les statuts `ended`, `ended_hidden`, `suspended` ou sans jeu,
`getSharePromoState` répond `showBanner: true` (vérifié dans l'émulateur). Seul un jeu actif donne `false`.

Cause : l'application ne lisait cette réponse qu'au chargement de l'accueil. Une réponse reçue pendant un jeu actif, ou un
échec réseau, laissait la bannière masquée une fois la dernière partie jouée.

### Application : développé, fusionné dans la 1.1.5 le 16/12/2026 (PR proxiplaypro-svg/Proxiplay-main-Mars2026#6)

- [x] Réponse du serveur relue dès que la dernière partie est jouée, bonus compris.
- [x] Réponse relue quand un jeu de parrainage démarre ou s'arrête alors que le joueur n'a plus de partie.
- [x] Nouveaux essais après un échec réseau.
- [x] Condition d'affichage, priorité du message « Bonus parrainage actif » et désactivation à distance inchangées.
- [x] Tests automatiques : `test/invite_banner_refresh_test.dart`.

### Essais

Correction validée par Pascal le 14/12/2026, sous réserve de son essai sur téléphone. Version de test Android prête, sur
des données fictives locales : `C:\dev\PROXIPLAY\_recette-1.1.5\lancer-recette.ps1`.

Vérifié le 14/12/2026 sur un téléphone Android virtuel, sans relancer l'application :

- [x] Dernière partie jouée puis retour à l'accueil : la bannière apparaît.
- [x] Partie bonus restante : pas de bannière ; elle apparaît une fois le bonus joué.
- [x] À zéro partie, jeu de parrainage activé : la bannière disparaît ; jeu terminé ou masqué : elle est affichée.

Validation sur téléphone physique, en attente :

- [ ] Compteur : « 2 chances », « 1 chance », « 0 chance ».
- [ ] Bannière après la dernière partie, sans relancer l'application.
- [ ] Pas de bannière avec un bonus restant, ni pendant un jeu de parrainage actif.
- [ ] iPhone : à vérifier avec la version de test iOS, non préparée à ce jour (pas de compilation iOS pour le moment).

## 16. CGV commerçant

Texte validé de la case : « J'ai lu et j'accepte les conditions générales de vente PROXIPLAY (version 2.1, applicables
à compter du 1er décembre 2026). » Le lien « conditions générales de vente » ouvre
`https://www.proxiplay.fr/legal-content/sections/CGV.pdf` par simple appui.

Hors application : sur le site, la souscription en ligne demande déjà l'acceptation des CGV (espace professionnel).

### Développement

- [x] Application et Cloud Functions (version v2) fusionnées dans la 1.1.5 le 16/12/2026 : PR
      proxiplaypro-svg/Proxiplay-main-Mars2026#4.
- [x] Admin, statut « CGV v2.1 acceptées le JJ/MM/AAAA à HH:MM » ou « CGV non acceptées » dans la fiche commerçant :
      PR proxiplaypro-svg/proxiplay-admin#6, fusionnée et **en production le 16/12/2026**. Affiche « non acceptées »
      pour tous tant que les Functions ne sont pas déployées.
- [x] Tests automatiques (15/12/2026) : `flutter analyze` sans erreur ; tests CGV verts ; suite Flutter complète sans
      nouvel échec (les 15 échecs déjà présents sur la base restent) ; suite Functions sur émulateurs verte.
- [x] Correctif des points 14 et 15 réuni avec la PR #4 dans la 1.1.5 (PR #6, 16/12/2026) ; `flutter analyze` sans
      erreur sur la branche fusionnée.

### Mise en production, dans cet ordre

Voir aussi le point 17 : le déploiement des Functions et des règles se fait désormais en une fois, depuis la 1.1.5.

- [ ] Vérifier en production `app_config/merchant_contracts.cgv` (version `2.1`, sha256, storage_path, url,
      effective_date). Incomplet : aucune acceptation n'est enregistrée (`cgv_config_unavailable`).
- [ ] Déployer les Cloud Functions depuis `release/proxiplay-1.1.5` (point 17), dont `recordMerchantCgvAcceptance` et
      `getMerchantCgvStatus`.
- [ ] Déployer les règles Firestore depuis `release/proxiplay-1.1.5` (point 17).
- [ ] Publier l'application 1.1.5.
- [ ] Essai avec un compte commerçant de test en production, puis ouvrir l'interrupteur `app_config/merchant_cgv_gate`
      (`enabled: true`) : sans lui, l'écran CGV ne s'affiche pas à la connexion. L'acceptation à l'inscription est
      enregistrée dans tous les cas. Interrupteur ouvert, un commerçant qui ne peut pas accepter (Functions absentes,
      configuration incomplète) reste bloqué sur l'écran CGV.
- [x] Déployer l'Admin (PR #6) : en production le 16/12/2026.

### Essais sur téléphone physique

- [ ] Inscription pro : texte exact, case non cochée, lien ouvert par simple appui, case CGU / confidentialité
      présente ; inscription bloquée tant que les deux cases ne sont pas cochées.
- [ ] Inscription pro réussie : acceptation enregistrée (`source: "signup"`) ; en mode avion, inscription non
      bloquée et acceptation renvoyée au lancement suivant.
- [ ] Commerçant existant sans CGV, interrupteur ouvert : écran CGV au lancement ; « Continuer » grisé tant que la
      case n'est pas cochée ; erreur réseau avec « Réessayer » ; « Se déconnecter » ; écran absent ensuite.
- [ ] Interrupteur fermé : aucun écran CGV, accès normal.
- [ ] Joueur : aucun changement.
- [ ] Fiche commerçant dans l'Admin : « non acceptées », puis date et heure de Paris après acceptation.

### Limites connues

- [x] Règle de création de `users/{uid}` (`isAllowedSelfUserCreate`) : `cgv_accepted_version` et `cgv_accepted_at`
      refusés à la création (15/12/2026). Dans la 1.1.5 (PR #4, et règles de `phase1-t2b` réunies par la PR #7).
      La PR proxiplaypro-svg/Proxiplay-main-Mars2026#5 (même correctif vers `phase1-t2b`) a été fermée sans fusion
      le 16/12/2026 : `phase1-t2b` n'a donc pas ce correctif. Ne jamais déployer les règles depuis `phase1-t2b`.
- [ ] Déploiement de ces règles : voir le point 17.
- Un commerçant ouvrant l'application par un lien profond (QR de jeu) ne passe pas par l'écran de connexion : la case
  lui sera demandée au passage suivant par cet écran.
- Les téléphones restés en 1.1.4 ou avant ne verront pas la case : pas de trace d'acceptation pour eux tant qu'ils ne
  mettent pas l'application à jour.
- À trancher par le juriste : les CGV sont applicables depuis le 1er décembre 2026, mais aucune acceptation n'est
  encore enregistrée dans l'application.

## 17. Souscription V2.1 et tarifs négociés

### Fusion de `phase1-t2b` dans la 1.1.5

- [x] Fusionnée le 16/12/2026, sans conflit : PR proxiplaypro-svg/Proxiplay-main-Mars2026#7 (`release/proxiplay-1.1.5`
      en `9d21f6a`). Apporte les fonctions de souscription V2.1 (contrats commerçant, webhooks Stripe, alertes Admin)
      et les règles Firestore et Storage de `phase1-t2b`. Aucun fichier de l'application Flutter modifié.
- [x] `firestore.rules` = règles de `phase1-t2b` + correctif CGV du point 16.
- [x] Suite Functions complète sur émulateurs : 1192 tests sur 1192 (`--test-concurrency=1`).
- [x] Conséquence : la consigne « ne jamais déployer les Functions depuis une branche sans `phase1-t2b` » est levée
      pour la 1.1.5.

### Fin des tarifs négociés

Les CGV V2.1 (art. 3 et 5, d'après le code) prévoient le catalogue uniquement ; les remises passent par un code de
première année. Décision du 16/12/2026 : une remise sur la première année suffit.

- [x] La fusion supprime la fonction `adminSetMerchantCustomOffer` (décision phase0 lot 0.10).
- [x] Admin : boutons « Fixer un tarif », « Modifier », « Retirer » retirés de la page Abonnements ; anciens tarifs
      affichés en lecture seule ; renvoi vers « Commerciaux et codes ». PR proxiplaypro-svg/proxiplay-admin#17,
      **en production le 16/12/2026**.
- [ ] Vérifier dans la console Firebase la collection `merchant_custom_offers` : après le déploiement des Functions,
      les commerçants concernés renouvellent au prix catalogue. Les prévenir.

Pour accorder une remise : Admin, « Commerciaux et codes », code à usage unique (1 utilisation maximum), limité à
l'offre, avec une date de fin. Le commerçant le saisit dans « Code promotionnel » au moment de la souscription sur le
site. Limites : première année seulement, au moins 1 € HT restant à payer, code non lié à un compte, utilisation
comptée à la confirmation du contrat par l'admin.

### Déploiement depuis `release/proxiplay-1.1.5`, dans cet ordre

- [ ] Vérification automatique, lecture seule, depuis `firebase/functions` :
      `gcloud auth application-default login` puis `npm run preflight:1.1.5`. Liste les fonctions que le déploiement
      supprimerait, contrôle `app_config/merchant_contracts.cgv` et `merchant_cgv_gate`, liste `merchant_custom_offers`
      et compare les règles en ligne au dépôt. Aucun STOP avant de continuer.
- [ ] Console Firebase : comparer les règles en ligne avec `firebase/firestore.rules` et `firebase/storage.rules` du
      dépôt ; rien d'utile ne doit manquer dans le dépôt.
- [ ] `firebase deploy --only functions` : lire la liste des suppressions proposée. Seule `adminSetMerchantCustomOffer`
      est attendue ; toute autre fonction dans la liste, arrêter. Cas possible : `adminSetMerchantReferralReward`, si elle
      a été déployée depuis la branche de la PR #2 (voir ci-dessous) ; décider avant de confirmer.
- [ ] `firebase deploy --only firestore:rules` (puis `storage` si les règles Storage diffèrent de la console).
- [ ] Puis la suite du point 16 (publication de l'application, interrupteur CGV).

### Autres PR

- [x] PR proxiplaypro-svg/Proxiplay-main-Mars2026#3 (e-mail gagnant modifiable depuis l'Admin) : fermée par erreur le
      16/12/2026, rouverte et intégrée à la 1.1.5 le 23/12/2026. Voir le point 18.
- [x] PR proxiplaypro-svg/Proxiplay-main-Mars2026#2 (« Parrainage commerçant, publicités et chantiers 1.1.2 à 1.1.5
      vers main », 133 commits) : fermée sans fusion le 16/12/2026. Ses commits sont dans la 1.1.5, sauf un.
- [ ] Commit `bb3dfff` « lot du parrainage géré dans l'Admin » (26/11/2026), présent **uniquement** sur la branche
      `feat/merchant-referral-reward` (ni 1.1.4, ni 1.1.5, ni Admin) : lot défini dans l'Admin au lieu de 50 € fixes,
      fonction `adminSetMerchantReferralReward`, affichage du lot dans l'application. À décider : le reprendre dans une
      version suivante ou l'abandonner. Ne pas supprimer la branche d'ici là.

## 18. Email au gagnant modifiable depuis l'Admin

L'Admin (PR proxiplaypro-svg/proxiplay-admin#15) est en production depuis le 11/12/2026 : page « Email gagnant », email
propre à un jeu (fiche du jeu et formulaire Nouveau jeu), bouton « M'envoyer un test ». La partie serveur est dans la
PR proxiplaypro-svg/Proxiplay-main-Mars2026#3, fermée par erreur le 16/12/2026 sans vérifier ce lien, puis rouverte.

Tant que les Functions de la 1.1.5 ne sont pas déployées :

- les textes enregistrés dans l'Admin ne sont pas utilisés : les gagnants reçoivent l'ancien texte codé en dur ;
- le bouton « M'envoyer un test » échoue (fonction `adminSendPrizeWinnerEmailTest` absente).

Sauf si cette partie serveur a déjà été déployée depuis la branche de la PR #3 : le script de vérification le dira (la
fonction n'apparaîtra alors ni en suppression ni en création).

### Développement

- [x] `notifyPrizeWon` lit, dans l'ordre : l'email propre au jeu (`winner_email`), le modèle du type de lot
      (`app_config/prize_winner_email` ou `app_config/prize_winner_email_platform` selon `fulfillment_type`), sinon le
      texte codé en dur. Modèle absent, inactif ou invalide : texte d'origine, à l'identique.
- [x] Callable `adminSendPrizeWinnerEmailTest` (us-central1, admin seulement) : envoie le modèle saisi, avec des
      données fictives, à l'email de l'admin connecté. Rien n'est écrit.
- [x] Aucune règle Firestore modifiée ; aucun fichier de l'application Flutter.
- [x] Contrat vérifié avec l'Admin en production : mêmes documents, mêmes variables (`{{prenom}}`, `{{lot}}`,
      `{{enseigne}}`, `{{code}}` obligatoire, `{{lien_boutique}}`, `{{ville}}`), mêmes limites (objet 200, corps 5000),
      même nom et même région de callable.
- [x] Intégré à la 1.1.5 le 23/12/2026. Suite Functions sur émulateurs : 1237 sur 1238, seul échec un test de la PR #3
      écrit avant le durcissement de l'email admin (lot 0.8), corrigé ; ses 38 tests repassent.

### Après le déploiement des Functions

- [ ] Admin, « Email gagnant » : « M'envoyer un test » sur chacun des deux modèles ; l'email arrive.
- [ ] Un vrai gain sur un jeu de test : l'email reçu est le modèle du type de lot, ou l'email propre au jeu s'il existe.
- [ ] Les textes déjà enregistrés dans l'Admin depuis le 11/12/2026 seront utilisés dès le déploiement : les relire
      avant.

## 19. Rappel de 18h : textes en rotation

Constat du 23/12/2026 : le même rappel chaque soir. Depuis le 10/11/2026 (commit `360948e`, dans la 1.1.4), un message
unique remplaçait les 8 variantes tirées au hasard. Décision du 23/12/2026 : rotation de cinq textes, sans la mention
des parties bonus (« les gens ont compris »).

| | Titre | Texte |
|---|---|---|
| 1 | Il vous reste des parties du jour ! | Jouez-les avant minuit. |
| 2 | Vos parties du jour expirent à minuit | Il est encore temps de jouer. |
| 3 | Encore des chances ce soir | Vos parties du jour s'arrêtent à minuit. |
| 4 | Votre journée ProxiPlay n'est pas finie | Jouez vos parties du jour avant minuit. |
| 5 | Une dernière tentative aujourd'hui ? | Vos parties du jour ne passent pas minuit. |

- [x] Texte choisi selon la date de Paris : le même pour tous un soir donné, jamais le même deux soirs de suite,
      cycle de cinq jours. Destinataires, heure (18h Paris) et interrupteur
      (`app_config/notifications.dailyRemainingChancesReminderEnabled`) inchangés.
- [x] `firebase/functions/src/share_promo/daily_plays_reminder.ts` et sa version compilée dans `lib/`.
- [x] Tests : rotation sur 60 jours (passage d'année et 29 février), aucun texte ne parle des bonus, date de Paris ;
      envoi réel sur émulateur avec le texte du jour.
- [ ] Après le déploiement : vérifier deux soirs de suite que le texte change.
