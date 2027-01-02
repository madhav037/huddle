import { test } from 'node:test';
import assert from 'node:assert/strict';
import { api, makeUser, adminToken, db, push, places } from './helpers.js';

const today = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Kolkata' }).format(new Date());
const shift = (d, n) => new Date(Date.parse(`${d}T00:00:00Z`) + n * 864e5).toISOString().slice(0, 10);

// Runs fn with a fake internet: { url: { to } | { html } | { status } | Error }. Returns the urls fetched.
async function web(pages, fn) {
  const real = places.fetch;
  const seen = [];
  places.fetch = async (url, opts) => {
    seen.push(String(url));
    assert.equal(opts.redirect, 'manual');
    const p = pages[String(url)];
    if (!p) throw new Error(`unexpected fetch ${url}`);
    if (p instanceof Error) throw p;
    return new Response(p.html ?? null, { status: p.status ?? (p.to ? 302 : 200), headers: p.to ? { location: p.to } : {} });
  };
  try {
    await fn();
  } finally {
    places.fetch = real;
  }
  return seen;
}
const resolve = (link) => api('POST', '/places/resolve', { token: adminToken, body: { link } });
const NOT_MAPS = "That isn't a Google Maps or Apple Maps link.";
const NO_PIN = 'That link has no pin in it. Open the place itself in Maps, tap Share and copy the link.';
const OFFLINE = "Couldn't open that link. Check your connection and try again.";

test('places: reads the pin straight from a full link', async () => {
  const at = (name, lat = 12.9716, lng = 77.5946) => ({ name, lat, lng });
  const cases = [
    // !3d!4d is the place; @ is only where the map was centred.
    ['https://www.google.com/maps/place/Cult+Fit+%26+Gym/@12.5,77.1,17z/data=!3m1!4b1!4m6!3m5!1s0x3bae:0x71!8m2!3d12.9716!4d77.5946!16s%2Fg%2F11?entry=ttu', at('Cult Fit & Gym')],
    ['https://www.google.co.in/maps/place/Caf%C3%A9/@12.9716,77.5946,17z', at('Café')],
    ['https://www.google.com/maps/@12.9716,77.5946,15z', at(null)],
    ['https://maps.google.com/?q=12.9716,77.5946', at(null)],
    ['https://maps.google.com/maps?q=loc:12.9716,+77.5946', at(null)],
    ['https://google.com/maps/search/?api=1&query=12.9716%2C77.5946', at(null)],
    ['https://www.google.com/maps/search/12.9716,+77.5946?entry=tts', at(null)],
    ['https://maps.google.com/maps?ll=-33.5,-70.25&q=Gym', at('Gym', -33.5, -70.25)],
    ['https://www.google.com/maps/place/12%C2%B058\'17.8%22N+77%C2%B035\'40.6%22E/@1,2,17z/data=!8m2!3d12.9716!4d77.5946', at(null)],
    ['https://www.google.com/maps/place/100%/@12.9716,77.5946,17z', at('100%')],
    ['https://maps.apple.com/?ll=12.9716,77.5946&q=Cult%20Fit', at('Cult Fit')],
    ['https://maps.apple.com/place?address=x&coordinate=12.9716,77.5946&name=Cult%20Fit', at('Cult Fit')],
    ['https://maps.apple.com/?sll=12.9716,77.5946&q=12.9716,77.5946', at(null)],
    ['Meet here: https://maps.google.com/?q=12.9716,77.5946', at(null)], // share sheets add words
  ];
  const seen = await web({}, async () => {
    for (const [link, want] of cases) {
      const r = await resolve(link);
      assert.deepEqual([r.status, r.body], [200, want], link);
    }
  });
  assert.deepEqual(seen, [], 'nothing to fetch');
});

test('places: follows short links, only to Google and Apple Maps', async () => {
  const FULL = 'https://www.google.com/maps/place/Cult/@1,2,17z/data=!8m2!3d12.5!4d77.5';
  const S = 'https://maps.app.goo.gl/abc';
  const hop = (n) => `https://maps.app.goo.gl/h${n}`;
  const is = async (pages, link, status, want, fetched) => {
    const seen = await web(pages, async () => {
      const r = await resolve(link);
      assert.deepEqual([r.status, r.body.error ?? r.body], [status, want], link);
    });
    if (fetched !== undefined) assert.equal(seen.length, fetched, `${link} fetched ${seen}`);
  };
  const cult = { name: 'Cult', lat: 12.5, lng: 77.5 };
  await is({ [S]: { to: FULL } }, S, 200, cult, 1);
  await is({ [S]: { to: FULL } }, 'maps.app.goo.gl/abc', 200, cult, 1);
  await is({ 'https://goo.gl/maps/x': { to: '/maps/y' }, 'https://goo.gl/maps/y': { to: FULL } }, 'http://goo.gl/maps/x', 200, cult, 2);
  await is({ 'https://maps.apple/p/x': { to: 'https://maps.apple.com/place?coordinate=12.5,77.5&name=Cult' } }, 'https://maps.apple/p/x', 200, cult, 1);

  // Never leaves the allowed hosts, whatever the link or a redirect says.
  for (const bad of ['https://maps.google.com.evil.com/?q=1.5,2.5', 'https://evil.com/maps/@1.5,2.5', 'https://evilgoogle.com/maps/@1.5,2.5',
    'https://maps.google.com@evil.com/?q=1.5,2.5', 'https://maps.google.com:8080/?q=1.5,2.5', 'https://goo.gl/abc', 'https://www.google.com/search?q=1.5,2.5',
    'http://169.254.169.254/latest', 'ftp://maps.google.com/?q=1.5,2.5', 'just words', '']) {
    await is({}, bad, 400, NOT_MAPS, 0);
  }
  for (const to of ['https://evil.com/maps/@1.5,2.5', 'http://127.0.0.1/maps/@1.5,2.5', 'https://maps.google.com.evil.com/?q=1.5,2.5', 'javascript:x']) {
    await is({ [S]: { to } }, S, 400, NO_PIN, undefined);
  }

  // At most 5 hops.
  const chain = (n) => Object.fromEntries(Array.from({ length: n }, (_, i) => [hop(i), { to: i === n - 1 ? FULL : hop(i + 1) }]));
  await is(chain(5), hop(0), 200, cult, 5);
  await is(chain(6), hop(0), 400, NO_PIN, 5);

  // A page is only good for the address it names. Google's preview image is centred on whoever asks, not on the place.
  const P = 'https://www.google.com/maps/place/Cult/data=!4m2!3m1!1s0x3bae:0x71';
  const preview = '<meta content="https://maps.google.com/maps/api/staticmap?center=23.5%2C72.5&amp;zoom=11" property="og:image">';
  await is({ [P]: { html: preview } }, P, 400, NO_PIN, 1);
  await is({ [P]: { html: `${preview}<link href="${FULL}" rel="canonical">` } }, P, 200, cult);
  await is({ [S]: { html: '<meta http-equiv="refresh" content="0;url=https://maps.google.com/?q=12.5,77.5&amp;z=3">' } }, S, 200, { ...cult, name: null });
  await is({ [S]: { html: '<link rel="canonical" href="https://evil.com/maps/@1.5,2.5">' } }, S, 400, NO_PIN);

  await is({ [S]: new Error('ECONNRESET') }, S, 502, OFFLINE);
  await is({ [S]: new DOMException('slow', 'TimeoutError') }, S, 502, OFFLINE);
  await is({ [S]: { status: 503 } }, S, 502, OFFLINE);
  await is({ [S]: { status: 404 } }, S, 400, NO_PIN);
  await is({ 'https://maps.google.com/?q=95.5,77.5': { html: '' } }, 'https://maps.google.com/?q=95.5,77.5', 400, NO_PIN); // no such latitude
  assert.equal((await api('POST', '/places/resolve', { body: { link: FULL } })).status, 401);
});

const PIN = { place_lat: 12.9716, place_lng: 77.5946 };
const here = (m = 0) => ({ lat: PIN.place_lat + m / 111195, lng: PIN.place_lng, accuracy: 20, mocked: false });

// An owner and a member in one challenge, with pushes to the member captured.
async function pair(name, body, fn) {
  const sent = [];
  const realSend = push.send;
  const [owner, ana] = await Promise.all([`${name}o`, `${name}a`].map((n) => makeUser(adminToken, n)));
  push.send = async (tokens, title, text) => void (tokens.includes(`pin-${ana.id}`) && sent.push(text));
  try {
    await api('POST', '/devices', { token: ana.token, body: { token: `pin-${ana.id}`, platform: 'android' } });
    const t = today();
    const made = await api('POST', '/challenges', { token: owner.token, body: { title: 'Gym', goal_per_week: 5, start_day: shift(t, -5), end_day: shift(t, 20), member_ids: [ana.id], ...body } });
    assert.equal(made.status, 200, JSON.stringify(made.body));
    const c = made.body;
    await api('POST', `/challenges/${c.id}/accept`, { token: ana.token });
    const pushed = async () => { await push.idle(); return sent.splice(0); };
    await pushed();
    const patch = (b) => api('PATCH', `/challenges/${c.id}`, { token: owner.token, body: b });
    const go = (u, path, b = {}) => api('POST', `/challenges/${c.id}/${path}`, { token: u.token, body: b });
    await fn({ owner, ana, c, patch, go, pushed });
  } finally {
    await push.idle();
    push.send = realSend;
  }
}
const error = (r, status, re) => { assert.equal(r.status, status, JSON.stringify(r.body)); assert.match(r.body.error, re); };

test('pinned challenge: everyone checks in at the one place', () => pair('pin', { place: 'Cult Fit', location_check: true, ...PIN }, async ({ owner, ana, c, patch, go, pushed }) => {
  assert.deepEqual([c.place_lat, c.place_lng], [PIN.place_lat, PIN.place_lng]);
  error(await go(ana, 'spot', { name: 'Home', ...here(9000) }), 400, /^this challenge has one place for everyone$/);
  error(await go(ana, 'checkins', here(2300)), 400, /^you're 2\.3 km from Cult Fit: check in when you get there$/);
  error(await go(ana, 'checkins', { ...here(), mocked: true }), 400, /fake location/);
  error(await go(ana, 'checkins', {}), 400, /update ETP/);
  assert.equal((await go(ana, 'checkins', here(110))).body.verified, true);
  assert.equal((await go(owner, 'checkins', here())).body.verified, true);

  for (const half of [{ place_lat: 1 }, { place_lng: 1 }, { place_lat: 1, place_lng: null }]) error(await patch(half), 400, /^place_lat and place_lng go together$/);
  error(await patch({ place_lat: 91, place_lng: 1 }), 400, /place_lat/);
  assert.deepEqual(await pushed(), []);

  // An old app resends everything it knows, and knows nothing of pins.
  assert.equal((await patch({ title: 'Gym!', place: 'Cult Fit', location_check: true })).body.place_lat, PIN.place_lat);
  assert.equal((await patch(PIN)).status, 200);
  assert.deepEqual(await pushed(), [], 'the same pin is silent');
  assert.equal((await patch({ place: 'Gold', place_lat: -33.5, place_lng: -70.25 })).body.place_lng, -70.25);
  assert.deepEqual(await pushed(), ['pino moved the check-in place to Gold']);
  error(await go(ana, 'checkins', here()), 400, /km from Gold/);
  await patch({ place: null });
  error(await go(ana, 'checkins', here()), 400, /km from the pinned place:/);
  await patch({ location_check: false });
  await pushed();
  await patch({ location_check: true });
  assert.deepEqual(await pushed(), ['pino turned on the location check. Check in at the pinned place.']);

  // Without the pin it is back to everyone's own spot.
  const off = (await patch({ place_lat: null, place_lng: null })).body;
  assert.deepEqual([off.place_lat, off.place_lng], [null, null]);
  assert.deepEqual(await pushed(), ["pino removed the check-in place. Save your spot next time you're there."]);
  error(await go(ana, 'checkins', here()), 400, /save your spot first/);
  await go(owner, 'spot', { name: 'https://maps.app.goo.gl/zz', ...here() });
  assert.deepEqual(await pushed(), ['pino saved their spot'], 'a link is never shown as text');
  error(await go(owner, 'checkins', here(5000)), 400, /5\.0 km from your spot:/);
}));

test('challenge place: a pasted link becomes a pin', () => pair('lnk', {}, async ({ owner, ana, c, patch, pushed }) => {
  const S = 'https://maps.app.goo.gl/abc';
  const long = `https://www.google.com/maps/place/${'Very+Long+Gym+'.repeat(10)}/data=!8m2!3d12.5!4d77.5`;
  const pinOf = (r) => [r.status, r.body.place, r.body.place_lat, r.body.place_lng];
  await web({ [S]: { to: 'https://maps.google.com/?q=12.9716,77.5946' } }, async () => {
    assert.deepEqual(pinOf(await patch({ place: S })), [200, 'Pinned place', PIN.place_lat, PIN.place_lng]);
  });
  assert.deepEqual(await pushed(), ['lnko moved the check-in place']);
  const r = await patch({ place: long });
  assert.deepEqual([r.status, r.body.place.length <= 80, r.body.place_lat], [200, true, 12.5]);
  error(await patch({ place: 'https://cult.fit/gyms' }), 400, /^That isn't a Google Maps/);
  await web({ [S]: new Error('down') }, async () => error(await patch({ place: S }), 400, /^Couldn't open that link/));
  const body = { title: 'Run', goal_per_week: 3, start_day: today(), end_day: shift(today(), 9), place: 'https://maps.apple.com/?ll=12.5,77.5&q=Park' };
  assert.deepEqual(pinOf(await api('POST', '/challenges', { token: owner.token, body })), [200, 'Park', 12.5, 77.5]);

  // Someone else's challenge: refused before anything is fetched.
  error(await api('PATCH', `/challenges/${c.id}`, { token: ana.token, body: { place: S } }), 403, /only the owner/);

  // An old row that still holds a link: an old app resends it with every edit, which must keep working offline.
  await db.query('UPDATE challenges SET place = $2, place_lat = NULL, place_lng = NULL WHERE id = $1', [c.id, S]);
  assert.deepEqual(pinOf(await patch({ title: 'New title', place: S })), [200, S, null, null]);
}));

test('challenge: the check and the pin stay put while a bet runs', () => pair('bet', { place: 'Cult', location_check: true, ...PIN }, async ({ owner, ana, c, patch }) => {
  const made = await api('POST', '/bets', { token: owner.token, body: { title: 'Who skips', dare: '50 push-ups', challenge_id: c.id, side_b: [ana.id] } });
  assert.equal(made.status, 200, JSON.stringify(made.body));
  for (const b of [{ location_check: false }, { place_lat: 1, place_lng: 1 }, { place_lat: null, place_lng: null }]) {
    error(await patch(b), 409, /^1 bet is running on this challenge$/);
  }
  assert.equal((await patch({ title: 'Renamed', location_check: true, ...PIN })).status, 200);
}));
