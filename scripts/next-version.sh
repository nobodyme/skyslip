#!/bin/sh
# Works out the version of the next release. Used by .github/workflows/release.yml.
#
#   scripts/next-version.sh            reads tags and commit messages from git
#   scripts/next-version.sh bump       reads commit messages on stdin, prints major|minor|patch
#   scripts/next-version.sh next BUMP  reads tags on stdin, prints the next X.Y.Z
#
# Rules:
#   - Releases are tagged vX.Y.Z. Other tags are ignored.
#   - No release tag yet: the first version is 0.1.0, whatever the messages say.
#   - Otherwise the latest tag is bumped by the strongest marker found in the
#     commit messages since that tag (case-insensitive):
#       [major] or #major  ->  X+1.0.0
#       [minor] or #minor  ->  X.Y+1.0
#       neither            ->  X.Y.Z+1
set -eu

FIRST_VERSION=0.1.0

bump_from_messages() {
    messages="$(cat)"
    if printf '%s\n' "$messages" | grep -qiF -e '[major]' -e '#major'; then
        echo major
    elif printf '%s\n' "$messages" | grep -qiF -e '[minor]' -e '#minor'; then
        echo minor
    else
        echo patch
    fi
}

latest_tag() {
    # Highest vX.Y.Z by version order, not by date. Prints nothing if there is none.
    grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -t. -k1.2,1n -k2,2n -k3,3n | tail -n 1 || true
}

next_from_tags() {
    bump="$1"
    latest="$(latest_tag)"
    if [ -z "$latest" ]; then
        echo "$FIRST_VERSION"
        return
    fi
    version="${latest#v}"
    major="${version%%.*}"
    rest="${version#*.}"
    minor="${rest%%.*}"
    patch="${rest#*.}"
    case "$bump" in
        major) echo "$((major + 1)).0.0" ;;
        minor) echo "$major.$((minor + 1)).0" ;;
        patch) echo "$major.$minor.$((patch + 1))" ;;
        *) echo "next-version.sh: unknown bump '$bump' (want major, minor or patch)" >&2; exit 2 ;;
    esac
}

case "${1:-}" in
    bump)
        bump_from_messages
        ;;
    next)
        next_from_tags "${2:?usage: next-version.sh next major|minor|patch}"
        ;;
    "")
        cd "$(dirname "$0")/.."
        latest="$(git tag --list | latest_tag)"
        # Every commit subject since the last release, not bodies: mentioning
        # [minor] or [major] in a PR description must not trigger a bump, while
        # two merges sharing a release keep the strongest marker from their titles.
        bump="$(git log --format=%s ${latest:+"$latest..HEAD"} | bump_from_messages)"
        git tag --list | next_from_tags "$bump"
        ;;
    *)
        echo "usage: next-version.sh [bump | next major|minor|patch]" >&2
        exit 2
        ;;
esac
