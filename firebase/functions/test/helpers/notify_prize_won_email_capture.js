#!/usr/bin/env node

// Execute notifyPrizeWon (index.js donne en argument) sur des scenarios
// d'email gagnant, contre l'emulateur Firestore, et ecrit sur stdout le JSON
// des emails et push produits. SMTP simule : aucun email reel.
// Utilise par test/notify_prize_won_email_template.test.js pour comparer
// le handler d'origine et le handler modifie dans deux processus separes.

process.env.FIRESTORE_EMULATOR_HOST = process.env.FIRESTORE_EMULATOR_HOST || "127.0.0.1:8080";
process.env.GCLOUD_PROJECT = "demo-proxiplay-prize-winner-email-test";

const path = require("path");
const admin = require("firebase-admin");
const nodemailer = require("nodemailer");

const functionsTest = require("firebase-functions-test")();
functionsTest.mockConfig({
  smtp: {
    host: "smtp.test",
    port: "587",
    secure: "false",
    user: "test-user",
    pass: "test-pass",
    from_email: "noreply@proxiplay.fr",
    from_name: "Proxiplay",
  },
});

let sentEmails = [];
nodemailer.createTransport = () => ({
  sendMail: async (mail) => {
    sentEmails.push(mail);
    return {accepted: [mail.to]};
  },
});

const indexPath = path.resolve(process.argv[2]);
const scenarios = JSON.parse(process.argv[3]);
const myFunctions = require(indexPath);
const wrapped = functionsTest.wrap(myFunctions.notifyPrizeWon);
const firestore = admin.firestore();

async function reset() {
  const collections = await firestore.listCollections();
  await Promise.all(collections.map((col) => firestore.recursiveDelete(col)));
  sentEmails = [];
}

// configs : {"app_config/...": document} ; config : raccourci pour le
// modele commercant (app_config/prize_winner_email). game : champs ajoutes
// au document jeu (ex. winner_email).
async function runScenario({config, configs = {}, prize = {}, game = {}}) {
  await reset();
  const documents = {...configs};
  if (config !== undefined) documents["app_config/prize_winner_email"] = config;
  for (const [docPath, data] of Object.entries(documents)) {
    await firestore.doc(docPath).set(data);
  }
  const winnerRef = firestore.collection("users").doc("winner1");
  const ownerRef = firestore.collection("users").doc("owner1");
  const enseigneRef = firestore.collection("enseignes").doc("shop1");
  const gameRef = firestore.collection("games").doc("game1");
  const prizeRef = firestore.collection("prizes").doc("prize1");
  await winnerRef.set({first_name: "Alice", last_name: "Martin", city: "Paris", email: "alice@example.com"});
  await ownerRef.set({first_name: "Marc", email: "marc@example.com"});
  await enseigneRef.set({name: "Boulangerie Test", owner_id: ownerRef, site_web_url: "https://boulangerie.test"});
  await gameRef.set({name: "Jeu test", owner_id: ownerRef, enseigne_id: enseigneRef, ...game});
  await prizeRef.set({
    name: "Un croissant",
    winner_id: winnerRef,
    game_id: gameRef,
    owner_id: ownerRef,
    enseigne_id: enseigneRef,
    enseigne_name: "Boulangerie Test",
    claim_code: "ABC123",
    claimed: false,
    ...prize,
  });
  await winnerRef.collection("my_lots").doc(prizeRef.id).set({prize_id: prizeRef});
  await wrapped(await prizeRef.get(), {params: {prizeId: prizeRef.id}});
  const pushes = await firestore.collection("ff_push_notifications").get();
  // Statut du canal (getPrizeNotificationStatusRef) : seul document
  // prize_notifications ecrit par le handler.
  const statusDocs = await firestore.collectionGroup("entries").get();
  const status = statusDocs.docs.find((doc) => doc.id === prizeRef.id);
  return {
    emails: sentEmails.map(({to, subject, text, html}) => ({to, subject, text, html: html || null})),
    pushes: pushes.docs.map((doc) => doc.id).sort(),
    playerEmailSent: status ? status.get("player_email_sent") === true : null,
  };
}

(async () => {
  const results = [];
  for (const scenario of scenarios) {
    results.push(await runScenario(scenario));
  }
  await functionsTest.cleanup();
  process.stdout.write(`\n@@RESULT@@${JSON.stringify(results)}\n`);
  process.exit(0);
})().catch((error) => {
  console.error(error);
  process.exit(1);
});
