process.env.FIRESTORE_EMULATOR_HOST ||= '127.0.0.1:8080';
process.env.GCLOUD_PROJECT ||= 'demo-proxiplay-merchant-referral';
const test = require('node:test');
const assert = require('node:assert/strict');
const admin = require('firebase-admin');
if (!admin.apps.length) admin.initializeApp();
const db = admin.firestore();

const {
  markReferralEligibleOnFirstPayment,
  cancelReferralIfNotYetPaid,
  generateMerchantReferralCodeHandler,
  adminApproveMerchantReferralHandler,
  adminRejectMerchantReferralHandler,
  adminMarkMerchantReferralPaidHandler,
  adminSetMerchantCustomOfferHandler,
} = require('../merchant_referral_engine');
// Programme ouvert : enabled === true ET un lot en cours valide.
const kReward = {prize_description: 'Carte cadeau de 50 €', prize_value: 50, version: 1};
const kOpenConfig = {enabled: true, reward: kReward};

async function clearCollections() {
  for (const name of ['merchant_referrals', 'merchant_referral_codes', 'merchant_custom_offers', 'users']) {
    const snap = await db.collection(name).get();
    await Promise.all(snap.docs.map((d) => d.ref.delete()));
  }
}

test.beforeEach(async () => {
  await clearCollections();
  // Programme ouvert seulement si enabled === true (ferme par defaut).
  await db.doc('app_config/merchant_referral').set(kOpenConfig);
  await db.doc('users/admin_uid').set({user_role: 'admin'});
});

test('disabled programme rejects code generation while existing rewards continue', async () => {
  await db.doc('app_config/merchant_referral').set({enabled: false});
  await assert.rejects(() => generateMerchantReferralCodeHandler({}, {auth: {uid: 'player1'}}),
    (err) => err.code === 'failed-precondition');
  await db.doc('merchant_referrals/legacy').set({status: 'approved', reward_amount_cents: 10000});
  await adminMarkMerchantReferralPaidHandler({merchantUserId: 'legacy', paidReference: 'ref'}, {auth: {uid: 'admin_uid'}});
  assert.equal((await db.doc('merchant_referrals/legacy').get()).data().reward_amount_cents, 10000);
  await db.doc('app_config/merchant_referral').set(kOpenConfig);
  const result = await generateMerchantReferralCodeHandler({}, {auth: {uid: 'player1'}});
  assert.match(result.code, /^[A-HJ-NP-Z2-9]{8}$/);
});

test('generateMerchantReferralCode is idempotent: the same player always gets the same code back', async () => {
  const first = await generateMerchantReferralCodeHandler({}, {auth: {uid: 'player1'}});
  const second = await generateMerchantReferralCodeHandler({}, {auth: {uid: 'player1'}});
  assert.equal(first.code, second.code);
  const codesSnap = await db.collection('merchant_referral_codes')
    .where('inviter_user_id', '==', db.doc('users/player1')).get();
  assert.equal(codesSnap.size, 1);
});

test('two different players never receive the same code', async () => {
  const a = await generateMerchantReferralCodeHandler({}, {auth: {uid: 'player_a'}});
  const b = await generateMerchantReferralCodeHandler({}, {auth: {uid: 'player_b'}});
  assert.notEqual(a.code, b.code);
});

test('markReferralEligibleOnFirstPayment transitions linked -> eligible exactly once (replay-safe)', async () => {
  await db.doc('merchant_referrals/merchant1').set({status: 'linked'});
  await markReferralEligibleOnFirstPayment(db, {
    merchantUserId: 'merchant1', subscriptionAmountHtCents: 36500, stripeSubscriptionId: 'sub_1',
  });
  let snap = await db.doc('merchant_referrals/merchant1').get();
  assert.equal(snap.data().status, 'eligible');
  assert.ok(snap.data().eligible_at);
  const eligibleAtFirst = snap.data().eligible_at;

  // Replay (ex: retry webhook ou renouvellement N+1) : jamais de nouvelle
  // transition, jamais une deuxieme "eligibilite".
  await markReferralEligibleOnFirstPayment(db, {
    merchantUserId: 'merchant1', subscriptionAmountHtCents: 36500, stripeSubscriptionId: 'sub_1',
  });
  snap = await db.doc('merchant_referrals/merchant1').get();
  assert.equal(snap.data().status, 'eligible');
  assert.deepEqual(snap.data().eligible_at, eligibleAtFirst);
});

test('markReferralEligibleOnFirstPayment is a no-op when there is no linked referral', async () => {
  await markReferralEligibleOnFirstPayment(db, {
    merchantUserId: 'no_referral_here', subscriptionAmountHtCents: 36500, stripeSubscriptionId: 'sub_1',
  });
  const snap = await db.doc('merchant_referrals/no_referral_here').get();
  assert.equal(snap.exists, false);
});

test('cancelReferralIfNotYetPaid cancels a linked/eligible referral but never touches an already-paid one', async () => {
  await db.doc('merchant_referrals/merchant_linked').set({status: 'linked'});
  await cancelReferralIfNotYetPaid(db, 'merchant_linked', 'subscription_cancelled');
  assert.equal((await db.doc('merchant_referrals/merchant_linked').get()).data().status, 'cancelled');

  await db.doc('merchant_referrals/merchant_paid').set({status: 'paid', paid_reference: 'VIR-1'});
  await cancelReferralIfNotYetPaid(db, 'merchant_paid', 'refunded');
  const paidSnap = await db.doc('merchant_referrals/merchant_paid').get();
  assert.equal(paidSnap.data().status, 'paid'); // jamais de recuperation automatique
  assert.equal(paidSnap.data().paid_reference, 'VIR-1');
});

test('admin approve requires status=eligible, and a non-admin caller is rejected', async () => {
  await db.doc('merchant_referrals/merchant1').set({status: 'eligible', reward: kReward, reward_amount_cents: 5000});
  await assert.rejects(
    () => adminApproveMerchantReferralHandler({merchantUserId: 'merchant1'}, {auth: {uid: 'attacker'}}),
    (err) => err.code === 'permission-denied',
  );
  const result = await adminApproveMerchantReferralHandler({merchantUserId: 'merchant1'}, {auth: {uid: 'admin_uid'}});
  assert.equal(result.status, 'approved');

  await db.doc('merchant_referrals/merchant_linked_only').set({status: 'linked'});
  await assert.rejects(
    () => adminApproveMerchantReferralHandler({merchantUserId: 'merchant_linked_only'}, {auth: {uid: 'admin_uid'}}),
    (err) => err.code === 'failed-precondition',
  );
});

test('admin reject requires a reason and works from linked/eligible/approved, never after paid', async () => {
  await db.doc('merchant_referrals/merchant1').set({status: 'eligible'});
  await assert.rejects(
    () => adminRejectMerchantReferralHandler({merchantUserId: 'merchant1', reason: ''}, {auth: {uid: 'admin_uid'}}),
    (err) => err.code === 'invalid-argument',
  );
  const result = await adminRejectMerchantReferralHandler(
    {merchantUserId: 'merchant1', reason: 'fraude suspectee'}, {auth: {uid: 'admin_uid'}});
  assert.equal(result.status, 'rejected');
  assert.equal((await db.doc('merchant_referrals/merchant1').get()).data().rejected_reason, 'fraude suspectee');

  await db.doc('merchant_referrals/merchant_paid').set({status: 'paid'});
  await assert.rejects(
    () => adminRejectMerchantReferralHandler({merchantUserId: 'merchant_paid', reason: 'trop tard'}, {auth: {uid: 'admin_uid'}}),
    (err) => err.code === 'failed-precondition',
  );
});

test('admin markPaid requires status=approved and a non-empty payment reference', async () => {
  await db.doc('merchant_referrals/merchant1').set({status: 'eligible'});
  await assert.rejects(
    () => adminMarkMerchantReferralPaidHandler(
      {merchantUserId: 'merchant1', paidReference: 'VIR-42'}, {auth: {uid: 'admin_uid'}}),
    (err) => err.code === 'failed-precondition',
  );

  // Copie du lot sans montant historise : le montant est calcule depuis la
  // valeur en euros (12,50 EUR -> 1250 centimes), jamais une constante.
  await db.doc('merchant_referrals/merchant1').set({status: 'approved',
    reward: {prize_description: 'Bon de 12,50 €', prize_value: 12.5, version: 3}});
  await assert.rejects(
    () => adminMarkMerchantReferralPaidHandler({merchantUserId: 'merchant1', paidReference: ''}, {auth: {uid: 'admin_uid'}}),
    (err) => err.code === 'invalid-argument',
  );
  const result = await adminMarkMerchantReferralPaidHandler(
    {merchantUserId: 'merchant1', paidReference: 'VIR-42'}, {auth: {uid: 'admin_uid'}});
  assert.equal(result.status, 'paid');
  const snap = await db.doc('merchant_referrals/merchant1').get();
  assert.equal(snap.data().paid_reference, 'VIR-42');
  assert.equal(snap.data().reward_amount_cents, 1250);
  assert.equal(snap.data().reward.prize_value, 12.5);
  assert.ok(snap.data().paid_at);
});

test('adminSetMerchantCustomOffer is reserved to admins and rejects a non-positive amount', async () => {
  await assert.rejects(
    () => adminSetMerchantCustomOfferHandler(
      {merchantUserId: 'merchant1', amountHtCents: 250000}, {auth: {uid: 'attacker'}}),
    (err) => err.code === 'permission-denied',
  );
  await assert.rejects(
    () => adminSetMerchantCustomOfferHandler(
      {merchantUserId: 'merchant1', amountHtCents: 0}, {auth: {uid: 'admin_uid'}}),
    (err) => err.code === 'invalid-argument',
  );
  await assert.rejects(
    () => adminSetMerchantCustomOfferHandler(
      {merchantUserId: 'merchant1', amountHtCents: -500}, {auth: {uid: 'admin_uid'}}),
    (err) => err.code === 'invalid-argument',
  );
});

test('adminSetMerchantCustomOffer sets a negotiated price and can later remove it (amountHtCents=null)', async () => {
  const result = await adminSetMerchantCustomOfferHandler(
    {merchantUserId: 'merchant1', amountHtCents: 250000, label: 'Tarif 5 enseignes'},
    {auth: {uid: 'admin_uid'}},
  );
  assert.equal(result.status, 'set');
  const snap = await db.doc('merchant_custom_offers/merchant1').get();
  assert.equal(snap.data().amount_ht_cents, 250000);
  assert.equal(snap.data().label, 'Tarif 5 enseignes');
  assert.equal(snap.data().created_by, 'admin_uid');

  const removal = await adminSetMerchantCustomOfferHandler(
    {merchantUserId: 'merchant1', amountHtCents: null}, {auth: {uid: 'admin_uid'}});
  assert.equal(removal.status, 'removed');
  const afterRemoval = await db.doc('merchant_custom_offers/merchant1').get();
  assert.equal(afterRemoval.exists, false);
});

// Ferme par defaut (1.1.4) : seul enabled === true ouvre le programme.
test('programme ferme par defaut : document absent, champ absent ou non booleen', async () => {
  for (const config of [null, {}, {enabled: 'true'}, {enabled: 1}, {enabled: null}]) {
    if (config === null) await db.doc('app_config/merchant_referral').delete();
    else await db.doc('app_config/merchant_referral').set(config);
    await assert.rejects(() => generateMerchantReferralCodeHandler({}, {auth: {uid: 'player1'}}),
      (err) => err.code === 'failed-precondition', JSON.stringify(config));
  }
  assert.equal((await db.collection('merchant_referral_codes').get()).size, 0);
});

// Lot du parrainage (merchant_referral_reward.js) : aucun code sans lot en
// cours valide ; approbation jamais refusee pour une date limite passee.
test('aucun code sans lot en cours valide : absent, incomplet ou date limite depassee', async () => {
  const past = admin.firestore.Timestamp.fromMillis(Date.now() - 60000);
  const future = admin.firestore.Timestamp.fromMillis(Date.now() + 86400000);
  for (const reward of [undefined, null, {prize_value: 50}, {prize_description: 'Bon', prize_value: 0},
    {prize_description: 'Bon', prize_value: 50, prize_usage_deadline: past}]) {
    await db.doc('app_config/merchant_referral').set(reward === undefined ? {enabled: true} : {enabled: true, reward});
    await assert.rejects(() => generateMerchantReferralCodeHandler({}, {auth: {uid: 'player1'}}),
      (err) => err.code === 'failed-precondition' && err.details?.reason === 'reward_unavailable', JSON.stringify(reward));
  }
  assert.equal((await db.collection('merchant_referral_codes').get()).size, 0);
  await db.doc('app_config/merchant_referral').set({enabled: true,
    reward: {...kReward, prize_usage_deadline: future}});
  assert.match((await generateMerchantReferralCodeHandler({}, {auth: {uid: 'player1'}})).code, /^[A-HJ-NP-Z2-9]{8}$/);
});

test('approbation : date limite de la copie passee = tracee, jamais refusee ; sans lot = refusee', async () => {
  const past = admin.firestore.Timestamp.fromMillis(Date.now() - 86400000);
  await db.doc('merchant_referrals/expired').set({status: 'eligible',
    reward: {...kReward, prize_usage_deadline: past}, reward_amount_cents: 5000});
  assert.equal((await adminApproveMerchantReferralHandler({merchantUserId: 'expired'}, {auth: {uid: 'admin_uid'}})).status, 'approved');
  const decision = (await db.doc('merchant_referrals/expired').get()).data().admin_decision;
  assert.equal(decision.reward_deadline_passed, true);

  await db.doc('merchant_referrals/current').set({status: 'eligible', reward: kReward, reward_amount_cents: 5000});
  await adminApproveMerchantReferralHandler({merchantUserId: 'current'}, {auth: {uid: 'admin_uid'}});
  assert.equal((await db.doc('merchant_referrals/current').get()).data().admin_decision.reward_deadline_passed, undefined);

  // Parrainage anterieur aux lots : le montant historise suffit.
  await db.doc('merchant_referrals/legacy').set({status: 'eligible', reward_amount_cents: 5000});
  assert.equal((await adminApproveMerchantReferralHandler({merchantUserId: 'legacy'}, {auth: {uid: 'admin_uid'}})).status, 'approved');

  await db.doc('merchant_referrals/nothing').set({status: 'eligible'});
  await assert.rejects(() => adminApproveMerchantReferralHandler({merchantUserId: 'nothing'}, {auth: {uid: 'admin_uid'}}),
    (err) => err.code === 'failed-precondition' && err.details?.reason === 'reward_missing');
  await db.doc('merchant_referrals/nothing').set({status: 'approved'});
  await assert.rejects(() => adminMarkMerchantReferralPaidHandler({merchantUserId: 'nothing', paidReference: 'X'}, {auth: {uid: 'admin_uid'}}),
    (err) => err.code === 'failed-precondition' && err.details?.reason === 'reward_missing');
});
