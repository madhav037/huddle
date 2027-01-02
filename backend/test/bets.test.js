import { test } from 'node:test';
import assert from 'node:assert/strict';
import { api, makeUser, adminToken, db, push } from './helpers.js';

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
