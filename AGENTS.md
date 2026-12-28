# EyeDrop

A native macOS color picker. Swift, AppKit and SwiftUI, built with SwiftPM and the Command Line Tools only.

## Build

- `./build.sh` makes `build/EyeDrop.app`, `./build.sh install` puts it into /Applications. Build products go to `~/Library/Caches/EyeDrop-build`.
- Keep `--build-system native`: the default one stamps an old SDK into the binary, and macOS then draws the old design.
- The Command Line Tools lack the `@State` macro. Use `private typealias ViewState<Value> = SwiftUI.State<Value>`.

## Tests and captures

Always start them with `open`, so that macOS uses the app's own permissions, and always with both variables. They keep the real settings and history untouched, and windows stay behind the desktop picture instead of getting in the way.

```sh
open -g -n -W --env EYEDROP_PREFS_SUITE=eyedrop.test --env EYEDROP_HISTORY_FILE=/tmp/eyedrop-history.json \
  "$PWD/build/EyeDrop.app" --args --unit-tests /tmp/eyedrop-unit.txt
```

- `--unit-tests <file>`
- `--snapshot-settings <folder>`: every settings page and the floating window
- `--render-loupe <image> <x> <y> <pixels across> <out.png>`: the loupe over a picture
- `--flow-tests`, `--test-arrows`, `--test-pick`, `--selftest`, `--snapshot-loupe`, `--snapshot-pill` use the real screen and move the pointer. Ask before running them.
- `swift design/make-banner.swift build/icon-1024.png docs/images/banner.png` makes the README banner.

## Look

- Settings pages are native grouped forms. The sidebar and About are drawn like viebTune's: grey icons, a soft neutral highlight, a width you can drag, a glow behind the icon. One plain list, no group titles.
- About follows `references/app-settings.md` in the `apple-release` skill: two newest versions, "Quit EyeDrop" last in the links card, title bar clear at the top and fading in on scroll (`SoftBarScroll`).
- No colored icon badges and no lines under the title bar.

## Releases

- Use the `apple-release` skill for every release. macOS: GitHub, tag `vX.Y.Z`.
- The version is in `Resources/Info.plist`. The build number is the commit count, set by `build.sh`.
- Version history: a line in `release-notes/releases.txt` (`1.1.0 2027-01-15 Headline`) and `release-notes/<version>.md` with bullets under `### New`, `### Better` or `### Fixed`. The app, the update window and GitHub all show these.
- Third number: fixes and polish. Second: new features. First: large redesign or breaking change.
- After finishing work, compare with the last release tag. If a release is worthwhile, recommend it with version number and reason, then wait. Never raise the version, tag or publish without the user's OK.
- "Just release the Mac version" means a quick macOS release with the third number raised.
- All public texts: no em or en dashes, plain human wording, no advertising phrases. Details: "Writing" in the `apple-release` skill.
- Sparkle: key account `ed25519`, feed `https://github.com/the-shoemaker/EyeDrop/releases/latest/download/appcast.xml`. Never change the key, bundle ID or feed address.

## Privacy (the repo may become public)

- No real names, emails, home paths, team IDs or signing identities in files, images or commits. Commits use the GitHub noreply identity set in this repo.
- Captures must not show anybody's real screen, history or pointer.
