#!/bin/sh
# Builds build/<name>.app from the Swift package, <name> being CFBundleName in
# Support/Info.plist (the product name).
#
#   scripts/bundle.sh                         ad-hoc signed, for this Mac
#   SIGN_IDENTITY="Developer ID Application: …" scripts/bundle.sh
#                                             signed for other Macs (then notarize it)
#   VERSION=0.3.1 BUILD_NUMBER=42 scripts/bundle.sh
#                                             stamps the version into the bundle's Info.plist;
#                                             without them it keeps what Support/Info.plist says
set -eu
cd "$(dirname "$0")/.."

# Check these before the slow build, not after it.
case "${VERSION:-0.0.0}" in
    *[!0-9.]* | .* | *. | *..*) echo "bundle.sh: VERSION must look like 1.2.3, got '$VERSION'" >&2; exit 2 ;;
esac
case "${BUILD_NUMBER:-1}" in
    *[!0-9]*) echo "bundle.sh: BUILD_NUMBER must be a whole number, got '$BUILD_NUMBER'" >&2; exit 2 ;;
esac

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

NAME="$(/usr/libexec/PlistBuddy -c "Print :CFBundleName" Support/Info.plist)"
EXECUTABLE="$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" Support/Info.plist)"
APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Daily" "$APP/Contents/MacOS/$EXECUTABLE"
cp Support/Info.plist "$APP/Contents/Info.plist"
# The icon is drawn by scripts/make-icon.sh and committed.
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Sparkle, for updates. ditto keeps the framework's symlinks. Its XPC services
# are only for sandboxed apps, and this one isn't, so they're left out.
mkdir -p "$APP/Contents/Frameworks"
ditto "$BIN/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" "$APP/Contents/Frameworks/Sparkle.framework/XPCServices"
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/$EXECUTABLE"

# Before signing: the signature covers Info.plist.
PLIST="$APP/Contents/Info.plist"
if [ -n "${VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
fi
if [ -n "${BUILD_NUMBER:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$PLIST"
fi

# "-" is an ad-hoc signature: fine on the Mac that built it. Other Macs need a
# Developer ID signature and notarization, or Gatekeeper blocks it.
# Notarization only accepts a signature with Apple's secure timestamp, which
# needs the network, so only a Developer ID build asks for one.
# The hardened runtime is for notarization, so only a Developer ID build gets
# it. Under it macOS only loads frameworks signed by the same team, and ad-hoc
# signatures have no team, so an ad-hoc build with it can't load Sparkle.
if [ -n "${SIGN_IDENTITY:-}" ]; then
    set -- --force --options runtime --timestamp --sign "$SIGN_IDENTITY"
else
    set -- --force --timestamp=none --sign -
fi
# Inside out: Sparkle's helpers, then the framework, then the app, so every
# part carries the same signature as the app that loads it.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
codesign "$@" "$SPARKLE/Versions/B/Autoupdate"
codesign "$@" "$SPARKLE/Versions/B/Updater.app"
codesign "$@" "$SPARKLE"
codesign "$@" "$APP"
codesign --verify --strict "$APP"
echo "$APP"
