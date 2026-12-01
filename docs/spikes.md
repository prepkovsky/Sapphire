# Spikes

Short experiments that prove or rule out the risky parts of Sapphire before anything is built on them.

## Spike L: widgets on the lock screen

**Result: works. Go.** · 2026-12-01 · macOS 27.2.1 · Apple M4 MacBook, built-in display only · Debug build, signed to run locally, Hardened Runtime

**How it works:** `LockScreenSpace` (in `SkyLightBridge`) creates a private SkyLight space at absolute level 400, which is drawn above the lock screen (level 300). When the screen locks, a borderless `NSPanel` that can never become key is moved into that space. The panel is closed on unlock.

| Check | Result |
|---|---|
| SkyLight loads and the space is created | ✅ |
| The panel appears on lock | ✅ about 0.05 s after the lock notification |
| Clicks work while locked | ✅ 6 of 6 taps registered |
| Typing the password is unaffected | ✅ |
| The panel disappears on unlock | ✅ within a few milliseconds |
| Frosted background (behind-window blur) | ✅ reported by eye |
| A crash while locked leaves the lock screen working | ✅ the panel vanished and unlocking worked |
| The panel keeps redrawing while locked (ticking clock) | ❓ not confirmed |
| Display sleep and wake while locked | ⏳ not tested yet |
| Screen saver | ⏳ not tested yet |
| Multiple displays | ⏳ needs a second display |
| Fast user switching | ⏳ not tested yet |
| macOS 14 | ⏳ needs a virtual machine |
| Signed and notarized build | ⏳ Spike N |

**Findings:**
- `SLSSpaceSetAbsoluteLevel` returns 0. `SLSShowSpaces` and `SLSSpaceAddWindowsAndRemoveFromSpaces` return non-zero values (79839232 and -1342177280) even though they work, so their return values can't be used to detect failure. M1 needs another check, for example whether the panel is actually on screen after locking.
- Lock and unlock notifications arrive reliably when they're observed with `.deliverImmediately`, even though a menu bar app is never the active app.

**Run it again:** build the Debug configuration, launch the app outside Xcode (the debugger would hold the app open during the crash test), turn on ✨ → Developer → Lock Screen Test, and lock with ⌃⌘Q. Read the log with:

```sh
log show --last 1h --style compact --predicate 'subsystem == "dev.patrikrepkovsky.sapphire"'
```
