#!/bin/sh
# Build Flick.app into build/. Usage: scripts/bundle.sh [--open]
#
# Signs with a stable identity when there is one: $FLICK_SIGN_IDENTITY, else the identity
# the last build used, else an Apple Development certificate. macOS ties the Accessibility
# and Full Disk Access grants to the signature, so a stable identity keeps them across
# rebuilds. With no identity the app is signed ad-hoc and the grants reset on every build.
set -eu
cd "$(dirname "$0")/.."

OPEN=0
for arg in "$@"; do
  case "$arg" in
    --open) OPEN=1 ;;
    *) echo "usage: scripts/bundle.sh [--open]" >&2; exit 2 ;;
  esac
done

VERSION=$(cat VERSION)
swift build -c release
APP=build/Flick.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Flick "$APP/Contents/MacOS/Flick"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.flickformac.Flick</string>
  <key>CFBundleName</key><string>Flick</string>
  <key>CFBundleExecutable</key><string>Flick</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Flick reads the titles of your web-app tabs (Gmail, LinkedIn…) in Chrome to spot unread notifications, and switches to those tabs when you pick them.</string>
</dict>
</plist>
PLIST

IDENTITIES=$(security find-identity -v -p codesigning 2>/dev/null || true)
IDENTITY=${FLICK_SIGN_IDENTITY:-}
PINNED_FILE=build/.signing-identity
if [ -z "$IDENTITY" ] && [ -f "$PINNED_FILE" ]; then
  PINNED=$(cat "$PINNED_FILE")
  printf '%s\n' "$IDENTITIES" | grep -qF "\"$PINNED\"" && IDENTITY=$PINNED
fi
if [ -z "$IDENTITY" ]; then
  IDENTITY=$(printf '%s\n' "$IDENTITIES" | sed -n 's/.*"\(Apple Development[^"]*\)".*/\1/p' | head -1)
fi
[ -n "$IDENTITY" ] && printf '%s\n' "$IDENTITY" > "$PINNED_FILE"
codesign --force --sign "${IDENTITY:--}" "$APP"
if [ -z "$IDENTITY" ]; then
  echo "NOTE: no signing identity found, signed ad-hoc. Accessibility needs granting again after every build." >&2
fi
echo "Built $APP $VERSION (signed: ${IDENTITY:-ad-hoc})"

if [ "$OPEN" = 1 ]; then
  pkill -x Flick 2>/dev/null || true
  open "$APP"
fi
