#!/bin/bash
# Builds EyeDrop.app into ./build. `./build.sh install` also copies it to /Applications and launches it.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/EyeDrop.app
SCRATCH="${EYEDROP_BUILD_CACHE:-$HOME/Library/Caches/EyeDrop-build}"   # keep build churn out of the synced project folder

# --disable-keychain: the only dependency is public. SwiftPM would otherwise look for a GitHub login in the keychain,
# and macOS stops the build with a dialog nobody sees.
swift build --build-system native --disable-keychain -c release --scratch-path "$SCRATCH" -Xswiftc -Osize
BINDIR="$(swift build --build-system native -c release --scratch-path "$SCRATCH" -Xswiftc -Osize --show-bin-path)"
BIN="$BINDIR/EyeDrop"

# Keep the build cache from growing without bound (it holds every intermediate object).
if [ -d "$SCRATCH" ] && [ "$(du -sm "$SCRATCH" | cut -f1)" -gt 600 ]; then
  rm -rf "$SCRATCH/out" "$SCRATCH/release/ModuleCache" "$SCRATCH/arm64-apple-macosx/debug" "$SCRATCH/repositories" 2>/dev/null || true
fi

# Icon
if [ ! -f build/AppIcon.icns ] || [ scripts/make-icon.swift -nt build/AppIcon.icns ]; then
  ICONSET=build/AppIcon.iconset
  rm -rf "$ICONSET"; mkdir -p "$ICONSET"
  swift scripts/make-icon.swift build/icon-1024.png 1024
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    d=$((s*2)); sips -z $d $d build/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o build/AppIcon.icns
  rm -rf "$ICONSET"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/EyeDrop"
strip -Sx "$APP/Contents/MacOS/EyeDrop"   # drop debug records and local symbols
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
mkdir -p "$APP/Contents/Resources/ReleaseNotes" "$APP/Contents/Resources/Licenses"
cp release-notes/*.md release-notes/releases.txt "$APP/Contents/Resources/ReleaseNotes/"
cp -R release-notes/de "$APP/Contents/Resources/ReleaseNotes/"
for l in en de; do plutil -lint -s Resources/$l.lproj/*.strings; done   # a missing semicolon would lose all of them
cp -R Resources/*.lproj "$APP/Contents/Resources/"
cp Resources/Licenses/*.txt "$APP/Contents/Resources/Licenses/"

# Sparkle (updates). EyeDrop isn't sandboxed, so it needs no XPC services. Headers and Intel code stay out too.
FW="$APP/Contents/Frameworks/Sparkle.framework"
mkdir -p "$APP/Contents/Frameworks"
rsync -a --exclude XPCServices --exclude Headers --exclude PrivateHeaders --exclude Modules "$BINDIR/Sparkle.framework" "$APP/Contents/Frameworks/"
ARCH="$(lipo -archs "$BIN")"
for f in Sparkle Autoupdate Updater.app/Contents/MacOS/Updater; do
  lipo "$FW/Versions/B/$f" -thin "$ARCH" -output "$FW/Versions/B/$f"
done

python3 scripts/sparkle-words "$FW"   # no dashes in the update window's texts

# The build number is the commit count, but never lower than the newest release: Sparkle would offer that older version as
# an update. The release tags tell without a network, the feed also when tags are missing. EYEDROP_BUILD_NUMBER is for update tests.
released() {
  for t in $(git tag -l 'v*' 2>/dev/null); do git rev-list --count "$t"; done
  curl -fsL --max-time 5 "$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' Resources/Info.plist)" 2>/dev/null | sed -nE 's/.*<sparkle:version>([0-9]+)<.*/\1/p' || true
}
if [ -z "${EYEDROP_BUILD_NUMBER:-}" ]; then
  EYEDROP_BUILD_NUMBER="$( { git rev-list --count HEAD; released; } | sort -n | tail -1)"
  [ -n "$EYEDROP_BUILD_NUMBER" ] || { echo "No build number: git doesn't answer and there is no release to compare with" >&2; exit 1; }
fi
BUILD_NUMBER="$EYEDROP_BUILD_NUMBER"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"
xattr -cr "$APP"

# A stable signing identity keeps the Screen Recording permission across rebuilds.
IDENTITY="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application|Apple Development/ {print $2; exit}')}"
IDENTITY="${IDENTITY:--}"
SIGN=(codesign --force --sign "$IDENTITY")
# The hardened runtime refuses to load an ad-hoc signed Sparkle, so only real identities get it.
[ "$IDENTITY" = "-" ] || SIGN+=(--options runtime)
"${SIGN[@]}" "$FW/Versions/B/Autoupdate"
"${SIGN[@]}" "$FW/Versions/B/Updater.app"
"${SIGN[@]}" "$FW"
"${SIGN[@]}" "$APP"
echo "Built $APP (build $BUILD_NUMBER, signed with: $IDENTITY)"

if [ "${1:-}" = "install" ]; then
  pkill -x EyeDrop 2>/dev/null && sleep 0.5 || true
  rm -rf /Applications/EyeDrop.app
  ditto "$APP" /Applications/EyeDrop.app
  open /Applications/EyeDrop.app
  echo "Installed to /Applications/EyeDrop.app"
fi
