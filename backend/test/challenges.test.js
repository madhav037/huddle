import { test } from 'node:test';
import assert from 'node:assert/strict';
import { api, makeUser, adminToken, push } from './helpers.js';

const today = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Kolkata' }).format(new Date());
const shift = (d, n) => new Date(Date.parse(`${d}T00:00:00Z`) + n * 864e5).toISOString().slice(0, 10);

test('challenges: invite, accept, check-ins, photos stay inside the challenge', async () => {
  const sent = [];
  const realSend = push.send;
  push.send = async (tokens, title, body) => void sent.push({ tokens, body });
  try {
    const [owner, ana, stranger] = await Promise.all(['cown', 'cana', 'cstr'].map((n) => makeUser(adminToken, n)));
    await api('POST', '/devices', { token: ana.token, body: { token: `ctok-${ana.id}`, platform: 'android' } });
    const t = today();
    const body = { title: 'Gym', emoji: '🏋️', place: 'Cult Fit', goal_per_week: 5, start_day: shift(t, -10), end_day: shift(t, 20), reward: 'Winner gets dinner', member_ids: [ana.id] };

    assert.equal((await api('POST', '/challenges', { token: owner.token, body: { ...body, goal_per_week: 8 } })).status, 400);
    assert.equal((await api('POST', '/challenges', { token: owner.token, body: { ...body, end_day: shift(t, -20) } })).status, 400);
    const c = (await api('POST', '/challenges', { token: owner.token, body })).body;
    assert.deepEqual([c.my_status, c.pending_ids, c.member_ids, c.reward], ['owner', [ana.id], [], 'Winner gets dinner']);
    await push.idle();
    assert.deepEqual(sent.map((s) => s.tokens), [[`ctok-${ana.id}`]]);

    // Strangers cannot see it at all; a pending invitee sees the card but no check-ins or photos.
    assert.equal((await api('GET', `/challenges/${c.id}`, { token: stranger.token })).status, 404);
    assert.deepEqual((await api('GET', '/challenges', { token: stranger.token })).body, []);
    assert.equal((await api('POST', `/challenges/${c.id}/checkins`, { token: stranger.token, body: {} })).status, 404);
    assert.equal((await api('POST', `/challenges/${c.id}/checkins`, { token: ana.token, body: {} })).status, 403, 'pending cannot check in');
    const ownerDay = (await api('POST', `/challenges/${c.id}/checkins`, { token: owner.token, body: { minutes: 45 } })).body;
    assert.deepEqual([ownerDay.day, ownerDay.minutes], [t, 45]);
    const pendingView = (await api('GET', `/challenges/${c.id}`, { token: ana.token })).body;
    assert.deepEqual([pendingView.my_status, pendingView.checkins, pendingView.photos, pendingView.pending_ids], ['pending', [], [], []]);

    const joined = (await api('POST', `/challenges/${c.id}/accept`, { token: ana.token })).body;
    assert.equal(joined.my_status, 'accepted');
    assert.equal((await api('POST', `/challenges/${c.id}/accept`, { token: ana.token })).status, 404, 'already accepted');

    // Check-in rules.
    const ck = (b) => api('POST', `/challenges/${c.id}/checkins`, { token: ana.token, body: b });
    assert.equal((await ck({ day: shift(t, 1) })).status, 400, 'no future days');
    assert.equal((await ck({ day: shift(t, -11) })).status, 400, 'before start');
    assert.equal((await ck({ day: shift(t, -2), minutes: 0 })).status, 400);
    assert.equal((await ck({ day: shift(t, -2) })).status, 200);
    assert.equal((await ck({ day: shift(t, -2), minutes: 60 })).body.minutes, 60, 'same day updates, not duplicates');
    await ck({});

    // Photos: only participants.
    const photo = { url: 'https://res.cloudinary.com/x/image/upload/a.jpg', public_id: 'huddle/a', caption: 'leg day' };
    assert.equal((await api('POST', `/challenges/${c.id}/photos`, { token: stranger.token, body: photo })).status, 404);
    assert.equal((await api('POST', `/challenges/${c.id}/photos`, { token: ana.token, body: { ...photo, url: 'http://x' } })).status, 400);
    const p = (await api('POST', `/challenges/${c.id}/photos`, { token: ana.token, body: photo })).body;

    const detail = (await api('GET', `/challenges/${c.id}`, { token: owner.token })).body;
    assert.equal(detail.checkins.filter((k) => k.user_id === ana.id).length, 2);
    assert.equal(detail.checkins.filter((k) => k.user_id === owner.id).length, 1);
    assert.deepEqual(detail.photos.map((x) => x.caption), ['leg day']);

    // Calendar feed is only my own check-ins.
    const days = (await api('GET', `/challenges/days?from=${shift(t, -30)}&to=${shift(t, 30)}`, { token: ana.token })).body;
    assert.deepEqual(days.map((d) => [d.challenge_id, d.day, d.title]), [[c.id, shift(t, -2), 'Gym'], [c.id, t, 'Gym']]);
    assert.ok(days.every((d) => d.unverified === false), 'nothing to flag without the location check');
    assert.deepEqual((await api('GET', `/challenges/days?from=${shift(t, -30)}&to=${shift(t, 30)}`, { token: stranger.token })).body, []);

    // Owner deletes anyone's photo; members delete only their own; others cannot.
    assert.equal((await api('DELETE', `/challenges/${c.id}/photos/${p.id}`, { token: stranger.token })).status, 404);
    assert.equal((await api('DELETE', `/challenges/${c.id}/checkins/${t}`, { token: ana.token })).status, 200);
    assert.equal((await api('DELETE', `/challenges/${c.id}/photos/${p.id}`, { token: owner.token })).status, 200);

    // Only the owner edits/deletes; leaving removes my check-ins.
    assert.equal((await api('PATCH', `/challenges/${c.id}`, { token: ana.token, body: { title: 'x' } })).status, 403);
    assert.equal((await api('PATCH', `/challenges/${c.id}`, { token: owner.token, body: { goal_per_week: 3 } })).body.goal_per_week, 3);
    assert.equal((await api('POST', `/challenges/${c.id}/leave`, { token: owner.token })).status, 400);
    assert.equal((await api('POST', `/challenges/${c.id}/leave`, { token: ana.token })).status, 200);
    assert.equal((await api('GET', `/challenges/${c.id}`, { token: ana.token })).status, 404);
    assert.equal((await api('DELETE', `/challenges/${c.id}`, { token: ana.token })).status, 404);
    assert.equal((await api('DELETE', `/challenges/${c.id}`, { token: owner.token })).status, 200);
    assert.equal((await api('GET', `/challenges/${c.id}`, { token: owner.token })).status, 404);
  } finally {
    push.send = realSend;
  }
});
