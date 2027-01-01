import bcrypt from 'bcryptjs';
import jwt from 'jsonwebtoken';
import { query } from './db.js';
import { fail } from './validate.js';

export const USER_COLS =
  'id, username, display_name, color, avatar_url, birthday, is_admin, status_text, status_until, sync_visibility, active, token_version';

export const meUser = ({ active, password_hash, token_version, ...u }) => u;
export const publicUser = ({ active, password_hash, token_version, sync_visibility, ...u }) => u;
export const adminUser = (row) => ({ ...publicUser(row), active: row.active });

export const hashPassword = (pw) => bcrypt.hash(pw, 10);
export const checkPassword = (pw, hash) => bcrypt.compare(pw, hash);

export const signToken = (user) =>
  jwt.sign({ uid: user.id, tv: user.token_version }, process.env.JWT_SECRET, { algorithm: 'HS256', expiresIn: '90d' });

// Loads the user from the DB on every request, so deactivation, demotion and password changes
// (which bump token_version) apply immediately.
export async function requireAuth(req, res, next) {
  const m = /^Bearer (.+)$/.exec(req.get('authorization') || '');
  if (!m) fail(401, 'missing token');
  let payload;
  try {
    payload = jwt.verify(m[1], process.env.JWT_SECRET, { algorithms: ['HS256'] });
  } catch {
    fail(401, 'invalid token');
  }
  if (!Number.isInteger(payload?.uid)) fail(401, 'invalid token');
  const { rows } = await query(`SELECT ${USER_COLS} FROM users WHERE id = $1 AND active`, [payload.uid]);
  if (!rows[0] || (payload.tv ?? 0) !== rows[0].token_version) fail(401, 'invalid token');
  req.user = rows[0];
  next();
}

export function requireAdmin(req, res, next) {
  if (!req.user.is_admin) fail(403, 'admin only');
  next();
}

// Creates the bootstrap admin when the users table is empty.
export async function bootstrapAdmin() {
  const { rows } = await query('SELECT count(*)::int AS n FROM users');
  if (rows[0].n > 0) return false;
  const username = process.env.ADMIN_USERNAME?.trim().toLowerCase();
  const password = process.env.ADMIN_PASSWORD;
  if (!username || !password) {
    console.warn('users table is empty and ADMIN_USERNAME/ADMIN_PASSWORD are not set: nobody can log in');
    return false;
  }
  await query(
    `INSERT INTO users (username, display_name, password_hash, color, is_admin)
     VALUES ($1, $1, $2, '#E4572E', true) ON CONFLICT (username) DO NOTHING`,
    [username, await hashPassword(password)]
  );
  return true;
}
