export class HttpError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

export const fail = (status, message) => {
  throw new HttpError(status, message);
};
const bad = (message) => fail(400, message);

const ISO_RE = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,6})?)?(Z|[+-]\d{2}:?\d{2})$/;
const DAY_RE = /^\d{4}-\d{2}-\d{2}$/;
const COLOR_RE = /^#[0-9a-fA-F]{6}$/;
export const USERNAME_RE = /^[a-z0-9_.]{3,20}$/;

export function text(v, name, { min = 1, max = 200, nullable = false } = {}) {
  if (v === null && nullable) return null;
  if (typeof v !== 'string') bad(`${name} must be a string`);
  const t = v.trim();
  if (nullable && t === '') return null;
  if (t.length < min || t.length > max) bad(`${name} must be ${min}-${max} characters`);
  return t;
}

export function iso(v, name) {
  if (typeof v !== 'string' || !ISO_RE.test(v) || Number.isNaN(Date.parse(v))) {
    bad(`${name} must be an ISO-8601 date-time with timezone`);
  }
  return new Date(v);
}

export function day(v, name, { nullable = false } = {}) {
  if (v === null && nullable) return null;
  if (typeof v !== 'string' || !DAY_RE.test(v)) bad(`${name} must be YYYY-MM-DD`);
  const d = new Date(`${v}T00:00:00Z`);
  if (Number.isNaN(d.getTime()) || d.toISOString().slice(0, 10) !== v) bad(`${name} is not a valid date`);
  return v;
}

export function bool(v, name) {
  if (typeof v !== 'boolean') bad(`${name} must be a boolean`);
  return v;
}

export function int(v, name, { min = 0, max = 2147483647, nullable = false } = {}) {
  if (v === null && nullable) return null;
  if (!Number.isInteger(v) || v < min || v > max) bad(`${name} must be an integer ${min}-${max}`);
  return v;
}

export function num(v, name, { min = 0, max = 1e6, nullable = false } = {}) {
  if (v === null && nullable) return null;
  if (typeof v !== 'number' || !Number.isFinite(v) || v < min || v > max) bad(`${name} must be a number ${min}-${max}`);
  return v;
}

export function oneOf(v, name, options) {
  if (!options.includes(v)) bad(`${name} must be one of ${options.join(', ')}`);
  return v;
}

export function color(v, name, { nullable = false } = {}) {
  if (v === null && nullable) return null;
  if (typeof v !== 'string' || !COLOR_RE.test(v)) bad(`${name} must be #RRGGBB`);
  return v.toUpperCase();
}

export function url(v, name, { nullable = false } = {}) {
  if (v === null && nullable) return null;
  if (typeof v !== 'string' || v.length > 2000) bad(`${name} must be a URL`);
  let u;
  try {
    u = new URL(v);
  } catch {
    bad(`${name} must be a URL`);
  }
  if (u.protocol !== 'https:') bad(`${name} must be an https URL`);
  return v;
}

export function ids(v, name, { max = 200 } = {}) {
  if (!Array.isArray(v) || v.length > max) bad(`${name} must be an array of ids`);
  for (const x of v) int(x, name, { min: 1 });
  return [...new Set(v)];
}

export function password(v, name) {
  if (typeof v !== 'string' || v.length < 6 || v.length > 200) bad(`${name} must be 6-200 characters`);
  return v;
}

// Route :id params: anything that is not a sane positive integer is simply "not found".
export function idParam(v) {
  if (!/^\d{1,10}$/.test(v)) fail(404, 'not found');
  const n = Number(v);
  if (n < 1 || n > 2147483647) fail(404, 'not found');
  return n;
}

export const has = (body, key) => Object.prototype.hasOwnProperty.call(body, key);
