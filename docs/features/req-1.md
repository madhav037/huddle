# Request 1: Dark theme mode (from Madhav)

## What they asked
A dark theme mode for the app. No further details and no voice note.

## Questions a sharp reviewer would ask
- **Who sees it?** Only the person using their own phone. It is a local display
  preference, so there is no privacy impact. Secret events and groups still render
  as "Busy" because this change touches no data.
- **Admin-only or everyone?** Everyone. It is a per-device preference.
- **Android and iPhone?** Both. It is pure Flutter with no push. The Android home
  widgets render natively and are out of scope for the first version.
- **Free tiers?** Yes. No backend change, no new service, no timers. The choice is
  stored on the device only.
- **Edge cases?** The default is "follow system", with an explicit Light/Dark
  override. It works offline and for anyone with no events. Hatched "busy" slots and
  friend colours need to stay legible on a dark surface.
- **Does it fit the look?** Yes, if it is a warm dark: charcoal "paper", cream "ink",
  and the same tomato accent. It should not be a generic pure-black Material dark.

## Findings from the code
- `Palette.paper/ink/inkSoft/line/...` are `static const` colours, used about 300
  times in 39 files. Many of those uses sit in `const` widgets and styles.
- A real dark mode therefore means turning the palette into brightness-aware values
  and removing `const` at those call sites. It also means adding a `HuddleTheme.dark()`
  and a `themeMode` setting kept in `Session` or shared prefs. The Profile screen
  needs a Light/Dark/System selector.

## Smallest version
Palette values that depend on the current brightness, `HuddleTheme.dark()`,
`MaterialApp.darkTheme` and `themeMode`, a persisted selector on the Profile
screen, and a small test for the mode setting.

Left out: dark Android home widgets, and per-screen polish beyond what the palette swap covers.

## Build status
**Built.** No backend or API change.
- `Palette` colours (paper, paperDeep, ink, inkSoft, line, busy) are now getters that follow
  `Palette.dark` (warm charcoal paper, cream ink, same tomato accent). `const` was removed
  from call sites that read them. Top-level `inkSide` and `requestStatuses` became getters.
- `HuddleTheme.dark()` added. `ThemeSetting` (System/Light/Dark) is stored in shared prefs.
- `HuddleApp` follows the setting and the phone's brightness, and marks the tree dirty
  on a switch so const widgets repaint.
- Profile screen has an "Appearance" selector. Test: `app/test/theme_mode_test.dart`.
- Left out: dark Android home widgets; per-screen polish for hard-coded colours such as
  `Colors.white` and friend colours.
