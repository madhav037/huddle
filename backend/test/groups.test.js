import { test } from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { api, makeUser, adminToken } from './helpers.js';

test('lists: CRUD of a secret group, invisible to its members', async () => {
  const a = await makeUser(adminToken, 'lista');
  const b = await makeUser(adminToken, 'listb');
  const c = await api('POST', '/lists', { token: a.token, body: { name: 'College', emoji: '🎓', secret: true, member_ids: [b.id, b.id, a.id] } });
  assert.equal(c.status, 200);
  assert.deepEqual(c.body, { id: c.body.id, name: 'College', emoji: '🎓', owner_id: a.id, secret: true, member_ids: [b.id], pending_ids: [], my_status: 'owner' });
  assert.equal((await api('POST', '/lists', { token: a.token, body: { name: 'x', member_ids: [999999] } })).status, 400);
  assert.equal((await api('POST', '/lists', { token: a.token, body: { name: '', member_ids: [] } })).status, 400);
  assert.equal((await api('POST', '/lists', { token: a.token, body: { name: 'x', member_ids: [], secret: 'yes' } })).status, 400);

  const p = await api('PATCH', `/lists/${c.body.id}`, { token: a.token, body: { name: 'Uni', emoji: null, member_ids: [b.id, a.id] } });
  assert.equal(p.body.name, 'Uni');
  assert.equal(p.body.emoji, null);
  assert.deepEqual(p.body.member_ids, [b.id], 'the owner is never in member_ids');
  assert.equal((await api('GET', '/lists', { token: a.token })).body.length, 1);
  assert.deepEqual((await api('GET', '/lists', { token: b.token })).body, []);
  assert.equal((await api('PATCH', `/lists/${c.body.id}`, { token: b.token, body: { name: 'mine' } })).status, 404);
  assert.equal((await api('DELETE', `/lists/${c.body.id}`, { token: b.token })).status, 404);
  assert.deepEqual((await api('DELETE', `/lists/${c.body.id}`, { token: a.token })).body, { ok: true });
  assert.deepEqual((await api('GET', '/lists', { token: a.token })).body, []);
});

test('events: create, window, patch, rsvp, delete, validation', async () => {
  const owner = await makeUser(adminToken, 'evo');
  const friend = await makeUser(adminToken, 'evf');
  const other = await makeUser(adminToken, 'evx');
  const otherList = (await api('POST', '/lists', { token: other.token, body: { name: 'theirs', member_ids: [] } })).body;
  const base = { title: 'Trip to Goa', kind: 'trip', visibility: 'everyone', starts_at: '2031-01-10T00:00:00Z', ends_at: '2031-01-14T00:00:00Z', all_day: true };

  for (const body of [
    { ...base, title: '' },
    { ...base, starts_at: '2031-01-10' },
    { ...base, ends_at: '2031-01-09T00:00:00Z' },
    { ...base, kind: 'party' },
    { ...base, visibility: 'friends' },
    { ...base, list_ids: [otherList.id] },
    { ...base, attendee_ids: [999999] },
    { ...base, color: 'blue' },
  ]) {
    assert.equal((await api('POST', '/events', { token: owner.token, body })).status, 400, JSON.stringify(body));
  }

  const c = await api('POST', '/events', { token: owner.token, body: { ...base, attendee_ids: [friend.id, owner.id], color: '#ff0000' } });
  assert.equal(c.status, 200);
  const e = c.body;
  assert.equal(e.kind, 'trip');
  assert.equal(e.source, 'manual');
  assert.equal(e.color, '#FF0000');
  assert.equal(e.all_day, true);
  assert.deepEqual(e.attendees, [{ user_id: friend.id, rsvp: 'pending' }], 'owner is implicit, not listed');
  assert.deepEqual(e.poll_options, []);
  assert.equal(e.media_count, 0);
  assert.equal(e.cover_url, null);

  const inWin = (await api('GET', '/events?from=2031-01-12T00:00:00Z&to=2031-01-13T00:00:00Z', { token: other.token })).body;
  assert.ok(inWin.some((x) => x.id === e.id), 'overlapping event is returned');
  const outWin = (await api('GET', '/events?from=2031-01-14T00:00:00Z&to=2031-01-20T00:00:00Z', { token: other.token })).body;
  assert.ok(!outWin.some((x) => x.id === e.id), 'event ending at window start is not returned');
  assert.equal((await api('GET', '/events?from=2031-01-14T00:00:00Z', { token: other.token })).status, 400);

  const p = await api('PATCH', `/events/${e.id}`, { token: owner.token, body: { title: 'Goa!', notes: 'beach', attendee_ids: [friend.id, other.id] } });
  assert.equal(p.status, 200);
  assert.equal(p.body.title, 'Goa!');
  assert.equal(p.body.notes, 'beach');
  assert.equal(p.body.attendees.length, 2);
  assert.equal((await api('PATCH', `/events/${e.id}`, { token: owner.token, body: { ends_at: '2031-01-01T00:00:00Z' } })).status, 400);

  assert.equal((await api('POST', `/events/${e.id}/rsvp`, { token: owner.token, body: { rsvp: 'going' } })).status, 403, 'owner is not an attendee');
  assert.equal((await api('POST', `/events/${e.id}/rsvp`, { token: friend.token, body: { rsvp: 'yes' } })).status, 400);
  const r = await api('POST', `/events/${e.id}/rsvp`, { token: friend.token, body: { rsvp: 'going' } });
  assert.deepEqual(r.body.attendees.find((a) => a.user_id === friend.id), { user_id: friend.id, rsvp: 'going' });
  // Re-setting attendees keeps existing RSVPs.
  const kept = await api('PATCH', `/events/${e.id}`, { token: owner.token, body: { attendee_ids: [friend.id] } });
  assert.deepEqual(kept.body.attendees, [{ user_id: friend.id, rsvp: 'going' }]);

  assert.deepEqual((await api('DELETE', `/events/${e.id}`, { token: owner.token })).body, { ok: true });
  assert.equal((await api('GET', `/events/${e.id}`, { token: owner.token })).status, 404);
});

test('polls: add, vote toggle, delete', async () => {
  const owner = await makeUser(adminToken, 'po');
  const friend = await makeUser(adminToken, 'pf');
  const viewer = await makeUser(adminToken, 'pv');
  const e = (await api('POST', '/events', { token: owner.token, body: { title: 'Dinner', kind: 'plan', visibility: 'everyone', attendee_ids: [friend.id], starts_at: '2031-02-01T19:00:00Z', ends_at: '2031-02-01T21:00:00Z' } })).body;
  const add = await api('POST', `/events/${e.id}/poll-options`, { token: owner.token, body: { starts_at: '2031-02-02T19:00:00Z', ends_at: '2031-02-02T21:00:00Z' } });
  assert.equal(add.status, 200);
  const opt = add.body.poll_options[0];
  assert.deepEqual(opt.vote_user_ids, []);
  assert.equal((await api('POST', `/events/${e.id}/poll-options`, { token: viewer.token, body: { starts_at: '2031-02-02T19:00:00Z', ends_at: '2031-02-02T21:00:00Z' } })).status, 403, 'non-participants cannot add options');

  const v1 = await api('POST', `/poll-options/${opt.id}/vote`, { token: friend.token });
  assert.deepEqual(v1.body.poll_options[0].vote_user_ids, [friend.id]);
  const v2 = await api('POST', `/poll-options/${opt.id}/vote`, { token: owner.token });
  assert.deepEqual(v2.body.poll_options[0].vote_user_ids, [owner.id, friend.id].sort((a, b) => a - b));
  const v3 = await api('POST', `/poll-options/${opt.id}/vote`, { token: friend.token });
  assert.deepEqual(v3.body.poll_options[0].vote_user_ids, [owner.id]);

  assert.equal((await api('DELETE', `/poll-options/${opt.id}`, { token: friend.token })).status, 403);
  const del = await api('DELETE', `/poll-options/${opt.id}`, { token: owner.token });
  assert.deepEqual(del.body.poll_options, []);
  assert.equal((await api('POST', `/poll-options/${opt.id}/vote`, { token: owner.token })).status, 404);
});

test('comments: list oldest first, counts', async () => {
  const owner = await makeUser(adminToken, 'co');
  const friend = await makeUser(adminToken, 'cf');
  const e = (await api('POST', '/events', { token: owner.token, body: { title: 'Movie', visibility: 'everyone', starts_at: '2031-03-01T19:00:00Z', ends_at: '2031-03-01T21:00:00Z' } })).body;
  const c1 = await api('POST', `/events/${e.id}/comments`, { token: friend.token, body: { body: 'first' } });
  assert.equal(c1.status, 200);
  assert.deepEqual(Object.keys(c1.body).sort(), ['body', 'created_at', 'id', 'user_id']);
  await api('POST', `/events/${e.id}/comments`, { token: owner.token, body: { body: 'second' } });
  assert.equal((await api('POST', `/events/${e.id}/comments`, { token: owner.token, body: { body: '   ' } })).status, 400);
  const list = await api('GET', `/events/${e.id}/comments`, { token: friend.token });
  assert.deepEqual(list.body.map((c) => c.body), ['first', 'second']);
  assert.equal((await api('GET', `/events/${e.id}`, { token: friend.token })).body.comment_count, 2);
});

test('media: sign, create, cover, delete', async () => {
  // Imported late: src modules need the env helpers.js sets up first.
  const { cloudinarySignature } = await import('../src/routes/media.js');
  // Hand-computed vector: SHA-1 of sorted params joined with & then the secret.
  const expected = crypto.createHash('sha1').update('folder=huddle&timestamp=1315060510abcd').digest('hex');
  assert.equal(cloudinarySignature({ timestamp: 1315060510, folder: 'huddle' }, 'abcd'), expected);
  // Cloudinary's documented example.
  assert.equal(
    cloudinarySignature({ timestamp: 1315060510, public_id: 'sample_image', eager: 'w_400,h_300,c_pad|w_260,h_200,c_crop' }, 'abcd'),
    'bfd09f95f331f558cbd1320e67aa8d488770583e'
  );

  const u = await makeUser(adminToken, 'md');
  const other = await makeUser(adminToken, 'mo');
  delete process.env.CLOUDINARY_CLOUD_NAME;
  assert.equal((await api('POST', '/media/sign', { token: u.token, body: { resource_type: 'image' } })).status, 503);
  Object.assign(process.env, { CLOUDINARY_CLOUD_NAME: 'demo', CLOUDINARY_API_KEY: 'key123', CLOUDINARY_API_SECRET: 'shh' });
  const s = await api('POST', '/media/sign', { token: u.token, body: { resource_type: 'video' } });
  assert.equal(s.status, 200);
  assert.equal(s.body.upload_url, 'https://api.cloudinary.com/v1_1/demo/video/upload');
  assert.equal(s.body.signature, cloudinarySignature({ folder: s.body.folder, timestamp: s.body.timestamp }, 'shh'));
  assert.equal(s.body.api_key, 'key123');
  assert.equal(JSON.stringify(s.body).includes('shh'), false, 'secret never returned');
  assert.equal((await api('POST', '/media/sign', { token: u.token, body: { resource_type: 'raw' } })).status, 400);

  const e = (await api('POST', '/events', { token: u.token, body: { title: 'Hike', visibility: 'everyone', starts_at: '2031-04-01T06:00:00Z', ends_at: '2031-04-01T12:00:00Z' } })).body;
  const m = await api('POST', '/media', {
    token: u.token,
    body: { day: '2031-04-01', event_id: e.id, kind: 'video', url: 'https://res.cloudinary.com/demo/v.mp4', thumb_url: 'https://res.cloudinary.com/demo/v.jpg', public_id: 'huddle/v', caption: 'summit', width: 1080, height: 1920, duration: 42.5 },
  });
  assert.equal(m.status, 200);
  assert.deepEqual(Object.keys(m.body).sort(), ['caption', 'created_at', 'day', 'duration', 'event_id', 'height', 'id', 'kind', 'thumb_url', 'url', 'user_id', 'width']);
  assert.equal(m.body.day, '2031-04-01');
  const photo = await api('POST', '/media', { token: u.token, body: { day: '2031-04-01', event_id: e.id, kind: 'photo', url: 'https://res.cloudinary.com/demo/p.jpg', public_id: 'huddle/p' } });
  const detail = (await api('GET', `/events/${e.id}`, { token: other.token })).body;
  assert.equal(detail.media_count, 2);
  assert.equal(detail.cover_url, 'https://res.cloudinary.com/demo/p.jpg');

  for (const body of [
    { day: '2031-02-30', kind: 'photo', url: 'https://a.b/c.jpg', public_id: 'x' },
    { day: '2031-04-01', kind: 'gif', url: 'https://a.b/c.jpg', public_id: 'x' },
    { day: '2031-04-01', kind: 'photo', url: 'javascript:alert(1)', public_id: 'x' },
    { day: '2031-04-01', kind: 'photo', url: 'https://a.b/c.jpg' },
    { day: '2031-04-01', kind: 'photo', url: 'https://a.b/c.jpg', public_id: 'x', event_id: 99999999 },
  ]) {
    assert.ok([400, 404].includes((await api('POST', '/media', { token: u.token, body })).status), JSON.stringify(body));
  }
  assert.equal((await api('GET', '/media?from=2031-04-01', { token: u.token })).status, 400);

  assert.equal((await api('DELETE', `/media/${photo.body.id}`, { token: other.token })).status, 403);
  assert.deepEqual((await api('DELETE', `/media/${photo.body.id}`, { token: u.token })).body, { ok: true });
  assert.equal((await api('DELETE', `/media/${photo.body.id}`, { token: u.token })).status, 404);
  assert.equal((await api('GET', `/events/${e.id}/media`, { token: other.token })).body.length, 1);
});

test('memories: past visible days only, on this day, paging', async () => {
  const me = await makeUser(adminToken, 'mem');
  const friend = await makeUser(adminToken, 'memf');
  const today = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Kolkata' }).format(new Date());
  const year = Number(today.slice(0, 4));
  const lastYear = `${year - 1}${today.slice(4)}`;
  const safeLastYear = lastYear.endsWith('02-29') ? lastYear.replace('02-29', '02-28') : lastYear;
  const at = (day, hh = '12') => `${day}T${hh}:00:00.000Z`;

  // Friend's visible plan last year, friend's private plan two years ago, and a hidden plan's media.
  const plan = (await api('POST', '/events', { token: friend.token, body: { title: 'Anniversary trip', kind: 'trip', visibility: 'everyone', starts_at: at(safeLastYear), ends_at: at(safeLastYear, '18') } })).body;
  const hiddenDay = `${year - 2}-03-15`;
  const hidden = (await api('POST', '/events', { token: friend.token, body: { title: 'Secret plan', kind: 'plan', visibility: 'private', starts_at: at(hiddenDay), ends_at: at(hiddenDay, '18') } })).body;
  await api('POST', '/media', { token: friend.token, body: { day: hiddenDay, event_id: hidden.id, kind: 'photo', url: 'https://res.cloudinary.com/x/h.jpg', public_id: 'h' } });
  const looseDay = `${year - 3}-06-01`;
  const loose = (await api('POST', '/media', { token: friend.token, body: { day: looseDay, kind: 'photo', url: 'https://res.cloudinary.com/x/l.jpg', public_id: 'l' } })).body;
  // Today and future content is not a memory.
  await api('POST', '/media', { token: friend.token, body: { day: today, kind: 'photo', url: 'https://res.cloudinary.com/x/t.jpg', public_id: 't' } });

  const r = await api('GET', '/memories', { token: me.token });
  assert.equal(r.status, 200);
  const days = r.body.timeline.map((m) => m.day);
  assert.ok(days.includes(safeLastYear));
  assert.ok(days.includes(looseDay));
  assert.ok(!days.includes(hiddenDay), 'a day with only hidden content never appears');
  assert.ok(!days.includes(today));
  assert.ok(!JSON.stringify(r.body).includes('Secret plan'));
  const anniversary = r.body.timeline.find((m) => m.day === safeLastYear);
  assert.equal(anniversary.events[0].id, plan.id);
  assert.equal(anniversary.events[0].busy, false);
  assert.equal(r.body.timeline.find((m) => m.day === looseDay).media[0].id, loose.id);
  if (safeLastYear === lastYear) assert.ok(r.body.on_this_day.some((m) => m.day === lastYear));

  // The owner sees their own hidden plan's day.
  assert.ok((await api('GET', '/memories', { token: friend.token })).body.timeline.some((m) => m.day === hiddenDay));

  const page1 = await api('GET', '/memories?limit=1', { token: me.token });
  assert.equal(page1.body.timeline.length, 1);
  assert.equal(page1.body.next_before, page1.body.timeline[0].day);
  const page2 = await api('GET', `/memories?limit=1&before=${page1.body.next_before}`, { token: me.token });
  assert.ok(page2.body.timeline[0].day < page1.body.timeline[0].day);
  assert.equal((await api('GET', '/memories?limit=0', { token: me.token })).status, 400);
  assert.equal((await api('GET', '/memories?before=yesterday', { token: me.token })).status, 400);
});

test('memories: days follow APP_TZ (IST), not UTC', async () => {
  const u = await makeUser(adminToken, 'ist');
  const year = Number(new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Kolkata' }).format(new Date()).slice(0, 4));
  // 01:00 IST on Aug 15 is 19:30 UTC on Aug 14.
  const istDay = `${year - 4}-08-15`;
  const utcDay = `${year - 4}-08-14`;
  const e = (await api('POST', '/events', {
    token: u.token,
    body: { title: 'Late night', kind: 'plan', visibility: 'private', starts_at: `${utcDay}T19:30:00.000Z`, ends_at: `${utcDay}T21:30:00.000Z` },
  })).body;
  const r = await api('GET', `/memories?before=${year - 4}-12-31&limit=100`, { token: u.token });
  const days = r.body.timeline.filter((m) => m.events.some((x) => x.id === e.id)).map((m) => m.day);
  assert.deepEqual(days, [istDay]);
  assert.ok(!r.body.timeline.some((m) => m.day === utcDay && m.events.some((x) => x.id === e.id)));
  // The day must also count as "before" in IST terms: before=Aug 15 excludes it.
  const excl = await api('GET', `/memories?before=${istDay}&limit=100`, { token: u.token });
  assert.ok(!excl.body.timeline.some((m) => m.events.some((x) => x.id === e.id)));
});

test('devices: register and remove', async () => {
  const u = await makeUser(adminToken, 'dev');
  assert.deepEqual((await api('POST', '/devices', { token: u.token, body: { token: 'fcm-1', platform: 'android' } })).body, { ok: true });
  assert.equal((await api('POST', '/devices', { token: u.token, body: { token: 'fcm-1', platform: 'windows' } })).status, 400);
  assert.deepEqual((await api('DELETE', '/devices', { token: u.token, body: { token: 'fcm-1' } })).body, { ok: true });
});
