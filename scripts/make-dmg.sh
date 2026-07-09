#!/usr/bin/env bash
# Builds the Release app and packages it as a distributable DMG in build/.
# Usage: scripts/make-dmg.sh [version]   (default: dev)
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:-dev}"
APP_NAME="Another Yet Soundpad"
DMG="build/Another-Yet-Soundpad-${VERSION}.dmg"

./scripts/build-app.sh

STAGING=$(mktemp -d)
trap 'rm -rf "$STAGING"' EXIT
cp -R "build/${APP_NAME}.app" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

rm -f "$DMG"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
echo "DMG: $(pwd)/$DMG"
