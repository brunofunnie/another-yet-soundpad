#!/usr/bin/env bash
# Builds the Release app into build/ and reveals it in Finder.
# Drag it to /Applications if you want it permanently installed.
set -euo pipefail
cd "$(dirname "$0")/.."
APP_NAME="Soundboard for the masses.app"

if ! command -v xcodegen >/dev/null; then
  echo "xcodegen missing — install with: brew install xcodegen" >&2
  exit 1
fi

xcodegen generate
xcodebuild -project Soundboard.xcodeproj \
  -scheme Soundboard \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData \
  build | tail -2

rm -rf "build/$APP_NAME" build/Soundboard.app
cp -R "build/DerivedData/Build/Products/Release/$APP_NAME" build/

echo "Built: $(pwd)/build/$APP_NAME"
open -R "build/$APP_NAME"
