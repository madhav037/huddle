# Request 5: Challenges (gym streaks with friends) (requested by Madhav)

## What they asked
A "challenge" feature: you and friends set a goal (e.g. gym 5 days a week), the app tracks how often each person actually went, shows progress GitHub-contribution style, and works for things other than the gym. Optional reward / bet at the end, photos shared only with people in the challenge, and it should fit the calendar. Ideally attendance is detected automatically from the gym's location and time. No voice note.

## Questions a sharp reviewer would ask
- **Who sees it?** Only the owner and people who accepted the invite (`challenge_members`). Strangers get 404; a pending invitee sees the card but no check-ins or photos; leaving removes your check-ins/photos. It is a separate concept from events and groups: it reads nothing from `events`, `lists` or `privacy.js`, so secret events/groups cannot leak through it and a challenge never makes an event visible. Push goes only to invitees/owner.
- **Admin-only?** No. Any member can create one and invite any active member; only the owner edits/deletes.
- **Photos only for the challenge?** Yes: `challenge_photos` is a separate table, not `media`, so they never show in memories or the calendar; only participants can read them (API enforces). They reuse the existing Cloudinary signing (`/media/sign`), so no new host. Caveat: Cloudinary URLs are unguessable but not authenticated, as with existing media.
- **Android and iPhone?** Plain Flutter screens, identical on both. Invite push works on Android only (as elsewhere); iPhone sees invites under Challenges on the Crew tab when opened. No widget.
- **Free tiers?** No new service, host or timer. Three small tables, no polling.
- **Edge cases?** Empty states (no challenges, no check-ins, no photos); can't check in for future days or outside the period; checking in twice in a day updates, not duplicates; 8-10 people render as rows with wrap-safe layouts; a week with a shorter period (first/last week partial) only needs `min(goal, days in the week)`; offline shows the existing "can't reach the server" error.
- **Calendar?** My own check-ins appear on the calendar as a "Gym ✓" item on those days (new `ChallengeItem` in `calendar_items.dart`), via `GET /challenges/days`.
- **Look?** Cream paper, ink borders, tomato/amber, existing display font; the progress grid is a GitHub-style grid of small squares (tomato = went).

## The smallest version
Challenges with title/emoji/place/goal per week/start-end/optional reward text; invite → accept; one-tap "I went today" (with optional past days and minutes); per-person GitHub-style grid and weekly goal stats (weeks hit, streak, total), a "winner" line when the period is over and a reward is set; challenge-only photos; calendar items; `docs/api.md`; backend and app tests.

## Left out (and why)
- **Automatic location detection / time-at-place.** It needs background location on both platforms (new plugin, Android/iOS permission manifests, battery and store-review cost) and is not possible on a free always-off server. The check-in is a manual tap for now; `challenge_checkins.minutes` already records time spent, and a later geofence can call the same `POST /checkins` endpoint. The place is stored as a name only.
- **Real-money bets.** "Bet" is the free-text reward; the app tracks no money.
- Push reminders/streak nudges (would need a timer).
