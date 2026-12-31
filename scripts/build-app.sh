#!/usr/bin/env bash
# Builds the Release app into build/dist/Distanto.app and a zip for distribution.
# Requires the helper (scripts/build-deps.sh && scripts/assemble-helper.sh).
source "$(dirname "$0")/common.sh"
"$ROOT/scripts/generate-project.sh"
xcodebuild -project "$ROOT/app/Distanto.xcodeproj" -scheme Distanto -configuration Release \
  -destination "platform=macOS,arch=arm64" -derivedDataPath "$BUILD/DerivedData" -quiet build
VERSION="$(tr -d '[:space:]' <"$ROOT/VERSION")"
DIST="$BUILD/dist"
rm -rf "$DIST"; mkdir -p "$DIST"
ditto "$BUILD/DerivedData/Build/Products/Release/Distanto.app" "$DIST/Distanto.app"
codesign --verify --deep --strict "$DIST/Distanto.app"
# Named as the Linux packages are: version, system, processor.
ARCHIVE="Distanto-$VERSION-macOS-arm64.zip"
ditto -c -k --keepParent "$DIST/Distanto.app" "$DIST/$ARCHIVE"
log "Built $DIST/Distanto.app and $ARCHIVE ($(du -sh "$DIST/$ARCHIVE" | cut -f1))"
