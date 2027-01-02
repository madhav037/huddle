// Admin notifications: messages sent now or at a set time, plus automatic rules
// ("nothing planned in N days", "hasn't posted in N days"). Pop-up messages are
// stored and fetched by the app, so they reach iPhones (no push) and survive a
// swiped-away notification; the push is only a nudge.
import { Router } from 'express';
import { query } from '../db.js';
import { notify } from '../push.js';
import { requireAdmin } from '../users.js';
import * as v from '../validate.js';
import { fail, has } from '../validate.js';
import { settleBets } from './bets.js';
import { appTz } from './media.js';

export const routes = Router();

const STYLES = ['push', 'popup'];
const KINDS = ['no_events', 'no_posts'];
const MSG_COLS = 'id, title, body, style, user_ids, send_at, sent_at, rule_id, created_at';
const RULE_COLS = 'id, kind, days, title, body, style, user_ids, active, created_at';
// Rules only fire in the daytime, so a 2 am app open doesn't ping everyone.
const RULE_HOURS = [10, 21];

const personalize = (text, name) => text.replaceAll('{name}', name);
const title = (b) => v.text(b.title, 'title', { max: 80 });
const body = (b) => v.text(b.body, 'body', { max: 500 });
const userIds = (b) => {
  if (b.user_ids === null) return null;
  const ids = v.ids(b.user_ids, 'user_ids');
  if (ids.length === 0) fail(400, 'user_ids must not be empty (use null for everyone)');
  return ids;
};

// ---- sending -------------------------------------------------------------

async function recipients(m) {
  const { rows } = m.user_ids
    ? await query('SELECT id, display_name FROM users WHERE active AND id = ANY($1)', [m.user_ids])
    : await query('SELECT id, display_name FROM users WHERE active AND id IS DISTINCT FROM $1', [m.created_by]);
  return rows;
}

/** Claims every message whose time has come and pushes it, one push per person. */
export async function sendDue(now) {
  now ??= await dbNow();
  const { rows } = await query(
    `UPDATE messages SET sent_at = $1 WHERE sent_at IS NULL AND send_at <= $1 RETURNING *`,
    [now]
  );
  for (const m of rows) {
    for (const u of await recipients(m)) {
      notify([u.id], personalize(m.title, u.display_name), personalize(m.body, u.display_name), {
        message_id: String(m.id),
        style: m.style,
      });
    }
  }
  return rows.length;
}

// The database's clock, so send times compare cleanly with created_at columns.
const dbNow = async () => (await query('SELECT now() AS t')).rows[0].t;

function localHour(now) {
  return Number(new Intl.DateTimeFormat('en-GB', { hour: '2-digit', hourCycle: 'h23', timeZone: appTz() }).format(now));
}

const CONDITIONS = {
  // Nothing on their calendar (owned, or going) from now until N days ahead. Phone-imported
  // events don't count. shortcut: any live repeating event counts as "planned".
  no_events: `NOT EXISTS (
      SELECT 1 FROM events e
      WHERE e.source = 'manual'
        AND (e.owner_id = u.id OR EXISTS (
          SELECT 1 FROM event_attendees a WHERE a.event_id = e.id AND a.user_id = u.id AND a.rsvp = 'going'))
        AND e.starts_at < $2::timestamptz + make_interval(days => r.days)
        AND (e.ends_at > $2::timestamptz OR (e.repeat_freq IS NOT NULL AND (e.repeat_until IS NULL OR e.repeat_until >= $2::timestamptz::date))))`,
  // No photo, video, comment or new event in the last N days (and their account is older than that).
  no_posts: `u.created_at < $2::timestamptz - make_interval(days => r.days)
      AND NOT EXISTS (SELECT 1 FROM media m WHERE m.user_id = u.id AND m.created_at > $2::timestamptz - make_interval(days => r.days))
      AND NOT EXISTS (SELECT 1 FROM comments c WHERE c.user_id = u.id AND c.created_at > $2::timestamptz - make_interval(days => r.days))
      AND NOT EXISTS (SELECT 1 FROM events e WHERE e.owner_id = u.id AND e.source = 'manual'
                        AND e.created_at > $2::timestamptz - make_interval(days => r.days))`,
};

/** Fires each active rule for the people it matches, at most once per `days` per person. */
export async function runRules(now) {
  now ??= await dbNow();
  const hour = localHour(now);
  if (hour < RULE_HOURS[0] || hour >= RULE_HOURS[1]) return 0;
  const { rows: rules } = await query('SELECT * FROM rules WHERE active');
  let fired = 0;
  for (const r of rules) {
    // The ON CONFLICT ... WHERE makes the claim atomic, so a restart or a second tick can't repeat it.
    const res = await query(
      `WITH r AS (SELECT * FROM rules WHERE id = $1),
       due AS (
         SELECT u.id FROM users u, r
         WHERE u.active
           AND (r.user_ids IS NULL AND u.id IS DISTINCT FROM r.created_by OR u.id = ANY(r.user_ids))
           AND ${CONDITIONS[r.kind]}),
       claimed AS (
         INSERT INTO rule_sends (rule_id, user_id, sent_at) SELECT $1, id, $2::timestamptz FROM due
         ON CONFLICT (rule_id, user_id) DO UPDATE SET sent_at = EXCLUDED.sent_at
           WHERE rule_sends.sent_at <= $2::timestamptz - make_interval(days => (SELECT days FROM r))
         RETURNING user_id)
       INSERT INTO messages (title, body, style, user_ids, send_at, rule_id, created_by)
       SELECT r.title, r.body, r.style, ARRAY[c.user_id], $2::timestamptz, r.id, r.created_by FROM claimed c, r`,
      [r.id, now]
    );
    fired += res.rowCount;
  }
  return fired;
}

let running = false;
/** One scheduler pass: rules first, so their messages go out in the same pass; bets in between. */
export async function tick(now) {
  if (running) return;
  running = true;
  try {
    await runRules(now);
    // A bad bet row must not stop admin messages from going out.
    await settleBets(now).catch((err) => console.error('settling bets failed:', err.message));
    await sendDue(now);
  } finally {
    running = false;
  }
}

// Runs off people using the app (at most once a minute) instead of a timer, so the
// free Neon database can still suspend when nobody's around. shortcut: scheduled
// messages and rules go out when someone next opens the app, not at the exact minute.
let schedulerOn = false;
let lastKick = 0;
export function enableScheduler() {
  schedulerOn = true;
  lastKick = 0;
}
export function kickScheduler(req, res, next) {
  if (schedulerOn && Date.now() - lastKick > 60_000) {
    lastKick = Date.now();
    tick().catch((err) => console.error('scheduler failed:', err.message));
  }
  next();
}

// ---- admin: messages -----------------------------------------------------

routes.get('/admin/messages', requireAdmin, async (req, res) => {
  const { rows } = await query(`SELECT ${MSG_COLS} FROM messages ORDER BY send_at DESC, id DESC LIMIT 100`);
  res.json(rows);
});

routes.post('/admin/messages', requireAdmin, async (req, res) => {
  const b = req.body;
  const style = has(b, 'style') ? v.oneOf(b.style, 'style', STYLES) : 'push';
  const ids = has(b, 'user_ids') ? userIds(b) : null;
  let sendAt = null; // null = now, by the database clock
  if (has(b, 'send_at') && b.send_at !== null) {
    sendAt = v.iso(b.send_at, 'send_at');
    if (sendAt - Date.now() > 366 * 864e5) fail(400, 'send_at must be within a year');
  }
  const { rows } = await query(
    `INSERT INTO messages (title, body, style, user_ids, send_at, created_by)
     VALUES ($1, $2, $3, $4, COALESCE($5, now()), $6) RETURNING ${MSG_COLS}`,
    [title(b), body(b), style, ids, sendAt, req.user.id]
  );
  await sendDue(); // goes out now unless scheduled for later
  const { rows: fresh } = await query(`SELECT ${MSG_COLS} FROM messages WHERE id = $1`, [rows[0].id]);
  res.json(fresh[0]);
});

routes.delete('/admin/messages/:id', requireAdmin, async (req, res) => {
  const id = v.idParam(req.params.id);
  const { rowCount } = await query('DELETE FROM messages WHERE id = $1 AND sent_at IS NULL', [id]);
  if (rowCount === 0) fail(409, 'only a message that has not gone out yet can be cancelled');
  res.json({ ok: true });
});

// ---- admin: rules --------------------------------------------------------

function ruleFields(b, partial) {
  const set = {};
  const want = (k) => !partial || has(b, k);
  if (want('kind')) set.kind = v.oneOf(b.kind, 'kind', KINDS);
  if (want('days')) set.days = v.int(b.days, 'days', { min: 1, max: 365 });
  if (want('title')) set.title = title(b);
  if (want('body')) set.body = body(b);
  if (has(b, 'style')) set.style = v.oneOf(b.style, 'style', STYLES);
  if (has(b, 'user_ids')) set.user_ids = userIds(b);
  if (has(b, 'active')) set.active = v.bool(b.active, 'active');
  return set;
}

routes.get('/admin/rules', requireAdmin, async (req, res) => {
  const { rows } = await query(`SELECT ${RULE_COLS} FROM rules ORDER BY created_at DESC, id DESC`);
  res.json(rows);
});

routes.post('/admin/rules', requireAdmin, async (req, res) => {
  const set = { ...ruleFields(req.body, false), created_by: req.user.id };
  const cols = Object.keys(set);
  const { rows } = await query(
    `INSERT INTO rules (${cols.join(', ')}) VALUES (${cols.map((_, i) => `$${i + 1}`).join(', ')}) RETURNING ${RULE_COLS}`,
    Object.values(set)
  );
  res.json(rows[0]);
});

routes.patch('/admin/rules/:id', requireAdmin, async (req, res) => {
  const id = v.idParam(req.params.id);
  const set = ruleFields(req.body, true);
  const cols = Object.keys(set);
  const { rows } = cols.length
    ? await query(
        `UPDATE rules SET ${cols.map((c, i) => `${c} = $${i + 2}`).join(', ')} WHERE id = $1 RETURNING ${RULE_COLS}`,
        [id, ...Object.values(set)]
      )
    : await query(`SELECT ${RULE_COLS} FROM rules WHERE id = $1`, [id]);
  if (!rows[0]) fail(404, 'not found');
  res.json(rows[0]);
});

routes.delete('/admin/rules/:id', requireAdmin, async (req, res) => {
  const id = v.idParam(req.params.id);
  const { rowCount } = await query('DELETE FROM rules WHERE id = $1', [id]);
  if (rowCount === 0) fail(404, 'not found');
  res.json({ ok: true });
});

// ---- everyone: pop-ups ---------------------------------------------------

/** My unseen pop-ups from the last 30 days, oldest first, with {name} filled in. */
routes.get('/messages/popups', async (req, res) => {
  const me = req.user;
  await sendDue(); // a scheduled pop-up that just came due shows on this app start, not the next
  const { rows } = await query(
    `SELECT m.id, m.title, m.body, m.sent_at FROM messages m
     WHERE m.style = 'popup' AND m.sent_at IS NOT NULL AND m.sent_at > now() - interval '30 days'
       AND (m.user_ids IS NULL AND m.created_by IS DISTINCT FROM $1
            AND m.sent_at >= (SELECT created_at FROM users WHERE id = $1) OR $1 = ANY(m.user_ids))
       AND NOT EXISTS (SELECT 1 FROM message_seen s WHERE s.message_id = m.id AND s.user_id = $1)
     ORDER BY m.sent_at, m.id`,
    [me.id]
  );
  res.json(rows.map((m) => ({ ...m, title: personalize(m.title, me.display_name), body: personalize(m.body, me.display_name) })));
});

routes.post('/messages/:id/seen', async (req, res) => {
  const id = v.idParam(req.params.id);
  await query(
    `INSERT INTO message_seen (message_id, user_id) SELECT id, $2 FROM messages WHERE id = $1 ON CONFLICT DO NOTHING`,
    [id, req.user.id]
  );
  res.json({ ok: true });
});

