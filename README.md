<p align="center">
  <img src="docs/images/banner.png" alt="EyeDrop: a loupe over an eye, zoomed in until you see single pixels, next to the window with recently picked colors">
</p>

<h1 align="center">EyeDrop</h1>

<p align="center">
  <b>A color picker for your Mac that shows you every pixel.</b><br>
  Press a shortcut, point, click. The color is on your clipboard. Free and open source.
</p>

<p align="center">
  <a href="../../releases/latest"><img src="https://img.shields.io/github/v/release/the-shoemaker/EyeDrop?label=version&color=c0182b" alt="Latest version"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Apple%20silicon-native-lightgrey" alt="Apple silicon">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

<p align="center">
  <a href="../../releases/latest/download/EyeDrop.zip"><b>Download</b></a> ·
  <a href="https://nsbmedia.ch/apps/eyedrop">Website</a> ·
  <a href="#install">Install</a> ·
  <a href="#picking">Picking</a> ·
  <a href="#history">History</a> ·
  <a href="#contrast-and-comparing">Contrast</a> ·
  <a href="#build-it-yourself">Build</a>
</p>

You see a color on a website, in a photo or in somebody's design and want to know exactly which one it is. Press **⌃⌥⌘C** in any app, and a loupe enlarges the pixels under your pointer. Click one, and you can paste its color as HEX, CSS, SwiftUI or in a format you made up yourself.

EyeDrop is a native app of about 4 MB. It speaks English and German and follows the language of your Mac.

## Install

**With Homebrew**

```sh
brew tap the-shoemaker/tap
brew trust --cask the-shoemaker/tap/eyedrop
brew install --cask the-shoemaker/tap/eyedrop
```

The second line is for current versions of Homebrew, which ask before they use a tap that isn't their own.

**Or download** [EyeDrop.zip](../../releases/latest/download/EyeDrop.zip), unzip it and move EyeDrop to your Applications folder.

Every release is signed and notarized by Apple. The first time you open it, EyeDrop asks whether it may look for updates by itself. You can change that under About. It needs macOS 14 or later and a Mac with Apple silicon.

On the first start, EyeDrop asks for Screen Recording. It needs that to read the colors on your screen. It has no Dock icon: open it again from Spotlight or Finder to get to the settings, or turn on the menu bar icon there.

## Picking

| While the loupe is open | |
| --- | --- |
| Click or Return | copy the color |
| ⌥, ⌘ or ⌃ while clicking | copy it in another format |
| Scroll, + and − | zoom |
| Hold ⇧ | move slowly, for small targets |
| Arrow keys | move one pixel, with ⇧ ten |
| Click and drag | copy the average of an area |
| F | freeze the screen, for menus and animations |
| Esc or right-click | cancel |

A small label shows what you copied, right where you picked it. EyeDrop can also paste the color straight into the app you're in, or keep the loupe open so you can collect several.

You can change every shortcut, and make the loupe bigger, smaller or squarer.

## Formats

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/formats-dark.png">
  <img src="docs/images/formats-light.png" width="60%" align="right" alt="The Copying page in the settings, with a format for each modifier key">
</picture>

HEX, CSS `rgb()`, `hsl()`, `oklch()`, `lab()` and `display-p3`, HSB, CMYK, SwiftUI, NSColor, UIColor and plain numbers.

A click copies your favorite. Hold ⌥, ⌘ or ⌃ to get one of three others.

Something missing? Write your own. `Color(0xFF{HEX})` gives you Flutter, `bg-[#{hex}]` gives you Tailwind.

<br clear="right">

## History

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/history-dark.png">
  <img src="docs/images/history-light.png" width="60%" align="right" alt="The history with twelve picked colors and the details of the selected one">
</picture>

**⌃⌥⌘H** shows the colors you picked before. Click one to see it in every format, or double-click to copy it.

Pin the ones you want to keep. The others disappear after 30 days, or whenever you choose in the settings.

<br clear="right">

## Contrast and comparing

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/contrast-dark.png">
  <img src="docs/images/contrast-light.png" width="60%" align="right" alt="The contrast checker with WCAG and APCA results">
</picture>

Can people read this gray on that white? Pick both colors, and EyeDrop tells you, by WCAG 2 and by APCA.

**⌃⌥⌘D** compares with your last pick. The ring around the loupe is split in two: one half is your last color, the other one what's under the pointer, with the difference (ΔE) as a number.

<br clear="right">

## How exact is it?

EyeDrop reads the screen with 10 bits per channel and converts from your display's own color profile with ColorSync, which is part of macOS. You choose what comes out: sRGB (recommended), Display P3, Adobe RGB, Rec. 2020, or the display's raw values. If a color doesn't fit into the space you chose, the loupe shows a warning.

I tested ten known colors on a built-in display. Nine came back exactly, and pure sRGB green was off by 2 out of 255.

## From scripts and launchers

`open eyedrop://pick` opens the loupe. Also: `history`, `contrast`, `pick-contrast`, `compare` and `settings`.

## Privacy

- No accounts, no analytics, no tracking.
- EyeDrop reads the screen only while the loupe is open. Those pictures are never saved or sent anywhere, and your history stays on your Mac.
- If you allow it, EyeDrop looks for updates on GitHub, and once a day at most for notices on nsbmedia.ch. That server receives your IP address and the name of the file, nothing else about you. "Check Automatically" under About turns both on or off.
- The full text is in the [privacy policy](https://nsbmedia.ch/datenschutz/eyedrop).

## Known limits

- Apple silicon only.
- EyeDrop can't pick colors from its own windows.
- Pasting into other apps needs the Accessibility permission. Everything else works without it.

## Build it yourself

You need the Command Line Tools with Swift 6. Xcode isn't necessary.

```sh
./build.sh           # makes build/EyeDrop.app
./build.sh install   # also copies it to /Applications and opens it
```

The script signs with your own Apple certificate if you have one, so macOS keeps the Screen Recording permission between builds.

| Where | What |
| --- | --- |
| `PickerController`, `Loupe`, `ScreenCapture` | the loupe, its keys and reading the pixels |
| `ColorEngine`, `Formats` | color spaces, conversion, contrast, all formats |
| `HistoryUI`, `CompactUI` | the history and the floating window |
| `Parts/` | settings, About and welcome screens, shared with my other apps |

Tests, and how releases work: [AGENTS.md](AGENTS.md).

## Help

Found a bug, or missing something? [Open an issue](../../issues) and tell me what you did and what you expected.

## License

[MIT](LICENSE). Licenses of the parts EyeDrop uses are in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
