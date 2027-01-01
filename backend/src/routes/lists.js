import { Router } from 'express';
import { pool, query, tx } from '../db.js';
import { notify } from '../push.js';
import * as v from '../validate.js';
import { fail, has } from '../validate.js';

export const routes = Router();

// $1 = viewer. my_status is 'owner', 'accepted', 'pending' or null (not in it).
const LIST_SQL = `SELECT l.id, l.name, l.emoji, l.owner_id, l.secret,
    coalesce((SELECT json_agg(lm.user_id ORDER BY lm.user_id) FROM list_members lm
      WHERE lm.list_id = l.id AND lm.status = 'accepted'), '[]') AS member_ids,
    coalesce((SELECT json_agg(lm.user_id ORDER BY lm.user_id) FROM list_members lm
      WHERE lm.list_id = l.id AND lm.status = 'pending'), '[]') AS pending_ids,
    CASE WHEN l.owner_id = $1 THEN 'owner'
      ELSE (SELECT lm.status FROM list_members lm WHERE lm.list_id = l.id AND lm.user_id = $1) END AS my_status
  FROM lists l`;
// Viewer may see list l: they own it, or it is shared (not secret) and they are accepted or invited.
const CAN_SEE_LIST = `(l.owner_id = $1 OR (NOT l.secret AND EXISTS (
    SELECT 1 FROM list_members lm WHERE lm.list_id = l.id AND lm.user_id = $1)))`;

// A pending invitee sees who is in the group, but not who else is invited.
const shape = (l) => (l.my_status === 'pending' ? { ...l, pending_ids: [] } : l);

// The list, or 404 when the viewer may not see it (secret groups stay invisible to members).
async function getList(db, viewerId, id) {
  const { rows } = await db.query(`${LIST_SQL} WHERE l.id = $2 AND ${CAN_SEE_LIST}`, [viewerId, id]);
  if (!rows[0]) fail(404, 'not found');
  return shape(rows[0]);
}

async function ownedList(db, viewerId, id) {
  const list = await getList(db, viewerId, id);
  if (list.owner_id !== viewerId) fail(403, 'only the owner can do that');
  return list;
}

// Replaces the member set (accepted + pending; the owner is implicit, never stored).
// New people are invited (pending) in shared groups, added directly in secret ones. Returns new ids.
async function setMembers(db, list, memberIds, secret) {
  const ids = memberIds.filter((id) => id !== list.owner_id);
  // Someone deactivated since they were added may stay; they just can't be newly added.
  const { rows } = await db.query(
    `SELECT id FROM users WHERE id = ANY($1)
       AND (active OR id IN (SELECT user_id FROM list_members WHERE list_id = $2))`,
    [ids, list.id]
  );
  if (rows.length !== ids.length) fail(400, 'member_ids contains an unknown user');
  await db.query('DELETE FROM list_members WHERE list_id = $1 AND NOT (user_id = ANY($2::int[]))', [list.id, ids]);
  const added = await db.query(
    `INSERT INTO list_members (list_id, user_id, status) SELECT $1, unnest($2::int[]), $3
     ON CONFLICT DO NOTHING RETURNING user_id`,
    [list.id, ids, secret ? 'accepted' : 'pending']
  );
  return added.rows.map((r) => r.user_id);
}

// Secret groups never push.
function inviteNotify(owner, list, userIds) {
  if (list.secret) return;
  notify(userIds, 'Group invite', `${owner.display_name} invited you to ${list.name}`, { list_id: String(list.id) });
}

routes.get('/lists', async (req, res) => {
  const { rows } = await query(
    `SELECT * FROM (${LIST_SQL} WHERE ${CAN_SEE_LIST}) x
     ORDER BY (my_status = 'pending') DESC, (my_status = 'owner') DESC, name, id`,
    [req.user.id]
  );
  res.json(rows.map(shape));
});

routes.post('/lists', async (req, res) => {
  const b = req.body;
  const name = v.text(b.name, 'name', { max: 50 });
  const emoji = has(b, 'emoji') ? v.text(b.emoji, 'emoji', { max: 16, nullable: true }) : null;
  const secret = has(b, 'secret') ? v.bool(b.secret, 'secret') : false;
  const memberIds = v.ids(b.member_ids, 'member_ids');
  const { list, added } = await tx(async (db) => {
    const { rows } = await db.query(
      'INSERT INTO lists (owner_id, name, emoji, secret) VALUES ($1, $2, $3, $4) RETURNING id, owner_id',
      [req.user.id, name, emoji, secret]
    );
    const added = await setMembers(db, rows[0], memberIds, secret);
    return { list: await getList(db, req.user.id, rows[0].id), added };
  });
  inviteNotify(req.user, list, added);
  res.json(list);
});

routes.patch('/lists/:id', async (req, res) => {
  const id = v.idParam(req.params.id);
  const b = req.body;
  const set = {};
  if (has(b, 'name')) set.name = v.text(b.name, 'name', { max: 50 });
  if (has(b, 'emoji')) set.emoji = v.text(b.emoji, 'emoji', { max: 16, nullable: true });
  if (has(b, 'secret')) set.secret = v.bool(b.secret, 'secret');
  const memberIds = has(b, 'member_ids') ? v.ids(b.member_ids, 'member_ids') : undefined;
  const { list, invited } = await tx(async (db) => {
    const before = await ownedList(db, req.user.id, id);
    const secret = set.secret ?? before.secret;
    const madeShared = before.secret && !secret;
    const cols = Object.keys(set);
    if (cols.length) {
      await db.query(`UPDATE lists SET ${cols.map((c, i) => `${c} = $${i + 2}`).join(', ')} WHERE id = $1`, [
        id, ...Object.values(set),
      ]);
    }
    // secret -> shared: everyone must (re)accept. shared -> secret: open invites are dropped.
    if (madeShared) await db.query("UPDATE list_members SET status = 'pending' WHERE list_id = $1", [id]);
    if (!before.secret && secret) await db.query("DELETE FROM list_members WHERE list_id = $1 AND status = 'pending'", [id]);
    const added = memberIds ? await setMembers(db, before, memberIds, secret) : [];
    const list = await getList(db, req.user.id, id);
    return { list, invited: madeShared ? list.pending_ids : added };
  });
  inviteNotify(req.user, list, invited);
  res.json(list);
});

routes.delete('/lists/:id', async (req, res) => {
  const id = v.idParam(req.params.id);
  await ownedList(pool, req.user.id, id);
  await query('DELETE FROM lists WHERE id = $1', [id]);
  res.json({ ok: true });
});

// Acts on the viewer's own membership row with `status` in a shared group; 404 when there is none.
async function ownRow(sql, status, listId, userId) {
  const { rows } = await query(
    `${sql} WHERE list_id = $1 AND user_id = $2 AND status = $3
       AND list_id IN (SELECT id FROM lists WHERE NOT secret) RETURNING list_id`,
    [listId, userId, status]
  );
  if (!rows[0]) fail(404, 'not found');
}

routes.post('/lists/:id/accept', async (req, res) => {
  const id = v.idParam(req.params.id);
  await ownRow("UPDATE list_members SET status = 'accepted'", 'pending', id, req.user.id);
  const list = await getList(pool, req.user.id, id);
  notify([list.owner_id], list.name, `${req.user.display_name} joined ${list.name}`, { list_id: String(id) });
  res.json(list);
});

routes.post('/lists/:id/decline', async (req, res) => {
  const id = v.idParam(req.params.id);
  await ownRow('DELETE FROM list_members', 'pending', id, req.user.id);
  res.json({ ok: true });
});

routes.post('/lists/:id/leave', async (req, res) => {
  const id = v.idParam(req.params.id);
  const { rows } = await query('SELECT owner_id FROM lists WHERE id = $1', [id]);
  if (rows[0]?.owner_id === req.user.id) fail(400, 'the owner cannot leave their own group; delete it instead');
  await ownRow('DELETE FROM list_members', 'accepted', id, req.user.id);
  res.json({ ok: true });
});
