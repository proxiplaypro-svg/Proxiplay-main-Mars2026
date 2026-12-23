// « Jeu affiché en boutique » (1.1.5, point 20) : interrupteur du commerçant
// sur la fiche de son jeu. Déclaratif : ProxiPlay ne vérifie pas que l'affiche
// est posée. Écrit par le serveur seul (aucune règle Firestore modifiée) :
// shown_in_store (bool) et shown_in_store_updated_at.
// Mêmes droits que la génération du QR (game_qr_access.js) : le commerçant
// propriétaire d'une boutique qu'il gère lui-même, ou un admin de confiance.
const admin = require('firebase-admin');
const functions = require('firebase-functions');
const {userPath, shopOwnerPath, gameOwnership} = require('./merchant_ownership');
const {isTrustedAdmin} = require('./admin_identity');
const {excluded} = require('./prize_integrity');

const validId = value => typeof value === 'string' && /^[^/]{1,150}$/.test(value);
const shopPath = game => (game.enseigne_id || game.enseigne_ref)?.path || '';
const refused = () => new functions.https.HttpsError('permission-denied', 'Accès refusé.');

exports.setGameShownInStore = functions.https.onCall(async (data, context) => {
  if (!context.auth) throw new functions.https.HttpsError('unauthenticated', 'Connexion requise.');
  if (!validId(data?.gameId) || typeof data?.shown !== 'boolean') {
    throw new functions.https.HttpsError('invalid-argument', 'Requête invalide.');
  }
  const db = admin.firestore();
  const gameRef = db.doc('games/' + data.gameId);
  return db.runTransaction(async tx => {
    const [gameSnap, userSnap] = await Promise.all([tx.get(gameRef), tx.get(db.doc('users/' + context.auth.uid))]);
    const game = gameSnap.data(), user = userSnap.data();
    if (!game || !user || excluded(user)) throw refused();
    if (!isTrustedAdmin(context.auth, user)) {
      const shop = shopPath(game);
      const shopSnap = /^enseignes\/[^/]+$/.test(shop) ? await tx.get(db.doc(shop)) : null;
      const owner = shopOwnerPath(shopSnap?.data());
      const explicit = userPath(game.owner_id);
      if (!shopSnap?.exists || !gameOwnership(game, shopSnap.data()).valid ||
          shopSnap.data().managed_by_admin === true || user.user_role !== 'commercant' ||
          owner !== 'users/' + context.auth.uid || (game.owner_id != null && explicit !== owner)) {
        throw refused();
      }
    }
    tx.update(gameRef, {
      shown_in_store: data.shown,
      shown_in_store_updated_at: admin.firestore.FieldValue.serverTimestamp(),
    });
    return {shown: data.shown};
  });
});
