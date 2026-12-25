import { Router } from 'express';
import { query } from '../db.js';
import { notify } from '../push.js';
import { requireAdmin } from '../users.js';
import * as v from '../validate.js';
import { fail, has } from '../validate.js';

export const routes = Router();

const COLS = 'id, user_id, title, details, status, admin_note, created_at, updated_at';
const STATUSES = ['new', 'planned', 'doing', 'done', 'declined'];

async function getRequest(id) {
  const { rows } = await query(`SELECT ${COLS} FROM feature_requests WHERE id = $1`, [id]);
  if (!rows[0]) fail(404, 'not found');
  return rows[0];
}

routes.post('/feature-requests', async (req, res) => {
  const title = v.text(req.body.title, 'title', { max: 120 });
  const details = has(req.body, 'details') ? v.text(req.body.details, 'details', { max: 2000, nullable: true }) : null;
  const { rows } = await query(
    `INSERT INTO feature_requests (user_id, title, details) VALUES ($1, $2, $3) RETURNING ${COLS}`,
    [req.user.id, title, details]
  );
  const admins = await query('SELECT id FROM users WHERE is_admin AND active AND id <> $1', [req.user.id]);
  notify(admins.rows.map((r) => r.id), 'Feature request', `${req.user.display_name} requested: ${title}`, {
    feature_request_id: String(rows[0].id),
  });
  res.json(rows[0]);
});

routes.get('/feature-requests', async (req, res) => {
  const { rows } = await query(`SELECT ${COLS} FROM feature_requests ORDER BY created_at DESC, id DESC`);
  res.json(rows);
});

routes.patch('/feature-requests/:id', requireAdmin, async (req, res) => {
  const id = v.idParam(req.params.id);
  const b = req.body;
  const set = {};
  if (has(b, 'status')) set.status = v.oneOf(b.status, 'status', STATUSES);
  if (has(b, 'admin_note')) set.admin_note = v.text(b.admin_note, 'admin_note', { max: 2000, nullable: true });
  const before = await getRequest(id);
  const cols = Object.keys(set);
  if (cols.length === 0) return res.json(before);
  const { rows } = await query(
    `UPDATE feature_requests SET ${cols.map((c, i) => `${c} = $${i + 2}, `).join('')}updated_at = now()
     WHERE id = $1 RETURNING ${COLS}`,
    [id, ...Object.values(set)]
  );
  if (set.status && set.status !== before.status) {
    notify([before.user_id], before.title, `Your request is now ${set.status}`, { feature_request_id: String(id) });
  }
  res.json(rows[0]);
});

routes.delete('/feature-requests/:id', async (req, res) => {
  const id = v.idParam(req.params.id);
  const fr = await getRequest(id);
  if (fr.user_id !== req.user.id && !req.user.is_admin) fail(403, 'only the requester or an admin can delete this');
  await query('DELETE FROM feature_requests WHERE id = $1', [id]);
  res.json({ ok: true });
});
