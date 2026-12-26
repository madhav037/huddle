import { test } from 'node:test';
import assert from 'node:assert/strict';
import { api, makeUser, adminToken, push } from './helpers.js';

const { github } = await import('../src/routes/feature-requests.js');

test('approving a request starts a build; hooks move it to ready and released', async () => {
  const sent = [];
  const dispatched = [];
  const realSend = push.send;
  const realDispatch = github.dispatch;
  push.send = async (tokens, title, body) => sent.push({ tokens, title, body });
  process.env.BUILD_HOOK_SECRET = 'a-long-enough-hook-secret';
  const hook = { 'x-hook-secret': 'a-long-enough-hook-secret' };
  try {
    const asha = await makeUser(adminToken, 'asha');
    await api('POST', '/devices', { token: asha.token, body: { token: 'tok-asha', platform: 'android' } });
    const bob = await makeUser(adminToken, 'bob');
    await api('POST', '/devices', { token: bob.token, body: { token: 'tok-bob', platform: 'android' } });
    const fr = (await api('POST', '/feature-requests', { token: asha.token, body: { title: 'Dark mode', details: 'pls' } })).body;

    // A failed start leaves the request untouched.
    github.dispatch = async () => {
      const { HttpError } = await import('../src/validate.js');
      throw new HttpError(502, 'could not start the build');
    };
    assert.equal((await api('PATCH', `/feature-requests/${fr.id}`, { token: adminToken, body: { status: 'approved' } })).status, 502);
    assert.equal((await api('GET', '/feature-requests', { token: adminToken })).body.find((r) => r.id === fr.id).status, 'new');

    github.dispatch = async (type, p) => dispatched.push({ type, ...p });
    const ok = await api('PATCH', `/feature-requests/${fr.id}`, { token: adminToken, body: { status: 'approved' } });
    assert.equal(ok.status, 200);
    assert.equal(ok.body.status, 'approved');
    assert.equal(ok.body.build_mode, 'wait');
    assert.deepEqual(dispatched, [{ type: 'build-feature', id: String(fr.id), mode: 'wait' }]);

    // Hooks need the secret.
    assert.equal((await api('POST', '/hooks/feature-build', { body: { id: fr.id, status: 'building' } })).status, 401);
    assert.equal((await api('POST', '/hooks/feature-build', { headers: { 'x-hook-secret': 'wrong' }, body: { id: fr.id, status: 'building' } })).status, 401);
    assert.equal((await api('GET', '/hooks/feature-build/ready')).status, 401);

    assert.equal((await api('POST', '/hooks/feature-build', { headers: hook, body: { id: fr.id, status: 'building' } })).body.status, 'building');

    // Failure goes back to planned with a note, and approving again re-dispatches.
    const failed = await api('POST', '/hooks/feature-build', { headers: hook, body: { id: fr.id, status: 'failed', url: 'https://x/run/1' } });
    assert.equal(failed.body.status, 'planned');
    assert.match(failed.body.admin_note, /run\/1/);
    await api('PATCH', `/feature-requests/${fr.id}`, { token: adminToken, body: { status: 'approved', build_mode: 'release' } });
    assert.equal(dispatched.length, 2);
    assert.equal(dispatched[1].mode, 'release');

    const ready = await api('POST', '/hooks/feature-build', { headers: hook, body: { id: fr.id, status: 'ready', url: 'https://github.com/pr/9' } });
    assert.equal(ready.body.status, 'ready');
    assert.equal(ready.body.pr_url, 'https://github.com/pr/9');

    const list = await api('GET', '/hooks/feature-build/ready', { headers: hook });
    assert.deepEqual(list.body, [{ id: fr.id, title: 'Dark mode', requested_by: 'asha' }]);

    const rel = await api('POST', '/hooks/feature-build/released', { headers: hook, body: { version: '0.1.30', ids: [fr.id] } });
    assert.equal(rel.body.released, 1);
    const after = (await api('GET', '/feature-requests', { token: asha.token })).body.find((r) => r.id === fr.id);
    assert.equal(after.status, 'done');
    assert.equal(after.released_in, '0.1.30');
    assert.deepEqual((await api('GET', '/hooks/feature-build/ready', { headers: hook })).body, []);

    await push.idle(); // notify is fire-and-forget
    const toAsha = sent.filter((s) => s.tokens.includes('tok-asha')).map((s) => s.body);
    assert.ok(toAsha.some((b) => b.includes('approved')));
    assert.ok(toAsha.some((b) => b.includes('next update')));
    assert.ok(toAsha.some((b) => b.includes('ETP 0.1.30')));
    assert.ok(sent.some((x) => x.tokens.includes('tok-asha') && x.title.includes('Your idea is live')));
    assert.ok(!sent.some((x) => x.tokens.includes('tok-asha') && x.title === 'ETP 0.1.30 is out'));
    const toBob = sent.find((x) => x.tokens.includes('tok-bob') && x.title === 'ETP 0.1.30 is out');
    assert.match(toBob.body, /Dark mode \(thanks asha!\)/);
  } finally {
    push.send = realSend;
    github.dispatch = realDispatch;
  }
});

test('a screenshot must be one of our Cloudinary images', async () => {
  process.env.CLOUDINARY_CLOUD_NAME = 'demo';
  const mia = await makeUser(adminToken, 'mia_img');
  for (const image_url of ['https://evil.example/a.png', 'https://res.cloudinary.com/demo/video/upload/a.m4a', 'https://res.cloudinary.com/other/image/upload/a.png']) {
    const bad = await api('POST', '/feature-requests', { token: mia.token, body: { title: 'Dark mode bug', image_url } });
    assert.equal(bad.status, 400);
  }
  const url = 'https://res.cloudinary.com/demo/image/upload/v1/huddle/shot.jpg';
  const ok = await api('POST', '/feature-requests', { token: mia.token, body: { title: 'Dark mode bug', image_url: url } });
  assert.equal(ok.body.image_url, url);
  const none = await api('POST', '/feature-requests', { token: mia.token, body: { title: 'No image' } });
  assert.equal(none.body.image_url, null);
});

test('voice notes get transcribed, local builds skip GitHub, laptop can fetch the request', async () => {
  const dispatched = [];
  const realDispatch = github.dispatch;
  github.dispatch = async (type, p) => dispatched.push({ type, ...p });
  process.env.BUILD_HOOK_SECRET = 'a-long-enough-hook-secret';
  process.env.CLOUDINARY_CLOUD_NAME = 'demo';
  const hook = { 'x-hook-secret': 'a-long-enough-hook-secret' };
  try {
    const ravi = await makeUser(adminToken, 'ravi');
    const bad = await api('POST', '/feature-requests', { token: ravi.token, body: { title: 'x', voice_url: 'https://evil.example/a.m4a' } });
    assert.equal(bad.status, 400);
    const url = 'https://res.cloudinary.com/demo/video/upload/v1/huddle/note.m4a';
    const fr = (await api('POST', '/feature-requests', { token: ravi.token, body: { title: 'Polls', details: 'x'.repeat(3000), voice_url: url } })).body;
    assert.equal(fr.voice_url, url);
    assert.deepEqual(dispatched, [{ type: 'transcribe-voice', id: String(fr.id) }]);

    const t = await api('POST', '/hooks/feature-request/transcript', { headers: hook, body: { id: fr.id, text: 'Make polls for trips' } });
    assert.equal(t.body.transcript, 'Make polls for trips');

    const local = await api('PATCH', `/feature-requests/${fr.id}`, { token: adminToken, body: { status: 'approved', build_mode: 'local' } });
    assert.equal(local.body.build_mode, 'local');
    assert.equal(dispatched.length, 1); // no GitHub build for laptop mode

    const got = await api('GET', `/hooks/feature-request/${fr.id}`, { headers: hook });
    assert.equal(got.body.requested_by, 'ravi');
    assert.equal(got.body.transcript, 'Make polls for trips');
    assert.equal((await api('GET', `/hooks/feature-request/${fr.id}`)).status, 401);

    // Approving it for GitHub sends only the id and mode.
    await api('PATCH', `/feature-requests/${fr.id}`, { token: adminToken, body: { status: 'planned' } });
    await api('PATCH', `/feature-requests/${fr.id}`, { token: adminToken, body: { status: 'approved', build_mode: 'wait' } });
    assert.deepEqual(dispatched[1], { type: 'build-feature', id: String(fr.id), mode: 'wait' });
    await push.idle();
  } finally {
    github.dispatch = realDispatch;
  }
});
