import { test } from 'node:test';
import assert from 'node:assert/strict';
import { expand } from '../src/repeat.js';
import { api, makeUser, adminToken } from './helpers.js';

const TZ = 'Asia/Kolkata';
const D = (s) => new Date(s);
const starts = (occ) => occ.map((o) => o.starts_at.toISOString());
const series = (startsAt, endsAt, freq, interval = 1, until = null) => ({ starts_at: startsAt, ends_at: endsAt, repeat: { freq, interval, until } });

test('repeat: weekly window starting after the first occurrence', () => {
  // Mondays 19:00 IST, first on 2031-01-06.
  const s = series('2031-01-06T13:30:00Z', '2031-01-06T15:30:00Z', 'weekly');
  const occ = expand(s, D('2031-02-01T00:00:00Z'), D('2031-02-15T00:00:00Z'), TZ);
  assert.deepEqual(starts(occ), ['2031-02-03T13:30:00.000Z', '2031-02-10T13:30:00.000Z']);
  assert.equal(occ[0].ends_at.toISOString(), '2031-02-03T15:30:00.000Z', 'duration kept');
});

test('repeat: monthly on the 31st skips short months', () => {
  const s = series('2031-01-31T04:30:00Z', '2031-01-31T05:30:00Z', 'monthly');
  assert.deepEqual(starts(expand(s, D('2031-01-01T00:00:00Z'), D('2031-08-01T00:00:00Z'), TZ)), [
    '2031-01-31T04:30:00.000Z', '2031-03-31T04:30:00.000Z', '2031-05-31T04:30:00.000Z', '2031-07-31T04:30:00.000Z',
  ]);
  assert.deepEqual(starts(expand(s, D('2035-01-01T00:00:00Z'), D('2035-04-01T00:00:00Z'), TZ)), [
    '2035-01-31T04:30:00.000Z', '2035-03-31T04:30:00.000Z',
  ]);
});

test('repeat: yearly Feb 29 only in leap years', () => {
  const s = series('2028-02-29T04:30:00Z', '2028-02-29T05:30:00Z', 'yearly');
  assert.deepEqual(starts(expand(s, D('2028-01-01T00:00:00Z'), D('2037-01-01T00:00:00Z'), TZ)), [
    '2028-02-29T04:30:00.000Z', '2032-02-29T04:30:00.000Z', '2036-02-29T04:30:00.000Z',
  ]);
});

test('repeat: until is inclusive and a local (IST) day', () => {
  const daily = series('2031-03-01T03:30:00Z', '2031-03-01T04:30:00Z', 'daily', 1, '2031-03-05');
  assert.equal(expand(daily, D('2031-01-01T00:00:00Z'), D('2032-01-01T00:00:00Z'), TZ).length, 5);
  // 01:00 IST on Mar 2 is 19:30 UTC on Mar 1: until Mar 3 means local Mar 2 and Mar 3.
  const late = series('2031-03-01T19:30:00Z', '2031-03-01T20:30:00Z', 'daily', 1, '2031-03-03');
  assert.deepEqual(starts(expand(late, D('2031-01-01T00:00:00Z'), D('2032-01-01T00:00:00Z'), TZ)), [
    '2031-03-01T19:30:00.000Z', '2031-03-02T19:30:00.000Z',
  ]);
});

test('repeat: interval 2, multi-day occurrence overlapping the window start, cap', () => {
  const daily2 = series('2031-03-01T03:30:00Z', '2031-03-01T04:30:00Z', 'daily', 2);
  assert.deepEqual(starts(expand(daily2, D('2031-03-01T00:00:00Z'), D('2031-03-07T00:00:00Z'), TZ)), [
    '2031-03-01T03:30:00.000Z', '2031-03-03T03:30:00.000Z', '2031-03-05T03:30:00.000Z',
  ]);
  // 3-day trip every 2 weeks; the Jan 15-18 occurrence overlaps a window starting Jan 17.
  const trip = series('2031-01-01T03:30:00Z', '2031-01-04T03:30:00Z', 'weekly', 2);
  assert.deepEqual(starts(expand(trip, D('2031-01-17T00:00:00Z'), D('2031-02-01T00:00:00Z'), TZ)), [
    '2031-01-15T03:30:00.000Z', '2031-01-29T03:30:00.000Z',
  ]);
  const forever = series('2031-03-01T03:30:00Z', '2031-03-01T04:30:00Z', 'daily');
  assert.equal(expand(forever, D('2031-01-01T00:00:00Z'), D('2041-01-01T00:00:00Z'), TZ).length, 1000);
});

test('repeat: local time is kept across DST in other zones', () => {
  // 10:00 New York stays 10:00 when DST starts on 2031-03-09.
  const s = series('2031-03-07T15:00:00Z', '2031-03-07T16:00:00Z', 'daily');
  assert.deepEqual(starts(expand(s, D('2031-03-08T00:00:00Z'), D('2031-03-11T00:00:00Z'), 'America/New_York')), [
    '2031-03-08T15:00:00.000Z', '2031-03-09T14:00:00.000Z', '2031-03-10T14:00:00.000Z',
  ]);
});

test('repeat API: create, expand in GET /events, series detail, busy blocks expand privately', async () => {
  const owner = await makeUser(adminToken, 'rep');
  const other = await makeUser(adminToken, 'repx');
  const body = {
    title: 'Football', visibility: 'everyone', starts_at: '2032-01-05T13:30:00.000Z', ends_at: '2032-01-05T15:00:00.000Z',
    repeat: { freq: 'weekly' },
  };
  const c = await api('POST', '/events', { token: owner.token, body });
  assert.equal(c.status, 200);
  assert.deepEqual(c.body.repeat, { freq: 'weekly', interval: 1, until: null });
  assert.equal(c.body.series_start, '2032-01-05T13:30:00.000Z');

  const win = '/events?from=2032-02-01T00:00:00Z&to=2032-02-15T00:00:00Z';
  const occ = (await api('GET', win, { token: other.token })).body.filter((e) => e.id === c.body.id);
  assert.deepEqual(occ.map((e) => [e.starts_at, e.ends_at]), [
    ['2032-02-02T13:30:00.000Z', '2032-02-02T15:00:00.000Z'],
    ['2032-02-09T13:30:00.000Z', '2032-02-09T15:00:00.000Z'],
  ]);
  assert.ok(occ.every((e) => e.series_start === '2032-01-05T13:30:00.000Z' && e.repeat.freq === 'weekly' && e.title === 'Football'));

  const detail = await api('GET', `/events/${c.body.id}`, { token: other.token });
  assert.equal(detail.body.starts_at, '2032-01-05T13:30:00.000Z', 'detail is the series (first occurrence)');
  assert.equal(detail.body.repeat.freq, 'weekly');

  // A one-off event has repeat null and series_start == starts_at.
  const one = (await api('POST', '/events', { token: owner.token, body: { ...body, repeat: undefined, title: 'Once' } })).body;
  assert.equal(one.repeat, null);
  assert.equal(one.series_start, one.starts_at);

  // Hidden series: busy blocks expand too, with only id/owner/times.
  const secret = (await api('POST', '/events', {
    token: owner.token,
    body: { ...body, title: 'Therapy', visibility: 'private', repeat: { freq: 'weekly', interval: 2, until: '2032-02-16' } },
  })).body;
  const busy = (await api('GET', win, { token: other.token })).body.filter((e) => e.id === secret.id);
  assert.deepEqual(busy.map((e) => e.starts_at), ['2032-02-02T13:30:00.000Z']);
  assert.ok(busy.every((e) => e.busy && Object.keys(e).sort().join() === 'all_day,busy,ends_at,id,owner_id,starts_at'));
  assert.ok(!JSON.stringify((await api('GET', win, { token: other.token })).body).includes('Therapy'));
  const late = await api('GET', '/events?from=2032-02-17T00:00:00Z&to=2032-03-31T00:00:00Z', { token: owner.token });
  assert.ok(!late.body.some((e) => e.id === secret.id), 'nothing after until');

  // repeat: null clears the series.
  const cleared = await api('PATCH', `/events/${secret.id}`, { token: owner.token, body: { repeat: null } });
  assert.equal(cleared.body.repeat, null);
  assert.ok(!(await api('GET', win, { token: owner.token })).body.some((e) => e.id === secret.id));
});

test('repeat API: validation', async () => {
  const u = await makeUser(adminToken, 'repv');
  const base = { title: 'x', starts_at: '2032-03-01T19:30:00Z', ends_at: '2032-03-01T20:30:00Z' };
  for (const repeat of [
    { freq: 'hourly' }, { freq: 'daily', interval: 0 }, { freq: 'daily', interval: 100 }, { freq: 'daily', until: '2032-3-1' },
    'weekly', [],
    // First occurrence is local (IST) 2032-03-02, so until Mar 1 is before it.
    { freq: 'daily', until: '2032-03-01' },
  ]) {
    assert.equal((await api('POST', '/events', { token: u.token, body: { ...base, repeat } })).status, 400, JSON.stringify(repeat));
  }
  assert.equal((await api('POST', '/events', { token: u.token, body: { ...base, repeat: { freq: 'daily', until: '2032-03-02' } } })).status, 200);

  const e = (await api('POST', '/events', { token: u.token, body: { ...base, repeat: { freq: 'daily', until: '2032-03-10' } } })).body;
  assert.equal((await api('PATCH', `/events/${e.id}`, { token: u.token, body: { starts_at: '2032-04-01T10:00:00Z', ends_at: '2032-04-01T11:00:00Z' } })).status, 400, 'moving past until');

  await api('POST', '/events/sync', {
    token: u.token,
    body: { from: '2032-03-01T00:00:00Z', to: '2032-04-01T00:00:00Z', events: [{ external_id: 'd1', title: 'Dev', starts_at: '2032-03-05T10:00:00Z', ends_at: '2032-03-05T11:00:00Z', all_day: false }] },
  });
  const dev = (await api('GET', '/events?from=2032-03-01T00:00:00Z&to=2032-04-01T00:00:00Z', { token: u.token })).body.find((x) => x.source === 'device');
  assert.equal((await api('PATCH', `/events/${dev.id}`, { token: u.token, body: { repeat: { freq: 'weekly' } } })).status, 400, 'no repeats on device events');
});
