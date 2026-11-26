// Lot du programme de parrainage commercant : la recompense du parrain,
// modifiable par l'Admin sans changer le reglement. Meme structure que le lot
// d'un jeu (prize_description, prize_value en euros, prize_usage_deadline a
// 23 h 59 min 59 s, heure de Paris, facultative).
//
// Stockage :
//  - app_config/merchant_referral.reward : lot en cours (lecture publique,
//    aucune donnee personnelle) ;
//  - app_config/merchant_referral/reward_versions/{version} : trace immuable
//    (ancien et nouveau lot, auteur, motif), jamais lue par les clients.
//
// Chaque parrainage garde une copie du lot au moment du rattachement
// (rewardSnapshot) : une modification ne touche que les nouveaux parrainages.
// La creation et la remise des bons cadeaux restent manuelles.
//
// Securite : seule adminSetMerchantReferralReward ecrit `reward` ; elle
// n'ecrit jamais `enabled` ni `conditions`, et refuse si `enabled` n'est pas
// deja un booleen (comme adminPublishMerchantReferralConditions).
const admin = require("firebase-admin");
const functions = require("firebase-functions");
const {isTrustedAdmin} = require("./admin_identity");

const kConfigPath = "app_config/merchant_referral";
const kVersionsCollection = "reward_versions";
const kMinPrizeValue = 5;
const kMaxPrizeValue = 200;
const kDescriptionMinLength = 3;
const kDescriptionMaxLength = 300;
const kReasonMinLength = 5;
const kReasonMaxLength = 200;
const kParisTimeZone = "Europe/Paris";
const kDayMs = 24 * 60 * 60 * 1000;

function parisDateParts(date) {
  const parts = Object.fromEntries(new Intl.DateTimeFormat("en-CA", {
    timeZone: kParisTimeZone, year: "numeric", month: "2-digit", day: "2-digit",
    hour: "2-digit", minute: "2-digit", second: "2-digit", hourCycle: "h23",
  }).formatToParts(date).map((part) => [part.type, part.value]));
  return {
    year: Number(parts.year), month: Number(parts.month), day: Number(parts.day),
    hour: Number(parts.hour) % 24, minute: Number(parts.minute), second: Number(parts.second),
  };
}

/** "AAAA-MM-JJ" du jour, a Paris, pour un instant donne. */
function parisDayKey(ms) {
  const p = parisDateParts(new Date(ms));
  return `${p.year}-${String(p.month).padStart(2, "0")}-${String(p.day).padStart(2, "0")}`;
}

/** {year, month, day} d'une date "AAAA-MM-JJ" reelle, sinon null. */
function parseDayKey(value) {
  if (typeof value !== "string") return null;
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value.trim());
  if (!match) return null;
  const [year, month, day] = match.slice(1).map(Number);
  const probe = new Date(Date.UTC(year, month - 1, day));
  if (probe.getUTCFullYear() !== year || probe.getUTCMonth() !== month - 1 || probe.getUTCDate() !== day) {
    return null;
  }
  return {year, month, day};
}

/** Minuit a Paris ce jour-la (meme algorithme que player_birthday_correction). */
function parisMidnightMillis({year, month, day}) {
  for (const offsetHours of [1, 2, 0]) {
    const candidate = Date.UTC(year, month - 1, day) - offsetHours * 3600000;
    const p = parisDateParts(new Date(candidate));
    if (p.year === year && p.month === month && p.day === day && p.hour === 0 && p.minute === 0) {
      return candidate;
    }
  }
  return null;
}

/**
 * 23 h 59 min 59 s, heure de Paris, du jour "AAAA-MM-JJ" : minuit a Paris le
 * lendemain moins une seconde. Independant du fuseau de la machine, juste
 * aux changements d'heure. null si la date n'existe pas.
 */
function parisEndOfDayMillis(dayKey) {
  const parsed = parseDayKey(dayKey);
  if (!parsed) return null;
  const next = new Date(Date.UTC(parsed.year, parsed.month - 1, parsed.day) + kDayMs);
  const midnight = parisMidnightMillis({
    year: next.getUTCFullYear(), month: next.getUTCMonth() + 1, day: next.getUTCDate(),
  });
  return midnight === null ? null : midnight - 1000;
}

function timestampMillis(value) {
  if (!value) return NaN;
  if (typeof value.toMillis === "function") return value.toMillis();
  if (value instanceof Date) return value.getTime();
  return NaN;
}

function cleanText(value) {
  return String(value ?? "").replace(/\r\n?/g, "\n").trim();
}

/** Valeur en euros, 2 decimales au plus. */
function isEuroAmount(value) {
  return typeof value === "number" && Number.isFinite(value) &&
    Math.abs(Math.round(value * 100) - value * 100) < 1e-6;
}

function rewardAmountCents(prizeValue) {
  return Math.round(Number(prizeValue) * 100);
}

/**
 * Valide une saisie Admin. prize_usage_deadline : "AAAA-MM-JJ" (jour choisi,
 * a Paris), ou vide/null pour aucune date limite. Le jour ne peut pas etre
 * anterieur a aujourd'hui (Paris).
 */
function validateRewardInput(input, nowMs = Date.now()) {
  const errors = [];
  const description = cleanText(input?.prize_description);
  if (description.length < kDescriptionMinLength || description.length > kDescriptionMaxLength) {
    errors.push(`Description du lot obligatoire, de ${kDescriptionMinLength} a ${kDescriptionMaxLength} caracteres.`);
  }
  if (/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/.test(description) || /<\s*\/?\s*[a-z][^>]*>/i.test(description)) {
    errors.push("Description : texte simple seulement.");
  }
  const value = input?.prize_value;
  if (!isEuroAmount(value) || value < kMinPrizeValue || value > kMaxPrizeValue) {
    errors.push(`Valeur du lot en euros, de ${kMinPrizeValue} a ${kMaxPrizeValue}, 2 decimales au plus.`);
  }
  const rawDeadline = input?.prize_usage_deadline;
  let deadlineMs = null;
  if (rawDeadline !== undefined && rawDeadline !== null && rawDeadline !== "") {
    deadlineMs = parisEndOfDayMillis(rawDeadline);
    if (deadlineMs === null) {
      errors.push("Date limite invalide (format AAAA-MM-JJ).");
    } else if (String(rawDeadline).trim() < parisDayKey(nowMs)) {
      errors.push("La date limite d'utilisation ne peut pas etre passee.");
    }
  }
  return {errors, description, value, deadlineMs};
}

/**
 * Etat du lot en cours dans la configuration : "valid" seulement s'il existe,
 * est complet et que sa date limite (si presente) n'est pas depassee.
 */
function readCurrentReward(configData, nowMs = Date.now()) {
  const reward = configData?.reward;
  if (!reward || typeof reward !== "object") return {status: "missing", reward: null};
  const description = cleanText(reward.prize_description);
  if (!description || !isEuroAmount(reward.prize_value) || reward.prize_value <= 0) {
    return {status: "invalid", reward: null};
  }
  if (reward.prize_usage_deadline != null) {
    const deadline = timestampMillis(reward.prize_usage_deadline);
    if (!Number.isFinite(deadline)) return {status: "invalid", reward: null};
    if (deadline < nowMs) return {status: "expired", reward};
  }
  return {status: "valid", reward};
}

/** Copie du lot enregistree dans un parrainage au rattachement. */
function rewardSnapshot(reward) {
  return {
    prize_description: cleanText(reward.prize_description),
    prize_value: reward.prize_value,
    ...(reward.prize_usage_deadline ? {prize_usage_deadline: reward.prize_usage_deadline} : {}),
    version: Number.isInteger(reward.version) ? reward.version : null,
  };
}

/** Champs du lot a ecrire dans un nouveau parrainage. */
function referralRewardFields(reward) {
  return {reward: rewardSnapshot(reward), reward_amount_cents: rewardAmountCents(reward.prize_value)};
}

/**
 * Enregistre (ou simule) un nouveau lot. Transaction : trace creee avec
 * create() (jamais reecrite), puis seul le champ `reward` de la configuration
 * est mis a jour.
 */
async function setMerchantReferralReward(db, {input, reason, expectedVersion, setBy, dryRun = false, nowMs = Date.now()}) {
  const checked = validateRewardInput(input, nowMs);
  const cleanReason = cleanText(reason).replace(/\s+/g, " ");
  if (cleanReason.length < kReasonMinLength || cleanReason.length > kReasonMaxLength) {
    checked.errors.push(`Motif obligatoire (${kReasonMinLength} a ${kReasonMaxLength} caracteres).`);
  }
  if (!Number.isInteger(expectedVersion) || expectedVersion < 0) {
    checked.errors.push("Version attendue invalide.");
  }
  if (checked.errors.length) return {status: "invalid", errors: checked.errors};

  const configRef = db.doc(kConfigPath);
  return db.runTransaction(async (tx) => {
    const configSnap = await tx.get(configRef);
    const data = configSnap.exists ? configSnap.data() : null;
    if (!data || typeof data.enabled !== "boolean") return {status: "config_missing_enabled"};
    const previous = data.reward && typeof data.reward === "object" ? data.reward : null;
    const currentVersion = Number.isInteger(previous?.version) ? previous.version : 0;
    if (currentVersion !== expectedVersion) return {status: "version_conflict", currentVersion};
    const version = currentVersion + 1;
    const deadline = checked.deadlineMs === null ? null :
      admin.firestore.Timestamp.fromMillis(checked.deadlineMs);
    const preview = {
      prize_description: checked.description,
      prize_value: checked.value,
      prize_usage_deadline: deadline,
    };
    if (dryRun) return {status: "preview", version, reward: preview};
    const now = admin.firestore.FieldValue.serverTimestamp();
    const reward = {
      prize_description: checked.description,
      prize_value: checked.value,
      ...(deadline ? {prize_usage_deadline: deadline} : {}),
      version,
      effective_at: now,
      updated_at: now,
    };
    tx.create(configRef.collection(kVersionsCollection).doc(String(version)), {
      ...reward,
      previous,
      set_by: setBy,
      reason: cleanReason,
    });
    tx.update(configRef, {reward});
    return {status: "saved", version};
  });
}

async function adminSetMerchantReferralRewardHandler(data, context = {}) {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Connexion requise.");
  }
  const db = admin.firestore();
  const callerSnap = await db.collection("users").doc(context.auth.uid).get();
  if (!isTrustedAdmin(context.auth, callerSnap.data() || {})) {
    throw new functions.https.HttpsError("permission-denied", "Reserve a l'administration.");
  }
  const result = await setMerchantReferralReward(db, {
    input: {
      prize_description: data?.prize_description,
      prize_value: data?.prize_value,
      prize_usage_deadline: data?.prize_usage_deadline,
    },
    reason: data?.reason,
    expectedVersion: data?.expectedVersion,
    setBy: `users/${context.auth.uid}`,
    dryRun: data?.dryRun === true,
  });
  if (result.status === "invalid") {
    throw new functions.https.HttpsError("invalid-argument", result.errors.join(" "), {errors: result.errors});
  }
  if (result.status === "config_missing_enabled") {
    throw new functions.https.HttpsError("failed-precondition",
      "Le document app_config/merchant_referral doit d'abord avoir un champ enabled.");
  }
  if (result.status === "version_conflict") {
    throw new functions.https.HttpsError("aborted",
      "Le lot a ete modifie entre-temps. Rechargez avant d'enregistrer.",
      {currentVersion: result.currentVersion});
  }
  if (result.status === "preview" && result.reward.prize_usage_deadline) {
    // Instant serialise en millisecondes pour l'aperçu de l'Admin.
    return {...result, reward: {...result.reward,
      prize_usage_deadline: result.reward.prize_usage_deadline.toMillis()}};
  }
  return result;
}

const adminSetMerchantReferralReward = functions
  .region("us-central1")
  .runWith({timeoutSeconds: 30, memory: "256MB"})
  .https.onCall(adminSetMerchantReferralRewardHandler);

module.exports = {
  adminSetMerchantReferralReward,
  adminSetMerchantReferralRewardHandler,
  kMaxPrizeValue,
  kMinPrizeValue,
  parisDayKey,
  parisEndOfDayMillis,
  readCurrentReward,
  referralRewardFields,
  rewardAmountCents,
  rewardSnapshot,
  setMerchantReferralReward,
  validateRewardInput,
};
