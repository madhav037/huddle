import { test } from 'node:test';
import assert from 'node:assert/strict';
import { api, makeUser, adminToken, push, db } from './helpers.js';

const { runRules, sendDue } = await import('../src/routes/messages.js');

function capture() {
  const sent = [];
  const real = push.send;
  push.send = async (tokens, title, body, data) => {
    sent.push({ tokens, title, body, data });
  };
  return { sent, restore: () => (push.send = real) };
}

test('admin messages: admin only, targeting, {name}, scheduling, pop-ups', async () => {
  const cap = capture();
  try {
    const a = await makeUser(adminToken, 'asha');
    const b = await makeUser(adminToken, 'bob');
    await api('POST', '/devices', { token: a.token, body: { token: 'tok-a', platform: 'android' } });
    await api('POST', '/devices', { token: b.token, body: { token: 'tok-b', platform: 'android' } });

    const msg = { title: 'Hey {name}', body: 'Plans tonight?' };
    assert.equal((await api('POST', '/admin/messages', { token: a.token, body: msg })).status, 403);
    assert.equal((await api('GET', '/admin/rules', { token: a.token })).status, 403);
    assert.equal((await api('POST', '/admin/messages', { token: adminToken, body: { ...msg, user_ids: [] } })).status, 400);
    assert.equal((await api('POST', '/admin/messages', { token: adminToken, body: { ...msg, style: 'loud' } })).status, 400);

    // Now, to one person: only they get it, with their name filled in.
    const now = await api('POST', '/admin/messages', { token: adminToken, body: { ...msg, user_ids: [a.id] } });
    assert.equal(now.status, 200);
    assert.ok(now.body.sent_at, 'sent straight away');
    await push.idle();
    assert.deepEqual(cap.sent.map((s) => [s.tokens, s.title]), [[['tok-a'], 'Hey asha']]);
    assert.equal(cap.sent[0].data.message_id, String(now.body.id));

    // Scheduled: waits for its time, can be cancelled before, not after.
    cap.sent.length = 0;
    const later = new Date(Date.now() + 3600e3);
    const s = await api('POST', '/admin/messages', {
      token: adminToken,
      body: { ...msg, user_ids: [b.id], send_at: later.toISOString() },
    });
    assert.equal(s.body.sent_at, null);
    await sendDue(new Date());
    await push.idle();
    assert.equal(cap.sent.length, 0, 'not before its time');
    await sendDue(new Date(later.getTime() + 1000));
    await push.idle();
    assert.deepEqual(cap.sent.map((x) => x.tokens), [['tok-b']]);
    assert.equal((await api('DELETE', `/admin/messages/${s.body.id}`, { token: adminToken })).status, 409);
    const c = await api('POST', '/admin/messages', { token: adminToken, body: { ...msg, send_at: later.toISOString() } });
    assert.equal((await api('DELETE', `/admin/messages/${c.body.id}`, { token: adminToken })).status, 200);

    // Pop-up to everyone: shows once for each person, not for the sender.
    const p = await api('POST', '/admin/messages', { token: adminToken, body: { ...msg, style: 'popup', user_ids: null } });
    let pops = (await api('GET', '/messages/popups', { token: b.token })).body;
    assert.deepEqual(pops.map((x) => [x.id, x.title]), [[p.body.id, 'Hey bob']]);
    assert.equal((await api('GET', '/messages/popups', { token: adminToken })).body.length, 0, 'not for the sender');
    await api('POST', `/messages/${p.body.id}/seen`, { token: b.token });
    pops = (await api('GET', '/messages/popups', { token: b.token })).body;
    assert.equal(pops.length, 0, 'gone once seen');
    assert.equal((await api('GET', '/messages/popups', { token: a.token })).body.length, 1, 'still there for others');
    const late = await makeUser(adminToken, 'late');
    assert.equal((await api('GET', '/messages/popups', { token: late.token })).body.length, 0, 'not for people added after');

    const list = (await api('GET', '/admin/messages', { token: adminToken })).body;
    assert.ok(list.some((m) => m.id === p.body.id && m.style === 'popup'));
  } finally {
    cap.restore();
  }
});

test('rules: fire for matching people, once per cooldown, daytime only', async () => {
  const cap = capture();
  try {
    const planner = await makeUser(adminToken, 'planner');
    const idle = await makeUser(adminToken, 'idle');
    await db.query(`UPDATE users SET created_at = now() - interval '60 days' WHERE id = ANY($1)`, [[planner.id, idle.id]]);
    await api('POST', '/devices', { token: idle.token, body: { token: 'tok-idle', platform: 'android' } });

    // 12:00 in Kolkata tomorrow; the planner has something the day after.
    const noon = new Date(Date.now() + 864e5);
    noon.setUTCHours(6, 30, 0, 0);
    const start = new Date(noon.getTime() + 864e5);
    const ev = await api('POST', '/events', {
      token: planner.token,
      body: { title: 'Movie', starts_at: start.toISOString(), ends_at: new Date(start.getTime() + 7200e3).toISOString() },
    });
    assert.equal(ev.status, 200);

    const base = { title: 'Psst {name}', body: 'Nothing planned?', user_ids: [planner.id, idle.id] };
    assert.equal((await api('POST', '/admin/rules', { token: adminToken, body: { ...base, kind: 'nope', days: 3 } })).status, 400);
    assert.equal((await api('POST', '/admin/rules', { token: adminToken, body: { ...base, kind: 'no_events', days: 0 } })).status, 400);
    const r1 = await api('POST', '/admin/rules', { token: adminToken, body: { ...base, kind: 'no_events', days: 3 } });
    assert.equal(r1.status, 200);
    assert.equal(r1.body.active, true);
    const r2 = (await api('POST', '/admin/rules', { token: adminToken, body: { ...base, kind: 'no_posts', days: 7, style: 'popup' } })).body;

    const night = new Date(noon);
    night.setUTCHours(20, 0, 0, 0); // 01:30 in Kolkata
    assert.equal(await runRules(night), 0, 'quiet at night');

    assert.equal(await runRules(noon), 2, 'idle matches both rules; the planner neither');
    const ruleMsgs = (await db.query('SELECT rule_id, user_ids FROM messages WHERE rule_id = ANY($1) ORDER BY rule_id', [[r1.body.id, r2.id]])).rows;
    assert.deepEqual(ruleMsgs, [
      { rule_id: r1.body.id, user_ids: [idle.id] },
      { rule_id: r2.id, user_ids: [idle.id] },
    ]);
    await sendDue(noon);
    await push.idle();
    assert.ok(cap.sent.some((s) => s.tokens.includes('tok-idle') && s.title === 'Psst idle'));
    assert.equal(await runRules(new Date(noon.getTime() + 3600e3)), 0, 'not again inside the cooldown');
    // (the earlier test's everyone-pop-up also shows, since idle's account was backdated)
    const idlePops = (await api('GET', '/messages/popups', { token: idle.token })).body.filter((m) => m.title === 'Psst idle');
    assert.equal(idlePops.length, 1, 'the no_posts rule was a pop-up');

    // Switched off: silent even after the cooldown.
    const off = await api('PATCH', `/admin/rules/${r1.body.id}`, { token: adminToken, body: { active: false } });
    assert.equal(off.body.active, false);
    await api('DELETE', `/admin/rules/${r2.id}`, { token: adminToken });
    assert.equal(await runRules(new Date(noon.getTime() + 10 * 864e5)), 0);
    assert.equal((await api('PATCH', `/admin/rules/${r2.id}`, { token: adminToken, body: { active: true } })).status, 404);
  } finally {
    cap.restore();
  }
});

test('scheduler runs off app requests; a due pop-up shows on the same app start', async () => {
  const { enableScheduler } = await import('../src/routes/messages.js');
  const u = await makeUser(adminToken, 'sched');
  const ins = (style) =>
    db.query(
      `INSERT INTO messages (title, body, style, user_ids, send_at) VALUES ('Due', 'now', $1, $2, now() - interval '1 minute') RETURNING id`,
      [style, [u.id]]
    );
  const pop = (await ins('popup')).rows[0].id;
  const pops = (await api('GET', '/messages/popups', { token: u.token })).body;
  assert.deepEqual(pops.map((m) => m.id), [pop]);

  const plain = (await ins('push')).rows[0].id;
  enableScheduler();
  await api('GET', '/me', { token: u.token }); // any signed-in request kicks the scheduler
  let sentAt = null;
  for (let i = 0; i < 40 && !sentAt; i++) {
    await new Promise((r) => setTimeout(r, 50));
    sentAt = (await db.query('SELECT sent_at FROM messages WHERE id = $1', [plain])).rows[0].sent_at;
  }
  assert.ok(sentAt, 'went out without anyone calling sendDue');
});
