#!/usr/bin/env node

// app_config/prize_winner_email : lecture admin seulement, aucune ecriture
// client (meme admin) ; l'Admin web enregistre par sa route serveur (SDK
// admin) apres validation.
//
//   firebase emulators:exec --only firestore \
//     "node --test test/firestore_rules_prize_winner_email.test.js"

const test = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require("@firebase/rules-unit-testing");

let testEnv;
const docPath = "app_config/prize_winner_email";
const template = {subject: "Bravo {{prenom}}", body: "Code : {{code}}", enabled: true};

test.before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: "demo-proxiplay-rules-prize-winner-email",
    firestore: {
      rules: fs.readFileSync(path.resolve(__dirname, "../../firestore.rules"), "utf8"),
      host: "127.0.0.1",
      port: 8080,
    },
  });
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await db.collection("users").doc("player_uid").set({user_role: "joueur"});
    await db.collection("users").doc("admin_uid").set({user_role: "admin"});
    await db.doc(docPath).set(template);
  });
});

test.after(async () => {
  await testEnv.cleanup();
});

const admins = () => [
  testEnv.authenticatedContext("admin_uid").firestore(),
  testEnv.authenticatedContext("claim_uid", {admin: true}).firestore(),
];

test("un admin lit le modele", async () => {
  for (const db of admins()) await assertSucceeds(db.doc(docPath).get());
});

test("joueur et visiteur ne lisent pas le modele", async () => {
  await assertFails(testEnv.authenticatedContext("player_uid").firestore().doc(docPath).get());
  await assertFails(testEnv.unauthenticatedContext().firestore().doc(docPath).get());
});

test("aucune ecriture client, meme admin", async () => {
  const clients = [
    ...admins(),
    testEnv.authenticatedContext("player_uid").firestore(),
    testEnv.unauthenticatedContext().firestore(),
  ];
  for (const db of clients) {
    await assertFails(db.doc(docPath).set({...template, body: "pirate"}));
    await assertFails(db.doc(docPath).update({enabled: false}));
    await assertFails(db.doc(docPath).delete());
  }
});
