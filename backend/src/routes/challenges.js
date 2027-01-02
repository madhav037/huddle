// Challenges: a goal (e.g. gym 5 days a week) between invited friends. Everything about one —
// title, check-ins, photos — is visible only to its owner and people who accepted the invite.
// It never touches events or groups, so secret events/groups cannot leak through it.
import { Router } from 'express';
import { pool, query, tx } from '../db.js';
import { isLink, resolvePlace } from '../places.js';
import { notify } from '../push.js';
import { appTz, dayIn } from './media.js';
import * as v from '../validate.js';
import { HttpError, fail, has } from '../validate.js';

export const routes = Router();

// $1 = viewer. my_status is 'owner', 'accepted', 'pending' or null (not involved).
const SQL = `SELECT c.id, c.owner_id, c.title, c.emoji, c.place, c.place_lat, c.place_lng, c.goal_per_week, c.start_day, c.end_day, c.reward, c.location_check,
    coalesce((SELECT json_agg(m.user_id ORDER BY m.user_id) FROM challenge_members m
      WHERE m.challenge_id = c.id AND m.status = 'accepted'), '[]') AS member_ids,
    coalesce((SELECT json_agg(m.user_id ORDER BY m.user_id) FROM challenge_members m
      WHERE m.challenge_id = c.id AND m.status = 'pending'), '[]') AS pending_ids,
    CASE WHEN c.owner_id = $1 THEN 'owner'
      ELSE (SELECT m.status FROM challenge_members m WHERE m.challenge_id = c.id AND m.user_id = $1) END AS my_status
  FROM challenges c`;
const INVOLVED = `(c.owner_id = $1 OR EXISTS (SELECT 1 FROM challenge_members m WHERE m.challenge_id = c.id AND m.user_id = $1))`;

// A pending invitee sees the challenge and who is in, but not who else is invited.
const shape = (c) => (c.my_status === 'pending' ? { ...c, pending_ids: [] } : c);

async function getChallenge(db, viewerId, id) {
  const { rows } = await db.query(`${SQL} WHERE c.id = $2 AND ${INVOLVED}`, [viewerId, id]);
  if (!rows[0]) fail(404, 'not found');
  return shape(rows[0]);
}

const isIn = (c) => c.my_status === 'owner' || c.my_status === 'accepted';

async function participantOf(db, viewerId, id) {
  const c = await getChallenge(db, viewerId, id);
  if (!isIn(c)) fail(403, 'accept the invite first');
  return c;
}

async function setMembers(db, c, memberIds) {
  const ids = memberIds.filter((id) => id !== c.owner_id);
  // Someone deactivated since they were added may stay; they just can't be newly added.
  const { rows } = await db.query(
    `SELECT id FROM users WHERE id = ANY($1)
       AND (active OR id IN (SELECT user_id FROM challenge_members WHERE challenge_id = $2))`,
    [ids, c.id]
  );
  if (rows.length !== ids.length) fail(400, 'member_ids contains an unknown user');
  await db.query('DELETE FROM challenge_members WHERE challenge_id = $1 AND NOT (user_id = ANY($2::int[]))', [c.id, ids]);
  await db.query('DELETE FROM challenge_spots WHERE challenge_id = $1 AND NOT (user_id = ANY($2::int[]))', [c.id, [...ids, c.owner_id]]);
  const added = await db.query(
    `INSERT INTO challenge_members (challenge_id, user_id) SELECT $1, unnest($2::int[])
     ON CONFLICT DO NOTHING RETURNING user_id`,
    [c.id, ids]
  );
  return added.rows.map((r) => r.user_id);
}

// ---- bets on a challenge: its dates, people and location rule can't change under them ----

const OPEN_BETS = "b.challenge_id = $1 AND b.status IN ('waiting', 'live')";

async function openBets(db, challengeId) {
  return (await db.query(`SELECT count(*)::int AS n FROM bets b WHERE ${OPEN_BETS}`, [challengeId])).rows[0].n;
}

const refuseIfBets = (n) => n > 0 && fail(409, `${n} ${n === 1 ? 'bet is' : 'bets are'} running on this challenge`);

// Waits for a bet being placed right now (it holds the row), so the check can't miss it.
const lock = (db, id) => db.query('SELECT 1 FROM challenges WHERE id = $1 FOR UPDATE', [id]);

function fields(b, partial) {
  const out = {};
  const want = (k) => !partial || has(b, k);
  if (want('title')) out.title = v.text(b.title, 'title', { max: 60 });
  if (want('emoji') && has(b, 'emoji')) out.emoji = v.text(b.emoji, 'emoji', { max: 16, nullable: true });
  if (want('place') && has(b, 'place')) out.place = v.text(b.place, 'place', { max: 80, nullable: true });
  if (want('reward') && has(b, 'reward')) out.reward = v.text(b.reward, 'reward', { max: 200, nullable: true });
  if (has(b, 'place_lat') || has(b, 'place_lng')) {
    out.place_lat = v.num(b.place_lat ?? null, 'place_lat', { min: -90, max: 90, nullable: true });
    out.place_lng = v.num(b.place_lng ?? null, 'place_lng', { min: -180, max: 180, nullable: true });
    if ((out.place_lat === null) !== (out.place_lng === null)) fail(400, 'place_lat and place_lng go together');
  }
  if (has(b, 'location_check')) out.location_check = v.bool(b.location_check, 'location_check');
  if (want('goal_per_week')) out.goal_per_week = v.int(b.goal_per_week, 'goal_per_week', { min: 1, max: 7 });
  if (want('start_day')) out.start_day = v.day(b.start_day, 'start_day');
  if (want('end_day')) out.end_day = v.day(b.end_day, 'end_day');
  return out;
}

// Older apps put the Maps link itself in `place`: turn it into a pin and a name.
async function pinFromLink(b) {
  if (typeof b.place !== 'string' || !isLink(b.place) || has(b, 'place_lat') || has(b, 'place_lng')) return b;
  try {
    const { name, lat, lng } = await resolvePlace(b.place);
    return { ...b, place: name ?? NO_NAME, place_lat: lat, place_lng: lng };
  } catch (err) {
    if (err instanceof HttpError) fail(400, err.message);
    throw err;
  }
}

const NO_NAME = 'Pinned place';
// The place's name for a sentence, or null. Older rows can hold a link, which is never shown as text.
const placeName = (c) => (c.place && c.place !== NO_NAME && !isLink(c.place) ? c.place : null);
const placeText = (c) => placeName(c) ?? 'the pinned place';
const isPinned = (c) => c.place_lat !== null;

routes.post('/places/resolve', async (req, res) => {
  res.json(await resolvePlace(v.text(req.body.link, 'link', { min: 0, max: 4000 })));
});

routes.get('/challenges', async (req, res) => {
  const { rows } = await query(
    `SELECT * FROM (${SQL} WHERE ${INVOLVED}) x
     ORDER BY (my_status = 'pending') DESC, end_day DESC, id DESC`,
    [req.user.id]
  );
  res.json(rows.map(shape));
});

// My own check-ins in a window, for the calendar. `unverified`: the challenge uses (or used) the
// location check, but this day didn't pass it.
routes.get('/challenges/days', async (req, res) => {
  const from = v.day(req.query.from, 'from');
  const to = v.day(req.query.to, 'to');
  const { rows } = await query(
    `SELECT k.challenge_id, c.title, c.emoji, k.day,
       NOT k.verified AND (c.location_check OR EXISTS (
         SELECT 1 FROM challenge_checkins x WHERE x.challenge_id = c.id AND x.verified)) AS unverified
     FROM challenge_checkins k JOIN challenges c ON c.id = k.challenge_id
     WHERE k.user_id = $1 AND k.day BETWEEN $2 AND $3
     ORDER BY k.day, k.challenge_id`,
    [req.user.id, from, to]
  );
  res.json(rows);
});

routes.post('/challenges', async (req, res) => {
  const f = fields(await pinFromLink(req.body), false);
  if (f.end_day < f.start_day) fail(400, 'end_day must not be before start_day');
  const memberIds = v.ids(req.body.member_ids ?? [], 'member_ids');
  const { c, added } = await tx(async (db) => {
    const cols = Object.keys(f);
    const { rows } = await db.query(
      `INSERT INTO challenges (owner_id, ${cols.join(', ')})
       VALUES ($1, ${cols.map((_, i) => `$${i + 2}`).join(', ')}) RETURNING id, owner_id`,
      [req.user.id, ...Object.values(f)]
    );
    const added = await setMembers(db, rows[0], memberIds);
    return { c: await getChallenge(db, req.user.id, rows[0].id), added };
  });
  notify(added, 'Challenge invite', `${req.user.display_name} invited you to ${c.title}`, { challenge_id: String(c.id) });
  res.json(c);
});

routes.patch('/challenges/:id', async (req, res) => {
  const id = v.idParam(req.params.id);
  // Read the link before taking any lock. A link that was already there is no change: older apps resend it.
  const current = await getChallenge(pool, req.user.id, id);
  if (current.owner_id !== req.user.id) fail(403, 'only the owner can do that');
  const f = fields(req.body.place === current.place ? req.body : await pinFromLink(req.body), true);
  const memberIds = has(req.body, 'member_ids') ? v.ids(req.body.member_ids, 'member_ids') : undefined;
  const { c, added, ruleChanged, pinChanged } = await tx(async (db) => {
    await lock(db, id);
    const before = await getChallenge(db, req.user.id, id);
    if (before.owner_id !== req.user.id) fail(403, 'only the owner can do that');
    const start = f.start_day ?? before.start_day;
    const end = f.end_day ?? before.end_day;
    if (end < start) fail(400, 'end_day must not be before start_day');
    const differs = (k) => has(f, k) && f[k] !== before[k];
    const ruleChanged = differs('location_check');
    const pinChanged = differs('place_lat') || differs('place_lng');
    if (start !== before.start_day || end !== before.end_day || ruleChanged || pinChanged) refuseIfBets(await openBets(db, id));
    if (memberIds) {
      const { rows } = await db.query(
        `SELECT count(DISTINCT b.id)::int AS n FROM bets b JOIN bet_people p ON p.bet_id = b.id
         JOIN challenge_members m ON m.challenge_id = b.challenge_id AND m.user_id = p.user_id
         WHERE ${OPEN_BETS} AND NOT (p.user_id = ANY($2::int[]))`,
        [id, memberIds]
      );
      refuseIfBets(rows[0].n);
    }
    const cols = Object.keys(f);
    if (cols.length) {
      await db.query(`UPDATE challenges SET ${cols.map((k, i) => `${k} = $${i + 2}`).join(', ')} WHERE id = $1`, [
        id, ...Object.values(f),
      ]);
    }
    const added = memberIds ? await setMembers(db, before, memberIds) : [];
    const c = await getChallenge(db, req.user.id, id);
    return { c, added, ruleChanged, pinChanged };
  });
  notify(added, 'Challenge invite', `${req.user.display_name} invited you to ${c.title}`, { challenge_id: String(id) });
  // The rule never changes quietly.
  const ownSpot = "Save your spot next time you're there.";
  if (ruleChanged) {
    notify(c.member_ids, c.title, c.location_check
      ? `${req.user.display_name} turned on the location check. ${isPinned(c) ? `Check in at ${placeText(c)}.` : ownSpot}`
      : `${req.user.display_name} turned off the location check.`, { challenge_id: String(id) });
  } else if (pinChanged) {
    notify(c.member_ids, c.title, isPinned(c)
      ? `${req.user.display_name} moved the check-in place${placeName(c) ? ` to ${placeName(c)}` : ''}`
      : `${req.user.display_name} removed the check-in place.${c.location_check ? ` ${ownSpot}` : ''}`, { challenge_id: String(id) });
  }
  res.json(c);
});

routes.delete('/challenges/:id', async (req, res) => {
  const id = v.idParam(req.params.id);
  await tx(async (db) => {
    await lock(db, id);
    const c = await getChallenge(db, req.user.id, id);
    if (c.owner_id !== req.user.id) fail(403, 'only the owner can do that');
    refuseIfBets(await openBets(db, id));
    await db.query('DELETE FROM challenges WHERE id = $1', [id]);
  });
  res.json({ ok: true });
});

routes.post('/challenges/:id/accept', async (req, res) => {
  const id = v.idParam(req.params.id);
  const { rows } = await query(
    "UPDATE challenge_members SET status = 'accepted' WHERE challenge_id = $1 AND user_id = $2 AND status = 'pending' RETURNING 1",
    [id, req.user.id]
  );
  if (!rows[0]) fail(404, 'not found');
  const c = await getChallenge(pool, req.user.id, id);
  notify([c.owner_id], c.title, `${req.user.display_name} joined ${c.title}`, { challenge_id: String(id) });
  res.json(c);
});

// Declining an invite and leaving are the same: drop my membership row (not the owner's).
for (const action of ['decline', 'leave']) {
  routes.post(`/challenges/:id/${action}`, async (req, res) => {
    const id = v.idParam(req.params.id);
    const { rows } = await query('SELECT owner_id FROM challenges WHERE id = $1', [id]);
    if (rows[0]?.owner_id === req.user.id) fail(400, 'the owner cannot leave their own challenge; delete it instead');
    const del = await query('DELETE FROM challenge_members WHERE challenge_id = $1 AND user_id = $2 RETURNING 1', [id, req.user.id]);
    if (!del.rows[0]) fail(404, 'not found');
    // Leaving takes your check-ins and photos along; they are no longer part of it.
    await query('DELETE FROM challenge_checkins WHERE challenge_id = $1 AND user_id = $2', [id, req.user.id]);
    await query('DELETE FROM challenge_photos WHERE challenge_id = $1 AND user_id = $2', [id, req.user.id]);
    await query('DELETE FROM challenge_spots WHERE challenge_id = $1 AND user_id = $2', [id, req.user.id]);
    res.json({ ok: true });
  });
}

// Detail: the challenge plus everyone's check-in days, photos and spots. A pending invitee gets none.
// Spots are shared so friends can tell a real gym from someone's sofa.
routes.get('/challenges/:id', async (req, res) => {
  const id = v.idParam(req.params.id);
  const c = await getChallenge(pool, req.user.id, id);
  if (!isIn(c)) return res.json({ ...c, checkins: [], photos: [], spots: [] });
  const [k, p, s] = await Promise.all([
    query(
      `SELECT user_id, day, minutes, verified FROM challenge_checkins
       WHERE challenge_id = $1 AND user_id IN (SELECT user_id FROM challenge_members WHERE challenge_id = $1 AND status = 'accepted'
         UNION SELECT $2)
       ORDER BY day, user_id`,
      [id, c.owner_id]
    ),
    query(
      `SELECT id, user_id, url, thumb_url, caption, created_at FROM challenge_photos
       WHERE challenge_id = $1 ORDER BY created_at DESC, id DESC`,
      [id]
    ),
    query('SELECT user_id, name, lat, lng, active_from FROM challenge_spots WHERE challenge_id = $1 ORDER BY user_id', [id]),
  ]);
  res.json({ ...c, checkins: k.rows, photos: p.rows, spots: s.rows });
});

// ---- location check ----

const SPOT_RADIUS_M = 100;
const MAX_BLUR_M = 100; // indoor GPS is often this vague; anything worse proves nothing

// The phone's position from the request body. The phone reports it, so this stops casual cheating,
// not someone running a modified app.
function position(b) {
  if (!has(b, 'lat') || !has(b, 'lng')) fail(400, 'this challenge checks your location: update ETP to check in');
  const p = {
    lat: v.num(b.lat, 'lat', { min: -90, max: 90 }),
    lng: v.num(b.lng, 'lng', { min: -180, max: 180 }),
    accuracy: v.num(b.accuracy, 'accuracy', { max: 1e7 }),
  };
  // Android and iOS 15+ say when a location comes from a mock app. Required, so it can't be left out.
  if (v.bool(b.mocked, 'mocked')) fail(400, 'turn off the fake location app first');
  if (p.accuracy > MAX_BLUR_M) {
    fail(400, 'your location is too vague: allow precise location, or move near a window and try again');
  }
  return p;
}

// Great-circle distance in metres.
export function metresBetween(a, b) {
  const rad = (d) => (d * Math.PI) / 180;
  const h = Math.sin(rad(b.lat - a.lat) / 2) ** 2
    + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(rad(b.lng - a.lng) / 2) ** 2;
  return 2 * 6371000 * Math.asin(Math.min(1, Math.sqrt(h)));
}

function checkNear(pos, place, name) {
  const away = metresBetween(pos, place);
  if (away > SPOT_RADIUS_M + pos.accuracy) {
    fail(400, `you're ${away < 1000 ? `${Math.round(away)} m` : `${(away / 1000).toFixed(1)} km`} from ${name}: check in when you get there`);
  }
}

async function checkAtSpot(challengeId, userId, today, pos) {
  const { rows } = await query(
    'SELECT name, lat, lng, active_from FROM challenge_spots WHERE challenge_id = $1 AND user_id = $2', [challengeId, userId]
  );
  const spot = rows[0];
  if (!spot) fail(400, 'save your spot first');
  if (spot.active_from > today) fail(400, 'you changed your spot today: it counts from tomorrow');
  checkNear(pos, spot, isLink(spot.name) ? 'your spot' : spot.name);
}

// Saves where I am now as my spot. The first one counts at once; a changed one from tomorrow. The
// others are told either way, so nobody's gym is quietly wherever they happen to be.
routes.post('/challenges/:id/spot', async (req, res) => {
  const id = v.idParam(req.params.id);
  const c = await participantOf(pool, req.user.id, id);
  if (!c.location_check) fail(400, 'this challenge has no location check');
  if (isPinned(c)) fail(400, 'this challenge has one place for everyone');
  const name = v.text(req.body.name, 'name', { max: 80 });
  const pos = position(req.body);
  const today = dayIn(appTz(), new Date());
  const { rows } = await query(
    `INSERT INTO challenge_spots (challenge_id, user_id, name, lat, lng, active_from) VALUES ($1, $2, $3, $4, $5, $6)
     ON CONFLICT (challenge_id, user_id) DO UPDATE
       SET name = EXCLUDED.name, lat = EXCLUDED.lat, lng = EXCLUDED.lng, active_from = $6::date + 1
     RETURNING user_id, name, lat, lng, active_from`,
    [id, req.user.id, name, pos.lat, pos.lng, today]
  );
  const [did, to] = rows[0].active_from > today ? ['changed', ' to '] : ['saved', ': '];
  notify([c.owner_id, ...c.member_ids].filter((u) => u !== req.user.id), c.title,
    `${req.user.display_name} ${did} their spot${isLink(name) ? '' : to + name}`, { challenge_id: String(id) });
  res.json(rows[0]);
});

// One day after the end to log late, then check-ins are final: bets are settled on them.
export function isFrozen(c, today) {
  return today > new Date(Date.parse(`${c.end_day}T00:00:00Z`) + 864e5).toISOString().slice(0, 10);
}
function notFrozen(c, today) {
  if (isFrozen(c, today)) fail(400, 'this challenge is finished: its check-ins are final');
}

// Check in for a day (default today in the group's timezone). Repeating a day just updates minutes.
routes.post('/challenges/:id/checkins', async (req, res) => {
  const id = v.idParam(req.params.id);
  const c = await participantOf(pool, req.user.id, id);
  const today = dayIn(appTz(), new Date());
  const day = has(req.body, 'day') ? v.day(req.body.day, 'day') : today;
  const minutes = has(req.body, 'minutes') ? v.int(req.body.minutes, 'minutes', { min: 1, max: 1440, nullable: true }) : null;
  notFrozen(c, today);
  if (day > today) fail(400, "you can't check in for a future day");
  if (day < c.start_day || day > c.end_day) fail(400, 'that day is outside the challenge');
  if (c.location_check) {
    if (day !== today) fail(400, 'with the location check you can only check in for today');
    const pos = position(req.body);
    if (isPinned(c)) checkNear(pos, { lat: c.place_lat, lng: c.place_lng }, placeText(c));
    else await checkAtSpot(id, req.user.id, today, pos);
  }
  const { rows } = await query(
    `INSERT INTO challenge_checkins (challenge_id, user_id, day, minutes, verified) VALUES ($1, $2, $3, $4, $5)
     ON CONFLICT (challenge_id, user_id, day) DO UPDATE SET minutes = coalesce(EXCLUDED.minutes, challenge_checkins.minutes),
       verified = challenge_checkins.verified OR EXCLUDED.verified
     RETURNING user_id, day, minutes, verified`,
    [id, req.user.id, day, minutes, c.location_check] // with the check on, getting here means it passed
  );
  res.json(rows[0]);
});

routes.delete('/challenges/:id/checkins/:day', async (req, res) => {
  const id = v.idParam(req.params.id);
  const day = v.day(req.params.day, 'day');
  notFrozen(await participantOf(pool, req.user.id, id), dayIn(appTz(), new Date()));
  await query('DELETE FROM challenge_checkins WHERE challenge_id = $1 AND user_id = $2 AND day = $3', [id, req.user.id, day]);
  res.json({ ok: true });
});

// Photos use the same Cloudinary upload as everything else (POST /media/sign); only the record lives here.
routes.post('/challenges/:id/photos', async (req, res) => {
  const id = v.idParam(req.params.id);
  const b = req.body;
  const url = v.url(b.url, 'url');
  const thumbUrl = has(b, 'thumb_url') ? v.url(b.thumb_url, 'thumb_url', { nullable: true }) : null;
  const publicId = v.text(b.public_id, 'public_id', { max: 255 });
  const caption = has(b, 'caption') ? v.text(b.caption, 'caption', { max: 500, nullable: true }) : null;
  await participantOf(pool, req.user.id, id);
  const { rows } = await query(
    `INSERT INTO challenge_photos (challenge_id, user_id, url, thumb_url, public_id, caption)
     VALUES ($1, $2, $3, $4, $5, $6) RETURNING id, user_id, url, thumb_url, caption, created_at`,
    [id, req.user.id, url, thumbUrl, publicId, caption]
  );
  res.json(rows[0]);
});

routes.delete('/challenges/:id/photos/:photoId', async (req, res) => {
  const id = v.idParam(req.params.id);
  const photoId = v.idParam(req.params.photoId);
  const c = await participantOf(pool, req.user.id, id);
  const { rows } = await query('SELECT user_id FROM challenge_photos WHERE id = $1 AND challenge_id = $2', [photoId, id]);
  if (!rows[0]) fail(404, 'not found');
  if (rows[0].user_id !== req.user.id && c.owner_id !== req.user.id) fail(403, 'only the uploader or owner can delete this');
  await query('DELETE FROM challenge_photos WHERE id = $1', [photoId]);
  res.json({ ok: true });
});
