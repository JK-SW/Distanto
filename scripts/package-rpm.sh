#!/usr/bin/env bash
# Linux: the .rpm package (Fedora, RHEL/AlmaLinux/Rocky 10) from the installed tree of
# scripts/stage-linux.sh, into $DIST (build/dist)/distanto-VERSION-1.ARCH.rpm, then checks it. Built where
# the .deb is (Ubuntu 24.04: glibc 2.39, as RHEL 10), with rpmbuild from Ubuntu's `rpm` package.
# Requires: rpm finds the system libraries the programs are linked to by their names (sonames, the
# same in every distribution); those SDL loads only when it runs (RUNTIME below) and the smart card
# service are named here. The libraries the client brings along (usr/lib/distanto/lib) neither
# provide nor require anything: the system's own OpenSSL or Kerberos stay the system's. The card's
# PKCS#11 module (e.g. ProID+) comes from its maker, not from the package.
# It adds Distanto's DNF repository (common.sh, LINUX_REPO_URL) and its key, so updates come with the
# system's (configuration files; dnf asks once whether to trust the key). The release workflow signs
# the package (scripts/make-linux-repo.sh).
# The texts of the description are the software centre's (the metainfo stage-linux.sh wrote from
# the catalog), so they are written in one place.
source "$(dirname "$0")/common.sh"

[[ $PLATFORM == linux ]] || die "Linux only"
STAGE="$BUILD/linux-root"
[[ -x "$STAGE/usr/bin/distanto" ]] || die "run scripts/stage-linux.sh first"
for tool in rpmbuild rpm python3; do
  command -v "$tool" >/dev/null || die "$tool not found (README.en.md, Linux)"
done

# What SDL opens itself when the window appears (X11 or Wayland, OpenGL/EGL, input, screen saver) and
# the SVG loader GTK draws the symbolic icons with: by soname, as rpm names libraries (64-bit).
RUNTIME=(libX11.so.6 libX11-xcb.so.1 libXext.so.6 libXcursor.so.1 libXi.so.6 libXrandr.so.2
  libXfixes.so.3 libxkbcommon.so.0 libwayland-client.so.0 libwayland-cursor.so.0 libwayland-egl.so.1
  libdecor-0.so.0 libEGL.so.1 libGL.so.1 libudev.so.1 libdbus-1.so.3 librsvg-2.so.2)
# Only recommended: the screen saver extension (SDL works without it; RHEL 10 does not ship it).
RECOMMENDED=(libXss.so.1)

# The version of what was staged (it may be older than VERSION if it was not staged again).
version="$(tr -d '[:space:]' <"$STAGE/usr/share/distanto/version")"
[[ "$version" == "$(tr -d '[:space:]' <"$ROOT/VERSION")" ]] \
  || die "the staged tree is version $version, not the one in VERSION – run scripts/stage-linux.sh again"
# rpm sorts `1.0.0~beta.1` before 1.0.0 (a hyphen is not allowed anywhere in its version).
rpm_version="${version//-/"~"}"
arch="$(uname -m)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
tree="$work/root"
cp -a "$STAGE" "$tree"
# Readable and runnable by everyone, written by root only, whatever the umask was.
chmod -R go+rX,go-w "$tree"
check_repository_key
repo_files=(/etc/yum.repos.d/distanto.repo /etc/pki/rpm-gpg/RPM-GPG-KEY-distanto)
install -d -m 755 "$tree/etc/yum.repos.d" "$tree/etc/pki/rpm-gpg"
install -m 644 "$LINUX_REPO_KEY" "$tree/etc/pki/rpm-gpg/RPM-GPG-KEY-distanto"
# $basearch is dnf's (x86_64). skip_if_unavailable, set explicitly (dnf 4 in RHEL 10 and its rebuilds
# defaults to False and then stops every update of the system when the repository cannot be reached:
# GitHub Pages down, no release for Linux yet): like apt, dnf then goes on without it, with a warning.
# The trade-off: a repository whose metadata signature fails is skipped with a warning too (updates of
# Distanto stop, nothing else); the signature of every package (gpgcheck) still refuses a bad one.
cat >"$tree/etc/yum.repos.d/distanto.repo" <<EOF
# Updates of Distanto, added by its package (removed with it).
[distanto]
name=Distanto
baseurl=$LINUX_REPO_URL/rpm/\$basearch
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-distanto
skip_if_unavailable=True
EOF
chmod 644 "$tree/etc/yum.repos.d/distanto.repo"
bundled="$tree/usr/lib/distanto/lib"
[[ -d $bundled ]] || die "$bundled is missing"

log "Writing the package's spec"
metainfo=("$STAGE"/usr/share/metainfo/*.metainfo.xml)
id="$(basename "${metainfo[0]}" .metainfo.xml)"
# The DNF repository's AppStream catalog needs it (make-linux-repo.sh, DesktopFiles.packageName).
grep -q '<pkgname>distanto</pkgname>' "${metainfo[0]}" || die "${metainfo[0]} does not name the package distanto"
read_metainfo() {
  python3 -I - "${metainfo[0]}" "$1" <<'PY'
import sys, textwrap, xml.etree.ElementTree as ET
LANG = "{http://www.w3.org/XML/1998/namespace}lang"
component = ET.parse(sys.argv[1]).getroot()
if sys.argv[2] == "summary":
    print(next(e.text for e in component.findall("summary") if LANG not in e.attrib))
else:
    paragraphs = [p.text for p in component.find("description").findall("p") if LANG not in p.attrib]
    print("\n\n".join(textwrap.fill(p, 79) for p in paragraphs))
PY
}
summary="$(read_metainfo summary)" || die "cannot read the summary from ${metainfo[0]}"
description="$(read_metainfo description)" || die "cannot read the description from ${metainfo[0]}"
# The sonames of the bundled libraries, as a pattern of rpm's dependency filter.
sonames="$(find "$bundled" -maxdepth 1 -name 'lib*.so*' -printf '%f\n' | sort -u | sed 's/[.+]/\\&/g' | paste -sd'|')"
[[ -n $sonames ]] || die "no bundled libraries in $bundled"
requires=""
for library in "${RUNTIME[@]}"; do requires+="Requires: $library()(64bit)"$'\n'; done
for library in "${RECOMMENDED[@]}"; do requires+="Recommends: $library()(64bit)"$'\n'; done
# The files outside its own directories, and its directories (other packages own /usr/share/… itself).
files="$(cd "$tree" && find usr -type f -o -type l | grep -Ev '^usr/(lib|share)/distanto/|^usr/share/doc/distanto/' \
  | sort | sed 's|^|/|')"
cat >"$work/distanto.spec" <<EOF
# The tree is built and checked by scripts/stage-linux.sh: installed as it is (no stripping, no
# debug package, no build-id links that would clash with the system's copies of the bundled libraries).
%global debug_package %{nil}
%global __os_install_post %{nil}
%global __arch_install_post %{nil}
%global _build_id_links none
# Compressed as Fedora and RHEL compress their packages.
%global _binary_payload w19.zstdio
%global __provides_exclude_from ^/usr/lib/distanto/.*\$
# Also Debian's symbol versions of libcurl (CURL_OPENSSL_4; Fedora's libcurl has none, which the
# dynamic linker accepts, saying "no version information available" when the app starts): libcurl.so.4
# itself stays required. rpm takes \\ for a backslash.
%global __requires_exclude ^((${sonames})|libcurl\\\\.so\\\\.4\\\\(CURL_)

Name: distanto
Version: $rpm_version
Release: 1
Summary: ${summary//%/%%}
License: LicenseRef-PolyForm-Shield-1.0.0
URL: https://github.com/JK-SW/Distanto
Packager: JK-SW <158572852+JK-SW@users.noreply.github.com>
# The smart card service; the type of .rdp files is registered by shared-mime-info's file trigger.
${requires}Requires: pcsc-lite
Requires: shared-mime-info

%description
${description//%/%%}

%install
cp -a "${tree//%/%%}/." "%{buildroot}/"

%files
%defattr(-,root,root,-)
/usr/lib/distanto
/usr/share/distanto
/usr/share/doc/distanto
$files
$(printf '%%config(noreplace) %s\n' "${repo_files[@]}")
EOF

log "Building the package"
mkdir -p "$DIST"
rpmbuild -bb --quiet --define "_topdir $work/rpmbuild" --define "_rpmdir $work/out" \
  --define "_build_name_fmt %%{NAME}-%%{VERSION}-%%{RELEASE}.%%{ARCH}.rpm" "$work/distanto.spec" \
  >"$work/rpmbuild.log" 2>&1 || { cat "$work/rpmbuild.log" >&2; die "rpmbuild failed"; }
built=("$work"/out/distanto-*.rpm)
[[ -f ${built[0]} ]] || die "rpmbuild made no package"
rpm_file="$DIST/$(basename "${built[0]}")"
rm -f "$DIST"/distanto-*.rpm
mv "${built[0]}" "$rpm_file"

log "Checking the package"
[[ "$(rpm -qp --qf '%{ARCH}' "$rpm_file" 2>/dev/null)" == "$arch" ]] || die "the package is not for $arch"
contents="$(rpm -qp --list "$rpm_file" 2>/dev/null)"
for file in /usr/bin/distanto /usr/lib/distanto/bin/sdl-freerdp "/usr/share/applications/$id.desktop" \
  "/usr/share/metainfo/$id.metainfo.xml" "/usr/share/icons/hicolor/scalable/apps/$id.svg" \
  "/usr/share/mime/packages/$id.xml"; do
  grep -qxF "$file" <<<"$contents" || die "$file is missing from the package"
done
# It owns no directory of the system (/usr/share/applications…).
for directory in /usr /usr/bin /usr/lib /usr/share /usr/share/applications /usr/share/icons /usr/share/mime \
  /etc /etc/yum.repos.d /etc/pki /etc/pki/rpm-gpg; do
  if grep -qxF "$directory" <<<"$contents"; then die "the package owns $directory"; fi
done
# The repository's files are its configuration files.
[[ "$(rpm -qp --configfiles "$rpm_file" 2>/dev/null | sort)" == "$(printf '%s\n' "${repo_files[@]}" | sort)" ]] \
  || die "the repository's files are not configuration files of the package"
# Every file belongs to root.
if rpm -qp --qf '[%{FILEUSERNAME}:%{FILEGROUPNAME}\n]' "$rpm_file" 2>/dev/null | grep -qv '^root:root$'; then
  die "files not owned by root"
fi
# Written by root only (not by its group or others).
if rpm -qp --qf '[%{FILEMODES:perms}\n]' "$rpm_file" 2>/dev/null | grep -qE '^.{5}w|^.{8}w'; then
  die "files writable by others than root"
fi
# It neither provides nor requires the libraries it brings along; it requires the system's.
provides="$(rpm -qp --provides "$rpm_file" 2>/dev/null)"
requirements="$(rpm -qp --requires "$rpm_file" 2>/dev/null)"
if grep -E "^(${sonames})" <<<"$provides" >/dev/null; then die "the package provides a bundled library"; fi
if grep -E "^(${sonames})" <<<"$requirements" >/dev/null; then die "the package requires a bundled library"; fi
for library in libgtk-4.so.1 libadwaita-1.so.0 libpcsclite.so.1 libc.so.6 "${RUNTIME[@]}"; do
  grep -qF "$library()(64bit)" <<<"$requirements" || die "the package does not require $library"
done
log "Package ready: $rpm_file ($(du -h "$rpm_file" | cut -f1))"
