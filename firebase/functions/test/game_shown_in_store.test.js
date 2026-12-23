// « Jeu affiché en boutique » (1.1.5, point 20). Émulateur isolé.
const {test, assert, db, ft, game} = require('./lifecycle_helpers.cjs');
const setShown = ft.wrap(require('../game_shown_in_store').setGameShownInStore);
const call = (uid, data) => setShown(data, {auth: {uid}});
const shown = async (id = 'game') => (await db.doc('games/' + id).get()).data().shown_in_store;

test('le commerçant propriétaire coche puis décoche « affiché en boutique »', async () => {
  await game();
  assert.equal(await shown(), undefined, 'absent par défaut = non');
  assert.deepEqual(await call('merchant', {gameId: 'game', shown: true}), {shown: true});
  assert.equal(await shown(), true);
  const data = (await db.doc('games/game').get()).data();
  assert.ok(data.shown_in_store_updated_at);
  await call('merchant', {gameId: 'game', shown: false});
  assert.equal(await shown(), false);
});

test('refusé : autre commerçant, joueur, invité, jeu inconnu, valeur invalide', async () => {
  await game();
  await assert.rejects(call('other', {gameId: 'game', shown: true}), {code: 'permission-denied'});
  await assert.rejects(call('player', {gameId: 'game', shown: true}), {code: 'permission-denied'});
  await assert.rejects(setShown({gameId: 'game', shown: true}, {}), {code: 'unauthenticated'});
  await assert.rejects(call('merchant', {gameId: 'nope', shown: true}), {code: 'permission-denied'});
  await assert.rejects(call('merchant', {gameId: 'game', shown: 'oui'}), {code: 'invalid-argument'});
  await assert.rejects(call('merchant', {gameId: 'a/b', shown: true}), {code: 'invalid-argument'});
  assert.equal(await shown(), undefined);
});

test('boutique gérée par l\'admin : le commerçant ne peut pas le changer', async () => {
  await db.doc('enseignes/shop').update({managed_by_admin: true});
  await game();
  await assert.rejects(call('merchant', {gameId: 'game', shown: true}), {code: 'permission-denied'});
});

test('un seul champ modifié, le reste du jeu intact', async () => {
  await game();
  const before = (await db.doc('games/game').get()).data();
  await call('merchant', {gameId: 'game', shown: true});
  const after = (await db.doc('games/game').get()).data();
  const changed = Object.keys(after).filter((k) => JSON.stringify(after[k]) !== JSON.stringify(before[k]));
  assert.deepEqual(changed.sort(), ['shown_in_store', 'shown_in_store_updated_at']);
});
