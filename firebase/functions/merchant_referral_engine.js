// Parrainage commercant (le lot en cours, un bon cadeau pour le parrain,
// jamais en especes : merchant_referral_reward.js).
// Programme distinct du parrainage joueur existant (share_promo) : code,
// recompense et regles anti-fraude propres. La cle d'unicite d'une prime
// est le COMPTE commercant parraine (doc id = merchantUserId sous
// merchant_referrals), coherente avec la decision "un paiement par
// commercant" : impossible structurellement qu'un meme commercant genere
// deux primes, quel que soit le nombre d'enseignes qu'il possede.
//
// La recompense n'est JAMAIS acquise avant confirmation serveur du premier
// paiement Stripe (invoice.paid, billing_reason=subscription_create) --
// jamais a la saisie du code, la creation du compte ou du Checkout.

const functions = require("firebase-functions");
const admin = require("firebase-admin");
const {isTrustedAdmin} = require("./admin_identity");
const {readCurrentReward, rewardAmountCents} = require("./merchant_referral_reward");

const kFunctionsRegion = "us-central1";
const kMerchantReferralsCollection = "merchant_referrals";
const kMerchantReferralCodesCollection = "merchant_referral_codes";
// Plus de montant fixe : le lot (description, valeur en euros, date limite)
// est copie dans chaque parrainage au rattachement (reward). Les montants
// historises dans les parrainages deja payes ne sont jamais modifies.
const kCodeAlphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; // sans 0/O/1/I ambigus
const kCodeLength = 8;

function randomCode() {
  let code = "";
  for (let i = 0; i < kCodeLength; i++) {
    code += kCodeAlphabet[Math.floor(Math.random() * kCodeAlphabet.length)];
  }
  return code;
}

async function assertCallerIsAdmin(db, context) {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Connexion requise.");
  }
  const callerSnap = await db.collection("users").doc(context.auth.uid).get();
  if (!isTrustedAdmin(context.auth, callerSnap.data() || {})) {
    throw new functions.https.HttpsError("permission-denied", "Reserve a l'administration.");
  }
}

/**
 * Callable : un joueur signe obtient son code de parrainage commercant,
 * en creant un seul si aucun n'existe deja (idempotent, jamais deux codes
 * pour le meme parrain).
 */
async function generateMerchantReferralCodeHandler(data, context) {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Connexion requise.");
  }
  const db = admin.firestore();
  const config = await db.doc("app_config/merchant_referral").get();
  if (config.data()?.enabled !== true) {
    throw new functions.https.HttpsError("failed-precondition", "Le programme de parrainage est temporairement indisponible.");
  }
  // Aucun code sans lot en cours valide (existant, date limite non depassee).
  if (readCurrentReward(config.data()).status !== "valid") {
    throw new functions.https.HttpsError("failed-precondition",
      "Le programme de parrainage est temporairement indisponible.", {reason: "reward_unavailable"});
  }
  const inviterRef = db.doc(`users/${context.auth.uid}`);
  const existing = await db.collection(kMerchantReferralCodesCollection)
    .where("inviter_user_id", "==", inviterRef).limit(1).get();
  if (!existing.empty) {
    return {code: existing.docs[0].id};
  }
  for (let attempt = 0; attempt < 5; attempt++) {
    const code = randomCode();
    const codeRef = db.collection(kMerchantReferralCodesCollection).doc(code);
    try {
      await codeRef.create({
        inviter_user_id: inviterRef,
        created_at: admin.firestore.FieldValue.serverTimestamp(),
      });
      return {code};
    } catch (err) {
      if (err.code !== 6 && err.code !== "already-exists") throw err; // collision : on retente
    }
  }
  throw new functions.https.HttpsError("internal", "Impossible de generer un code, reessayez.");
}

/**
 * Appele par le webhook Stripe au premier paiement confirme d'une enseigne
 * (jamais au renouvellement). Idempotent : ne transitionne que depuis
 * 'linked' -- un replay d'evenement ou un appel apres rejet/annulation est
 * un no-op silencieux, jamais une double eligibilite.
 */
async function markReferralEligibleOnFirstPayment(db, {merchantUserId, subscriptionAmountHtCents, stripeSubscriptionId}) {
  const referralRef = db.collection(kMerchantReferralsCollection).doc(merchantUserId);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(referralRef);
    if (!snap.exists) return; // pas de parrainage sur cette enseigne : rien a faire
    if (snap.data().status !== "linked") return; // deja traite, rejete ou annule : jamais rejoue
    tx.update(referralRef, {
      status: "eligible",
      first_payment_confirmed_at: admin.firestore.FieldValue.serverTimestamp(),
      eligible_at: admin.firestore.FieldValue.serverTimestamp(),
      subscription_amount_ht_cents: subscriptionAmountHtCents,
      stripe_subscription_id: stripeSubscriptionId,
      updated_at: admin.firestore.FieldValue.serverTimestamp(),
    });
  });
}

/**
 * Appele par le webhook sur annulation d'abonnement / remboursement /
 * litige. Ne bloque que les primes pas encore payees (jamais de
 * recuperation automatique d'argent deja verse -- cf. section 9).
 */
async function cancelReferralIfNotYetPaid(db, merchantUserId, reason) {
  const referralRef = db.collection(kMerchantReferralsCollection).doc(merchantUserId);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(referralRef);
    if (!snap.exists) return;
    const status = snap.data().status;
    if (status === "approved" || status === "paid") {
      console.warn("[MERCHANT_REFERRAL] evenement d'annulation recu pour une prime deja " +
        `${status} (merchantUserId=${merchantUserId}, reason=${reason}) -- aucune recuperation automatique.`);
      return;
    }
    if (status !== "linked" && status !== "eligible") return; // deja rejete/annule : no-op
    tx.update(referralRef, {
      status: "cancelled",
      cancelled_reason: reason,
      updated_at: admin.firestore.FieldValue.serverTimestamp(),
    });
  });
}

/**
 * Confirmation MANUELLE du premier abonnement paye, tant que Stripe n'est
 * pas operationnel : meme transition que le webhook (linked -> eligible),
 * tracee (reference du reglement ou de la facture, date du paiement,
 * administrateur). Ne transitionne que depuis 'linked' : un second passage,
 * manuel ou par le webhook, est toujours refuse ou sans effet.
 */
async function adminConfirmMerchantFirstPaymentHandler(data, context) {
  const db = admin.firestore();
  await assertCallerIsAdmin(db, context);
  const merchantUserId = typeof data?.merchantUserId === "string" ? data.merchantUserId.trim() : "";
  const paymentReference = typeof data?.paymentReference === "string" ? data.paymentReference.trim() : "";
  const paidAtMs = Date.parse(typeof data?.paidAt === "string" ? data.paidAt : "");
  if (!merchantUserId || !paymentReference || paymentReference.length > 200 ||
      !Number.isFinite(paidAtMs) || paidAtMs > Date.now()) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "merchantUserId, paymentReference et paidAt (date passee) sont requis.",
    );
  }
  const referralRef = db.collection(kMerchantReferralsCollection).doc(merchantUserId);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(referralRef);
    if (!snap.exists) throw new functions.https.HttpsError("not-found", "Parrainage introuvable.");
    if (snap.data().status !== "linked") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        `Le premier paiement ne peut etre confirme qu'une fois (statut actuel: ${snap.data().status}).`,
      );
    }
    const paidAt = admin.firestore.Timestamp.fromMillis(paidAtMs);
    tx.update(referralRef, {
      status: "eligible",
      first_payment_confirmed_at: paidAt,
      eligible_at: admin.firestore.FieldValue.serverTimestamp(),
      payment_confirmation: {
        method: "manual",
        reference: paymentReference,
        paid_at: paidAt,
        confirmed_by: context.auth.uid,
        confirmed_at: admin.firestore.FieldValue.serverTimestamp(),
      },
      updated_at: admin.firestore.FieldValue.serverTimestamp(),
    });
  });
  return {status: "eligible"};
}

async function adminApproveMerchantReferralHandler(data, context) {
  const db = admin.firestore();
  await assertCallerIsAdmin(db, context);
  const merchantUserId = typeof data?.merchantUserId === "string" ? data.merchantUserId.trim() : "";
  if (!merchantUserId) throw new functions.https.HttpsError("invalid-argument", "merchantUserId requis.");
  const referralRef = db.collection(kMerchantReferralsCollection).doc(merchantUserId);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(referralRef);
    if (!snap.exists) throw new functions.https.HttpsError("not-found", "Parrainage introuvable.");
    if (snap.data().status !== "eligible") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        `Ce parrainage n'est pas eligible (statut actuel: ${snap.data().status}).`,
      );
    }
    // Lot : la copie faite au rattachement, ou, pour un parrainage cree avant
    // les lots, le montant historise. Sans l'un ni l'autre, rien a approuver.
    const copy = snap.data().reward;
    if (!copy && !Number.isInteger(snap.data().reward_amount_cents)) {
      throw new functions.https.HttpsError("failed-precondition",
        "Lot non defini pour ce parrainage.", {reason: "reward_missing"});
    }
    // Date limite de la copie depassee : jamais un refus (l'Admin a confirme
    // apres avertissement), seulement tracee dans la decision.
    const deadlineMs = copy?.prize_usage_deadline?.toMillis?.();
    const deadlinePassed = Number.isFinite(deadlineMs) && deadlineMs < Date.now();
    tx.update(referralRef, {
      status: "approved",
      admin_decision: {
        decided_by: context.auth.uid,
        decided_at: admin.firestore.FieldValue.serverTimestamp(),
        action: "approved",
        ...(deadlinePassed ? {reward_deadline_passed: true} : {}),
      },
      updated_at: admin.firestore.FieldValue.serverTimestamp(),
    });
  });
  return {status: "approved"};
}

async function adminRejectMerchantReferralHandler(data, context) {
  const db = admin.firestore();
  await assertCallerIsAdmin(db, context);
  const merchantUserId = typeof data?.merchantUserId === "string" ? data.merchantUserId.trim() : "";
  const reason = typeof data?.reason === "string" ? data.reason.trim() : "";
  if (!merchantUserId || !reason) {
    throw new functions.https.HttpsError("invalid-argument", "merchantUserId et reason sont requis.");
  }
  const referralRef = db.collection(kMerchantReferralsCollection).doc(merchantUserId);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(referralRef);
    if (!snap.exists) throw new functions.https.HttpsError("not-found", "Parrainage introuvable.");
    if (!["linked", "eligible", "approved"].includes(snap.data().status)) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        `Ce parrainage ne peut plus etre rejete (statut actuel: ${snap.data().status}).`,
      );
    }
    tx.update(referralRef, {
      status: "rejected",
      rejected_reason: reason,
      admin_decision: {
        decided_by: context.auth.uid,
        decided_at: admin.firestore.FieldValue.serverTimestamp(),
        action: "rejected",
      },
      updated_at: admin.firestore.FieldValue.serverTimestamp(),
    });
  });
  return {status: "rejected"};
}

async function adminMarkMerchantReferralPaidHandler(data, context) {
  const db = admin.firestore();
  await assertCallerIsAdmin(db, context);
  const merchantUserId = typeof data?.merchantUserId === "string" ? data.merchantUserId.trim() : "";
  const paidReference = typeof data?.paidReference === "string" ? data.paidReference.trim() : "";
  if (!merchantUserId || !paidReference) {
    throw new functions.https.HttpsError("invalid-argument", "merchantUserId et paidReference sont requis.");
  }
  const referralRef = db.collection(kMerchantReferralsCollection).doc(merchantUserId);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(referralRef);
    if (!snap.exists) throw new functions.https.HttpsError("not-found", "Parrainage introuvable.");
    if (snap.data().status !== "approved") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        `Ce parrainage doit etre approuve avant paiement (statut actuel: ${snap.data().status}).`,
      );
    }
    // Montant historise : jamais une constante. Calcule depuis la copie du lot
    // s'il manque ; un parrainage sans lot ni montant n'est jamais verse.
    const copy = snap.data().reward;
    const amountCents = Number.isInteger(snap.data().reward_amount_cents) ?
      snap.data().reward_amount_cents :
      (copy && Number.isFinite(copy.prize_value) ? rewardAmountCents(copy.prize_value) : null);
    if (amountCents === null) {
      throw new functions.https.HttpsError("failed-precondition",
        "Lot non defini pour ce parrainage.", {reason: "reward_missing"});
    }
    tx.update(referralRef, {
      status: "paid",
      paid_at: admin.firestore.FieldValue.serverTimestamp(),
      paid_reference: paidReference,
      reward_amount_cents: amountCents,
      updated_at: admin.firestore.FieldValue.serverTimestamp(),
    });
  });
  return {status: "paid"};
}

/**
 * Fixe (ou retire) un tarif negocie pour un commercant multi-enseignes.
 * Reserve a l'Admin : un commercant ou un joueur ne peut jamais choisir ou
 * modifier ce montant lui-meme (regles Firestore : write toujours false
 * sur merchant_custom_offers). amountHtCents=null retire le tarif negocie
 * (le commercant retombe sur le catalogue standard au prochain Checkout).
 */
async function adminSetMerchantCustomOfferHandler(data, context) {
  const db = admin.firestore();
  await assertCallerIsAdmin(db, context);
  const merchantUserId = typeof data?.merchantUserId === "string" ? data.merchantUserId.trim() : "";
  if (!merchantUserId) {
    throw new functions.https.HttpsError("invalid-argument", "merchantUserId requis.");
  }
  const customOfferRef = db.collection("merchant_custom_offers").doc(merchantUserId);
  if (data?.amountHtCents === null) {
    await customOfferRef.delete();
    return {status: "removed"};
  }
  const amountHtCents = Number(data?.amountHtCents);
  const label = typeof data?.label === "string" ? data.label.trim() : "";
  if (!Number.isInteger(amountHtCents) || amountHtCents <= 0) {
    throw new functions.https.HttpsError("invalid-argument", "amountHtCents doit etre un entier positif (centimes).");
  }
  await customOfferRef.set({
    merchant_user_id: db.doc(`users/${merchantUserId}`),
    amount_ht_cents: amountHtCents,
    label: label || "Abonnement ProxiPlay (tarif negocie)",
    created_by: context.auth.uid,
    created_at: admin.firestore.FieldValue.serverTimestamp(),
    updated_at: admin.firestore.FieldValue.serverTimestamp(),
  }, {merge: true});
  return {status: "set"};
}

/**
 * Callable Admin : activation manuelle des droits payants d'un commercant
 * (paiement hors Stripe, geste commercial, compte historique). Ecrite dans
 * merchant_subscriptions.manual_access, champ que le webhook Stripe n'ecrit
 * et n'efface jamais. enabled=false la retire (tracee, jamais supprimee).
 */
async function adminSetMerchantManualAccessHandler(data, context) {
  const db = admin.firestore();
  await assertCallerIsAdmin(db, context);
  const merchantUserId = typeof data?.merchantUserId === "string" ? data.merchantUserId.trim() : "";
  const reason = typeof data?.reason === "string" ? data.reason.trim() : "";
  if (!merchantUserId || typeof data?.enabled !== "boolean" || !reason || reason.length > 200) {
    throw new functions.https.HttpsError("invalid-argument", "merchantUserId, enabled et reason (200 car. max) sont requis.");
  }
  let until = null;
  if (data.enabled && data.until) {
    const untilMs = Date.parse(String(data.until));
    if (!Number.isFinite(untilMs) || untilMs <= Date.now()) {
      throw new functions.https.HttpsError("invalid-argument", "until doit etre une date future.");
    }
    until = admin.firestore.Timestamp.fromMillis(untilMs);
  }
  const userSnap = await db.collection("users").doc(merchantUserId).get();
  if (!userSnap.exists) throw new functions.https.HttpsError("not-found", "Compte introuvable.");
  await db.collection("merchant_subscriptions").doc(merchantUserId).set({
    merchant_user_id: db.doc(`users/${merchantUserId}`),
    manual_access: {
      enabled: data.enabled,
      reason,
      until,
      set_by: context.auth.uid,
      set_at: admin.firestore.FieldValue.serverTimestamp(),
    },
    updated_at: admin.firestore.FieldValue.serverTimestamp(),
  }, {merge: true});
  return {status: data.enabled ? "enabled" : "disabled"};
}

exports.adminSetMerchantManualAccess = functions
  .region(kFunctionsRegion)
  .runWith({timeoutSeconds: 15, memory: "128MB"})
  .https.onCall(adminSetMerchantManualAccessHandler);
exports.adminSetMerchantManualAccessHandler = adminSetMerchantManualAccessHandler;

exports.generateMerchantReferralCode = functions
  .region(kFunctionsRegion)
  .runWith({timeoutSeconds: 30, memory: "256MB"})
  .https.onCall(generateMerchantReferralCodeHandler);

exports.adminConfirmMerchantFirstPayment = functions
  .region(kFunctionsRegion)
  .runWith({timeoutSeconds: 30, memory: "256MB"})
  .https.onCall(adminConfirmMerchantFirstPaymentHandler);

exports.adminApproveMerchantReferral = functions
  .region(kFunctionsRegion)
  .runWith({timeoutSeconds: 30, memory: "256MB"})
  .https.onCall(adminApproveMerchantReferralHandler);

exports.adminRejectMerchantReferral = functions
  .region(kFunctionsRegion)
  .runWith({timeoutSeconds: 30, memory: "256MB"})
  .https.onCall(adminRejectMerchantReferralHandler);

exports.adminMarkMerchantReferralPaid = functions
  .region(kFunctionsRegion)
  .runWith({timeoutSeconds: 30, memory: "256MB"})
  .https.onCall(adminMarkMerchantReferralPaidHandler);

exports.adminSetMerchantCustomOffer = functions
  .region(kFunctionsRegion)
  .runWith({timeoutSeconds: 30, memory: "256MB"})
  .https.onCall(adminSetMerchantCustomOfferHandler);

// Exposes pour le webhook et les tests directs (hors onCall).
exports.markReferralEligibleOnFirstPayment = markReferralEligibleOnFirstPayment;
exports.cancelReferralIfNotYetPaid = cancelReferralIfNotYetPaid;
exports.generateMerchantReferralCodeHandler = generateMerchantReferralCodeHandler;
exports.adminConfirmMerchantFirstPaymentHandler = adminConfirmMerchantFirstPaymentHandler;
exports.adminApproveMerchantReferralHandler = adminApproveMerchantReferralHandler;
exports.adminRejectMerchantReferralHandler = adminRejectMerchantReferralHandler;
exports.adminMarkMerchantReferralPaidHandler = adminMarkMerchantReferralPaidHandler;
exports.adminSetMerchantCustomOfferHandler = adminSetMerchantCustomOfferHandler;
