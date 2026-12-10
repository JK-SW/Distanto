#!/usr/bin/env bash
# Linux: the .deb package (Debian, Ubuntu, Mint…) from the installed tree of scripts/stage-linux.sh,
# into $DIST (build/dist)/distanto_VERSION_ARCH.deb, then checks it.
# Depends: the system's libraries the app and the client are linked to (dpkg-shlibdeps), those SDL
# loads only when it runs (RUNTIME below) and the smart card service. The card's PKCS#11 module
# (e.g. ProID+) comes from its maker, not from the package.
# It adds Distanto's APT repository (common.sh, LINUX_REPO_URL) and its key, so updates come with the
# system's: configuration files of the package (kept by `apt remove`, removed by `apt purge`).
# The texts of the description are the software centre's (the metainfo stage-linux.sh wrote from
# the catalog), so they are written in one place.
source "$(dirname "$0")/common.sh"

[[ $PLATFORM == linux ]] || die "Linux only"
STAGE="$BUILD/linux-root"
[[ -x "$STAGE/usr/bin/distanto" ]] || die "run scripts/stage-linux.sh first"
for tool in dpkg-deb dpkg-shlibdeps python3; do
  command -v "$tool" >/dev/null || die "$tool not found (README.en.md, Linux)"
done

# What SDL opens itself when the window appears (X11 or Wayland, OpenGL/EGL, input, screen saver) and
# the SVG loader GTK 4.14 draws the symbolic icons with (GTK only recommends it); dpkg-shlibdeps sees
# only what the programs are linked to. Names as in Ubuntu 24.04 and Debian 13.
RUNTIME=(libx11-6 libx11-xcb1 libxext6 libxcursor1 libxi6 libxrandr2 libxss1 libxfixes3 libxkbcommon0
  libwayland-client0 libwayland-cursor0 libwayland-egl1 libdecor-0-0 libegl1 libgl1 libudev1 libdbus-1-3
  librsvg2-common)

# The version of what was staged (it may be older than VERSION if it was not staged again).
version="$(tr -d '[:space:]' <"$STAGE/usr/share/distanto/version")"
[[ "$version" == "$(tr -d '[:space:]' <"$ROOT/VERSION")" ]] \
  || die "the staged tree is version $version, not the one in VERSION – run scripts/stage-linux.sh again"
# Debian sorts `1.0.0-beta.1` (upstream 1.0.0, revision beta.1) after 1.0.0, `1.0.0~beta.1` before it
# (every hyphen: one would start the revision).
debian_version="${version//-/"~"}"
arch="$(dpkg --print-architecture)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
tree="$work/root"
cp -a "$STAGE" "$tree"
# Readable and runnable by everyone, written by root only, whatever the umask was.
chmod -R go+rX,go-w "$tree"
mkdir -m 755 "$tree/DEBIAN"

log "Adding the package repository"
check_repository_key
install -d -m 755 "$tree/etc/apt/sources.list.d" "$tree/etc/apt/keyrings"
install -m 644 "$LINUX_REPO_KEY" "$tree/etc/apt/keyrings/distanto.asc"
cat >"$tree/etc/apt/sources.list.d/distanto.sources" <<EOF
# Updates of Distanto, added by its package (\`apt purge distanto\` removes them).
Types: deb
URIs: $LINUX_REPO_URL/deb
Suites: stable
Components: main
Architectures: $arch
Signed-By: /etc/apt/keyrings/distanto.asc
EOF
chmod 644 "$tree/etc/apt/sources.list.d/distanto.sources"
conffiles=(/etc/apt/sources.list.d/distanto.sources /etc/apt/keyrings/distanto.asc)
printf '%s\n' "${conffiles[@]}" >"$tree/DEBIAN/conffiles"

log "Finding the libraries it needs"
# dpkg-shlibdeps wants a source package's control file and the files in the package's tree (DEBIAN
# next to usr), where it finds the libraries the client brings along ($ORIGIN).
mkdir "$work/debian"
printf 'Source: distanto\n\nPackage: distanto\nArchitecture: %s\n' "$arch" >"$work/debian/control"
elves=()
while IFS= read -r -d '' file; do
  [[ "$(head -c 4 "$file" | od -An -tx1 | tr -d ' \n')" == 7f454c46 ]] && elves+=("${file#"$work/"}")
done < <(find "$tree/usr" -type f -print0)
# Its warnings are about libraries GTK brings anyway (linked but unused) and about merged /usr:
# shown only when it fails.
linked="$(cd "$work" && dpkg-shlibdeps -O "${elves[@]}" 2>"$work/shlibdeps.log")" \
  || { cat "$work/shlibdeps.log" >&2; die "dpkg-shlibdeps failed"; }
linked="${linked#shlibs:Depends=}"
[[ -n "$linked" ]] || die "dpkg-shlibdeps found no libraries"

log "Writing the package's control file"
metainfo=("$tree"/usr/share/metainfo/*.metainfo.xml)
# The DNF repository's AppStream catalog needs it (make-linux-repo.sh, DesktopFiles.packageName).
grep -q '<pkgname>distanto</pkgname>' "${metainfo[0]}" || die "${metainfo[0]} does not name the package distanto"
description="$(python3 -I - "${metainfo[0]}" <<'PY'
import sys, textwrap, xml.etree.ElementTree as ET
LANG = "{http://www.w3.org/XML/1998/namespace}lang"
component = ET.parse(sys.argv[1]).getroot()
summary = next(e.text for e in component.findall("summary") if LANG not in e.attrib)
paragraphs = [p.text for p in component.find("description").findall("p") if LANG not in p.attrib]
# The first line, then the long description: each line starts with a space, " ." between paragraphs.
print(summary)
print("\n .\n".join("\n".join(" " + line for line in textwrap.wrap(p, 79)) for p in paragraphs))
PY
)" || die "cannot read the description from ${metainfo[0]}"
depends="$linked"
# The smart card service; shared-mime-info registers the type of .rdp files (its trigger).
for package in "${RUNTIME[@]}" pcscd shared-mime-info; do  # each once
  [[ ", $linked," =~ ,\ ${package}[\ ,] ]] || depends+=", $package"
done
cat >"$tree/DEBIAN/control" <<EOF
Package: distanto
Version: $debian_version
Architecture: $arch
Maintainer: JK-SW <158572852+JK-SW@users.noreply.github.com>
Installed-Size: $(du -sk --exclude=DEBIAN "$tree" | cut -f1)
Depends: $depends
Section: net
Priority: optional
Homepage: https://github.com/JK-SW/Distanto
Description: $description
EOF

log "Building the package"
mkdir -p "$DIST"
deb="$DIST/distanto_${debian_version}_${arch}.deb"
rm -f "$deb"
dpkg-deb --root-owner-group -Zxz --build "$tree" "$deb" >/dev/null

log "Checking the package"
dpkg-deb --field "$deb" Package Version Depends >/dev/null || die "the package's control file is unreadable"
contents="$(dpkg-deb --contents "$deb")"
# The desktop's files are named by the app's ID (DesktopFiles.linuxApplicationID, one menu entry).
id="$(basename "${metainfo[0]}" .metainfo.xml)"
for file in ./usr/bin/distanto ./usr/lib/distanto/bin/sdl-freerdp "./usr/share/applications/$id.desktop" \
  "./usr/share/metainfo/$id.metainfo.xml" "./usr/share/icons/hicolor/scalable/apps/$id.svg" \
  "./usr/share/mime/packages/$id.xml"; do
  awk -v file="$file" '$1 ~ /^-/ && $NF == file { found = 1 } END { exit !found }' <<<"$contents" \
    || die "$file is missing from the package"
done
# The repository's files are its configuration files.
[[ "$(dpkg-deb --info "$deb" conffiles)" == "$(printf '%s\n' "${conffiles[@]}")" ]] \
  || die "the repository's files are not configuration files of the package"
for file in "${conffiles[@]}"; do
  awk -v file=".$file" '$1 ~ /^-/ && $NF == file { found = 1 } END { exit !found }' <<<"$contents" \
    || die "$file is missing from the package"
done
# Every file belongs to root (the user who built it does not own files on the installed system).
if awk '{ print $2 }' <<<"$contents" | grep -qv '^root/root$'; then die "files not owned by root"; fi
log "Package ready: $deb ($(du -h "$deb" | cut -f1))"
