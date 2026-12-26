# Request 3: Image upload on feature requests + nicer dark mode (requested by Madhav)

## What they asked
Let people attach an image to a feature request, so it also works as a bug report (e.g. a screenshot of a UI problem). Also, dark mode looks bad and needs fixing. No voice note.

## Questions a sharp reviewer would ask
- **Who sees it?** Feature requests are already visible to the whole crew; the screenshot is as visible as the request. It carries no event, group or trip data from the server, so `privacy.js` is untouched. Caveat: the sender chooses what is in the screenshot, so the sheet says "everyone can see it".
- **Admin-only or everyone?** Any member can attach one (same as creating a request). Admin approval flow unchanged.
- **Android and iPhone?** `image_picker` is already a dependency and works on both. No push changes, no widget.
- **Free tiers?** Reuses the existing signed Cloudinary upload (`/media/sign`); no new service, timer or host. Server accepts only `https://res.cloudinary.com/<our cloud>/image/...` so the build runner is never pointed at another site.
- **Edge cases?** Image is optional; old requests have `image_url` null (nullable column, idempotent migration 006). One image per request. Failed upload shows the error and keeps the sheet. Offline: sending fails with the usual error. Image shown as a capped-height thumbnail with an error placeholder; tap to view full size.
- **Look?** Ink-bordered rounded thumbnail like other cards. Dark mode: the day-tile "busy" shades were light cream with cream text (unreadable), the month summary card was hard white, and the "free" green was too dark on dark paper; these now follow the theme.

## Smallest version
Migration 006 `image_url`, accepted on POST and returned everywhere (so the build workflow sees it), an "Attach a screenshot" picker in the request sheet and a thumbnail on the card. Dark mode: theme-aware busy shades, summary card and free-green text.

## Left out
Multiple images, editing/removing an image after sending, video, auto-attaching the image into the build prompt, a full dark-mode redesign (only the clearly unreadable spots were fixed since the request gave no specifics; the phone's screenshots can now show the admin more).
