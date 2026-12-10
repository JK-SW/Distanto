#!/usr/bin/env bash
# Linux: the package repositories of a release as a user meets them, signed with the real key
# (workflow Release before the release, and after it against GitHub Pages; VM).
#   scripts/verify-linux-repo.sh [--site <directory>] [image…]   (default: ubuntu:24.04 fedora:45 almalinux:10)
# In containers (docker or podman, with network for the dependencies) the newest package is downloaded
# from the repository as from the release and checked against the key the site offers (APT: the
# signed InRelease, then the sums of Packages and the .deb; DNF: the package's signature), installed
# as the release notes say, then the system's update reinstalls it through the repository the package
# added, with the key the package brings (app/linux-repository-key.asc):
#   ubuntu:*              apt install ./distanto.deb; apt update; apt install --reinstall distanto
#   fedora:*, almalinux:* dnf install ./distanto.rpm; dnf reinstall --repo distanto (key imported)
# Without --site: the published repositories ($LINUX_REPO_URL). With --site: a site
# scripts/make-linux-repo.sh wrote (before the release); the packages' address is then pointed to it.
# Distanto must be the version in VERSION, run, have its menu entry and the type of .rdp files registered (the packages' triggers); dnf goes on when the repository is unreachable.
# Fedora: dnf stores the repository's AppStream catalog for GNOME Software (with <pkgname>).
# Then, in another clean container, the repositories are set up by hand with the commands of the site's
# page (index.html; sudo left out, wget of file:// done by curl) and Distanto installed from them: from the
# repository, with the page's files being the packages' own: when the packages point to this site, without
# a question about a changed configuration file (or .rpmnew); otherwise (--site) the address in the files
# is edited, dpkg keeps the edited file (--force-confold) and the copy the package puts aside
# (.dpkg-dist, .rpmnew) must be the page's file as downloaded, the only one put aside.
# (grep in a pipeline reads everything: with -q, pipefail would take the writer's SIGPIPE for a failure.)
source "$(dirname "$0")/common.sh"

site=""
if [[ ${1:-} == --site ]]; then
  [[ -d ${2:-} ]] || die "usage: $0 [--site <directory>] [image…]"
  site="$(cd "$2" && pwd)"
  shift 2
fi
engine="$(command -v docker || command -v podman)" || die "docker or podman not found"
images=("$@")
[[ ${#images[@]} -gt 0 ]] || images=(ubuntu:24.04 fedora:45 almalinux:10)
version="$(tr -d '[:space:]' <"$ROOT/VERSION")"
check_repository_key
trusted="$(gpg --batch --with-colons --import-options show-only --import "$LINUX_REPO_KEY" 2>/dev/null \
  | awk -F: '$1 == "fpr" && !found { print $10; found = 1 }')"

mounts=()
base="$LINUX_REPO_URL"
if [[ -n $site ]]; then
  mounts=(-v "$site:/repo:ro")
  base="file:///repo"
  # The site offers the key the packages trust.
  [[ -f $site/distanto.asc ]] || die "$site/distanto.asc is missing"
  offered="$(gpg --batch --with-colons --import-options show-only --import "$site/distanto.asc" 2>/dev/null \
    | awk -F: '$1 == "fpr" && !found { print $10; found = 1 }')"
  [[ $offered == "$trusted" ]] || die "the site offers key $offered, the packages trust $trusted"
fi

# The commands of the site's page under the heading starting with $1, as a shell reads them.
page="$(mktemp)"
trap 'rm -f "$page"' EXIT
if [[ -n $site ]]; then cp "$site/index.html" "$page"; else curl -fsSL -o "$page" "$LINUX_REPO_URL/index.html"; fi
page_commands() {
  awk -v heading="<h2>$1" 'index($0, heading) == 1 { found = 1; next }
    found && /<pre><code>/ { sub(/.*<pre><code>/, ""); inside = 1 }
    inside { line = $0; last = sub(/<\/code><\/pre>.*/, "", line); print line; if (last) exit }' "$page" \
    | sed 's/&amp;/\&/g; s/&lt;/</g; s/&gt;/>/g; s#'"$LINUX_REPO_URL"'#'"$base"'#g'
}
apt_commands="$(page_commands "Ubuntu")"
dnf_commands="$(page_commands "Fedora")"
[[ $apt_commands == *"apt install distanto"* && $dnf_commands == *"dnf install distanto"* ]] \
  || die "the site's page has no commands to set the repositories up by hand"

for image in "${images[@]}"; do
  log "Distanto $version from the repositories ($base) in $image"
  case "$image" in
    ubuntu:* | debian:*) script='
      export DEBIAN_FRONTEND=noninteractive
      apt-get update -qq
      apt-get install -y -qq --no-install-recommends ca-certificates curl gpg >/tmp/tools.log 2>&1 \
        || { cat /tmp/tools.log; exit 1; }
      # The key the site offers, then the signed index: the package downloaded as from the release must
      # be the one the repository signed.
      curl -fsSL -o /tmp/distanto.asc "$BASE/distanto.asc"
      gpg --batch --with-colons --import-options show-only --import /tmp/distanto.asc 2>/dev/null >/tmp/offered
      grep "^fpr:*$FINGERPRINT:" /tmp/offered >/dev/null || { echo "the site offers another key"; exit 1; }
      gpg --batch --dearmor </tmp/distanto.asc >/tmp/offered.gpg
      arch="$(dpkg --print-architecture)"
      dists="$BASE/deb/dists/stable"
      curl -fsSL -o /tmp/InRelease "$dists/InRelease"
      gpgv --keyring /tmp/offered.gpg --output /tmp/Release /tmp/InRelease 2>/dev/null \
        || { echo "InRelease is not signed with the key of the repositories"; exit 1; }
      curl -fsSL -o /tmp/Packages "$dists/main/binary-$arch/Packages"
      grep -E "^ $(sha256sum /tmp/Packages | cut -d" " -f1) +[0-9]+ main/binary-$arch/Packages$" /tmp/Release >/dev/null \
        || { echo "Packages is not the one InRelease signed"; exit 1; }
      file="$(awk "/^Filename:/ && !found { print \$2; found = 1 }" /tmp/Packages)"
      sum="$(awk "/^SHA256:/ && !found { print \$2; found = 1 }" /tmp/Packages)"
      [[ -n $file && -n $sum ]] || { echo "no package in Packages"; exit 1; }
      deb="/tmp/$(basename "$file")"
      curl -fsSL -o "$deb" "$BASE/deb/$file"
      [[ "$(sha256sum "$deb" | cut -d" " -f1)" == "$sum" ]] || { echo "$file is not the one Packages lists"; exit 1; }
      apt-get install -y --no-install-recommends "$deb" >/tmp/install.log 2>&1 || { cat /tmp/install.log; exit 1; }
      [[ $BASE == "$URL" ]] || sed -i "s#^URIs: $URL/deb\$#URIs: $BASE/deb#" /etc/apt/sources.list.d/distanto.sources
      grep "^URIs: $BASE/deb$" /etc/apt/sources.list.d/distanto.sources >/dev/null
      gpg --batch --with-colons --import-options show-only --import /etc/apt/keyrings/distanto.asc 2>/dev/null \
        >/tmp/brought
      grep "^fpr:*$FINGERPRINT:" /tmp/brought >/dev/null || { echo "the package brings another key"; exit 1; }
      apt-get update --error-on=any >/tmp/update.log 2>&1 || { cat /tmp/update.log; exit 1; }
      apt-cache policy distanto >/tmp/policy
      grep "${BASE#file://}/deb stable/main" /tmp/policy >/dev/null \
        || { cat /tmp/policy; echo "apt does not offer the repository"; exit 1; }
      apt-get install -y --reinstall distanto >/tmp/reinstall.log 2>&1 || { cat /tmp/reinstall.log; exit 1; }
      grep "${BASE#file://}/deb stable/main" /tmp/reinstall.log >/dev/null \
        || { cat /tmp/reinstall.log; echo "not reinstalled from the repository"; exit 1; }
      distanto --version 2>/dev/null >/tmp/version
      grep -x "Distanto $VERSION" /tmp/version >/dev/null || { cat /tmp/version; echo "not version $VERSION"; exit 1; }
      test -f /usr/share/applications/io.github.jk_sw.Distanto.desktop
      grep ":application/x-rdp:\*\.rdp$" /usr/share/mime/globs2 >/dev/null' ;;
    *) script='
      # The package downloaded as from the release, signed with the key the site offers.
      curl -fsSL -o /tmp/distanto.asc "$BASE/distanto.asc"
      rpmkeys --import /tmp/distanto.asc
      dnf repoquery -y -q --repofrompath="site,$BASE/rpm/\$basearch" --repo site --setopt=site.repo_gpgcheck=1 \
        --setopt=site.gpgkey="$BASE/distanto.asc" --location distanto >/tmp/location 2>/tmp/repoquery.log \
        || { cat /tmp/repoquery.log; exit 1; }
      location="$(awk "/\\.rpm$/ && !found { print; found = 1 }" /tmp/location)"
      [[ -n $location ]] || { cat /tmp/location /tmp/repoquery.log; echo "no package in the repository"; exit 1; }
      rpm_file="/tmp/$(basename "$location")"
      curl -fsSL -o "$rpm_file" "$location"
      rpmkeys --checksig "$rpm_file" >/tmp/checksig
      grep ": digests signatures OK$" /tmp/checksig >/dev/null \
        || { cat /tmp/checksig; echo "not signed with the key of the repositories"; exit 1; }
      dnf install -y --setopt=install_weak_deps=False "$rpm_file" >/tmp/install.log 2>&1 || { cat /tmp/install.log; exit 1; }
      [[ $BASE == "$URL" ]] || sed -i "s#^baseurl=$URL/rpm/#baseurl=$BASE/rpm/#" /etc/yum.repos.d/distanto.repo
      grep "^baseurl=$BASE/rpm/" /etc/yum.repos.d/distanto.repo >/dev/null
      # Its repository out of reach: dnf goes on (skip_if_unavailable), having tried it.
      dnf makecache --repo distanto --setopt=distanto.baseurl=file:///missing >/tmp/missing.log 2>&1 \
        || { cat /tmp/missing.log; echo "an unreachable repository stops dnf"; exit 1; }
      grep "file:///missing" /tmp/missing.log >/dev/null || { cat /tmp/missing.log; echo "dnf did not try file:///missing"; exit 1; }
      # Only the key the package brings: the imported ones go.
      { rpm -q gpg-pubkey --qf "%{NAME}-%{VERSION}-%{RELEASE}\n" | xargs -r rpm -e 2>&1 | grep -v "is deprecated"; } || true
      if rpm -q gpg-pubkey >/dev/null; then echo "cannot remove the imported keys"; exit 1; fi
      dnf reinstall -y --repo distanto distanto >/tmp/reinstall.log 2>&1 || { cat /tmp/reinstall.log; exit 1; }
      grep -i "imported" /tmp/reinstall.log >/dev/null \
        || { cat /tmp/reinstall.log; echo "the key of the package was not imported"; exit 1; }
      awk "\$1 == \"distanto\" && \$4 == \"distanto\" { found = 1 } END { exit !found }" /tmp/reinstall.log \
        || { cat /tmp/reinstall.log; echo "not reinstalled from the repository"; exit 1; }
      rpm -q --qf "%{SIGPGP:pgpsig}%{RSAHEADER:pgpsig}\n" distanto >/tmp/signature
      grep -i "${FINGERPRINT: -16}" /tmp/signature >/dev/null \
        || { cat /tmp/signature; echo "not signed with the key of the repositories"; exit 1; }
      distanto --version 2>/dev/null >/tmp/version
      grep -x "Distanto $VERSION" /tmp/version >/dev/null || { cat /tmp/version; echo "not version $VERSION"; exit 1; }
      test -f /usr/share/applications/io.github.jk_sw.Distanto.desktop
      grep ":application/x-rdp:\*\.rdp$" /usr/share/mime/globs2 >/dev/null
      # Fedora (dnf5): the repository'"'"'s AppStream catalog where GNOME Software reads it, with the
      # package'"'"'s name (by which it shows the updates as Distanto, not among the system updates).
      if [[ -f /etc/fedora-release ]]; then
        dnf install -y libdnf5-plugin-appstream >/tmp/plugin.log 2>&1 || { cat /tmp/plugin.log; exit 1; }
        # As GNOME Software asks for it (its dnf5 plugin: optional_metadata_types=appstream).
        dnf makecache --refresh --repo distanto --setopt=optional_metadata_types=appstream >/tmp/catalog.log 2>&1 \
          || { cat /tmp/catalog.log; exit 1; }
        catalog=/var/cache/swcatalog/xml/distanto.xml
        grep "<pkgname>distanto</pkgname>" "$catalog" >/dev/null \
          && grep "<id>io.github.jk_sw.Distanto</id>" "$catalog" >/dev/null \
          || { cat /tmp/catalog.log; ls -la /var/cache/swcatalog/xml; echo "no AppStream catalog of Distanto"; exit 1; }
      fi' ;;
  esac
  "$engine" run --rm -e BASE="$base" -e URL="$LINUX_REPO_URL" -e FINGERPRINT="$trusted" -e VERSION="$version" \
    "${mounts[@]}" "$image" bash -euo pipefail -c "$script" || die "Distanto from the repositories failed in $image"

  log "The repositories set up by hand as the page says, in $image"
  case "$image" in
    ubuntu:* | debian:*) commands="$apt_commands" script='
      export DEBIAN_FRONTEND=noninteractive
      apt-get update -qq
      apt-get install -y -qq --no-install-recommends ca-certificates wget curl >/tmp/tools.log 2>&1 \
        || { cat /tmp/tools.log; exit 1; }
      echo "APT::Get::Assume-Yes \"true\";" >/etc/apt/apt.conf.d/90yes
      files=(/etc/apt/sources.list.d/distanto.sources)
      aside=.dpkg-dist dirs=(/etc/apt/sources.list.d /etc/apt/keyrings)
      # The edited file is no longer the one from the package: dpkg would ask about it (and fail with
      # no terminal), so it keeps the edited one, as a user answering the question would.
      edit() {
        sed -i "s#^URIs: $URL/deb\$#URIs: $BASE/deb#" /etc/apt/sources.list.d/distanto.sources
        echo "Dpkg::Options { \"--force-confold\"; };" >/etc/apt/apt.conf.d/90keep
      }
      check() {
        grep "${BASE#file://}/deb stable/main" /tmp/manual.log >/dev/null \
          || { echo "not installed from the repository"; return 1; }
        if [[ $BASE == "$URL" ]] && grep -i "configuration file" /tmp/manual.log >/dev/null; then
          echo "the package asked about a changed configuration file"; return 1
        fi
      }' ;;
    *) commands="$dnf_commands" script='
      echo "assumeyes=True" >>/etc/dnf/dnf.conf
      files=(/etc/yum.repos.d/distanto.repo)
      aside=.rpmnew dirs=(/etc/yum.repos.d /etc/pki/rpm-gpg)
      edit() { sed -i "s#^baseurl=$URL/rpm/#baseurl=$BASE/rpm/#" /etc/yum.repos.d/distanto.repo; }
      check() {
        awk "\$1 == \"distanto\" && \$4 == \"distanto\" { found = 1 } END { exit !found }" /tmp/manual.log \
          || { echo "not installed from the repository"; return 1; }
        if [[ $BASE == "$URL" ]] && ls /etc/yum.repos.d/*.rpmnew /etc/pki/rpm-gpg/*.rpmnew 2>/dev/null | grep . >/dev/null; then
          echo "the package left its own configuration files aside (.rpmnew)"; return 1
        fi
      }' ;;
  esac
  script+='
    sudo() { "$@"; }
    wget() { if [[ ${3:-} == file://* ]]; then curl -fsSLo "$2" "$3"; else command wget "$@"; fi; }
    mapfile -t lines <<<"$COMMANDS"
    # The downloads, then (the site is not where the packages point) the address in the files, then the install.
    for line in "${lines[@]:0:${#lines[@]}-1}"; do eval "$line"; done
    test -s "${files[0]}"
    cp "${files[0]}" /tmp/page-file
    [[ $BASE == "$URL" ]] || edit
    eval "${lines[-1]}" >/tmp/manual.log 2>&1 || { cat /tmp/manual.log; exit 1; }
    check || { cat /tmp/manual.log; exit 1; }
    # (Edited) the package put its own file aside: the page'"'"'s, and nothing else.
    if [[ $BASE != "$URL" ]]; then
      shopt -s nullglob
      put_aside=("${dirs[@]/%//*$aside}")
      put_aside=(${put_aside[@]})
      [[ "${put_aside[*]}" == "${files[0]}$aside" ]] \
        || { echo "the package put aside: ${put_aside[*]:-nothing}, expected ${files[0]}$aside"; exit 1; }
      [[ "$(sha256sum <"${files[0]}$aside")" == "$(sha256sum </tmp/page-file)" ]] \
        || { cat /tmp/page-file "${files[0]}$aside"; echo "the page'"'"'s ${files[0]##*/} is not the package'"'"'s own"; exit 1; }
    fi
    distanto --version 2>/dev/null >/tmp/version
    grep -x "Distanto $VERSION" /tmp/version >/dev/null || { cat /tmp/version; echo "not version $VERSION"; exit 1; }'
  "$engine" run --rm -e BASE="$base" -e URL="$LINUX_REPO_URL" -e VERSION="$version" -e COMMANDS="$commands" \
    "${mounts[@]}" "$image" bash -euo pipefail -c "$script" || die "setting the repositories up by hand failed in $image"
done
log "The repositories offer Distanto $version"
