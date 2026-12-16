#!/usr/bin/env node
// Vérification avant le déploiement de la 1.1.5 (checklist, points 16 et 17).
//
// LECTURE SEULE : le script n'envoie que des requêtes GET. Il ne déploie
// rien, n'écrit rien dans Firestore ni dans les règles, ne modifie aucune
// fonction. Il écrit seulement, sur votre ordinateur, une copie des règles
// en ligne pour les comparer avec celles du dépôt.
//
// Ce qu'il vérifie :
//   1. Functions : celles que `firebase deploy --only functions` proposerait
//      de SUPPRIMER (en ligne mais absentes du code) et celles qu'il créerait.
//   2. app_config/merchant_contracts.cgv : complet et en version 2.1.
//   3. app_config/merchant_cgv_gate : doit rester fermé avant le déploiement.
//   4. merchant_custom_offers : commerçants ayant un ancien tarif négocié.
//   5. Règles Firestore et Storage en ligne comparées au dépôt.
//
// Utilisation, depuis firebase/functions (dépendances installées) :
//   gcloud auth application-default login
//   node scripts/preflight_deploy_1_1_5.js [--project proxi-play-odzp2e] [--out <dossier>]
// ou, avec une clé de compte de service :
//   GOOGLE_APPLICATION_CREDENTIALS=<clé.json> node scripts/preflight_deploy_1_1_5.js
//
// Code de sortie : 0 rien de bloquant, 1 au moins un STOP, 2 erreur.

"use strict";

const fs = require("fs");
const os = require("os");
const path = require("path");

const kFunctionsDir = path.resolve(__dirname, "..");
const kRepoRoot = path.resolve(kFunctionsDir, "..", "..");
const kExpectedCgvVersion = "2.1";
// Suppression voulue : tarifs négocies retirés (phase0 lot 0.10, CGV V2.1).
const kExpectedDeletions = new Set(["adminSetMerchantCustomOffer"]);
// Suppression possible mais à décider (lot du parrainage, branche de la PR #2).
const kDecisionDeletions = new Set(["adminSetMerchantReferralReward"]);

// ---------------------------------------------------------------- outils purs

/** Noms des fonctions exportées, comme le CLI Firebase les déploie (groupes joints par "-"). */
function exportedFunctionNames(moduleExports, prefix = "") {
  const names = [];
  for (const [key, value] of Object.entries(moduleExports || {})) {
    if (key.startsWith("_")) continue;
    const name = prefix ? `${prefix}-${key}` : key;
    if (value && (typeof value === "function" || typeof value === "object") &&
        (value.__endpoint || value.__trigger)) {
      names.push(name);
    } else if (value && typeof value === "object" && !Array.isArray(value)) {
      names.push(...exportedFunctionNames(value, name));
    }
  }
  return names.sort();
}

/** "projects/p/locations/us-central1/functions/foo" -> {name, region}. */
function parseDeployedFunction(resource) {
  const match = /^projects\/[^/]+\/locations\/([^/]+)\/functions\/(.+)$/.exec(resource.name || "");
  if (!match) return null;
  return {name: match[2], region: match[1], generation: resource.environment || "?"};
}

function compareFunctions(deployed, localNames) {
  const local = new Set(localNames);
  const deployedNames = new Set(deployed.map((f) => f.name));
  const deletions = deployed.filter((f) => !local.has(f.name)).sort((a, b) => a.name.localeCompare(b.name));
  return {
    expected: deletions.filter((f) => kExpectedDeletions.has(f.name)),
    decision: deletions.filter((f) => kDecisionDeletions.has(f.name)),
    unexpected: deletions.filter((f) => !kExpectedDeletions.has(f.name) && !kDecisionDeletions.has(f.name)),
    creations: localNames.filter((n) => !deployedNames.has(n)),
  };
}

/** Valeur Firestore REST -> valeur JS. */
function parseValue(value) {
  if (!value || typeof value !== "object") return null;
  if ("stringValue" in value) return value.stringValue;
  if ("integerValue" in value) return Number(value.integerValue);
  if ("doubleValue" in value) return Number(value.doubleValue);
  if ("booleanValue" in value) return value.booleanValue;
  if ("timestampValue" in value) return value.timestampValue;
  if ("nullValue" in value) return null;
  if ("mapValue" in value) return parseFields(value.mapValue.fields);
  if ("arrayValue" in value) return (value.arrayValue.values || []).map(parseValue);
  return null;
}

function parseFields(fields) {
  return Object.fromEntries(Object.entries(fields || {}).map(([k, v]) => [k, parseValue(v)]));
}

/** Lignes non vides présentes d'un seul côté (espaces de fin et CRLF ignorés). */
function linesOnlyIn(a, b) {
  const norm = (s) => s.replace(/\r\n/g, "\n").split("\n").map((l) => l.trimEnd());
  const bSet = new Set(norm(b).map((l) => l.trim()));
  return norm(a)
    .map((line, i) => ({line: i + 1, text: line}))
    .filter(({text}) => text.trim() && !bSet.has(text.trim()));
}

// ------------------------------------------------------------------- lectures

function makeClient({fetchImpl, token, projectId}) {
  return async function get(url) {
    const response = await fetchImpl(url, {
      method: "GET",
      headers: {"Authorization": `Bearer ${token}`, "x-goog-user-project": projectId},
    });
    if (response.status === 404) return null;
    const text = await response.text();
    if (!response.ok) {
      throw new Error(`GET ${url.split("?")[0]} : HTTP ${response.status} ${text.slice(0, 300)}`);
    }
    return text ? JSON.parse(text) : {};
  };
}

async function listDeployedFunctions(get, projectId) {
  const result = [];
  let pageToken = "";
  do {
    const url = `https://cloudfunctions.googleapis.com/v2/projects/${projectId}/locations/-/functions` +
      `?pageSize=1000${pageToken ? `&pageToken=${encodeURIComponent(pageToken)}` : ""}`;
    const page = await get(url) || {};
    for (const fn of page.functions || []) {
      const parsed = parseDeployedFunction(fn);
      if (parsed) result.push(parsed);
    }
    if ((page.unreachable || []).length) {
      throw new Error(`Régions illisibles : ${page.unreachable.join(", ")} (liste incomplète, ne pas se fier au résultat)`);
    }
    pageToken = page.nextPageToken || "";
  } while (pageToken);
  return result;
}

function firestoreBase(projectId) {
  return `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents`;
}

async function readDocument(get, projectId, docPath) {
  const doc = await get(`${firestoreBase(projectId)}/${docPath}`);
  return doc ? parseFields(doc.fields) : null;
}

async function listCollection(get, projectId, collection) {
  const docs = [];
  let pageToken = "";
  do {
    const url = `${firestoreBase(projectId)}/${collection}?pageSize=300` +
      `${pageToken ? `&pageToken=${encodeURIComponent(pageToken)}` : ""}`;
    const page = await get(url) || {};
    for (const doc of page.documents || []) {
      docs.push({id: doc.name.split("/").pop(), data: parseFields(doc.fields)});
    }
    pageToken = page.nextPageToken || "";
  } while (pageToken);
  return docs;
}

async function readReleasedRules(get, projectId, releaseId) {
  const release = await get(`https://firebaserules.googleapis.com/v1/projects/${projectId}/releases/${releaseId}`);
  if (!release || !release.rulesetName) return null;
  const ruleset = await get(`https://firebaserules.googleapis.com/v1/${release.rulesetName}`);
  const files = ruleset?.source?.files || [];
  return {rulesetName: release.rulesetName, updateTime: release.updateTime || null,
    content: files.map((f) => f.content || "").join("\n")};
}

async function findStorageReleases(get, projectId) {
  const page = await get(`https://firebaserules.googleapis.com/v1/projects/${projectId}/releases?pageSize=100`) || {};
  return (page.releases || [])
    .map((r) => r.name.split("/releases/")[1])
    .filter((id) => id && id.startsWith("firebase.storage/"));
}

// ------------------------------------------------------------------ rapport

function createReport(log) {
  const counts = {OK: 0, ATTENTION: 0, STOP: 0};
  return {
    counts,
    line(level, message) {
      counts[level] += 1;
      log(`${level.padEnd(9)} ${message}`);
    },
    info(message) {
      log(`          ${message}`);
    },
    title(message) {
      log(`\n== ${message}`);
    },
  };
}

async function run({get, projectId, localFunctionNames, readCgvConfig, localRules, outDir, log}) {
  const report = createReport(log);
  log(`Projet : ${projectId} (lecture seule)`);

  // 1. Functions
  report.title("1. Functions : ce que `firebase deploy --only functions` changerait");
  const deployed = await listDeployedFunctions(get, projectId);
  const diff = compareFunctions(deployed, localFunctionNames);
  report.info(`${deployed.length} fonctions en ligne, ${localFunctionNames.length} dans le code de la 1.1.5.`);
  const fmt = (f) => `${f.name} (${f.region}, ${f.generation})`;
  for (const f of diff.expected) report.line("ATTENTION", `suppression attendue : ${fmt(f)}`);
  for (const f of diff.decision) {
    report.line("STOP", `suppression à décider : ${fmt(f)} (lot du parrainage, branche de la PR #2)`);
  }
  for (const f of diff.unexpected) report.line("STOP", `suppression NON prévue : ${fmt(f)}`);
  if (!diff.expected.length && !diff.decision.length && !diff.unexpected.length) {
    report.line("OK", "aucune fonction ne serait supprimée");
  } else if (!diff.decision.length && !diff.unexpected.length) {
    report.line("OK", "aucune suppression non prévue");
  }
  report.info(`${diff.creations.length} fonction(s) seraient créées : ${diff.creations.join(", ") || "aucune"}`);

  // 2. Configuration des CGV
  report.title("2. app_config/merchant_contracts.cgv");
  const contracts = await readDocument(get, projectId, "app_config/merchant_contracts");
  const cgv = readCgvConfig(contracts);
  if (!contracts) {
    report.line("STOP", "document absent : aucune acceptation des CGV ne pourra être enregistrée");
  } else if (!cgv) {
    report.line("STOP", "champ cgv absent ou incomplet (version, sha256 64 hex, storage_path, url https, " +
      "effective_date AAAA-MM-JJ) : aucune acceptation ne pourra être enregistrée");
    report.info(`valeur lue : ${JSON.stringify(contracts.cgv ?? null)}`);
  } else if (cgv.version !== kExpectedCgvVersion) {
    report.line("STOP", `version ${cgv.version}, l'application 1.1.5 attend ${kExpectedCgvVersion}`);
  } else {
    report.line("OK", `CGV ${cgv.version}, en vigueur le ${cgv.effectiveDate}, ${cgv.url}`);
  }

  // 3. Interrupteur CGV
  report.title("3. app_config/merchant_cgv_gate");
  const gate = await readDocument(get, projectId, "app_config/merchant_cgv_gate");
  if (gate && gate.enabled === true) {
    report.line("STOP", "interrupteur OUVERT : les commerçants seraient bloqués tant que les Functions et " +
      "l'application 1.1.5 ne sont pas en ligne");
  } else {
    report.line("OK", gate ? `fermé (enabled = ${JSON.stringify(gate.enabled)})` : "absent, donc fermé");
  }

  // 4. Tarifs négociés
  report.title("4. merchant_custom_offers (anciens tarifs négociés)");
  const offers = await listCollection(get, projectId, "merchant_custom_offers");
  if (!offers.length) {
    report.line("OK", "aucun tarif négocié");
  } else {
    report.line("ATTENTION", `${offers.length} commerçant(s) concerné(s) : au renouvellement après le ` +
      "déploiement, prix catalogue. Les prévenir.");
    for (const {id, data} of offers) {
      const amount = Number.isInteger(data.amount_ht_cents) ? `${(data.amount_ht_cents / 100).toFixed(2)} € HT/an` : "montant ?";
      report.info(`uid ${id} : ${amount}${data.label ? `, « ${data.label} »` : ""}`);
    }
  }

  // 5. Règles
  report.title("5. Règles en ligne comparées au dépôt");
  fs.mkdirSync(outDir, {recursive: true});
  const targets = [{label: "Firestore", releaseId: "cloud.firestore", local: localRules.firestore, file: "firestore.rules"}];
  const storageReleases = await findStorageReleases(get, projectId);
  for (const releaseId of storageReleases) {
    targets.push({label: `Storage (${releaseId.split("/")[1]})`, releaseId, local: localRules.storage,
      file: `storage.${releaseId.split("/")[1]}.rules`});
  }
  if (!storageReleases.length) report.info("aucune règle Storage publiée trouvée");
  for (const target of targets) {
    const online = await readReleasedRules(get, projectId, target.releaseId);
    if (!online) {
      report.line("ATTENTION", `${target.label} : aucune règle publiée trouvée`);
      continue;
    }
    const onlinePath = path.join(outDir, `en-ligne.${target.file}`);
    fs.writeFileSync(onlinePath, online.content);
    const lost = linesOnlyIn(online.content, target.local);
    const added = linesOnlyIn(target.local, online.content);
    const when = online.updateTime ? `, publiées le ${online.updateTime}` : "";
    if (!lost.length && !added.length) {
      report.line("OK", `${target.label} : identiques au dépôt${when}`);
      continue;
    }
    report.line("ATTENTION", `${target.label}${when} : ${lost.length} ligne(s) en ligne absentes du dépôt ` +
      `(seraient PERDUES), ${added.length} ligne(s) nouvelles du dépôt`);
    for (const {line, text} of lost.slice(0, 40)) report.info(`perdue, ligne ${line} en ligne : ${text.trim()}`);
    if (lost.length > 40) report.info(`… et ${lost.length - 40} autre(s)`);
    report.info(`copie en ligne : ${onlinePath}`);
  }
  report.info(`Comparaison complète : git diff --no-index <copie en ligne> firebase/<fichier de règles>`);

  log(`\nRésultat : ${report.counts.STOP} STOP, ${report.counts.ATTENTION} ATTENTION, ${report.counts.OK} OK.`);
  log(report.counts.STOP ? "Ne pas déployer avant d'avoir traité chaque STOP." :
    "Rien de bloquant. Relire chaque ATTENTION avant de déployer.");
  return report.counts;
}

// ---------------------------------------------------------------- lancement

/**
 * Charge le code des Functions comme le fait le CLI Firebase au déploiement
 * (mêmes variables d'environnement) pour connaître les fonctions exportées.
 * Le chargement ne fait que déclarer les fonctions : rien n'est exécuté.
 */
function loadLocalFunctionNames(projectId) {
  if (!process.env.GCLOUD_PROJECT) process.env.GCLOUD_PROJECT = projectId;
  if (!process.env.FIREBASE_CONFIG) {
    process.env.FIREBASE_CONFIG = JSON.stringify({projectId, storageBucket: `${projectId}.appspot.com`});
  }
  return exportedFunctionNames(require(path.join(kFunctionsDir, "index.js")));
}

function parseArgs(argv) {
  const args = {project: null, out: null};
  for (let i = 0; i < argv.length; i += 1) {
    if (argv[i] === "--project") args.project = argv[++i];
    else if (argv[i] === "--out") args.out = argv[++i];
    else throw new Error(`Argument inconnu : ${argv[i]}`);
  }
  return args;
}

function defaultProject() {
  const rc = JSON.parse(fs.readFileSync(path.join(kRepoRoot, ".firebaserc"), "utf8"));
  return rc.projects && rc.projects.default;
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const projectId = args.project || defaultProject();
  if (!/^[a-z0-9-]+$/.test(projectId || "")) throw new Error("Projet Firebase invalide : utilisez --project <id>.");
  const outDir = args.out || path.join(os.tmpdir(), `proxiplay-preflight-${Date.now()}`);

  const {GoogleAuth} = require("google-auth-library");
  const auth = new GoogleAuth({scopes: ["https://www.googleapis.com/auth/cloud-platform"]});
  const noCredentials = "Aucun identifiant Google : lancez `gcloud auth application-default login`, " +
    "ou définissez GOOGLE_APPLICATION_CREDENTIALS (clé de compte de service).";
  const token = await auth.getAccessToken().catch((error) => {
    throw new Error(`${noCredentials} (${error.message})`);
  });
  if (!token) throw new Error(noCredentials);

  const localFunctionNames = loadLocalFunctionNames(projectId);
  const {readCgvConfig} = require(path.join(kFunctionsDir, "merchant_cgv_acceptance.js"))._testHelpers;
  const localRules = {
    firestore: fs.readFileSync(path.join(kRepoRoot, "firebase", "firestore.rules"), "utf8"),
    storage: fs.readFileSync(path.join(kRepoRoot, "firebase", "storage.rules"), "utf8"),
  };

  const counts = await run({
    get: makeClient({fetchImpl: fetch, token, projectId}),
    projectId, localFunctionNames, readCgvConfig, localRules, outDir, log: console.log,
  });
  process.exit(counts.STOP ? 1 : 0);
}

if (require.main === module) {
  main().catch((error) => {
    console.error(`ERREUR : ${error.message}`);
    process.exit(2);
  });
}

module.exports = {
  exportedFunctionNames, parseDeployedFunction, compareFunctions, parseFields, linesOnlyIn,
  makeClient, run, loadLocalFunctionNames, kExpectedDeletions, kDecisionDeletions,
};
