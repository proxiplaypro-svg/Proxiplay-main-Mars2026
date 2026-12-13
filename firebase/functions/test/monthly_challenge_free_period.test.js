// Attendance challenge on a free period (start and end dates, any months or
// years): one counter per player, one day per Paris day, entry at the target,
// draw after the end, one active campaign at a time, history never overwritten.
// Isolated demo emulators only (lifecycle harness).
const {test, assert, db, ft, time, game, participate, verifyPrize} = require('./lifecycle_helpers.cjs');
const admin = require('firebase-admin');
const monthly = require('../monthly_challenge');
const upsert = ft.wrap(monthly.adminUpsertMonthlyChallengeCallable);
const getConfig = ft.wrap(monthly.adminGetMonthlyChallengeConfigCallable);
const getStats = ft.wrap(monthly.adminGetMonthlyChallengeStatsCallable);
const runDraw = ft.wrap(monthly.adminRunMonthlyChallengeDrawCallable);
const scheduledDraw = ft.wrap(monthly.drawMonthlyChallengeWinnerScheduled);
const listStates = ft.wrap(monthly.getMonthlyChallengesStateCallable);
const singleState = ft.wrap(monthly.getMonthlyChallengeStateCallable);
const operator = {auth: {uid: 'operator', token: {admin: true}}};
const player = {auth: {uid: 'player', token: {}}};
const on = iso => { process.env.LIFECYCLE_TEST_NOW = iso; };
const at = day => on(`${day}T12:00:00Z`);

const input = (extra = {}) => ({type: 'attendance', create: true, enabled: true,
  start_date: '2026-12-13T12:00:00Z', end_date: '2027-01-17T12:00:00Z', target_days: 15,
  title: 'Défi des fêtes', description: 'Règlement', prize_title: 'Bon de 100 EUR', prize_value: 100, ...extra});
async function create(extra = {}) {
  const result = await upsert(input(extra), operator);
  return result.config.challenge_id;
}
const stored = async id => (await db.doc('monthly_challenges/' + id).get()).data();
const states = async (uid = 'player') => (await db.collection(`users/${uid}/monthly_challenges`).get()).docs;
async function track(iso, uid = 'player') {
  const userRef = db.doc('users/' + uid);
  return db.runTransaction(transaction => monthly.trackMonthlyChallengesParticipation(
    {uid, userRef, now: time(iso), transaction}));
}

test('13/12/2026 -> 17/01/2027, 15 days: real plays keep one counter across the year, qualify, then one draw', async () => {
  at('2026-12-13');
  const id = await create();
  await game('game', {start_date: time('2026-12-01'), end_date: time('2027-02-28T20:00:00Z')});
  await db.doc('users/player').update({remaining_part: 200});
  // Days are not consecutive.
  const days = ['2026-12-13', '2026-12-14', '2026-12-16', '2026-12-19', '2026-12-22', '2026-12-24', '2026-12-26',
    '2026-12-28', '2026-12-30', '2026-12-31', '2027-01-01', '2027-01-03', '2027-01-05', '2027-01-08'];
  for (const [index, day] of days.entries()) {
    at(day);
    await participate();
    if (day === '2026-12-31' || day === '2027-01-01') await participate(); // same day: still one
    const state = (await db.doc(`users/player/monthly_challenges/${id}`).get()).data();
    assert.equal(state.active_days_count, index + 1, day);
    assert.equal(state.qualified, false, day);
  }
  assert.equal((await db.collection('monthly_challenge_entries').get()).size, 0);
  at('2027-01-17'); // 15th active day, on the last day
  await participate();
  const docs = await states();
  assert.deepEqual(docs.map(d => d.id), [id]);
  assert.deepEqual(docs[0].data().active_dates, [...days, '2027-01-17']);
  assert.equal(docs[0].data().qualified, true);
  const entries = await db.collection('monthly_challenge_entries').get();
  assert.deepEqual(entries.docs.map(d => d.id), [`${id}_player`]);

  // Not before the end of the last day...
  on('2027-01-17T22:59:00Z');
  await scheduledDraw({});
  assert.equal((await db.collection('prizes').get()).size, 0);
  await assert.rejects(runDraw({challenge_id: id}, operator), {code: 'failed-precondition'});
  // ...then once, at the nightly run.
  on('2027-01-18T00:00:00Z');
  await scheduledDraw({});
  await scheduledDraw({});
  const draw = (await db.doc('monthly_challenge_draws/' + id).get()).data();
  assert.equal(draw.status, 'completed');
  assert.equal(draw.winner_uid, 'player');
  assert.equal(draw.eligible_count, 1);
  assert.equal((await db.collection('prizes').get()).size, 1);
  assert.equal((await runDraw({challenge_id: id}, operator)).status, 'already_completed');
  await verifyPrize('monthly_challenge_' + id, {platform: true});
});

test('only plays from the first to the last day count, at Paris midnight', async () => {
  at('2026-12-12');
  const id = await create();
  assert.equal((await track('2026-12-12T22:59:00Z')).tracked, false); // 12/12 23:59
  assert.equal((await track('2026-12-12T23:01:00Z')).tracked, true); // 13/12 00:01
  assert.equal((await track('2026-12-31T22:59:00Z')).tracked, true); // 31/12 23:59
  assert.equal((await track('2026-12-31T23:01:00Z')).tracked, true); // 01/01 00:01
  assert.equal((await track('2027-01-17T22:59:00Z')).tracked, true); // 17/01 23:59
  assert.equal((await track('2027-01-17T23:01:00Z')).tracked, false); // 18/01 00:01
  const state = (await db.doc(`users/player/monthly_challenges/${id}`).get()).data();
  assert.deepEqual(state.active_dates, ['2026-12-13', '2026-12-31', '2027-01-01', '2027-01-17']);
});

test('simultaneous plays on January 1st add one day', async () => {
  at('2026-12-13');
  const id = await create();
  await track('2026-12-31T12:00:00Z');
  await Promise.all([1, 2, 3, 4].map(() => track('2027-01-01T12:00:00Z')));
  assert.equal((await db.doc(`users/player/monthly_challenges/${id}`).get()).data().active_days_count, 2);
});

test('a period of more than one year works', async () => {
  at('2026-12-13');
  const id = await create({end_date: '2028-02-29T12:00:00Z', target_days: 200});
  await track('2026-12-20T12:00:00Z');
  await track('2027-07-14T12:00:00Z');
  await track('2028-02-29T12:00:00Z');
  assert.equal((await db.doc(`users/player/monthly_challenges/${id}`).get()).data().active_days_count, 3);
  assert.equal((await stored(id)).draw_date.toDate().toISOString(), '2028-02-29T23:00:00.000Z');
});

test('published apps: same response fields and types, same counter before and after New Year, hidden after the end', async () => {
  at('2026-12-13');
  const id = await create();
  await track('2026-12-30T12:00:00Z');
  at('2026-12-30');
  const before = (await listStates({}, player)).challenges;
  await track('2027-01-02T12:00:00Z');
  at('2027-01-02');
  const after = (await listStates({}, player)).challenges;
  assert.equal(before.length, 1);
  assert.equal(after.length, 1);
  assert.equal(before[0].activeDaysCount, 1);
  assert.equal(after[0].activeDaysCount, 2);
  assert.equal(after[0].remainingDays, 13);
  // Everything MonthlyChallengeStateViewModel.fromMap reads (1.1.2 to 1.1.5).
  const types = {challengeId: 'string', type: 'string', showCard: 'boolean', enabled: 'boolean', month: 'string',
    monthLabel: 'string', title: 'string', description: 'string', targetDays: 'number', prizeTitle: 'string',
    prizeDescription: 'string', prizeValue: 'number', imageUrl: 'string', merchantName: 'string',
    merchantImageUrl: 'string', activeDaysCount: 'number', remainingDays: 'number', qualified: 'boolean',
    drawEntryCreated: 'boolean', winner: 'boolean'};
  for (const [key, type] of Object.entries(types)) assert.equal(typeof after[0][key], type, key);
  assert.equal(after[0].showCard, true);
  assert.equal(after[0].challengeId, id);
  assert.match(after[0].month, /^\d{4}-\d{2}$/);
  assert.deepEqual(after[0].activeDates, ['2026-12-30', '2027-01-02']);
  // Callable used by older builds.
  const single = await singleState({}, player);
  assert.equal(single.challengeId, id);
  assert.equal(single.activeDaysCount, 2);
  assert.equal(single.showCard, true);
  at('2027-01-18');
  assert.deepEqual((await listStates({}, player)).challenges, []);
  assert.equal((await singleState({}, player)).showCard, false);
});

test('a player who does not reach the target is not drawn; the campaign closes without a prize', async () => {
  at('2026-12-13');
  const id = await create({target_days: 3});
  await track('2026-12-31T12:00:00Z');
  await track('2027-01-01T12:00:00Z');
  at('2027-01-18');
  await scheduledDraw({});
  assert.equal((await db.doc('monthly_challenge_draws/' + id).get()).data().status, 'no_eligible_users');
  assert.equal((await db.collection('prizes').get()).size, 0);
});

test('campaigns starting the same month have their own id, counter and draw; none overwrites the other', async () => {
  at('2026-12-01');
  await db.doc('monthly_challenges/2026-12').set({challenge_id: '2026-12', type: 'attendance', enabled: false,
    month: '2026-12', title: 'Ancienne', prize_title: 'Ancien lot', target_days: 2});
  const first = await create({start_date: '2026-12-01T12:00:00Z', end_date: '2026-12-10T12:00:00Z', target_days: 1});
  const second = await create({start_date: '2026-12-11T12:00:00Z', target_days: 1, title: 'Suivante'});
  assert.equal(new Set(['2026-12', first, second]).size, 3);
  assert.equal((await stored('2026-12')).title, 'Ancienne');
  await track('2026-12-05T12:00:00Z');
  await track('2026-12-15T12:00:00Z', 'other');
  at('2026-12-11');
  await scheduledDraw({});
  assert.equal((await db.doc('monthly_challenge_draws/' + first).get()).data().winner_uid, 'player');
  at('2027-01-18');
  await scheduledDraw({});
  assert.equal((await db.doc('monthly_challenge_draws/' + second).get()).data().winner_uid, 'other');
  assert.equal((await db.collection('prizes').get()).size, 2);
});

test('creating twice with the same dates never reuses the first document', async () => {
  at('2026-12-01');
  const first = await create({enabled: false, title: 'Premier'});
  const second = await create({enabled: false, title: 'Second'});
  assert.notEqual(first, second);
  assert.equal((await stored(first)).title, 'Premier');
  assert.equal((await stored(second)).title, 'Second');
});

test('one active campaign at a time, whatever its type, even for simultaneous saves', async () => {
  at('2026-12-01');
  await create();
  await assert.rejects(create({start_date: '2027-01-17T12:00:00Z', end_date: '2027-02-10T12:00:00Z'}),
    {code: 'failed-precondition', message: /Défi des fêtes.*13\/12\/2026.*17\/01\/2027/});
  await assert.rejects(create({type: 'merchant', enseigne_ref: 'enseignes/shop'}), {code: 'failed-precondition'});
  // A draft may overlap; a later period may be scheduled.
  await create({enabled: false});
  await create({start_date: '2027-01-18T12:00:00Z', end_date: '2027-02-10T12:00:00Z'});
  const race = await Promise.allSettled([1, 2].map(n => create({title: 'Course ' + n,
    start_date: '2027-03-01T12:00:00Z', end_date: '2027-04-10T12:00:00Z'})));
  assert.deepEqual(race.map(r => r.status).sort(), ['fulfilled', 'rejected']);
});

test('a finished or drawn campaign can neither be moved to new dates nor switched on again', async () => {
  at('2026-12-01');
  const id = await create({start_date: '2026-12-01T12:00:00Z', end_date: '2026-12-10T12:00:00Z', target_days: 1});
  const same = {create: false, challenge_id: id, start_date: '2026-12-01T12:00:00Z', end_date: '2026-12-10T12:00:00Z', target_days: 1};
  at('2026-12-13');
  await assert.rejects(upsert(input({...same, end_date: '2027-01-17T12:00:00Z'}), operator),
    {code: 'failed-precondition', message: /terminée.*nouvelle campagne/});
  // While the draw is pending, the text of the lot can still be fixed.
  await upsert(input({...same, prize_title: 'Lot corrigé'}), operator);
  await db.doc('monthly_challenge_draws/' + id).set({status: 'completed'});
  await assert.rejects(upsert(input({...same, title: 'Autre'}), operator),
    {code: 'failed-precondition', message: /tirage.*effectué/});
  await upsert(input({...same, prize_title: 'Lot corrigé', enabled: false}), operator);
  assert.equal((await stored(id)).enabled, false);
  await assert.rejects(upsert(input({...same, prize_title: 'Lot corrigé'}), operator), {code: 'failed-precondition'});
  assert.equal((await stored(id)).title, 'Défi des fêtes');

  // An old disabled month campaign is history too.
  await db.doc('monthly_challenges/2026-10').set({challenge_id: '2026-10', type: 'attendance', enabled: false,
    month: '2026-10', title: '', prize_title: 'test', target_days: 1,
    start_date: time('2026-10-28T23:00:00Z'), end_date: time('2026-10-30T23:00:00Z')});
  await assert.rejects(upsert(input({create: false, challenge_id: '2026-10'}), operator), {code: 'failed-precondition'});
  assert.equal((await stored('2026-10')).prize_title, 'test');
});

test('before it starts a campaign can be changed; once players progress, period and target are frozen', async () => {
  at('2026-12-01');
  const id = await create();
  await upsert(input({create: false, challenge_id: id, end_date: '2027-01-20T12:00:00Z', target_days: 12}), operator);
  assert.equal((await stored(id)).target_days, 12);
  await track('2026-12-13T12:00:00Z');
  at('2026-12-13');
  const now = {create: false, challenge_id: id, end_date: '2027-01-20T12:00:00Z', target_days: 12};
  await assert.rejects(upsert(input({...now, target_days: 10}), operator), {code: 'failed-precondition', message: /commencé/});
  await assert.rejects(upsert(input({...now, start_date: '2026-12-12T12:00:00Z'}), operator), {code: 'failed-precondition'});
  await upsert(input({...now, title: 'Titre corrigé'}), operator);
  assert.equal((await stored(id)).title, 'Titre corrigé');
});

test('updating an unknown campaign is refused instead of creating one', async () => {
  at('2026-12-01');
  await assert.rejects(upsert(input({create: false, challenge_id: 'inconnue_2026'}), operator), {code: 'not-found'});
});

test('each invalid field has its own message, and title and lot are always required', async () => {
  at('2026-12-13');
  const refused = (extra, message) => assert.rejects(upsert(input(extra), operator), {code: 'invalid-argument', message});
  await refused({start_date: null}, /date de début/);
  await refused({end_date: null}, /date de fin/);
  await refused({end_date: '2026-12-12T12:00:00Z'}, /fin doit être.*après.*début/);
  await refused({target_days: 0}, /au moins 1 jour/);
  await refused({target_days: 37}, /objectif \(37 jours\).*période \(36 jours\)/);
  await refused({title: ' ', enabled: false}, /titre est obligatoire/);
  await refused({prize_title: '', enabled: false}, /lot est obligatoire/);
  await refused({start_date: '2026-11-01T12:00:00Z', end_date: '2026-12-01T12:00:00Z'}, /déjà passée/);
  await refused({type: 'merchant'}, /enseigne/);
  await create({target_days: 36});
});

test('a running campaign stops only by cancellation, and the old singleton does not bring it back', async () => {
  at('2026-12-13');
  const id = await create();
  // Former admin screens also wrote this copy.
  await db.doc('app_config/monthly_challenge').set({...(await stored(id)), enabled: true});
  await assert.rejects(upsert(input({create: false, challenge_id: id, enabled: false}), operator), {code: 'failed-precondition'});
  await upsert(input({create: false, challenge_id: id, enabled: false, cancel: true}), operator);
  assert.equal((await track('2026-12-14T12:00:00Z')).tracked, false);
  at('2026-12-14');
  assert.deepEqual((await listStates({}, player)).challenges, []);
  at('2027-01-18');
  await scheduledDraw({});
  assert.equal((await db.collection('monthly_challenge_draws').get()).size, 0);
});

test('admin reads a campaign and its stats by id over the whole period', async () => {
  at('2026-12-13');
  const id = await create({target_days: 2});
  await track('2026-12-31T12:00:00Z');
  await track('2027-01-01T12:00:00Z');
  await track('2027-01-01T12:00:00Z', 'other');
  const config = await getConfig({challenge_id: id}, operator);
  assert.equal(config.challenge_id, id);
  assert.equal(config.title, 'Défi des fêtes');
  const {stats} = await getStats({challenge_id: id}, operator);
  assert.equal(stats.startedCount, 2);
  assert.equal(stats.qualifiedCount, 1);
  assert.equal(stats.averageActiveDays, 1.5);
  assert.equal(stats.timeline.length, 36);
  assert.equal(stats.timeline[0].dateKey, '2026-12-13');
  assert.equal(stats.timeline.at(-1).dateKey, '2027-01-17');
  assert.equal(stats.timeline.at(-1).participants, 2);
  assert.equal(stats.timeline.at(-1).qualified, 1);
  await assert.rejects(getConfig({challenge_id: 'absente'}, operator), {code: 'not-found'});
});

test('notifications speak of the campaign period, never of the month', async () => {
  at('2026-12-13');
  await create({target_days: 4});
  const sent = [];
  for (const day of ['2026-12-30', '2026-12-31', '2027-01-01', '2027-01-02']) {
    sent.push(...(await track(day + 'T12:00:00Z')).notifications);
  }
  assert.deepEqual(sent.map(n => n.key), ['remaining_3', 'remaining_1', 'qualified']);
  assert.match(sent[0].body, /avant la fin du défi, le 17 janvier 2027/);
  for (const n of sent) assert.doesNotMatch(n.title + n.body, /mois/i);
});

test('rollout: the Admin still in production (month as id) keeps working with the new server', async () => {
  at('2026-12-01');
  await upsert({challenge_id: '2026-12', type: 'attendance', month: '2026-12', enabled: true, title: 'Défi',
    prize_title: 'Lot', target_days: 5, start_date: '2026-12-02T12:00:00Z', end_date: '2026-12-20T12:00:00Z',
    enseigne_ref: null}, operator);
  assert.equal((await getConfig({type: 'attendance', month: '2026-12'}, operator)).title, 'Défi');
  await track('2026-12-05T12:00:00Z');
  assert.equal((await db.doc('users/player/monthly_challenges/2026-12').get()).data().active_days_count, 1);
});

test('a cancelled campaign stays history, and only an existing one can be cancelled', async () => {
  at('2026-12-13');
  const id = await create();
  await upsert(input({create: false, challenge_id: id, enabled: false, cancel: true, title: 'Non enregistré'}), operator);
  assert.equal((await stored(id)).title, 'Défi des fêtes');
  await assert.rejects(upsert(input({create: false, challenge_id: id}), operator),
    {code: 'failed-precondition', message: /annulée/});
  await assert.rejects(upsert({challenge_id: 'inconnue', type: 'attendance', enabled: false, cancel: true}, operator),
    {code: 'not-found'});
});

test('a former month campaign without dates still counts its own month only', async () => {
  await db.doc('monthly_challenges/2026-12').set({challenge_id: '2026-12', type: 'attendance', enabled: true,
    month: '2026-12', title: 'Ancienne', prize_title: 'Lot', target_days: 2, draw_date: time('2027-01-01T09:00:00Z')});
  await track('2026-12-01T12:00:00Z');
  await track('2026-12-31T22:30:00Z');
  assert.equal((await track('2027-01-01T12:00:00Z')).tracked, false);
  assert.equal((await db.doc('monthly_challenge_entries/2026-12_player').get()).data().status, 'qualified');
  at('2027-01-01');
  await scheduledDraw({});
  assert.equal((await db.doc('monthly_challenge_draws/2026-12').get()).data().status, 'completed');
});
