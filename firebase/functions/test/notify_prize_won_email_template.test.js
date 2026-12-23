#!/usr/bin/env node

// notifyPrizeWon + modeles d'email gagnant de l'Admin :
//   app_config/prize_winner_email          (lot remis par le commercant)
//   app_config/prize_winner_email_platform (lot remis par ProxiPlay)
//
// Le handler d'ORIGINE (index.js du commit de base release/proxiplay-1.1.5,
// extrait dans un fichier temporaire a cote d'index.js) et le handler MODIFIE
// sont executes dans deux processus separes sur les memes donnees. Sans
// modele utilisable pour le type du lot, et pour les lots du jeu du
// parrainage, tout ce qui sort (emails joueur et commercant, push) doit etre
// identique octet pour octet. SMTP simule.
//
//   firebase emulators:exec --only firestore \
//     "node --test test/notify_prize_won_email_template.test.js"

const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("fs");
const path = require("path");
const {execFileSync} = require("child_process");

const functionsDir = path.resolve(__dirname, "..");
const helper = path.join(__dirname, "helpers", "notify_prize_won_email_capture.js");
const originalIndex = path.join(functionsDir, ".index.original-for-test.tmp.js");
// Handler d'origine : dernier commit de release/proxiplay-1.1.5 AVANT la fusion
// de cette fonctionnalite (PR #3, 23/12/2026). Une branche ne convient pas :
// une fois la PR fusionnee, elle contient deja le nouveau handler.
const originalRef = process.env.PRIZE_EMAIL_ORIGINAL_REF || "f9d7fd24b19036a2dcc07e193e2b6174bee974dd";

const merchantPath = "app_config/prize_winner_email";
const platformPath = "app_config/prize_winner_email_platform";
const validConfig = {
  subject: "{{prenom}}, votre lot {{lot}}",
  body: "Bonjour {{prenom}} de {{ville}},\n\n{{lot}} chez {{enseigne}}\nCode : {{code}}\n{{lien_boutique}}\n{{inconnu}}Fin",
  enabled: true,
};
const validPlatformConfig = {
  subject: "{{prenom}}, ProxiPlay vous offre {{lot}}",
  body: "Bonjour {{prenom}},\nProxiPlay vous remet {{lot}}.\nCode : {{code}}\nNous vous contactons.",
  enabled: true,
};
const gameEmail = {
  winner_email: {
    subject: "{{prenom}}, le jeu de {{enseigne}}",
    body: "Texte du jeu pour {{prenom}}.\nCode : {{code}}",
    enabled: true,
  },
};
const platformPrize = {fulfillment_type: "platform"};
const referralPrize = {prize_type: "referral_game", fulfillment_type: "platform",
  game_id: null, enseigne_id: null, owner_id: null, enseigne_name: null};

const fallbackScenarios = [
  {name: "aucun document"},
  {name: "document vide", config: {}},
  {name: "desactive", config: {...validConfig, enabled: false}},
  {name: "sans {{code}}", config: {...validConfig, body: "Bonjour {{prenom}}"}},
  {name: "objet vide", config: {...validConfig, subject: " "}},
  {name: "types invalides", config: {subject: 1, body: ["{{code}}"], enabled: true}},
  {name: "lot commercant, seul le modele ProxiPlay existe", configs: {[platformPath]: validPlatformConfig}},
  {name: "lot ProxiPlay, aucun document", prize: platformPrize},
  {name: "lot ProxiPlay, seul le modele commercant existe", config: validConfig, prize: platformPrize},
  {name: "lot ProxiPlay, modele ProxiPlay desactive",
    configs: {[platformPath]: {...validPlatformConfig, enabled: false}}, prize: platformPrize},
  {name: "lot ProxiPlay, modele ProxiPlay sans {{code}}",
    configs: {[platformPath]: {...validPlatformConfig, body: "Bonjour"}}, prize: platformPrize},
  {name: "lot du jeu du parrainage, deux modeles actifs",
    configs: {[merchantPath]: validConfig, [platformPath]: validPlatformConfig}, prize: referralPrize},
  {name: "email du jeu sans {{code}}, aucun modele",
    game: {winner_email: {...gameEmail.winner_email, body: "Bonjour {{prenom}}"}}},
  {name: "email du jeu desactive, aucun modele",
    game: {winner_email: {...gameEmail.winner_email, enabled: false}}},
  {name: "email du jeu de type invalide, aucun modele", game: {winner_email: "Code : {{code}}"}},
  {name: "lot ProxiPlay, email du jeu vide", game: {winner_email: {}}, prize: platformPrize},
];
const customScenarios = [
  {name: "lot commercant, modele commercant", configs: {[merchantPath]: validConfig, [platformPath]: validPlatformConfig}},
  {name: "lot ProxiPlay, modele ProxiPlay", configs: {[merchantPath]: validConfig, [platformPath]: validPlatformConfig},
    prize: platformPrize},
  {name: "lot commercant, email du jeu et modeles", game: gameEmail,
    configs: {[merchantPath]: validConfig, [platformPath]: validPlatformConfig}},
  {name: "lot ProxiPlay, email du jeu et modeles", game: gameEmail,
    configs: {[merchantPath]: validConfig, [platformPath]: validPlatformConfig}, prize: platformPrize},
  {name: "email du jeu invalide, modele commercant", game: {winner_email: {...gameEmail.winner_email, body: "Sans code"}},
    configs: {[merchantPath]: validConfig}},
];

function capture(indexPath, scenarios) {
  const output = execFileSync(process.execPath, [helper, indexPath, JSON.stringify(scenarios)], {
    cwd: functionsDir,
    env: process.env,
    encoding: "utf8",
    maxBuffer: 16 * 1024 * 1024,
  });
  const marker = output.lastIndexOf("@@RESULT@@");
  assert.ok(marker >= 0, "le helper a produit un resultat");
  return JSON.parse(output.slice(marker + "@@RESULT@@".length));
}

let original;
let modified;

test.before(() => {
  const source = execFileSync("git", ["show", `${originalRef}:firebase/functions/index.js`], {
    cwd: functionsDir,
    encoding: "buffer",
    maxBuffer: 64 * 1024 * 1024,
  });
  assert.doesNotMatch(source.toString("utf8"), /prize_winner_email_template/, "base = handler d'origine");
  fs.writeFileSync(originalIndex, source);
  try {
    const all = [...fallbackScenarios, ...customScenarios];
    original = capture(originalIndex, all);
    modified = capture(path.join(functionsDir, "index.js"), all);
  } finally {
    fs.rmSync(originalIndex, {force: true});
  }
});

for (const [index, scenario] of fallbackScenarios.entries()) {
  test(`repli (${scenario.name}) : identique au handler d'origine, octet pour octet`, () => {
    const before = original[index];
    const after = modified[index];
    assert.ok(before.emails.some((mail) => mail.to === "alice@example.com"), "email joueur envoye");
    assert.equal(JSON.stringify(after), JSON.stringify(before));
    for (const [i, mail] of before.emails.entries()) {
      assert.equal(Buffer.compare(Buffer.from(after.emails[i].text), Buffer.from(mail.text)), 0);
      assert.equal(Buffer.compare(Buffer.from(after.emails[i].subject), Buffer.from(mail.subject)), 0);
    }
  });
}

function assertOnlyPlayerEmailChanged(before, after) {
  assert.deepEqual(
    after.emails.filter((mail) => mail.to !== "alice@example.com"),
    before.emails.filter((mail) => mail.to !== "alice@example.com"),
  );
  assert.deepEqual(after.pushes, before.pushes);
  assert.equal(before.playerEmailSent, true);
  assert.equal(after.playerEmailSent, true);
}

test("lot commercant : modele commercant utilise, le reste inchange", () => {
  const before = original[fallbackScenarios.length];
  const after = modified[fallbackScenarios.length];
  const player = after.emails.find((mail) => mail.to === "alice@example.com");
  assert.equal(player.subject, "Alice, votre lot Un croissant");
  assert.equal(player.text,
    "Bonjour Alice de Paris,\n\nUn croissant chez Boulangerie Test\nCode : ABC123\nhttps://boulangerie.test\nFin");
  assert.equal(player.html, null, "texte brut uniquement");
  assert.ok(after.emails.some((mail) => mail.to === "marc@example.com"), "email commercant toujours envoye");
  assertOnlyPlayerEmailChanged(before, after);
});

test("lot ProxiPlay : modele ProxiPlay utilise, le reste inchange", () => {
  const before = original[fallbackScenarios.length + 1];
  const after = modified[fallbackScenarios.length + 1];
  const player = after.emails.find((mail) => mail.to === "alice@example.com");
  assert.equal(player.subject, "Alice, ProxiPlay vous offre Un croissant");
  assert.equal(player.text, "Bonjour Alice,\nProxiPlay vous remet Un croissant.\nCode : ABC123\nNous vous contactons.");
  assert.equal(player.html, null);
  assertOnlyPlayerEmailChanged(before, after);
});

const gameEmailText = "Texte du jeu pour Alice.\nCode : ABC123";

for (const [offset, label] of [[2, "lot commercant"], [3, "lot ProxiPlay"]]) {
  test(`${label} : l'email du jeu passe avant le modele, le reste inchange`, () => {
    const before = original[fallbackScenarios.length + offset];
    const after = modified[fallbackScenarios.length + offset];
    const player = after.emails.find((mail) => mail.to === "alice@example.com");
    assert.equal(player.subject, "Alice, le jeu de Boulangerie Test");
    assert.equal(player.text, gameEmailText);
    assert.equal(player.html, null);
    assertOnlyPlayerEmailChanged(before, after);
  });
}

test("email du jeu invalide : le modele commercant est utilise", () => {
  const after = modified[fallbackScenarios.length + 4];
  const player = after.emails.find((mail) => mail.to === "alice@example.com");
  assert.equal(player.subject, "Alice, votre lot Un croissant");
  assertOnlyPlayerEmailChanged(original[fallbackScenarios.length + 4], after);
});
