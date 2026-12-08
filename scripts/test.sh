#!/usr/bin/env bash
# All checks that must pass before a commit and in CI: lint, unit tests, app build, release script
# tests, the Linux text check's tests, localization.
source "$(dirname "$0")/common.sh"
cd "$ROOT"

log "SwiftLint"
swiftlint lint --strict --quiet

log "swift-format"
swift format lint --strict -r app/DistantoKit/Sources app/DistantoKit/Tests app/Distanto app/DistantoUITests app/RenameBridge \
  app/DistantoLinux/Sources app/DistantoLinux/Tests app/DistantoLinux/Package.swift

log "Unit tests (DistantoKit)"
# With the assembled helper the tests also check it accepts Distanto's arguments and still logs
# the texts the status display depends on.
if [[ -x "$HELPER/$CLIENT" ]]; then export DISTANTO_HELPER="$HELPER"; fi
swift test --package-path app/DistantoKit --quiet

log "App build"
"$ROOT/scripts/generate-project.sh"
xcodebuild -project app/Distanto.xcodeproj -scheme Distanto -configuration Debug \
  -destination "platform=macOS,arch=arm64" -derivedDataPath "$BUILD/DerivedData" -quiet build
# The helper embedded by the build phase must be inside the app's signature (UI tests use this app).
codesign --verify --deep --strict "$BUILD/DerivedData/Build/Products/Debug/Distanto.app"
# Automatic update checks are on without Sparkle asking (the UI tests always turn them off).
checks="$(/usr/libexec/PlistBuddy -c 'Print :SUEnableAutomaticChecks' \
  "$BUILD/DerivedData/Build/Products/Debug/Distanto.app/Contents/Info.plist" 2>/dev/null || true)"
[[ "$checks" == true ]] || die "Info.plist: SUEnableAutomaticChecks is '$checks', not true"

log "Transitional update build (RenameBridge)"
xcodebuild -project app/Distanto.xcodeproj -scheme RenameBridge -configuration Debug \
  -destination "platform=macOS,arch=arm64" -derivedDataPath "$BUILD/DerivedData" -quiet build
bridge="$BUILD/DerivedData/Build/Products/Debug/CardGate.app"
codesign --verify --deep --strict "$bridge"
[[ -x "$bridge/Contents/Resources/Distanto.app/Contents/MacOS/Distanto" ]] || die "the bridge does not carry Distanto.app"

"$ROOT/scripts/test-release-scripts.sh"
"$ROOT/scripts/test-linux-texts.sh"
"$ROOT/scripts/check-localization.sh"
log "All checks passed"
