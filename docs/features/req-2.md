# Request 2: Password field toggle eye (requested by Hemang)

## What they asked
An "eye" button on password fields to show or hide what they typed. No further details or voice note.

## Questions a sharp reviewer would ask
- **Who sees it?** Only the person typing; it is purely local UI state. No events, groups or trips involved, so no privacy impact (`backend/src/privacy.js` untouched).
- **Admin-only or everyone?** Everyone, on every field that hides a password: login, and the three fields in Profile > Change password. The admin "Temporary password" field is already visible by design (it is shown so it can be shared), so it is unchanged.
- **Android and iPhone?** Plain Flutter widget, identical on both. No push, no widget.
- **Free tiers?** No backend, no new service, no timers, no hosts.
- **Edge cases?** Defaults to hidden each time a screen/sheet opens. Toggling keeps the text and cursor (same controller). Autofill hints and keyboard "done" submit still work. Each field toggles independently. Tooltip "Show password"/"Hide password" for accessibility. Offline is irrelevant. User count is irrelevant.
- **Look?** Uses the existing InputDecoration theme and a standard outlined eye icon in the default suffix style; no new colours.

## Smallest version
A reusable `PasswordField` (`app/lib/core/password_field.dart`) wrapping `TextField` with a suffix eye `IconButton`; used in login and the change-password sheet. A widget test checks hidden by default, toggles, and keeps the text.

## Left out
Backend and API changes (none needed), remembering the choice between sessions, auto re-hiding on a timer.
