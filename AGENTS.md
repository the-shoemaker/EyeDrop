# EyeDrop

A native macOS color picker. Swift, AppKit and SwiftUI, built with SwiftPM and the Command Line Tools only.

## Build

- `./build.sh` makes `build/EyeDrop.app`, `./build.sh install` puts it into /Applications. Build products go to `~/Library/Caches/EyeDrop-build`.
- The newest state is always installed on the user's Mac, so that they can test it: after every batch of changes, and in between when there is something worth trying. Not a release: no push, tag or new version number.
  1. `./build.sh`, then the unit tests.
  2. `apple-release notarize build/EyeDrop.app --out <temporary folder>`. `./build.sh install` signs differently, and macOS then takes away Screen Recording and Open at Login.
  3. Quit the installed app, replace it with the unpacked one, open it with `open -g` and delete the temporary copies. Wait if the user is picking a color right now.
- Keep `--build-system native`: the default one stamps an old SDK into the binary, and macOS then draws the old design.
- The Command Line Tools lack the `@State` macro. Use `private typealias ViewState<Value> = SwiftUI.State<Value>`.

## Tests and captures

Always start them with `open`, so that macOS uses the app's own permissions, and always with both variables. They keep the real settings and history untouched, and windows stay behind the desktop picture instead of getting in the way.

```sh
open -g -n -W --env EYEDROP_PREFS_SUITE=eyedrop.test --env EYEDROP_HISTORY_FILE=/tmp/eyedrop-history.json \
  "$PWD/build/EyeDrop.app" --args --unit-tests /tmp/eyedrop-unit.txt
```

- `--unit-tests <file>`
- `--snapshot-settings <folder>`: every settings page, the search, the sidebar sliding and the floating window. Also opens every search entry and reports the ones it can't reach in `log.txt`. `search-way-…` shows the way from a result to a row far down, picture by picture. More variables: `EYEDROP_LOOK=light` or `dark`, `EYEDROP_SMALL=1`, `EYEDROP_SIDEBAR=300` for the widest sidebar, `EYEDROP_MANY=1` for a long history, `EYEDROP_NOTES=<folder>` for other release notes.
- Any of them in German: `-AppleLanguages "(de)"` at the end. Look at both languages at the smallest size.
- `--record-sidebar <folder>`: every frame while the sidebar closes and opens, at the smallest and the usual window size. Look at them after each change to the settings window.
- `--test-closing <file>`: closes the floating window, the popover and the pill and opens them again at once, behind the desktop picture.
- `--snapshot-screens <folder>`: welcome, the question about updates, permissions, update and news
- `--render-loupe <image> <x> <y> <pixels across> <out.png>`: the loupe over a picture. `EYEDROP_SYMBOLS=snowflake,…` adds the signs in its label.
- `--flow-tests`, `--test-arrows`, `--test-pick`, `--selftest`, `--snapshot-loupe`, `--snapshot-pill` use the real screen and move the pointer. Ask before running them.
- `swift design/make-banner.swift build/icon-1024.png docs/images/banner.png` makes the README banner.

## Look

- Settings, search and About come from the library all apps share: `Sources/EyeDrop/Parts`, copied from the project `AppParts`. Never change these files here. Change them in `AppParts/Shared`, commit there, then run `./parts copy EyeDrop`. `./parts status` tells which copies are old.
- One plain list in the sidebar, no group titles.
- A setting is a normal row in a `PartCard`. It needs an entry in `SettingsEntries.swift` with words in both languages, and `.partSpot("…")` with the same name on its row.
- A list that scrolls under something fixed runs out softly: `PartFadingScroll`.
- Nothing waits for an animation: what was pressed happens at once, and what is closing can be opened again in the same moment. No guessed waits after closing, no locks while something moves, nothing that only happens in a `completion`. The whole rule is in the README of `AppParts`.
- No emojis or signs like them, SF Symbols instead.
- No colored icon badges and no lines under the title bar.

## Language and dates

- Everything is in English and German, also menus, messages, search words and spoken labels. The English text in the code is the key, the German one is in `Resources/de.lproj`. Names of colors: `ColorNames.strings`. German with "du" and Swiss spelling (ss).
- `Text("…")` finds the translation by itself, a plain String needs `String(localized: "…")`.
- Dates and times only through `PartDate`.
- `./parts words EyeDrop` and `./parts dates EyeDrop` in AppParts find what was forgotten.

## Releases

- Settings, About page and release notes in the app follow `references/app-settings.md` in the `apple-release` skill, like viebTune and viebView. Check its list after every change there.
- Use the `apple-release` skill for every release. macOS: GitHub and Homebrew (cask `eyedrop` in `the-shoemaker/homebrew-tap`), tag `vX.Y.Z`.
- The version is in `Resources/Info.plist`. The build number is the commit count, set by `build.sh`, and never lower than the newest release.
- Version history: a line in `release-notes/releases.txt` (`1.1.0 2027-01-15T17:59 Headline`, day and time in Switzerland) and `release-notes/<version>.md` with bullets under `### New`, `### Better` or `### Fixed`. The app, the update window and GitHub all show these. German: the same files in `release-notes/de`.
- Third number: fixes and polish. Second: new features. First: large redesign or breaking change.
- After finishing work, compare with the last release tag. If a release is worthwhile, recommend it with version number and reason, then wait. Never raise the version, tag or publish without the user's OK.
- "Just release the Mac version" means a quick macOS release with the third number raised.
- All public texts: no em or en dashes, plain human wording, no advertising phrases. Details: "Writing" in the `apple-release` skill.
- Sparkle: key account `ed25519`, feed `https://github.com/the-shoemaker/EyeDrop/releases/latest/download/appcast.xml`. Never change the key, bundle ID or feed address.

## Privacy (the repo is public)

- No real names, emails, home paths, team IDs or signing identities in files, images or commits. Commits use the GitHub noreply identity set in this repo.
- Captures must not show anybody's real screen, history or pointer.
