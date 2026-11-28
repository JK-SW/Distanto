#!/usr/bin/env bash
# Generates app/Distanto.xcodeproj from app/project.yml with the version from VERSION.
source "$(dirname "$0")/common.sh"
command -v xcodegen >/dev/null || die "xcodegen not found (brew install xcodegen)"
DISTANTO_VERSION="$(tr -d '[:space:]' <"$ROOT/VERSION")"
DISTANTO_BUILD="$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 1)"
# Public half of the EdDSA key that signs updates (the private key is a GitHub Actions secret).
DISTANTO_SPARKLE_PUBLIC_KEY="$(tr -d '[:space:]' <"$ROOT/app/sparkle-public-key.txt" 2>/dev/null || true)"
# The app embeds the helper; without it Xcode stops at the build phase with a less helpful error.
[[ -x "$HELPER/$CLIENT" ]] ||
  die "FreeRDP helper not found in $HELPER – run scripts/build-deps.sh and scripts/assemble-helper.sh"
DISTANTO_HELPER_DIR="$HELPER"
export DISTANTO_VERSION DISTANTO_BUILD DISTANTO_SPARKLE_PUBLIC_KEY DISTANTO_HELPER_DIR
[[ "$DISTANTO_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "VERSION must be X.Y.Z, got '$DISTANTO_VERSION'"
xcodegen generate --quiet --spec "$ROOT/app/project.yml" --project "$ROOT/app"
log "Generated app/Distanto.xcodeproj (version $DISTANTO_VERSION, build $DISTANTO_BUILD)"
