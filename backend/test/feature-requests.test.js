import { test } from 'node:test';
import assert from 'node:assert/strict';
import { api, makeUser, adminToken, push } from './helpers.js';

test('feature requests: create, list, permissions, pushes', async () => {
  const sent = [];
  const realSend = push.send;
  push.send = async (tokens, title, body) => {
    sent.push({ tokens, title, body });
  };
  try {
    const asker = await makeUser(adminToken, 'asker');
    const other = await makeUser(adminToken, 'nosy');
    await api('POST', '/devices', { token: adminToken, body: { token: 'tok-admin', platform: 'android' } });
    await api('POST', '/devices', { token: asker.token, body: { token: 'tok-asker', platform: 'android' } });

    assert.equal((await api('POST', '/feature-requests', { token: asker.token, body: { title: '' } })).status, 400);
    assert.equal((await api('POST', '/feature-requests', { token: asker.token, body: { title: 'x'.repeat(121) } })).status, 400);
    assert.equal((await api('POST', '/feature-requests', { token: asker.token, body: { title: 'ok', details: 'x'.repeat(4001) } })).status, 400);

    const c = await api('POST', '/feature-requests', { token: asker.token, body: { title: 'Dark mode', details: 'please' } });
    assert.equal(c.status, 200);
    assert.deepEqual(Object.keys(c.body).sort(), ['admin_note', 'build_mode', 'created_at', 'details', 'id', 'image_url', 'pr_url', 'released_in', 'status', 'title', 'transcript', 'updated_at', 'user_id', 'voice_url']);
    assert.equal(c.body.status, 'new');
    assert.equal(c.body.user_id, asker.id);
    await push.idle();
    assert.ok(sent.some((s) => s.tokens.includes('tok-admin') && s.body.includes('requested: Dark mode')), 'admins are pushed');

    const second = (await api('POST', '/feature-requests', { token: other.token, body: { title: 'Widgets' } })).body;
    const list = (await api('GET', '/feature-requests', { token: other.token })).body;
    assert.deepEqual(list.slice(0, 2).map((r) => r.id), [second.id, c.body.id], 'everyone sees all, newest first');

    assert.equal((await api('PATCH', `/feature-requests/${c.body.id}`, { token: asker.token, body: { status: 'done' } })).status, 403);
    assert.equal((await api('PATCH', `/feature-requests/${c.body.id}`, { token: adminToken, body: { status: 'maybe' } })).status, 400);
    sent.length = 0;
    const p = await api('PATCH', `/feature-requests/${c.body.id}`, { token: adminToken, body: { status: 'planned', admin_note: 'next week' } });
    assert.equal(p.status, 200);
    assert.equal(p.body.status, 'planned');
    assert.equal(p.body.admin_note, 'next week');
    await push.idle();
    assert.deepEqual(sent.map((s) => [s.tokens, s.body]), [[['tok-asker'], 'Your request is now planned']]);
    sent.length = 0;
    await api('PATCH', `/feature-requests/${c.body.id}`, { token: adminToken, body: { admin_note: 'soon' } });
    await push.idle();
    assert.equal(sent.length, 0, 'no push when status is unchanged');

    assert.equal((await api('DELETE', `/feature-requests/${c.body.id}`, { token: other.token })).status, 403);
    assert.deepEqual((await api('DELETE', `/feature-requests/${c.body.id}`, { token: asker.token })).body, { ok: true });
    assert.deepEqual((await api('DELETE', `/feature-requests/${second.id}`, { token: adminToken })).body, { ok: true });
    assert.equal((await api('DELETE', `/feature-requests/${second.id}`, { token: adminToken })).status, 404);
    assert.equal((await api('PATCH', '/feature-requests/999999', { token: adminToken, body: { status: 'done' } })).status, 404);
  } finally {
    await push.idle();
    push.send = realSend;
  }
});
