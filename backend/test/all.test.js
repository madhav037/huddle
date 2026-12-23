// Single entry point: one process, one throwaway database, same behaviour on Node 20 and later.
import { after } from 'node:test';
import { teardown } from './helpers.js';
import './auth.test.js';
import './privacy.test.js';
import './groups.test.js';

after(teardown);
