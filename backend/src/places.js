// Reads the pin out of a shared Google Maps or Apple Maps link.
// The link comes from a user, so this only ever talks to the map hosts below, redirects included.
import { HttpError, fail } from './validate.js';

export const places = {
  // Replaceable in tests.
  fetch: (url, opts) => fetch(url, opts),
};

const NOT_MAPS = "That isn't a Google Maps or Apple Maps link.";
const NO_PIN = 'That link has no pin in it. Open the place itself in Maps, tap Share and copy the link.';
const OFFLINE = "Couldn't open that link. Check your connection and try again.";
const MAX_HOPS = 5;
const TIMEOUT_MS = 5000;
const MAX_PAGE = 512 * 1024;

// A link anywhere in the text: share sheets like to put words in front of it.
const LINK = /(?:https?:\/\/|\b(?=(?:maps\.app\.goo\.gl|goo\.gl\/maps|maps\.apple(?:\.com)?)\/))\S+/i;
export const isLink = (s) => LINK.test(s ?? '');

const GOOGLE = /^(www\.|maps\.)?google\.(com|[a-z]{2}|com?\.[a-z]{2})$/;
const isApple = (u) => u.hostname === 'maps.apple.com' || u.hostname === 'maps.apple';

// The address as an https URL if it is on a map host, else null.
function mapUrl(address, base) {
  let u;
  try {
    u = new URL(address, base);
  } catch {
    return null;
  }
  if (u.protocol === 'http:') u.protocol = 'https:';
  if (u.protocol !== 'https:' || u.port || u.username || u.password) return null;
  const google = GOOGLE.exec(u.hostname);
  const ok = isApple(u) || u.hostname === 'maps.app.goo.gl'
    || (u.hostname === 'goo.gl' && u.pathname.startsWith('/maps/'))
    || (google && (google[1] === 'maps.' || /^\/maps(\/|$)/.test(u.pathname)));
  return ok ? u : null;
}

const NUM = '([+-]?\\d{1,3}(?:\\.\\d+)?)';
const PAIR = new RegExp(`^\\s*(?:loc:)?\\s*${NUM}\\s*,\\s*${NUM}\\s*$`);

function pin(match) {
  if (!match) return null;
  const [lat, lng] = [Number(match[1]), Number(match[2])];
  return Math.abs(lat) <= 90 && Math.abs(lng) <= 180 ? { lat, lng } : null;
}

const decode = (s) => {
  try {
    return decodeURIComponent(s);
  } catch {
    return s;
  }
};

// {name, lat, lng} from the address alone, or null if it holds no coordinates.
function readPin(u) {
  const q = (k) => u.searchParams.get(k) ?? '';
  const first = (keys) => keys.map((k) => pin(PAIR.exec(q(k)))).find(Boolean);
  const path = decode(u.pathname);
  const segment = decode(/^\/maps\/(?:place|search)\/([^/]*)/.exec(u.pathname)?.[1].replaceAll('+', ' ') ?? '');
  const at = isApple(u)
    ? first(['coordinate', 'll', 'sll', 'q'])
    // !3d!4d is the place itself; @ is only where the map was centred.
    : pin(new RegExp(`^.*!3d${NUM}!4d${NUM}`, 's').exec(path)) ?? pin(PAIR.exec(segment)) ?? first(['q', 'query', 'll'])
      ?? pin(new RegExp(`@${NUM},${NUM}`).exec(path)) ?? first(['center']);
  if (!at) return null;
  const named = [segment, q('name'), q('q'), q('query')].map((s) => s.trim());
  // A dropped pin is "named" by its coordinates, which is no name.
  const name = named.find((s) => s && !PAIR.test(s) && !/^\d+°/.test(s) && !isLink(s));
  return { name: name ? name.slice(0, 80).trim() : null, ...at };
}

async function pageStart(res) {
  let html = '';
  const text = new TextDecoder();
  for await (const chunk of res.body ?? []) {
    html += text.decode(chunk, { stream: true });
    if (html.length > MAX_PAGE) break;
  }
  return html;
}

// Where the page says it really lives: its canonical link or a meta refresh. Nothing else in it can be
// trusted: when Google doesn't know the place, its preview image is centred on whoever is asking (us).
function pageAddress(html) {
  for (const [tag] of html.matchAll(/<(?:link|meta)\b[^>]*>/gi)) {
    const found = /\brel=["']?canonical\b/i.test(tag)
      ? /\bhref=(["'])(.*?)\1/i.exec(tag)?.[2]
      : /\bcontent=(["'])\s*\d+\s*;\s*url=(.*?)\1/i.exec(tag)?.[2];
    if (found) return found.replaceAll('&amp;', '&');
  }
  return null;
}

/** {name|null, lat, lng} for a pasted link; fails with a message for the user if it has no pin. */
export async function resolvePlace(link) {
  let url = mapUrl(LINK.exec(link)?.[0].replace(/^(?!https?:)/i, 'https://') ?? '');
  if (!url) fail(400, NOT_MAPS);
  const signal = AbortSignal.timeout(TIMEOUT_MS); // for all hops together
  for (let hop = 0; url; hop++) {
    const found = readPin(url);
    if (found) return found;
    if (hop === MAX_HOPS) break;
    let next;
    try {
      const res = await places.fetch(url.href, { redirect: 'manual', signal });
      if (res.status === 429 || res.status >= 500) fail(502, OFFLINE);
      next = res.headers.get('location');
      if (next) await res.body?.cancel();
      else next = pageAddress(await pageStart(res));
    } catch (err) {
      if (err instanceof HttpError) throw err;
      fail(502, OFFLINE);
    }
    url = next && mapUrl(next, url);
  }
  return fail(400, NO_PIN);
}
