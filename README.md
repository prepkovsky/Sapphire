# Sapphire

Free, open-source widgets for your Mac's lock screen and desktop. The first one shows what's playing, whether it's Spotify, Apple Music, YouTube or something else.

## Features

- Widgets on the **lock screen** and the **desktop**, placed anywhere in an editor with alignment guides and undo. You can also drag them into place on the real lock screen, or remove them all at once to start over.
- 21 widgets, each with a few layouts per size:
  - **Music:** Now Playing (with artwork and controls) and Lyrics
  - **Time:** Clock, Date, World Clocks, Countdown, Year Progress and Focus Timer
  - **At a Glance:** Weather, Up Next, Reminders and Sun & Moon
  - **Your Mac:** Battery, Batteries (for accessories), System and Top Apps
  - **Personal:** Note, Quote of the Day, Photo Frame, Habits and Shortcuts
- A **Now Playing island**: a small bar under the menu bar, over every window, with the artwork, controls, a live bass chart and optional lyrics. Clicking it opens the app that's playing; drag it anywhere you like, and put it back with the button in its corner.
- A **pinned note** on an island of its own, from Sapphire's menu: write it, edit it, unpin it or delete it right on the island. While a song is playing too, a blue button in the island's corner switches between them.
- **Themes** for each surface: frosted or glass backgrounds, tints taken from your wallpaper or the song's cover, fonts, corners, shadows and monochrome. Any widget can have a look of its own.
- **Share** themes and whole setups as files, or start from one of 8 built-in setups.
- **Privacy on the lock screen**: choose how much each widget shows while the Mac is locked.
- Free, with no account and no tracking. Only two things go online: weather, from Open-Meteo, and lyrics, from LRCLIB. Neither runs until you add a widget that uses it or turn it on.

## How it works

macOS has no public API for drawing on the lock screen or for reading what other apps are playing, so Sapphire uses private macOS frameworks for both: SkyLight for the lock screen, and MediaRemote for now playing. A macOS update can change these frameworks. Sapphire keeps that code isolated, and if a feature stops working, it turns that feature off instead of breaking anything. Private APIs are also why Sapphire can't be on the Mac App Store.

Now playing comes from [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg (BSD 3-Clause), included in `Vendor/`.

The island's bass chart listens to what the Mac plays through a Core Audio process tap (macOS 14.2 or later). macOS asks once for System Audio Recording permission when you turn the chart on in Settings. The sound is measured as it plays and never recorded or stored.

## Building

There's no ready-made download: clone the repo, build it, and change whatever you like. It's signed to run locally, so you don't need a developer account.

Requirements: macOS 14 or later to run, Xcode 27 to build.

Open `Sapphire.xcodeproj` in Xcode and run the **Sapphire** scheme. Sapphire runs from the menu bar and has no Dock icon.

From the command line:

```sh
xcodebuild -project Sapphire.xcodeproj -scheme Sapphire -configuration Debug build
swift test --package-path Packages/SapphireKit
swift scripts/check-rules.swift
```

The last command checks the project's safety rules, such as keeping private APIs in their own modules and never showing dialogs on the lock screen. GitHub Actions runs the same check, tests and builds on every push and pull request.

## Project layout

```
Sapphire/               The app
├── App/                Entry point, menu bar and the services widgets use
├── Surfaces/           The lock screen, the desktop and the island
├── Editor/             The editor window
├── Settings/           The Settings window
└── Developer/          Test tools, in debug builds only
Packages/SapphireKit/   Local Swift package with the app's modules
├── SapphireCore        Layouts, themes and setups
├── NowPlayingKit       Now-playing sources, the track model and the bass meter
├── SapphireWidgets     The widgets and how they're drawn
└── SkyLightBridge      Private SkyLight calls that put widgets on the lock screen
Vendor/                 Third-party source we build ourselves: mediaremote-adapter
docs/                   Developer docs, spike results and the lock screen checklist
scripts/                The project rules check and a cost report
```

## License

[GPL-3.0](LICENSE). You're free to use, study, change and share Sapphire. Versions you distribute must stay open source under the same license.
