import { Router } from 'express';
import { query, tx } from '../db.js';
import { loadEvents, loadDetail, visibleEvent, eventParticipants } from '../privacy.js';
import { notify } from '../push.js';
import * as v from '../validate.js';
import { fail, has } from '../validate.js';

export const routes = Router();

const KINDS = ['event', 'plan', 'trip'];
const VISIBILITIES = ['everyone', 'lists', 'private'];
const isPlan = (kind) => kind === 'plan' || kind === 'trip';

function parseEvent(b, partial) {
  const f = {};
  const want = (k) => !partial || has(b, k);
  if (want('title')) f.title = v.text(b.title, 'title', { max: 200 });
  if (has(b, 'notes')) f.notes = v.text(b.notes, 'notes', { max: 5000, nullable: true });
  if (has(b, 'location')) f.location = v.text(b.location, 'location', { max: 300, nullable: true });
  if (want('starts_at')) f.starts_at = v.iso(b.starts_at, 'starts_at');
  if (want('ends_at')) f.ends_at = v.iso(b.ends_at, 'ends_at');
  if (has(b, 'all_day')) f.all_day = v.bool(b.all_day, 'all_day');
  if (has(b, 'kind')) f.kind = v.oneOf(b.kind, 'kind', KINDS);
  if (has(b, 'visibility')) f.visibility = v.oneOf(b.visibility, 'visibility', VISIBILITIES);
  if (has(b, 'color')) f.color = v.color(b.color, 'color', { nullable: true });
  const listIds = has(b, 'list_ids') ? v.ids(b.list_ids, 'list_ids') : undefined;
  const attendeeIds = has(b, 'attendee_ids') ? v.ids(b.attendee_ids, 'attendee_ids') : undefined;
  return { f, listIds, attendeeIds };
}

async function setLists(db, ownerId, eventId, listIds) {
  const { rows } = await db.query('SELECT id FROM lists WHERE id = ANY($1) AND owner_id = $2', [listIds, ownerId]);
  if (rows.length !== listIds.length) fail(400, 'list_ids must be your own lists');
  await db.query('DELETE FROM event_lists WHERE event_id = $1', [eventId]);
  await db.query('INSERT INTO event_lists (event_id, list_id) SELECT $1, unnest($2::int[])', [eventId, listIds]);
}

// Replaces the attendee set, keeping existing RSVPs. Returns the newly added user ids.
async function setAttendees(db, ownerId, eventId, attendeeIds) {
  const ids = attendeeIds.filter((id) => id !== ownerId);
  const { rows } = await db.query('SELECT id FROM users WHERE id = ANY($1) AND active', [ids]);
  if (rows.length !== ids.length) fail(400, 'attendee_ids contains an unknown user');
  await db.query('DELETE FROM event_attendees WHERE event_id = $1 AND NOT (user_id = ANY($2::int[]))', [eventId, ids]);
  const added = await db.query(
    `INSERT INTO event_attendees (event_id, user_id) SELECT $1, unnest($2::int[])
     ON CONFLICT DO NOTHING RETURNING user_id`,
    [eventId, ids]
  );
  return added.rows.map((r) => r.user_id);
}

function inviteNotify(user, event, newIds) {
  if (!isPlan(event.kind) || newIds.length === 0) return;
  notify(newIds, `New ${event.kind}`, `${user.display_name} invited you to ${event.title}`, { event_id: String(event.id) });
}

async function participantNotify(user, eventId, title, body) {
  const ids = await eventParticipants(eventId);
  notify(ids.filter((id) => id !== user.id), title, body, { event_id: String(eventId) });
}

// Owner-only actions: 404 if the viewer can't see the event, 403 if they can but don't own it.
async function ownedEvent(user, id) {
  const e = await visibleEvent(user.id, id);
  if (e.owner_id !== user.id) fail(403, 'only the owner can do that');
  return e;
}

routes.get('/events', async (req, res) => {
  const from = v.iso(req.query.from, 'from');
  const to = v.iso(req.query.to, 'to');
  if (to < from) fail(400, 'to must be after from');
  // Overlap with [from, to); zero-length events count when they start inside it.
  const events = await loadEvents(
    req.user.id,
    'e.starts_at < $3 AND (e.ends_at > $2 OR (e.ends_at = e.starts_at AND e.starts_at >= $2))',
    [from, to]
  );
  res.json(events);
});

routes.get('/events/:id', async (req, res) => {
  res.json(await loadDetail(req.user.id, v.idParam(req.params.id)));
});

routes.post('/events', async (req, res) => {
  const { f, listIds, attendeeIds } = parseEvent(req.body, false);
  if (f.ends_at < f.starts_at) fail(400, 'ends_at must not be before starts_at');
  const cols = Object.keys(f);
  const { event, added } = await tx(async (db) => {
    const { rows } = await db.query(
      `INSERT INTO events (owner_id, ${cols.join(', ')}) VALUES ($1, ${cols.map((_, i) => `$${i + 2}`).join(', ')})
       RETURNING id, kind, title`,
      [req.user.id, ...Object.values(f)]
    );
    if (listIds) await setLists(db, req.user.id, rows[0].id, listIds);
    const added = attendeeIds ? await setAttendees(db, req.user.id, rows[0].id, attendeeIds) : [];
    return { event: rows[0], added };
  });
  inviteNotify(req.user, event, added);
  res.json(await loadDetail(req.user.id, event.id));
});

routes.patch('/events/:id', async (req, res) => {
  const id = v.idParam(req.params.id);
  await ownedEvent(req.user, id);
  const { f, listIds, attendeeIds } = parseEvent(req.body, true);
  const { event, added } = await tx(async (db) => {
    const cur = (await db.query('SELECT starts_at, ends_at FROM events WHERE id = $1 FOR UPDATE', [id])).rows[0];
    if ((f.ends_at ?? cur.ends_at) < (f.starts_at ?? cur.starts_at)) fail(400, 'ends_at must not be before starts_at');
    const cols = Object.keys(f);
    const { rows } = await db.query(
      `UPDATE events SET ${cols.map((c, i) => `${c} = $${i + 2}, `).join('')}updated_at = now()
       WHERE id = $1 RETURNING id, kind, title`,
      [id, ...Object.values(f)]
    );
    if (listIds) await setLists(db, req.user.id, id, listIds);
    const added = attendeeIds ? await setAttendees(db, req.user.id, id, attendeeIds) : [];
    return { event: rows[0], added };
  });
  inviteNotify(req.user, event, added);
  res.json(await loadDetail(req.user.id, id));
});

routes.delete('/events/:id', async (req, res) => {
  const id = v.idParam(req.params.id);
  await ownedEvent(req.user, id);
  await query('DELETE FROM events WHERE id = $1', [id]);
  res.json({ ok: true });
});

const RSVP_TEXT = { going: 'is going to', maybe: 'might come to', declined: "can't make" };

routes.post('/events/:id/rsvp', async (req, res) => {
  const id = v.idParam(req.params.id);
  const rsvp = v.oneOf(req.body.rsvp, 'rsvp', ['going', 'maybe', 'declined']);
  const e = await visibleEvent(req.user.id, id);
  if (!e.is_attendee) fail(403, 'only attendees can RSVP');
  await query('UPDATE event_attendees SET rsvp = $1 WHERE event_id = $2 AND user_id = $3', [rsvp, id, req.user.id]);
  notify([e.owner_id], 'RSVP', `${req.user.display_name} ${RSVP_TEXT[rsvp]} ${e.title}`, { event_id: String(id) });
  res.json(await loadDetail(req.user.id, id));
});

// ---- polls ----

async function participantEvent(user, eventId) {
  const e = await visibleEvent(user.id, eventId);
  if (e.owner_id !== user.id && !e.is_attendee) fail(403, 'only the owner and attendees can do that');
  return e;
}

async function optionEventId(optionId) {
  const { rows } = await query('SELECT event_id FROM poll_options WHERE id = $1', [optionId]);
  if (!rows[0]) fail(404, 'not found');
  return rows[0].event_id;
}

routes.post('/events/:id/poll-options', async (req, res) => {
  const id = v.idParam(req.params.id);
  const e = await participantEvent(req.user, id);
  const starts = v.iso(req.body.starts_at, 'starts_at');
  const ends = v.iso(req.body.ends_at, 'ends_at');
  if (ends < starts) fail(400, 'ends_at must not be before starts_at');
  await query('INSERT INTO poll_options (event_id, starts_at, ends_at) VALUES ($1, $2, $3)', [id, starts, ends]);
  await participantNotify(req.user, id, 'New date option', `${req.user.display_name} suggested a date for ${e.title}`);
  res.json(await loadDetail(req.user.id, id));
});

routes.post('/poll-options/:id/vote', async (req, res) => {
  const optionId = v.idParam(req.params.id);
  const eventId = await optionEventId(optionId);
  await participantEvent(req.user, eventId);
  const removed = await query('DELETE FROM poll_votes WHERE option_id = $1 AND user_id = $2', [optionId, req.user.id]);
  if (!removed.rowCount) {
    await query('INSERT INTO poll_votes (option_id, user_id) VALUES ($1, $2) ON CONFLICT DO NOTHING', [optionId, req.user.id]);
  }
  res.json(await loadDetail(req.user.id, eventId));
});

routes.delete('/poll-options/:id', async (req, res) => {
  const optionId = v.idParam(req.params.id);
  const eventId = await optionEventId(optionId);
  await ownedEvent(req.user, eventId);
  await query('DELETE FROM poll_options WHERE id = $1', [optionId]);
  res.json(await loadDetail(req.user.id, eventId));
});

// ---- comments ----

routes.get('/events/:id/comments', async (req, res) => {
  const id = v.idParam(req.params.id);
  await visibleEvent(req.user.id, id);
  const { rows } = await query(
    'SELECT id, user_id, body, created_at FROM comments WHERE event_id = $1 ORDER BY created_at, id',
    [id]
  );
  res.json(rows);
});

routes.post('/events/:id/comments', async (req, res) => {
  const id = v.idParam(req.params.id);
  const e = await visibleEvent(req.user.id, id);
  const body = v.text(req.body.body, 'body', { max: 2000 });
  const { rows } = await query(
    'INSERT INTO comments (event_id, user_id, body) VALUES ($1, $2, $3) RETURNING id, user_id, body, created_at',
    [id, req.user.id, body]
  );
  if (isPlan(e.kind)) {
    const snippet = body.length > 100 ? `${body.slice(0, 99)}…` : body;
    await participantNotify(req.user, id, e.title, `${req.user.display_name}: ${snippet}`);
  }
  res.json(rows[0]);
});

// ---- phone calendar import ----

routes.post('/events/sync', async (req, res) => {
  const b = req.body;
  const from = v.iso(b.from, 'from');
  const to = v.iso(b.to, 'to');
  if (to < from) fail(400, 'to must be after from');
  if (!Array.isArray(b.events) || b.events.length > 5000) fail(400, 'events must be an array of at most 5000');
  const items = b.events.map((x, i) => {
    if (!x || typeof x !== 'object') fail(400, `events[${i}] must be an object`);
    const item = {
      external_id: v.text(x.external_id, `events[${i}].external_id`, { max: 255 }),
      // Device events can be untitled.
      title: v.text(x.title ?? '', `events[${i}].title`, { min: 0, max: 200 }),
      starts_at: v.iso(x.starts_at, `events[${i}].starts_at`),
      ends_at: v.iso(x.ends_at, `events[${i}].ends_at`),
      all_day: has(x, 'all_day') ? v.bool(x.all_day, `events[${i}].all_day`) : false,
      location: has(x, 'location') ? v.text(x.location, `events[${i}].location`, { max: 300, nullable: true }) : null,
    };
    if (item.ends_at < item.starts_at) fail(400, `events[${i}].ends_at must not be before starts_at`);
    return item;
  });
  const xids = items.map((x) => x.external_id);
  if (new Set(xids).size !== xids.length) fail(400, 'duplicate external_id in events');

  const result = await tx(async (db) => {
    // Visibility is only set on insert: re-syncing never overrides what the owner chose.
    const up = await db.query(
      `INSERT INTO events (owner_id, source, external_id, title, starts_at, ends_at, all_day, location, visibility)
       SELECT $1, 'device', t.xid, t.title, t.s, t.e, t.ad, t.loc, $2
       FROM unnest($3::text[], $4::text[], $5::timestamptz[], $6::timestamptz[], $7::bool[], $8::text[])
         AS t(xid, title, s, e, ad, loc)
       ON CONFLICT (owner_id, external_id) DO UPDATE SET
         title = EXCLUDED.title, starts_at = EXCLUDED.starts_at, ends_at = EXCLUDED.ends_at,
         all_day = EXCLUDED.all_day, location = EXCLUDED.location, updated_at = now()`,
      [
        req.user.id, req.user.sync_visibility, xids, items.map((x) => x.title), items.map((x) => x.starts_at),
        items.map((x) => x.ends_at), items.map((x) => x.all_day), items.map((x) => x.location),
      ]
    );
    const del = await db.query(
      `DELETE FROM events WHERE owner_id = $1 AND source = 'device'
         AND starts_at <= $3 AND ends_at >= $2 AND NOT (external_id = ANY($4::text[]))`,
      [req.user.id, from, to, xids]
    );
    return { upserted: up.rowCount, deleted: del.rowCount };
  });
  res.json(result);
});
