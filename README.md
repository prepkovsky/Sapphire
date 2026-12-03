# Sapphire

Free, open-source widgets for your Mac's lock screen and desktop. The first one shows what's playing, whether it's Spotify, Apple Music, YouTube or something else.

> **Status: early development.** There's nothing to download yet. The first public release will be 1.0.

## Planned features

- Widgets on the **lock screen** and the **desktop**
- **Now Playing** with artwork and controls
- Clock, date, world clocks, weather, upcoming events, reminders, sun and moon, battery and accessory batteries, system stats, top apps, countdowns, year progress, a focus timer, lyrics, notes, quotes, photos, habits and shortcuts
- Themes you can customize down to fonts and materials, and share as files
- Sapphire is free, with no account and no tracking

## How it works

macOS has no public API for drawing on the lock screen or for reading what other apps are playing, so Sapphire uses private macOS frameworks for both: SkyLight for the lock screen, and MediaRemote for now playing. A macOS update can change these frameworks. Sapphire keeps that code isolated, and if a feature stops working, it turns that feature off instead of breaking anything. Private APIs are also why Sapphire is distributed outside the Mac App Store.

Now playing comes from [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg (BSD 3-Clause), included in `Vendor/`.

## Building

Requirements: macOS 14 or later to run, Xcode 27 to build.

Open `Sapphire.xcodeproj` in Xcode and run the **Sapphire** scheme. Sapphire runs from the menu bar and has no Dock icon.

From the command line:

```sh
xcodebuild -project Sapphire.xcodeproj -scheme Sapphire -configuration Debug build
swift test --package-path Packages/SapphireKit
```

GitHub Actions runs the same tests and builds on every push and pull request.

## Project layout

```
Sapphire/               The app: entry point, menu bar, settings
Packages/SapphireKit/   Local Swift package with the app's modules
├── SapphireCore        Shared models
├── NowPlayingKit       Now-playing sources and the track model
└── SkyLightBridge      Private SkyLight calls that put widgets on the lock screen
Vendor/                 Third-party source we build ourselves: mediaremote-adapter
docs/                   Developer docs and spike results
```

## License

[GPL-3.0](LICENSE). You're free to use, study, change and share Sapphire. Versions you distribute must stay open source under the same license.
