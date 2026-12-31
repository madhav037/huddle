# Request 4: Birthday typing should add slashes automatically (requested by Hemang)

## What they asked
When typing a birth date by hand (e.g. `09072005`) the app should insert the slashes itself instead of just saying the format is incorrect. Voice note, recognition slightly garbled ("dj" = "DOB"); intent is clear.

## Questions a sharp reviewer would ask
- **Already done?** Partly: `DateSlashFormatter` in `birthday_dialog.dart` already inserts slashes for `09072005`. The gap left is single-digit input like `9/7/2005` (or `9-7-2005`), which became `97/20/05` and then the "incorrect format" error. That is fixed here.
- **Who sees it?** Input only; the birthday is stored and shown exactly as before. No server, privacy.js or secret-event impact.
- **Admin-only?** No, every member edits their own birthday.
- **Android and iPhone?** Pure Dart text formatter, identical on both. No push, no widget.
- **Free tiers?** No new service, timer or host.
- **Edge cases?** Empty field, backspacing over slashes (unchanged, still not stuck), more than 8 digits (capped), invalid dates like 31/02 (still rejected with the existing message). Offline irrelevant.
- **Look?** No UI change.

## Smallest version
A separator (`/ . - space`) typed after a lone day or month digit pads it with a zero. Test added in `app/test/birthday_dialog_test.dart`.

## Left out
Month-name input ("9 July 2005"), a different error message, any backend change.
