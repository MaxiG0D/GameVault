# GameVault
- Never deploy to Marina's iPhone.
- Install on Max's iPhone Duo (`00008160-001C40E42EA00036`), iPad Pro (`00008142-00047819012BC01C`) and this Mac: Release build, quit the app, `ditto` to `/Applications/GameVault.app`, run tests before opening.
- Keep `Secrets.xcconfig` gitignored. Never modify or delete `~/Desktop/GameTrack_Export_2026-12-21_064135.zip`.
- Commit or push only when Max asks, on a branch off main.
- Run `xcodegen generate` only when adding, removing or renaming files.
- Calm Apple-native look: no orange or cream tones, not too much white.
- The first row under the title bar sits at the same height on every tab (`GVHeaderRow` in PlatformHelpers.swift).
- One game's cover doesn't tint a whole list unless that game is open.
- Animations: check every frame, opening and closing, light and dark, at Duo and iPad sizes before installing.
