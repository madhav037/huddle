import crypto from 'node:crypto';
import { Router } from 'express';
import { pool, query } from '../db.js';
import { canSee, mediaVisible, loadEvents, mediaEvent, MEDIA_COLS } from '../privacy.js';
import { betVisible, loadBets } from './bets.js';
import * as v from '../validate.js';
import { fail, has } from '../validate.js';

export const routes = Router();

// Cloudinary signed upload: SHA-1 of the alphabetically sorted params followed by the API secret.
export function cloudinarySignature(params, secret) {
  const toSign = Object.keys(params).sort().map((k) => `${k}=${params[k]}`).join('&');
  return crypto.createHash('sha1').update(toSign + secret).digest('hex');
}

routes.post('/media/sign', (req, res) => {
  const resourceType = v.oneOf(req.body.resource_type, 'resource_type', ['image', 'video']);
  const { CLOUDINARY_CLOUD_NAME: cloud, CLOUDINARY_API_KEY: apiKey, CLOUDINARY_API_SECRET: secret } = process.env;
  if (!cloud || !apiKey || !secret) fail(503, 'media uploads are not configured');
  const timestamp = Math.floor(Date.now() / 1000);
  const folder = 'huddle';
  res.json({
    cloud_name: cloud,
    api_key: apiKey,
    timestamp,
    signature: cloudinarySignature({ folder, timestamp }, secret),
    folder,
    upload_url: `https://api.cloudinary.com/v1_1/${cloud}/${resourceType}/upload`,
  });
});

routes.post('/media', async (req, res) => {
  const b = req.body;
  const day = v.day(b.day, 'day');
  const eventId = has(b, 'event_id') && b.event_id !== null ? v.int(b.event_id, 'event_id', { min: 1 }) : null;
  const kind = v.oneOf(b.kind, 'kind', ['photo', 'video']);
  const url = v.url(b.url, 'url');
  const thumbUrl = has(b, 'thumb_url') ? v.url(b.thumb_url, 'thumb_url', { nullable: true }) : null;
  const publicId = v.text(b.public_id, 'public_id', { max: 255 });
  const caption = has(b, 'caption') ? v.text(b.caption, 'caption', { max: 500, nullable: true }) : null;
  const width = has(b, 'width') ? v.int(b.width, 'width', { max: 100000, nullable: true }) : null;
  const height = has(b, 'height') ? v.int(b.height, 'height', { max: 100000, nullable: true }) : null;
  const duration = has(b, 'duration') ? v.num(b.duration, 'duration', { max: 3600, nullable: true }) : null;
  // You can only pin media to an event whose photos you may see.
  if (eventId) await mediaEvent(req.user.id, eventId);
  const { rows } = await query(
    `INSERT INTO media (user_id, day, event_id, kind, url, thumb_url, public_id, caption, width, height, duration)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11) RETURNING ${MEDIA_COLS.replaceAll('m.', '')}`,
    [req.user.id, day, eventId, kind, url, thumbUrl, publicId, caption, width, height, duration]
  );
  res.json(rows[0]);
});

routes.get('/media', async (req, res) => {
  const from = v.day(req.query.from, 'from');
  const to = v.day(req.query.to, 'to');
  const { rows } = await query(
    `SELECT ${MEDIA_COLS} FROM media m
     WHERE m.day BETWEEN $2 AND $3 AND ${mediaVisible('m', '$1')}
     ORDER BY m.created_at DESC, m.id DESC`,
    [req.user.id, from, to]
  );
  res.json(rows);
});

routes.get('/events/:id/media', async (req, res) => {
  const id = v.idParam(req.params.id);
  await mediaEvent(req.user.id, id);
  const { rows } = await query(
    `SELECT ${MEDIA_COLS} FROM media m WHERE m.event_id = $1 ORDER BY m.created_at DESC, m.id DESC`,
    [id]
  );
  res.json(rows);
});

routes.delete('/media/:id', async (req, res) => {
  const id = v.idParam(req.params.id);
  const { rows } = await query('SELECT user_id FROM media WHERE id = $1', [id]);
  if (!rows[0]) fail(404, 'not found');
  if (rows[0].user_id !== req.user.id) fail(403, 'only the uploader can delete this');
  await query('DELETE FROM media WHERE id = $1', [id]);
  res.json({ ok: true });
});

// ---- memory lane ----

// The group's calendar timezone: 'today' and event -> day mapping use it, not UTC.
export const appTz = () => process.env.APP_TZ || 'Asia/Kolkata';
// 'YYYY-MM-DD' of a Date in timezone tz (en-CA formats dates that way). Throws on an unknown tz.
export const dayIn = (tz, d) => new Intl.DateTimeFormat('en-CA', { timeZone: tz }).format(d);

// Past days (strictly before $2) with visible media, visible plans/trips or visible done bets; $1 is the viewer, $3 the timezone.
// A repeating plan/trip counts on its first occurrence's day only (series are not expanded here).
const DAYS_CTE = `WITH d AS (
    SELECT m.day FROM media m WHERE m.day < $2::date AND ${mediaVisible('m', '$1')}
    UNION
    SELECT (e.starts_at AT TIME ZONE $3)::date FROM events e JOIN users u ON u.id = e.owner_id AND u.active
    WHERE e.kind IN ('plan', 'trip') AND (e.starts_at AT TIME ZONE $3)::date < $2::date AND ${canSee('e', '$1')}
    UNION
    SELECT (b.done_at AT TIME ZONE $3)::date FROM bets b
    WHERE b.status = 'done' AND (b.done_at AT TIME ZONE $3)::date < $2::date AND ${betVisible('b', '$1')}
  )`;

routes.get('/memories', async (req, res) => {
  const tz = appTz();
  const today = dayIn(tz, new Date());
  const before = req.query.before === undefined ? today : v.day(req.query.before, 'before');
  const limit = req.query.limit === undefined ? 20 : Number(req.query.limit);
  v.int(limit, 'limit', { min: 1, max: 100 });
  const cutoff = before < today ? before : today;

  const timeline = (
    await query(`${DAYS_CTE} SELECT day FROM d ORDER BY day DESC LIMIT $4`, [req.user.id, cutoff, tz, limit + 1])
  ).rows.map((r) => r.day);
  const nextBefore = timeline.length > limit ? timeline[limit - 1] : null;
  timeline.length = Math.min(timeline.length, limit);

  // Same month+day in earlier years, or same day-of-month in earlier months of this year.
  const onThisDay = (
    await query(
      `${DAYS_CTE} SELECT day FROM d
       WHERE date_part('day', day) = date_part('day', $2::date)
         AND (date_part('month', day) = date_part('month', $2::date)
              OR date_part('year', day) = date_part('year', $2::date))
       ORDER BY day DESC LIMIT 50`,
      [req.user.id, today, tz]
    )
  ).rows.map((r) => r.day);

  const days = [...new Set([...timeline, ...onThisDay])];
  const byDay = new Map(days.map((d) => [d, { day: d, events: [], media: [], bets: [] }]));
  if (days.length) {
    const events = await loadEvents(
      req.user.id,
      `e.kind IN ('plan', 'trip') AND (e.starts_at AT TIME ZONE $3)::date = ANY($2::date[])`,
      [days, tz]
    );
    for (const e of events) if (!e.busy) byDay.get(dayIn(tz, e.starts_at))?.events.push(e);
    const media = await query(
      `SELECT ${MEDIA_COLS} FROM media m WHERE m.day = ANY($2::date[]) AND ${mediaVisible('m', '$1')}
       ORDER BY m.created_at DESC, m.id DESC`,
      [req.user.id, days]
    );
    for (const m of media.rows) byDay.get(m.day).media.push(m);
    const bets = await loadBets(pool, req.user.id, "b.status = 'done' AND (b.done_at AT TIME ZONE $3)::date = ANY($2::date[])", [days, tz]);
    for (const b of bets) byDay.get(dayIn(tz, b.done_at)).bets.push(b);
  }
  res.json({
    on_this_day: onThisDay.map((d) => byDay.get(d)),
    timeline: timeline.map((d) => byDay.get(d)),
    next_before: nextBefore,
  });
});

// ---- devices ----

routes.post('/devices', async (req, res) => {
  const token = v.text(req.body.token, 'token', { max: 4096 });
  const platform = v.oneOf(req.body.platform, 'platform', ['android', 'ios']);
  await query(
    `INSERT INTO devices (token, user_id, platform) VALUES ($1, $2, $3)
     ON CONFLICT (token) DO UPDATE SET user_id = EXCLUDED.user_id, platform = EXCLUDED.platform, updated_at = now()`,
    [token, req.user.id, platform]
  );
  res.json({ ok: true });
});

routes.delete('/devices', async (req, res) => {
  const token = v.text(req.body.token, 'token', { max: 4096 });
  await query('DELETE FROM devices WHERE token = $1 AND user_id = $2', [token, req.user.id]);
  res.json({ ok: true });
});
