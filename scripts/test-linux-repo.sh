#!/usr/bin/env bash
# Linux: the package repositories end to end, with a throwaway key and a local repository (CI, VM).
# From the staged tree (scripts/stage-linux.sh): packages that trust the throwaway key and point to
# file:///repo, the repositories (scripts/make-linux-repo.sh), then in containers (docker or podman,
# with network for the dependencies) what a user does – installs the downloaded package, then the
# system's update finds Distanto in the repository it added and installs it from there, with every
# signature checked:
#   ubuntu:24.04            apt install ./distanto.deb; apt update; apt install --reinstall distanto
#   fedora:45, almalinux:10 dnf install ./distanto.rpm; dnf reinstall distanto (key imported once)
# and it runs, with its menu entry and the type of .rdp files registered (the packages' triggers).
# (grep in a pipeline reads everything: with -q, pipefail would take the writer's SIGPIPE for a failure.)
# Also: a key other than the one the packages trust is refused; dnf goes on without the repository
# when it cannot be reached.
#   scripts/test-linux-repo.sh [image…]   (default: all three)
source "$(dirname "$0")/common.sh"

[[ $PLATFORM == linux ]] || die "Linux only"
[[ -x "$BUILD/linux-root/usr/bin/distanto" ]] || die "run scripts/stage-linux.sh first"
engine="$(command -v docker || command -v podman)" || die "docker or podman not found"
images=("$@")
[[ ${#images[@]} -gt 0 ]] || images=(ubuntu:24.04 fedora:45 almalinux:10)

work="$(mktemp -d)"
# The agents gpg started for the throwaway homes, then the files.
clean_up() {
  local home
  for home in "$work/gnupg" "$work/other"; do
    [[ ! -d $home ]] || GNUPGHOME="$home" gpgconf --kill all
  done
  rm -rf "$work"
}
trap clean_up EXIT
# A throwaway key without a passphrase (and without an expiry, which the release checks), in its
# own GnuPG home.
new_key() {
  install -d -m 700 "$1"
  GNUPGHOME="$1" gpg --batch --quiet --pinentry-mode loopback --passphrase '' \
    --quick-gen-key "Distanto test repository <test@example.com>" rsa3072 sign never 2>/dev/null
  GNUPGHOME="$1" gpg --batch --armor --export >"$1/public.asc"
}

log "Packages that trust a throwaway key"
new_key "$work/gnupg"
export GNUPGHOME="$work/gnupg" DISTANTO_REPO_KEY="$work/gnupg/public.asc" DISTANTO_REPO_URL="file:///repo" \
  DISTANTO_DIST_DIR="$work/dist"
"$ROOT/scripts/package-deb.sh" >/dev/null
"$ROOT/scripts/package-rpm.sh" >/dev/null
deb=("$work"/dist/*.deb) rpm_package=("$work"/dist/*.rpm)

log "Repositories"
"$ROOT/scripts/make-linux-repo.sh" "$work/site" "${deb[0]}" "${rpm_package[0]}" >/dev/null
new_key "$work/other"
if GNUPGHOME="$work/other" "$ROOT/scripts/make-linux-repo.sh" "$work/refused" "${deb[0]}" "${rpm_package[0]}" \
  >/dev/null 2>"$work/refused.log"; then
  die "a key the packages do not trust was accepted"
fi
grep -q "is not the one the packages trust" "$work/refused.log" \
  || { cat "$work/refused.log" >&2; die "a key the packages do not trust failed for another reason"; }
# What the user downloads from the release: the same files as in the repositories (the signed .rpm).
deb_name="$(basename "${deb[0]}")" rpm_name="$(basename "${rpm_package[0]}")"
signed_rpm=("$work"/site/rpm/*/"$rpm_name")
install -d "$work/download"
cp "$work/site/deb/pool/main/d/distanto/$deb_name" "${signed_rpm[0]}" "$work/download/"

for image in "${images[@]}"; do
  log "Installing through the repository in $image"
  case "$image" in
    ubuntu:* | debian:*) script='
      export DEBIAN_FRONTEND=noninteractive
      apt-get update -qq
      apt-get install -y --no-install-recommends "/download/$DEB" >/tmp/install.log 2>&1 \
        || { cat /tmp/install.log; exit 1; }
      test -f /etc/apt/sources.list.d/distanto.sources
      apt-get update --error-on=any 2>&1 | grep "file:/repo/deb stable InRelease" >/dev/null
      apt-cache policy distanto | grep "file:/repo/deb stable/main" >/dev/null
      apt-get install -y --reinstall distanto >/tmp/reinstall.log 2>&1 || { cat /tmp/reinstall.log; exit 1; }
      grep "file:/repo/deb stable/main" /tmp/reinstall.log >/dev/null
      distanto --version 2>/dev/null
      test -f /usr/share/applications/io.github.jk_sw.Distanto.desktop
      grep ":application/x-rdp:\*\.rdp$" /usr/share/mime/globs2 >/dev/null' ;;
    *) script='
      dnf install -y --setopt=install_weak_deps=False "/download/$RPM" >/tmp/install.log 2>&1 \
        || { cat /tmp/install.log; exit 1; }
      test -f /etc/yum.repos.d/distanto.repo
      # Its repository out of reach: dnf goes on (skip_if_unavailable), having tried it.
      dnf makecache --repo distanto --setopt=distanto.baseurl=file:///missing >/tmp/missing.log 2>&1 \
        || { cat /tmp/missing.log; echo "an unreachable repository stops dnf"; exit 1; }
      grep "file:///missing" /tmp/missing.log >/dev/null || { cat /tmp/missing.log; echo "dnf did not try file:///missing"; exit 1; }
      dnf reinstall -y --repo distanto distanto >/tmp/reinstall.log 2>&1 || { cat /tmp/reinstall.log; exit 1; }
      grep -qi "imported" /tmp/reinstall.log
      rpm -q --qf "%{SIGPGP:pgpsig}%{RSAHEADER:pgpsig}\n" distanto | grep "Key ID" >/dev/null
      distanto --version 2>/dev/null
      test -f /usr/share/applications/io.github.jk_sw.Distanto.desktop
      grep ":application/x-rdp:\*\.rdp$" /usr/share/mime/globs2 >/dev/null' ;;
  esac
  "$engine" run --rm -e DEB="$deb_name" -e RPM="$rpm_name" -v "$work/site:/repo:ro" \
    -v "$work/download:/download:ro" "$image" bash -euo pipefail -c "$script" \
    || die "installing through the repository failed in $image"
done
log "Repositories work"
