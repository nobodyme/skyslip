#!/bin/sh
# Sends a Developer ID signed .app or .dmg to Apple's notary service, waits for
# the verdict, then staples the ticket to it so it opens on a Mac that is
# offline. Needs APPLE_ID, APPLE_TEAM_ID and APPLE_APP_PASSWORD.
#
#   scripts/notarize.sh build/<name>.app
#   scripts/notarize.sh dist/<name>-1.2.3.dmg
set -eu

TARGET="${1:?usage: scripts/notarize.sh <file.app|file.dmg>}"
: "${APPLE_ID:?}" "${APPLE_TEAM_ID:?}" "${APPLE_APP_PASSWORD:?}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

case "$TARGET" in
    *.app)
        # Apple takes a zip, not a bare .app. This zip is only for the upload.
        UPLOAD="$WORK/upload.zip"
        ditto -c -k --keepParent "$TARGET" "$UPLOAD"
        ;;
    *.dmg) UPLOAD="$TARGET" ;;
    *) echo "notarize.sh: expected a .app or .dmg, got '$TARGET'" >&2; exit 2 ;;
esac

xcrun notarytool submit "$UPLOAD" \
    --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD" \
    --wait --timeout 30m --output-format json | tee "$WORK/notary.json"
echo

STATUS="$(plutil -extract status raw "$WORK/notary.json")"
if [ "$STATUS" != "Accepted" ]; then
    # Apple's log says which file it rejected and why.
    ID="$(plutil -extract id raw "$WORK/notary.json")"
    xcrun notarytool log "$ID" \
        --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD" || true
    echo "notarize.sh: notarization of $TARGET ended as '$STATUS'" >&2
    exit 1
fi

xcrun stapler staple "$TARGET"
xcrun stapler validate "$TARGET"
case "$TARGET" in
    *.app) spctl --assess --type execute --verbose=2 "$TARGET" ;;
    *.dmg) spctl --assess --type open --context context:primary-signature --verbose=2 "$TARGET" ;;
esac
