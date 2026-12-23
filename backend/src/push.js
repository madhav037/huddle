// Firebase push. No-op unless FIREBASE_SERVICE_ACCOUNT is set.
// Callers only ever notify an event's owner/attendees, who always see its details,
// so a title in push text is never a hidden title.
import { query } from './db.js';

let messaging = null;
const pending = new Set();

export async function initPush() {
  const raw = process.env.FIREBASE_SERVICE_ACCOUNT;
  if (!raw) return false;
  try {
    const { initializeApp, cert } = await import('firebase-admin/app');
    const { getMessaging } = await import('firebase-admin/messaging');
    messaging = getMessaging(initializeApp({ credential: cert(JSON.parse(raw)) }));
    return true;
  } catch (err) {
    // A bad service account must not take the API down; push just stays off.
    console.error('push init failed, push disabled:', err.message);
    return false;
  }
}

const DEAD_TOKEN = new Set(['messaging/registration-token-not-registered', 'messaging/invalid-registration-token']);

export const push = {
  // Replaceable in tests.
  async send(tokens, title, body, data) {
    if (!messaging || tokens.length === 0) return;
    const res = await messaging.sendEachForMulticast({ tokens, notification: { title, body }, data });
    const dead = tokens.filter((_, i) => DEAD_TOKEN.has(res.responses[i].error?.code));
    if (dead.length) await query('DELETE FROM devices WHERE token = ANY($1)', [dead]);
  },
  // Resolves when all in-flight notifications have finished (tests).
  idle: () => Promise.all(pending),
};

// Fire-and-forget: a push failure never fails the request.
export function notify(userIds, title, body, data = {}) {
  if (userIds.length === 0) return;
  const p = query('SELECT d.token FROM devices d JOIN users u ON u.id = d.user_id AND u.active WHERE d.user_id = ANY($1)', [
    userIds,
  ])
    .then(({ rows }) => push.send(rows.map((r) => r.token), title, body, data))
    .catch((err) => console.error('push failed:', err.message))
    .finally(() => pending.delete(p));
  pending.add(p);
}
