import { Router } from 'express';
import { query, tx } from '../db.js';
import * as v from '../validate.js';
import { fail, has } from '../validate.js';

export const routes = Router();

const LIST_SQL = `SELECT l.id, l.name, l.emoji,
    coalesce((SELECT json_agg(lm.user_id ORDER BY lm.user_id) FROM list_members lm WHERE lm.list_id = l.id), '[]') AS member_ids
  FROM lists l`;

async function getList(db, ownerId, id) {
  const { rows } = await db.query(`${LIST_SQL} WHERE l.id = $1 AND l.owner_id = $2`, [id, ownerId]);
  if (!rows[0]) fail(404, 'not found');
  return rows[0];
}

async function setMembers(db, listId, memberIds) {
  const { rows } = await db.query('SELECT id FROM users WHERE id = ANY($1)', [memberIds]);
  if (rows.length !== memberIds.length) fail(400, 'member_ids contains an unknown user');
  await db.query('DELETE FROM list_members WHERE list_id = $1', [listId]);
  await db.query('INSERT INTO list_members (list_id, user_id) SELECT $1, unnest($2::int[])', [listId, memberIds]);
}

// Lists are private to their owner: anyone else gets 404.
routes.get('/lists', async (req, res) => {
  const { rows } = await query(`${LIST_SQL} WHERE l.owner_id = $1 ORDER BY l.name, l.id`, [req.user.id]);
  res.json(rows);
});

routes.post('/lists', async (req, res) => {
  const b = req.body;
  const name = v.text(b.name, 'name', { max: 50 });
  const emoji = has(b, 'emoji') ? v.text(b.emoji, 'emoji', { max: 16, nullable: true }) : null;
  const memberIds = v.ids(b.member_ids, 'member_ids');
  const list = await tx(async (db) => {
    const { rows } = await db.query('INSERT INTO lists (owner_id, name, emoji) VALUES ($1, $2, $3) RETURNING id', [
      req.user.id, name, emoji,
    ]);
    await setMembers(db, rows[0].id, memberIds);
    return getList(db, req.user.id, rows[0].id);
  });
  res.json(list);
});

routes.patch('/lists/:id', async (req, res) => {
  const id = v.idParam(req.params.id);
  const b = req.body;
  const name = has(b, 'name') ? v.text(b.name, 'name', { max: 50 }) : undefined;
  const emoji = has(b, 'emoji') ? v.text(b.emoji, 'emoji', { max: 16, nullable: true }) : undefined;
  const memberIds = has(b, 'member_ids') ? v.ids(b.member_ids, 'member_ids') : undefined;
  const list = await tx(async (db) => {
    await getList(db, req.user.id, id);
    if (name !== undefined) await db.query('UPDATE lists SET name = $1 WHERE id = $2', [name, id]);
    if (emoji !== undefined) await db.query('UPDATE lists SET emoji = $1 WHERE id = $2', [emoji, id]);
    if (memberIds) await setMembers(db, id, memberIds);
    return getList(db, req.user.id, id);
  });
  res.json(list);
});

routes.delete('/lists/:id', async (req, res) => {
  const id = v.idParam(req.params.id);
  const { rowCount } = await query('DELETE FROM lists WHERE id = $1 AND owner_id = $2', [id, req.user.id]);
  if (!rowCount) fail(404, 'not found');
  res.json({ ok: true });
});
