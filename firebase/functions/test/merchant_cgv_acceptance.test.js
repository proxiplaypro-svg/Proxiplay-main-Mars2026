#!/usr/bin/env node

// recordMerchantCgvAcceptance et getMerchantCgvStatus, contre les émulateurs
// Firestore et Auth uniquement : les handlers sont appelés directement
// (transaction et heure serveur réelles), sans aucun accès production.
//
//   firebase emulators:exec --only firestore,auth \
//     "node --test test/merchant_cgv_acceptance.test.js"
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const admin = require('firebase-admin');

const local = /^(localhost|127\.0\.0\.1|0\.0\.0\.0):\d+$/;
if (!local.test(process.env.FIRESTORE_EMULATOR_HOST || '') || !local.test(process.env.FIREBASE_AUTH_EMULATOR_HOST || '')) {
  throw new Error('FIRESTORE_EMULATOR_HOST et FIREBASE_AUTH_EMULATOR_HOST locaux requis : aucun accès production n’est autorisé.');
}

const projectId = process.env.GCLOUD_PROJECT || 'demo-proxiplay-merchant-cgv';
if (!admin.apps.length) admin.initializeApp({projectId});
const db = admin.firestore();
const {
  recordMerchantCgvAcceptance: callable,
  getMerchantCgvStatus: statusCallable,
  _constants,
  _testHelpers,
} = require('../merchant_cgv_acceptance');

const kSha = 'a'.repeat(64);
const kCgv = {
  version: '2.1',
  sha256: kSha,
  storage_path: 'legal/cgv/CGV_V2.1.pdf',
  url: 'https://www.proxiplay.fr/legal-content/sections/CGV.pdf',
  effective_date: '2026-12-01',
};

async function setCgvConfig(cgv) {
  const ref = db.doc('app_config/merchant_contracts');
  if (cgv === null) return ref.delete();
  return ref.set({enabled: true, cgv});
}

async function setGate(value) {
  const ref = db.doc('app_config/merchant_cgv_gate');
  if (value === undefined) return ref.delete();
  return ref.set({enabled: value});
}

let sequence = 0;
async function createAccount(role) {
  sequence += 1;
  const uid = `cgv_test_${Date.now()}_${sequence}`;
  const email = `${uid}@example.test`;
  await admin.auth().createUser({uid, email});
  await db.doc(`users/${uid}`).set({uid, email, user_role: role});
  return {uid, email};
}

function call(data, uid, userAgent = 'ProxiPlay/1.1.4 (test)') {
  return callable.run(data, uid ? {auth: {uid}, rawRequest: {headers: {'user-agent': userAgent}}} : {});
}

const accept = (source = 'signup', version = '2.1') => ({accepted: true, source, version});

async function expectHttpsError(promise, code, reason) {
  await assert.rejects(promise, error => {
    assert.equal(error && error.code, code);
    if (reason) assert.equal(error.details && error.details.reason, reason);
    return true;
  });
}

async function historyOf(uid) {
  return db.collection(`merchant_cgv_acceptances/${uid}/history`).get();
}

async function userField(uid, field) {
  return (await db.doc(`users/${uid}`).get()).get(field);
}

test.beforeEach(async () => {
  await setCgvConfig(kCgv);
});

test('refuse un appel non authentifié', async () => {
  await expectHttpsError(call(accept()), 'unauthenticated');
});

test('refuse un joueur sans rien écrire', async () => {
  const {uid} = await createAccount('joueur');
  await expectHttpsError(call(accept(), uid), 'permission-denied');
  assert.equal((await historyOf(uid)).size, 0);
  assert.equal(await userField(uid, 'cgv_accepted_version'), undefined);
});

test('refuse accepted absent, faux ou non booléen, une origine invalide et une version absente', async () => {
  const {uid} = await createAccount('commercant');
  for (const data of [{source: 'signup', version: '2.1'}, {accepted: false, source: 'signup', version: '2.1'},
    {accepted: 'true', source: 'login', version: '2.1'}, null]) {
    await expectHttpsError(call(data, uid), 'invalid-argument');
  }
  await expectHttpsError(call({accepted: true, source: 'other', version: '2.1'}, uid), 'invalid-argument');
  await expectHttpsError(call({accepted: true, source: 'signup'}, uid), 'invalid-argument');
  await expectHttpsError(call({accepted: true, source: 'signup', version: '  '}, uid), 'invalid-argument');
  assert.equal((await historyOf(uid)).size, 0);
  assert.equal(await userField(uid, 'cgv_accepted_version'), undefined);
});

test('version différente de la version en vigueur : refus, version courante renvoyée, rien écrit', async () => {
  const {uid} = await createAccount('commercant');
  await assert.rejects(call(accept('login', '2.0'), uid), error => {
    assert.equal(error.code, 'failed-precondition');
    assert.deepEqual(error.details, {reason: 'cgv_version_mismatch', currentVersion: '2.1'});
    return true;
  });
  await setCgvConfig({...kCgv, version: '2.2'});
  await expectHttpsError(call(accept('signup', '2.1'), uid), 'failed-precondition', 'cgv_version_mismatch');
  assert.equal((await historyOf(uid)).size, 0);
  assert.equal(await userField(uid, 'cgv_accepted_version'), undefined);
});

test('configuration absente ou incomplète : refus, rien écrit', async () => {
  const {uid} = await createAccount('commercant');
  const invalid = [
    null,
    {...kCgv, version: ''},
    {...kCgv, sha256: 'not-a-hash'},
    {...kCgv, storage_path: ''},
    {...kCgv, url: 'http://insecure.example/CGV.pdf'},
    {...kCgv, effective_date: '01/12/2026'},
  ];
  for (const cgv of invalid) {
    await setCgvConfig(cgv);
    await expectHttpsError(call(accept(), uid), 'failed-precondition', 'cgv_config_unavailable');
  }
  assert.equal((await historyOf(uid)).size, 0);
  assert.equal(await userField(uid, 'cgv_accepted_version'), undefined);
});

test('commerçant : fiche et trace history/2.1 écrites avec l’heure serveur et le PDF en vigueur', async () => {
  const {uid, email} = await createAccount('commercant');
  const before = Date.now();
  assert.deepEqual(await call(accept(), uid, 'x'.repeat(500)), {accepted: true, version: '2.1', repaired: false});
  const user = (await db.doc(`users/${uid}`).get()).data();
  assert.equal(user.cgv_accepted_version, '2.1');
  assert.ok(user.cgv_accepted_at instanceof admin.firestore.Timestamp);
  assert.ok(Math.abs(user.cgv_accepted_at.toMillis() - before) < 60000);
  const history = await historyOf(uid);
  assert.deepEqual(history.docs.map(doc => doc.id), ['2.1']);
  const trace = history.docs[0].data();
  assert.deepEqual(Object.keys(trace).sort(), [
    'accepted_at', 'cgv_effective_date', 'cgv_sha256', 'cgv_storage_path', 'cgv_url', 'cgv_version',
    'checkbox_text', 'client_accepted_at', 'delivery_attempt', 'email', 'source', 'uid', 'user_agent',
  ]);
  assert.equal(trace.client_accepted_at, null);
  assert.equal(trace.delivery_attempt, 1);
  assert.equal(trace.uid, uid);
  assert.equal(trace.email, email);
  assert.equal(trace.cgv_version, '2.1');
  assert.equal(trace.cgv_sha256, kSha);
  assert.equal(trace.cgv_storage_path, 'legal/cgv/CGV_V2.1.pdf');
  assert.equal(trace.cgv_url, kCgv.url);
  assert.equal(trace.cgv_effective_date, '2026-12-01');
  assert.equal(trace.checkbox_text, _constants.kMerchantCgvCheckboxText);
  assert.equal(trace.source, 'signup');
  assert.equal(trace.user_agent.length, 300);
  assert.ok(trace.accepted_at.isEqual(user.cgv_accepted_at));
});

test('deuxième appel : pas de doublon, date et origine d’origine conservées, rien à réparer', async () => {
  const {uid} = await createAccount('commercant');
  await call(accept(), uid);
  const first = (await db.doc(`merchant_cgv_acceptances/${uid}/history/2.1`).get()).data();
  const firstUser = (await db.doc(`users/${uid}`).get()).data();
  await new Promise(resolve => setTimeout(resolve, 20));
  assert.deepEqual(await call(accept('login'), uid), {accepted: true, version: '2.1', repaired: false});
  const history = await historyOf(uid);
  assert.equal(history.size, 1);
  const second = history.docs[0].data();
  assert.ok(second.accepted_at.isEqual(first.accepted_at));
  assert.equal(second.source, 'signup');
  assert.ok((await userField(uid, 'cgv_accepted_at')).isEqual(firstUser.cgv_accepted_at));
});

test('trace existante, fiche sans acceptation ou avec une autre version : fiche réparée depuis la trace', async () => {
  const {uid} = await createAccount('commercant');
  await call(accept(), uid);
  const trace = (await db.doc(`merchant_cgv_acceptances/${uid}/history/2.1`).get()).data();
  const traceBefore = JSON.stringify(trace);

  await db.doc(`users/${uid}`).update({
    cgv_accepted_version: admin.firestore.FieldValue.delete(),
    cgv_accepted_at: admin.firestore.FieldValue.delete(),
  });
  assert.deepEqual(await call(accept('login'), uid), {accepted: true, version: '2.1', repaired: true});
  assert.equal(await userField(uid, 'cgv_accepted_version'), '2.1');
  assert.ok((await userField(uid, 'cgv_accepted_at')).isEqual(trace.accepted_at));

  await db.doc(`users/${uid}`).update({cgv_accepted_version: '2.0'});
  assert.deepEqual(await call(accept('login'), uid), {accepted: true, version: '2.1', repaired: true});
  assert.equal(await userField(uid, 'cgv_accepted_version'), '2.1');
  assert.ok((await userField(uid, 'cgv_accepted_at')).isEqual(trace.accepted_at));

  const after = (await db.doc(`merchant_cgv_acceptances/${uid}/history/2.1`).get()).data();
  assert.equal(JSON.stringify(after), traceBefore, 'la trace n’est jamais réécrite');
});

test('aucune adresse IP enregistrée', async () => {
  const {uid} = await createAccount('commercant');
  await callable.run(accept('login'), {auth: {uid}, rawRequest: {ip: '203.0.113.7', headers: {'user-agent': 'UA', 'x-forwarded-for': '203.0.113.7'}}});
  const trace = JSON.stringify((await db.doc(`merchant_cgv_acceptances/${uid}/history/2.1`).get()).data());
  assert.equal(trace.includes('203.0.113.7'), false);
});

async function createAccountWith(fields) {
  sequence += 1;
  const uid = `cgv_role_${Date.now()}_${sequence}`;
  await admin.auth().createUser({uid, email: `${uid}@example.test`});
  await db.doc(`users/${uid}`).set({uid, ...fields});
  return uid;
}

test('rôle lu comme l’app : premier champ non vide, alias', async () => {
  for (const fields of [{userRole: 'commercant'}, {role: 'Merchant'}, {user_role: ' ', user_type: 'pro'},
    {accountType: 'professional'}]) {
    const uid = await createAccountWith(fields);
    assert.equal((await call(accept(), uid)).accepted, true, JSON.stringify(fields));
  }
  for (const fields of [{user_role: 'joueur', userRole: 'commercant'}, {userRole: 'admin'}, {isProfessional: true},
    {user_role: 'inconnu', userRole: 'commercant'}, {}]) {
    const uid = await createAccountWith(fields);
    await expectHttpsError(call(accept(), uid), 'permission-denied');
    assert.equal((await historyOf(uid)).size, 0, JSON.stringify(fields));
  }
});

test('parité avec l’app : mêmes champs, même ordre, mêmes alias commerçant', () => {
  const dart = fs.readFileSync(
    path.resolve(__dirname, '../../../lib/auth/firebase_auth/account_routing.dart'), 'utf8');
  const candidate = dart.match(/dynamic _firstRoleCandidate[\s\S]*?<String>\[([\s\S]*?)\]/);
  assert.ok(candidate, '_firstRoleCandidate introuvable');
  const fields = [...candidate[1].matchAll(/'([^']+)'/g)].map(match => match[1]);
  assert.deepEqual(fields, _testHelpers.kRoleFields);
  const normalize = dart.match(/Roles\? _normalizeRoleValue[\s\S]*?\r?\n}\r?\n/);
  assert.ok(normalize, '_normalizeRoleValue introuvable');
  const aliasesFor = role => {
    const block = normalize[0].match(new RegExp(`((?:\\s*case '[^']+':)+)\\s*return Roles\\.${role};`));
    return [...block[1].matchAll(/'([^']+)'/g)].map(match => match[1]).sort();
  };
  const serverAliases = role => Object.entries(_testHelpers.kRoleAliases)
    .filter(([, value]) => value === role).map(([key]) => key).sort();
  for (const role of ['joueur', 'commercant', 'admin']) {
    assert.deepEqual(aliasesFor(role), serverAliases(role), role);
  }
});

test('acceptation renvoyée : heure de l’appareil et numéro d’essai enregistrés, bornés', async () => {
  const {uid} = await createAccount('commercant');
  const clickedAt = Date.now() - 2 * 24 * 60 * 60 * 1000;
  await call({...accept(), clientAcceptedAtMs: clickedAt, attempt: 3}, uid);
  const trace = (await db.doc(`merchant_cgv_acceptances/${uid}/history/2.1`).get()).data();
  assert.equal(trace.client_accepted_at.toMillis(), clickedAt);
  assert.equal(trace.delivery_attempt, 3);
  assert.equal(trace.source, 'signup');

  for (const [clientAcceptedAtMs, attempt] of [
    [Date.now() + 60 * 60 * 1000, 0], [Date.now() - 40 * 24 * 60 * 60 * 1000, 1000], ['hier', 2.5],
  ]) {
    const other = (await createAccount('commercant')).uid;
    await call({...accept(), clientAcceptedAtMs, attempt}, other);
    const saved = (await db.doc(`merchant_cgv_acceptances/${other}/history/2.1`).get()).data();
    assert.equal(saved.client_accepted_at, null);
    assert.equal(saved.delivery_attempt, 1);
  }
});

test('journal serveur : acceptation et refus, sans e-mail ni user-agent', async () => {
  const functions = require('firebase-functions');
  const logs = [];
  const {info, warn} = functions.logger;
  functions.logger.info = (message, payload) => logs.push({level: 'info', message, payload});
  functions.logger.warn = (message, payload) => logs.push({level: 'warn', message, payload});
  try {
    const {uid, email} = await createAccount('commercant');
    await call({...accept(), attempt: 2}, uid, 'UA-secret');
    await assert.rejects(call(accept('login', '2.0'), uid));
    const player = (await createAccount('joueur')).uid;
    await assert.rejects(call(accept(), player));
    assert.deepEqual(logs.map(entry => [entry.level, entry.message]), [
      ['info', 'MERCHANT_CGV_ACCEPTANCE_RECORDED'],
      ['warn', 'MERCHANT_CGV_ACCEPTANCE_REJECTED'],
      ['warn', 'MERCHANT_CGV_ACCEPTANCE_REJECTED'],
    ]);
    assert.deepEqual(logs[0].payload, {uid, version: '2.1', source: 'signup', deliveryAttempt: 2, repaired: false});
    assert.equal(logs[1].payload.reason, 'cgv_version_mismatch');
    assert.equal(logs[2].payload.code, 'permission-denied');
    const serialized = JSON.stringify(logs);
    assert.equal(serialized.includes(email), false);
    assert.equal(serialized.includes('UA-secret'), false);
  } finally {
    functions.logger.info = info;
    functions.logger.warn = warn;
  }
});

test('getMerchantCgvStatus : connexion requise', async () => {
  await expectHttpsError(statusCallable.run({}, {}), 'unauthenticated');
});

test('getMerchantCgvStatus : interrupteur absent, false ou non booléen = fermé', async () => {
  const {uid} = await createAccount('commercant');
  for (const gate of [undefined, false, 'true', 1]) {
    await setGate(gate);
    assert.deepEqual(await statusCallable.run({}, {auth: {uid}}), {gateEnabled: false, currentVersion: '2.1'});
  }
});

test('getMerchantCgvStatus : ouvert seulement si enabled === true et CGV valides', async () => {
  const {uid} = await createAccount('commercant');
  await setGate(true);
  assert.deepEqual(await statusCallable.run({}, {auth: {uid}}), {gateEnabled: true, currentVersion: '2.1'});
  await setCgvConfig({...kCgv, sha256: ''});
  assert.deepEqual(await statusCallable.run({}, {auth: {uid}}), {gateEnabled: false, currentVersion: ''});
  await setCgvConfig(null);
  assert.deepEqual(await statusCallable.run({}, {auth: {uid}}), {gateEnabled: false, currentVersion: ''});
  await setGate(undefined);
});

test('texte de la case construit depuis la configuration', () => {
  const config = _testHelpers.readCgvConfig({cgv: kCgv});
  assert.equal(_testHelpers.checkboxTextFor(config), _constants.kMerchantCgvCheckboxText);
  assert.equal(_testHelpers.formatEffectiveDate('2027-03-15'), '15 mars 2027');
  assert.equal(_testHelpers.formatEffectiveDate('2027-08-01'), '1er août 2027');
  assert.equal(_testHelpers.readCgvConfig({cgv: {...kCgv, sha256: 'A'.repeat(64)}}).sha256, kSha);
});

test('texte, version et lien identiques aux constantes de l’app (lib/utils/merchant_cgv.dart)', () => {
  const dart = fs.readFileSync(path.resolve(__dirname, '../../../lib/utils/merchant_cgv.dart'), 'utf8');
  const constant = name => {
    const match = dart.match(new RegExp(`const\\s+${name}\\s*=\\s*"([^"]*)";`));
    assert.ok(match, `${name} introuvable dans merchant_cgv.dart`);
    return match[1];
  };
  assert.equal(constant('kMerchantCgvVersion'), _constants.kMerchantCgvVersion);
  assert.equal(constant('kMerchantCgvCheckboxText'), _constants.kMerchantCgvCheckboxText);
  assert.equal(constant('kMerchantCgvUrl'), _constants.kMerchantCgvUrl);
  assert.equal(
    _constants.kMerchantCgvCheckboxText,
    'J\'ai lu et j\'accepte les conditions générales de vente PROXIPLAY (version 2.1, applicables à compter du 1er décembre 2026).',
  );
});
