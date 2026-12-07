# Sapphire

A free, open-source macOS menu bar app that puts customizable widgets on the lock screen and the desktop. Now Playing came first; the catalog now has 21 widgets in five categories (Music, Time, At a Glance, Your Mac, Personal).

## Stack

- SwiftUI for views, AppKit for windows and the menu bar. macOS 14+ deployment target, built with Xcode 27. Guard newer APIs with `#available` (for example Liquid Glass on macOS 26).
- **Swift 6** language mode. The app target uses **default MainActor isolation** and approachable concurrency (set in build settings). Package modules keep the Swift 6 defaults.
- Menu bar agent (`LSUIElement`), **not sandboxed**, distributed outside the Mac App Store.
- No third-party dependencies yet. The planned ones are `mediaremote-adapter`, `Sparkle` and `SkyLightWindow`. Don't add others without asking.

## Build

```sh
xcodebuild -project Sapphire.xcodeproj -scheme Sapphire -configuration Debug build
```

Run the unit tests (Swift Testing):

```sh
swift test --package-path Packages/SapphireKit
```

Check the project rules below that can be checked by reading the code (private APIs in their modules, no dialogs or permission prompts where widgets show, never-key widget windows, debug tools compiled out, no unagreed dependencies):

```sh
swift scripts/check-rules.swift
```

CI (`.github/workflows/build.yml`) runs that check and the tests and builds Debug and Release on every push to `main` and every pull request, on GitHub's `xcode-27` runner with Xcode 27.2. Warnings fail it, as errors. When the project moves to a newer Xcode, update `DEVELOPER_DIR` there too. GitHub's Apple Silicon runners are often all taken (since November 2026); a build that no runner picked up fails before its first step, and `retry.yml` starts it again, up to 5 attempts. It hears of a failed build when the build finishes and from the build's own `retry` job, and looks at each attempt once. A build that ran and failed is never retried, so a red build that shows steps is a real failure.

## Project layout

```
Sapphire/                 App target
├── App/                  Entry point, menu bar, AppServices (everything the app runs), WidgetServices (what widgets read from the environment), LaunchAtLogin, AppDelegate (files opened from the Finder), CostLog (what Sapphire cost while unlocked, locked and with the screen off, written to the log at each change), NowPlayingCheck (when to run the adapter's own test, so the menu can say if macOS blocks it)
├── Surfaces/             Lock-screen and desktop hosting: LockScreenHost (and arranging on the lock screen), DesktopHost, IslandHost (Now Playing floating under the menu bar, or wherever it's dragged, over every window, in a theme of its own; a click opens the playing app, and it steps aside while that app is in front. Also a note pinned from the menu, written and edited on the island itself, in an IslandPanel that takes the keyboard only then and never while locked; while both have something to show, a blue button in the corner switches between them), WidgetPanel, LayoutModel (edits go to a `LayoutTarget`: a surface's shared layout, or what one display shows; each is kept to undo as a `LayoutEdit`, which names it and says which changes run together, such as a slider dragged), ScreenGeometry (displays by UUID), LockStateMonitor (locked, and whether the screen can be seen)
├── Editor/               The editor window (its delegate gives ⌘Z the layouts' undo, or a text field's while typing): surfaces and widget library, canvas (free placement with alignment guides; the arrow keys nudge the selected widget), the display bar over it (which display it shows, and whether that display has widgets of its own), inspector with the surface's theme (ThemeSettings, ThemeLibrary) and each widget's settings (WidgetOptionsSections), importing and exporting setups and themes (Sharing, ImportSheet), and the built-in setups to start from (SetupGallery). EditorStyle (minimal, standard, maximal, picked at the top right) decides how much it shows: put explanations under settings in `Explanation`, which the minimal style hides
├── Settings/             Settings window: General (open at login), lock screen and desktop previews and switches, the island, its look (a theme, with the editor's background, shape and text controls), its lyrics (off by default, as they're looked up on LRCLIB) and its bass chart (which asks macOS to let Sapphire hear what the Mac plays), About
├── Developer/            Debug-only test tools (lock screen, now playing and desktop tests, EditorSnapshot to save the editor as a PNG without a screenshot, IslandSnapshot to do the same for the island, in any theme, or its Settings tab, or to click, drag or switch it, or pin, type and edit a note on it (typing takes the keyboard from whoever is using the Mac), PretendDisplay to list a second display in the editor); wrapped in #if DEBUG
└── Assets.xcassets
Packages/SapphireKit/     Local Swift package: one library per module
├── Sources/SapphireCore  Shared models: surfaces, free placement (SurfaceLayout, LayoutSpace, guides), displays with widgets of their own (DisplayLayout, LayoutTarget), backgrounds and themes (Theme, saved as .sapphiretheme files by ThemeStore), setups (.sapphiresetup files), a picture's colour (DominantColor), layouts.json and its migrations, and which changes undo takes back together (UndoCoalescing)
├── Sources/NowPlayingKit Now-playing sources, the track model and NowPlayingState, shared by widgets; BassMeter (the bass of what the Mac plays, through a Core Audio process tap, macOS 14.2+) and BassAnalyzer (its maths)
├── Sources/SapphireWidgets The SapphireWidget protocol (each widget has a symbol and a colour), the widget catalog, built-in widgets and their services, WidgetView (draws a widget in its theme), the islands (IslandCard, which Now Playing's and the pinned note's share, NowPlayingIsland, NoteIsland and its PinnedNote), IslandPlacement (where the island goes on a display, and where a drag can take it), ThemeColors (tints from the wallpaper or artwork), SetupSharing (what a setup passes on) and BuiltInSetup (the setups Sapphire comes with, tested to fit screens from 13 to 27 inches)
├── Sources/SkyLightBridge Private SkyLight calls for the lock screen (runtime-loaded, fail-soft)
└── Tests/                Unit tests, one target per module
Vendor/mediaremote-adapter/ Upstream adapter source, unchanged; built by the MediaRemoteAdapter target, and its test client by MediaRemoteAdapterTestClient (into Contents/Helpers)
docs/                     Developer docs: spike results in docs/spikes.md, and docs/lock-screen-checklist.md to go through before each release
scripts/check-rules.swift The project rules check, run by CI
scripts/cost-report.swift Adds up CostLog's entries: CPU and memory per state, over the last day or as given (`swift scripts/cost-report.swift 3d`)
```

- `Sapphire/` is an Xcode **synchronized folder**: new files and folders inside it are picked up automatically. Don't edit `project.pbxproj` to add source files.
- Only edit `project.pbxproj` for build settings or package changes, and keep edits minimal.
- `Sapphire-Info.plist` holds only what build settings can't say (the setup and theme file types). Xcode merges it into the Info.plist it generates.
- New modules go into `Packages/SapphireKit/Package.swift` as a new library and target. Link them to the app in the project's package products.

## Rules that keep the app safe

- **Private APIs stay in their own module.** SkyLight (lock screen) goes in `SkyLightBridge`, MediaRemote (now playing) in `NowPlayingKit`. Load symbols at runtime and fail soft: if something is missing, turn the feature off and say so. Never crash.
- **Never link or load `MediaRemoteAdapter.framework` in the app.** It's only embedded, for `/usr/bin/perl` to load: it runs setup code on load and exits its process if MediaRemote is unavailable.
- **Never get in the way of unlocking.** Lock-screen windows never become key or take focus, never cover the password field, avatar or system clock, and never show alerts or dialogs while the screen is locked.
- **Privacy on the lock screen.** Every widget respects its `PrivacyLevel`. Personal data (location, calendar names, accounts) is never written into exported themes or setups.
- **Setups pass on nothing personal, and turn nothing on.** A widget whose options hold something of the person's (a place, text, a list, photos) leaves it out in `SapphireWidget.shared(_:)`, which runs on export and again on import. One that sends anything off the Mac says so in `onlineService(for:)` and `offline(_:)`: a setup from someone else leaves that off unless ticked in the import sheet. Imported widgets take each widget's own lock screen privacy.
- **Some widgets stay off the lock screen.** A widget lists the surfaces it allows (`SapphireWidget.surfaces`); Shortcuts is desktop only, since anyone at the Mac could run them. The editor, `LayoutModel` and `LockScreenHost` all check it. For the same reason, widgets that change the user's own data, such as ticking off a reminder, do it only on the desktop (`WidgetContext.surface`).
- **Permissions are asked for from the editor or Settings only.** Calendars (Up Next) and Reminders are requested by a button in the inspector, never by a widget, which may be on the lock screen. Both need only the `com.apple.security.personal-information.calendars` entitlement, since EventKit keeps them in one database, plus a usage description each. System Audio Recording, for the island's bass chart, is asked for by its switch in Settings; `BassMeter` listens to nothing until then, and a refused tap only hears silence, which is how Settings can tell. Photos are copied into Sapphire's own folder when chosen, so the Photo Frame never reads the user's folders.
- **Stay light.** Only the visible surface renders. No polling timers: extrapolate from the last sample (see `NowPlayingSnapshot.elapsed(at:)`). What has no notifications (system stats, top apps, accessory batteries, weather) is sampled on an interval only while a widget showing it is on screen, through the service's `beginUse`/`endUse`. Stop work when nothing can be seen: while the display sleeps, the screen saver runs or another user has the Mac (`LockStateMonitor.isScreenVisible`). A closed `WidgetPanel` drops its views, so what its widget started stops even if something still holds the window. A tint from the artwork keeps now playing running only while a widget with it is on screen, and colours are worked out once per picture (`ThemeColors`). The island keeps now playing running while it's on and the screen can be seen, and its bass chart listens only while it's shown and music plays; Core Animation moves the bars, so SwiftUI doesn't redraw 30 times a second. Check the cost with `scripts/cost-report.swift` after a day of use, and with Instruments' Time Profiler on a Release build (`xcrun xctrace record --template 'Time Profiler' --attach <pid>`).

## Conventions

- Match the existing code style. Keep comments sparse; explain *why*, not *what*.
- `@Observable` models and services, injected through the SwiftUI environment.
- Use Swift concurrency (`async/await`, `AsyncStream`) rather than completion handlers.
- Unit test logic that doesn't need the system (models, coding, maths, layout) with Swift Testing in the package.
- Don't use `@unchecked Sendable` or `nonisolated(unsafe)` to silence concurrency errors without explaining why it's safe.

## Working in this repo

- Work in small stages. Build after each change and make sure there are no new warnings.
- If a requirement is unclear, ask before starting.
- Commit or push only when asked.
- For commit messages, use the `commit-message` skill if it's available, unless told otherwise. Without it: short imperative subject, blank line, brief body.
