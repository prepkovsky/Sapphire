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
| The panel keeps redrawing while locked | ✅ seen in Spike B: lyrics scrolled and the progress bar moved |
| Display sleep and wake while locked | ✅ seen in the app's log (2026-12-03): the Mac slept locked for 2 h 20 min; on waking, the widgets were shown within a millisecond of the wake notification and confirmed on screen, and hidden on unlock. 21 display sleeps and wakes in three days, none with a widget missing |
| Screen saver | ⏳ never ran on the test Mac: three days of logs have 157 locks and no screen saver start, so a plain lock doesn't start it. Since 2026-12-03 both surfaces hide while it runs (`com.apple.screensaver.didstart` / `didstop`), checked by posting those notifications; still to see on a Mac that uses one |
| Multiple displays | ⏳ needs a second display |
| Fast user switching | ⏳ the test Mac has one account. Since 2026-12-03 both surfaces hide while another user has the Mac (`NSWorkspace.sessionDidResignActiveNotification`), and the lock state is read again on coming back, in case it changed meanwhile |
| macOS 14 | ⏳ needs a virtual machine |
| Signed and notarized build | ⏳ Spike N |

**Findings:**
- `SLSSpaceSetAbsoluteLevel` returns 0. `SLSShowSpaces` and `SLSSpaceAddWindowsAndRemoveFromSpaces` return non-zero values (79839232 and -1342177280) even though they work, so their return values can't be used to detect failure. M1 needs another check, for example whether the panel is actually on screen after locking.
- Lock and unlock notifications arrive reliably when they're observed with `.deliverImmediately`, even though a menu bar app is never the active app.

**Run it again:** build the Debug configuration, launch the app outside Xcode (the debugger would hold the app open during the crash test), turn on ✨ → Developer → Lock Screen Test, and lock with ⌃⌘Q. Read the log with:

```sh
log show --last 1h --style compact --predicate 'subsystem == "dev.patrikrepkovsky.sapphire"'
```

## Spike A: reading what's playing

**Result: works. Go.** · 2026-12-01 · macOS 27.2.1 · Debug build, signed to run locally, Hardened Runtime

**How it works:** `MediaRemoteAdapterSource` (in `NowPlayingKit`) runs `/usr/bin/perl` with the bundled [mediaremote-adapter](../Vendor/mediaremote-adapter/README.md) script, which loads `MediaRemoteAdapter.framework` and streams one JSON line per change. Apple lets perl use MediaRemote because it's a platform binary. The framework is embedded in the app but never linked, so it never loads into Sapphire. `AdapterState` folds the lines into a `NowPlayingSnapshot`.

**Checked so far:**
- The embedded framework loads in perl, and `get` and `test` both work on macOS 27.2.1.
- `test` passes whatever `__CFBundleIdentifier` perl inherits (Terminal's, Sapphire's or none), so launching it from the app makes no difference.
- Cancelling the stream stops the perl process. If the adapter dies, the stream finishes and the exit status is logged.
- Netflix in Safari reports through `com.apple.WebKit.GPU` with `com.apple.Safari` as the parent app. It sends the title "Netflix", an empty artist and album, no position or duration, and only Play and Pause.
- Spotify sends everything the widget needs: title, artist, album, artwork, duration, position with a timestamp, and track number. It also offers TogglePlayPause, fast-forward and rewind, and SeekToPlaybackPosition. While paused it leaves out `playbackRate`, so `playing` is what decides; `AdapterState` already handles that.
- The adapter follows whichever app macOS treats as now playing. Switching between Spotify and Netflix moved the snapshot over within about a second each time.
- Netflix sends artwork but no position or duration, so the widget can't show progress for it.
- Buttons for commands a player doesn't offer are disabled, and the adapter refuses to send them. Netflix and YouTube offer no next or previous, which matches what Control Center's Now Playing shows for them.
- Zen reports as itself (`app.zen-browser.zen`), with no parent app; Safari reports through `com.apple.WebKit.GPU`. YouTube in Zen is unsteady: duration and position appear and vanish every second or two, and the artwork dropped out after a few seconds and didn't come back, possibly when an ad ended. After every seek, in either direction, Zen stops reporting position and duration until the next pause or play. YouTube in Safari keeps its position after seeking, so this is Zen's problem, not YouTube's. **For M1:** while the track stays the same, keep the last duration and artwork instead of flickering. After our own seek, show the target position until the player reports one, and keep the seek buttons enabled meanwhile.
- **Found 2026-12-06:** Spotify sometimes starts a new now-playing item (a new `contentItemIdentifier`) partway through a song, with the position back near the start, while the song plays on. Seen 1 s, 24 s and 50 s into songs, each time at 0.057–0.19 s. Spotify's own position (AppleScript's `player position`) carried on, but Control Center and every widget jumped back and stayed behind until the next pause, seek or track change, which put synced lyrics up to 50 s late. Spotify's back button also starts a new item, but at exactly 0. So `SnapshotSmoother` ignores a jump back to under 2 s on a new item of the same track, unless it's to exactly 0, the song was near its end (repeat one) or Sapphire just sent Previous.
- Updates are cheap: a play or pause costs one or two lines, and nothing arrives while nothing changes.
- **For M1:** quitting or killing Sapphire leaves its perl process running, adopted by launchd, until the next change in what's playing makes its write fail. Stop the adapter when the app quits, and clear out orphans from earlier runs at launch.
- **Bug found and fixed:** reading the adapter's stdout and stderr with `FileHandle.bytes` deadlocked as soon as artwork filled the 64 KB pipe, because those reads block and one silent pipe stalled the other. `FileHandle.chunks` (in `LineReader.swift`) uses `readabilityHandler` instead. Don't go back to `bytes.lines` for pipes.

| Player | Title, artist, album | Artwork | Position and duration | Play/pause | Next/previous | Seek |
|---|---|---|---|---|---|---|
| Spotify | ✅ all three | ✅ 37 KB | ✅ matches the player | ✅ | ⏳ offered, not tried | ✅ ±15 s |
| Music | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ |
| YouTube in Safari | ✅ | ✅ 250 KB | ✅ duration drops out for a second now and then | ✅ | ❌ offers skip forward and back instead | ✅ ±15 s, position stays |
| YouTube in Chrome | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ |
| YouTube in Arc | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ |
| YouTube in Zen (Firefox engine) | ✅ | ⚠️ 41 KB, then dropped out | ⚠️ comes and goes | ✅ | ❌ not offered | ⚠️ works, then the position is gone |
| Netflix in Safari | title only | ✅ 19 KB | ❌ none | ✅ | ❌ not offered | ❌ not offered |
| TV app | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ |
| Podcasts | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ |
| VLC | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ |
| IINA | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ |

**Not tested yet:** Music, the TV app, Podcasts, VLC, IINA, Chrome, Arc; Spotify's next and previous. None of these block M1: they all go through the same adapter, and the AppleScript fallback covers Spotify and Music if it ever breaks.

**Run it again:** build the Debug configuration, open ✨ → Developer → Now Playing Test…, and play something in each app. The window shows what arrives and has the controls. It listens only while it's open. The log records which fields each player sends (names only, no titles) and the result of every command:

```sh
/usr/bin/log show --last 1h --style compact --predicate 'subsystem == "dev.patrikrepkovsky.sapphire"'
```

## Spike W: widgets on the desktop

**Result: works, with one layer. Go.** · 2026-12-01 · macOS 27.2.1 · 14-inch MacBook, built-in display · Debug build

**How it works:** `DesktopTest` puts borderless `NSPanel`s that never become key on every display, with `[.canJoinAllSpaces, .stationary, .ignoresCycle]`. On macOS 27 the wallpaper (drawn by WindowManager) is at window level −2147483624, the desktop level is one above it, and Finder's desktop icons are at the desktop icon level, −2147483603. One panel sits at the desktop level, behind the icons, and one just above the icons.

| Check | Result |
|---|---|
| Clicks on a panel behind Finder's icons | ❌ never arrive: Finder's icon layer covers the whole desktop and takes them |
| Clicks on a panel just above Finder's icons | ✅ |
| Full-screen apps | ✅ cover the panels, which don't get in the way |
| On every Space | ✅ on the Space being shown after each of 8 switches (logged); the frosted background goes dark for a moment during the switch |
| Mission Control | ✅ the panels stay where they are |
| Show Desktop | ✅ the panels don't move while windows slide away |
| Stage Manager | ⏳ not tested; not used on the test Mac |
| Multiple displays | ⏳ needs a second display |

**Decision:** desktop widgets go just above Finder's icons and behind every app window. There's no layer to choose, and a widget covers any desktop icon under it. Widgets floating above app windows aren't planned.

**Run it again:** build the Debug configuration, turn on ✨ → Developer → Desktop Test, and move windows aside to see the panels at the top left. Switching Spaces is logged, with whether each panel is on the Space being shown.

## Spike B: full-screen artwork on the lock screen

**Result: possible, but dropped.** · 2026-12-01 · macOS 27.2.1 · 14-inch MacBook, built-in display · Debug build

The idea was to fill the lock screen with the playing track's artwork, as an iPhone does, with the clock and the login on top. Nothing can be drawn between the lock screen's wallpaper and its clock and login, so a full-screen look has to cover them and leave a see-through hole for the login, and the real wallpaper shows through that hole. None of the looks below was good enough, so Now Playing stays a widget, the way WidgetScreen does it. The test tool was removed along with the idea; this section is the record.

**How the lock screen is built** (window list taken 4 s after locking): loginwindow draws a 30000 × 30000 pt background window at window level 2001, and above it a full-screen window at 2004 with the clock, macOS's own Now Playing controls, the avatar and the password prompt. App windows stay listed as on screen underneath, but aren't shown.

**Where a window can go:**

| Setup | Result |
|---|---|
| In our SkyLight space at level 400 (as in Spike L), window level top or 2002 | Covers everything, clock and login included |
| In our SkyLight space at level 300 (the lock screen's own), window level top or 2002 | Covers everything |
| In our SkyLight space at level 299, window level 2002 | Not shown |
| Ordinary window (no SkyLight space), window level top, 2002 or 2003 | Not shown; it flashes for a moment while the screen locks |

A window is either above the whole lock screen or not shown. The window level makes no difference inside our space.

**Looks tried** (judged from photos of the real lock screen):
- Artwork across the screen, fading out toward the bottom: the fade showed a band of the real wallpaper and half-covered macOS's Now Playing controls.
- Sapphire's own clock over the system one: lines up cleanly, nothing of the system clock shows through.
- Sapphire's own Now Playing card over macOS's: hides it, as long as the window is fully opaque there. macOS's controls sit about 220–365 pt from the bottom of this display.
- A soft see-through oval over the avatar and password prompt, which sit about 50–165 pt from the bottom: works, but the wallpaper inside it looks like a hole.
- A gradient from the cover's colors (the average of each cell in a 4 × 4 grid, drawn as a mesh gradient), with the cover on the left and synced lyrics on the right: the best looking, but it still needs the oval or a band.
- Covering the login until the keyboard or trackpad is touched: works (`HIDIdleTime` from `IOHIDSystem` keeps updating while locked), but it hides the password field, which breaks the rule in `AGENTS.md`.
- A panel between the system clock and the avatar: needs no tricks, but isn't full screen.
- Not tried: swapping the wallpaper while locked. `NSWorkspace` can't restore a wallpaper from Photos or another dynamic source (`desktopImageURL` returns `DefaultDesktop.heic` for it), so Sapphire would have to edit macOS's private wallpaper settings.

**Findings that matter for the widgets:**
- macOS turns the display off about 30 s after locking if nothing is touched. A `PreventUserIdleDisplaySleep` power assertion keeps it on, and macOS grants it while locked.
- Windows in our space keep redrawing while locked: lyrics scrolled and the progress bar moved.
- Spotify's artwork is 600 × 600 px (166 KB): plenty for a widget, soft across the whole screen.
- [LRCLIB](https://lrclib.net) had synced lyrics for both songs tried, and lines kept time with the music using the snapshot's extrapolated position. Useful for the lyrics widget planned after 1.0. A lookup sends the track's title, artist, album and length to LRCLIB, so it should be opt-in.
