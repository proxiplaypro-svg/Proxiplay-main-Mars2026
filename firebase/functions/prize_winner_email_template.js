"use strict";

// Email au joueur gagnant d'un lot (notifyPrizeWon) : objet et corps
// modifiables depuis l'Admin web. Deux modeles, selon « Qui remet le lot »
// (fulfillment_type du lot, herite du jeu) :
//   - "merchant" : lot remis par le commercant ou un partenaire, ou non
//     renseigne (anciens jeux) => app_config/prize_winner_email
//   - "platform" : lot remis par ProxiPlay => app_config/prize_winner_email_platform
// Chaque document : {subject, body, enabled, updated_at, updated_by}.
// Les lots du jeu du parrainage (prize_type "referral_game") gardent leur
// texte code en dur.
//
// Un jeu peut aussi avoir son propre email (champ "winner_email" du jeu,
// meme forme {subject, body, enabled}), saisi dans le formulaire du jeu de
// l'Admin. Ordre : email du jeu, sinon modele du type de lot, sinon texte
// code en dur.
//
// Texte brut uniquement (aucun HTML envoye), sauts de ligne conserves.
// Repli obligatoire : document absent, illisible, desactive ou invalide =>
// renderPrizeWinnerEmail() renvoie null et le handler envoie EXACTEMENT son
// texte code en dur (inchange). Un placeholder inconnu restant dans un vieux
// modele est remplace par une chaine vide, jamais affiche au joueur.
//
// Miroir cote Admin : lib/admin/prizeWinnerEmail.ts (depot proxiplay-admin),
// verifie par un test croise. Toute regle changee ici doit l'etre la-bas.

const kPrizeWinnerEmailKinds = Object.freeze(["merchant", "platform"]);
const kPrizeWinnerEmailConfigPaths = Object.freeze({
  merchant: "app_config/prize_winner_email",
  platform: "app_config/prize_winner_email_platform",
});
const kPrizeWinnerEmailSubjectMax = 200;
const kPrizeWinnerEmailBodyMax = 5000;
const kPrizeWinnerEmailPlaceholders = Object.freeze([
  "prenom",
  "lot",
  "enseigne",
  "code",
  "lien_boutique",
  "ville",
]);
const kPrizeWinnerEmailRequiredPlaceholder = "code";

// Textes actuels, ecrits en modeles : bouton « Restaurer le texte par
// defaut » de l'Admin. Rendus avec les variables du handler, ils donnent
// octet pour octet le texte code en dur (verifie par les tests).
const kDefaultPrizeWinnerEmailSubject = "Bravo {{prenom}}, vous avez gagné !";
const kDefaultPrizeWinnerEmailBody = [
  "Bonjour {{prenom}},",
  "Félicitations, vous avez remporté {{lot}} offert par {{enseigne}}",
  "Votre code à présenter au commerçant / partenaire : {{code}}",
  "Retrouvez la boutique ici : {{lien_boutique}}",
  "Continuez à jouer chaque jour pour multiplier vos chances !",
  "À très vite sur ProxiPlay",
].join("\n");
const kDefaultPlatformPrizeWinnerEmailBody = [
  "Bonjour {{prenom}},",
  "Félicitations, vous avez remporté {{lot}} offert par {{enseigne}}",
  "Remise organisée par ProxiPlay. Code : {{code}}",
  "Contactez ProxiPlay pour recevoir votre lot.",
  "Continuez à jouer chaque jour pour multiplier vos chances !",
  "À très vite sur ProxiPlay",
].join("\n");
const kDefaultPrizeWinnerEmails = Object.freeze({
  merchant: Object.freeze({subject: kDefaultPrizeWinnerEmailSubject, body: kDefaultPrizeWinnerEmailBody}),
  platform: Object.freeze({subject: kDefaultPrizeWinnerEmailSubject, body: kDefaultPlatformPrizeWinnerEmailBody}),
});

function placeholderPattern() {
  return /\{\{\s*([^{}]*?)\s*\}\}/g;
}

function normalizeBody(value) {
  return value.replace(/\r\n?/g, "\n");
}

function listPlaceholders(text) {
  return Array.from(text.matchAll(placeholderPattern()), (match) => match[1]);
}

// Memes refus que l'Admin a l'enregistrement. Renvoie une liste de messages
// (vide = valide).
function validatePrizeWinnerEmailTemplate({subject, body} = {}) {
  const errors = [];
  const cleanSubject = typeof subject === "string" ? subject.trim() : "";
  const cleanBody = typeof body === "string" ? normalizeBody(body).trim() : "";
  if (!cleanSubject) errors.push("L'objet est obligatoire.");
  if (cleanSubject.length > kPrizeWinnerEmailSubjectMax) {
    errors.push(`L'objet dépasse ${kPrizeWinnerEmailSubjectMax} caractères.`);
  }
  if (/[\r\n]/.test(cleanSubject)) errors.push("L'objet doit tenir sur une ligne.");
  if (!cleanBody) errors.push("Le corps est obligatoire.");
  if (cleanBody.length > kPrizeWinnerEmailBodyMax) {
    errors.push(`Le corps dépasse ${kPrizeWinnerEmailBodyMax} caractères.`);
  }
  const unknown = new Set();
  for (const text of [cleanSubject, cleanBody]) {
    for (const name of listPlaceholders(text)) {
      if (!kPrizeWinnerEmailPlaceholders.includes(name)) unknown.add(name);
    }
    if (/\{\{|\}\}/.test(text.replace(placeholderPattern(), ""))) {
      errors.push("Accolades mal fermées : écrivez les variables sous la forme {{code}}.");
    }
  }
  if (unknown.size > 0) {
    errors.push(`Variable inconnue : ${Array.from(unknown, (name) => `{{${name}}}`).join(", ")}.`);
  }
  if (cleanBody && !listPlaceholders(cleanBody).includes(kPrizeWinnerEmailRequiredPlaceholder)) {
    errors.push("Le corps doit contenir {{code}} : sans code, le joueur ne peut pas retirer son lot.");
  }
  return Array.from(new Set(errors));
}

// Un seul passage : une valeur contenant elle-meme « {{...}} » (nom de lot,
// par exemple) n'est jamais re-interpretee.
function applyPlaceholders(text, values) {
  return text.replace(placeholderPattern(), (_match, name) =>
    kPrizeWinnerEmailPlaceholders.includes(name) && values[name] != null ?
      String(values[name]) :
      "",
  );
}

// Document utilisable : enabled === true, objet et corps texte non vides,
// dans les limites, corps contenant {{code}}. Un placeholder inconnu ne rend
// pas le document inutilisable (il sera vide au rendu).
function isUsablePrizeWinnerEmailConfig(config) {
  if (!config || typeof config !== "object" || config.enabled !== true) return false;
  const {subject, body} = config;
  if (typeof subject !== "string" || typeof body !== "string") return false;
  const cleanSubject = subject.trim();
  const cleanBody = normalizeBody(body).trim();
  return cleanSubject.length > 0 &&
    cleanSubject.length <= kPrizeWinnerEmailSubjectMax &&
    cleanBody.length > 0 &&
    cleanBody.length <= kPrizeWinnerEmailBodyMax &&
    listPlaceholders(cleanBody).includes(kPrizeWinnerEmailRequiredPlaceholder);
}

// {subject, body} rendus, ou null pour le repli sur le texte code en dur.
// Ne leve jamais.
function renderPrizeWinnerEmail(config, values = {}) {
  try {
    if (!isUsablePrizeWinnerEmailConfig(config)) return null;
    const subject = applyPlaceholders(config.subject.trim(), values)
      .replace(/\s+/g, " ")
      .trim();
    const body = applyPlaceholders(normalizeBody(config.body).trim(), values);
    if (!subject || !body) return null;
    return {subject, body};
  } catch (error) {
    console.warn("[prizeWinnerEmail] render failed, default text used", error && error.message);
    return null;
  }
}

// Modele a utiliser pour ce lot : "platform" (remis par ProxiPlay),
// "merchant" (commercant, partenaire ou non renseigne), ou null pour un lot
// du jeu du parrainage (texte code en dur, pas de modele).
function prizeWinnerEmailTemplateKind(prizeData = {}) {
  if (prizeData.prize_type === "referral_game") return null;
  return prizeData.fulfillment_type === "platform" ? "platform" : "merchant";
}

// Email propre au jeu (champ du document jeu, deja lu par le handler : aucune
// lecture en plus). null si le jeu n'en a pas.
const kGameWinnerEmailField = "winner_email";
function gameWinnerEmailConfig(gameData) {
  if (!gameData || typeof gameData !== "object") return null;
  const config = gameData[kGameWinnerEmailField];
  return config && typeof config === "object" ? config : null;
}

// Une lecture Firestore ; null si absent, illisible ou type inconnu (repli).
async function loadPrizeWinnerEmailConfig(firestore, kind) {
  const path = kPrizeWinnerEmailConfigPaths[kind];
  if (!path) return null;
  try {
    const snapshot = await firestore.doc(path).get();
    return snapshot.exists ? snapshot.data() || null : null;
  } catch (error) {
    console.warn("[prizeWinnerEmail] config unreadable, default text used", error && error.message);
    return null;
  }
}

// Donnees fictives de l'email de test (jamais de vrai lot ni de vrai code).
const kPrizeWinnerEmailSampleValues = Object.freeze({
  prenom: "Camille",
  lot: "Un café gourmand offert",
  enseigne: "Boulangerie des Halles",
  code: "TEST-1234",
  lien_boutique: "https://www.proxiplay.fr",
  ville: "Lille",
});

// Callable de l'Admin « M'envoyer un test » : rend le modele saisi (meme
// validation qu'a l'enregistrement) avec des donnees fictives et l'envoie a
// l'email du compte admin appelant (jeton verifie), jamais a une adresse
// fournie par le client. Aucun prize, aucune notification, aucune ecriture.
function createAdminSendPrizeWinnerEmailTestHandler({HttpsError, isTrustedAdmin, getCallerData, sendEmail}) {
  return async (data, context) => {
    if (!context || !context.auth) {
      throw new HttpsError("unauthenticated", "Connexion requise.");
    }
    const callerData = (await getCallerData(context.auth.uid)) || {};
    if (!isTrustedAdmin(context.auth, callerData)) {
      throw new HttpsError("permission-denied", "Réservé à l'administration.");
    }
    const to = typeof context.auth.token?.email === "string" ? context.auth.token.email.trim() : "";
    if (!to) {
      throw new HttpsError("failed-precondition", "Aucun email sur le compte admin connecté.");
    }
    const subject = typeof data?.subject === "string" ? data.subject : "";
    const body = typeof data?.body === "string" ? data.body : "";
    const errors = validatePrizeWinnerEmailTemplate({subject, body});
    if (errors.length > 0) {
      throw new HttpsError("invalid-argument", errors.join(" "));
    }
    const rendered = renderPrizeWinnerEmail({subject, body, enabled: true}, kPrizeWinnerEmailSampleValues);
    if (!rendered) {
      throw new HttpsError("invalid-argument", "Modèle inutilisable.");
    }
    await sendEmail(to, `[TEST] ${rendered.subject}`, rendered.body);
    return {sent: true, to};
  };
}

module.exports = {
  kPrizeWinnerEmailKinds,
  kPrizeWinnerEmailConfigPaths,
  kPrizeWinnerEmailSubjectMax,
  kPrizeWinnerEmailBodyMax,
  kPrizeWinnerEmailPlaceholders,
  kDefaultPrizeWinnerEmailSubject,
  kDefaultPrizeWinnerEmailBody,
  kDefaultPlatformPrizeWinnerEmailBody,
  kDefaultPrizeWinnerEmails,
  kPrizeWinnerEmailSampleValues,
  validatePrizeWinnerEmailTemplate,
  isUsablePrizeWinnerEmailConfig,
  renderPrizeWinnerEmail,
  prizeWinnerEmailTemplateKind,
  kGameWinnerEmailField,
  gameWinnerEmailConfig,
  loadPrizeWinnerEmailConfig,
  createAdminSendPrizeWinnerEmailTestHandler,
};
