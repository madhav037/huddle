import { test } from 'node:test';
import assert from 'node:assert/strict';
import { api, makeUser, adminToken, db, push } from './helpers.js';
const { metresBetween } = await import('../src/routes/challenges.js'); // dynamic: db.js must load after helpers sets DATABASE_URL

const today = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Kolkata' }).format(new Date());
const shift = (d, n) => new Date(Date.parse(`${d}T00:00:00Z`) + n * 864e5).toISOString().slice(0, 10);
const GYM = { lat: 12.9716, lng: 77.5946, accuracy: 20, mocked: false };
const north = (m, accuracy = 20) => ({ ...GYM, lat: GYM.lat + m / 111195, accuracy });

test('distance in metres', () => {
  assert.ok(Math.abs(metresBetween(GYM, north(500)) - 500) < 1);
  assert.ok(Math.abs(metresBetween({ lat: 0, lng: 179.999 }, { lat: 0, lng: -179.999 }) - 222) < 1, 'across the date line');
});

test('location-checked challenge: check in only at your own spot, only today', async () => {
  const sent = [];
  const realSend = push.send;
  push.send = async (tokens, title, body) => void (tokens.length && sent.push([tokens, body]));
  const pushed = async () => { await push.idle(); return sent.splice(0); };
  try {
    const [owner, ana, stranger] = await Promise.all(['lown', 'lana', 'lstr'].map((n) => makeUser(adminToken, n)));
    for (const u of [owner, ana]) await api('POST', '/devices', { token: u.token, body: { token: `ltok-${u.id}`, platform: 'android' } });
    const t = today();
    const c = (await api('POST', '/challenges', { token: owner.token, body: { title: 'Gym', goal_per_week: 5, start_day: shift(t, -5), end_day: shift(t, 20), member_ids: [ana.id] } })).body;
    assert.equal(c.location_check, false, 'off unless asked for');
    const go = (u, path, body) => api('POST', `/challenges/${c.id}/${path}`, { token: u.token, body });
    const fails = async (r, re) => { const x = await r; assert.equal(x.status, 400, JSON.stringify(x.body)); assert.match(x.body.error, re); };

    await fails(go(owner, 'spot', { name: 'Cult', ...GYM }), /no location check/);
    await go(ana, 'accept');
    await pushed();
    assert.equal((await api('PATCH', `/challenges/${c.id}`, { token: owner.token, body: { location_check: true } })).body.location_check, true);
    const on = await pushed();
    assert.deepEqual(on.map((x) => x[0]), [[`ltok-${ana.id}`]]);
    assert.match(on[0][1], /turned on the location check/);
    await api('PATCH', `/challenges/${c.id}`, { token: owner.token, body: { location_check: true, title: 'Gym!' } });
    assert.deepEqual(await pushed(), [], 'unchanged rule is silent');

    await fails(go(ana, 'checkins', {}), /update ETP/);
    await fails(go(ana, 'checkins', GYM), /save your spot first/);
    assert.equal((await go(stranger, 'spot', { name: 'x', ...GYM })).status, 404);
    await fails(go(ana, 'spot', { name: 'Cult', ...GYM, accuracy: 2000 }), /too vague/);
    await fails(go(ana, 'spot', { name: 'Cult', ...GYM, mocked: true }), /fake location/);
    await fails(go(ana, 'spot', { name: 'Cult', ...GYM, mocked: undefined }), /mocked/);
    await fails(go(ana, 'spot', { name: 'Cult', ...GYM, lat: 91 }), /lat/);
    const spot = (await go(ana, 'spot', { name: 'Cult', ...GYM })).body;
    assert.deepEqual(spot, { user_id: ana.id, name: 'Cult', lat: GYM.lat, lng: GYM.lng, active_from: t });
    assert.deepEqual(await pushed(), [[[`ltok-${owner.id}`], 'lana saved their spot: Cult']], 'a spot at home gets noticed');

    await fails(go(ana, 'checkins', north(5000)), /5\.0 km from Cult/);
    await fails(go(ana, 'checkins', north(130)), /130 m from Cult/);
    await fails(go(ana, 'checkins', north(0, 500)), /too vague/);
    await fails(go(ana, 'checkins', { ...GYM, mocked: true }), /fake location/);
    await fails(go(ana, 'checkins', { ...GYM, mocked: undefined }), /mocked/);
    await fails(go(ana, 'checkins', { ...GYM, day: shift(t, -1) }), /only check in for today/);
    await fails(go(owner, 'checkins', GYM), /save your spot first/, "someone else's spot is no use");
    assert.deepEqual((await go(ana, 'checkins', north(110))).body, { user_id: ana.id, day: t, minutes: null, verified: true });

    // Moving the spot: others are told, and it counts from tomorrow.
    assert.equal((await go(ana, 'spot', { name: 'Home', ...north(9000) })).body.active_from, shift(t, 1));
    assert.deepEqual(await pushed(), [[[`ltok-${owner.id}`], 'lana changed their spot to Home']]);
    await fails(go(ana, 'checkins', north(9000)), /counts from tomorrow/);
    await db.query('UPDATE challenge_spots SET active_from = $1 WHERE user_id = $2', [t, ana.id]);
    assert.equal((await go(ana, 'checkins', north(9000))).status, 200);

    const spots = async (u) => (await api('GET', `/challenges/${c.id}`, { token: u.token })).body.spots;
    assert.deepEqual((await spots(owner)).map((s) => s.name), ['Home']);
    await api('PATCH', `/challenges/${c.id}`, { token: owner.token, body: { member_ids: [ana.id, stranger.id] } });
    assert.deepEqual((await spots(owner)).map((s) => s.name), ['Home'], 'inviting someone keeps spots');
    assert.deepEqual(await spots(stranger), [], 'a pending invitee sees no spots');
    // Days marked while the check is off are unverified; a verified day stays verified.
    const check = (on) => api('PATCH', `/challenges/${c.id}`, { token: owner.token, body: { location_check: on } });
    await check(false);
    assert.equal((await go(ana, 'checkins', { day: shift(t, -1), verified: true })).body.verified, false, 'the phone cannot claim it');
    assert.equal((await go(ana, 'checkins', { minutes: 30 })).body.verified, true);
    assert.equal((await go(owner, 'checkins', {})).body.verified, false);
    await check(true);
    await go(owner, 'spot', { name: 'Mine', ...GYM });
    assert.equal((await go(owner, 'checkins', GYM)).body.verified, true, 'checking in at the spot verifies the day');
    const seen = (await api('GET', `/challenges/${c.id}`, { token: owner.token })).body.checkins;
    assert.deepEqual(seen.filter((k) => k.user_id === ana.id).map((k) => [k.day, k.verified]), [[shift(t, -1), false], [t, true]]);
    const cal = async (u) => (await api('GET', `/challenges/days?from=${shift(t, -9)}&to=${t}`, { token: u.token })).body.map((k) => [k.day, k.unverified]);
    assert.deepEqual(await cal(ana), [[shift(t, -1), true], [t, false]]);
    await check(false);
    assert.deepEqual(await cal(ana), [[shift(t, -1), true], [t, false]], 'turning it off hides nothing');
    await check(true);
    await go(ana, 'leave');
    assert.deepEqual((await spots(owner)).map((s) => s.name), ['Mine'], 'leaving removes your spot');
    await api('PATCH', `/challenges/${c.id}`, { token: owner.token, body: { member_ids: [] } });
    assert.deepEqual((await spots(owner)).map((s) => s.name), ['Mine']);
  } finally {
    await push.idle();
    push.send = realSend;
  }
});
