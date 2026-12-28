<p align="center">
  <img src="docs/images/banner.png" alt="EyeDrop: a loupe over an eye, zoomed in until you see single pixels, next to the window with recently picked colors">
</p>

EyeDrop is a color picker for your Mac. Press a shortcut in any app, point the loupe at a pixel, click, and its color is on your clipboard.

**Version 1.0.0** · macOS 14 or later · Apple silicon

## Install

Download `EyeDrop.zip` from [Releases](../../releases/latest), unzip it and move EyeDrop to your Applications folder. It's signed and notarized by Apple, and it updates itself. You can turn that off under About.

On the first pick, macOS asks for Screen Recording. EyeDrop needs it to read the colors on your screen.

EyeDrop has no Dock icon. Open it again from Spotlight or Finder to get to the settings, or turn on the menu bar icon there.

## Picking

Press **⌃⌥⌘C** to open the loupe. You can change every shortcut in the settings.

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

## Formats

<img src="docs/images/formats.png" width="60%" align="right" alt="The Copying page in the settings, with a format for each modifier key">

HEX, CSS `rgb()`, `hsl()`, `oklch()`, `lab()` and `display-p3`, HSB, CMYK, SwiftUI, NSColor, UIColor and plain numbers.

Something missing? Write your own. `Color(0xFF{HEX})` gives you Flutter, `bg-[#{hex}]` gives you Tailwind.

<br clear="right">

## History

<img src="docs/images/history.png" width="60%" align="right" alt="The history with twelve picked colors and every format of the selected one">

**⌃⌥⌘H** shows the colors you picked before. Click one to see it in every format, double-click to copy it, and pin the ones you want to keep.

<br clear="right">

## Contrast and comparing

<img src="docs/images/contrast.png" width="38%" align="right" alt="The contrast checker with WCAG and APCA results">

Pick a text color and a background, and EyeDrop tells you whether people can read it, by WCAG 2 and by APCA.

**⌃⌥⌘D** compares with your last pick. The ring around the loupe is split in two: one half is your last color, the other one what's under the pointer, with the difference (ΔE) as a number.

<br clear="right">

## About the colors

EyeDrop reads the screen with 10 bits per channel and converts from your display's own color profile with ColorSync, which is part of macOS. You choose what comes out: sRGB (recommended), Display P3, Adobe RGB, Rec. 2020, or the display's raw values. If a color doesn't fit into the space you chose, the loupe shows a warning.

I tested ten known colors on a built-in display. Nine came back exactly, and pure sRGB green was off by 2 out of 255.

## From scripts and launchers

`open eyedrop://pick` opens the loupe. Also: `history`, `contrast`, `pick-contrast`, `compare` and `settings`.

## Privacy

There are no accounts, no analytics and no tracking. EyeDrop reads the screen only while the loupe is open, and those pictures are never saved or sent anywhere. Your history stays on your Mac. The only thing the app connects to is GitHub, to look for updates.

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

Tests, and how releases work: [AGENTS.md](AGENTS.md).

## Help

Found a bug, or missing something? [Open an issue](../../issues) and tell me what you did and what you expected.

Licenses of the parts EyeDrop uses are in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
