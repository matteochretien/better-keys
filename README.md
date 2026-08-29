# Better Keys

A small macOS app that does two unrelated things to the keyboard, from one event tap.

## Finder keys

Windows-style file keys in Finder:

| Key | Finder default | With this app |
| --- | --- | --- |
| `F2` | nothing | renames the selection |
| `Return` / `Enter` | renames the selection | opens the selection |
| `Backspace` | nothing | goes to the enclosing folder |
| `Return` / `Backspace` while renaming, or in a sheet | commits / erases | unchanged |
| `Backspace` in an Open or Save dialog | nothing | goes to the enclosing folder |

Only Backspace carries into the file dialogs. `Return` already opens the selection there and
steps into a folder, and in a dialog asking for a folder it is the only key that chooses the
one you are looking at. `F2` has nothing to reach: the dialog carries no menu bar and no
rename shortcut, and its one rename is the `cmdRename:` item behind a right-click — reachable
through the Accessibility API, but only by opening that menu where you can see it, which is
worse than leaving the key alone.

## Hyper key

Hold Caps Lock and press a key; tap it and it is still Caps Lock, LED and all. A shortcut
either brings up an app or sends another keystroke:

| Shortcut does | Example |
| --- | --- |
| Launches an app | `Hyper`+`G` brings GoLand to the front |
| Sends a key | `Hyper`+`←` sends Home |

Both are declared in the settings window: choose what it does, then press the key that
triggers it. Pressing the shortcut for the app already in front hides it, so one key walks
back and forth between two apps. A held Hyper swallows keys it has no binding for, rather
than leaking a stray letter into whatever has focus.

Sending a key is what puts Home and End back on a keyboard that used to provide them from a
Caps Lock layer in its own firmware — see below for why that layer has to go.

Off by default. It remaps the keyboard for the whole machine, which is a bigger thing to do
than rewrite a key inside Finder — see the section below before turning it on.

No Dock icon, no dependencies, ~300 KB, idle at 0% CPU. Lives in the menu bar, or nowhere
at all if you hide it.

> The bundle identifier is still `com.interversehq.BetterFinder`, from when the app only did
> the Finder half. It is deliberately unchanged: it carries the Accessibility grant and the
> preferences file, and renaming it would throw both away.

## Why this instead of Karabiner or Hammerspoon

Karabiner can only see *which key, in which app*. To know whether `Return` should mean
"open" or "commit a rename", it has to track state: set a variable when you press the rename
shortcut, clear it on `Escape`, hope nothing else changed in between. That guesswork breaks
whenever the state changes by some other route — renaming from the File menu, a sheet opened
from a menu item, a click landing somewhere unexpected.

That argument covers the Finder half only, and it is worth being straight about the other:
for the Hyper key, Karabiner is the better tool. Nothing there needs UI state — only a key
down, a key up, a duration, and what was pressed in between — and Karabiner does exactly that
with `to_if_alone`, from a driver, with none of the `hidutil` fragility above. This app does
it anyway because the per-app shortcut list is the laborious part, and it belongs in a UI.

This app asks Finder directly, through the Accessibility API, what its UI is actually doing
at the moment the key is pressed: is a text field focused, is a sheet up. Because it reads
state instead of inferring it from events, a rename started from the menu bar looks exactly
like one started from the keyboard, and "Go to Folder" or "Connect to Server" are handled
without any code that knows those dialogs exist.

## Building

```sh
./install.sh
```

Builds, installs to `/Applications`, relaunches, and warns you when the signing identity
changed since the last install — see the permission section for why that matters. Flags are
passed through to the underlying build script:

```sh
./dist/build.sh --install --run
```

Produces a universal (arm64 + x86_64) `BetterFinder.app`, copies it to
`/Applications`, and launches it. Other flags: `--clean`, `--debug`, `--native` (skip the
universal build), `--help`.

Signing picks the first `Developer ID Application`, `Apple Development` or `Mac Developer`
identity in your keychain, overridable with `CODESIGN_IDENTITY`, and falls back to ad-hoc
when there is none. This matters for more than tidiness — see below.

Build to `build/` without installing:

```sh
./dist/build.sh
```

## App icon

The icon is generated, not drawn: `dist/icon.swift` renders every slot and writes
`dist/AppIcon.icns`, which the build script copies into the bundle.

```sh
swift dist/icon.swift
```

Code rather than a design file so the small sizes can differ from the large one. A keycap
is a white box holding a glyph inside a violet box, and by 16 px that is three nested
shapes across sixteen pixels: the 32 px slot drops the shadow and grows the keycap, and the
16 px slot drops the keycap altogether and puts the arrow straight on the tile. Resampling
the 1024 down would have turned both to mush. Pass `--png` to keep the individual PNGs
around and look at them.

## How the Hyper key works, and what it costs

Caps Lock cannot be held. The lock toggles below the event tap, so a tap cannot suppress it,
and the system emits exactly one `flagsChanged` per press and **nothing at all on release** —
a two second hold and a ten millisecond tap produce the identical single event. There is no
duration to measure and no way to tell that a key pressed meanwhile was pressed "during" it.

So the key is first remapped to F18, through `hidutil`, which makes it an ordinary key with a
real keyDown/keyUp pair. `HyperKey` then reads the pair: anything pressed in between means it
was a modifier, nothing pressed in between and released quickly means it was a tap, and a tap
replays Caps Lock through `IOHIDSetModifierLockState` — the real lock state, so the light
follows. F18 was chosen because no Mac keyboard has one, so nothing collides with it.

Two costs come with that, and neither is fixable without shipping a driver:

- The mapping is a property of the HID device. It does not survive a reboot, and it is lost
  when a keyboard is unplugged or the machine wakes on some hardware. The app puts it back on
  launch, on wake, and whenever a keyboard appears.
- **While the mapping is applied, Caps Lock is inert without the app.** Quitting restores it,
  and so does a `SIGTERM` from `killall`; a crash does not. The next launch clears a mapping
  left behind, so relaunching is the fix. To undo it by hand:

  ```sh
  hidutil property --set '{"UserKeyMapping":{}}'
  ```

A keyboard whose own firmware can send F18 on a held Caps Lock — a Wooting, a QMK board —
does not need the remap at all, and should be excluded from it under *Remap Caps Lock on*.
Its short tap still arrives as a real Caps Lock that macOS handles natively, so the tap keeps
working even when this app is not running. Remapped or excluded, such a keyboard behaves the
same day to day; the difference only shows when the app is gone.

That firmware has to give the hold up entirely, though. A keyboard that resolves the hold
itself sends nothing to the Mac while the key is down — measured: a two second hold produced
no event at all, and a held Caps Lock plus an unmapped letter produced none either. Only the
already-resolved output arrives, so there is nothing left for this app to read. Set the
firmware to `tap = Caps Lock, hold = F18` and let the shortcuts here do the rest, including
any Home/End the old layer used to provide.

## When a macOS update breaks it

Five parts of this app read or write undocumented behaviour, and those are the ones that stop
working after a system update: overlay detection, the synthetic swipe, space enumeration, the
Caps Lock remap, and the Caps Lock lock state. [docs/FRAGILE-SURFACES.md](docs/FRAGILE-SURFACES.md)
lists each one with what was measured and when, the symptom when it breaks, and how to measure
it again — including the signed-probe recipe, since none of it can be tested from a shell.

## Accessibility permission

Required, and unavoidable — both global key interception and reading Finder's UI state need
it. On first launch macOS prompts; approve in **System Settings › Privacy & Security ›
Accessibility**. The app polls every 2 seconds and starts working the moment permission is
granted, without a relaunch.

macOS ties the approval to the app's location and signature. Grant it to the copy you
intend to keep: permission given to `build/BetterFinder.app` does not carry over once
you move it to `/Applications`. Install first, then approve.

The signature half of that has a sharper edge. An ad-hoc signature is pinned to the
binary's hash, so every rebuild reads as a different app: the entry stays ticked in the
Accessibility list while granting nothing, and the keys go dead with no visible cause.
Signing with a certificate — any certificate, including a free `Apple Development` one —
gives one identity that survives rebuilds, which is why the build script prefers it.

After a switch between signing identities, clear the stale entry before relaunching:

```sh
tccutil reset Accessibility com.interversehq.BetterFinder
```

The first menu line reports the truth about permission; when it says the app needs
Accessibility while the checkbox is ticked, that mismatch is what you are looking at.

## Menu bar

- **F2 renames the selection** — toggle
- **Return opens the selection** — toggle
- **Backspace goes to the enclosing folder** — toggle
- **Hyper key launches apps** — toggle
- **Pause / Resume** — leaves the tap installed, passes everything through untouched
- **Settings…**
- **Launch at Login**
- **Open Accessibility Settings…** — shown only while permission is missing

The icon dims while paused or unpermitted, and the first menu line reports current state.

## Settings window

Launching the app while it is already running opens its settings window: the same switches
as the menu, plus **Show in the menu bar** and a Quit button.

That reopen is the only way back once the menu bar icon is hidden, which is why the window
carries Quit as well — with no icon and no Dock tile, there would otherwise be nothing left
to click. Opening the app from Spotlight, Finder or `open -a "Better Finder"` all reopen it.

Both surfaces read the same settings and refresh from a change notification, so a switch
flipped in one is already flipped in the other.

The window shows itself on the first launch after installing, and never again on a launch.
That avoids having to tell a launch the user made apart from the one macOS performs at
login or after a restart -- the relaunch after a restart carries no marker saying so, and
guessing wrong puts a window on screen at every startup. A launch also arrives with a reopen
event of its own, so any reopen landing in the first seconds of the app's own launch is
ignored: asking for the window takes an app that is already running.

## Design notes

**Escape is deliberately not intercepted.** Finder already cancels a rename and dismisses
sheets on `Escape`. It only needed handling under Karabiner because that setup had to clear
its own tracking variable — an artifact of the workaround, not a Finder behaviour worth
fixing. Reading UI state live means there is nothing to reset, so `Escape` is left alone
rather than round-tripped through an event tap for no reason.

**Every rewrite lands on a real Finder command.** `Return` becomes `⌘O` (File ▸ Open), `F2`
becomes `Return` (Finder's own rename key), and `Backspace` becomes `⌘↑` (Go ▸ Enclosing
Folder), so the app never invents behaviour. With nothing selected, `⌘O` harmlessly does
nothing, which beats the default of opening a rename field on empty space. `⌘Backspace`
keeps meaning Move to Trash: any of Command, Control, Option or Shift makes the tap stand
aside.

**One tap, not two.** The Hyper key and the Finder keys share a single `CGEventTap`. Each
session tap is a separate Accessibility grant, a separate chance to be torn down for running
long, and the order between two of them is defined nowhere. Hyper reads first, because while
it is held it claims the whole keyboard and it answers to no particular app; the Finder rules
see only what is left.

**The tap runs on its own thread.** macOS disables an event tap that takes too long to
return. On the main run loop, any UI hitch would delay keystrokes and eventually kill the
tap; on a dedicated thread it is insulated from the rest of the app. Accessibility queries
additionally carry a 150 ms messaging timeout, and the ancestor walk stops at the enclosing
window, so a wedged Finder can't stall the keyboard.

**Failures pass keys through unchanged.** If an Accessibility query errors, the app returns
the original event untouched rather than rewriting it on incomplete information — the worst
case is Finder's stock behaviour, never a swallowed keystroke. Taps disabled by timeout are
re-armed automatically instead of going silently dead.

## Known limitations

- If your function-key row is set to hardware controls, bare `F2` is a brightness key and
  never reaches any app. Press `Fn+F2`, or turn on "Use F1, F2, etc. keys as standard
  function keys" in Keyboard settings. `Fn+F2` is explicitly supported.
- With a Quick Look preview open, `Return` opens the file in its default app.
- Held-down `Return` or `Backspace` fires once; autorepeat is dropped rather than reopening
  the file or climbing the tree repeatedly. A Hyper shortcut held down fires once for the
  same reason: repeating it would activate and hide the same app about thirty times a second.
- A keyboard that resolves its own Caps Lock hold in firmware never sends the hold to the
  Mac, so the Hyper key cannot see it. Configure that keyboard to send F18 on hold instead,
  and leave it out of the remap.
- Bindings are stored by bundle identifier. A shortcut pointing at an app that has since been
  removed does nothing rather than reporting it.

## Uninstall

Quit from the menu bar or the settings window, delete the app, and remove its entry from
the Accessibility list.
Settings live in `~/Library/Preferences/com.interversehq.BetterFinder.plist`. If the Hyper
key was on, quit the app before deleting it so the Caps Lock mapping is put back, or run the
`hidutil` command above.
