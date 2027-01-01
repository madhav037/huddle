import { test } from 'node:test';
import assert from 'node:assert/strict';
import jwt from 'jsonwebtoken';
import { api, login, makeUser, adminToken, db, push } from './helpers.js';

const call = (u, method, path, body) => api(method, path, { token: u.token, body });
const DAY = 86400000;
const at = (days, hours = 0) => new Date(Math.floor(Date.now() / DAY) * DAY + days * DAY + hours * 3600000).toISOString();

async function capturePushes(fn) {
  const sent = [];
  const real = push.send;
  push.send = async (tokens, title, body) => void (tokens.length && sent.push({ tokens: [...tokens].sort(), title, body }));
  try {
    await fn(async () => {
      await push.idle();
      return sent.splice(0);
    });
  } finally {
    await push.idle();
    push.send = real;
  }
}
const device = (u) => call(u, 'POST', '/devices', { token: `rf-${u.id}`, platform: 'android' });

test('someone deactivated does not block editing events, groups and challenges', async () => {
  const [a, gone, never] = [await makeUser(adminToken, 'rfa'), await makeUser(adminToken, 'rfb'), await makeUser(adminToken, 'rfc')];
  const ev = (await call(a, 'POST', '/events', { title: 'x', kind: 'plan', starts_at: at(5), ends_at: at(5, 2), attendee_ids: [gone.id] })).body;
  const li = (await call(a, 'POST', '/lists', { name: 'g', member_ids: [gone.id] })).body;
  const ch = (await call(a, 'POST', '/challenges', { title: 'c', goal_per_week: 3, start_day: '2031-01-01', end_day: '2031-02-01', member_ids: [gone.id] })).body;
  for (const u of [gone, never]) await api('PATCH', `/admin/users/${u.id}`, { token: adminToken, body: { active: false } });

  for (const [path, key] of [[`/events/${ev.id}`, 'attendee_ids'], [`/lists/${li.id}`, 'member_ids'], [`/challenges/${ch.id}`, 'member_ids']]) {
    assert.equal((await call(a, 'PATCH', path, { [key]: [gone.id] })).status, 200, `${path} keeps them`);
    assert.equal((await call(a, 'PATCH', path, { [key]: [gone.id, never.id] })).status, 400, `${path} can't add someone inactive`);
    assert.equal((await call(a, 'PATCH', path, { [key]: [] })).status, 200, `${path} can remove them`);
    assert.equal((await call(a, 'PATCH', path, { [key]: [gone.id] })).status, 400, `${path} can't add them back`);
  }
});

test('photos survive their event being deleted or un-synced, for the uploader only', async () => {
  const [owner, friend, other] = [await makeUser(adminToken, 'pho'), await makeUser(adminToken, 'phf'), await makeUser(adminToken, 'phx')];
  const day = '2024-03-01';
  const times = { starts_at: '2024-03-01T10:00:00Z', ends_at: '2024-03-01T12:00:00Z' };
  const sync = (events) => call(owner, 'POST', '/events/sync', { from: '2024-02-01T00:00:00Z', to: '2024-04-01T00:00:00Z', events });
  const snap = async (eventId) =>
    (await call(friend, 'POST', '/media', { day, event_id: eventId, kind: 'photo', url: 'https://x.test/a.jpg', public_id: 'a' })).body.id;
  const sees = async (u, id) => (await call(u, 'GET', `/media?from=${day}&to=${day}`)).body.some((m) => m.id === id);

  const secret = (await call(owner, 'POST', '/events', { title: 's', kind: 'plan', visibility: 'private', ...times, attendee_ids: [friend.id] })).body;
  await call(friend, 'POST', `/events/${secret.id}/rsvp`, { rsvp: 'going' });
  const p1 = await snap(secret.id);
  assert.equal(await sees(owner, p1), true);
  assert.equal(await sees(other, p1), false);
  assert.equal((await call(owner, 'DELETE', `/events/${secret.id}`)).status, 200);

  await call(owner, 'PATCH', '/me', { sync_visibility: 'everyone' });
  await sync([{ external_id: 'e', title: 'Concert', ...times }]);
  const concert = (await call(owner, 'GET', '/events?from=2024-03-01T00:00:00Z&to=2024-03-02T00:00:00Z')).body.find((e) => e.title === 'Concert');
  const p2 = await snap(concert.id);
  await sync([]);

  for (const id of [p1, p2]) {
    assert.equal(await sees(friend, id), true, 'the uploader keeps it');
    assert.equal(await sees(other, id), false, 'it does not become public');
    assert.equal(await sees(owner, id), false);
  }
  const memories = async (u) => (await call(u, 'GET', '/memories?before=2024-03-02&limit=1')).body.timeline.flatMap((m) => m.media.map((x) => x.id));
  assert.ok((await memories(friend)).includes(p1));
  assert.ok(!(await memories(other)).includes(p1));
  const plain = (await call(friend, 'POST', '/media', { day, kind: 'photo', url: 'https://x.test/b.jpg', public_id: 'b' })).body.id;
  assert.equal(await sees(other, plain), true, 'photos never tied to an event stay visible to all');
  assert.equal((await call(friend, 'DELETE', `/media/${p1}`)).status, 200);
});

test('an admin password reset signs the person out everywhere and stops their pushes', async () => {
  const u = await makeUser(adminToken, 'rst');
  await device(u);
  // Tokens issued before versions existed keep working until the password changes.
  const legacy = jwt.sign({ uid: u.id }, process.env.JWT_SECRET);
  assert.equal((await api('GET', '/me', { token: legacy })).status, 200);
  const r = await api('PATCH', `/admin/users/${u.id}`, { token: adminToken, body: { display_name: 'Same' } });
  assert.equal(r.body.token_version, undefined);
  assert.equal((await call(u, 'GET', '/me')).status, 200, 'other edits do not sign out');
  await api('PATCH', `/admin/users/${u.id}`, { token: adminToken, body: { password: 'brandnew1' } });
  assert.equal((await call(u, 'GET', '/me')).status, 401);
  assert.equal((await api('GET', '/me', { token: legacy })).status, 401);
  assert.equal((await db.query('SELECT 1 FROM devices WHERE user_id = $1', [u.id])).rowCount, 0);
  assert.equal((await api('GET', '/me', { token: await login(u.username, 'brandnew1') })).status, 200);
});

test('moving or cancelling a plan tells the people invited', async () => {
  const [o, going, no, late] = [await makeUser(adminToken, 'mvo'), await makeUser(adminToken, 'mvg'), await makeUser(adminToken, 'mvn'), await makeUser(adminToken, 'mvl')];
  for (const u of [o, going, no, late]) await device(u);
  const rsvps = (e) => Object.fromEntries(e.attendees.map((x) => [x.user_id, x.rsvp]));
  await capturePushes(async (sent) => {
    const plan = (await call(o, 'POST', '/events', { title: 'Pizza', kind: 'plan', starts_at: at(5, 6), ends_at: at(5, 8), attendee_ids: [going.id, no.id] })).body;
    const path = `/events/${plan.id}`;
    await call(going, 'POST', `${path}/rsvp`, { rsvp: 'going' });
    await call(no, 'POST', `${path}/rsvp`, { rsvp: 'declined' });
    await sent();

    await call(o, 'PATCH', path, { title: 'Pizza!', starts_at: at(5, 6), ends_at: at(5, 8) });
    assert.deepEqual(await sent(), [], 'same time: nothing to say');

    let e = (await call(o, 'PATCH', path, { starts_at: at(5, 7), ends_at: at(5, 9) })).body;
    assert.equal(rsvps(e)[going.id], 'going', 'same day keeps answers');
    let [p, ...rest] = await sent();
    assert.deepEqual(rest, []);
    assert.deepEqual(p.tokens, [`rf-${going.id}`], 'not the owner, not who declined');
    assert.match(p.body, /^mvo moved Pizza! to .*12:30\spm$/);

    e = (await call(o, 'PATCH', path, { starts_at: at(7, 7), ends_at: at(7, 9), attendee_ids: [going.id, no.id, late.id] })).body;
    assert.deepEqual(rsvps(e), { [going.id]: 'pending', [no.id]: 'declined', [late.id]: 'pending' });
    const pushes = await sent();
    assert.equal(pushes.length, 2);
    assert.match(pushes.find((x) => x.tokens[0] === `rf-${going.id}`).body, /Can you still make it\?$/);
    assert.deepEqual(pushes.find((x) => x.title === 'New plan').tokens, [`rf-${late.id}`], 'new people only get the invite');

    await call(o, 'DELETE', path);
    assert.deepEqual(await sent(), [{ tokens: [`rf-${going.id}`, `rf-${late.id}`].sort(), title: 'Plan cancelled', body: 'mvo cancelled Pizza!' }]);

    // Already happened: fixing the date or deleting it is silent, and answers stay.
    const old = (await call(o, 'POST', '/events', { title: 'Old', kind: 'plan', starts_at: at(-9), ends_at: at(-9, 2), attendee_ids: [going.id] })).body;
    await call(going, 'POST', `/events/${old.id}/rsvp`, { rsvp: 'going' });
    await sent();
    e = (await call(o, 'PATCH', `/events/${old.id}`, { starts_at: at(-8), ends_at: at(-8, 2) })).body;
    assert.equal(rsvps(e)[going.id], 'going');
    await call(o, 'DELETE', `/events/${old.id}`);
    assert.deepEqual(await sent(), []);
  });
});

test('a dropped database connection does not crash the server', async () => {
  const kill = () =>
    db.query("SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = current_database() AND pid <> pg_backend_pid()");
  const settle = () => new Promise((r) => setTimeout(r, 200));
  await Promise.all([1, 2, 3].map(() => db.query('SELECT pg_sleep(0.05)'))); // several idle clients
  await kill();
  await settle();
  assert.equal((await api('GET', '/me', { token: adminToken })).status, 200);
  // Dropped in the middle of a transaction, between queries.
  await assert.rejects(db.tx(async (c) => {
    await kill();
    await settle();
    await c.query('SELECT 1');
  }));
  assert.equal((await api('GET', '/me', { token: adminToken })).status, 200);
});
