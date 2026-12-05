# Lock screen checklist

Go through this before every release, and after any change to `LockScreenHost`, `LockStateMonitor`, `WidgetPanel` or `SkyLightBridge`. The lock screen is where Sapphire can do the most harm: if it gets in the way of unlocking, someone can't get into their Mac. Write down the Mac, the macOS version and the build at the top of each run, and anything that isn't as described.

Use a Release build, launched from the Finder rather than Xcode (the debugger holds the app open, which hides a crash). Debug builds have the tools under ✨ → Developer, and the crash test needs one. Lock with ⌃⌘Q. Read what happened with:

```sh
log show --last 1h --style compact --predicate 'subsystem == "dev.patrikrepkovsky.sapphire"'
```

Set up first: a few widgets on the lock screen, including Now Playing (with something playing), Up Next, Reminders and a Photo Frame, so the privacy checks have something to hide.

## Unlocking is never in the way

These come before everything else. If any fails, the release stops.

- [ ] **Typing the password works** straight after locking, with no click first, and Touch ID unlocks as usual.
- [ ] **No widget covers** the clock, the avatar, the name or the password field, on every display. The editor won't place one there; check that the real lock screen agrees.
- [ ] **Clicking a widget doesn't take the keyboard.** Click a few widgets' buttons (play/pause, a habit) while locked, then type the password: it goes into the password field.
- [ ] **Nothing pops up while locked**: no alert, permission prompt, update window or sheet. Run `sleep 15; open ~/Desktop/Some.sapphiresetup` in Terminal and lock before it fires: the import sheet waits for unlocking.
- [ ] **A crash leaves the lock screen working.** Debug build: ✨ → Developer → Crash in 20 Seconds, lock, wait. The widgets vanish and unlocking works.
- [ ] **Arranging is safe.** Turn on Arrange on the Lock Screen and lock: widgets can be dragged, the guides draw, and clicks outside a widget reach the login. Unlock: the switch has turned itself off, and the widgets are where they were dropped.

## Showing and hiding

- [ ] The widgets appear within a moment of locking, and the log says `Showing N widgets` with no `aren't on screen` error after it.
- [ ] They disappear on unlock (log: `Widgets hidden`), and the desktop's come back if desktop widgets are on.
- [ ] Turning lock screen widgets off in the menu means nothing shows on the next lock.
- [ ] Widgets that can't go on the lock screen (Shortcuts) aren't shown, even when `layouts.json` lists one there.
- [ ] The look matches the editor: theme, each widget's own background, corners and shadow, monochrome, and colour from the wallpaper or the cover.
- [ ] Things keep moving while locked: the clock ticks, Now Playing's progress bar moves and its buttons work.

## Privacy

- [ ] **Up Next** shows times and **Reminders** due dates, with no titles or list names, unless set to show everything.
- [ ] **Photo Frame** isn't on the lock screen unless set to show.
- [ ] A widget set to Nothing isn't shown, and one set to the middle way shows only what its picker says (Now Playing: "Playing" with no title or artwork).

## Sleep, screen saver and other users

- [ ] **Display sleep while locked:** lock, let the display turn off (about 30 s), wake it. The widgets are back within a moment.
- [ ] **Sleep while locked:** close the lid or choose Sleep, wake, unlock. Nothing is left on screen, and the log shows the widgets hidden and shown around the wake.
- [ ] **Screen saver** (on a Mac that uses one): the widgets hide while it runs and come back after it.
- [ ] **Fast user switching** (with a second account): switch to the other user. Sapphire's widgets aren't on their lock screen or desktop; switch back and they're as before.

## Displays

Needs a second display.

- [ ] Each display shows its widgets when locked: its own if it has them in the editor, the shared ones otherwise.
- [ ] None covers the login on either display, whichever one it's shown on.
- [ ] Arranging works on the second display's lock screen, and a widget dropped there is saved to that display (its own widgets if it has them, the shared ones otherwise).
- [ ] Unplug the display while locked, then unlock: no widget is left behind, and the other display's are fine. Plug it in again and lock: its widgets are back.
- [ ] A display arranged differently (above, or to the left) gets its widgets on it, not shifted onto the other.

## Cost

- [ ] Use the Mac as usual for a day, with a few locks and some time asleep, then run `swift scripts/cost-report.swift 1d`. The budget (PLAN.md 3.5): about 0% CPU while locked with nothing changing, under 1% with widgets that update every few seconds (System, Top Apps), nothing while `off`, and under 100 MB.
- [ ] Nothing keeps running after unlock: the now-playing adapter stops when no widget shows it (`ps -ax | grep mediaremote-adapter`).

## Failing safely

- [ ] **macOS 14** (in a virtual machine): widgets show while locked, or the menu says why they can't.
- [ ] **A signed, notarized build** behaves like a local one (Spike N).
- [ ] If SkyLight can't be used, the menu says lock screen widgets aren't available, and the desktop keeps working.
- [ ] **Now Playing check:** with a Now Playing widget set up, the log says `Now playing check: works` about 10 s after launch, once with something playing and once with every player quit (the test client then poses as a player for a moment). Anything else means the menu is about to say Now Playing isn't working: find out why before the release.
