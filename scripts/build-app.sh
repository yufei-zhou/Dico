#!/bin/bash
# Builds build.noindex/Dico.app; with --zip, build.noindex/Dico.zip of it as well (the package for another Mac). A
# package left from an earlier build is removed either way: one is never older than the app beside it.
# (A folder whose name ends in .noindex is one Spotlight leaves out. Built in build/, the app came up in Spotlight as
# a second Dico beside the installed one, and opened from there it ran beside it, on the same words and settings.)
# Signs with MOT_SIGN_IDENTITY, else the first code-signing identity in the
# keychain (a stable signature keeps the Accessibility permission across rebuilds), else ad hoc.
# LSUIElement stays on: the app makes itself a regular one (Dock icon, menus) at launch — unless its icon
# in the Dock is switched off in Settings, which then never shows there for a moment either — and a test
# instance (MOT_GHOST) never does, so tests never show in the Dock or take the front.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product Mot
swift build -c release --product motctl
BIN="$(swift build -c release --product Mot --show-bin-path)/Mot"
# Which build this is: the version (VERSION), the number of commits it was made from, and the commit ("3792d9f", with a
# "+" when files were changed since). DICO_BUILD: another number, where the commits here are not all there were.
VERSION="$(cat VERSION)"
BUILD=1
COMMIT=unknown
if git rev-parse --git-dir >/dev/null 2>&1 && [ "$(git rev-parse --show-toplevel 2>/dev/null)" = "$PWD" ]; then
  BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
  COMMIT="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
  [ -z "$(git status --porcelain 2>/dev/null)" ] || COMMIT="$COMMIT+"
fi
BUILD="${DICO_BUILD:-$BUILD}"
APP=build.noindex/Dico.app
rm -rf "$APP" "${APP%.app}.zip"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/en.lproj"
# (Chinese: the menu items and dialogs macOS adds itself — Start Dictation, the file dialogs — are in Chinese too.)
cp "$BIN" "$APP/Contents/MacOS/Dico"
# (Without the debug map: it lists the folders of the Mac the app was built on. The names of functions stay.)
strip -S "$APP/Contents/MacOS/Dico" 2>/dev/null
[ -f Resources/Dico.icns ] && cp Resources/Dico.icns "$APP/Contents/Resources/Dico.icns"
# The licences of the libraries in the app go with it.
cp Vendor/xiph/COPYING.libogg Vendor/xiph/COPYING.speex "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.dico.Dico</string>
  <key>CFBundleName</key><string>Dico</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string></array>
  <key>CFBundleDisplayName</key><string>Dico</string>
  <key>CFBundleExecutable</key><string>Dico</string>
  <key>CFBundleIconFile</key><string>Dico</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>DicoCommit</key><string>$COMMIT</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleDocumentTypes</key><array><dict>
    <key>CFBundleTypeName</key><string>MDict dictionary</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>CFBundleTypeExtensions</key><array><string>mdx</string></array>
  </dict></array>
</dict></plist>
PLIST
IDENTITY="${MOT_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/"/ {print $2; exit}')}"
codesign --force --sign "${IDENTITY:--}" "$APP"
echo "built $APP ($VERSION, $BUILD, $COMMIT; signed: ${IDENTITY:--})"
if [ "${1:-}" = "--zip" ]; then
  # (Without this Mac's file attributes: unpacked by another program than macOS's own, they become files in the app,
  # and its signature no longer holds.)
  ditto -c -k --norsrc --noextattr --noacl --keepParent "$APP" "${APP%.app}.zip"
  echo "packed ${APP%.app}.zip ($VERSION, $BUILD, $COMMIT)"
fi
