# Challenges location + bets fixes (2027-01-02)

The admin tested v0.1.31-test. Reported: "it is allowing even though I am far from the location", "it shows the
link everywhere as place", bets/challenges "not working properly and not looking as good as they should".

## What's wrong (from the code and a rendered review)

1. **Place is only a label.** The owner pastes a Google Maps link into "Place" (80 chars fits a `maps.app.goo.gl`
   short link). Nothing ever reads a location from it. Its raw URL shows in the list card, the header line, the
   check-in button ("I'm at https://maps.app.goo.gl/…"), the hint under it and, prefilled, as the spot name.
2. **Check-ins from anywhere.** When the location check is off, the button still says "I'm at <place>" and accepts
   the tap anywhere. When it is on, each person's spot is wherever they stand when they first save it, the first
   save counts at once and nobody is told. So you can save your spot at home and check in from home.
3. **Bets don't move until a refresh.** `GET /bets` and `GET /bets/:id` return the stored status. A bet past its
   deadline still reads "live" (with no buttons) until the scheduler runs on a later request and the user pulls to
   refresh.
4. **Bet score counts unchecked days.** On a location-checked challenge, the bet score counts every check-in,
   including days that never passed the check.
5. **The rule can change under a bet.** The owner can switch the location check on or off while a bet is running on
   the challenge.
6. **Looks:** the bet card hides the running score of a challenge bet. The two halves of the bet screen's sides
   board are laid out differently (loser: name + small "Owes the dare"; winner: name + big "Won").

## Decisions (builder's calls; the admin reviews them after)

- **A challenge can have one pinned place for everyone.** The owner pins it by pasting a Google Maps or Apple Maps
  link, or with "Use where I am now". With the location check on and a pin set, everyone checks in within
  100 m (+ the phone's accuracy, capped at 100 m, as now) of that pin. No personal spots in that mode.
- **Without a pin, personal spots stay** (friends at different gyms). The first save now also tells the others,
  like a change does ("Riya saved their spot: Cult Fit"), so a spot at home gets noticed. Leaving and rejoining is
  covered by the same notice.
- **A URL is never shown as text.** Old rows whose `place` (or spot name) is a URL show as "Pinned place" (or
  "Their spot"), and tapping opens the link.
- **No map library.** A link or current position, no map picker (keeps the app light; OSM-based picker is a later
  option).

## API contract

Challenge JSON gains `place_lat: number|null`, `place_lng: number|null` (both or neither).

- `POST /challenges`, `PATCH /challenges/:id` accept `place_lat`, `place_lng` (numbers in range, or both null to
  remove the pin; one without the other → 400 `place_lat and place_lng go together`).
  If `place` is a URL and no pin is sent (older apps), the server resolves the link like `/places/resolve`, stores
  the pin, and replaces `place` with the link's name or `Pinned place`. If it can't resolve: 400 with the resolve
  error.
  Changing `location_check` or the pin (set, moved, removed) while bets on the challenge are `waiting`/`live` →
  409 `1 bet is running on this challenge` (same helper as dates). A pin change notifies the members like a rule
  change: `<name> moved the check-in place to <place>`.
- `POST /places/resolve` `{link}` → `{name: string|null, lat, lng}`. Reads:
  Google: `/maps/place/<Name>/…`, `!3d<lat>!4d<lng>` (preferred), `@<lat>,<lng>`, `?q=` / `?query=` / `?ll=` /
  `?center=` with `lat,lng`; hosts `google.<tld>`, `www.google.<tld>`, `maps.google.<tld>`.
  Apple: `maps.apple.com` with `ll=`, `coordinate=`, `sll=`; name from `q=` or `name=` (when not coordinates).
  Short links `maps.app.goo.gl/…`, `goo.gl/maps/…`, `maps.apple/p/…`, `maps.apple.com/p/…`: follow redirects by hand
  (`redirect: 'manual'`), at most 5 hops, 5 s total, **only to the hosts above** (anything else → stop), never
  fetch a body except to find a `<meta … content="…url=…">`/canonical link if the final page has no coords.
  Errors, 400: `That isn't a Google Maps or Apple Maps link.` / `That link has no pin in it. Open the place itself
  in Maps, tap Share and copy the link.` / `Couldn't open that link. Check your connection and try again.` (502 for
  the network one).
- `POST /challenges/:id/checkins` with the check on: pinned → compare with the pin, message
  `you're 2.3 km from <place>: check in when you get there`; not pinned → personal spot as now.
- `POST /challenges/:id/spot` on a pinned challenge → 400 `this challenge has one place for everyone`. First save
  notifies the others: `<name> saved their spot: <spot>`.
- Bet score (`bets.js` average): on a challenge with `location_check`, count only `verified` check-ins.
- `GET /bets` and `GET /bets/:id` first move on any of the returned open bets that are due (same `advance` the
  scheduler uses, pushes sent as usual), then answer with the fresh state.
- Migration: `backend/migrations/012_challenge_pin.sql` (009–011 are already applied on live Neon).

## App

- Shared helper (challenge_model.dart): `bool looksLikeUrl(String?)`, `String? placeLabel(Challenge c)` (null when no
  place; `Pinned place` when the text is a URL), `Uri? placeMapUrl(Challenge c)` (pin coords → Google Maps search
  URL; else the URL text; else null). `Challenge.pinned` = both coords set.
- Header: the place on its own line with a 📍 icon, tappable to open maps when `placeMapUrl` is non-null. List card:
  `placeLabel`, never the raw text.
- Check-in button: says `I'm at <place>` only when the location check is on. Off → `I did it today`.
- Location check on + pinned: no "save your spot"; the button is `I'm at <place>`; hint `Works within about 100 m of
  <place>.` Personal mode: as now, but spot names that are URLs show as `Their spot` / `Your spot`, and the spot
  dialog is never prefilled with a URL.
- Editor "Where" block: name field `Place (optional)`; under it a pin row: pinned → `📍 Pinned` + `Open in Maps` +
  `Remove`; not pinned → `Paste a Maps link` (dialog; prefilled from the clipboard when it holds a link) and `Use
  where I am now`. Pasting/typing a link into the name field resolves it (via `/places/resolve`) into the pin and
  fills the name when the link has one. Location check subtitle: pinned → `Everyone checks in at <place>, on the
  day.`; not pinned → `Everyone saves their own spot, like their gym, and can only check in there, on the day.`
- Bet card: a live challenge bet shows its running score (`5.5 – 3 check-ins each`, same numbers as the bet screen).
- Bet screen sides board: both halves use the same layout (people, then one status line in the same spot):
  winner half amber with `Won`, the other `Owes the dare` / `Did the dare` / `Even`. Timeline `Done` →
  `Dare done ✓`. On a location-checked challenge bet, the rule line adds `Only location-checked days count.`
