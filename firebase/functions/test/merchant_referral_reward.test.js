// Lot du parrainage commercant : enregistrement par callable administrateur
// seulement, trace immuable reward_versions, `enabled` et `conditions` jamais
// modifies, codes et parrainages intacts. Emulateurs uniquement.
const {test, assert, db, ft, functions, client, assertFails, assertSucceeds} =
  require('./lifecycle_helpers.cjs');
const {parisDayKey} = require('../merchant_referral_reward');

const configPath = 'app_config/merchant_referral';
const save = ft.wrap(functions.adminSetMerchantReferralReward);
const asAdmin = {auth: {uid: 'operator', token: {}}};
const reason = 'Premier lot du programme';
const kFarDay = '2030-06-30';

async function resetConfig(data = {enabled: false}) {
  const versions = await db.collection(`${configPath}/reward_versions`).get();
  await Promise.all(versions.docs.map((doc) => doc.ref.delete()));
  if (data === null) await db.doc(configPath).delete();
  else await db.doc(configPath).set(data);
}

async function rejectsWith(promise, code) {
  await assert.rejects(promise, (error) => {
    assert.equal(error.code, code, error.message);
    return true;
  });
}

test('premier lot : version 1, date limite 23:59:59 Paris, trace, enabled et conditions intacts', async () => {
  const conditions = {version: 2, format: 'plain_v1', title: 'T', text: 'x'.repeat(120)};
  await resetConfig({enabled: false, conditions});
  await db.doc('merchant_referral_codes/ABCD2345').set({inviter_user_id: db.doc('users/player')});
  const result = await save({prize_description: ' Carte cadeau de 50 € ', prize_value: 50,
    prize_usage_deadline: kFarDay, reason, expectedVersion: 0}, asAdmin);
  assert.deepEqual(result, {status: 'saved', version: 1});

  const config = (await db.doc(configPath).get()).data();
  assert.equal(config.enabled, false);
  assert.deepEqual(config.conditions, conditions);
  assert.equal(config.reward.prize_description, 'Carte cadeau de 50 €');
  assert.equal(config.reward.prize_value, 50);
  assert.equal(config.reward.version, 1);
  assert.equal(new Date(config.reward.prize_usage_deadline.toMillis()).toISOString(), '2030-06-30T21:59:59.000Z');
  assert.ok(config.reward.effective_at && config.reward.updated_at);

  const trace = (await db.doc(`${configPath}/reward_versions/1`).get()).data();
  assert.equal(trace.previous, null);
  assert.equal(trace.set_by, 'users/operator');
  assert.equal(trace.reason, reason);
  assert.equal(trace.prize_value, 50);
  // Codes existants intacts.
  assert.equal((await db.doc('merchant_referral_codes/ABCD2345').get()).exists, true);
});

test('nouveau lot : ancienne valeur dans la trace, date limite retiree, parrainages intacts', async () => {
  await resetConfig({enabled: true});
  await save({prize_description: 'Carte cadeau de 50 €', prize_value: 50, prize_usage_deadline: kFarDay,
    reason, expectedVersion: 0}, asAdmin);
  const linked = {status: 'linked', reward: {prize_description: 'Carte cadeau de 50 €', prize_value: 50, version: 1},
    reward_amount_cents: 5000};
  await db.doc('merchant_referrals/shop1').set(linked);

  assert.deepEqual(await save({prize_description: 'Bon de 30 €', prize_value: 30, prize_usage_deadline: '',
    reason: 'Nouvelle operation', expectedVersion: 1}, asAdmin), {status: 'saved', version: 2});
  const config = (await db.doc(configPath).get()).data();
  assert.equal(config.reward.prize_value, 30);
  assert.equal(config.reward.prize_usage_deadline, undefined);
  assert.equal(config.enabled, true);
  const trace = (await db.doc(`${configPath}/reward_versions/2`).get()).data();
  assert.equal(trace.previous.prize_value, 50);
  assert.equal(trace.previous.version, 1);
  assert.ok(trace.previous.prize_usage_deadline);
  assert.equal((await db.doc(`${configPath}/reward_versions/1`).get()).data().prize_value, 50);
  assert.deepEqual((await db.doc('merchant_referrals/shop1').get()).data(), linked);
});

test('conflit de version et apercu : rien n est ecrit', async () => {
  await resetConfig({enabled: false});
  await rejectsWith(save({prize_description: 'Bon', prize_value: 50, reason, expectedVersion: 1}, asAdmin), 'aborted');
  const preview = await save({prize_description: 'Carte cadeau', prize_value: 50, prize_usage_deadline: kFarDay,
    reason, expectedVersion: 0, dryRun: true}, asAdmin);
  assert.equal(preview.status, 'preview');
  assert.equal(preview.version, 1);
  assert.equal(new Date(preview.reward.prize_usage_deadline).toISOString(), '2030-06-30T21:59:59.000Z');
  assert.equal((await db.doc(configPath).get()).data().reward, undefined);
  assert.equal((await db.collection(`${configPath}/reward_versions`).get()).size, 0);
});

test('jamais d activation involontaire : document absent ou sans enabled refuse', async () => {
  for (const data of [null, {}, {enabled: 'true'}]) {
    await resetConfig(data);
    await rejectsWith(save({prize_description: 'Carte cadeau', prize_value: 50, reason, expectedVersion: 0}, asAdmin),
      'failed-precondition');
  }
  assert.equal((await db.doc(configPath).get()).data()?.reward, undefined);
});

test('refus : non connecte, joueur, commercant, donnees invalides, date passee a Paris', async () => {
  await resetConfig({enabled: false});
  const valid = {prize_description: 'Carte cadeau', prize_value: 50, reason, expectedVersion: 0};
  await rejectsWith(save(valid, {}), 'unauthenticated');
  await rejectsWith(save(valid, {auth: {uid: 'player', token: {}}}), 'permission-denied');
  await rejectsWith(save(valid, {auth: {uid: 'merchant', token: {}}}), 'permission-denied');
  const yesterday = parisDayKey(Date.now() - 86400000);
  for (const bad of [{prize_value: 4.99}, {prize_value: 200.01}, {prize_value: '50'}, {prize_description: 'ab'},
    {prize_usage_deadline: '2026-02-30'}, {prize_usage_deadline: yesterday}, {reason: 'x'}, {expectedVersion: -1}]) {
    await rejectsWith(save({...valid, ...bad}, asAdmin), 'invalid-argument');
  }
  // Aujourd'hui (Paris) est accepte : le bon reste utilisable jusqu'a 23:59:59.
  assert.equal((await save({...valid, prize_usage_deadline: parisDayKey(Date.now())}, asAdmin)).status, 'saved');
  assert.equal((await db.collection(`${configPath}/reward_versions`).get()).size, 1);
});

test('regles : aucun client n ecrit le lot ni sa trace, lecture publique du lot seulement', async () => {
  await resetConfig({enabled: false});
  await save({prize_description: 'Carte cadeau', prize_value: 50, reason, expectedVersion: 0}, asAdmin);
  for (const uid of ['operator', 'player', 'merchant']) {
    await assertFails(client(uid).doc(configPath).set({reward: {prize_value: 200}}, {merge: true}));
    await assertFails(client(uid).doc(configPath).update({'reward.prize_value': 200}));
    await assertFails(client(uid).doc(`${configPath}/reward_versions/1`).get());
    await assertFails(client(uid).doc(`${configPath}/reward_versions/2`).set({prize_value: 200}));
    await assertSucceeds(client(uid).doc(configPath).get());
  }
  // L'interrupteur Admin reste possible avec un lot enregistre.
  await assertSucceeds(client('operator').doc(configPath).set({enabled: true}, {merge: true}));
  assert.equal((await db.doc(configPath).get()).data().reward.prize_value, 50);
});
