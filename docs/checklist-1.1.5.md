# Checklist ProxiPlay 1.1.5

Document de référence de la version 1.1.5. Une case se coche quand le point est développé, testé et validé.
Mise à jour : 14/12/2026.

## Vue d'ensemble

- [ ] 1. Améliorer le message incitant à scanner les QR codes en boutique.
- [ ] 2. Permettre une tentative supplémentaire en boutique via les QR codes existants.
- [ ] 3. Rendre les notifications push cliquables.
- [ ] 4. Intégrer le règlement du parrainage commerçant et les conditions du bon de 50 €.
- [ ] 5. Intégrer le consentement newsletter et sa gestion RGPD.
- [ ] 6. Afficher automatiquement les dates de début et de fin du défi d'assiduité.
- [ ] 7. Afficher le titre personnalisé du défi renseigné dans l'Admin.
- [ ] 8. Afficher correctement les centimes des lots. Précisions ci-dessous.
- [ ] 9. Améliorer le cadrage des images des lots.
- [ ] 10. Adapter les instructions dans « Mes lots » lorsque ProxiPlay remet directement le lot.
- [ ] 11. Vérifier le comportement des mises à jour Android et iOS.
- [ ] 12. Ajouter la popup « À demain ! » lorsque le joueur a épuisé toutes ses parties, bonus compris, avec
      l'option « J'ai compris, ne plus afficher ce message ».
- [ ] 13. Repositionner le jeu du parrainage terminé après « Jeux terminés », respecter le masquage Admin,
      supprimer le délai automatique de 14 jours, ne considérer que le dernier jeu tiré sans faire réapparaître
      les anciens jeux masqués et corriger la prise en compte du masquage lors du rafraîchissement de l'accueil.
      Admin en production ; application à développer. Précisions ci-dessous.

## 8. Centimes des lots

Pour le défi d'assiduité, le serveur et l'Admin acceptent déjà les centimes. L'application les tronque encore :

- [ ] `lib/models/monthly_challenge_models.dart` : `prizeValue` en `double` dans les deux modèles.
- [ ] `formatChallengePrizeValue` (`lib/components/monthly_challenge_banner_widget.dart`) : « 11,90 € », « 100 € ».
- [ ] Cloud Function `getMonthlyChallengesState` : à déployer avec la 1.1.5, après validation.

## 13. Rubrique « Le jeu du parrainage » sur l'accueil

### Admin (dépôt proxiplay-admin)

- [x] Masquer et réafficher un jeu terminé (`ended` <-> `ended_hidden`), développé et testé
- [x] Déploiement de l'Admin en production le 14/12/2026 (`main` 3e9c3e9)
- [ ] Masquage du jeu du Grand Morien, par Pascal depuis l'Admin

Aucune Cloud Function ni règle Firestore à déployer. Le masquage agit déjà sur la 1.1.4.

### Application : à développer

Fichier : `lib/pages/joueur/home_joueur_page/home_joueur_page_widget.dart`

- [ ] Jeu actif : emplacement actuel inchangé.
- [ ] Jeu terminé et visible : juste après « JEUX TERMINÉS », avant `_buildMerchantReferralZone`.
      Accueil filtré par valeur de lot (`prize_value_filtered`), sans cette rubrique : en bas de page.
- [ ] Jeu masqué (`ended_hidden`) : aucun affichage, aucun espace vide.
- [ ] Supprimer `_drawnReferralGameDisplayDays` et la disparition après 14 jours.
- [ ] Ne considérer que **le dernier jeu tiré** : requête sur `draw_status == 'completed'` seul, tri par
      `drawn_at`, puis affichage seulement si son `status` est `ended`. En gardant le filtre sur `ended`,
      masquer le dernier jeu ferait réapparaître un ancien jeu (le jeu « test » tiré le 30/10/2026).
- [ ] Un jeu actif remplace le jeu terminé : jamais les deux à la fois.
- [ ] Une seule écoute de `_activeReferralGamesStream` pour les deux emplacements : un second
      StreamBuilder sur ce flux resterait en attente.
- [ ] Remettre `_lastDrawnReferralGameFuture` à null dans `_refreshHomeContent` : aujourd'hui, tirer pour
      rafraîchir ne prend pas en compte un masquage.
- [ ] Invité : toujours aucune requête sur `referral_games`.

### Tests

- [ ] Adapter `test/home_joueur_referral_section_source_test.dart` et
      `test/home_joueur_stream_sharing_source_test.dart` (ordre des rubriques, flux unique).
- [ ] Sur appareil : actif ; terminé visible ; terminé visible tiré depuis plus de 14 jours ; masqué ;
      réaffiché ; dernier jeu masqué avec un ancien jeu visible ; nouveau jeu activé après un masquage.
- [ ] Gagnant d'un jeu masqué : le lot reste dans « Mes lots » et peut être retiré.

### Avant publication

- [ ] Décider si le jeu « Une carte cadeau de 50 € au Grand Morien ! » doit être masqué : sans la limite
      de 14 jours, il réapparaîtra dans la 1.1.5 s'il est encore visible et qu'aucun jeu n'a été tiré depuis.
