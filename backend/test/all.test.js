// Single entry point: one process, one throwaway database, same behaviour on Node 20 and later.
import { after } from 'node:test';
import { teardown } from './helpers.js';
import './auth.test.js';
import './privacy.test.js';
import './groups.test.js';
import './repeat.test.js';
import './feature-requests.test.js';
import './feature-builds.test.js';
import './shared-groups.test.js';
import './trip-privacy.test.js';
import './messages.test.js';
import './challenges.test.js';
import './review-fixes.test.js';
import './challenge-location.test.js';
import './bets.test.js';
import './places.test.js';

after(teardown);
