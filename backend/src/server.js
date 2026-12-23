import { app } from './app.js';
import { migrate } from './db.js';
import { bootstrapAdmin } from './users.js';
import { initPush } from './push.js';

if (!process.env.JWT_SECRET) {
  console.error('JWT_SECRET is not set');
  process.exit(1);
}

await migrate();
if (await bootstrapAdmin()) console.log(`created admin user ${process.env.ADMIN_USERNAME}`);
console.log((await initPush()) ? 'push enabled' : 'push disabled (FIREBASE_SERVICE_ACCOUNT not set)');

const port = Number(process.env.PORT) || 3000;
app.listen(port, () => console.log(`huddle api listening on ${port}`));
