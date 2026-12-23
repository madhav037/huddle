# Huddle — shared calendar for one friend group (design)

## Intent
A private app for one friend group (8–10 people, may grow a little) to see each
other's schedules, spot who is free, plan meetups and trips, and keep memories
(photos / short videos) pinned to calendar days. Concept similar to Howbout.
Built overnight for testing next day; iterated afterwards.

## Decided by the user
- Flutter app, Android + iOS. No web/admin site: everything is managed in-app.
- No signup. Admin (the user) creates accounts and credentials in the app.
- Each person has their own colour.
- Privacy: per-event audience. People outside the audience see the slot as
  **"Busy" with no details** (so free/busy stays accurate).
- Audiences are **friend lists each person makes for themselves** (like
  Snapchat quick-add groups), e.g. "close", "college". Private to their owner.
- Calendar import from the phone (Google / Samsung / Apple calendars).
- Trips; photos and short video notes on calendar days; memory lane.
- Home-screen widget (Android and iOS).
- Backend on Render free, DB on Neon free. Free tiers only, no card anywhere.
- iOS install via AltStore (unsigned IPA). Android via APK from GitHub Releases.
- Public GitHub repo; builds by GitHub Actions.
- Push notifications via Firebase are OK.
- Look: modern but not generic "AI" style.

## Approaches considered
1. **Node API on Render + Neon Postgres + Cloudinary media (chosen).** Small
   Express service, plain SQL, phone uploads media straight to Cloudinary with a
   server-signed request. Free, no card, easy to deploy from `render.yaml`.
2. Firebase-only (Firestore + Storage). Less server code, but the user asked
   for Render + Neon, Firebase Storage now needs a billing account, and
   "busy-without-details" privacy is awkward to enforce in Firestore rules.
3. Supabase. One vendor, but not what was asked and 1 GB storage.
Media: Neon free is 0.5 GB so media cannot live in the DB. R2 needs a card;
Backblaze needs a card for public buckets; **Cloudinary free needs no card**
(~25 GB storage+bandwidth credits/month), so it is the call.

## Architecture
- `backend/` Node 20+, Express, `pg`, `bcryptjs`, `jsonwebtoken`,
  `firebase-admin` (push), Cloudinary signing with `crypto` (no SDK).
  SQL migrations run on boot. Env: `DATABASE_URL`, `JWT_SECRET`,
  `ADMIN_USERNAME`, `ADMIN_PASSWORD` (bootstrap admin if no users),
  `CLOUDINARY_CLOUD_NAME/_API_KEY/_API_SECRET`, `FIREBASE_SERVICE_ACCOUNT`
  (JSON string, optional — push disabled without it).
- `app/` Flutter. API base URL from `--dart-define=API_URL`.
- `.github/workflows/`: `ci.yml` (backend tests, flutter analyze/test),
  `release.yml` (signed APK + unsigned IPA attached to a GitHub Release),
  `keepalive.yml` (pings `/health` every ~10 min; `/health` never touches DB).
- API contract: `docs/api.md` (source of truth for backend and app).

## Privacy rule (enforced server-side, tested)
Viewer sees an event's details iff viewer is owner, OR an attendee, OR
visibility = `everyone`, OR visibility = `lists` and viewer is a member of one of
the event's lists. Otherwise the event is returned as a busy block
(id, owner, start, end, all_day, `busy: true`) only. Comments, media attached to
the event, memory lane, notifications and widget data follow the same rule.
Events imported from the phone default to `private` (busy-only for everyone);
each user can change their import default.

## Howbout-inspired extras included
Plans with invites + RSVP (going / maybe / can't), comments on plans,
date polls ("which day works?"), "free now / free tonight" status, birthdays on
the calendar, a "who's free" finder for a chosen day.

## Non-goals (v1)
Chat beyond plan comments, recurring-event editing in-app (imported recurring
events arrive as expanded instances), web client, iOS push (free Apple ID has
no push entitlement), two-way calendar sync (import only).

## Anti-goals
- Leaking a hidden event's title anywhere (widget, push, memories, comments).
- Generic look: no purple gradients, no glassmorphism card soup.

## Look
Warm paper background, ink-black type, each friend's colour as the accent.
Chunky display type (Bricolage Grotesque) for dates and headings, a calm sans
for body. Calendar blocks are solid colour slabs, hidden ones hatched grey.

## Builder's calls (mine, correctable)
App name "Huddle"; package `com.huddle.app`; JWT valid 90 days; Render
keep-alive via GitHub cron; media max ~60 s video, photos compressed client-side.
