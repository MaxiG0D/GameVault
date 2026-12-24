# GameVault

A game tracker for iPhone, iPad and Mac.

![The Library on a Mac and the Playing screen on an iPhone](docs/images/hero.jpg)

## What it does

- **Now** shows what you're playing, how far in you are, and what's next. Log time with one tap.
- **Queue** ranks what to play next. Drag to reorder. Unreleased games count down to launch.
- **Library** holds every game, with search, filters and sorting.
- **Timeline** looks back at each year: games finished, hours played, and your ratings.

![Queue and Timeline on iPhone](docs/images/phone.jpg)

Every game has its own page with your sessions, trailers and screenshots.

![Game details on an open iPhone Duo](docs/images/details.jpg)

Covers, release dates, trailers, screenshots and time-to-beat come from [IGDB](https://www.igdb.com). There are Home Screen and desktop widgets, iCloud sync, import from GameTrack, and JSON and CSV export.

![Playing and Queue on iPad](docs/images/ipad.jpg)

## Install (macOS)

1. Download `GameVault-<version>.zip` from the [latest release](https://github.com/MaxiG0D/GameVault/releases/latest) and unzip it.
2. Move **GameVault.app** to your Applications folder and open it.
3. Open **Settings → IGDB Database** and enter your free [Twitch developer app](https://dev.twitch.tv/console/apps) Client ID and Client Secret to fetch covers, dates and metadata.

On macOS, GameVault checks for updates automatically using [Sparkle](https://sparkle-project.org). You can also check manually from **GameVault → Check for Updates…** or in **Settings → About**.

## Build from source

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

SwiftUI, SwiftData, CloudKit and WidgetKit. On macOS, [Sparkle](https://sparkle-project.org) handles app updates.

## Releases (maintainers)

1. Once, generate the Sparkle EdDSA signing key and write its public half into `GameVault/Resources/Info.plist`:
   ```sh
   scripts/release-mac.sh setup
   ```
2. Once, configure Apple signing/notarization credentials in `~/.appstoreconnect/env` (`ASC_KEY_ID`, `ASC_ISSUER_ID`, and `~/.appstoreconnect/private_keys/AuthKey_<id>.p8`), or pass `NOTARY_PROFILE=<name>` for a `notarytool` keychain profile.
3. Commit your changes, then build, notarize, sign and publish a GitHub Release:
   ```sh
   scripts/release-mac.sh 0.1.0
   ```

The release script explicitly clears `IGDB_CLIENT_ID` and `IGDB_CLIENT_SECRET` and verifies they are empty in the exported app before publishing.
