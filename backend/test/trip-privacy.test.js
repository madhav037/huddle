import { test } from 'node:test';
import assert from 'node:assert/strict';
import { api, makeUser, adminToken, push } from './helpers.js';

const WIN = '/events?from=2034-03-01T00:00:00Z&to=2034-04-01T00:00:00Z';

test('trip privacy: declined is busy; pending/maybe see details but not photos or chat; going sees all', async () => {
  const sent = [];
  const realSend = push.send;
  push.send = async (tokens) => {
    sent.push(tokens);
  };
  try {
    const owner = await makeUser(adminToken, 'tripo');
    const [going, pending, maybe, declined] = await Promise.all(['tgo', 'tpe', 'tma', 'tde'].map((n) => makeUser(adminToken, n)));
    for (const u of [owner, going, pending, maybe, declined]) {
      await api('POST', '/devices', { token: u.token, body: { token: `tok-${u.id}`, platform: 'android' } });
    }
    const trip = (await api('POST', '/events', {
      token: owner.token,
      body: {
        title: 'Udaipur trip', kind: 'trip', visibility: 'private', starts_at: '2034-03-10T00:00:00Z', ends_at: '2034-03-13T00:00:00Z',
        attendee_ids: [going.id, pending.id, maybe.id, declined.id],
      },
    })).body;
    await api('POST', `/events/${trip.id}/rsvp`, { token: going.token, body: { rsvp: 'going' } });
    await api('POST', `/events/${trip.id}/rsvp`, { token: maybe.token, body: { rsvp: 'maybe' } });
    const dec = await api('POST', `/events/${trip.id}/rsvp`, { token: declined.token, body: { rsvp: 'declined' } });
    assert.equal(dec.status, 200);
    assert.deepEqual(Object.keys(dec.body).sort(), ['all_day', 'busy', 'ends_at', 'id', 'owner_id', 'starts_at'], 'declining returns the busy block');

    await api('POST', `/events/${trip.id}/comments`, { token: going.token, body: { body: 'tickets booked' } });
    await api('POST', '/media', { token: going.token, body: { day: '2034-03-11', event_id: trip.id, kind: 'photo', url: 'https://res.cloudinary.com/x/lake.jpg', public_id: 'lake' } });
    await push.idle();
    assert.deepEqual(sent.at(-1), [`tok-${owner.id}`], 'comment push goes to the owner and going attendees only');

    const view = async (u) => (await api('GET', WIN, { token: u.token })).body.find((e) => e.id === trip.id);

    // Going and the owner see everything.
    for (const u of [owner, going]) {
      const e = await view(u);
      assert.equal(e.title, 'Udaipur trip');
      assert.deepEqual([e.media_count, e.comment_count, e.cover_url], [1, 1, 'https://res.cloudinary.com/x/lake.jpg']);
      assert.equal((await api('GET', `/events/${trip.id}/comments`, { token: u.token })).body.length, 1);
      assert.equal((await api('GET', `/events/${trip.id}/media`, { token: u.token })).body.length, 1);
      assert.equal((await api('GET', '/media?from=2034-03-11&to=2034-03-11', { token: u.token })).body.length, 1);
    }

    // Pending and maybe: details yes, photos and chat no.
    for (const u of [pending, maybe]) {
      const e = await view(u);
      assert.equal(e.title, 'Udaipur trip');
      assert.equal(e.attendees.length, 4);
      assert.deepEqual([e.media_count, e.comment_count, e.cover_url], [0, 0, null]);
      assert.equal((await api('GET', `/events/${trip.id}`, { token: u.token })).status, 200);
      assert.equal((await api('GET', `/events/${trip.id}/comments`, { token: u.token })).status, 403);
      assert.equal((await api('POST', `/events/${trip.id}/comments`, { token: u.token, body: { body: 'hi' } })).status, 403);
      assert.equal((await api('GET', `/events/${trip.id}/media`, { token: u.token })).status, 403);
      assert.equal((await api('POST', '/media', { token: u.token, body: { day: '2034-03-11', event_id: trip.id, kind: 'photo', url: 'https://res.cloudinary.com/x/q.jpg', public_id: 'q' } })).status, 403);
      assert.equal((await api('GET', '/media?from=2034-03-11&to=2034-03-11', { token: u.token })).body.length, 0);
      assert.ok(!JSON.stringify((await api('GET', '/memories?before=2034-12-31&limit=100', { token: u.token })).body).includes('lake.jpg'));
    }

    // Declined: busy block only, nothing else.
    const d = await view(declined);
    assert.equal(d.busy, true);
    assert.equal((await api('GET', `/events/${trip.id}`, { token: declined.token })).status, 404);
    assert.equal((await api('GET', `/events/${trip.id}/comments`, { token: declined.token })).status, 404);
    assert.equal((await api('GET', '/media?from=2034-03-11&to=2034-03-11', { token: declined.token })).body.length, 0);
    // ...but they can change their mind.
    const back = await api('POST', `/events/${trip.id}/rsvp`, { token: declined.token, body: { rsvp: 'going' } });
    assert.equal(back.body.title, 'Udaipur trip');
    assert.equal(back.body.media_count, 1);
  } finally {
    await push.idle();
    push.send = realSend;
  }
});
