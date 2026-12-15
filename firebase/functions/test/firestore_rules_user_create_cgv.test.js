#!/usr/bin/env node

// Création de users/{uid} par le client : l'acceptation des CGV commerçant
// (cgv_accepted_version, cgv_accepted_at) ne peut pas y être posée ; seule la
// callable recordMerchantCgvAcceptance l'écrit (SDK Admin). Les créations
// légitimes (joueur, commerçant) restent autorisées. Émulateur uniquement :
//
//   firebase emulators:exec --only firestore \
//     "node --test test/firestore_rules_user_create_cgv.test.js"
const test = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const {initializeTestEnvironment, assertSucceeds, assertFails} = require('@firebase/rules-unit-testing');

const [emulatorHost, emulatorPort] = (process.env.FIRESTORE_EMULATOR_HOST || '').split(':');
if (!emulatorHost || !/^\d+$/.test(emulatorPort || '')) throw new Error('FIRESTORE_EMULATOR_HOST requis (hôte:port) : aucun accès production n’est autorisé.');

let testEnv;
test.before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: 'demo-proxiplay-rules-user-create-cgv',
    firestore: {
      rules: fs.readFileSync(process.env.FIRESTORE_RULES_FILE || path.resolve(__dirname, '../../firestore.rules'), 'utf8'),
      host: emulatorHost,
      port: Number(emulatorPort),
    },
  });
});
test.after(async () => { await testEnv.cleanup(); });
test.beforeEach(async () => { await testEnv.clearFirestore(); });

const db = uid => testEnv.authenticatedContext(uid).firestore();

test('création légitime d’un commerçant et d’un joueur : toujours autorisée', async () => {
  await assertSucceeds(db('m1').doc('users/m1').set({uid: 'm1', email: 'm1@example.test', user_role: 'commercant', professional_category: 'Boulangerie'}));
  await assertSucceeds(db('j1').doc('users/j1').set({uid: 'j1', email: 'j1@example.test', user_role: 'joueur'}));
});

test('création avec cgv_accepted_version ou cgv_accepted_at : refusée', async () => {
  await assertFails(db('m2').doc('users/m2').set({uid: 'm2', user_role: 'commercant', cgv_accepted_version: '2.1'}));
  await assertFails(db('m3').doc('users/m3').set({uid: 'm3', user_role: 'commercant', cgv_accepted_at: new Date()}));
  await assertFails(db('m4').doc('users/m4').set({uid: 'm4', user_role: 'commercant', cgv_accepted_version: '2.1', cgv_accepted_at: new Date()}));
  await assertFails(db('m5').doc('users/m5').set({uid: 'm5', user_role: 'commercant', cgv_accepted_version: '2.1'}, {merge: true}));
});

test('mise à jour : toujours refusée pour ces champs, profil toujours modifiable', async () => {
  await testEnv.withSecurityRulesDisabled(async context => {
    await context.firestore().doc('users/m6').set({uid: 'm6', user_role: 'commercant', first_name: 'A'});
  });
  await assertFails(db('m6').doc('users/m6').update({cgv_accepted_version: '2.1'}));
  await assertSucceeds(db('m6').doc('users/m6').update({first_name: 'B'}));
});
