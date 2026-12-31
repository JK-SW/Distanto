#!/usr/bin/env bash
# Linux: the app in the layout it is installed in (/usr), in $BUILD/linux-root – what the packages
# install (DESTDIR):
#   usr/bin/distanto                            the app (release build; Swift's libraries linked in,
#                                               so it needs only the system's GTK 4, libadwaita,
#                                               pcsc-lite and curl)
#   usr/lib/distanto/                           the RDP client (scripts/assemble-helper.sh)
#   usr/share/distanto/Localizable.xcstrings    the texts: the catalog the macOS app compiles
#   usr/share/distanto/version                  VERSION (the diagnostics, `distanto --version`)
#   usr/share/distanto/icons/hicolor            the app's own symbolic icons (AppStyle)
#   usr/share/doc/distanto/                     the licence and the third-party notices
#   usr/share/applications, metainfo, icons,    the menu entry, the software centre's description,
#     mime/packages                             the icon and the type of .rdp files (DesktopFiles in
#                                               DistantoKit, translated from the catalog)
# The app finds the rest relative to itself (LinuxPaths, Texts.catalogLocations), so the tree works
# wherever it is unpacked when started directly; the menu entry starts `distanto` from PATH, as
# installed in /usr/bin by the packages. Then checks it: Swift is linked in, the libraries are there, the app
# reads its version.
source "$(dirname "$0")/common.sh"

[[ $PLATFORM == linux ]] || die "Linux only"
[[ -x "$HELPER/$CLIENT" ]] || die "run scripts/assemble-helper.sh first"
command -v swift >/dev/null || die "swift not found (README.en.md, Linux)"
for tool in desktop-file-validate appstreamcli update-mime-database; do
  command -v "$tool" >/dev/null || die "$tool not found (README.en.md, Linux)"
done

STAGE="$BUILD/linux-root"
package="$ROOT/app/DistantoLinux"
version="$(tr -d '[:space:]' <"$ROOT/VERSION")"
build=(-c release --static-swift-stdlib --package-path "$package")

log "Building the app (release)"
swift build "${build[@]}"
bin="$(swift build "${build[@]}" --show-bin-path)"
# The release date of VERSION (none for a version not released yet). Between releases VERSION is
# still the last release's, as everywhere in the app (`--version`, About); packages are built
# only from the release. Compared as text: a version may hold characters a pattern would read
# otherwise (`1.0.0+1`); spaces and a CR at the end of the line do not count.
released="$(awk -v heading="## [$version] - " 'index($0, heading) == 1 {
  date = substr($0, length(heading) + 1)
  sub(/[ \t\r]+$/, "", date)
  if (date ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/) print date
}' "$ROOT/CHANGELOG.md")"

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
cp -R "$ROOT/app/DistantoLinux/Resources/icons" "$STAGE/usr/share/distanto/icons"
cp "$ROOT/LICENSE" "$ROOT/NOTICE" "$STAGE/usr/share/doc/distanto/"
"$ROOT/scripts/third-party-notices.sh" --linux-app >"$STAGE/usr/share/doc/distanto/ThirdPartyNotices.txt"
"$bin/distanto-desktop-files" "$ROOT/app/Distanto/Resources/Localizable.xcstrings" \
  "$ROOT/app/DistantoLinux/Resources/distanto.svg" "$STAGE/usr/share" ${released:+"$version" "$released"}

log "Checking the installed layout"
missing="$(ldd "$STAGE/usr/bin/distanto" \
  | grep -E 'not found|libswift|libFoundation|lib_Foundation|libdispatch|libBlocksRuntime' || true)"
[[ -z "$missing" ]] || die "the app needs libraries the system does not have: $missing"
# The version file next to the app (the catalog's location there: DistantoLinuxTests).
shown="$("$STAGE/usr/bin/distanto" --version)"
[[ "$shown" == "Distanto $version" ]] || die "the app shows \"$shown\", not \"Distanto $version\""
# Patch 0029: the client uses UTF-8 (else X11 shows the window titles as Latin-1) and logs it after
# reading the log level from its command line, also in a language with other case rules.
LANG=tr_TR.UTF-8 "$STAGE/usr/lib/distanto/bin/sdl-freerdp" /log-level:INFO /buildconfig 2>&1 \
  | grep -q "character set of the window titles: UTF-8" \
  || die "the client does not use UTF-8 for the window titles (patch 0029)"
# Patch 0030: the connection bar (on macOS the title bar has its controls; there it is left out).
grep -q "the user chose Disconnect in the connection bar" "$STAGE/usr/lib/distanto/bin/sdl-freerdp" \
  || die "the client lacks the connection bar (patch 0030)"
# The smoke test finds the bar's buttons by this line (scripts/smoke-headless.sh).
grep -q "connection bar layout: " "$STAGE/usr/lib/distanto/bin/sdl-freerdp" \
  || die "the client does not log where the connection bar's buttons are (patch 0030)"
# Patch 0037: built with xdg_activation, without which no other window comes forward on Wayland.
grep -q "xdg_activation_v1" "$STAGE/usr/lib/distanto/bin/sdl-freerdp" \
  || die "the client cannot bring another remote desktop forward on Wayland (patch 0037)"
for file in usr/lib/distanto/bin/sdl-freerdp usr/share/distanto/Localizable.xcstrings \
  usr/share/distanto/icons/hicolor/scalable/actions/distanto-card-symbolic.svg; do
  [[ -f "$STAGE/$file" ]] || die "$file is missing"
done
# Named by the app's ID (DesktopFiles.linuxApplicationID): one of each.
share="$STAGE/usr/share"
entry=("$share"/applications/*.desktop)
id="$(basename "${entry[0]}" .desktop)"
[[ ${#entry[@]} -eq 1 && -f "$share/metainfo/$id.metainfo.xml" && -f "$share/icons/hicolor/scalable/apps/$id.svg" \
  && -f "$share/mime/packages/$id.xml" ]] || die "the menu entry, description, icon and file type do not match"
desktop-file-validate "${entry[0]}"
# Without the network: the URLs are not fetched (CI, a build without access).
appstreamcli validate --no-net --explain "$share/metainfo/$id.metainfo.xml"
# The file type as the system reads it: into a separate database (the packages' triggers update
# the system's), which then knows the type the menu entry opens.
data="$(mktemp -d)"
trap 'rm -rf "$data"' EXIT
mime="$data/mime"
mkdir -p "$mime/packages"
cp "$share/mime/packages/$id.xml" "$mime/packages/"
# In the search path it is given: otherwise it notes that applications would not find it.
XDG_DATA_HOME="$data" XDG_DATA_DIRS="$data" update-mime-database "$mime"
types="$(sed -n 's/^MimeType=//p' "${entry[0]}")"
[[ -n "$types" ]] || die "the menu entry opens no file type"
IFS=';' read -ra types <<<"$types"
for type in "${types[@]}"; do
  [[ -f "$mime/$type.xml" ]] || die "the menu entry opens $type, which $id.xml does not define"
done

log "Installed layout ready in $STAGE ($(du -sh "$STAGE" | cut -f1))"
