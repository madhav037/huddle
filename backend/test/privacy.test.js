import { test } from 'node:test';
import assert from 'node:assert/strict';
import { api, makeUser, adminToken, push } from './helpers.js';

const BUSY_KEYS = ['all_day', 'busy', 'ends_at', 'id', 'owner_id', 'starts_at'];
const window = '/events?from=2030-05-01T00:00:00Z&to=2030-06-01T00:00:00Z';

test('privacy: visibility "lists" end to end', async () => {
  const sent = [];
  const realSend = push.send;
  push.send = async (tokens, title, body) => {
    sent.push({ tokens, title, body });
  };
  try {
    const owner = await makeUser(adminToken, 'owner');
    const member = await makeUser(adminToken, 'member');
    const attendee = await makeUser(adminToken, 'attendee');
    const outsider = await makeUser(adminToken, 'outsider');
    for (const [u, t] of [[owner, 'tok-owner'], [member, 'tok-member'], [attendee, 'tok-attendee'], [outsider, 'tok-outsider']]) {
      assert.equal((await api('POST', '/devices', { token: u.token, body: { token: t, platform: 'android' } })).status, 200);
    }

    const list = (await api('POST', '/lists', { token: owner.token, body: { name: 'close', member_ids: [member.id], secret: true } })).body;
    const created = await api('POST', '/events', {
      token: owner.token,
      body: {
        title: 'Secret party', notes: 'bring snacks', location: 'Roof', kind: 'plan', visibility: 'lists',
        list_ids: [list.id], attendee_ids: [attendee.id],
        starts_at: '2030-05-10T18:00:00.000Z', ends_at: '2030-05-10T22:00:00.000Z',
      },
    });
    assert.equal(created.status, 200);
    const id = created.body.id;
    assert.deepEqual(created.body.list_ids, [list.id]);
    await push.idle();
    assert.deepEqual(sent.map((s) => s.tokens), [['tok-attendee']], 'invite goes to the attendee only');
    assert.match(sent[0].body, /Secret party/);

    const find = async (u) => (await api('GET', window, { token: u.token })).body.find((e) => e.id === id);

    for (const u of [owner, member, attendee]) {
      const e = await find(u);
      assert.equal(e.busy, false);
      assert.equal(e.title, 'Secret party');
      assert.equal(e.notes, 'bring snacks');
      assert.deepEqual(e.attendees, [{ user_id: attendee.id, rsvp: 'pending' }]);
      assert.deepEqual(e.list_ids, u === owner ? [list.id] : [], 'list ids only for the owner');
      assert.equal((await api('GET', `/events/${id}`, { token: u.token })).status, 200);
    }

    const busy = await find(outsider);
    assert.deepEqual(Object.keys(busy).sort(), BUSY_KEYS);
    assert.equal(busy.busy, true);
    assert.equal(busy.starts_at, '2030-05-10T18:00:00.000Z');
    const outsiderView = JSON.stringify((await api('GET', window, { token: outsider.token })).body);
    assert.ok(!/Secret|snacks|Roof/.test(outsiderView), 'nothing of the hidden event leaks');

    // Details, comments, media, polls and RSVP are all 404 for the outsider.
    assert.equal((await api('GET', `/events/${id}`, { token: outsider.token })).status, 404);
    assert.equal((await api('POST', `/events/${id}/comments`, { token: member.token, body: { body: 'count me in' } })).status, 200);
    await push.idle();
    assert.deepEqual(sent.at(-1).tokens, ['tok-owner'], 'a still-pending attendee is not pushed comments');
    assert.equal((await api('GET', `/events/${id}/comments`, { token: outsider.token })).status, 404);
    assert.equal((await api('POST', `/events/${id}/comments`, { token: outsider.token, body: { body: 'hi' } })).status, 404);
    assert.equal((await api('GET', `/events/${id}/comments`, { token: attendee.token })).status, 403, 'pending: no chat yet');
    await api('POST', `/events/${id}/rsvp`, { token: attendee.token, body: { rsvp: 'going' } });
    const comments = await api('GET', `/events/${id}/comments`, { token: attendee.token });
    assert.equal(comments.body.length, 1);

    const media = await api('POST', '/media', {
      token: owner.token,
      body: { day: '2030-05-10', event_id: id, kind: 'photo', url: 'https://res.cloudinary.com/x/a.jpg', public_id: 'huddle/a' },
    });
    assert.equal(media.status, 200);
    const loose = await api('POST', '/media', {
      token: owner.token,
      body: { day: '2030-05-10', kind: 'photo', url: 'https://res.cloudinary.com/x/b.jpg', public_id: 'huddle/b' },
    });
    assert.equal((await api('GET', `/events/${id}/media`, { token: outsider.token })).status, 404);
    assert.equal((await api('GET', `/events/${id}/media`, { token: member.token })).body.length, 1);
    const outsiderMedia = (await api('GET', '/media?from=2030-05-01&to=2030-05-31', { token: outsider.token })).body;
    assert.deepEqual(outsiderMedia.map((m) => m.id), [loose.body.id], 'outsider only sees media not pinned to the hidden event');
    const memberMedia = (await api('GET', '/media?from=2030-05-01&to=2030-05-31', { token: member.token })).body;
    assert.deepEqual(memberMedia.map((m) => m.id), [loose.body.id, media.body.id], 'newest first');
    assert.equal(memberMedia[0].public_id, undefined);
    assert.equal((await api('POST', '/media', {
      token: outsider.token,
      body: { day: '2030-05-10', event_id: id, kind: 'photo', url: 'https://res.cloudinary.com/x/c.jpg', public_id: 'huddle/c' },
    })).status, 404);

    assert.equal((await api('POST', `/events/${id}/rsvp`, { token: outsider.token, body: { rsvp: 'going' } })).status, 404);
    assert.equal((await api('POST', `/events/${id}/poll-options`, { token: outsider.token, body: { starts_at: '2030-05-11T18:00:00Z', ends_at: '2030-05-11T20:00:00Z' } })).status, 404);
    const poll = await api('POST', `/events/${id}/poll-options`, { token: attendee.token, body: { starts_at: '2030-05-11T18:00:00Z', ends_at: '2030-05-11T20:00:00Z' } });
    assert.equal(poll.status, 200);
    const optionId = poll.body.poll_options[0].id;
    assert.equal((await api('POST', `/poll-options/${optionId}/vote`, { token: outsider.token })).status, 404);
    assert.equal((await api('PATCH', `/events/${id}`, { token: outsider.token, body: { title: 'hacked' } })).status, 404);
    assert.equal((await api('PATCH', `/events/${id}`, { token: member.token, body: { title: 'hacked' } })).status, 403);
    assert.equal((await api('DELETE', `/events/${id}`, { token: attendee.token })).status, 403);

    // Leaving the list turns the event back into a busy block.
    await api('PATCH', `/lists/${list.id}`, { token: owner.token, body: { member_ids: [] } });
    assert.equal((await find(member)).busy, true);
    assert.equal((await find(attendee)).busy, false, 'attendees always see details');

    // A deactivated attendee stops getting pushes.
    await api('PATCH', `/admin/users/${attendee.id}`, { token: adminToken, body: { active: false } });
    await api('POST', `/events/${id}/comments`, { token: owner.token, body: { body: 'after deactivation' } });
    await push.idle();
    assert.ok(!sent.at(-1).tokens.includes('tok-attendee'), 'deactivated users are not pushed');
    assert.ok(sent.every((s) => !s.tokens.includes('tok-outsider')), 'outsider is never pushed');
  } finally {
    await push.idle();
    push.send = realSend;
  }
});

test('privacy: private and everyone', async () => {
  const owner = await makeUser(adminToken, 'own');
  const other = await makeUser(adminToken, 'oth');
  const mk = async (visibility) =>
    (await api('POST', '/events', { token: owner.token, body: { title: `t-${visibility}`, visibility, starts_at: '2030-05-03T10:00:00Z', ends_at: '2030-05-03T11:00:00Z' } })).body.id;
  const priv = await mk('private');
  const pub = await mk('everyone');
  const dflt = (await api('POST', '/events', { token: owner.token, body: { title: 'default', starts_at: '2030-05-03T10:00:00Z', ends_at: '2030-05-03T11:00:00Z' } })).body;
  assert.equal(dflt.visibility, 'private');
  const events = (await api('GET', window, { token: other.token })).body;
  assert.equal(events.find((e) => e.id === priv).busy, true);
  assert.equal(events.find((e) => e.id === pub).title, 't-everyone');
  assert.equal(events.find((e) => e.id === dflt.id).busy, true);
});

test('privacy: /events/sync creates private events and keeps owner-set visibility', async () => {
  const me = await makeUser(adminToken, 'syncer');
  const other = await makeUser(adminToken, 'peer');
  const body = {
    from: '2030-07-01T00:00:00Z', to: '2030-08-01T00:00:00Z',
    events: [
      { external_id: 'g-1', title: 'Dentist', starts_at: '2030-07-02T09:00:00Z', ends_at: '2030-07-02T10:00:00Z', all_day: false, location: 'Clinic' },
      { external_id: 'g-2', title: 'Gym', starts_at: '2030-07-03T09:00:00Z', ends_at: '2030-07-03T10:00:00Z', all_day: false },
    ],
  };
  assert.deepEqual((await api('POST', '/events/sync', { token: me.token, body })).body, { upserted: 2, deleted: 0 });
  const win = '/events?from=2030-07-01T00:00:00Z&to=2030-08-01T00:00:00Z';
  const mine = (await api('GET', win, { token: me.token })).body.filter((e) => e.owner_id === me.id);
  assert.equal(mine.length, 2);
  assert.ok(mine.every((e) => e.source === 'device' && e.visibility === 'private'));
  const theirs = (await api('GET', win, { token: other.token })).body.filter((e) => e.owner_id === me.id);
  assert.ok(theirs.every((e) => e.busy === true && Object.keys(e).length === BUSY_KEYS.length));

  const dentist = mine.find((e) => e.title === 'Dentist');
  await api('PATCH', `/events/${dentist.id}`, { token: me.token, body: { visibility: 'everyone' } });
  const resync = {
    ...body,
    events: [{ ...body.events[0], title: 'Dentist (moved)', starts_at: '2030-07-04T09:00:00Z', ends_at: '2030-07-04T10:00:00Z' }],
  };
  assert.deepEqual((await api('POST', '/events/sync', { token: me.token, body: resync })).body, { upserted: 1, deleted: 1 });
  const after = (await api('GET', win, { token: other.token })).body.filter((e) => e.owner_id === me.id);
  assert.equal(after.length, 1);
  assert.equal(after[0].title, 'Dentist (moved)');
  assert.equal(after[0].visibility, 'everyone', 'resync keeps the visibility the owner set');

  await api('PATCH', '/me', { token: me.token, body: { sync_visibility: 'everyone' } });
  await api('POST', '/events/sync', { token: me.token, body: { ...resync, events: [...resync.events, { external_id: 'g-3', title: 'Lunch', starts_at: '2030-07-05T12:00:00Z', ends_at: '2030-07-05T13:00:00Z', all_day: false }] } });
  const lunch = (await api('GET', win, { token: other.token })).body.find((e) => e.title === 'Lunch');
  assert.equal(lunch.visibility, 'everyone', 'new imports use the sync_visibility default');

  const dup = { ...body, events: [body.events[0], body.events[0]] };
  assert.equal((await api('POST', '/events/sync', { token: me.token, body: dup })).status, 400);
  assert.equal((await api('POST', '/events/sync', { token: me.token, body: { ...body, events: [{ ...body.events[0], ends_at: '2030-07-01T00:00:00Z' }] } })).status, 400);
});
