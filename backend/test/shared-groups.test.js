import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import { api, makeUser, adminToken, push, db } from './helpers.js';

const WIN = '/events?from=2033-01-01T00:00:00Z&to=2033-02-01T00:00:00Z';
const ev = (title, list_ids) => ({ title, visibility: 'lists', list_ids, starts_at: '2033-01-10T12:00:00Z', ends_at: '2033-01-10T13:00:00Z' });
const sees = async (u, id) => {
  const e = (await api('GET', WIN, { token: u.token })).body.find((x) => x.id === id);
  return e.busy ? 'busy' : e.title;
};
const listOf = async (u, id) => (await api('GET', '/lists', { token: u.token })).body.find((l) => l.id === id);

test('shared groups: invites must be accepted; only accepted members and the owner see shared events', async () => {
  const sent = [];
  const realSend = push.send;
  push.send = async (tokens, title, body) => {
    sent.push({ tokens, body });
  };
  try {
    const [owner, ana, ben, cy, out] = await Promise.all(['gown', 'gana', 'gben', 'gcy', 'gout'].map((n) => makeUser(adminToken, n)));
    for (const u of [owner, ana, ben, cy, out]) {
      await api('POST', '/devices', { token: u.token, body: { token: `tok-${u.id}`, platform: 'android' } });
    }
    const mine = (await api('POST', '/lists', { token: ana.token, body: { name: 'aaa mine', member_ids: [] } })).body;

    const g = (await api('POST', '/lists', { token: owner.token, body: { name: 'Crew', member_ids: [ana.id, ben.id] } })).body;
    assert.equal(g.secret, false);
    assert.deepEqual([g.member_ids, g.pending_ids, g.my_status], [[], [ana.id, ben.id].sort((a, b) => a - b), 'owner']);
    await push.idle();
    assert.deepEqual(sent.flatMap((s) => s.tokens).sort(), [`tok-${ana.id}`, `tok-${ben.id}`].sort());
    assert.ok(sent.every((s) => s.body === 'gown invited you to Crew'));

    // Pending invitee: sees the invite (first in the list), not who else is invited, and nothing shared.
    const anaLists = (await api('GET', '/lists', { token: ana.token })).body;
    assert.deepEqual(anaLists.map((l) => l.id), [g.id, mine.id], 'pending invites first');
    assert.deepEqual([anaLists[0].my_status, anaLists[0].pending_ids], ['pending', []]);
    const ownerEvent = (await api('POST', '/events', { token: owner.token, body: ev('Owner plan', [g.id]) })).body;
    assert.equal(await sees(ana, ownerEvent.id), 'busy', 'pending sees busy');
    assert.equal((await api('POST', '/events', { token: ana.token, body: ev('x', [g.id]) })).status, 400, 'pending cannot share');

    // Accept: owner is told; the event opens up; the member can share with the owner's group.
    sent.length = 0;
    const acc = await api('POST', `/lists/${g.id}/accept`, { token: ana.token });
    assert.equal(acc.status, 200);
    assert.equal(acc.body.my_status, 'accepted');
    assert.deepEqual(acc.body.pending_ids, [ben.id], 'members see pending invites');
    await push.idle();
    assert.deepEqual(sent.map((s) => [s.tokens, s.body]), [[[`tok-${owner.id}`], 'gana joined Crew']]);
    assert.equal(await sees(ana, ownerEvent.id), 'Owner plan');
    assert.equal((await api('POST', `/lists/${g.id}/accept`, { token: ana.token })).status, 404, 'nothing left to accept');

    const anaEvent = (await api('POST', '/events', { token: ana.token, body: ev('Ana party', [g.id]) })).body;
    await api('POST', '/media', { token: ana.token, body: { day: '2033-01-10', event_id: anaEvent.id, kind: 'photo', url: 'https://res.cloudinary.com/x/p.jpg', public_id: 'p' } });
    assert.equal(await sees(owner, anaEvent.id), 'Ana party', "the group's owner sees a member's shared event");
    assert.equal(await sees(ben, anaEvent.id), 'busy', 'still-pending invitee sees busy');
    assert.equal(await sees(out, anaEvent.id), 'busy', 'non-member sees busy');
    const media = async (u) => (await api('GET', '/media?from=2033-01-10&to=2033-01-10', { token: u.token })).body.length;
    assert.equal(await media(out), 0);
    assert.equal(await media(ben), 0);
    await api('POST', `/lists/${g.id}/accept`, { token: ben.token });
    assert.equal(await sees(ben, anaEvent.id), 'Ana party', 'accepted members see each other’s shared events');
    assert.equal(await media(ben), 1);

    // Invite more via PATCH: only the new person is pushed; decline removes the invite.
    sent.length = 0;
    const p = await api('PATCH', `/lists/${g.id}`, { token: owner.token, body: { member_ids: [ana.id, ben.id, cy.id] } });
    assert.deepEqual([p.body.member_ids, p.body.pending_ids], [[ana.id, ben.id].sort((a, b) => a - b), [cy.id]]);
    await push.idle();
    assert.deepEqual(sent.map((s) => s.tokens), [[`tok-${cy.id}`]]);
    assert.deepEqual((await api('POST', `/lists/${g.id}/decline`, { token: cy.token })).body, { ok: true });
    assert.equal(await listOf(cy, g.id), undefined);
    assert.equal((await api('POST', `/lists/${g.id}/decline`, { token: cy.token })).status, 404);

    // Owner-only edits; members get 403, outsiders 404.
    assert.equal((await api('PATCH', `/lists/${g.id}`, { token: ana.token, body: { name: 'mine' } })).status, 403);
    assert.equal((await api('DELETE', `/lists/${g.id}`, { token: ana.token })).status, 403);
    assert.equal((await api('PATCH', `/lists/${g.id}`, { token: out.token, body: { name: 'mine' } })).status, 404);

    // Leave: works for a member, refused for the owner, 404 after.
    assert.deepEqual((await api('POST', `/lists/${g.id}/leave`, { token: ben.token })).body, { ok: true });
    assert.equal(await sees(ben, ownerEvent.id), 'busy');
    assert.equal((await api('POST', `/lists/${g.id}/leave`, { token: ben.token })).status, 404);
    assert.equal((await api('POST', `/lists/${g.id}/leave`, { token: owner.token })).status, 400);
    assert.ok(sent.every((s) => !s.tokens.includes(`tok-${out.id}`)));
  } finally {
    await push.idle();
    push.send = realSend;
  }
});

test('shared groups: secret groups are direct-add, silent and owner-only', async () => {
  const sent = [];
  const realSend = push.send;
  push.send = async (tokens) => {
    sent.push(tokens);
  };
  try {
    const owner = await makeUser(adminToken, 'sown');
    const mem = await makeUser(adminToken, 'smem');
    await api('POST', '/devices', { token: mem.token, body: { token: 'tok-smem', platform: 'android' } });
    const s = (await api('POST', '/lists', { token: owner.token, body: { name: 'Inner', secret: true, member_ids: [mem.id] } })).body;
    assert.deepEqual([s.member_ids, s.pending_ids], [[mem.id], []], 'added directly');
    await push.idle();
    assert.equal(sent.length, 0, 'never pushed');
    assert.equal(await listOf(mem, s.id), undefined, 'invisible to its members');
    for (const action of ['accept', 'decline', 'leave']) {
      assert.equal((await api('POST', `/lists/${s.id}/${action}`, { token: mem.token })).status, 404, action);
    }
    assert.equal((await api('POST', '/events', { token: mem.token, body: ev('x', [s.id]) })).status, 400, "can't use a secret group you don't own");
    const e = (await api('POST', '/events', { token: owner.token, body: ev('Secret share', [s.id]) })).body;
    assert.equal(await sees(mem, e.id), 'Secret share', 'members of a secret group still see what the owner shares');
  } finally {
    await push.idle();
    push.send = realSend;
  }
});

test('shared groups: secret flip rules', async () => {
  const sent = [];
  const realSend = push.send;
  push.send = async (tokens) => {
    sent.push(tokens);
  };
  try {
    const owner = await makeUser(adminToken, 'fown');
    const acc = await makeUser(adminToken, 'facc');
    const pen = await makeUser(adminToken, 'fpen');
    for (const u of [acc, pen]) await api('POST', '/devices', { token: u.token, body: { token: `tok-${u.id}`, platform: 'android' } });
    const g = (await api('POST', '/lists', { token: owner.token, body: { name: 'Flip', member_ids: [acc.id, pen.id] } })).body;
    await api('POST', `/lists/${g.id}/accept`, { token: acc.token });

    // shared -> secret: pending invites dropped, accepted stay.
    const toSecret = (await api('PATCH', `/lists/${g.id}`, { token: owner.token, body: { secret: true } })).body;
    assert.deepEqual([toSecret.secret, toSecret.member_ids, toSecret.pending_ids], [true, [acc.id], []]);
    assert.equal(await listOf(acc, g.id), undefined);

    // secret -> shared: everyone becomes pending and is invited again.
    await api('PATCH', `/lists/${g.id}`, { token: owner.token, body: { member_ids: [acc.id, pen.id] } });
    sent.length = 0;
    const toShared = (await api('PATCH', `/lists/${g.id}`, { token: owner.token, body: { secret: false } })).body;
    assert.deepEqual([toShared.member_ids, toShared.pending_ids], [[], [acc.id, pen.id].sort((a, b) => a - b)]);
    await push.idle();
    assert.deepEqual(sent.flat().sort(), [`tok-${acc.id}`, `tok-${pen.id}`].sort());
    const e = (await api('POST', '/events', { token: owner.token, body: ev('After flip', [g.id]) })).body;
    assert.equal(await sees(acc, e.id), 'busy', 'pending again until they re-accept');
    assert.equal((await listOf(acc, g.id)).my_status, 'pending');
  } finally {
    await push.idle();
    push.send = realSend;
  }
});

test('migration 003 marks existing lists secret with members accepted', async () => {
  const sql = await fs.readFile(new URL('../migrations/003_shared_groups.sql', import.meta.url), 'utf8');
  const u = await makeUser(adminToken, 'migr');
  const m = await makeUser(adminToken, 'migm');
  const client = await db.pool.connect();
  try {
    await client.query('BEGIN');
    await client.query('ALTER TABLE list_members DROP COLUMN status');
    await client.query('ALTER TABLE lists DROP COLUMN secret');
    const { rows } = await client.query("INSERT INTO lists (owner_id, name) VALUES ($1, 'old') RETURNING id", [u.id]);
    await client.query('INSERT INTO list_members (list_id, user_id) VALUES ($1, $2)', [rows[0].id, m.id]);
    await client.query(sql);
    const r = await client.query(
      'SELECT l.secret, lm.status FROM lists l JOIN list_members lm ON lm.list_id = l.id WHERE l.id = $1',
      [rows[0].id]
    );
    assert.deepEqual(r.rows, [{ secret: true, status: 'accepted' }]);
    const anyShared = await client.query('SELECT count(*)::int AS n FROM lists WHERE NOT secret');
    assert.equal(anyShared.rows[0].n, 0, 'every pre-existing list is secret');
  } finally {
    await client.query('ROLLBACK');
    client.release();
  }
});
