#!/usr/bin/env node

// notifyPrizeWon + modele d'email gagnant de l'Admin (app_config/prize_winner_email).
//
// Le handler d'ORIGINE (index.js du commit HEAD, extrait dans un fichier
// temporaire a cote d'index.js) et le handler MODIFIE sont executes dans deux
// processus separes sur les memes donnees. Sans modele utilisable, et pour
// les lots parrainage/plateforme, tout ce qui sort (emails joueur et
// commercant, push) doit etre identique octet pour octet. SMTP simule.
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

const validConfig = {
  subject: "{{prenom}}, votre lot {{lot}}",
  body: "Bonjour {{prenom}} de {{ville}},\n\n{{lot}} chez {{enseigne}}\nCode : {{code}}\n{{lien_boutique}}\n{{inconnu}}Fin",
  enabled: true,
};

const fallbackScenarios = [
  {name: "document absent"},
  {name: "document vide", config: {}},
  {name: "desactive", config: {...validConfig, enabled: false}},
  {name: "sans {{code}}", config: {...validConfig, body: "Bonjour {{prenom}}"}},
  {name: "objet vide", config: {...validConfig, subject: " "}},
  {name: "types invalides", config: {subject: 1, body: ["{{code}}"], enabled: true}},
  {name: "lot du jeu du parrainage", config: validConfig,
    prize: {prize_type: "referral_game", fulfillment_type: "platform", game_id: null, enseigne_id: null, owner_id: null, enseigne_name: null}},
  {name: "lot remis par ProxiPlay", config: validConfig, prize: {fulfillment_type: "platform"}},
];
const customScenario = {name: "modele valide", config: validConfig};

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
  const source = execFileSync("git", ["show", "HEAD:firebase/functions/index.js"], {
    cwd: functionsDir,
    encoding: "buffer",
    maxBuffer: 64 * 1024 * 1024,
  });
  assert.doesNotMatch(source.toString("utf8"), /prize_winner_email_template/, "HEAD = handler d'origine");
  fs.writeFileSync(originalIndex, source);
  try {
    const all = [...fallbackScenarios, customScenario];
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

test("modele valide : email joueur personnalise, le reste inchange", () => {
  const before = original[fallbackScenarios.length];
  const after = modified[fallbackScenarios.length];
  const player = after.emails.find((mail) => mail.to === "alice@example.com");
  assert.equal(player.subject, "Alice, votre lot Un croissant");
  assert.equal(player.text,
    "Bonjour Alice de Paris,\n\nUn croissant chez Boulangerie Test\nCode : ABC123\nhttps://boulangerie.test\nFin");
  assert.equal(player.html, null, "texte brut uniquement");
  assert.equal(after.playerEmailSent, true);
  // Email commercant, push et statut : inchanges.
  assert.deepEqual(
    after.emails.filter((mail) => mail.to !== "alice@example.com"),
    before.emails.filter((mail) => mail.to !== "alice@example.com"),
  );
  assert.ok(after.emails.some((mail) => mail.to === "marc@example.com"), "email commercant toujours envoye");
  assert.deepEqual(after.pushes, before.pushes);
  assert.equal(before.playerEmailSent, true);
});
