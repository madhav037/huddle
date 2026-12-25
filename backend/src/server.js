import { app } from './app.js';
import { migrate } from './db.js';
import { bootstrapAdmin } from './users.js';
import { initPush } from './push.js';
import { appTz, dayIn } from './routes/media.js';
import { tick } from './routes/messages.js';

if (!process.env.JWT_SECRET) {
  console.error('JWT_SECRET is not set');
  process.exit(1);
}

try {
  dayIn(appTz(), new Date());
} catch {
  console.error(`APP_TZ "${process.env.APP_TZ}" is not a valid IANA timezone`);
  process.exit(1);
}

await migrate();
if (await bootstrapAdmin()) console.log(`created admin user ${process.env.ADMIN_USERNAME}`);
console.log((await initPush()) ? 'push enabled' : 'push disabled (FIREBASE_SERVICE_ACCOUNT not set)');

const port = Number(process.env.PORT) || 3000;
app.listen(port, () => console.log(`huddle api listening on ${port}`));

// Scheduled messages and rules. shortcut: only runs while the free server is awake, so a
// message can go out late if nobody opens the app; an external cron pinging /health fixes that.
const runTick = () => tick().catch((err) => console.error('scheduler failed:', err.message));
runTick();
setInterval(runTick, 60_000);
