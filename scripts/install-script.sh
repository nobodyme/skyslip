#!/bin/sh
# Writes the install script for one release: Support/install.sh.template with
# the product name, version, zip URL and the zip's SHA-256 filled in. Each
# release attaches it as install.sh, so people install with
#
#   curl -fsSL <repository>/releases/latest/download/install.sh | sh
#
#   scripts/install-script.sh dist/<name>-<version>.zip <version> > dist/install.sh
#
# ZIP_URL overrides where the script downloads the zip from (for testing).
set -eu
cd "$(dirname "$0")/.."

ZIP="$1"
VERSION="$2"

plist() { /usr/libexec/PlistBuddy -c "Print :$1" Support/Info.plist; }
NAME="$(plist CFBundleName)"
EXECUTABLE="$(plist CFBundleExecutable)"
MINIMUM_SYSTEM="$(plist LSMinimumSystemVersion)"
REPOSITORY="$(plist DailyRepositoryURL)"
ZIP_URL="${ZIP_URL:-$REPOSITORY/releases/download/v$VERSION/$(basename "$ZIP")}"
ZIP_SHA256="$(shasum -a 256 "$ZIP" | cut -d ' ' -f 1)"

# None of these can hold a "|": names, a version, an https URL and hex.
sed -e "s|@NAME@|$NAME|g" \
    -e "s|@VERSION@|$VERSION|g" \
    -e "s|@EXECUTABLE@|$EXECUTABLE|g" \
    -e "s|@MINIMUM_SYSTEM@|$MINIMUM_SYSTEM|g" \
    -e "s|@REPOSITORY@|$REPOSITORY|g" \
    -e "s|@ZIP_URL@|$ZIP_URL|g" \
    -e "s|@ZIP_SHA256@|$ZIP_SHA256|g" \
    Support/install.sh.template
