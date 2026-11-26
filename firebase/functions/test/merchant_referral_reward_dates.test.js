// Lot du parrainage commercant : regles pures (aucun emulateur). La date
// limite est 23 h 59 min 59 s, heure de Paris, quel que soit le fuseau de la
// machine : lancer ce fichier avec TZ=UTC, TZ=Europe/Paris et
// TZ=America/New_York (et tout autre fuseau) doit donner les memes resultats.
const test = require('node:test');
const assert = require('node:assert/strict');
const admin = require('firebase-admin');
const {
  parisDayKey,
  parisEndOfDayMillis,
  readCurrentReward,
  rewardAmountCents,
  rewardSnapshot,
  validateRewardInput,
} = require('../merchant_referral_reward');

const iso = ms => new Date(ms).toISOString();
const at = value => Date.parse(value);

test(`fuseau de la machine pris en compte : TZ=${process.env.TZ || '(defaut)'}`, () => {
  assert.ok(Number.isFinite(new Date().getTimezoneOffset()));
});

test('23 h 59 min 59 s heure de Paris, autour des changements d heure', () => {
  const cases = [
    ['2026-03-28', '2026-03-28T22:59:59.000Z'], // veille du passage a l'heure d'ete (UTC+1)
    ['2026-03-29', '2026-03-29T21:59:59.000Z'], // jour du passage a l'heure d'ete (UTC+2)
    ['2026-10-24', '2026-10-24T21:59:59.000Z'], // veille du retour a l'heure d'hiver (UTC+2)
    ['2026-10-25', '2026-10-25T22:59:59.000Z'], // jour du retour a l'heure d'hiver (UTC+1)
    ['2026-12-31', '2026-12-31T22:59:59.000Z'], // fin d'annee
    ['2027-06-15', '2027-06-15T21:59:59.000Z'], // ete
    ['2028-02-29', '2028-02-29T22:59:59.000Z'], // annee bissextile
  ];
  for (const [day, expected] of cases) {
    const ms = parisEndOfDayMillis(day);
    assert.equal(iso(ms), expected, day);
    // Aller-retour : relue a l'heure de Paris, la date est exactement celle saisie.
    assert.equal(parisDayKey(ms), day, day);
    // Une seconde plus tard, c'est deja le lendemain a Paris.
    assert.notEqual(parisDayKey(ms + 1000), day, day);
  }
});

test('dates inexistantes ou mal formees refusees', () => {
  for (const value of ['2026-02-30', '2026-13-01', '2026-00-10', '2027-02-29', '26-1-1', '2026/12/31', 'abc', '', null, 20261231]) {
    assert.equal(parisEndOfDayMillis(value), null, String(value));
  }
});

test('jamais une date passee : le jour de reference est celui de Paris, pas celui de l UTC', () => {
  const input = day => ({prize_description: 'Carte cadeau', prize_value: 50, prize_usage_deadline: day});
  // 23 h 30 a Paris le 25/11 (22 h 30 UTC) : le 25 est accepte, le 24 refuse.
  const lateEvening = at('2026-11-25T22:30:00Z');
  assert.deepEqual(validateRewardInput(input('2026-11-25'), lateEvening).errors, []);
  assert.equal(validateRewardInput(input('2026-11-24'), lateEvening).errors.length, 1);
  // 0 h 30 a Paris le 26/11 (encore le 25 en UTC) : le 25 est deja passe a Paris.
  const afterMidnight = at('2026-11-25T23:30:00Z');
  assert.equal(validateRewardInput(input('2026-11-25'), afterMidnight).errors.length, 1);
  assert.deepEqual(validateRewardInput(input('2026-11-26'), afterMidnight).errors, []);
  // Nuit du changement d'heure (25/10, 2 h 30 a Paris en heure d'hiver).
  const dstNight = at('2026-10-25T01:30:00Z');
  assert.deepEqual(validateRewardInput(input('2026-10-25'), dstNight).errors, []);
  assert.equal(validateRewardInput(input('2026-10-24'), dstNight).errors.length, 1);
});

test('valeur en euros : de 5 a 200, 2 decimales au plus, nombre seulement', () => {
  const withValue = value => validateRewardInput({prize_description: 'Carte cadeau', prize_value: value}).errors;
  for (const ok of [5, 12.5, 19.99, 50, 200]) assert.deepEqual(withValue(ok), [], String(ok));
  for (const bad of [4.99, 0, -5, 200.01, 12.345, '50', NaN, Infinity, null, undefined]) {
    assert.equal(withValue(bad).length, 1, String(bad));
  }
});

test('description obligatoire, texte simple, sans date limite = aucune date', () => {
  assert.equal(validateRewardInput({prize_description: '  ab ', prize_value: 50}).errors.length, 1);
  assert.equal(validateRewardInput({prize_description: 'x'.repeat(301), prize_value: 50}).errors.length, 1);
  assert.equal(validateRewardInput({prize_description: '<b>Bon</b>', prize_value: 50}).errors.length, 1);
  for (const none of [undefined, null, '']) {
    const checked = validateRewardInput({prize_description: ' Carte cadeau ', prize_value: 50, prize_usage_deadline: none});
    assert.deepEqual(checked.errors, []);
    assert.equal(checked.deadlineMs, null);
    assert.equal(checked.description, 'Carte cadeau');
  }
});

test('montant historise en centimes calcule depuis la valeur en euros', () => {
  assert.equal(rewardAmountCents(50), 5000);
  assert.equal(rewardAmountCents(12.5), 1250);
  assert.equal(rewardAmountCents(19.99), 1999);
  assert.equal(rewardAmountCents(70.07), 7007);
});

test('lot en cours valide seulement s il existe, est complet et non expire', () => {
  const ts = value => admin.firestore.Timestamp.fromMillis(at(value));
  const now = at('2026-11-25T22:30:00Z'); // 23 h 30 a Paris
  const base = {prize_description: 'Carte cadeau de 50 €', prize_value: 50, version: 1};
  assert.equal(readCurrentReward(undefined, now).status, 'missing');
  assert.equal(readCurrentReward({enabled: true}, now).status, 'missing');
  assert.equal(readCurrentReward({reward: {prize_value: 50}}, now).status, 'invalid');
  assert.equal(readCurrentReward({reward: {...base, prize_value: '50'}}, now).status, 'invalid');
  assert.equal(readCurrentReward({reward: {...base, prize_usage_deadline: 'demain'}}, now).status, 'invalid');
  assert.equal(readCurrentReward({reward: base}, now).status, 'valid');
  // Date limite du jour meme (23:59:59 Paris) : encore valide a 23 h 30.
  assert.equal(readCurrentReward({reward: {...base, prize_usage_deadline: ts('2026-11-25T22:59:59Z')}}, now).status, 'valid');
  assert.equal(readCurrentReward({reward: {...base, prize_usage_deadline: ts('2026-11-24T22:59:59Z')}}, now).status, 'expired');
});

test('copie du lot : memes champs que le lot d un jeu, date limite seulement si presente', () => {
  const deadline = admin.firestore.Timestamp.fromMillis(at('2026-12-31T22:59:59Z'));
  assert.deepEqual(rewardSnapshot({prize_description: ' Bon ', prize_value: 30, version: 2, updated_at: 'x'}),
    {prize_description: 'Bon', prize_value: 30, version: 2});
  const copy = rewardSnapshot({prize_description: 'Bon', prize_value: 30, prize_usage_deadline: deadline, version: 3});
  assert.equal(copy.prize_usage_deadline, deadline);
  assert.deepEqual(Object.keys(copy).sort(), ['prize_description', 'prize_usage_deadline', 'prize_value', 'version']);
});
