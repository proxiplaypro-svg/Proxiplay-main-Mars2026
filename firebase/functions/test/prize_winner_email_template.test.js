#!/usr/bin/env node

// Rendu du modele d'email gagnant (app_config/prize_winner_email) et callable
// de test de l'Admin. Logique pure, aucun emulateur, aucun email reel :
//
//   node --test test/prize_winner_email_template.test.js

const test = require("node:test");
const assert = require("node:assert/strict");
const {
  kDefaultPrizeWinnerEmailSubject,
  kDefaultPrizeWinnerEmailBody,
  kPrizeWinnerEmailSampleValues,
  kDefaultPrizeWinnerEmails,
  validatePrizeWinnerEmailTemplate,
  renderPrizeWinnerEmail,
  prizeWinnerEmailTemplateKind,
  loadPrizeWinnerEmailConfig,
  createAdminSendPrizeWinnerEmailTestHandler,
} = require("../prize_winner_email_template");

const values = {
  prenom: "Alice",
  lot: "Un croissant",
  enseigne: "Boulangerie Test",
  code: "ABC123",
  lien_boutique: "https://boulangerie.test",
  ville: "Paris",
};

// Texte code en dur du handler deploye (lot standard), recopie a la main.
function hardCodedStandardEmail(v) {
  return {
    subject: `Bravo ${v.prenom}, vous avez gagné !`,
    body: [
      `Bonjour ${v.prenom},`,
      `Félicitations, vous avez remporté ${v.lot} offert par ${v.enseigne}`,
      `Votre code à présenter au commerçant / partenaire : ${v.code}`,
      `Retrouvez la boutique ici : ${v.lien_boutique}`,
      "Continuez à jouer chaque jour pour multiplier vos chances !",
      "À très vite sur ProxiPlay",
    ].join("\n"),
  };
}

// Texte code en dur d'un lot remis par ProxiPlay (fulfillment_type
// "platform", hors jeu du parrainage), recopie a la main du handler.
function hardCodedPlatformEmail(v) {
  return {
    subject: `Bravo ${v.prenom}, vous avez gagné !`,
    body: [
      `Bonjour ${v.prenom},`,
      `Félicitations, vous avez remporté ${v.lot} offert par ${v.enseigne}`,
      `Remise organisée par ProxiPlay. Code : ${v.code}`,
      "Contactez ProxiPlay pour recevoir votre lot.",
      "Continuez à jouer chaque jour pour multiplier vos chances !",
      "À très vite sur ProxiPlay",
    ].join("\n"),
  };
}

const config = (overrides = {}) => ({
  subject: "Bravo {{prenom}} !",
  body: "Bonjour {{prenom}},\nCode : {{code}}",
  enabled: true,
  ...overrides,
});

test("modele valide : placeholders remplaces, sauts de ligne conserves", () => {
  assert.deepEqual(renderPrizeWinnerEmail(config({
    body: "Bonjour {{prenom}} de {{ville}},\n\nVous gagnez {{lot}} chez {{enseigne}}.\nCode : {{code}}\nLien : {{lien_boutique}}",
  }), values), {
    subject: "Bravo Alice !",
    body: "Bonjour Alice de Paris,\n\nVous gagnez Un croissant chez Boulangerie Test.\nCode : ABC123\nLien : https://boulangerie.test",
  });
});

test("placeholders multiples, repetes, avec espaces", () => {
  const rendered = renderPrizeWinnerEmail(config({
    subject: "{{prenom}} {{ prenom }} {{code}}",
    body: "{{code}}-{{code}} {{prenom}}{{prenom}}",
  }), values);
  assert.deepEqual(rendered, {subject: "Alice Alice ABC123", body: "ABC123-ABC123 AliceAlice"});
});

test("une valeur contenant {{...}} n'est jamais re-interpretee", () => {
  const rendered = renderPrizeWinnerEmail(config(), {...values, prenom: "{{code}}"});
  assert.equal(rendered.body, "Bonjour {{code}},\nCode : ABC123");
});

test("placeholder inconnu : refuse a l'enregistrement, vide a l'envoi", () => {
  const draft = {subject: "Bravo {{prenom}}", body: "Code {{code}} {{montant}} {{Prenom}}"};
  const errors = validatePrizeWinnerEmailTemplate(draft);
  assert.equal(errors.length, 1);
  assert.match(errors[0], /\{\{montant\}\}/);
  assert.match(errors[0], /\{\{Prenom\}\}/);
  const rendered = renderPrizeWinnerEmail({...draft, enabled: true}, values);
  assert.equal(rendered.body, "Code ABC123  ");
  assert.doesNotMatch(rendered.body, /\{\{|\}\}/);
});

test("document absent ou illisible : repli (null)", async () => {
  assert.equal(renderPrizeWinnerEmail(null, values), null);
  assert.equal(renderPrizeWinnerEmail(undefined, values), null);
  const missing = {doc: () => ({get: async () => ({exists: false})})};
  assert.equal(await loadPrizeWinnerEmailConfig(missing, "merchant"), null);
  const failing = {doc: () => ({get: async () => {
    throw new Error("PERMISSION_DENIED");
  }})};
  assert.equal(await loadPrizeWinnerEmailConfig(failing, "platform"), null);
  const present = {doc: (path) => ({get: async () => ({exists: true, data: () => ({path})})})};
  assert.deepEqual(await loadPrizeWinnerEmailConfig(present, "merchant"), {path: "app_config/prize_winner_email"});
  assert.deepEqual(await loadPrizeWinnerEmailConfig(present, "platform"), {path: "app_config/prize_winner_email_platform"});
  assert.equal(await loadPrizeWinnerEmailConfig(present, "autre"), null);
  assert.equal(await loadPrizeWinnerEmailConfig(present), null);
});

test("document invalide ou desactive : repli (null)", () => {
  const invalid = [
    config({enabled: false}),
    config({enabled: "true"}),
    config({enabled: undefined}),
    config({subject: ""}),
    config({subject: "   "}),
    config({body: ""}),
    config({body: "Bonjour sans code"}),
    config({body: 42}),
    config({subject: null}),
    config({subject: "x".repeat(201)}),
    config({body: `{{code}}${"x".repeat(5000)}`}),
    "texte",
    [],
  ];
  for (const doc of invalid) {
    assert.equal(renderPrizeWinnerEmail(doc, values), null, JSON.stringify(doc).slice(0, 80));
  }
});

test("objet : jamais de saut de ligne, meme si une valeur en contient", () => {
  const rendered = renderPrizeWinnerEmail(config({subject: "Bravo {{lot}}"}), {...values, lot: "Lot\r\nBcc: x@y.z"});
  assert.equal(rendered.subject, "Bravo Lot Bcc: x@y.z");
});

test("fins de ligne Windows du corps normalisees", () => {
  const rendered = renderPrizeWinnerEmail(config({body: "A\r\nB\rC {{code}}\r\n"}), values);
  assert.equal(rendered.body, "A\nB\nC ABC123");
});

test("texte par defaut : identique octet pour octet au texte code en dur", () => {
  for (const sample of [values, {...values, lien_boutique: "Lien indisponible", enseigne: "votre enseigne"}]) {
    const rendered = renderPrizeWinnerEmail({
      subject: kDefaultPrizeWinnerEmailSubject,
      body: kDefaultPrizeWinnerEmailBody,
      enabled: true,
    }, sample);
    const expected = hardCodedStandardEmail(sample);
    assert.equal(Buffer.compare(Buffer.from(rendered.subject), Buffer.from(expected.subject)), 0);
    assert.equal(Buffer.compare(Buffer.from(rendered.body), Buffer.from(expected.body)), 0);
  }
  assert.deepEqual(validatePrizeWinnerEmailTemplate({
    subject: kDefaultPrizeWinnerEmailSubject,
    body: kDefaultPrizeWinnerEmailBody,
  }), []);
});

test("texte par defaut ProxiPlay : identique octet pour octet au texte code en dur", () => {
  for (const sample of [values, {...values, enseigne: "votre enseigne", lien_boutique: "Lien indisponible"}]) {
    const rendered = renderPrizeWinnerEmail({...kDefaultPrizeWinnerEmails.platform, enabled: true}, sample);
    const expected = hardCodedPlatformEmail(sample);
    assert.equal(Buffer.compare(Buffer.from(rendered.subject), Buffer.from(expected.subject)), 0);
    assert.equal(Buffer.compare(Buffer.from(rendered.body), Buffer.from(expected.body)), 0);
  }
  assert.deepEqual(validatePrizeWinnerEmailTemplate(kDefaultPrizeWinnerEmails.platform), []);
  assert.deepEqual(kDefaultPrizeWinnerEmails.merchant,
    {subject: kDefaultPrizeWinnerEmailSubject, body: kDefaultPrizeWinnerEmailBody});
});

test("validation : obligatoires, longueurs, {{code}}, accolades", () => {
  assert.ok(validatePrizeWinnerEmailTemplate({subject: "", body: ""}).length >= 2);
  assert.match(validatePrizeWinnerEmailTemplate({subject: "Bravo", body: "Pas de code"}).join(), /\{\{code\}\}/);
  assert.match(validatePrizeWinnerEmailTemplate({subject: "x".repeat(201), body: "{{code}}"}).join(), /200/);
  assert.match(validatePrizeWinnerEmailTemplate({subject: "Bravo", body: `{{code}}${"x".repeat(5000)}`}).join(), /5000/);
  assert.match(validatePrizeWinnerEmailTemplate({subject: "Bravo {{prenom", body: "{{code}}"}).join(), /Accolades/);
  assert.match(validatePrizeWinnerEmailTemplate({subject: "Bravo", body: "{{code}} }}"}).join(), /Accolades/);
  assert.match(validatePrizeWinnerEmailTemplate({subject: "Bravo\nx", body: "{{code}}"}).join(), /une ligne/);
  assert.deepEqual(validatePrizeWinnerEmailTemplate({subject: " Bravo ", body: "\r\n{{ code }}\r\n"}), []);
});

test("modele selon qui remet le lot", () => {
  assert.equal(prizeWinnerEmailTemplateKind({}), "merchant");
  assert.equal(prizeWinnerEmailTemplateKind({fulfillment_type: "merchant"}), "merchant");
  assert.equal(prizeWinnerEmailTemplateKind({fulfillment_type: "partner"}), "merchant");
  assert.equal(prizeWinnerEmailTemplateKind({prize_type: "animation"}), "merchant");
  assert.equal(prizeWinnerEmailTemplateKind({fulfillment_type: "platform"}), "platform");
  assert.equal(prizeWinnerEmailTemplateKind({prize_type: "animation", fulfillment_type: "platform"}), "platform");
  assert.equal(prizeWinnerEmailTemplateKind({prize_type: "referral_game", fulfillment_type: "platform"}), null);
});

class FakeHttpsError extends Error {
  constructor(code, message) {
    super(message);
    this.code = code;
  }
}

function testHandler({callerData = {}} = {}) {
  const sent = [];
  const handler = createAdminSendPrizeWinnerEmailTestHandler({
    HttpsError: FakeHttpsError,
    isTrustedAdmin: require("../admin_identity").isTrustedAdmin,
    getCallerData: async () => callerData,
    sendEmail: async (to, subject, body) => {
      sent.push({to, subject, body});
    },
  });
  return {handler, sent};
}

// Email admin historique : reconnu seulement s'il est verifie (phase0 lot 0.8).
const adminAuth = {uid: "admin1", token: {email: "proxiplay.pro@gmail.com", email_verified: true}};
const draft = {subject: "Bravo {{prenom}}", body: "Code : {{code}} pour {{lot}}"};

test("test admin : non connecte et non-admin refuses, rien n'est envoye", async () => {
  const {handler, sent} = testHandler();
  await assert.rejects(handler(draft, {}), {code: "unauthenticated"});
  await assert.rejects(handler(draft, {auth: {uid: "u1", token: {email: "joueur@example.com"}}}), {code: "permission-denied"});
  assert.equal(sent.length, 0);
});

test("test admin : email admin historique non verifie refuse", async () => {
  const {handler, sent} = testHandler();
  await assert.rejects(handler(draft, {auth: {uid: "admin1", token: {email: "proxiplay.pro@gmail.com"}}}),
    {code: "permission-denied"});
  assert.equal(sent.length, 0);
});

test("test admin : modele sans {{code}} refuse", async () => {
  const {handler, sent} = testHandler();
  await assert.rejects(handler({subject: "Bravo", body: "Sans code"}, {auth: adminAuth}), {code: "invalid-argument"});
  assert.equal(sent.length, 0);
});

test("test admin : envoye a l'email du compte appelant, donnees fictives", async () => {
  const {handler, sent} = testHandler({callerData: {user_role: "admin"}});
  const auth = {uid: "admin2", token: {email: "autre.admin@example.com"}};
  const result = await handler({...draft, to: "pirate@example.com"}, {auth});
  assert.deepEqual(result, {sent: true, to: "autre.admin@example.com"});
  assert.deepEqual(sent, [{
    to: "autre.admin@example.com",
    subject: `[TEST] Bravo ${kPrizeWinnerEmailSampleValues.prenom}`,
    body: `Code : TEST-1234 pour ${kPrizeWinnerEmailSampleValues.lot}`,
  }]);
});

test("email propre au jeu : lu dans le champ winner_email du jeu", () => {
  const {gameWinnerEmailConfig, kGameWinnerEmailField} = require("../prize_winner_email_template");
  assert.equal(kGameWinnerEmailField, "winner_email");
  const own = {subject: "S {{code}}", body: "Code {{code}}", enabled: true};
  assert.deepEqual(gameWinnerEmailConfig({winner_email: own}), own);
  for (const game of [null, undefined, {}, {winner_email: null}, {winner_email: "texte"}, {winner_email: 3}]) {
    assert.equal(gameWinnerEmailConfig(game), null);
  }
});
