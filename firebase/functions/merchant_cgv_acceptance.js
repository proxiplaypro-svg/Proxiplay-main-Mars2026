// Acceptation des CGV commerçant (case « J'accepte les CGV »).
//
// Les CGV en vigueur sont lues dans app_config/merchant_contracts.cgv
// (version, sha256, storage_path, url, effective_date), le document déjà
// utilisé par le parcours de souscription. Il n'est lisible que par le
// serveur : l'app ne le lit jamais directement.
//
// Écrit uniquement par le serveur (SDK Admin) :
// - users/{uid} : cgv_accepted_version, cgv_accepted_at (lus par l'app pour
//   savoir si l'écran CGV doit être affiché) ;
// - merchant_cgv_acceptances/{uid}/history/{version} : trace pour l'admin,
//   avec l'empreinte et l'emplacement du PDF accepté. Aucune règle ne couvre
//   cette collection : refusée par défaut aux clients.
// Aucune adresse IP n'est enregistrée.
//
// L'écran bloquant à la connexion ne s'applique que si
// app_config/merchant_cgv_gate.enabled === true (absent = fermé), lu par
// getMerchantCgvStatus. L'acceptation à l'inscription, elle, est toujours
// enregistrée.
const functions = require('firebase-functions');
const admin = require('firebase-admin');

const kFunctionsRegion = 'us-central1';

// Doivent rester identiques à lib/utils/merchant_cgv.dart (test dédié) pour
// les CGV 2.1 : l'app affiche ce texte, le serveur l'enregistre.
const kMerchantCgvVersion = '2.1';
const kMerchantCgvCheckboxText =
  "J'ai lu et j'accepte les conditions générales de vente PROXIPLAY " +
  '(version 2.1, applicables à compter du 1er décembre 2026).';
const kMerchantCgvUrl = 'https://www.proxiplay.fr/legal-content/sections/CGV.pdf';

const kContractsConfigPath = 'app_config/merchant_contracts';
const kGateConfigPath = 'app_config/merchant_cgv_gate';

const kSources = ['signup', 'login'];
const kUserAgentMaxLength = 300;

// Acceptation renvoyée par l'app après un échec (file d'attente locale) :
// heure de la case cochée sur l'appareil, conservée à titre indicatif
// seulement (horloge non fiable), et numéro d'essai.
const kClientAcceptedAtMaxAgeMs = 30 * 24 * 60 * 60 * 1000;
const kClientAcceptedAtMaxSkewMs = 5 * 60 * 1000;
const kMaxDeliveryAttempt = 100;

// Rôle d'une fiche users/{uid}, lu exactement comme l'app
// (lib/auth/firebase_auth/account_routing.dart, _firstRoleCandidate et
// _normalizeRoleValue ; test de parité dédié) : premier champ non vide dans
// cet ordre, puis alias. Les claims du jeton ne décident pas du rôle dans
// l'app (simples indices de routage) : ils ne sont pas lus ici non plus.
const kRoleFields = ['user_role', 'userRole', 'role', 'user_type', 'accountType'];
const kRoleAliases = {
  joueur: 'joueur', player: 'joueur', participant: 'joueur',
  commercant: 'commercant', merchant: 'commercant', professional: 'commercant', pro: 'commercant',
  admin: 'admin',
};

function resolveDocumentRole(userData) {
  const data = userData || {};
  for (const field of kRoleFields) {
    const value = data[field];
    if (typeof value === 'string' && value.trim()) {
      return kRoleAliases[value.trim().toLowerCase()] || null;
    }
  }
  return null;
}

function readClientAcceptedAt(value, nowMs) {
  if (typeof value !== 'number' || !Number.isFinite(value)) return null;
  if (value > nowMs + kClientAcceptedAtMaxSkewMs) return null;
  if (value < nowMs - kClientAcceptedAtMaxAgeMs) return null;
  return admin.firestore.Timestamp.fromMillis(Math.round(value));
}

function readDeliveryAttempt(value) {
  return Number.isInteger(value) && value >= 1 && value <= kMaxDeliveryAttempt ? value : 1;
}

const kMonths = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin',
  'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
];

function text(value) {
  return typeof value === 'string' ? value.trim() : '';
}

/**
 * CGV en vigueur, validées. Renvoie null si la configuration est absente
 * ou incomplète : aucune acceptation ne peut alors être enregistrée.
 */
function readCgvConfig(contractsData) {
  const cgv = contractsData && typeof contractsData.cgv === 'object' ? contractsData.cgv : null;
  if (!cgv) return null;
  const config = {
    version: text(cgv.version),
    sha256: text(cgv.sha256).toLowerCase(),
    storagePath: text(cgv.storage_path),
    url: text(cgv.url),
    effectiveDate: text(cgv.effective_date),
  };
  if (!config.version) return null;
  if (!/^[0-9a-f]{64}$/.test(config.sha256)) return null;
  if (!config.storagePath) return null;
  if (!/^https:\/\//.test(config.url)) return null;
  if (!/^\d{4}-\d{2}-\d{2}$/.test(config.effectiveDate)) return null;
  return config;
}

/** "2026-12-01" -> "1er décembre 2026". */
function formatEffectiveDate(isoDate) {
  const [year, month, day] = isoDate.split('-').map(Number);
  const dayText = day === 1 ? '1er' : String(day);
  return `${dayText} ${kMonths[month - 1]} ${year}`;
}

/** Texte de la case pour des CGV données (identique à l'app pour la 2.1). */
function checkboxTextFor(config) {
  return "J'ai lu et j'accepte les conditions générales de vente PROXIPLAY " +
    `(version ${config.version}, applicables à compter du ${formatEffectiveDate(config.effectiveDate)}).`;
}

function readUserAgent(rawRequest) {
  const value = rawRequest && rawRequest.headers ? rawRequest.headers['user-agent'] : '';
  return typeof value === 'string' ? value.slice(0, kUserAgentMaxLength) : '';
}

async function readAuthEmail(uid) {
  try {
    const user = await admin.auth().getUser(uid);
    return user.email || '';
  } catch (error) {
    if (error && error.code === 'auth/user-not-found') return '';
    throw error;
  }
}

function configUnavailable() {
  return new functions.https.HttpsError(
    'failed-precondition',
    'CGV en vigueur indisponibles.',
    {reason: 'cgv_config_unavailable'},
  );
}

// Journal serveur (Cloud Logging) : chaque acceptation enregistrée et chaque
// refus, avec l'uid et le motif, sans e-mail ni user-agent. Un
// delivery_attempt > 1 signale une acceptation d'abord perdue à
// l'inscription puis renvoyée par l'app.
async function recordAcceptanceLogged(data, context) {
  const uid = context && context.auth ? context.auth.uid : null;
  const source = data && typeof data.source === 'string' ? data.source : null;
  const deliveryAttempt = readDeliveryAttempt(data && data.attempt);
  try {
    const result = await recordAcceptance(data, context);
    functions.logger.info('MERCHANT_CGV_ACCEPTANCE_RECORDED', {
      uid, version: result.version, source, deliveryAttempt, repaired: result.repaired,
    });
    return result;
  } catch (error) {
    functions.logger.warn('MERCHANT_CGV_ACCEPTANCE_REJECTED', {
      uid,
      source,
      deliveryAttempt,
      code: error && error.code ? error.code : 'internal',
      reason: error && error.details && error.details.reason ? error.details.reason : null,
    });
    throw error;
  }
}

async function recordAcceptance(data, context) {
    if (!context.auth) {
      throw new functions.https.HttpsError('unauthenticated', 'Connexion requise.');
    }
    if (!data || data.accepted !== true) {
      throw new functions.https.HttpsError('invalid-argument', 'Acceptation des CGV requise.');
    }
    if (!kSources.includes(data.source)) {
      throw new functions.https.HttpsError('invalid-argument', 'Origine invalide.');
    }
    const requestedVersion = text(data.version);
    if (!requestedVersion) {
      throw new functions.https.HttpsError('invalid-argument', 'Version des CGV requise.');
    }
    const uid = context.auth.uid;
    const db = admin.firestore();
    const userRef = db.doc(`users/${uid}`);
    const contractsRef = db.doc(kContractsConfigPath);
    const email = await readAuthEmail(uid);
    const userAgent = readUserAgent(context.rawRequest);
    const clientAcceptedAt = readClientAcceptedAt(data.clientAcceptedAtMs, Date.now());
    const deliveryAttempt = readDeliveryAttempt(data.attempt);

    return db.runTransaction(async tx => {
      const [contracts, user] = await Promise.all([tx.get(contractsRef), tx.get(userRef)]);
      const config = readCgvConfig(contracts.exists ? contracts.data() : null);
      if (!config) throw configUnavailable();
      if (requestedVersion !== config.version) {
        // L'app a affiché une autre version que celle en vigueur : rien n'est
        // enregistré, l'app demande une mise à jour.
        throw new functions.https.HttpsError(
          'failed-precondition',
          'Une autre version des CGV est en vigueur.',
          {reason: 'cgv_version_mismatch', currentVersion: config.version},
        );
      }
      const userData = user.exists ? user.data() || {} : null;
      if (!userData || resolveDocumentRole(userData) !== 'commercant') {
        throw new functions.https.HttpsError('permission-denied', 'Réservé aux comptes commerçants.');
      }

      const historyRef = db.doc(`merchant_cgv_acceptances/${uid}/history/${config.version}`);
      const history = await tx.get(historyRef);
      if (history.exists) {
        // Déjà acceptée pour cette version : la trace n'est jamais réécrite
        // (date et origine d'origine conservées). La fiche est réparée si
        // elle a perdu ou ne porte pas cette acceptation.
        const historyData = history.data() || {};
        const repaired = userData.cgv_accepted_version !== config.version || !userData.cgv_accepted_at;
        if (repaired) {
          tx.update(userRef, {
            cgv_accepted_version: config.version,
            cgv_accepted_at: historyData.accepted_at || admin.firestore.FieldValue.serverTimestamp(),
          });
        }
        return {accepted: true, version: config.version, repaired};
      }

      const acceptedAt = admin.firestore.FieldValue.serverTimestamp();
      tx.create(historyRef, {
        uid,
        email,
        cgv_version: config.version,
        cgv_sha256: config.sha256,
        cgv_storage_path: config.storagePath,
        cgv_url: config.url,
        cgv_effective_date: config.effectiveDate,
        checkbox_text: checkboxTextFor(config),
        accepted_at: acceptedAt,
        // Heure de l'appareil quand la case a été cochée, si l'acceptation a
        // été renvoyée plus tard ; indicative, accepted_at fait foi.
        client_accepted_at: clientAcceptedAt,
        delivery_attempt: deliveryAttempt,
        source: data.source,
        user_agent: userAgent,
      });
      tx.update(userRef, {
        cgv_accepted_version: config.version,
        cgv_accepted_at: acceptedAt,
      });
      return {accepted: true, version: config.version, repaired: false};
    });
}

exports.recordMerchantCgvAcceptance = functions
  .region(kFunctionsRegion)
  .https.onCall(recordAcceptanceLogged);

// État de l'écran CGV pour l'app, qui ne peut lire ni l'interrupteur ni la
// configuration des contrats (règles Firestore). L'écran n'est actif que si
// l'interrupteur vaut true ET que des CGV valides sont en vigueur.
exports.getMerchantCgvStatus = functions
  .region(kFunctionsRegion)
  .https.onCall(async (_data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError('unauthenticated', 'Connexion requise.');
    }
    const db = admin.firestore();
    const [gate, contracts] = await Promise.all([
      db.doc(kGateConfigPath).get(),
      db.doc(kContractsConfigPath).get(),
    ]);
    const config = readCgvConfig(contracts.exists ? contracts.data() : null);
    const gateEnabled = gate.exists && (gate.data() || {}).enabled === true && config !== null;
    return {gateEnabled, currentVersion: config ? config.version : ''};
  });

exports._constants = {kMerchantCgvVersion, kMerchantCgvCheckboxText, kMerchantCgvUrl};
exports._testHelpers = {
  readCgvConfig, checkboxTextFor, formatEffectiveDate, resolveDocumentRole, kRoleFields, kRoleAliases,
};
