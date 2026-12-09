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
#   CONFIGURATION=debug scripts/bundle.sh     includes #if DEBUG hooks for local testing
set -eu
cd "$(dirname "$0")/.."

# Check these before the slow build, not after it.
CONFIGURATION="${CONFIGURATION:-release}"
case "$CONFIGURATION" in
    release | debug) ;;
    *) echo "bundle.sh: CONFIGURATION must be 'release' or 'debug', got '$CONFIGURATION'" >&2; exit 2 ;;
esac
case "${VERSION:-0.0.0}" in
    *[!0-9.]* | .* | *. | *..*) echo "bundle.sh: VERSION must look like 1.2.3, got '$VERSION'" >&2; exit 2 ;;
esac
case "${BUILD_NUMBER:-1}" in
    *[!0-9]*) echo "bundle.sh: BUILD_NUMBER must be a whole number, got '$BUILD_NUMBER'" >&2; exit 2 ;;
esac

swift build -c "$CONFIGURATION" --arch arm64
BIN="$(swift build -c "$CONFIGURATION" --arch arm64 --show-bin-path)"

NAME="$(/usr/libexec/PlistBuddy -c "Print :CFBundleName" Support/Info.plist)"
EXECUTABLE="$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" Support/Info.plist)"
APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Daily" "$APP/Contents/MacOS/$EXECUTABLE"
cp Support/Info.plist "$APP/Contents/Info.plist"
# The icon is drawn by scripts/make-icon.sh and committed.
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Sparkle, for updates. ditto keeps the framework's symlinks. Keep
# Installer.xpc so updates can replace the app from inside the App Sandbox;
# Downloader.xpc isn't needed because the app already has network.client.
mkdir -p "$APP/Contents/Frameworks"
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
ditto "$BIN/Sparkle.framework" "$SPARKLE"
rm -rf "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"
# Thin Sparkle to arm64 so the bundle and auto-update zips don't carry unused
# x86_64 slices (every binary below is re-signed right afterwards).
for bin in \
    "$SPARKLE/Versions/B/Sparkle" \
    "$SPARKLE/Versions/B/Autoupdate" \
    "$SPARKLE/Versions/B/Updater.app/Contents/MacOS/Updater" \
    "$SPARKLE/Versions/B/XPCServices/Installer.xpc/Contents/MacOS/Installer"; do
    if [ "$(lipo -archs "$bin")" != arm64 ]; then
        lipo "$bin" -thin arm64 -output "$bin.arm64"
        mv "$bin.arm64" "$bin"
    fi
done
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
# Inside out: Sparkle's XPC service and helpers (unsandboxed so Installer.xpc
# can replace the app bundle), then the framework, then the sandboxed app.
codesign "$@" "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
codesign "$@" "$SPARKLE/Versions/B/Autoupdate"
codesign "$@" "$SPARKLE/Versions/B/Updater.app"
codesign "$@" "$SPARKLE"
codesign "$@" --entitlements Support/Daily.entitlements "$APP"
codesign --verify --deep --strict "$APP"
echo "$APP"
