#!/usr/bin/env bash
# Linux: the package repositories end to end, with a throwaway key and a local repository (CI, VM).
# From the staged tree (scripts/stage-linux.sh): packages that trust the throwaway key and point to
# another address than the local site, as in the release (verify-linux checks the repositories before
# they are on GitHub Pages, editing the address in the files to the local site), the repositories
# (scripts/make-linux-repo.sh), then what a user does, in containers (scripts/verify-linux-repo.sh:
# installed from the repository, reinstalled through the repository the package added, every
# signature checked). Also: a key other than the one the packages trust is
# refused.
#   scripts/test-linux-repo.sh [image…]   (default: verify-linux-repo.sh's)
source "$(dirname "$0")/common.sh"

[[ $PLATFORM == linux ]] || die "Linux only"
[[ -x "$BUILD/linux-root/usr/bin/distanto" ]] || die "run scripts/stage-linux.sh first"
images=("$@")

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
export GNUPGHOME="$work/gnupg" DISTANTO_REPO_KEY="$work/gnupg/public.asc" DISTANTO_REPO_URL="https://repo.example.com/distanto" \
  DISTANTO_DIST_DIR="$work/dist"
"$ROOT/scripts/package-deb.sh" >/dev/null
"$ROOT/scripts/package-rpm.sh" >/dev/null
deb=("$work"/dist/*.deb) rpm_package=("$work"/dist/*.rpm)

log "Repositories"
"$ROOT/scripts/make-linux-repo.sh" "$work/site" "${deb[0]}" "${rpm_package[0]}" >/dev/null
# The software centre's catalog is valid catalog metadata (stricter than the package's metainfo).
catalog=("$work"/site/rpm/*/repodata/*appstream.xml)
[[ -f ${catalog[0]} ]] || die "the DNF repository has no AppStream catalog"
command -v appstreamcli >/dev/null || die "appstreamcli not found (package appstream)"
appstreamcli validate --no-net "${catalog[0]}" >"$work/catalog.log" 2>&1 \
  || { cat "$work/catalog.log" >&2; die "the AppStream catalog is not valid"; }
new_key "$work/other"
if GNUPGHOME="$work/other" "$ROOT/scripts/make-linux-repo.sh" "$work/refused" "${deb[0]}" "${rpm_package[0]}" \
  >/dev/null 2>"$work/refused.log"; then
  die "a key the packages do not trust was accepted"
fi
grep -q "is not the one the packages trust" "$work/refused.log" \
  || { cat "$work/refused.log" >&2; die "a key the packages do not trust failed for another reason"; }
log "Installing through the repositories"
"$ROOT/scripts/verify-linux-repo.sh" --site "$work/site" "${images[@]}"
log "Repositories work"
