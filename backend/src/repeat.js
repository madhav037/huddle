// Expands a repeating event into occurrences, in local wall-clock time of `tz`
// (so 7pm stays 7pm). Pure: no DB, unit-tested directly.

export const MAX_OCCURRENCES = 1000;
const DAY_MS = 86400000;

const formatters = new Map();
function partsIn(tz, ms) {
  let f = formatters.get(tz);
  if (!f) {
    f = new Intl.DateTimeFormat('en-US', {
      timeZone: tz, hourCycle: 'h23', year: 'numeric', month: 'numeric', day: 'numeric',
      hour: 'numeric', minute: 'numeric', second: 'numeric',
    });
    formatters.set(tz, f);
  }
  const p = {};
  for (const { type, value } of f.formatToParts(new Date(ms))) p[type] = Number(value);
  return p;
}

// Local wall-clock fields of an instant in tz (month is 0-based).
function wall(tz, ms) {
  const p = partsIn(tz, ms);
  return { y: p.year, m: p.month - 1, d: p.day, h: p.hour, mi: p.minute, s: p.second, ms: ((ms % 1000) + 1000) % 1000 };
}

// UTC instant of a local wall-clock time in tz.
function toUtc(tz, y, m, d, h, mi, s, ms) {
  const guess = Date.UTC(y, m, d, h, mi, s, ms);
  const offsetAt = (t) => {
    const w = wall(tz, t);
    return Date.UTC(w.y, w.m, w.d, w.h, w.mi, w.s, w.ms) - t;
  };
  const first = guess - offsetAt(guess);
  return guess - offsetAt(first);
}

const isValidDate = (y, m, d) => new Date(Date.UTC(y, m, d)).getUTCDate() === d;
const dayStr = (y, m, d) => new Date(Date.UTC(y, m, d)).toISOString().slice(0, 10);

/**
 * Occurrences of a series overlapping [from, to) — same overlap rule as one-off events:
 * start < to and (end > from, or zero-length and start >= from).
 * repeat = { freq, interval, until: 'YYYY-MM-DD' | null }. Returns [{ starts_at, ends_at }] as Dates.
 */
export function expand({ starts_at, ends_at, repeat }, from, to, tz, cap = MAX_OCCURRENCES) {
  const start = new Date(starts_at).getTime();
  const dur = new Date(ends_at).getTime() - start;
  const fromMs = from.getTime();
  const toMs = to.getTime();
  const { freq, interval = 1, until = null } = repeat;
  const L = wall(tz, start);

  // Skip ahead to (at or just before) the first occurrence that can reach `from`.
  const e = wall(tz, fromMs - dur - DAY_MS);
  const daysAhead = (Date.UTC(e.y, e.m, e.d) - Date.UTC(L.y, L.m, L.d)) / DAY_MS;
  const monthsAhead = (e.y - L.y) * 12 + (e.m - L.m);
  const stepsAhead = {
    daily: daysAhead / interval,
    weekly: daysAhead / (7 * interval),
    monthly: monthsAhead / interval,
    yearly: (e.y - L.y) / interval,
  }[freq];
  let k = Math.max(0, Math.floor(stepsAhead) - 1);

  const out = [];
  // Iteration cap too: monthly-31st and yearly-Feb-29 skip candidates.
  for (let guard = 0; out.length < cap && guard < cap * 20; k++, guard++) {
    let y = L.y;
    let m = L.m;
    let d = L.d;
    if (freq === 'daily') d += k * interval;
    else if (freq === 'weekly') d += k * 7 * interval;
    else if (freq === 'monthly') m += k * interval;
    else y += k * interval;
    if (freq === 'monthly' || freq === 'yearly') {
      const ny = y + Math.floor(m / 12);
      const nm = ((m % 12) + 12) % 12;
      if (!isValidDate(ny, nm, d)) continue; // no 31st this month / no Feb 29 this year
      y = ny;
      m = nm;
    } else {
      const n = new Date(Date.UTC(y, m, d));
      [y, m, d] = [n.getUTCFullYear(), n.getUTCMonth(), n.getUTCDate()];
    }
    if (until && dayStr(y, m, d) > until) break;
    const s = toUtc(tz, y, m, d, L.h, L.mi, L.s, L.ms);
    if (s >= toMs) break;
    const en = s + dur;
    if (en > fromMs || (dur === 0 && s >= fromMs)) out.push({ starts_at: new Date(s), ends_at: new Date(en) });
  }
  return out;
}
