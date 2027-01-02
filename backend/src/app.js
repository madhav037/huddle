import express from 'express';
import { publicRoutes, routes as account } from './routes/account.js';
import { routes as lists } from './routes/lists.js';
import { routes as events } from './routes/events.js';
import { routes as media } from './routes/media.js';
import { routes as featureRequests, hookRoutes } from './routes/feature-requests.js';
import { routes as messages } from './routes/messages.js';
import { routes as challenges } from './routes/challenges.js';
import { routes as bets } from './routes/bets.js';
import { HttpError } from './validate.js';

export const app = express();
app.disable('x-powered-by');
app.set('trust proxy', 1); // Render sits behind one proxy; needed for per-IP login limiting.
app.use(express.json({ limit: '2mb' }));
app.use((req, res, next) => {
  if (req.body === undefined) req.body = {};
  if (typeof req.body !== 'object' || req.body === null || Array.isArray(req.body)) {
    return res.status(400).json({ error: 'body must be a JSON object' });
  }
  next();
});

// Pinged by the keep-alive cron: must never touch the DB.
app.get('/health', (req, res) => res.json({ ok: true }));

app.use(hookRoutes); // GitHub Actions: secret header instead of a login
app.use(publicRoutes);
app.use(account); // installs requireAuth for everything below
app.use(lists);
app.use(events);
app.use(media);
app.use(featureRequests);
app.use(messages);
app.use(challenges);
app.use(bets);

app.use((req, res) => res.status(404).json({ error: 'not found' }));

app.use((err, req, res, next) => {
  if (err instanceof HttpError) return res.status(err.status).json({ error: err.message });
  if (err.type === 'entity.parse.failed') return res.status(400).json({ error: 'invalid JSON' });
  if (err.type === 'entity.too.large') return res.status(413).json({ error: 'request too large' });
  console.error(err);
  res.status(500).json({ error: 'internal error' });
});
