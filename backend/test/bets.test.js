import { test } from 'node:test';
import assert from 'node:assert/strict';
import { api, makeUser, adminToken, db, push } from './helpers.js';
const { settleBets } = await import('../src/routes/bets.js');

const today = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Kolkata' }).format(new Date());
const shift = (d, n) => new Date(Date.parse(`${d}T00:00:00Z`) + n * 864e5).toISOString().slice(0, 10);
const inDays = (n) => new Date(Date.now() + n * 864e5);

// Runs fn with push captured. pushed() drains it into [{ to: userId, body }], for this test's users only.
async function crew(names, fn) {
  const sent = [];
  const realSend = push.send;
  push.send = async (tokens, title, body) => void sent.push(...tokens.map((t) => ({ to: Number(t.split('bet-')[1]), body })));
  try {
    const users = await Promise.all(names.map((n) => makeUser(adminToken, n)));
    for (const u of users) {
      await api('POST', '/devices', { token: u.token, body: { token: `bet-${u.id}`, platform: 'android' } });
      u.call = (method, path, body) => api(method, path, { token: u.token, body });
      u.ok = async (method, path, body) => {
        const r = await u.call(method, path, body);
        assert.equal(r.status, 200, `${method} ${path}: ${JSON.stringify(r.body)}`);
        return r.body;
      };
    }
    const pushed = async () => {
      await push.idle();
      return sent.splice(0).filter((s) => users.some((u) => u.id === s.to));
    };
    await fn(users, pushed);
  } finally {
    await push.idle();
    push.send = realSend;
  }
}
const got = (pushes, re) => pushes.filter((p) => re.test(p.body)).map((p) => p.to).sort((a, b) => a - b);
const idsOf = (...users) => users.map((u) => u.id).sort((a, b) => a - b);

// A challenge everyone has joined. Dates are set directly so it can already be over.
async function challenge(owner, members, start = shift(today(), -10), end = shift(today(), 10)) {
  const c = await owner.ok('POST', '/challenges', { title: 'Gym', goal_per_week: 5, start_day: start, end_day: end, member_ids: idsOf(...members) });
  for (const m of members) await m.ok('POST', `/challenges/${c.id}/accept`);
  return c;
}
const setEnd = (c, end) => db.query('UPDATE challenges SET end_day = $2 WHERE id = $1', [c.id, end]);

const FREE = { title: 'India wins Sunday', dare: '50 push-ups' };
// A free bet that everyone accepted.
async function liveBet(creator, sideB, extra = {}, others = []) {
  const b = await creator.ok('POST', '/bets', { ...FREE, deadline: inDays(1), side_b: idsOf(...sideB), ...extra });
  for (const u of [...sideB, ...others]) await u.ok('POST', `/bets/${b.id}/accept`);
  return creator.ok('GET', `/bets/${b.id}`);
}

test('bets: creating a one-on-one challenge bet invites side B', () => crew(['ba', 'bb'], async ([a, b], pushed) => {
  const c = await challenge(a, [b]);
  await a.ok('POST', `/challenges/${c.id}/checkins`, {});
  await pushed();
  const bet = await a.ok('POST', '/bets', { title: 'Who skips first', emoji: '🏋️', dare: '50 push-ups', challenge_id: c.id, side_b: [b.id] });
  const { id, created_at, ...rest } = bet;
  assert.ok(id && created_at);
  assert.deepEqual(rest, {
    creator_id: a.id, challenge_id: c.id, challenge_title: 'Gym', title: 'Who skips first', emoji: '🏋️', dare: '50 push-ups',
    deadline: null, decider: 'auto', judge_id: null, secret: false, status: 'waiting', side_a: [a.id], side_b: [b.id],
    pending_ids: [b.id], answers: { a: null, b: null }, judge_answer: null, judge_since: null, winner: null,
    score_a: null, score_b: null, proofs: [], let_off_ids: [], decided_at: null, done_at: null,
  });
  const p = await pushed();
  assert.deepEqual(p, [{ to: b.id, body: 'ba wants to bet you: Who skips first. Dare: 50 push-ups' }]);

  // Live scores follow the check-ins; renaming the challenge shows too.
  const live = await b.ok('POST', `/bets/${id}/accept`);
  assert.deepEqual([live.status, live.score_a, live.score_b], ['live', 1, 0]);
  assert.deepEqual((await a.ok('GET', `/bets?challenge_id=${c.id}`)).map((x) => x.id), [id]);
  assert.deepEqual(await a.ok('GET', `/bets?challenge_id=${c.id + 1000}`), []);
}));

test('bets: validation', () => crew(['va', 'vb', 'vc'], async ([a, b, outsider]) => {
  const c = await challenge(a, [b]);
  const bad = async (body, re, status = 400) => {
    const r = await a.call('POST', '/bets', body);
    assert.equal(r.status, status, JSON.stringify(r.body));
    assert.match(r.body.error, re);
  };
  const free = { ...FREE, deadline: inDays(1), side_b: [b.id] };
  await bad({ ...free, side_b: [] }, /side_b/);
  await bad({ ...free, side_b: undefined }, /side_b/);
  await bad({ ...free, side_b: [a.id] }, /both sides/);
  await bad({ ...free, side_a: [b.id] }, /both sides/);
  await bad({ ...free, side_b: [999999] }, /unknown user/);
  await bad({ ...free, decider: 'judge', judge_id: b.id }, /judge/);
  await bad({ ...free, decider: 'judge' }, /judge_id/);
  await bad({ ...free, decider: 'auto' }, /decider/);
  await bad({ ...free, deadline: inDays(-1) }, /future/);
  await bad({ ...free, deadline: undefined }, /deadline/);
  await bad({ ...free, dare: undefined }, /dare/);
  await bad({ ...free, title: 'x'.repeat(61) }, /title/);
  await bad({ ...FREE, challenge_id: c.id, side_b: [outsider.id] }, /in the challenge/);
  await setEnd(c, today());
  await bad({ ...FREE, challenge_id: c.id, side_b: [b.id] }, /last day/);
  const other = await challenge(outsider, [b]);
  await bad({ ...FREE, challenge_id: other.id, side_b: [b.id] }, /not found/, 404);
}));

test('bets: live once everyone accepts, off when someone declines', () => crew(['ca', 'cb', 'cc', 'cj'], async ([a, b, mate, judge], pushed) => {
  const make = () => a.ok('POST', '/bets', { ...FREE, deadline: inDays(1), side_a: [mate.id], side_b: [b.id], decider: 'judge', judge_id: judge.id });
  const bet = await make();
  assert.deepEqual([bet.side_a, bet.judge_id, bet.pending_ids], [idsOf(a, mate), judge.id, idsOf(b, mate, judge)]);
  assert.ok(bet.judge_since);
  assert.deepEqual((await pushed()).map((p) => p.to).sort((x, y) => x - y), idsOf(b, mate, judge));
  assert.equal((await a.call('POST', `/bets/${bet.id}/accept`)).status, 409, 'the creator is already in');
  assert.equal((await b.ok('POST', `/bets/${bet.id}/accept`)).status, 'waiting');
  assert.deepEqual(await pushed(), []);
  // The last two at the same moment: it goes live once.
  await Promise.all([mate, judge].map((u) => u.ok('POST', `/bets/${bet.id}/accept`)));
  assert.equal((await a.ok('GET', `/bets/${bet.id}`)).status, 'live');
  assert.deepEqual(got(await pushed(), /Bet on!/), idsOf(a, b, mate, judge));
  assert.equal((await b.call('POST', `/bets/${bet.id}/decline`)).status, 409, 'no way out once live');

  const second = await make();
  await pushed();
  assert.equal((await a.call('POST', `/bets/${second.id}/decline`)).status, 409, 'the creator cancels instead');
  assert.deepEqual(await b.ok('POST', `/bets/${second.id}/decline`), { ok: true });
  assert.equal((await a.ok('GET', `/bets/${second.id}`)).status, 'off');
  assert.deepEqual(got(await pushed(), /is off/), idsOf(a, b, mate, judge));
  assert.equal((await mate.call('POST', `/bets/${second.id}/accept`)).status, 409);
}));

test('bets: secret ones are invisible to everyone outside, the admin too', () => crew(['sa', 'sb', 'ss'], async ([a, b, stranger]) => {
  const secret = await liveBet(a, [b], { secret: true });
  const open = await liveBet(a, [b]);
  for (const token of [stranger.token, adminToken]) {
    for (const [method, path] of [['GET', ''], ['POST', '/accept'], ['POST', '/decline'], ['DELETE', '']]) {
      assert.equal((await api(method, `/bets/${secret.id}${path}`, { token })).status, 404, `${method} ${path}`);
    }
    const ids = (await api('GET', '/bets', { token })).body.map((x) => x.id);
    assert.ok(!ids.includes(secret.id) && ids.includes(open.id));
  }
  assert.ok((await b.ok('GET', '/bets')).some((x) => x.id === secret.id));
  assert.equal((await stranger.call('POST', `/bets/${open.id}/accept`)).status, 404, 'seeing it is not being in it');
}));

test('bets: the ones that need me come first', () => crew(['na', 'nb'], async ([a, b]) => {
  const invite = await a.ok('POST', '/bets', { ...FREE, deadline: inDays(1), side_b: [b.id] });
  const newer = await liveBet(a, [b]);
  const order = (await b.ok('GET', '/bets')).map((x) => x.id);
  assert.equal(order[0], invite.id);
  assert.ok(order.includes(newer.id));
  assert.equal((await a.ok('GET', '/bets'))[0].id, newer.id, 'waiting for someone else is not my turn');
}));

test('bets: delete', () => crew(['da', 'db'], async ([a, b], pushed) => {
  const waiting = await a.ok('POST', '/bets', { ...FREE, deadline: inDays(1), side_b: [b.id] });
  assert.equal((await b.call('DELETE', `/bets/${waiting.id}`)).status, 403);
  await pushed();
  assert.deepEqual(await a.ok('DELETE', `/bets/${waiting.id}`), { ok: true });
  assert.deepEqual(got(await pushed(), /is off/), [b.id]);
  assert.equal((await a.call('GET', `/bets/${waiting.id}`)).status, 404);
  const live = await liveBet(a, [b]);
  assert.equal((await a.call('DELETE', `/bets/${live.id}`)).status, 403);
  assert.equal((await api('DELETE', `/bets/${live.id}`, { token: adminToken })).status, 200);
}));

// ---- challenges with bets on them ----

test('bets: a challenge is locked while a bet runs on it', () => crew(['la', 'lb', 'lc'], async ([a, b, other]) => {
  const c = await challenge(a, [b, other]);
  const path = `/challenges/${c.id}`;
  const bet = await a.ok('POST', '/bets', { title: 'Gym', dare: 'chai', challenge_id: c.id, side_b: [b.id] });
  const refused = async (method, body, re = /^1 bet is running on this challenge$/) => {
    const r = await a.call(method, path, body);
    assert.equal(r.status, 409, `${method} ${JSON.stringify(body)}: ${JSON.stringify(r.body)}`);
    assert.match(r.body.error, re);
  };
  await refused('DELETE'); // already while it waits
  await b.ok('POST', `/bets/${bet.id}/accept`);
  await refused('DELETE');
  await refused('PATCH', { start_day: shift(c.start_day, 1) });
  await refused('PATCH', { end_day: shift(c.end_day, -1) });
  await refused('PATCH', { member_ids: [other.id] });
  await a.ok('POST', '/bets', { title: 'Two', dare: 'chai', challenge_id: c.id, side_b: [b.id] });
  await refused('DELETE', undefined, /^2 bets are running on this challenge$/);
  // Everything else still works, also when the form sends unchanged dates along.
  const edited = await a.ok('PATCH', path, { title: 'Gym!', start_day: c.start_day, end_day: c.end_day, member_ids: [b.id] });
  assert.deepEqual([edited.title, edited.member_ids], ['Gym!', [b.id]], 'someone in no bet can be removed');
  assert.equal((await a.ok('GET', `/bets/${bet.id}`)).challenge_title, 'Gym!');

  // Once there is a result the challenge can go; the bet keeps its copy of the title.
  await db.query("UPDATE bets SET status = 'owed', winner = 'a', challenge_title = 'Gym!' WHERE challenge_id = $1", [c.id]);
  await a.ok('DELETE', path);
  const kept = await a.ok('GET', `/bets/${bet.id}`);
  assert.deepEqual([kept.status, kept.challenge_id, kept.challenge_title], ['owed', null, 'Gym!']);
}));

test('challenges: check-ins freeze after one day to log late', () => crew(['fa'], async ([a]) => {
  const c = await challenge(a, [], shift(today(), -10), shift(today(), -1));
  const day = shift(today(), -3);
  await a.ok('POST', `/challenges/${c.id}/checkins`, { day: shift(today(), -1) });
  await a.ok('POST', `/challenges/${c.id}/checkins`, { day });
  await a.ok('DELETE', `/challenges/${c.id}/checkins/${day}`);
  await a.ok('POST', `/challenges/${c.id}/checkins`, { day });
  await setEnd(c, shift(today(), -2));
  for (const [method, path, body] of [['POST', '', { day }], ['DELETE', `/${day}`]]) {
    const r = await a.call(method, `/challenges/${c.id}/checkins${path}`, body);
    assert.equal(r.status, 400);
    assert.match(r.body.error, /finished/);
  }
  assert.equal((await a.ok('GET', `/challenges/${c.id}`)).checkins.length, 2);
}));

// ---- getting the result ----

const expire = (bet, daysAgo = 0.01) => db.query('UPDATE bets SET deadline = $2 WHERE id = $1', [bet.id, inDays(-daysAgo)]);
const checkins = (c, u, n) => db.query(
  'INSERT INTO challenge_checkins (challenge_id, user_id, day) SELECT $1, $2, $3::date + g FROM generate_series(0, $4 - 1) g',
  [c.id, u.id, shift(today(), -10), n]
);
const deactivate = (u) => api('PATCH', `/admin/users/${u.id}`, { token: adminToken, body: { active: false } });

test('bets: a challenge bet settles from check-ins, averaged per person', () => crew(['ra', 'rb', 'rc', 'rd'], async ([a, b, mate, gone], pushed) => {
  const c = await challenge(a, [b, mate, gone]);
  const place = async (sideB) => {
    const bet = await a.ok('POST', '/bets', { title: 'Gym', dare: '50 push-ups', challenge_id: c.id, side_b: idsOf(...sideB) });
    for (const u of sideB) await u.ok('POST', `/bets/${bet.id}/accept`);
    return bet;
  };
  const won = await place([b, mate]);
  const even = await place([b, gone]); // evened out further down
  await checkins(c, a, 4);
  await checkins(c, b, 5);
  await checkins(c, mate, 1);
  await checkins(c, gone, 3);
  await setEnd(c, shift(today(), -1));
  await pushed();
  await settleBets();
  assert.equal((await a.ok('GET', `/bets/${won.id}`)).status, 'live', 'yesterday can still be logged late');
  assert.deepEqual(await pushed(), []);

  await setEnd(c, shift(today(), -2));
  await db.query('UPDATE bets SET status = $2 WHERE id = $1', [even.id, 'off']); // settled further down
  await settleBets();
  const r = await a.ok('GET', `/bets/${won.id}`);
  assert.deepEqual([r.status, r.winner, r.score_a, r.score_b], ['owed', 'a', 4, 3]);
  assert.ok(r.decided_at);
  const p = await pushed();
  assert.deepEqual(got(p, /^You won! (rb & rc|rc & rb) owe you: 50 push-ups$/), [a.id]);
  assert.deepEqual(got(p, /^You lost\. Dare: 50 push-ups/), idsOf(b, mate));
  await settleBets();
  assert.deepEqual(await pushed(), [], 'only once');

  // Leaving the challenge loses your check-ins: you count as 0.
  await gone.ok('POST', `/challenges/${c.id}/leave`);
  await db.query("DELETE FROM challenge_checkins WHERE challenge_id = $1 AND user_id = $2 AND day > $3", [c.id, a.id, shift(today(), -9)]);
  await db.query("DELETE FROM challenge_checkins WHERE challenge_id = $1 AND user_id = $2 AND day > $3", [c.id, b.id, shift(today(), -7)]);
  await db.query('UPDATE bets SET status = $2 WHERE id = $1', [even.id, 'live']);
  await settleBets();
  const e = await a.ok('GET', `/bets/${even.id}`);
  assert.deepEqual([e.status, e.winner, e.score_a, e.score_b], ['even', 'even', 2, 2]);
  assert.deepEqual(got(await pushed(), /nobody owes/), idsOf(a, b, gone));
  // The result stands on its own copy from here on.
  await a.ok('DELETE', `/challenges/${c.id}`);
  const kept = await a.ok('GET', `/bets/${won.id}`);
  assert.deepEqual([kept.status, kept.challenge_title, kept.score_a], ['owed', 'Gym', 4]);
}));

test('bets: waiting ones run out, and a bet whose challenge is gone is off', () => crew(['wa', 'wb'], async ([a, b], pushed) => {
  const make = (extra) => a.ok('POST', '/bets', { ...FREE, deadline: inDays(1), side_b: [b.id], ...extra });
  const status = async (x) => (await a.ok('GET', `/bets/${x.id}`)).status;
  const free = await make();
  const late = await make();
  const c = await challenge(a, [b]);
  const onChallenge = await make({ challenge_id: c.id });
  const orphan = await make({ challenge_id: c.id });
  await b.ok('POST', `/bets/${orphan.id}/accept`);
  await expire(late);
  await pushed();
  assert.equal((await b.ok('POST', `/bets/${late.id}/accept`)).status, 'off', 'too late to accept');
  assert.deepEqual(got(await pushed(), /is off/), idsOf(a, b));
  await expire(free);
  await setEnd(c, shift(today(), -1));
  await settleBets();
  assert.deepEqual([await status(free), await status(onChallenge), await status(orphan)], ['off', 'off', 'live']);
  await pushed();
  await db.query('DELETE FROM challenges WHERE id = $1', [c.id]);
  await settleBets();
  assert.equal(await status(orphan), 'off');
  assert.deepEqual(got(await pushed(), /is off/), idsOf(a, b));
}));

test('bets: both sides agree, or ask a judge', () => crew(['ga', 'gb', 'gm', 'gj', 'gx'], async ([a, b, mate, judge, stranger], pushed) => {
  const asked = async (extra) => {
    const bet = await liveBet(a, [b], { side_a: [mate.id], ...extra }, [mate]);
    assert.equal((await a.call('POST', `/bets/${bet.id}/answer`, { winner: 'a' })).status, 409, 'not before the deadline');
    await expire(bet);
    await pushed();
    await settleBets();
    assert.deepEqual(got(await pushed(), /who won 'India wins Sunday'/), idsOf(a, b, mate));
    return bet;
  };
  const say = (u, bet, winner) => u.ok('POST', `/bets/${bet.id}/answer`, { winner });

  const agreed = await asked();
  assert.equal((await a.call('POST', `/bets/${agreed.id}/answer`, { winner: 'me' })).status, 400);
  await say(a, agreed, 'b');
  const half = await say(mate, agreed, 'a');
  assert.deepEqual([half.status, half.answers], ['deciding', { a: 'a', b: null }], "a side's latest answer counts");
  const done = await say(b, agreed, 'a');
  assert.deepEqual([done.status, done.winner, done.score_a], ['owed', 'a', null]);
  assert.deepEqual(got(await pushed(), /^You won! gb owes you/), idsOf(a, mate));

  const bet = await asked({ secret: true });
  await say(a, bet, 'a');
  assert.equal((await say(b, bet, 'b')).status, 'disputed');
  assert.deepEqual(got(await pushed(), /don't agree/), idsOf(a, b, mate));
  const pick = (u, id) => u.call('POST', `/bets/${bet.id}/judge`, { user_id: id });
  assert.equal((await pick(stranger, judge.id)).status, 404);
  assert.equal((await pick(b, mate.id)).status, 400, 'not someone on a side');
  assert.equal((await pick(b, 999999)).status, 400);
  const picked = (await pick(b, judge.id)).body;
  assert.deepEqual([picked.status, picked.judge_id, picked.pending_ids], ['disputed', judge.id, []]);
  assert.deepEqual(got(await pushed(), /who won/), [judge.id]);
  assert.equal((await pick(a, stranger.id)).status, 409, 'give them time');
  // They can say no; then someone picks another, and the first no longer sees it.
  assert.deepEqual(await judge.ok('POST', `/bets/${bet.id}/decline`), { ok: true });
  assert.equal((await judge.call('GET', `/bets/${bet.id}`)).status, 404);
  const open = await a.ok('GET', `/bets/${bet.id}`);
  assert.deepEqual([open.status, open.judge_id, open.judge_since], ['disputed', null, null]);
  assert.equal((await pick(a, judge.id)).status, 200);
  // A silent one can be replaced after 3 days.
  await db.query('UPDATE bets SET judge_since = $2, deadline = $2 WHERE id = $1', [bet.id, inDays(-3.01)]);
  assert.equal((await pick(a, stranger.id)).body.judge_id, stranger.id);
  assert.equal((await judge.call('POST', `/bets/${bet.id}/answer`, { winner: 'a' })).status, 404);
  assert.deepEqual([(await say(stranger, bet, 'b')).winner, (await a.ok('GET', `/bets/${bet.id}`)).status], ['b', 'owed']);
}));

test('bets: a judge bet is the judge\'s call; a silent side or judge can be passed over after 3 days', () => crew(['ja', 'jb', 'jj', 'jk'], async ([a, b, judge, second], pushed) => {
  const bet = await liveBet(a, [b], { decider: 'judge', judge_id: judge.id }, [judge]);
  await db.query('UPDATE bets SET judge_since = $2 WHERE id = $1', [bet.id, inDays(-30)]);
  await expire(bet);
  await pushed();
  await settleBets();
  assert.deepEqual(got(await pushed(), /who won/), [judge.id]);
  assert.equal((await a.call('POST', `/bets/${bet.id}/answer`, { winner: 'a' })).status, 403);
  const pick = () => a.call('POST', `/bets/${bet.id}/judge`, { user_id: second.id });
  assert.equal((await pick()).status, 409, 'named long ago, but only asked just now');
  await expire(bet, 2.9);
  assert.equal((await pick()).status, 409);
  await expire(bet, 3.01);
  assert.deepEqual([(await pick()).body.status, (await a.ok('GET', `/bets/${bet.id}`)).judge_id], ['disputed', second.id]);
  assert.equal((await second.ok('POST', `/bets/${bet.id}/answer`, { winner: 'even' })).status, 'even');

  const quiet = await liveBet(a, [b]);
  await expire(quiet, 2.9);
  await settleBets();
  await a.ok('POST', `/bets/${quiet.id}/answer`, { winner: 'a' });
  const ask = () => a.call('POST', `/bets/${quiet.id}/judge`, { user_id: judge.id });
  assert.equal((await ask()).status, 409);
  await expire(quiet, 3.01);
  assert.equal((await ask()).status, 200);
}));

test('bets: settled once, however many people or passes get there together', () => crew(['oa', 'ob', 'oc'], async ([a, b, mate], pushed) => {
  const bet = await liveBet(a, [b, mate]);
  await expire(bet);
  await pushed();
  await Promise.all([settleBets(), settleBets()]);
  assert.deepEqual(got(await pushed(), /who won/), idsOf(a, b, mate));
  await Promise.all([a, b, mate].map((u) => u.call('POST', `/bets/${bet.id}/answer`, { winner: 'a' })));
  await Promise.all([settleBets(), settleBets()]);
  const p = await pushed();
  assert.deepEqual([got(p, /You won/), got(p, /You lost/)], [[a.id], idsOf(b, mate)]);
}));

test('bets: deactivated people drop out', () => crew(['xa', 'xb', 'xm', 'xl'], async ([a, b, mate, lone], pushed) => {
  const empty = await liveBet(a, [lone]);
  const invited = await a.ok('POST', '/bets', { ...FREE, deadline: inDays(1), side_b: idsOf(b, lone) });
  await b.ok('POST', `/bets/${invited.id}/accept`);
  const bet = await liveBet(a, [b, mate]);
  await expire(bet);
  await settleBets();
  await b.ok('POST', `/bets/${bet.id}/answer`, { winner: 'b' });
  await mate.ok('POST', `/bets/${bet.id}/answer`, { winner: 'a' });
  await deactivate(mate);
  await deactivate(lone);
  assert.equal((await a.ok('GET', `/bets/${bet.id}`)).answers.b, 'b', 'their answer no longer counts');
  await pushed();
  await settleBets();
  assert.equal((await a.ok('GET', `/bets/${empty.id}`)).status, 'off');
  const going = await a.ok('GET', `/bets/${invited.id}`);
  assert.deepEqual([going.status, going.side_b], ['live', [b.id]], 'someone who never agreed is not on a side');
}));

test('bets: a dispute judge who is deactivated can be replaced at once', () => crew(['ka', 'kb', 'kj', 'kk'], async ([a, b, judge, second]) => {
  const bet = await liveBet(a, [b]);
  await expire(bet);
  await settleBets();
  await a.ok('POST', `/bets/${bet.id}/answer`, { winner: 'a' });
  await b.ok('POST', `/bets/${bet.id}/answer`, { winner: 'b' });
  await a.ok('POST', `/bets/${bet.id}/judge`, { user_id: judge.id });
  await deactivate(judge);
  assert.equal((await a.ok('GET', `/bets/${bet.id}`)).judge_id, null);
  assert.equal((await a.ok('POST', `/bets/${bet.id}/judge`, { user_id: second.id })).judge_id, second.id);
}));

// ---- the dare ----

const PROOF = { url: 'https://res.cloudinary.com/x/video/upload/p.mp4', public_id: 'huddle/p', kind: 'video', caption: 'done!' };
// A bet side A has won.
async function owedBet(a, sideB, extra = {}, others = []) {
  const bet = await liveBet(a, sideB, extra, others);
  await expire(bet);
  await settleBets();
  await a.ok('POST', `/bets/${bet.id}/answer`, { winner: 'a' });
  return sideB[0].ok('POST', `/bets/${bet.id}/answer`, { winner: 'a' });
}

test('bets: every loser posts proof, a winner accepts it, done', () => crew(['pa', 'pb', 'pc', 'pm', 'px'], async ([a, b, second, mate, stranger], pushed) => {
  const bet = await owedBet(a, [b, second], { side_a: [mate.id] }, [mate]);
  assert.equal(bet.status, 'owed');
  await pushed();
  const post = (u, body = PROOF) => u.call('POST', `/bets/${bet.id}/proofs`, body);
  const review = (u, proof, body) => u.call('POST', `/bets/${bet.id}/proofs/${proof.id}/review`, body);
  assert.equal((await post(a)).status, 403, 'winners owe nothing');
  assert.equal((await post(stranger)).status, 404);
  assert.equal((await post(b, { ...PROOF, url: 'http://x' })).status, 400);
  assert.equal((await post(b, { ...PROOF, kind: 'photo' })).status, 400);

  const [first] = (await post(b)).body.proofs;
  const { id, created_at, ...rest } = first;
  assert.ok(id && created_at);
  assert.deepEqual(rest, { user_id: b.id, url: PROOF.url, thumb_url: null, kind: 'video', caption: 'done!', status: 'pending', note: null });
  assert.deepEqual(got(await pushed(), /^pb posted proof for 'India wins Sunday'$/), idsOf(a, mate));
  assert.equal((await post(b)).status, 409, 'one at a time');
  assert.equal((await review(second, first, { ok: true })).status, 403, 'losers do not review');
  assert.equal((await review(a, { id: 999999 }, { ok: true })).status, 404);
  assert.equal((await review(a, first, {})).status, 400);

  const back = (await review(a, first, { ok: false, note: 'on camera' })).body;
  assert.deepEqual([back.status, back.proofs[0].status, back.proofs[0].note], ['owed', 'rejected', 'on camera']);
  assert.deepEqual((await pushed()), [{ to: b.id, body: "pa says not enough: 'on camera'" }]);
  assert.equal((await review(a, first, { ok: true })).status, 409, 'already reviewed');

  const again = (await post(b)).body.proofs.at(-1);
  assert.equal((await review(mate, again, { ok: true })).body.status, 'owed', 'the other loser still owes');
  assert.equal((await post(b)).status, 409, 'already accepted');
  const last = (await post(second)).body.proofs.at(-1);
  await pushed();
  const done = (await review(a, last, { ok: true })).body;
  assert.equal(done.status, 'done');
  assert.ok(done.done_at);
  assert.deepEqual(got(await pushed(), /^Done ✓ India wins Sunday$/), idsOf(a, b, second, mate));
  assert.equal((await post(b)).status, 409);
}));

test('bets: winners can let it go', () => crew(['ea', 'eb', 'ec'], async ([a, b, second], pushed) => {
  const bet = await owedBet(a, [b, second]);
  const go = (u) => u.call('POST', `/bets/${bet.id}/let-go`);
  assert.equal((await go(b)).status, 403);
  const proof = (await b.ok('POST', `/bets/${bet.id}/proofs`, PROOF)).proofs[0];
  await a.ok('POST', `/bets/${bet.id}/proofs/${proof.id}/review`, { ok: true });
  await pushed();
  const done = (await go(a)).body;
  assert.deepEqual([done.status, done.let_off_ids], ['done', [second.id]]);
  assert.deepEqual(got(await pushed(), /Done ✓/), idsOf(a, b, second));
  assert.equal((await go(a)).status, 409);
}));

test('bets: a deactivated loser no longer holds the bet up', () => crew(['ha', 'hb', 'hc'], async ([a, b, second]) => {
  const bet = await owedBet(a, [b, second]);
  const proof = (await b.ok('POST', `/bets/${bet.id}/proofs`, PROOF)).proofs[0];
  await a.ok('POST', `/bets/${bet.id}/proofs/${proof.id}/review`, { ok: true });
  await deactivate(second);
  await settleBets();
  assert.equal((await a.ok('GET', `/bets/${bet.id}`)).status, 'done');
}));

test('bets: reminders every 2 days, never twice', () => crew(['ma', 'mb', 'mc', 'mj'], async ([a, b, second, judge], pushed) => {
  const owed = await owedBet(a, [b, second]);
  await b.ok('POST', `/bets/${owed.id}/proofs`, PROOF);
  const asking = await liveBet(a, [b]);
  await expire(asking);
  const judged = await liveBet(a, [b], { decider: 'judge', judge_id: judge.id }, [judge]);
  await expire(judged);
  await settleBets();
  await a.ok('POST', `/bets/${asking.id}/answer`, { winner: 'a' });
  await pushed();
  const at = async (days) => {
    await Promise.all([settleBets(inDays(days)), settleBets(inDays(days))]);
    const p = await pushed();
    return [got(p, /^Still owe: 50 push-ups$/), got(p, /^Still waiting: who won/)];
  };
  const everyone = [[second.id], idsOf(b, judge)]; // not b for the dare: that proof is waiting for a winner
  assert.deepEqual(await at(0), [[], []], 'they were only just told');
  assert.deepEqual(await at(2.01), everyone);
  assert.deepEqual(await at(3), [[], []]);
  assert.deepEqual(await at(4.02), everyone);
}));

test('bets: done ones show in memories, secret ones only to those in them', () => crew(['ya', 'yb', 'yx'], async ([a, b, stranger]) => {
  const day = shift(today(), -1);
  const finished = async (extra) => {
    const bet = await owedBet(a, [b], extra);
    await a.ok('POST', `/bets/${bet.id}/let-go`);
    // 00:30 in the calendar timezone is still the day before in UTC.
    await db.query(`UPDATE bets SET done_at = ($2 || ' 00:30')::timestamp AT TIME ZONE 'Asia/Kolkata' WHERE id = $1`, [bet.id, day]);
    return bet.id;
  };
  const secret = await finished({ secret: true });
  const onDay = async (u) => (await u.ok('GET', '/memories')).timeline.find((m) => m.day === day);
  assert.ok(!((await onDay(stranger))?.bets ?? []).some((x) => x.id === secret));
  const open = await finished({});
  const seen = (await onDay(stranger)).bets;
  assert.ok(seen.some((x) => x.id === open && x.status === 'done'));
  assert.ok(!seen.some((x) => x.id === secret));
  assert.ok(!(await api('GET', '/memories', { token: adminToken })).body.timeline.some((m) => m.bets.some((x) => x.id === secret)));
  assert.ok((await onDay(b)).bets.some((x) => x.id === secret));
}));

test('bets: outsiders see only the final score, or they could follow private check-ins', () => crew(['za', 'zb', 'zx'], async ([a, b, stranger]) => {
  const c = await challenge(a, [b]);
  const bet = await a.ok('POST', '/bets', { title: 'Gym', dare: 'chai', challenge_id: c.id, side_b: [b.id] });
  await b.ok('POST', `/bets/${bet.id}/accept`);
  await checkins(c, a, 2);
  const scores = async (u) => { const x = await u.ok('GET', `/bets/${bet.id}`); return [x.score_a, x.score_b]; };
  assert.deepEqual(await scores(b), [2, 0]);
  assert.deepEqual(await scores(stranger), [null, null]);
  const listed = (await stranger.ok('GET', '/bets')).find((x) => x.id === bet.id);
  assert.deepEqual([listed.score_a, listed.score_b], [null, null]);
  await setEnd(c, shift(today(), -2));
  await settleBets();
  assert.deepEqual(await scores(stranger), [2, 0]);
}));

test('bets: with the location check on, only checked days count', () => crew(['qa', 'qb'], async ([a, b]) => {
  const c = await challenge(a, [b]);
  for (const u of [a, b]) await u.ok('POST', `/challenges/${c.id}/checkins`, { day: shift(today(), -1) });
  const spot = { lat: 12.9, lng: 77.5, accuracy: 20, mocked: false };
  const scores = async (id) => { const x = await a.ok('GET', `/bets/${id}`); return [x.score_a, x.score_b]; };
  const bet = await a.ok('POST', '/bets', { title: 'Gym', dare: 'x', challenge_id: c.id, side_b: [b.id] });
  await b.ok('POST', `/bets/${bet.id}/accept`);
  assert.deepEqual(await scores(bet.id), [1, 1], 'no check: every day counts');
  await db.query('UPDATE challenges SET location_check = true WHERE id = $1', [c.id]);
  await a.ok('POST', `/challenges/${c.id}/spot`, { name: 'Cult', ...spot });
  await a.ok('POST', `/challenges/${c.id}/checkins`, spot);
  assert.deepEqual(await scores(bet.id), [1, 0]);
}));

test('bets: opening one that is due moves it on, without waiting for the scheduler', () => crew(['ia', 'ib', 'ix'], async ([a, b, stranger], pushed) => {
  const late = async (bet) => db.query("UPDATE bets SET deadline = now() - interval '1 minute' WHERE id = $1", [bet.id]);
  const one = await liveBet(a, [b]);
  const two = await liveBet(a, [b]);
  const hidden = await liveBet(a, [b], { secret: true });
  const waiting = await a.ok('POST', '/bets', { ...FREE, deadline: inDays(1), side_b: [b.id] });
  const later = await liveBet(a, [b]);
  const c = await challenge(a, [b]);
  const onC = await a.ok('POST', '/bets', { title: 'Gym', dare: 'x', challenge_id: c.id, side_b: [b.id] });
  await b.ok('POST', `/bets/${onC.id}/accept`);
  for (const x of [one, two, hidden, waiting]) await late(x);
  await pushed();
  assert.equal((await a.ok('GET', `/bets/${one.id}`)).status, 'deciding');
  assert.deepEqual(got(await pushed(), /Time's up/), idsOf(a, b));
  await stranger.ok('GET', '/bets');
  const status = async (x) => (await db.query('SELECT status FROM bets WHERE id = $1', [x.id])).rows[0].status;
  assert.deepEqual([await status(two), await status(waiting), await status(hidden)], ['deciding', 'off', 'live'], 'only bets the viewer can see');
  const list = await a.ok('GET', '/bets');
  const at = (x) => list.find((y) => y.id === x.id).status;
  assert.deepEqual([at(two), at(hidden), at(waiting), at(later), at(onC)], ['deciding', 'deciding', 'off', 'live', 'live']);
  await setEnd(c, shift(today(), -1));
  assert.equal((await a.ok('GET', `/bets/${onC.id}`)).status, 'live', 'one day to log late');
  await setEnd(c, shift(today(), -2));
  assert.equal((await a.ok('GET', `/bets?challenge_id=${c.id}`))[0].status, 'even');
  await pushed();
  await a.ok('GET', '/bets');
  assert.deepEqual(await pushed(), [], 'told once');
}));
