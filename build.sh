#!/bin/zsh
# Builds Dotclick.app into ./build (universal: Apple silicon and Intel).
#
#   ./build.sh               build, ad-hoc signed (for development)
#   ./build.sh --release     build signed with the Dotclick release certificate, then zip and
#                            checksum it into ./dist (how releases are made, on the maintainer's Mac)
#   ./build.sh --install     also copy the build into /Applications
#
# Release signing: a self-signed certificate ("runtuck Dotclick") kept outside the repo in
# ~/.config/runtuck/dotclick-codesign, in its own keychain. macOS ties the Accessibility
# permission to that certificate rather than to one build, so updates keep it. The app's updater
# only accepts updates signed with the same certificate (see UpdateConfig.signingRequirement).
# Override the location with DOTCLICK_SIGN_DIR. Ad-hoc builds still work, but lose Accessibility
# with every rebuild.
set -euo pipefail
cd "$(dirname "$0")"

NAME=Dotclick
BUNDLE_ID=io.github.runtuck.dotclick
VERSION=${VERSION:-1.1.2}
BUILD_NUMBER=${BUILD_NUMBER:-1}
SIGN_DIR=${DOTCLICK_SIGN_DIR:-$HOME/.config/runtuck/dotclick-codesign}
RELEASE_IDENTITY=E7144C5DE74AAD5269745CDDBAD2F313DD1EC0C1   # SHA-1 of the release certificate
APP=build/$NAME.app

INSTALL=0
RELEASE=0
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --release) RELEASE=1 ;;
    *) echo "unknown option: $arg (use --release, --install or nothing)" >&2; exit 2 ;;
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

sign() {
  codesign --force --options runtime --timestamp=none \
    --entitlements Resources/Dotclick.entitlements "$@" "$APP"
}
if (( RELEASE )); then
  KC="$SIGN_DIR/signing.keychain-db"
  [[ -f "$KC" && -f "$SIGN_DIR/keychain.pass" ]] || { echo "release certificate not found in $SIGN_DIR" >&2; exit 1; }
  security unlock-keychain -p "$(cat "$SIGN_DIR/keychain.pass")" "$KC"
  # The keychain joins the search list only while signing, then the old list comes back.
  OLD=(${(f)"$(security list-keychains -d user | tr -d '"' | sed 's/^ *//')"})
  trap 'security list-keychains -d user -s "${OLD[@]}"' EXIT
  security list-keychains -d user -s "${OLD[@]}" "$KC"
  sign --keychain "$KC" --sign "$RELEASE_IDENTITY"
  security list-keychains -d user -s "${OLD[@]}"
  trap - EXIT
  # Must match UpdateConfig.signingRequirement, or the updater refuses the release.
  REQ=$(sed -n 's/.*signingRequirement = "\(.*\)"$/\1/p' Sources/DotclickCore/Updates.swift | sed 's/\\"/"/g')
  codesign --verify --strict -R="$REQ" "$APP"
  SIGNED="runtuck Dotclick"
else
  sign --sign -
  SIGNED=ad-hoc
fi
codesign --verify --strict "$APP"
echo "built $APP ($VERSION, signed: $SIGNED)"

if (( RELEASE )); then
  mkdir -p dist
  ZIP="dist/$NAME-$VERSION.zip"
  rm -f "$ZIP" "$ZIP.sha256"
  ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
  (cd dist && shasum -a 256 "$NAME-$VERSION.zip" > "$NAME-$VERSION.zip.sha256" && cat "$NAME-$VERSION.zip.sha256")
fi

if (( INSTALL )); then
  rm -rf "/Applications/$NAME.app"
  cp -R "$APP" /Applications/
  echo "installed /Applications/$NAME.app"
fi
