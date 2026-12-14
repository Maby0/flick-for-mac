#!/bin/sh
# Package the app for a GitHub release: dist/Flick-<version>.zip plus its SHA-256.
# Usage: scripts/release.sh
#
# The app is not notarised, so macOS asks the person installing it to approve it once
# (see "Install" in the README). Set FLICK_SIGN_IDENTITY to sign every release with the
# same certificate; otherwise bundle.sh picks one (see its header).
set -eu
cd "$(dirname "$0")/.."

[ -z "$(git status --porcelain)" ] || echo "WARNING: uncommitted changes are going into this release." >&2
scripts/bundle.sh
VERSION=$(cat VERSION)
ZIP=dist/Flick-$VERSION.zip
mkdir -p dist
rm -f "$ZIP"
ditto -c -k --keepParent build/Flick.app "$ZIP"
shasum -a 256 "$ZIP"
echo "Built $ZIP"
