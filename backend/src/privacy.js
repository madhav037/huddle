// The one privacy rule. Every route that exposes event details, comments, media or
// memories filters through canSee(); never re-derive it elsewhere.
import { pool } from './db.js';
import { fail } from './validate.js';
import { expand } from './repeat.js';

// Shared shape of both predicates; they differ only in which attendee RSVPs count.
const visibleVia = (e, v, attendeeRsvp) => `(
  ${e}.owner_id = ${v}
  OR ${e}.visibility = 'everyone'
  OR EXISTS (SELECT 1 FROM event_attendees pa WHERE pa.event_id = ${e}.id AND pa.user_id = ${v} AND ${attendeeRsvp})
  OR (${e}.visibility = 'lists' AND EXISTS (
        SELECT 1 FROM event_lists pel JOIN lists pl ON pl.id = pel.list_id
        WHERE pel.event_id = ${e}.id AND (pl.owner_id = ${v}
          OR EXISTS (SELECT 1 FROM list_members plm
            WHERE plm.list_id = pel.list_id AND plm.user_id = ${v} AND plm.status = 'accepted')))))`;

// SQL predicate: viewer `v` (a $n placeholder) may see details of event alias `e`.
// Declined attendees fall back to the event's normal visibility (usually busy).
export const canSee = (e, v) => visibleVia(e, v, "pa.rsvp <> 'declined'");

// Stricter: may see the event's photos and comments. Invitees who are pending/maybe see the
// details so they can decide, but photos and chat need rsvp 'going' (or visibility/owner).
export const canSeeMedia = (e, v) => visibleVia(e, v, "pa.rsvp = 'going'");

// Media without an event is visible to all members; with one, only to viewers who may see its media.
// If its event was deleted, only the uploader keeps it (the event may have been secret).
export const mediaVisible = (m, v) =>
  `((${m}.event_id IS NULL AND (NOT ${m}.uploader_only OR ${m}.user_id = ${v})) OR EXISTS (SELECT 1 FROM events pe WHERE pe.id = ${m}.event_id AND ${canSeeMedia('pe', v)}))`;

export const MEDIA_COLS =
  'm.id, m.user_id, m.day, m.event_id, m.kind, m.url, m.thumb_url, m.caption, m.width, m.height, m.duration, m.created_at';

// Loads events matching `where` (params start at $2; $1 is the viewer) as EventViews.
// With `window` ({from, to, tz}), repeating events become one view per occurrence in the window.
export async function loadEvents(viewerId, where, params = [], db = pool, window = null) {
  const { rows } = await db.query(
    `SELECT e.*, ${canSee('e', '$1')} AS visible, ${canSeeMedia('e', '$1')} AS media_ok,
       (SELECT count(*) FROM media m WHERE m.event_id = e.id)::int AS media_count,
       (SELECT count(*) FROM comments c WHERE c.event_id = e.id)::int AS comment_count,
       (SELECT coalesce(m.thumb_url, m.url) FROM media m WHERE m.event_id = e.id AND m.kind = 'photo'
          ORDER BY m.created_at DESC, m.id DESC LIMIT 1) AS cover_url,
       coalesce((SELECT json_agg(json_build_object('user_id', a.user_id, 'rsvp', a.rsvp) ORDER BY a.user_id)
          FROM event_attendees a WHERE a.event_id = e.id), '[]') AS attendees,
       coalesce((SELECT json_agg(el.list_id ORDER BY el.list_id) FROM event_lists el WHERE el.event_id = e.id), '[]') AS list_ids
     FROM events e JOIN users u ON u.id = e.owner_id AND u.active
     WHERE ${where}
     ORDER BY e.starts_at, e.id`,
    [viewerId, ...params]
  );
  if (!window) return rows.map((r) => toView(r, viewerId));
  const views = [];
  for (const r of rows) {
    const view = toView(r, viewerId);
    if (!r.repeat_freq) views.push(view);
    // Busy blocks expand too; the spread keeps their six keys.
    else for (const o of expand({ ...r, repeat: repeatOf(r) }, window.from, window.to, window.tz)) views.push({ ...view, ...o });
  }
  return views.sort((a, b) => a.starts_at - b.starts_at || a.id - b.id);
}

export const repeatOf = (r) =>
  r.repeat_freq ? { freq: r.repeat_freq, interval: r.repeat_interval, until: r.repeat_until } : null;

function toView(r, viewerId) {
  const base = { id: r.id, owner_id: r.owner_id, starts_at: r.starts_at, ends_at: r.ends_at, all_day: r.all_day };
  // Busy block is built explicitly so no new column can ever leak into it.
  if (!r.visible) return { ...base, busy: true };
  return {
    ...base,
    busy: false,
    title: r.title,
    notes: r.notes,
    location: r.location,
    kind: r.kind,
    source: r.source,
    visibility: r.visibility,
    list_ids: r.owner_id === viewerId ? r.list_ids : [],
    attendees: r.attendees,
    color: r.color,
    // Counts and cover are part of the photos/chat, so they follow canSeeMedia.
    media_count: r.media_ok ? r.media_count : 0,
    comment_count: r.media_ok ? r.comment_count : 0,
    cover_url: r.media_ok ? r.cover_url : null,
    repeat: repeatOf(r),
    series_start: r.starts_at,
  };
}

// EventDetail, or 404 when the viewer may not see details.
export async function loadDetail(viewerId, eventId, db = pool) {
  const [view] = await loadEvents(viewerId, 'e.id = $2', [eventId], db);
  if (!view || view.busy) fail(404, 'not found');
  const { rows } = await db.query(
    `SELECT p.id, p.starts_at, p.ends_at,
       coalesce(array_agg(v.user_id ORDER BY v.user_id) FILTER (WHERE v.user_id IS NOT NULL), '{}') AS vote_user_ids
     FROM poll_options p LEFT JOIN poll_votes v ON v.option_id = p.id
     WHERE p.event_id = $1 GROUP BY p.id ORDER BY p.starts_at, p.id`,
    [eventId]
  );
  return { ...view, poll_options: rows };
}

// Minimal event row for permission checks, or 404 when the viewer may not see details.
export async function visibleEvent(viewerId, eventId, db = pool) {
  const { rows } = await db.query(
    `SELECT e.id, e.owner_id, e.kind, e.title,
       EXISTS (SELECT 1 FROM event_attendees a WHERE a.event_id = e.id AND a.user_id = $1) AS is_attendee,
       ${canSeeMedia('e', '$1')} AS media_ok
     FROM events e JOIN users u ON u.id = e.owner_id AND u.active
     WHERE e.id = $2 AND ${canSee('e', '$1')}`,
    [viewerId, eventId]
  );
  if (!rows[0]) fail(404, 'not found');
  return rows[0];
}

// Like visibleEvent, plus 403 when the viewer sees the details but not the photos/comments.
export async function mediaEvent(viewerId, eventId) {
  const e = await visibleEvent(viewerId, eventId);
  if (!e.media_ok) fail(403, 'RSVP going to see photos and comments');
  return e;
}

// Owner + attendees with one of `rsvps`: the only people ever pushed about an event.
// Default excludes 'declined' (they no longer see details); comment pushes pass ['going'].
export async function eventParticipants(eventId, rsvps = ['pending', 'maybe', 'going'], db = pool) {
  const { rows } = await db.query(
    `SELECT owner_id AS user_id FROM events WHERE id = $1
     UNION SELECT user_id FROM event_attendees WHERE event_id = $1 AND rsvp = ANY($2)`,
    [eventId, rsvps]
  );
  return rows.map((r) => r.user_id);
}
