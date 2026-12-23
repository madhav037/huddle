import fs from 'node:fs/promises';
import pg from 'pg';

// DATE columns stay 'YYYY-MM-DD' strings instead of local-midnight Dates.
pg.types.setTypeParser(1082, (v) => v);

function poolConfig(url) {
  if (!url) throw new Error('DATABASE_URL is not set');
  const { hostname } = new URL(url);
  const local = ['localhost', '127.0.0.1', '::1'].includes(hostname);
  return { connectionString: url, ssl: local ? false : { rejectUnauthorized: false }, max: 5 };
}

export const pool = new pg.Pool(poolConfig(process.env.DATABASE_URL));

export const query = (text, params) => pool.query(text, params);

export async function tx(fn) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const result = await fn(client);
    await client.query('COMMIT');
    return result;
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    throw err;
  } finally {
    client.release();
  }
}

const MIGRATIONS_DIR = new URL('../migrations/', import.meta.url);

export async function migrate() {
  const client = await pool.connect();
  try {
    // Lock so two booting instances never apply the same migration twice.
    await client.query('SELECT pg_advisory_lock(4815162342)');
    await client.query(
      'CREATE TABLE IF NOT EXISTS schema_migrations (name text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now())'
    );
    const { rows } = await client.query('SELECT name FROM schema_migrations');
    const done = new Set(rows.map((r) => r.name));
    const files = (await fs.readdir(MIGRATIONS_DIR)).filter((f) => f.endsWith('.sql')).sort();
    for (const file of files) {
      if (done.has(file)) continue;
      const sql = await fs.readFile(new URL(file, MIGRATIONS_DIR), 'utf8');
      await client.query('BEGIN');
      try {
        await client.query(sql);
        await client.query('INSERT INTO schema_migrations (name) VALUES ($1)', [file]);
        await client.query('COMMIT');
      } catch (err) {
        await client.query('ROLLBACK');
        throw new Error(`migration ${file} failed: ${err.message}`);
      }
    }
  } finally {
    await client.query('SELECT pg_advisory_unlock(4815162342)').catch(() => {});
    client.release();
  }
}
