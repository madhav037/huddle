// Bets: two sides and a dare for the losers, on a challenge or on anything. Public to the crew unless
// secret; a secret bet is a 404 for everyone not in it, the admin included.
import { Router } from 'express';
import { pool, tx } from '../db.js';
import { notify } from '../push.js';
import { isFrozen } from './challenges.js';
import { appTz, dayIn } from './media.js';
import * as v from '../validate.js';
import { fail, has } from '../validate.js';

export const routes = Router();

/** SQL: may viewer v see bet b? Every read of a bet goes through this. */
export function betVisible(b, v) {
  return `(NOT ${b}.secret OR EXISTS (SELECT 1 FROM bet_people bp WHERE bp.bet_id = ${b}.id AND bp.user_id = ${v}))`;
}

// ---- reading ----

// People the admin deactivated stay listed, but their answers and pending invites no longer count.
const ACTIVE = '(SELECT u.active FROM users u WHERE u.id = p.user_id)';
const people = (where) => `coalesce((SELECT json_agg(p.user_id ORDER BY p.user_id) FROM bet_people p
      WHERE p.bet_id = b.id AND ${where}), '[]')`;
// Anyone may answer for their side; the latest answer counts.
const answer = (role) => `(SELECT p.answer FROM bet_people p WHERE p.bet_id = b.id AND p.role = '${role}'
      AND p.answer IS NOT NULL AND ${ACTIVE} ORDER BY p.answered_at DESC LIMIT 1)`;
// Check-ins per person, so a team of 2 can take on a team of 4. Someone who left the challenge has none.
const average = (role) => `(SELECT count(k.day)::float8 / nullif(count(DISTINCT p.user_id), 0) FROM bet_people p
      LEFT JOIN challenge_checkins k ON k.challenge_id = c.id AND k.user_id = p.user_id AND k.day BETWEEN c.start_day AND c.end_day
      WHERE p.bet_id = b.id AND p.role = '${role}' AND ${ACTIVE})`;

const SQL = `SELECT b.id, b.creator_id, b.challenge_id,
    CASE WHEN b.status IN ('waiting', 'live') THEN coalesce(c.title, b.challenge_title) ELSE b.challenge_title END AS challenge_title,
    b.title, b.emoji, b.dare, b.deadline, b.decider, (${people(`p.role = 'judge' AND (b.status <> 'disputed' OR ${ACTIVE})`)} ->> 0)::int AS judge_id, b.secret, b.status,
    ${people("p.role = 'a'")} AS side_a, ${people("p.role = 'b'")} AS side_b,
    ${people(`p.status = 'pending' AND ${ACTIVE}`)} AS pending_ids,
    json_build_object('a', ${answer('a')}, 'b', ${answer('b')}) AS answers,
    ${answer('judge')} AS judge_answer, b.judge_since, b.winner,
    CASE WHEN b.status = 'live' AND b.decider = 'auto' THEN ${average('a')} ELSE b.score_a::float8 END AS score_a,
    CASE WHEN b.status = 'live' AND b.decider = 'auto' THEN ${average('b')} ELSE b.score_b::float8 END AS score_b,
    coalesce((SELECT json_agg(json_build_object('id', f.id, 'user_id', f.user_id, 'url', f.url, 'thumb_url', f.thumb_url,
        'kind', f.kind, 'caption', f.caption, 'status', f.status, 'note', f.note, 'created_at', f.created_at) ORDER BY f.id)
      FROM bet_proofs f WHERE f.bet_id = b.id), '[]') AS proofs,
    ${people('p.let_off')} AS let_off_ids, b.decided_at, b.done_at, b.created_at
  FROM bets b LEFT JOIN challenges c ON c.id = b.challenge_id`;

/** Bets the viewer may see, newest first. In whereSql, $1 is the viewer and params start at $2. */
export async function loadBets(db, viewerId, whereSql, params = []) {
  const { rows } = await db.query(
    `${SQL} WHERE ${betVisible('b', '$1')} AND ${whereSql} ORDER BY b.created_at DESC, b.id DESC`, [viewerId, ...params]
  );
  return rows;
}

async function loadBet(db, viewerId, id) {
  const [bet] = await loadBets(db, viewerId, 'b.id = $2', [id]);
  if (!bet) fail(404, 'not found');
  return bet;
}

// Is it my turn: an invite or a question to answer, a proof to post or to review?
function needsMe(b, me) {
  const side = b.side_a.includes(me) ? 'a' : b.side_b.includes(me) ? 'b' : null;
  const judging = b.judge_id === me;
  switch (b.status) {
    case 'waiting': return b.pending_ids.includes(me);
    case 'deciding':
    case 'disputed': return judging ? !b.judge_answer : b.decider === 'agree' && side !== null && !b.answers[side];
    case 'owed':
      return side !== null && side !== b.winner
        ? !b.proofs.some((p) => p.user_id === me && p.status !== 'rejected')
        : (side !== null || judging) && b.proofs.some((p) => p.status === 'pending');
    default: return false;
  }
}

routes.get('/bets', async (req, res) => {
  const challengeId = req.query.challenge_id === undefined ? null : v.int(Number(req.query.challenge_id), 'challenge_id', { min: 1 });
  const bets = await loadBets(pool, req.user.id, '($2::int IS NULL OR b.challenge_id = $2)', [challengeId]);
  res.json(bets.sort((x, y) => needsMe(y, req.user.id) - needsMe(x, req.user.id)));
});

routes.get('/bets/:id', async (req, res) => {
  res.json(await loadBet(pool, req.user.id, v.idParam(req.params.id)));
});

// ---- changing ----
// Every change locks the bet row first, so two people (or the scheduler) can't both settle it.
// Pushes are [userIds, text] pairs, collected under the lock and sent only after the commit.

const send = (id, pushes) => pushes.forEach(([ids, text]) => notify(ids, 'Bet', text, { bet_id: String(id) }));

async function crewOf(db, id) {
  const { rows } = await db.query(
    `SELECT p.*, u.active, u.display_name FROM bet_people p JOIN users u ON u.id = p.user_id WHERE p.bet_id = $1 ORDER BY p.user_id`, [id]
  );
  return rows;
}
const idsOf = (crew) => crew.map((p) => p.user_id);

async function callOff(db, b, crew) {
  await db.query("UPDATE bets SET status = 'off' WHERE id = $1", [b.id]);
  return [[idsOf(crew), `The bet '${b.title}' is off`]];
}

async function decide(db, b, crew, winner, now) {
  // From here on the bet keeps its own copy of the scores and the challenge's title.
  await db.query(
    `UPDATE bets SET status = $2, winner = $3, score_a = $4, score_b = $5, challenge_title = $6, decided_at = $7 WHERE id = $1`,
    [b.id, winner === 'even' ? 'even' : 'owed', winner, b.score_a, b.score_b, b.challenge_title, now]
  );
  if (winner === 'even') return [[idsOf(crew), `Even: nobody owes a dare for '${b.title}'`]];
  const on = (role) => crew.filter((p) => p.role === role && p.active);
  const losers = on(winner === 'a' ? 'b' : 'a');
  const names = losers.map((p) => p.display_name).join(' & ');
  return [
    [idsOf(on(winner)), `You won! ${names} ${losers.length === 1 ? 'owes' : 'owe'} you: ${b.dare}`],
    [idsOf(losers), `You lost. Dare: ${b.dare} — post your proof`],
  ];
}

const OPEN = ['waiting', 'live', 'deciding', 'disputed', 'owed'];

/** Moves a bet on to its next status if it is time. Returns the pushes to send. */
async function advance(db, id, now) {
  // Read only after the lock is ours, so nothing below is stale.
  await db.query('SELECT 1 FROM bets WHERE id = $1 FOR UPDATE', [id]);
  const b = (await db.query(`${SQL} WHERE b.id = $1`, [id])).rows[0];
  if (!b || !OPEN.includes(b.status)) return [];
  const crew = await crewOf(db, id);
  if (!['a', 'b'].every((role) => crew.some((p) => p.role === role && p.active))) return callOff(db, b, crew);

  if (b.status === 'waiting' || b.status === 'live') {
    const today = dayIn(appTz(), now);
    const c = (await db.query('SELECT end_day FROM challenges WHERE id = $1', [b.challenge_id])).rows[0];
    if (b.decider === 'auto' && !c) return callOff(db, b, crew);
    const over = c ? today > c.end_day : b.deadline <= now;
    if (b.status === 'waiting') {
      if (over) return callOff(db, b, crew);
      if (b.pending_ids.length) return [];
      // Someone deactivated before answering never agreed, so they are not in it.
      await db.query("DELETE FROM bet_people WHERE bet_id = $1 AND status = 'pending'", [id]);
      await db.query("UPDATE bets SET status = 'live' WHERE id = $1", [id]);
      return [[idsOf(crew), `Bet on! ${b.title}`]];
    }
    if (c) {
      if (!isFrozen(c, today)) return [];
      return decide(db, b, crew, b.score_a === b.score_b ? 'even' : b.score_a > b.score_b ? 'a' : 'b', now);
    }
    if (!over) return [];
    await db.query("UPDATE bets SET status = 'deciding' WHERE id = $1", [id]);
    const asked = crew.filter((p) => (p.role === 'judge') === (b.decider === 'judge'));
    return [[idsOf(asked), `Time's up: who won '${b.title}'?`]];
  }

  if (b.status === 'deciding' || b.status === 'disputed') {
    if (b.judge_answer) return decide(db, b, crew, b.judge_answer, now);
    const { a: sayA, b: sayB } = b.answers;
    if (b.decider !== 'agree' || !sayA || !sayB) return [];
    if (sayA === sayB) return decide(db, b, crew, sayA, now);
    if (b.status === 'disputed') return [];
    await db.query("UPDATE bets SET status = 'disputed' WHERE id = $1", [id]);
    return [[idsOf(crew), `You don't agree on '${b.title}'. Ask a judge?`]];
  }
  return [];
}

/** Scheduler step: moves every open bet on whose time has come. */
export async function settleBets(now = new Date()) {
  // shortcut: one small transaction per open bet per pass; pick out only the due ones if there are ever hundreds.
  const { rows } = await pool.query('SELECT id FROM bets WHERE status = ANY($1) ORDER BY id', [OPEN]);
  for (const { id } of rows) send(id, await tx((db) => advance(db, id, now)));
}

/** Runs fn(db, bet, me) for someone who is in the bet, with the bet locked, then moves the bet on. */
async function act(req, fn) {
  const id = v.idParam(req.params.id);
  const pushes = await tx(async (db) => {
    const b = (await db.query('SELECT * FROM bets WHERE id = $1 FOR UPDATE', [id])).rows[0];
    // Read after the lock, so a role that just changed is seen.
    const me = b && (await crewOf(db, id)).find((p) => p.user_id === req.user.id);
    if (!me) fail(404, 'not found');
    const now = new Date();
    const own = (await fn(db, b, me, now)) ?? [];
    return [...own, ...(await advance(db, id, now))];
  });
  send(id, pushes);
  return id;
}

const INVITE = { a: 'wants you on their side', b: 'wants to bet you', judge: 'wants you to judge' };

routes.post('/bets', async (req, res) => {
  const b = req.body;
  const me = req.user.id;
  const title = v.text(b.title, 'title', { max: 60 });
  const emoji = has(b, 'emoji') ? v.text(b.emoji, 'emoji', { max: 16, nullable: true }) : null;
  const dare = v.text(b.dare, 'dare', { max: 200 });
  const secret = has(b, 'secret') ? v.bool(b.secret, 'secret') : false;
  const sideA = [...new Set([me, ...v.ids(b.side_a ?? [], 'side_a')])];
  const sideB = v.ids(b.side_b, 'side_b');
  if (sideB.length === 0) fail(400, 'side_b needs at least one person');
  if (sideB.some((id) => sideA.includes(id))) fail(400, 'someone is on both sides');

  const challengeId = has(b, 'challenge_id') ? v.int(b.challenge_id, 'challenge_id', { min: 1, nullable: true }) : null;
  let decider = 'auto';
  let deadline = null;
  let judgeId = null;
  if (!challengeId) {
    deadline = v.iso(b.deadline, 'deadline');
    if (deadline <= new Date()) fail(400, 'deadline must be in the future');
    decider = has(b, 'decider') ? v.oneOf(b.decider, 'decider', ['agree', 'judge']) : 'agree';
    if (decider === 'judge') {
      judgeId = v.int(b.judge_id, 'judge_id', { min: 1 });
      if ([...sideA, ...sideB].includes(judgeId)) fail(400, 'the judge cannot be on a side');
    }
  }
  const roles = [...sideA.map((id) => [id, 'a']), ...sideB.map((id) => [id, 'b']), ...(judgeId ? [[judgeId, 'judge']] : [])];
  const ids = roles.map(([id]) => id);

  const id = await tx(async (db) => {
    let challengeTitle = null;
    if (challengeId) {
      // Locked so it can't be deleted or moved while the bet is being made.
      const c = (await db.query('SELECT title, owner_id, end_day FROM challenges WHERE id = $1 FOR SHARE', [challengeId])).rows[0];
      const members = await db.query("SELECT user_id FROM challenge_members WHERE challenge_id = $1 AND status = 'accepted'", [challengeId]);
      const isIn = new Set([c?.owner_id, ...members.rows.map((m) => m.user_id)]);
      if (!c || !isIn.has(me)) fail(404, 'not found');
      if (!ids.every((x) => isIn.has(x))) fail(400, 'everyone in the bet must be in the challenge');
      if (dayIn(appTz(), new Date()) >= c.end_day) fail(400, 'the challenge is on its last day: too late to bet on it');
      challengeTitle = c.title;
    }
    const known = await db.query('SELECT id FROM users WHERE id = ANY($1) AND active', [ids]);
    if (known.rows.length !== ids.length) fail(400, 'the bet contains an unknown user');
    const { rows } = await db.query(
      `INSERT INTO bets (creator_id, challenge_id, challenge_title, title, emoji, dare, deadline, decider, judge_since, secret)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10) RETURNING id`,
      [me, challengeId, challengeTitle, title, emoji, dare, deadline, decider, judgeId ? new Date() : null, secret]
    );
    await db.query(
      `INSERT INTO bet_people (bet_id, user_id, role, status)
       SELECT $1, x.id, x.role, CASE WHEN x.id = $4 THEN 'accepted' ELSE 'pending' END
       FROM unnest($2::int[], $3::text[]) AS x(id, role)`,
      [rows[0].id, ids, roles.map(([, role]) => role), me]
    );
    return rows[0].id;
  });
  send(id, roles.filter(([x]) => x !== me).map(([x, role]) => [[x], `${req.user.display_name} ${INVITE[role]}: ${title}. Dare: ${dare}`]));
  res.json(await loadBet(pool, me, id));
});

routes.post('/bets/:id/accept', async (req, res) => {
  const id = await act(req, async (db, b, me) => {
    if (b.status !== 'waiting') fail(409, 'this bet is no longer waiting for answers');
    if (me.status !== 'pending') fail(409, 'you already accepted');
    await db.query("UPDATE bet_people SET status = 'accepted' WHERE bet_id = $1 AND user_id = $2", [b.id, me.user_id]);
  });
  res.json(await loadBet(pool, req.user.id, id));
});

routes.post('/bets/:id/decline', async (req, res) => {
  await act(req, async (db, b, me) => {
    // A judge asked in a dispute never agreed to it, so they can still say no.
    if (b.status === 'disputed' && me.role === 'judge') {
      await db.query('DELETE FROM bet_people WHERE bet_id = $1 AND user_id = $2', [b.id, me.user_id]);
      await db.query('UPDATE bets SET judge_since = NULL WHERE id = $1', [b.id]);
      return [[idsOf(await crewOf(db, b.id)), `${me.display_name} can't judge '${b.title}'. Ask someone else?`]];
    }
    if (b.status !== 'waiting') fail(409, 'this bet has already started');
    if (me.user_id === b.creator_id) fail(409, 'this is your bet: cancel it instead');
    return callOff(db, b, await crewOf(db, b.id));
  });
  res.json({ ok: true });
});

routes.post('/bets/:id/answer', async (req, res) => {
  const winner = v.oneOf(req.body.winner, 'winner', ['a', 'b', 'even']);
  const id = await act(req, async (db, b, me) => {
    if (me.role !== 'judge' && b.decider !== 'agree') fail(403, b.decider === 'judge' ? 'only the judge decides this bet' : 'the check-ins decide this bet');
    if (!['deciding', 'disputed'].includes(b.status)) fail(409, 'this bet is not asking who won');
    // clock_timestamp: written under the lock, so the latest answer really is the last one in.
    await db.query('UPDATE bet_people SET answer = $3, answered_at = clock_timestamp() WHERE bet_id = $1 AND user_id = $2', [
      b.id, me.user_id, winner,
    ]);
  });
  res.json(await loadBet(pool, req.user.id, id));
});

const PATIENCE_MS = 3 * 864e5;

// Ask a (new) judge: when the sides disagree, or when whoever was asked stays silent for 3 days.
routes.post('/bets/:id/judge', async (req, res) => {
  const judgeId = v.int(req.body.user_id, 'user_id', { min: 1 });
  const id = await act(req, async (db, b, me, now) => {
    if (!['deciding', 'disputed'].includes(b.status)) fail(409, 'this bet does not need a judge now');
    const crew = await crewOf(db, b.id);
    const judge = crew.find((p) => p.role === 'judge' && p.active);
    // A judge named before the deadline is only asked at the deadline.
    const askedAt = Math.max(b.deadline, b.judge_since ?? 0);
    if (!(b.status === 'disputed' && !judge) && now - askedAt < PATIENCE_MS) {
      fail(409, 'give them 3 days to answer first');
    }
    if (crew.some((p) => p.role !== 'judge' && p.user_id === judgeId)) fail(400, 'the judge cannot be on a side');
    const known = await db.query('SELECT 1 FROM users WHERE id = $1 AND active', [judgeId]);
    if (!known.rows[0]) fail(400, 'unknown user');
    await db.query("DELETE FROM bet_people WHERE bet_id = $1 AND role = 'judge'", [b.id]);
    await db.query("INSERT INTO bet_people (bet_id, user_id, role, status) VALUES ($1, $2, 'judge', 'accepted')", [b.id, judgeId]);
    await db.query("UPDATE bets SET status = 'disputed', judge_since = $2 WHERE id = $1", [b.id, now]);
    return [[[judgeId], `${me.display_name} asks you to judge: who won '${b.title}'?`]];
  });
  res.json(await loadBet(pool, req.user.id, id));
});

// The creator can cancel while it waits; the admin can remove any bet they can see.
routes.delete('/bets/:id', async (req, res) => {
  const id = v.idParam(req.params.id);
  const pushes = await tx(async (db) => {
    const { rows } = await db.query(`SELECT * FROM bets b WHERE id = $2 AND ${betVisible('b', '$1')} FOR UPDATE`, [req.user.id, id]);
    const b = rows[0];
    if (!b) fail(404, 'not found');
    if (!req.user.is_admin && !(b.creator_id === req.user.id && b.status === 'waiting')) {
      fail(403, 'only the creator can cancel a bet, and only before it starts');
    }
    const others = (await crewOf(db, id)).filter((p) => p.user_id !== req.user.id);
    await db.query('DELETE FROM bets WHERE id = $1', [id]);
    return ['even', 'done', 'off'].includes(b.status) ? [] : [[idsOf(others), `The bet '${b.title}' is off`]];
  });
  send(id, pushes);
  res.json({ ok: true });
});
