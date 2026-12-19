# Full-player volume keys prototype

This branch is opted in only when launched with
`flutter run --dart-define=SOULSTREAM_VOLUME_KEYS_PROTOTYPE=true`.
That is for a developer's tethered device; CI does not package, sign, or publish.

## Expected scope

In settled, foreground Now Playing on Android 13+ with the built-in speaker or
verified wired analog route, a volume key that reaches the focused Activity can
adjust device media volume without asking Android to show its volume panel.
The existing lower slider follows actual device volume. The app does not hide
or draw over a system panel. Android/One UI can still handle a key first or show
its own UI. Keep default key behavior elsewhere, including mini-player,
background, lock screen, modal routes, call/fixed/muted volume and uncertain,
remote or Bluetooth routes.

## Physical-device checklist

* Use actual buttons on full Now Playing. Check one step per tap, expected
  repeated steps while holding, and no extra step or panel from key-up.
* Collapse to the mini-player and repeat. Open a modal and repeat. Lock the
  screen, or leave the app, and repeat. All use the default Android behavior.
* Check speaker and a wired analog headset if available. Check that Bluetooth,
  remote audio and a call use the default behavior.
* Move the physical volume both ways and check that the slider agrees with the
  actual device volume; check normal Android handling at mute or volume caps.
* If the panel still appears, record the Android/One UI version, foreground
  state, and route. Don't change Android settings or grant new permissions.
