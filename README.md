<div align="center">

<img src="docs/images/icon.png" width="112" alt="">

# GameVault

A game tracker for iPhone, iPad and Mac.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/hero-dark.webp">
  <img src="docs/images/hero-light.webp" alt="The Library on a Mac and the Playing screen on an iPhone">
</picture>

</div>

## What it does

- **Now** shows what you're playing, how far in you are, and what's next. Log time with one tap.
- **Queue** ranks what to play next. Drag to reorder. Unreleased games count down to launch.
- **Library** holds every game, with search, filters and sorting.
- **Timeline** looks back at each year: games finished, hours played, top rated.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/phones-dark.webp">
  <img src="docs/images/phones-light.webp" alt="Queue, game details, Add Game and Timeline on iPhone">
</picture>

Covers, release dates, trailers and time-to-beat come from [IGDB](https://www.igdb.com). There are Home Screen and desktop widgets, iCloud sync, import from GameTrack, and JSON and CSV export.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/ipad-dark.webp">
  <img src="docs/images/ipad-light.webp" alt="Playing and Queue on iPad">
</picture>

## Build

You need Xcode with the iOS 27 and macOS 27 SDKs, and a free [Twitch developer app](https://dev.twitch.tv/console/apps) for IGDB.

1. Copy `Secrets.xcconfig.example` to `Secrets.xcconfig` and add your Client ID and Client Secret. Git ignores this file.
2. Open `GameVault.xcodeproj`.
3. Choose your own team under Signing & Capabilities. To use iCloud sync and widgets, change the bundle, iCloud and app group identifiers to your own.
4. Run the `GameVault` scheme.

After adding, removing or renaming files, run [`xcodegen generate`](https://github.com/yonaskolb/XcodeGen).

Run the tests with:

```sh
xcodebuild test -project GameVault.xcodeproj -scheme GameVault -destination 'platform=macOS'
```

SwiftUI, SwiftData, CloudKit and WidgetKit. No third-party packages.
