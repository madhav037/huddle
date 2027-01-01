import { Router } from 'express';
import { kickScheduler } from './messages.js';
import { query, tx } from '../db.js';
import {
  USER_COLS, meUser, publicUser, adminUser, hashPassword, checkPassword, signToken, requireAuth, requireAdmin,
} from '../users.js';
import * as v from '../validate.js';
import { fail, has } from '../validate.js';

export const publicRoutes = Router();
export const routes = Router();

// shortcut: in-memory limiter keyed by IP + username, fine for a single Render instance; move to the DB if we scale out.
// Keyed by username too so that, if the proxy hides real IPs, one person's typos never lock out the group.
const failures = new Map();
const MAX_FAILS = 10;
const WINDOW_MS = 15 * 60 * 1000;

publicRoutes.post('/auth/login', async (req, res) => {
  const username = v.text(req.body.username, 'username', { max: 50 }).toLowerCase();
  const password = rawPassword(req.body.password, 'password');
  const key = `${req.ip}|${username}`;
  const now = Date.now();
  const entry = failures.get(key);
  if (entry && entry.reset > now && entry.n >= MAX_FAILS) fail(429, 'too many attempts, try again later');
  const { rows } = await query(`SELECT ${USER_COLS}, password_hash FROM users WHERE username = $1`, [username]);
  const user = rows[0];
  if (!user || !user.active || !(await checkPassword(password, user.password_hash))) {
    if (failures.size > 10000) failures.clear();
    const e = entry && entry.reset > now ? entry : { n: 0, reset: now + WINDOW_MS };
    e.n += 1;
    failures.set(key, e);
    fail(401, 'invalid username or password');
  }
  failures.delete(key);
  res.json({ token: signToken(user), user: meUser(user) });
});

routes.use(requireAuth, kickScheduler); // every signed-in request can run due messages/rules

routes.get('/me', (req, res) => res.json(meUser(req.user)));

routes.patch('/me', async (req, res) => {
  const b = req.body;
  const set = {};
  if (has(b, 'display_name')) set.display_name = v.text(b.display_name, 'display_name', { max: 50 });
  if (has(b, 'color')) set.color = v.color(b.color, 'color');
  if (has(b, 'avatar_url')) set.avatar_url = v.url(b.avatar_url, 'avatar_url', { nullable: true });
  if (has(b, 'birthday')) set.birthday = v.day(b.birthday, 'birthday', { nullable: true });
  if (has(b, 'status_text')) set.status_text = v.text(b.status_text, 'status_text', { max: 100, nullable: true });
  if (has(b, 'status_until')) set.status_until = b.status_until === null ? null : v.iso(b.status_until, 'status_until');
  if (has(b, 'sync_visibility')) set.sync_visibility = v.oneOf(b.sync_visibility, 'sync_visibility', ['private', 'everyone']);
  const user = await updateUser(req.user.id, set);
  res.json(meUser(user));
});

routes.post('/me/password', async (req, res) => {
  const current = rawPassword(req.body.current_password, 'current_password');
  const next = v.password(req.body.new_password, 'new_password');
  const { rows } = await query('SELECT password_hash FROM users WHERE id = $1', [req.user.id]);
  if (!(await checkPassword(current, rows[0].password_hash))) fail(400, 'current password is wrong');
  // Signs out every other device; this one carries on with the new token.
  const user = await updateUser(req.user.id, { password_hash: await hashPassword(next) });
  res.json({ ok: true, token: signToken(user) });
});

routes.get('/users', async (req, res) => {
  const { rows } = await query(`SELECT ${USER_COLS} FROM users WHERE active ORDER BY display_name, id`);
  res.json(rows.map(publicUser));
});

routes.get('/admin/users', requireAdmin, async (req, res) => {
  const { rows } = await query(`SELECT ${USER_COLS} FROM users ORDER BY display_name, id`);
  res.json(rows.map(adminUser));
});

routes.post('/admin/users', requireAdmin, async (req, res) => {
  const b = req.body;
  if (typeof b.username !== 'string' || !v.USERNAME_RE.test(b.username)) {
    fail(400, 'username must be 3-20 characters of a-z 0-9 _ .');
  }
  const display_name = v.text(b.display_name, 'display_name', { max: 50 });
  const password = v.password(b.password, 'password');
  const color = v.color(b.color, 'color');
  const is_admin = has(b, 'is_admin') ? v.bool(b.is_admin, 'is_admin') : false;
  const { rows } = await query(
    `INSERT INTO users (username, display_name, password_hash, color, is_admin)
     VALUES ($1, $2, $3, $4, $5) ON CONFLICT (username) DO NOTHING RETURNING ${USER_COLS}`,
    [b.username, display_name, await hashPassword(password), color, is_admin]
  );
  if (!rows[0]) fail(409, 'username taken');
  res.json(publicUser(rows[0]));
});

routes.patch('/admin/users/:id', requireAdmin, async (req, res) => {
  const id = v.idParam(req.params.id);
  const b = req.body;
  const set = {};
  if (has(b, 'display_name')) set.display_name = v.text(b.display_name, 'display_name', { max: 50 });
  if (has(b, 'color')) set.color = v.color(b.color, 'color');
  if (has(b, 'password')) set.password_hash = await hashPassword(v.password(b.password, 'password'));
  if (has(b, 'is_admin')) set.is_admin = v.bool(b.is_admin, 'is_admin');
  if (has(b, 'active')) set.active = v.bool(b.active, 'active');
  if (id === req.user.id && (set.is_admin === false || set.active === false)) {
    fail(400, 'you cannot deactivate or un-admin yourself');
  }
  const user = await updateUser(id, set);
  res.json(publicUser(user));
});

// Passwords are compared exactly as typed (never trimmed), matching how they were stored.
function rawPassword(value, name) {
  if (typeof value !== 'string' || value.length < 1 || value.length > 200) fail(400, `${name} is required`);
  return value;
}

// A new password also ends all of the user's sessions and stops pushes to their phones.
async function updateUser(id, set) {
  const cols = Object.keys(set);
  const newPassword = has(set, 'password_hash');
  const sql = cols.length
    ? `UPDATE users SET ${cols.map((c, i) => `${c} = $${i + 2}`).join(', ')}${newPassword ? ', token_version = token_version + 1' : ''}
       WHERE id = $1 RETURNING ${USER_COLS}`
    : `SELECT ${USER_COLS} FROM users WHERE id = $1`;
  return tx(async (db) => {
    const { rows } = await db.query(sql, [id, ...Object.values(set)]);
    if (!rows[0]) fail(404, 'not found');
    if (newPassword) await db.query('DELETE FROM devices WHERE user_id = $1', [id]);
    return rows[0];
  });
}
