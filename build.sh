#!/bin/zsh
# Builds Dotclick.app into ./build (universal: Apple silicon and Intel).
#
#   ./build.sh               release build, ad-hoc signed
#   ./build.sh --install     also copy it into /Applications
#
# Signing: ad-hoc by default, which is what the GitHub release uses. macOS ties the Accessibility
# permission to the exact build, so after rebuilding you may have to turn Dotclick off and on
# again in System Settings > Privacy & Security > Accessibility. To avoid that on your own Mac,
# create a self-signed code signing certificate in Keychain Access and pass its name:
#
#   DOTCLICK_SIGN_IDENTITY="My Code Signing" ./build.sh --install
set -euo pipefail
cd "$(dirname "$0")"

NAME=Dotclick
BUNDLE_ID=io.github.runtuck.dotclick
VERSION=${VERSION:-1.0.0}
BUILD_NUMBER=${BUILD_NUMBER:-1}
IDENTITY=${DOTCLICK_SIGN_IDENTITY:--}
APP=build/$NAME.app

INSTALL=0
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    *) echo "unknown option: $arg (use --install or nothing)" >&2; exit 2 ;;
  esac
done
for v in "$VERSION" "$BUILD_NUMBER"; do
  [[ "$v" =~ '^[0-9A-Za-z.-]+$' ]] || { echo "bad version: $v" >&2; exit 2; }
done

swift build -c release --arch arm64 --arch x86_64
BIN=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/$NAME

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$NAME"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License. Free and open source.</string>
  <key>NSAppleEventsUsageDescription</key><string>Only used if you turn on Chrome page clicks: $NAME asks Chrome to click the page under a dot.</string>
</dict></plist>
PLIST

codesign --force --options runtime --timestamp=none \
  --entitlements Resources/Dotclick.entitlements --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "built $APP ($VERSION, signed: ${DOTCLICK_SIGN_IDENTITY:-ad-hoc})"

if (( INSTALL )); then
  rm -rf "/Applications/$NAME.app"
  cp -R "$APP" /Applications/
  echo "installed /Applications/$NAME.app"
fi
