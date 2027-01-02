# Huddle API contract

Base URL: `API_URL` (Render). JSON everywhere. Times are ISO-8601 UTC strings
(`2026-12-24T18:30:00.000Z`); days are `YYYY-MM-DD`. IDs are integers.
Auth: `Authorization: Bearer <token>` on everything except `/health` and
`/auth/login`. Errors: `{ "error": "message" }` with 400/401/403/404/409.

## Health
`GET /health` → `{ "ok": true }` (never touches the DB)

## Auth / me
`POST /auth/login` `{username, password}` → `{token, user: User}` (401 on bad creds or inactive)

`GET /me` → `User`

`PATCH /me` any of `{display_name, color, avatar_url, birthday, status_text, status_until, sync_visibility}` → `User`

`POST /me/password` `{current_password, new_password}` → `{ok:true, token}` (new ≥ 6 chars)
Every older token stops working and the user's push devices are removed: switch to the returned
`token` and register the device again. An admin password reset does the same, without a token.

```
User = { id, username, display_name, color: "#RRGGBB", avatar_url|null,
         birthday: "YYYY-MM-DD"|null, is_admin: bool,
         status_text|null, status_until|null,         // "free tonight" etc; ignore if status_until past
         sync_visibility: "private"|"everyone" }      // only on /me and login; default "private"
```

## Members
`GET /users` → `[User]` all active members (without sync_visibility).

## Admin (is_admin only, else 403)
`GET /admin/users` → `[User & {active: bool}]` including inactive
`POST /admin/users` `{username, display_name, password, color, is_admin?}` → `User` (409 if username taken; username lowercase [a-z0-9_.]{3,20})
`PATCH /admin/users/:id` any of `{display_name, color, password, is_admin, active}` → `User`
(Admin cannot deactivate or un-admin themselves.)

## Groups (friend lists)
A group is shared by default. The owner finds friends by username (or name) and INVITES them:
the invitee gets a push ("<owner> invited you to <name>") and the group shows up as a pending
invite with Accept / Decline. Only after accepting are they a member: they then see the group
(name, emoji, owner, members), see events and photos shared with it, can share their own events
with it, and can leave. Pending invitees get nothing from the group (events stay "Busy").
A `secret` group is visible only to its owner (the original private-list behaviour): people are
added directly, never told, and only the owner can share events with it. Groups that existed
before this change are migrated as `secret: true` with every member accepted, so nothing changes
or is exposed retroactively.

`GET /lists` → `[List]`: groups I own + non-secret groups where I'm accepted OR invited (pending).
  Order: pending invites first, then owned, then the rest, by name.
`POST /lists` `{name, emoji?, member_ids: [id], secret?: false}` → `List`
  Non-secret: member_ids become pending invites (push each). Secret: added as accepted, no push.
`PATCH /lists/:id` (owner only) any of `{name, emoji, member_ids, secret}` → `List`
  `member_ids` is the full desired set of accepted + pending people: new ids are invited (or added,
  if secret), removed ids are dropped whatever their status. secret→false: every current member
  becomes pending and is invited. false→secret: pending invites are dropped, accepted stay.
`DELETE /lists/:id` (owner only) → `{ok:true}`
`POST /lists/:id/accept` (pending invitee) → `List`; pushes "<name> joined <group>" to the owner.
`POST /lists/:id/decline` (pending invitee) → `{ok:true}`; removes the invite.
`POST /lists/:id/leave` (accepted member, not owner, non-secret) → `{ok:true}`
`List = { id, name, emoji|null, owner_id, secret, member_ids: [id], pending_ids: [id], my_status: "owner"|"accepted"|"pending" }`
  `member_ids` = accepted, never includes the owner (implicitly in their own group).
  `pending_ids` is shown to the owner and members; a pending invitee sees member_ids but [] here.

Event visibility with groups: viewer sees an event with visibility=`lists` if, for any of its lists,
the viewer is an ACCEPTED member OR that list's owner. Media follows its event. `list_ids` on
POST/PATCH may contain groups the event owner owns or non-secret groups where they're accepted;
anything else → 400. Leaving a group or a group turning secret doesn't rewrite past events.

Users are found by `username` (unique, lowercase) via the existing `GET /users`; the app filters it.

## Events
`kind`: `event` | `plan` (has invites/RSVP) | `trip` (multi-day plan)
`visibility`: `everyone` | `lists` | `private`

`GET /events?from=ISO&to=ISO` → `[EventView]` every member's events overlapping the window.
`GET /events/:id` → `EventDetail` (404 if viewer can't see details)
`POST /events` `{title, notes?, location?, starts_at, ends_at, all_day?, kind?, visibility?, list_ids?, attendee_ids?, color?, repeat?}` → `EventDetail`

`repeat` = `null` | `{freq: "daily"|"weekly"|"monthly"|"yearly", interval?: 1..99 (default 1), until?: "YYYY-MM-DD" (inclusive, local day)}`.
`starts_at/ends_at` of a repeating event are its FIRST occurrence. `GET /events` expands repeats
server-side (in APP_TZ, so 7pm stays 7pm across DST-free IST): one EventView per occurrence
overlapping the window, each with the occurrence's `starts_at/ends_at` and the same `id`.
Monthly on the 31st skips months without one; yearly on Feb 29 only in leap years.
Edit/delete always apply to the whole series (no single-occurrence exceptions yet).
Repeats are only allowed on `source="manual"` events.
`PATCH /events/:id` same fields (owner only) → `EventDetail`
Changing the time of a plan/trip that isn't over pushes to everyone already invited (not declined).
Moving one that hasn't started to another day also resets going/maybe to `pending`.
`DELETE /events/:id` (owner only) → `{ok:true}`. Pushes "cancelled" for a plan/trip that isn't over.
Its comments go too; its media stays on its day with `event_id: null`, visible to the uploader only.
Deactivated people already on an event, group or challenge may stay in the id list; they can't be newly added.
`POST /events/:id/rsvp` `{rsvp: "going"|"maybe"|"declined"}` (attendees only) → `EventDetail`

```
EventView (busy block, when viewer may not see details) =
  { id, owner_id, starts_at, ends_at, all_day, busy: true }

EventView (full) =
  { id, owner_id, starts_at, ends_at, all_day, busy: false,
    title, notes|null, location|null, kind, source: "manual"|"device",
    visibility, list_ids: [id] (owner only, else []),
    attendees: [{user_id, rsvp: "pending"|"going"|"maybe"|"declined"}],
    color|null,  // optional override, else owner's colour
    media_count, comment_count, cover_url|null,
    repeat|null,           // as above
    series_start }         // first occurrence's starts_at (== starts_at for non-repeating)
  Busy blocks of a hidden repeating event are expanded the same way (still only id/owner/times).

EventDetail = EventView(full) & { poll_options: [PollOption] }
PollOption = { id, starts_at, ends_at, vote_user_ids: [id] }
```
Attendees see details (to decide) unless they declined; a declined attendee falls back to the
event's visibility. Media and comments need rsvp "going" (or owner, or visibility access);
for others media_count/comment_count are 0 and cover_url null. The owner is implicitly "going".

## Polls (date voting on a plan)
`POST /events/:id/poll-options` `{starts_at, ends_at}` (owner or attendee) → `EventDetail`
`POST /poll-options/:id/vote` (toggle viewer's vote) → `EventDetail`
`DELETE /poll-options/:id` (event owner) → `EventDetail`

## Comments (only if viewer can see event details)
`GET /events/:id/comments` → `[{id, user_id, body, created_at}]` oldest first
`POST /events/:id/comments` `{body}` → comment

## Phone calendar import
`POST /events/sync` `{from, to, events: [{external_id, title, starts_at, ends_at, all_day, location?}]}`
Replaces the viewer's `source="device"` events overlapping [from,to]: upsert by external_id,
delete ones not sent. New ones get visibility = viewer's `sync_visibility`; existing ones keep
whatever visibility the owner set. → `{upserted, deleted}`

## Media (photos / short videos on days)
`POST /media/sign` `{resource_type: "image"|"video"}` →
`{cloud_name, api_key, timestamp, signature, folder, upload_url}` — app POSTs the file as
multipart to `upload_url` with `api_key, timestamp, signature, folder`.
`POST /media` `{day, event_id?, kind: "photo"|"video", url, thumb_url?, public_id, caption?, width?, height?, duration?}` → `Media`
`GET /media?from=YYYY-MM-DD&to=YYYY-MM-DD` → `[Media]` visible to viewer, newest first
`GET /events/:id/media` → `[Media]`
`DELETE /media/:id` (uploader only) → `{ok:true}`
`Media = { id, user_id, day, event_id|null, kind, url, thumb_url|null, caption|null, width|null, height|null, duration|null, created_at }`
Visibility: media without event_id → all members (only the uploader if its event was deleted). With event_id → only viewers who see that event's details.

## Memory lane
`GET /memories?before=YYYY-MM-DD&limit=20` → `{ on_this_day: [Memory], timeline: [Memory], next_before|null }`
`Memory = { day, events: [EventView(full)], media: [Media], bets: [Bet] }` — past days (before today) that have
visible media, visible plans/trips or visible done bets (on their `done_at` day), newest first. `on_this_day` = same month+day in earlier
years, or same day-of-month in earlier months of this year.

## Devices (push)
`POST /devices` `{token, platform: "android"|"ios"}` → `{ok:true}`
`DELETE /devices` `{token}` → `{ok:true}`
Server pushes (never including hidden titles): invited to plan/trip, RSVP on your plan,
new comment on a plan you're in, new poll option.

## Feature requests
`POST /feature-requests` `{title (1..120), details? (..4000), voice_url? (our Cloudinary upload), image_url? (our Cloudinary image: a screenshot, so it can double as a bug report)}` → `FeatureRequest`. Pushes to every admin.
A voice note starts the `transcribe-voice` workflow (Whisper on GitHub Actions), which fills `transcript` a few minutes later.
`GET /feature-requests` → `[FeatureRequest]` everyone's, newest first (the crew can see what's asked).
`PATCH /feature-requests/:id` (admin only) `{status?, admin_note?, build_mode?}` → `FeatureRequest`. Pushes to the requester when status changes.
Setting `status: "approved"` with `build_mode`:
- `"wait"` (default): starts the `build-feature` workflow; Claude builds it and merges into main; it ships with the admin's next release.
- `"release"`: the same, then the workflow starts a release right away.
- `"local"`: nothing starts; the admin runs `/build-feature <id>` in Claude Code on the laptop.
`502`/`503` if GitHub could not be reached (the request is left unchanged).
`DELETE /feature-requests/:id` (requester or admin) → `{ok:true}`
`FeatureRequest = { id, user_id, title, details|null, voice_url|null, transcript|null, status, build_mode|null, admin_note|null, pr_url|null, released_in|null, created_at, updated_at }`
`status`: `new | approved | building | ready (merged, waiting for a release) | planned | doing | done | declined`.

Build hooks (header `x-hook-secret: BUILD_HOOK_SECRET`, used by GitHub Actions and the laptop command, no login):
- `GET /hooks/feature-request/:id` → the request plus `requested_by` (display name).
- `POST /hooks/feature-request/transcript` `{id, text}` saves a voice-note transcript.
- `POST /hooks/feature-build` `{id, status: "building"|"ready"|"failed", url?}`. `failed` puts it back to `planned` with the run link in `admin_note` and pushes to admins.
- `GET /hooks/feature-build/ready` → `[{id, title, requested_by}]` for the release notes.
- `POST /hooks/feature-build/released` `{version, ids}` marks those done; each requester gets a congratulations push and everyone else a "ETP <version> is out" push naming the features and who asked.

## Admin notifications

Admin only (`403` otherwise). Text may contain `{name}`, replaced with each recipient's display name.

- `GET /admin/messages` → `Message[]`, newest first (max 100, includes rule-sent ones).
- `POST /admin/messages` `{title (1-80), body (1-500), style?: "push"|"popup", user_ids?: int[]|null, send_at?: ISO|null}`.
  `user_ids` null/absent = every active member except the sender. No `send_at` = send now (the response has `sent_at` set).
- `DELETE /admin/messages/:id` cancels a scheduled message; `409` once it has gone out.
- `GET /admin/rules`, `POST /admin/rules` `{kind: "no_events"|"no_posts", days (1-365), title, body, style?, user_ids?, active?}`,
  `PATCH /admin/rules/:id` (any of those), `DELETE /admin/rules/:id`.
  - `no_events`: nothing on their calendar (own events, or ones they're going to; phone-imported excluded) from now until `days` ahead.
  - `no_posts`: no photo, video, comment or new event in the last `days` (accounts younger than that are skipped).
  - A rule fires for a person at most once per `days`, only 10:00-21:00 in `APP_TZ`, checked every minute while the server is awake.

`Message {id, title, body, style, user_ids, send_at, sent_at, rule_id, created_at}`;
`Rule {id, kind, days, title, body, style, user_ids, active, created_at}`.

Push data for these: `{message_id, style}`. `"popup"` messages are also stored for the app:

- `GET /messages/popups` (any user) → my unseen pop-ups from the last 30 days, oldest first, `{id, title, body, sent_at}` with `{name}` filled in.
  "Everyone" pop-ups sent before my account existed are not included.
- `POST /messages/:id/seen` marks one seen.

## Challenges
A goal shared with friends (e.g. "Gym, 5 days a week"). Private to the owner and people who accepted
the invite: strangers get 404, a pending invitee sees the card but no check-ins or photos. It never
touches events or groups. Days are in the calendar timezone (`APP_TZ`).

`GET /challenges` → `[Challenge]` I own or am invited to (pending first, then latest end).
`POST /challenges` `{title, emoji?, place?, place_lat?, place_lng?, goal_per_week: 1-7, start_day, end_day, reward?, location_check?, member_ids?}` → `Challenge`
  Invitees get a push. `end_day` ≥ `start_day`. `reward` is free text ("loser buys dinner").
  `place_lat` + `place_lng` pin one place for everyone; both null removes the pin, one alone → 400. If `place`
  holds a link and no pin is sent, the server reads the link as `/places/resolve` does, stores the pin and
  replaces `place` with the link's name or "Pinned place" (400 with that endpoint's message if it can't).
  A PATCH that resends the link already stored leaves it alone.
`PATCH /challenges/:id` (owner) any of the above → `Challenge`. New `member_ids` are invited; removed ones dropped.
`DELETE /challenges/:id` (owner) → `{ok:true}`
  While bets on it are `waiting` or `live`: deleting, changing `start_day`/`end_day`, `location_check` or the pin, or removing someone who is in
  one of them → 409 "1 bet is running on this challenge" / "2 bets are running on this challenge".
`POST /challenges/:id/accept` (pending invitee) → `Challenge`; pushes the owner.
`POST /challenges/:id/decline` | `/leave` (not the owner) → `{ok:true}`; leaving also removes my check-ins and photos.
`GET /challenges/:id` → `Challenge & {checkins: [{user_id, day, minutes|null, verified}], photos: [{id, user_id, url, thumb_url|null, caption|null, created_at}], spots: [{user_id, name, lat, lng, active_from}]}`
`POST /challenges/:id/checkins` `{day?, minutes?}` (owner/accepted) → `{user_id, day, minutes, verified}`
  `verified` = it passed the location check. Set by the server; once true it stays true for that day.
  `day` defaults to today; not in the future, within start..end. Same day again just updates minutes.
  Check-ins can be added or removed until the day after `end_day`, then they are final (400).
  With `location_check` on: today only, and `{lat, lng, accuracy, mocked}` is required. Must be within
  100 m (plus `accuracy`, at most 100 m) of the pinned place or, without a pin, my saved spot. The position is compared, never stored.
`POST /challenges/:id/spot` `{name, lat, lng, accuracy, mocked}` (owner/accepted, `location_check` on) → `{user_id, name, lat, lng, active_from}`
  Saves my spot, visible to everyone in the challenge. The first counts today; a change counts from
  tomorrow. Both push the others. 400 when the challenge has a pin. Turning `location_check` on or off, or
  changing the pin, pushes the members.
`POST /places/resolve` `{link}` → `{name|null, lat, lng}` from a Google Maps or Apple Maps link (short links too).
  400: not a maps link, or no pin in it. 502: couldn't open it. The message is meant for the user.
`DELETE /challenges/:id/checkins/:day` → `{ok:true}` (my own)
`POST /challenges/:id/photos` `{url, thumb_url?, public_id, caption?}` (after a Cloudinary upload via `/media/sign`) → photo
`DELETE /challenges/:id/photos/:photoId` (uploader or owner) → `{ok:true}`
`GET /challenges/days?from=YYYY-MM-DD&to=YYYY-MM-DD` → `[{challenge_id, title, emoji|null, day, unverified}]` my own check-ins, for the calendar.
  `unverified`: the challenge uses or has used the location check, but this day didn't pass it.
```
Challenge = { id, owner_id, title, emoji|null, place|null, place_lat|null, place_lng|null /* both or neither */, goal_per_week, start_day, end_day, reward|null, location_check,
              member_ids: [id] /* accepted, not the owner */, pending_ids: [id], my_status: "owner"|"accepted"|"pending" }
```

## Bets
Two sides and a dare for the losers, never money. Public to the crew unless `secret`; a secret bet is 404 for
everyone not on a side or judging, the admin included. Seeing a bet is not being in it: accepting, answering and
so on are 404 for outsiders. On a challenge bet `deadline`, `decider` and `judge_id` are ignored.

Endpoints (all need login; `404` when the bet is not visible to me):
- `GET /bets?challenge_id=` → `[Bet]` visible to me; ones needing me first, then newest.
  Reading bets (this and the next) first moves on any whose time is up, pushes included.
- `GET /bets/:id` → `Bet`
- `POST /bets` `{title ≤60, emoji?, dare ≤200, challenge_id?, side_a: [id] (teammates, creator added), side_b: [id] ≥1, deadline (required for free bets, future), decider?: "agree"|"judge" (free only, default "agree"), judge_id? (required for judge, not on a side), secret?: bool}` → `Bet`. Challenge bet: all people must be owner/accepted members, and today ≤ challenge `end_day` − 1.
- `POST /bets/:id/accept` → `Bet`; last accept makes it `live`.
- `POST /bets/:id/decline` → `{ok:true}`. Invitee while `waiting` → bet `off`. Dispute judge → removed, bet back to `disputed`.
- `DELETE /bets/:id` → `{ok:true}`. Creator while `waiting`; admin for any bet they can see.
- `POST /bets/:id/answer` `{winner: "a"|"b"|"even"}` → `Bet`. Side member in `agree` mode while `deciding`/`disputed`, or the judge while `deciding`/`disputed`. Judge answer is final.
- `POST /bets/:id/judge` `{user_id}` → `Bet`. Anyone in the bet; allowed when `disputed` with no (active) judge, or once whoever was asked has been silent for 3 days, counted from the later of `deadline` and `judge_since`. Otherwise 409. The new judge (not on a side, active) is accepted immediately; status → `disputed`.
- `POST /bets/:id/proofs` `{url, thumb_url?, public_id, kind, caption?}` → `Bet`. A loser with no pending/accepted proof, status `owed`.
- `POST /bets/:id/proofs/:proofId/review` `{ok: bool, note?}` → `Bet`. A winner or the judge; all losers accepted or let off → `done`.
- `POST /bets/:id/let-go` → `Bet`. A winner; losers without an accepted proof go to `let_off_ids`; → `done`.
- `/memories` day objects gain `bets: [Bet]` (status `done`, visible to me, on the `done_at` day in `appTz`).

Results, deadlines and reminders run in the scheduler pass, off app requests. The first reminder comes 2 days after
the result or the question, then every 2 days. People the admin deactivated drop out: their answers stop counting, an
invite they never answered is dropped, a deactivated dispute judge shows as `judge_id: null`, and a side with nobody
active turns the bet `off`.
```
Bet = { id, creator_id, challenge_id|null, challenge_title|null, title, emoji|null, dare,
        deadline|null /* ISO, free bets */, decider: "auto"|"agree"|"judge", judge_id|null, secret,
        status: "waiting"|"live"|"deciding"|"disputed"|"owed"|"even"|"done"|"off",
        side_a: [id], side_b: [id], pending_ids: [id] /* incl. judge while pending */,
        answers: { a: "a"|"b"|"even"|null, b: "a"|"b"|"even"|null } /* agree mode */,
        judge_answer: "a"|"b"|"even"|null, judge_since|null /* ISO, when the current judge was set */,
        winner: "a"|"b"|"even"|null, score_a: number|null, score_b: number|null /* challenge bets: live (null for people not in the bet), then final; with the location check on, only `verified` days count */,
        proofs: [{ id, user_id, url, thumb_url|null, kind: "image"|"video", caption|null,
                   status: "pending"|"accepted"|"rejected", note|null, created_at }],
        let_off_ids: [id], decided_at|null, done_at|null, created_at }
```
