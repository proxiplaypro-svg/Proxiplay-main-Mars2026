'use strict';

// Script de vérification avant déploiement : lecture seule et verdicts.
// Aucune requête réseau réelle : les API Google sont simulées.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');

const preflight = require('../scripts/preflight_deploy_1_1_5');
const {readCgvConfig} = require('../merchant_cgv_acceptance')._testHelpers;

const P = 'demo-preflight';
const FS = `https://firestore.googleapis.com/v1/projects/${P}/databases/(default)/documents`;
const RULES = `https://firebaserules.googleapis.com/v1/projects/${P}`;

const str = (v) => ({stringValue: v});
const goodCgv = {mapValue: {fields: {
  version: str('2.1'), sha256: str('a'.repeat(64)), storage_path: str('legal/CGV.pdf'),
  url: str('https://www.proxiplay.fr/legal-content/sections/CGV.pdf'), effective_date: str('2026-12-01'),
}}};

function fn(name, region = 'us-central1') {
  return {name: `projects/${P}/locations/${region}/functions/${name}`, environment: 'GEN_1'};
}

function fakeGoogle({functions, contracts = {cgv: goodCgv}, gate = null, offers = [],
  firestoreRules = 'rules A', storageRules = 'storage A'}) {
  const calls = [];
  const routes = {
    [`https://cloudfunctions.googleapis.com/v2/projects/${P}/locations/-/functions?pageSize=1000`]:
      {functions: functions.map((f) => (typeof f === 'string' ? fn(f) : f))},
    [`${FS}/app_config/merchant_contracts`]: contracts && {fields: contracts},
    [`${FS}/app_config/merchant_cgv_gate`]: gate && {fields: gate},
    [`${FS}/merchant_custom_offers?pageSize=300`]: {documents: offers.map(([id, cents, label]) => ({
      name: `${FS}/merchant_custom_offers/${id}`,
      fields: {amount_ht_cents: {integerValue: String(cents)}, label: str(label)},
    }))},
    [`${RULES}/releases/cloud.firestore`]: {rulesetName: `projects/${P}/rulesets/fs1`},
    [`https://firebaserules.googleapis.com/v1/projects/${P}/rulesets/fs1`]:
      {source: {files: [{name: 'firestore.rules', content: firestoreRules}]}},
    [`${RULES}/releases?pageSize=100`]: {releases: [
      {name: `${RULES}/releases/cloud.firestore`},
      {name: `${RULES}/releases/firebase.storage/demo.appspot.com`},
    ]},
    [`${RULES}/releases/firebase.storage/demo.appspot.com`]: {rulesetName: `projects/${P}/rulesets/st1`},
    [`https://firebaserules.googleapis.com/v1/projects/${P}/rulesets/st1`]:
      {source: {files: [{name: 'storage.rules', content: storageRules}]}},
  };
  const fetchImpl = async (url, options) => {
    calls.push({url, method: options.method, auth: options.headers.Authorization});
    const body = routes[url];
    if (body === undefined) throw new Error(`URL inattendue : ${url}`);
    if (body === null) return {status: 404, ok: false, text: async () => ''};
    return {status: 200, ok: true, text: async () => JSON.stringify(body)};
  };
  return {calls, get: preflight.makeClient({fetchImpl, token: 'jeton-test', projectId: P})};
}

async function runWith(google, localFunctionNames, localRules = {firestore: 'rules A', storage: 'storage A'}) {
  const lines = [];
  const outDir = fs.mkdtempSync(path.join(os.tmpdir(), 'preflight-test-'));
  const counts = await preflight.run({get: google.get, projectId: P, localFunctionNames, readCgvConfig,
    localRules, outDir, log: (l) => lines.push(l)});
  return {counts, out: lines.join('\n'), outDir};
}

test('lecture seule : uniquement des requêtes GET, jamais le jeton dans le rapport', async () => {
  const google = fakeGoogle({functions: ['a', 'adminSetMerchantCustomOffer']});
  const {out} = await runWith(google, ['a']);
  assert.ok(google.calls.length >= 8);
  assert.deepEqual([...new Set(google.calls.map((c) => c.method))], ['GET']);
  assert.ok(google.calls.every((c) => c.auth === 'Bearer jeton-test'));
  assert.ok(!out.includes('jeton-test'));
});

test('situation attendue : seule adminSetMerchantCustomOffer serait supprimée, aucun STOP', async () => {
  const {counts, out} = await runWith(fakeGoogle({functions: ['a', 'b', 'adminSetMerchantCustomOffer']}), ['a', 'b', 'c']);
  assert.equal(counts.STOP, 0);
  assert.match(out, /ATTENTION +suppression attendue : adminSetMerchantCustomOffer/);
  assert.match(out, /OK +aucune suppression non prévue/);
  assert.match(out, /1 fonction\(s\) seraient créées : c/);
});

test('suppression non prévue ou à décider : STOP', async () => {
  const {counts, out} = await runWith(
    fakeGoogle({functions: ['a', 'createMerchantContractRequest', 'adminSetMerchantReferralReward']}), ['a']);
  assert.equal(counts.STOP, 2);
  assert.match(out, /STOP +suppression NON prévue : createMerchantContractRequest/);
  assert.match(out, /STOP +suppression à décider : adminSetMerchantReferralReward/);
});

test('configuration CGV absente, incomplète ou dans une autre version : STOP', async () => {
  for (const [contracts, pattern] of [
    [null, /document absent/],
    [{cgv: {mapValue: {fields: {version: str('2.1')}}}}, /incomplet/],
    [{cgv: {mapValue: {fields: {...goodCgv.mapValue.fields, version: str('2.2')}}}}, /version 2\.2/],
  ]) {
    const {counts, out} = await runWith(fakeGoogle({functions: ['a'], contracts}), ['a']);
    assert.equal(counts.STOP, 1, String(pattern));
    assert.match(out, pattern);
  }
  const {out} = await runWith(fakeGoogle({functions: ['a']}), ['a']);
  assert.match(out, /OK +CGV 2\.1, en vigueur le 2026-12-01/);
});

test('interrupteur CGV ouvert avant le déploiement : STOP ; absent : fermé', async () => {
  const open = await runWith(fakeGoogle({functions: ['a'], gate: {enabled: {booleanValue: true}}}), ['a']);
  assert.equal(open.counts.STOP, 1);
  assert.match(open.out, /interrupteur OUVERT/);
  const absent = await runWith(fakeGoogle({functions: ['a']}), ['a']);
  assert.match(absent.out, /OK +absent, donc fermé/);
});

test('tarifs négociés : liste des commerçants concernés', async () => {
  const {counts, out} = await runWith(fakeGoogle({functions: ['a'], offers: [['uid1', 250000, 'Tarif 5 enseignes']]}), ['a']);
  assert.equal(counts.STOP, 0);
  assert.match(out, /1 commerçant\(s\) concerné\(s\)/);
  assert.match(out, /uid uid1 : 2500\.00 € HT\/an, « Tarif 5 enseignes »/);
});

test('règles : lignes en ligne absentes du dépôt signalées et copie écrite', async () => {
  const google = fakeGoogle({functions: ['a'],
    firestoreRules: 'service cloud.firestore {\n  match /secret/{id} { allow read: if false; }\n}',
    storageRules: 'storage A'});
  const {counts, out, outDir} = await runWith(google, ['a'], {firestore: 'service cloud.firestore {\n}', storage: 'storage A'});
  assert.equal(counts.STOP, 0);
  assert.match(out, /Firestore : 1 ligne\(s\) en ligne absentes du dépôt/);
  assert.match(out, /perdue, ligne 2 en ligne : match \/secret\/\{id\}/);
  assert.match(out, /OK +Storage \(demo\.appspot\.com\) : identiques au dépôt/);
  assert.ok(fs.readFileSync(path.join(outDir, 'en-ligne.firestore.rules'), 'utf8').includes('/secret/'));
});

test('noms des fonctions du code : groupes joints par un tiret, sans les exports internes', () => {
  const f = Object.assign(() => {}, {__endpoint: {}});
  assert.deepEqual(preflight.exportedFunctionNames({b: f, a: f, _constants: {}, helper: () => {}, grp: {x: f}}),
    ['a', 'b', 'grp-x']);
});

test('code réel de la 1.1.5 : adminSetMerchantCustomOffer absente, fonctions CGV présentes', () => {
  const names = preflight.loadLocalFunctionNames('demo-preflight');
  assert.ok(names.length > 100);
  assert.ok(!names.includes('adminSetMerchantCustomOffer'));
  assert.ok(names.includes('recordMerchantCgvAcceptance'));
  assert.ok(names.includes('getMerchantCgvStatus'));
});
