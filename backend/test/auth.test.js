import { test } from 'node:test';
import assert from 'node:assert/strict';
import { api, login, makeUser, adminToken } from './helpers.js';

test('health does not need auth', async () => {
  assert.deepEqual(await api('GET', '/health'), { status: 200, body: { ok: true } });
});

test('login: good, bad password, unknown user, inactive', async () => {
  const good = await api('POST', '/auth/login', { body: { username: 'ADMIN', password: 'adminpass' } });
  assert.equal(good.status, 200);
  assert.ok(good.body.token);
  assert.equal(good.body.user.username, 'admin');
  assert.equal(good.body.user.is_admin, true);
  assert.equal(good.body.user.sync_visibility, 'private');
  assert.equal(good.body.user.password_hash, undefined);

  assert.equal((await api('POST', '/auth/login', { body: { username: 'admin', password: 'nope!!' } })).status, 401);
  assert.equal((await api('POST', '/auth/login', { body: { username: 'ghost', password: 'whatever' } })).status, 401);
  assert.equal((await api('POST', '/auth/login', { body: { username: 'admin' } })).status, 400);

  const u = await makeUser(adminToken, 'leaver');
  assert.equal((await api('PATCH', `/admin/users/${u.id}`, { token: adminToken, body: { active: false } })).status, 200);
  const r = await api('POST', '/auth/login', { body: { username: u.username, password: 'secret1' } });
  assert.equal(r.status, 401);
  // An existing token of a deactivated user stops working immediately.
  assert.equal((await api('GET', '/me', { token: u.token })).status, 401);
});

test('auth required, bad tokens rejected, errors are JSON', async () => {
  assert.equal((await api('GET', '/me')).status, 401);
  assert.equal((await api('GET', '/me', { token: 'garbage' })).status, 401);
  const notFound = await api('GET', '/nope', { token: adminToken });
  assert.deepEqual(notFound, { status: 404, body: { error: 'not found' } });
  assert.equal((await api('GET', '/events/abc', { token: adminToken })).status, 404);
  assert.equal((await api('GET', '/events/99999999999', { token: adminToken })).status, 404);
});

test('me: get, patch, validation, password change', async () => {
  const u = await makeUser(adminToken, 'mee');
  const me = await api('GET', '/me', { token: u.token });
  assert.equal(me.body.id, u.id);
  assert.equal(me.body.sync_visibility, 'private');

  const p = await api('PATCH', '/me', {
    token: u.token,
    body: { display_name: 'Mee', color: '#aabbcc', birthday: '2000-02-29', status_text: 'free tonight', status_until: '2030-01-01T00:00:00.000Z', sync_visibility: 'everyone' },
  });
  assert.equal(p.status, 200);
  assert.equal(p.body.display_name, 'Mee');
  assert.equal(p.body.color, '#AABBCC');
  assert.equal(p.body.birthday, '2000-02-29');
  assert.equal(p.body.status_until, '2030-01-01T00:00:00.000Z');
  assert.equal(p.body.sync_visibility, 'everyone');

  for (const body of [{ color: 'red' }, { birthday: '2001-02-29' }, { sync_visibility: 'lists' }, { avatar_url: 'http://x.y/a.png' }, { status_until: 'tomorrow' }]) {
    assert.equal((await api('PATCH', '/me', { token: u.token, body })).status, 400, JSON.stringify(body));
  }

  assert.equal((await api('POST', '/me/password', { token: u.token, body: { current_password: 'wrong!', new_password: 'newpass1' } })).status, 400);
  assert.equal((await api('POST', '/me/password', { token: u.token, body: { current_password: 'secret1', new_password: '123' } })).status, 400);
  const changed = (await api('POST', '/me/password', { token: u.token, body: { current_password: 'secret1', new_password: 'newpass1' } })).body;
  assert.equal(changed.ok, true);
  assert.equal((await api('GET', '/me', { token: u.token })).status, 401, 'the old token is signed out');
  const again = await api('GET', '/me', { token: changed.token });
  assert.equal(again.status, 200, 'the device that changed it stays signed in');
  assert.equal(again.body.token_version, undefined);
  assert.ok(await login(u.username, 'newpass1'));
  // Passwords are not trimmed anywhere.
  assert.equal((await api('POST', '/me/password', { token: changed.token, body: { current_password: 'newpass1', new_password: ' spaced ' } })).status, 200);
  assert.ok(await login(u.username, ' spaced '));
  assert.equal((await api('POST', '/auth/login', { body: { username: u.username, password: 'spaced' } })).status, 401);
});

test('members list hides sync_visibility and inactive users', async () => {
  const u = await makeUser(adminToken, 'member');
  const r = await api('GET', '/users', { token: u.token });
  assert.equal(r.status, 200);
  assert.ok(r.body.some((x) => x.id === u.id));
  assert.ok(r.body.every((x) => x.sync_visibility === undefined && x.active === undefined));
  assert.ok(!r.body.some((x) => x.username.startsWith('leaver')));
});

test('admin routes are 403 for non-admins', async () => {
  const u = await makeUser(adminToken, 'plain');
  assert.equal((await api('GET', '/admin/users', { token: u.token })).status, 403);
  assert.equal((await api('POST', '/admin/users', { token: u.token, body: { username: 'sneaky', display_name: 'x', password: 'secret1', color: '#000000' } })).status, 403);
  assert.equal((await api('PATCH', `/admin/users/${u.id}`, { token: u.token, body: { is_admin: true } })).status, 403);
});

test('admin: create, 409, validation, patch, self-protection', async () => {
  const all = await api('GET', '/admin/users', { token: adminToken });
  assert.equal(all.status, 200);
  assert.ok(all.body.some((x) => x.active === false));

  const c = await api('POST', '/admin/users', { token: adminToken, body: { username: 'new.user_1', display_name: 'New', password: 'secret1', color: '#123456', is_admin: true } });
  assert.equal(c.status, 200);
  assert.equal(c.body.is_admin, true);
  assert.equal(c.body.sync_visibility, undefined);
  assert.equal((await api('POST', '/admin/users', { token: adminToken, body: { username: 'new.user_1', display_name: 'Dup', password: 'secret1', color: '#123456' } })).status, 409);
  for (const username of ['Upper', 'ab', 'way_too_long_username_x', 'bad-dash']) {
    assert.equal((await api('POST', '/admin/users', { token: adminToken, body: { username, display_name: 'x', password: 'secret1', color: '#123456' } })).status, 400, username);
  }

  const p = await api('PATCH', `/admin/users/${c.body.id}`, { token: adminToken, body: { display_name: 'Renamed', password: 'another1', is_admin: false } });
  assert.equal(p.status, 200);
  assert.equal(p.body.display_name, 'Renamed');
  assert.equal(p.body.is_admin, false);
  assert.ok(await login('new.user_1', 'another1'));
  assert.equal((await api('PATCH', '/admin/users/99999', { token: adminToken, body: { display_name: 'x' } })).status, 404);

  const me = (await api('GET', '/me', { token: adminToken })).body;
  assert.equal((await api('PATCH', `/admin/users/${me.id}`, { token: adminToken, body: { active: false } })).status, 400);
  assert.equal((await api('PATCH', `/admin/users/${me.id}`, { token: adminToken, body: { is_admin: false } })).status, 400);
});
