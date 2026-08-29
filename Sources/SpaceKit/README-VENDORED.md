# SpaceKit — vendored from InstantSpaceSwitcher

The space-switching engine, copied from https://github.com/jurplel/InstantSpaceSwitcher
(MIT, © 2026 jurplel — see `LICENSE-InstantSpaceSwitcher.txt`).

Copied rather than depended on, so Better Keys builds and runs with no second project on the
machine. The cost of that choice is drift: this is the half that breaks between macOS
releases — the `iss_requires_event_augmentation` path exists because macOS 27 changed how the
Dock reads a synthetic swipe — so when it breaks, upstream is the place to look first.

Copied verbatim on 2026-08-29 from the `macos-27` branch. Keep it that way: fix bugs upstream
and re-copy, rather than editing here, or the next re-copy silently drops the fix.
