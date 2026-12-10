#!/usr/bin/env bash
# Linux: the package repositories of a release, for the repository's GitHub Pages (release workflow).
#   scripts/make-linux-repo.sh <site directory> <package.deb> <package.rpm>
# Writes into the (new or empty) site directory:
#   deb/  APT: dists/stable/{InRelease,Release,Release.gpg,main/binary-ARCH/Packages*}, pool/…/*.deb
#   rpm/  DNF: ARCH/*.rpm and ARCH/repodata/ (repomd.xml signed: repomd.xml.asc; AppStream catalog)
#   distanto.asc  the public key
#   index.html    a page for people: the version, the download and setting the repositories up by hand
#                 (deb/distanto.sources and rpm/distanto.repo: the packages' own files, taken from them;
#                 Ubuntu's desktop has wget, not curl; Fedora and RHEL have curl). verify-linux-repo.sh
#                 runs the page's commands.
# Only the given (newest) version: the repositories offer updates, older versions stay in GitHub
# Releases. The .rpm is signed in place (dnf checks the package's signature too) – the release
# attaches that signed file. The key is the only secret key in GNUPGHOME (without a passphrase) and
# must be the one the packages trust ($LINUX_REPO_KEY, app/linux-repository-key.asc); everything is
# checked with that public key before it is published.
# Needs gpg, gpgv, apt-ftparchive (apt-utils), rpmsign, rpmkeys and rpm2cpio (rpm), cpio, createrepo_c
# (and modifyrepo_c), python3.
source "$(dirname "$0")/common.sh"

[[ $# -eq 3 ]] || die "usage: $0 <site directory> <package.deb> <package.rpm>"
site="$1" deb="$2" rpm_package="$3"
[[ -f $deb && $deb == *.deb ]] || die "$deb is not a .deb package"
[[ -f $rpm_package && $rpm_package == *.rpm ]] || die "$rpm_package is not an .rpm package"
for tool in gpg gpgv apt-ftparchive rpm rpmsign rpmkeys rpm2cpio cpio createrepo_c modifyrepo_c python3 dpkg-deb xz; do
  command -v "$tool" >/dev/null || die "$tool not found"
done
check_repository_key
# Installations need time to get a release with the extended key before this one expires.
[[ -z $REPO_KEY_DAYS_LEFT || $REPO_KEY_DAYS_LEFT -ge 90 ]] \
  || die "the key of the package repositories expires in $REPO_KEY_DAYS_LEFT days: extend it first (CLAUDE.md)"
mkdir -p "$site"
[[ -z "$(ls -A "$site")" ]] || die "$site is not empty"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

log "Checking the signing key"
[[ "$(gpg --batch --with-colons --list-secret-keys 2>/dev/null | grep -c '^sec:')" == 1 ]] \
  || die "GNUPGHOME must hold exactly one secret key"
fingerprint="$(gpg --batch --with-colons --list-secret-keys | awk -F: '$1 == "fpr" { print $10; exit }')"
trusted="$(gpg --batch --with-colons --import-options show-only --import "$LINUX_REPO_KEY" 2>/dev/null \
  | awk -F: '$1 == "fpr" { print $10; exit }')"
[[ "$fingerprint" == "$trusted" ]] \
  || die "the signing key ($fingerprint) is not the one the packages trust ($trusted, $LINUX_REPO_KEY)"
# The public key as a keyring for gpgv, and in an empty rpm database, to check what was signed.
gpg --batch --dearmor <"$LINUX_REPO_KEY" >"$work/trusted.gpg"
rpmkeys --dbpath "$work/rpmdb" --import "$LINUX_REPO_KEY"
sign=(gpg --batch --yes --pinentry-mode error --local-user "$fingerprint" --digest-algo SHA512)

arch="$(dpkg-deb --field "$deb" Architecture)"
[[ -n $arch ]] || die "cannot read the architecture of $deb"
rpm_arch="$(rpm -qp --qf '%{ARCH}' "$rpm_package" 2>/dev/null)"
[[ -n $rpm_arch ]] || die "cannot read the architecture of $rpm_package"

log "APT repository"
apt_root="$site/deb"
pool="pool/main/d/distanto"
install -d "$apt_root/$pool" "$apt_root/dists/stable/main/binary-$arch"
install -m 644 "$deb" "$apt_root/$pool/"
(
  cd "$apt_root" || exit 1
  apt-ftparchive packages "$pool" >"dists/stable/main/binary-$arch/Packages"
  gzip -9n -k "dists/stable/main/binary-$arch/Packages"
  xz -9 -k "dists/stable/main/binary-$arch/Packages"
  # No Valid-Until: a repository that has had no release for a while stays valid. Acquire-By-Hash:
  # apt fetches the index by the hash InRelease names (by-hash/ below), so an older Packages still in
  # the cache of GitHub Pages (up to 10 minutes after a release) does not fail the update.
  apt-ftparchive -o APT::FTPArchive::Release::Origin=Distanto -o APT::FTPArchive::Release::Label=Distanto \
    -o APT::FTPArchive::Release::Acquire-By-Hash=yes \
    -o APT::FTPArchive::Release::Suite=stable -o APT::FTPArchive::Release::Codename=stable \
    -o APT::FTPArchive::Release::Architectures="$arch" -o APT::FTPArchive::Release::Components=main \
    release dists/stable >"$work/Release"
  mv "$work/Release" dists/stable/Release
  # After the Release file, which lists the indexes only once.
  index="dists/stable/main/binary-$arch"
  for hash in sha256 sha512; do
    directory="$index/by-hash/${hash^^}"
    install -d "$directory"
    for file in "$index"/Packages*; do
      cp "$file" "$directory/$("${hash}sum" "$file" | cut -d' ' -f1)"
    done
  done
)
"${sign[@]}" --clearsign --output "$apt_root/dists/stable/InRelease" "$apt_root/dists/stable/Release"
"${sign[@]}" --armor --detach-sign --output "$apt_root/dists/stable/Release.gpg" "$apt_root/dists/stable/Release"
gpgv --keyring "$work/trusted.gpg" "$apt_root/dists/stable/InRelease" 2>/dev/null \
  || die "InRelease does not verify with $LINUX_REPO_KEY"
gpgv --keyring "$work/trusted.gpg" "$apt_root/dists/stable/Release.gpg" "$apt_root/dists/stable/Release" 2>/dev/null \
  || die "Release.gpg does not verify with $LINUX_REPO_KEY"
grep -q "^Filename: $pool/$(basename "$deb")$" "$apt_root/dists/stable/main/binary-$arch/Packages" \
  || die "the APT index does not list $(basename "$deb")"
grep -q '^Acquire-By-Hash: yes$' "$apt_root/dists/stable/Release" || die "the Release file lacks Acquire-By-Hash"
[[ -f "$apt_root/dists/stable/main/binary-$arch/by-hash/SHA256/$(sha256sum \
  "$apt_root/dists/stable/main/binary-$arch/Packages.xz" | cut -d' ' -f1)" ]] || die "by-hash/SHA256 is incomplete"

log "DNF repository"
rpm_root="$site/rpm/$rpm_arch"
install -d "$rpm_root"
install -m 644 "$rpm_package" "$rpm_root/"
signed="$rpm_root/$(basename "$rpm_package")"
# (It says it cannot set GPG_TTY without a terminal: shown only when it fails.)
rpmsign --addsign --define "_gpg_name $fingerprint" --define "_gpg_digest_algo sha512" "$signed" \
  >"$work/rpmsign.log" 2>&1 || { cat "$work/rpmsign.log" >&2; die "rpmsign failed"; }
rpmkeys --dbpath "$work/rpmdb" --checksig "$signed" | grep -q ': digests signatures OK$' \
  || die "the signature of $(basename "$signed") does not verify with $LINUX_REPO_KEY"
createrepo_c --quiet --checksum sha256 "$rpm_root" >/dev/null || die "createrepo_c failed"
# The software centre's catalog (AppStream, like RPM Fusion's): Fedora's dnf stores it in
# /var/cache/swcatalog/xml (libdnf5-plugin-appstream), where GNOME Software matches the package's
# updates to the app by <pkgname> – without it, it lists them only among the system updates (it does
# not match by the installed metainfo). The component is the package's own metainfo.
rpm2cpio "$rpm_package" | cpio --quiet -i --to-stdout './usr/share/metainfo/*.metainfo.xml' >"$work/metainfo.xml" \
  || die "$rpm_package has no metainfo"
rpm2cpio "$rpm_package" | cpio --quiet -i --to-stdout './usr/share/applications/*.desktop' >"$work/entry.desktop" \
  || die "$rpm_package has no menu entry"
python3 -I - "$work/metainfo.xml" "$work/appstream.xml" "$work/entry.desktop" <<'PY' \
  || die "cannot write the AppStream catalog"
import sys, xml.etree.ElementTree as ET
component = ET.parse(sys.argv[1]).getroot()
assert component.tag == "component" and component.findtext("pkgname") == "distanto", "no <pkgname>distanto</pkgname>"
# A catalog translates the whole description, not each paragraph: one <description> per language. The
# metainfo leaves out a translation that is the same as the source text (DesktopFiles): the source
# paragraph stands in for it, else the translated description would lack it.
LANG = "{http://www.w3.org/XML/1998/namespace}lang"
description = component.find("description")
paragraphs = []  # each source paragraph with its translations
for paragraph in description:
    language = paragraph.attrib.pop(LANG, None)
    if language is None:
        paragraphs.append((paragraph, {}))
    else:
        paragraphs[-1][1][language] = paragraph
languages = sorted({language for _, translations in paragraphs for language in translations})
position = list(component).index(description)
component.remove(description)
for offset, language in enumerate([None, *languages]):
    translated = ET.Element("description", {LANG: language} if language else {})
    for source, translations in paragraphs:
        chosen = translations.get(language, source) if language else source
        copy = ET.SubElement(translated, "p")
        copy.text = chosen.text
    component.insert(position + offset, translated)
# Its icon (installed with the app): the software centre shows it with the update.
icon = ET.Element("icon", {"type": "stock"})
icon.text = component.findtext("id")
component.insert(list(component).index(component.find("launchable")), icon)
# And its categories, from the menu entry (as a catalog generator adds them).
entry = dict(line.split("=", 1) for line in open(sys.argv[3], encoding="utf-8").read().splitlines() if "=" in line)
categories = ET.Element("categories")
for name in filter(None, entry.get("Categories", "").split(";")):
    ET.SubElement(categories, "category").text = name
assert len(categories), "the menu entry has no categories"
component.insert(list(component).index(icon), categories)
catalog = ET.Element("components", {"version": "0.16", "origin": "distanto"})
catalog.append(component)
ET.indent(catalog)
ET.ElementTree(catalog).write(sys.argv[2], encoding="UTF-8", xml_declaration=True)
PY
modifyrepo_c --no-compress --mdtype=appstream "$work/appstream.xml" "$rpm_root/repodata" >"$work/modifyrepo.log" 2>&1 \
  || { cat "$work/modifyrepo.log" >&2; die "modifyrepo_c failed"; }
grep -q '<data type="appstream">' "$rpm_root/repodata/repomd.xml" || die "repomd.xml does not list the AppStream catalog"
"${sign[@]}" --armor --detach-sign --output "$rpm_root/repodata/repomd.xml.asc" "$rpm_root/repodata/repomd.xml"
gpgv --keyring "$work/trusted.gpg" "$rpm_root/repodata/repomd.xml.asc" "$rpm_root/repodata/repomd.xml" 2>/dev/null \
  || die "repomd.xml.asc does not verify with $LINUX_REPO_KEY"

install -m 644 "$LINUX_REPO_KEY" "$site/distanto.asc"

log "Page and the repositories' files for setting them up by hand"
# The very files the packages install: set up by hand first, the package later finds them unchanged
# (no question about a changed configuration file).
dpkg-deb --fsys-tarfile "$deb" | tar -xO ./etc/apt/sources.list.d/distanto.sources >"$site/deb/distanto.sources" \
  || die "$deb has no /etc/apt/sources.list.d/distanto.sources"
rpm2cpio "$rpm_package" | cpio --quiet -i --to-stdout ./etc/yum.repos.d/distanto.repo >"$site/rpm/distanto.repo" \
  || die "$rpm_package has no /etc/yum.repos.d/distanto.repo"
[[ -s "$site/deb/distanto.sources" && -s "$site/rpm/distanto.repo" ]] || die "the repositories' files are empty"
version="$(dpkg-deb --field "$deb" Version)"
# The fingerprint in groups of four, as gpg shows it.
spaced="$(printf '%s' "$fingerprint" | sed 's/..../& /g; s/ $//')"
[[ $spaced == *[!\ ] ]] || die "cannot format the fingerprint"
cat >"$site/index.html" <<EOF
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Distanto for Linux</title>
<style>
  :root { color-scheme: light dark; }
  body { font: 16px/1.5 system-ui, sans-serif; max-width: 46rem; margin: 2rem auto; padding: 0 1rem; }
  pre { background: color-mix(in srgb, currentColor 8%, transparent); padding: .75rem 1rem; border-radius: 8px;
        overflow-x: auto; }
  code { font-size: .9em; }
</style>
</head>
<body>
<h1>Distanto for Linux</h1>
<p>Windows Remote Desktop through an RD Gateway with smart card sign-in. These are its package
repositories; the version here is <strong>$version</strong>.</p>
<p><strong>Install:</strong> download the <code>.deb</code> (Ubuntu, Linux Mint) or <code>.rpm</code> (Fedora,
RHEL, AlmaLinux, Rocky Linux) from <a href="https://github.com/JK-SW/Distanto/releases/latest">the latest
release</a> and install it with <code>sudo apt install ./distanto_…_amd64.deb</code> or
<code>sudo dnf install ./distanto-…x86_64.rpm</code>. The package sets these repositories up itself, so later
versions come with the system's updates. The <a href="https://github.com/JK-SW/Distanto#readme">project</a>
has the user guide.</p>
<p>Or set the repositories up by hand first (the same files the package installs):</p>
<h2>Ubuntu, Linux Mint (APT)</h2>
<pre><code>sudo wget -qO /etc/apt/keyrings/distanto.asc $LINUX_REPO_URL/distanto.asc
sudo wget -qO /etc/apt/sources.list.d/distanto.sources $LINUX_REPO_URL/deb/distanto.sources
sudo apt update &amp;&amp; sudo apt install distanto</code></pre>
<h2>Fedora, RHEL, AlmaLinux, Rocky Linux (DNF)</h2>
<pre><code>sudo curl -fsSLo /etc/pki/rpm-gpg/RPM-GPG-KEY-distanto $LINUX_REPO_URL/distanto.asc
sudo curl -fsSLo /etc/yum.repos.d/distanto.repo $LINUX_REPO_URL/rpm/distanto.repo
sudo dnf install distanto</code></pre>
<p>The repositories are signed with the key <a href="distanto.asc">distanto.asc</a>, fingerprint
<code>$spaced</code>.</p>
</body>
</html>
EOF
log "Repositories ready in $site (signed by $fingerprint)"
