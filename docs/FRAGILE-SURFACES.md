# What breaks when macOS changes

Most of this app rests on documented API. Five things do not, and those are the ones that go
wrong after a system update. Each entry below says what it depends on, what was actually
measured and when, the symptom when it stops working, and how to measure it again.

Everything here was measured on **macOS 27.0 (Darwin 27)**, August 2026, on an Apple Silicon
MacBook with the internal keyboard and a Wooting 80HE.

Ranked by how likely each is to break, most fragile first.

---

## 1. Overlay detection — `Sources/BetterKeys/Spaces/OverlayDetector.swift`

**Depends on:** which process draws Mission Control, and on which window layer.

**Measured:** `WindowManager` owns on-screen windows at layers 14 and 19 for as long as
Mission Control is up, and owns nothing at or above layer 14 otherwise. Layer 0 and 2 windows
come and go under the same owner, which is why the check is a threshold (`>= 14`) and not an
equality.

**The trap already hit once:** layer 19 **drops out for roughly a tenth of a second every time
the space changes inside Mission Control**. Layer 14 does not. Detecting on 19 produced a bug
that looked random — the overlay appeared on some space changes and not others — because the
overlay's own read-back happens 30–120 ms after a switch and sometimes landed inside that gap.
If this ever needs revisiting, prefer the layer that stays up, not the one that looks most
specific.

**Upstream got this wrong too:** the vendored engine looks for a *Dock* window on layer 18,
which is the shape Mission Control had on an older macOS. On 27 the Dock's layers never move.
`iss_set_overlay_detection_enabled` is deliberately left off for that reason.

**Symptoms when it breaks:** the space overlay shows up inside Mission Control with
"Show in Mission Control" unchecked; or, in the other direction, the overlay never appears at
all and swipes stop being intercepted, which is what happens if `WindowManager` starts owning
high-layer windows permanently.

**Known untested risk:** `WindowManager` is also Stage Manager's process. With Stage Manager
on, it may own layer 14+ windows all the time, and the detector would then report an overlay
forever. Never tested with Stage Manager enabled.

**How to measure again:** run the probe (below) logging, every 100 ms, the owner and layer of
every on-screen window, plus the current space index. Open Mission Control, change spaces
inside it in both directions, close it. Log only on change or the output is unreadable.

---

## 2. Synthetic swipe injection — `Sources/SpaceKit/` (vendored)

**Depends on:** posting a `CGEvent` carrying undocumented fields addressed **by number**, which
the Dock reads as a trackpad swipe. Fields: CGS event type 55, gesture HID type 110, swipe
motion 123, progress 124, position 125, velocity X 129 / Y 130, phase 132, phase alias 134,
zoom delta Y 138, source pid alias 169. Dock swipe HID type is 23, horizontal motion is 1.
Phases: began 1, changed 2, ended 4, cancelled 8.

**Measured:** works on 27.0, through the `iss_requires_event_augmentation` path, which is gated
on `kern.osproductversion` major >= 27 and serialises the event to attach a raw IOHID payload.
That path exists *because* 26 → 27 broke the simpler one. Expect 28 to break it again.

**Symptom when it breaks:** shortcuts are swallowed and nothing moves. `iss_switch_to_index`
may still return `true`.

**Where to look first:** upstream, <https://github.com/jurplel/InstantSpaceSwitcher>. This is a
verbatim copy of its `macos-27` branch — fix it there and re-copy rather than editing here.
`ISS_FORCE_EVENT_AUGMENTATION=1` or `=0` forces the augmentation path either way for testing.

**The trap already hit once, and it costs an hour every time:** these events are **only
delivered from a running run loop**. A test that posts one and then sleeps reports success and
moves nothing. Anything testing this needs `NSApplication.shared.run()`, and any caller on a
background thread — the event tap runs on its own — must hop to the main queue first.

---

## 3. Space enumeration — `Sources/BetterKeys/Spaces/SpaceLocator.swift`

**Depends on:** three SkyLight symbols resolved by `dlsym` at run time:
`SLSMainConnectionID`, `SLSCopySpacesForWindows`, `SLSCopyManagedDisplaySpaces` (the older
`CGS…` spellings are tried as a fallback). No TCC grant is needed for any of them.

**Measured:** on a single display with three spaces, `SLSCopyManagedDisplaySpaces` returned
ids `[1, 4, 5]` in order; `SLSCopySpacesForWindows` correctly placed GoLand on 5 and VS Code
on 4. Window ids come from the public `CGWindowListCopyWindowInfo`, filtered to layer 0.

**The rule that must not drift:** the index is the position in the `Spaces` array of the
display **under the cursor**, counting every entry carrying an `id64`. That is exactly how the
vendored engine counts, and `iss_switch_to_index` is given that index. Count differently — by
`ManagedSpaceID`, or across all displays, or filtering full-screen spaces — and the jump lands
on the wrong space while looking entirely reasonable.

**Symptom when it breaks:** `SpaceLocator.isAvailable` goes false and the features hide
themselves, which is the designed failure. A silent wrong answer would show up as Hyper
shortcuts jumping to the wrong space.

---

## 4. Caps Lock → F18 — `Sources/BetterKeys/Hyper/CapsLockRemap.swift`

**Depends on:** `/usr/bin/hidutil` accepting `UserKeyMapping` with `--matching`.

**Measured:** mapping HID usage `0x700000039` to `0x70000006D` turns Caps Lock into an ordinary
key with a real keyDown/keyUp pair (key code `0x4F`), measured at 111 ms for a tap against
1391 ms for a hold. Without it there is nothing to measure: Caps Lock emits a single
`flagsChanged` per press and **nothing on release**.

`IOHIDDeviceSetProperty` for the same key returns `true` and silently does nothing — do not be
tempted back to it. Shelling out is the only thing that works.

**Symptom when it breaks:** Hyper does nothing, and Caps Lock may be left inert. Recover with
`hidutil property --set '{"UserKeyMapping":{}}'`.

---

## 5. Caps Lock lock state — `Sources/BetterKeys/Hyper/CapsLockState.swift`

**Depends on:** `IOServiceOpen` on `IOHIDSystem` with `kIOHIDParamConnectType`, then
`IOHIDGet/SetModifierLockState`. No TCC grant.

**Measured:** eight set-and-read-back cycles all correct, with the physical LED confirmed to
follow. This is the least fragile of the five — it is old, stable API — but it is also the one
whose failure is most confusing, because a short tap would stop producing a Caps Lock while
everything else kept working.

---

## The probe recipe

Measuring any of this needs a process that macOS trusts. The trick is that a throwaway app can
inherit this app's Accessibility grant, because TCC matches on the code signature's designated
requirement — bundle identifier plus certificate, no path.

1. Build a scratch binary, bundling any vendored C you need.
2. Wrap it in a `.app` whose `CFBundleIdentifier` is `com.interversehq.BetterFinder` and whose
   `Info.plist` sets `LSUIElement`.
3. `codesign --force --sign "Apple Development: …"` with the same identity the build script
   picks.
4. Launch with **`open -n`** — the `-n` matters, since the identifier is shared with the real
   app and LaunchServices would otherwise just reopen that one.
5. Construct `NSApplication.shared` and **call `app.run()`**. Log to a file, not stdout.

Skipping step 5 is what produced an hour of wrong conclusions: without a run loop the
Accessibility queries come back empty and posted events are never delivered, so everything
looks broken when only the harness is.

Running the binary straight from a shell does not work either: the work is attributed to the
terminal, which has no Accessibility grant of its own.
