import { timingSafeEqual } from 'node:crypto';
import { Router } from 'express';
import { query } from '../db.js';
import { notify } from '../push.js';
import { requireAdmin } from '../users.js';
import * as v from '../validate.js';
import { fail, has } from '../validate.js';

export const routes = Router();
export const hookRoutes = Router(); // called by GitHub Actions with BUILD_HOOK_SECRET, no user login

const COLS =
  'id, user_id, title, details, voice_url, image_url, transcript, status, build_mode, admin_note, pr_url, released_in, created_at, updated_at';
// approved -> building -> ready (merged, waits for the next release) -> done. The hooks below move it along.
const STATUSES = ['new', 'approved', 'building', 'ready', 'planned', 'doing', 'done', 'declined'];
const STATUS_TEXT = {
  approved: 'approved — Claude is about to build it',
  building: 'being built',
  ready: 'built! It comes in the next update',
};

/** Starts the build-feature workflow. Swapped out in tests. */
export const github = {
  async dispatch(eventType, payload) {
    const repo = process.env.GITHUB_REPO;
    const token = process.env.GITHUB_DISPATCH_TOKEN;
    if (!repo || !token) fail(503, 'automatic builds are not set up on the server');
    const r = await fetch(`https://api.github.com/repos/${repo}/dispatches`, {
      method: 'POST',
      headers: { authorization: `Bearer ${token}`, accept: 'application/vnd.github+json', 'user-agent': 'etp-server' },
      body: JSON.stringify({ event_type: eventType, client_payload: payload }),
    });
    if (!r.ok) fail(502, `could not start the build (GitHub said ${r.status})`);
  },
};

async function requesterName(userId) {
  const { rows } = await query('SELECT display_name FROM users WHERE id = $1', [userId]);
  return rows[0]?.display_name ?? 'someone';
}

function statusNote(title, id, userId, status) {
  notify([userId], title, `Your request is now ${STATUS_TEXT[status] ?? status}`, { feature_request_id: String(id) });
}

async function getRequest(id) {
  const { rows } = await query(`SELECT ${COLS} FROM feature_requests WHERE id = $1`, [id]);
  if (!rows[0]) fail(404, 'not found');
  return rows[0];
}

routes.post('/feature-requests', async (req, res) => {
  const title = v.text(req.body.title, 'title', { max: 120 });
  const details = has(req.body, 'details') ? v.text(req.body.details, 'details', { max: 4000, nullable: true }) : null;
  const voiceUrl = has(req.body, 'voice_url') ? v.text(req.body.voice_url, 'voice_url', { max: 400, nullable: true }) : null;
  // Only our own Cloudinary uploads, so a request can't point Claude's runner at any other site.
  const cloud = process.env.CLOUDINARY_CLOUD_NAME;
  if (voiceUrl && (!cloud || !voiceUrl.startsWith(`https://res.cloudinary.com/${cloud}/`))) fail(400, 'voice_url must be an uploaded voice note');
  const imageUrl = has(req.body, 'image_url') ? v.text(req.body.image_url, 'image_url', { max: 400, nullable: true }) : null;
  if (imageUrl && (!cloud || !imageUrl.startsWith(`https://res.cloudinary.com/${cloud}/image/`))) fail(400, 'image_url must be an uploaded image');
  const { rows } = await query(
    `INSERT INTO feature_requests (user_id, title, details, voice_url, image_url) VALUES ($1, $2, $3, $4, $5) RETURNING ${COLS}`,
    [req.user.id, title, details, voiceUrl, imageUrl]
  );
  if (voiceUrl) {
    // Whisper on GitHub Actions writes the transcript back through the hook below; best effort.
    github.dispatch('transcribe-voice', { id: String(rows[0].id) }).catch((err) =>
      console.error('transcribe dispatch failed:', err.message)
    );
  }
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
  if (set.status === 'approved' && before.status !== 'approved') {
    set.build_mode = has(b, 'build_mode') ? v.oneOf(b.build_mode, 'build_mode', ['release', 'wait', 'local']) : 'wait';
    // Start Claude before saving, so a failed start leaves the request as it was. Local builds start on the laptop.
    if (set.build_mode !== 'local') {
      // Only the id: the workflow fetches the text through the hook, so it never sits in a public event.
      await github.dispatch('build-feature', { id: String(id), mode: set.build_mode });
    }
  }
  const cols = Object.keys(set);
  if (cols.length === 0) return res.json(before);
  const { rows } = await query(
    `UPDATE feature_requests SET ${cols.map((c, i) => `${c} = $${i + 2}, `).join('')}updated_at = now()
     WHERE id = $1 RETURNING ${COLS}`,
    [id, ...Object.values(set)]
  );
  if (set.status && set.status !== before.status) {
    statusNote(before.title, id, before.user_id, set.status);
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

function requireHookSecret(req, res, next) {
  const want = Buffer.from(process.env.BUILD_HOOK_SECRET || '');
  const got = Buffer.from(req.get('x-hook-secret') || '');
  if (want.length < 16 || got.length !== want.length || !timingSafeEqual(got, want)) fail(401, 'bad hook secret');
  next();
}

// The build workflow reports progress: building, ready (merged, with the PR link) or failed.
hookRoutes.post('/hooks/feature-build', requireHookSecret, async (req, res) => {
  const id = v.idParam(String(req.body.id));
  const result = v.oneOf(req.body.status, 'status', ['building', 'ready', 'failed']);
  const url = has(req.body, 'url') ? v.text(req.body.url, 'url', { max: 300 }) : null;
  const before = await getRequest(id);
  // A failed build goes back to planned, so approving again starts a fresh one. Only admins hear about it.
  const status = result === 'failed' ? 'planned' : result;
  const { rows } = await query(
    `UPDATE feature_requests SET status = $2, pr_url = COALESCE($3, pr_url), admin_note = COALESCE($4, admin_note),
       updated_at = now() WHERE id = $1 RETURNING ${COLS}`,
    [id, status, result === 'ready' ? url : null, result === 'failed' ? `Claude couldn't finish this build: ${url ?? 'see GitHub Actions'}` : null]
  );
  if (result === 'failed') {
    const admins = await query('SELECT id FROM users WHERE is_admin AND active');
    notify(admins.rows.map((a) => a.id), 'Build failed', before.title, { feature_request_id: String(id) });
  } else if (status !== before.status) {
    statusNote(before.title, id, before.user_id, status);
  }
  res.json(rows[0]);
});

// Whisper's transcript of a voice note, from the transcribe-voice workflow.
hookRoutes.post('/hooks/feature-request/transcript', requireHookSecret, async (req, res) => {
  const id = v.idParam(String(req.body.id));
  const text = v.text(req.body.text, 'text', { max: 8000 });
  const { rows } = await query(`UPDATE feature_requests SET transcript = $2 WHERE id = $1 RETURNING ${COLS}`, [id, text]);
  if (!rows[0]) fail(404, 'not found');
  res.json(rows[0]);
});

// One request with who asked for it, for the laptop build command.
hookRoutes.get('/hooks/feature-request/:id', requireHookSecret, async (req, res) => {
  const fr = await getRequest(v.idParam(req.params.id));
  res.json({ ...fr, requested_by: await requesterName(fr.user_id) });
});

// For the release notes: built features waiting to ship, with who asked for them.
hookRoutes.get('/hooks/feature-build/ready', requireHookSecret, async (_req, res) => {
  const { rows } = await query(
    `SELECT f.id, f.title, u.display_name AS requested_by FROM feature_requests f JOIN users u ON u.id = f.user_id
     WHERE f.status = 'ready' ORDER BY f.updated_at, f.id`
  );
  res.json(rows);
});

// After a release: the ready features its notes listed are done and shipped in that version.
hookRoutes.post('/hooks/feature-build/released', requireHookSecret, async (req, res) => {
  const version = v.text(req.body.version, 'version', { max: 40 });
  if (!Array.isArray(req.body.ids)) fail(400, 'ids must be a list');
  const ids = req.body.ids.map((x) => v.int(x, 'ids', { min: 1 }));
  const { rows } = await query(
    `UPDATE feature_requests SET status = 'done', released_in = $1, updated_at = now()
     WHERE status = 'ready' AND id = ANY($2::int[]) RETURNING id, user_id, title`,
    [version, ids]
  );
  if (rows.length === 0) return res.json({ released: 0 });
  // The people who asked get a congratulations; everyone else hears what's new and who to thank.
  for (const r of rows) {
    notify([r.user_id], `Your idea is live! 🎉`, `"${r.title}" is out in ETP ${version}. Thanks for making the app better!`, {
      feature_request_id: String(r.id),
    });
  }
  const { rows: named } = await query(
    `SELECT f.title, u.display_name FROM feature_requests f JOIN users u ON u.id = f.user_id
     WHERE f.id = ANY($1::int[]) ORDER BY f.id`,
    [rows.map((r) => r.id)]
  );
  const requesters = [...new Set(rows.map((r) => r.user_id))];
  const others = await query('SELECT id FROM users WHERE active AND NOT (id = ANY($1::int[]))', [requesters]);
  notify(
    others.rows.map((u) => u.id),
    `ETP ${version} is out`,
    `New: ${named.map((n) => `${n.title} (thanks ${n.display_name}!)`).join(', ')}. Update the app to try it.`,
    { release: version }
  );
  res.json({ released: rows.length });
});
