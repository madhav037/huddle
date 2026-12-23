# Huddle

A private shared calendar for our friend group: see who's free, plan meetups and trips, pin photos and short videos to days, and scroll back through the memory lane.

## Install
Get the newest build from [Releases](../../releases/latest):

- **Android:** download `huddle.apk` on the phone and open it (allow "install unknown apps" once).
- **iPhone:** install [AltStore](https://altstore.io) with your Apple ID, download `huddle.ipa`, and open it in AltStore. A free Apple ID needs AltStore to refresh the app every 7 days (it does this automatically when your phone and computer are on the same Wi-Fi).

There's no signup. The admin creates your account in **Crew → People** and sends you your username and password.

## How it's built
- `app/`: Flutter app (Android + iOS)
- `backend/`: Node/Express API on Render (free), Postgres on Neon (free), photos/videos on Cloudinary (free)
- `.github/workflows/`: `release` builds the APK + IPA on every push to `main`; `deploy-backend` redeploys Render; `keepalive` pings the API so it doesn't sleep
- Design: `docs/superpowers/specs/2026-12-24-huddle-design.md`; API: `docs/api.md`

Privacy: when an event is hidden from you, you only see "Busy" for that time. The server enforces this, not just the app.
