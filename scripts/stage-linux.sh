#!/usr/bin/env bash
# Linux: the app in the layout it is installed in (/usr), in $BUILD/linux-root – what the packages
# install (DESTDIR):
#   usr/bin/distanto                            the app (release build; Swift's libraries linked in,
#                                               so it needs only the system's GTK 4, libadwaita,
#                                               pcsc-lite and curl)
#   usr/lib/distanto/                           the RDP client (scripts/assemble-helper.sh)
#   usr/share/distanto/Localizable.xcstrings    the texts: the catalog the macOS app compiles
#   usr/share/distanto/version                  VERSION (the diagnostics, `distanto --version`)
#   usr/share/doc/distanto/                     the licence and the third-party notices
# The app finds the rest relative to itself (LinuxPaths, Texts.catalogLocations), so the tree works
# wherever it is unpacked. Then checks it: Swift is linked in, the libraries are there, the app
# reads its version.
source "$(dirname "$0")/common.sh"

[[ $PLATFORM == linux ]] || die "Linux only"
[[ -x "$HELPER/$CLIENT" ]] || die "run scripts/assemble-helper.sh first"
command -v swift >/dev/null || die "swift not found (README.en.md, Linux)"

STAGE="$BUILD/linux-root"
package="$ROOT/app/DistantoLinux"
version="$(tr -d '[:space:]' <"$ROOT/VERSION")"
build=(-c release --static-swift-stdlib --package-path "$package")

log "Building the app (release)"
swift build "${build[@]}"
bin="$(swift build "${build[@]}" --show-bin-path)"

log "Assembling $STAGE"
rm -rf "$STAGE"
mkdir -p "$STAGE/usr/bin" "$STAGE/usr/lib" "$STAGE/usr/share/distanto" "$STAGE/usr/share/doc/distanto"
strip -o "$STAGE/usr/bin/distanto" "$bin/distanto"
chmod 755 "$STAGE/usr/bin/distanto"
cp -a "$HELPER" "$STAGE/usr/lib/distanto"
# One file of notices for both: the client's and the app's.
rm "$STAGE/usr/lib/distanto/ThirdPartyNotices.txt"
cp "$ROOT/app/Distanto/Resources/Localizable.xcstrings" "$STAGE/usr/share/distanto/"
printf '%s\n' "$version" >"$STAGE/usr/share/distanto/version"
cp "$ROOT/LICENSE" "$ROOT/NOTICE" "$STAGE/usr/share/doc/distanto/"
"$ROOT/scripts/third-party-notices.sh" --linux-app >"$STAGE/usr/share/doc/distanto/ThirdPartyNotices.txt"

log "Checking the installed layout"
missing="$(ldd "$STAGE/usr/bin/distanto" \
  | grep -E 'not found|libswift|libFoundation|lib_Foundation|libdispatch|libBlocksRuntime' || true)"
[[ -z "$missing" ]] || die "the app needs libraries the system does not have: $missing"
# The version file next to the app (the catalog's location there: DistantoLinuxTests).
shown="$("$STAGE/usr/bin/distanto" --version)"
[[ "$shown" == "Distanto $version" ]] || die "the app shows \"$shown\", not \"Distanto $version\""
for file in usr/lib/distanto/bin/sdl-freerdp usr/share/distanto/Localizable.xcstrings; do
  [[ -f "$STAGE/$file" ]] || die "$file is missing"
done

log "Installed layout ready in $STAGE ($(du -sh "$STAGE" | cut -f1))"
