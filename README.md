# Huddle

A private shared calendar for our friend group: see who's free, plan meetups and trips, pin photos and short videos to days, and scroll back through the memory lane.

## Install
Get the newest build from [Releases](../../releases/latest):

- **Android:** download `huddle.apk` on the phone and open it (allow "install unknown apps" once).
- **iPhone:** follow [docs/iphone-install.md](docs/iphone-install.md) (SideStore, laptop needed once). Or install [AltStore](https://altstore.io) with your Apple ID, download `huddle.ipa`, and open it in AltStore. A free Apple ID needs AltStore to refresh the app every 7 days (it does this automatically when your phone and computer are on the same Wi-Fi).

## Getting updates
When a batch of features is ready, the admin publishes a release from the Actions tab (**release → Run workflow** on `main`). The app tells you when one is out.

- **Android:** when ETP says a new version is here, tap **Update**. It downloads and opens the installer; tap **Install**. The first time, Android may ask you to allow installs from ETP: turn on **Allow from this source**, go back, and tap **Update** again. You can also check any time in **You → Check for updates**.
- **iPhone:** add the ETP source to AltStore once: open AltStore → **Sources** → **+** and paste
  `https://github.com/madhav037/huddle/releases/latest/download/altstore-source.json`
  (or tap **Update in AltStore** when ETP tells you about a new version). After that, new versions show up in AltStore → **My Apps**; tap **Update**.

There's no signup. The admin creates your account in **Crew → People** and sends you your username and password.

## How it's built
- `app/`: Flutter app (Android + iOS)
- `backend/`: Node/Express API on Render (free), Postgres on Neon (free), photos/videos on Cloudinary (free)
- `.github/workflows/`: `release` (run by hand from the Actions tab) builds the APK + IPA, the AltStore source and a GitHub Release; `deploy-backend` redeploys Render; `keepalive` pings the API so it doesn't sleep
- Design: `docs/superpowers/specs/2026-12-24-huddle-design.md`; API: `docs/api.md`

Privacy: when an event is hidden from you, you only see "Busy" for that time. The server enforces this, not just the app.
