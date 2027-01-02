// Each run gets its own throwaway database on the server in DATABASE_URL
// (CI service container) or the local Docker one, so nothing real is ever touched.
import pg from 'pg';

const base = process.env.DATABASE_URL || 'postgres://postgres:pg@localhost:55432/postgres';
const dbName = `huddle_test_${process.pid}_${Date.now()}`;
const adminClient = async (fn) => {
  const c = new pg.Client({ connectionString: base });
  await c.connect();
  try {
    return await fn(c);
  } finally {
    await c.end();
  }
};

await adminClient((c) => c.query(`CREATE DATABASE ${dbName}`));
const url = new URL(base);
url.pathname = `/${dbName}`;
process.env.DATABASE_URL = url.toString();
process.env.JWT_SECRET = 'test-secret';
process.env.APP_TZ = 'Asia/Kolkata';
process.env.ADMIN_USERNAME = 'admin';
process.env.ADMIN_PASSWORD = 'adminpass';
delete process.env.FIREBASE_SERVICE_ACCOUNT;

const { app } = await import('../src/app.js');
export const db = await import('../src/db.js');
export const { push } = await import('../src/push.js');
export const { places } = await import('../src/places.js');
places.fetch = async (url) => { throw new Error(`test reached the network: ${url}`); };
const { bootstrapAdmin } = await import('../src/users.js');
await db.migrate();
await db.migrate(); // second run must be a no-op
await bootstrapAdmin();

const server = app.listen(0);
const baseUrl = `http://127.0.0.1:${server.address().port}`;

export async function api(method, path, { token, body, headers } = {}) {
  const res = await fetch(baseUrl + path, {
    method,
    headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}), ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  return { status: res.status, body: await res.json() };
}

export async function login(username, password) {
  const r = await api('POST', '/auth/login', { body: { username, password } });
  if (r.status !== 200) throw new Error(`login ${username} failed: ${JSON.stringify(r.body)}`);
  return r.body.token;
}

let seq = 0;
export async function makeUser(adminToken, name = 'user', extra = {}) {
  const username = `${name}${++seq}`;
  const r = await api('POST', '/admin/users', {
    token: adminToken,
    body: { username, display_name: name, password: 'secret1', color: '#112233', ...extra },
  });
  if (r.status !== 200) throw new Error(`create ${username} failed: ${JSON.stringify(r.body)}`);
  return { ...r.body, token: await login(username, 'secret1') };
}

export const adminToken = await login('admin', 'adminpass');

export async function teardown() {
  await new Promise((r) => server.close(r));
  await db.pool.end();
  await adminClient((c) => c.query(`DROP DATABASE IF EXISTS ${dbName} WITH (FORCE)`));
}
