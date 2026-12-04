#!/usr/bin/env bash
# Prints the third-party notices shipped with the app (versions from deps.lock, license texts
# collected by build-deps.sh into $PREFIX/share/licenses).
#   --linux-app   also what the Linux app links in (scripts/stage-linux.sh, after its release build):
#                 the Swift packages (versions pinned in app/DistantoKit/Package.swift, texts from
#                 their checkouts) and ICU in Swift's Foundation (its LICENSE downloaded, SHA-256
#                 checked). Swift's own libraries need no notice (Runtime Library Exception).
source "$(dirname "$0")/common.sh"
linux_app=false
[[ ${1:-} == --linux-app ]] && linux_app=true
LIC="$PREFIX/share/licenses"
[[ -d "$LIC" ]] || die "license texts missing – run scripts/build-deps.sh licenses"

section() { # name title url license-file...
  local name="$1" title="$2" url="$3"; shift 3
  printf '%s\n' "================================================================================"
  printf '%s %s\n%s\n\n' "$title" "$(dep_field "$name" version)" "$url"
  local f; for f in "$@"; do cat "$LIC/$name/$f"; printf '\n'; done
}

cat <<'HEAD'
Distanto includes the following third-party software. Each component is distributed under
its own license, reproduced below. Distanto applies its own patches to FreeRDP; they are
published in the Distanto source repository. Of MIT Kerberos only the client libraries and
plugins are included.

HEAD
section freerdp  "FreeRDP" "https://www.freerdp.com" LICENSE
section openssl  "OpenSSL" "https://www.openssl.org" LICENSE.txt
section krb5     "MIT Kerberos" "https://web.mit.edu/kerberos/" NOTICE
section sdl3     "SDL" "https://www.libsdl.org" LICENSE.txt
section sdl3_ttf "SDL_ttf" "https://github.com/libsdl-org/SDL_ttf" LICENSE.txt
section freetype "FreeType" "https://freetype.org" LICENSE.TXT FTL.TXT
section cjson    "cJSON" "https://github.com/DaveGamble/cJSON" LICENSE
[[ $PLATFORM == macos ]] && section sparkle "Sparkle" "https://sparkle-project.org" LICENSE
if $linux_app; then
  # Fallback copies of system icons (app/DistantoLinux/Resources/icons), in the Linux app only.
  printf '%s\n' "================================================================================"
  printf 'Adwaita icon theme (some icons; the version in the text below)\nhttps://gitlab.gnome.org/GNOME/adwaita-icon-theme\n\n'
  cat "$ROOT/app/DistantoLinux/Resources/icons/ADWAITA-LICENSE.txt"
  printf '\n'
  checkouts="$ROOT/app/DistantoLinux/.build/checkouts"
  # swift_section package title: the version pinned in the Kit, LICENSE and NOTICE from the checkout.
  swift_section() {
    local package="$1" title="$2" version
    version="$(sed -n "s|.*github.com/apple/$package.git\", exact: \"\([^\"]*\)\".*|\1|p" \
      "$ROOT/app/DistantoKit/Package.swift")"
    [[ -n "$version" && -f "$checkouts/$package/LICENSE.txt" ]] || die "$package: no pinned version or checkout"
    printf '%s\n' "================================================================================"
    printf '%s %s\n%s\n\n' "$title" "$version" "https://github.com/apple/$package"
    cat "$checkouts/$package/LICENSE.txt"; printf '\n'
    if [[ -f "$checkouts/$package/NOTICE.txt" ]]; then cat "$checkouts/$package/NOTICE.txt"; printf '\n'; fi
  }
  # BoringSSL in swift-crypto is under Apache 2.0 too (its files say so); its third_party/fiat is
  # MIT, Apache 2.0 or BSD at the user's choice: the Apache text covers it all.
  swift_section swift-crypto "Swift Crypto (with BoringSSL)"
  swift_section swift-asn1 "Swift ASN.1"
  swift_section swift-certificates "Swift Certificates"
  # The ICU that Swift's Foundation links in, and its LICENSE (downloaded: it names its authors'
  # addresses, which the repository's commit hooks refuse).
  icu_version=76.1
  icu_license_url="https://raw.githubusercontent.com/unicode-org/icu/release-${icu_version//./-}/LICENSE"
  icu_license_sha=01edac20612b1e590c1c1cfb02b7218c6adc7b0a944eda7a1e03aeee10725aed
  command -v python3 >/dev/null || die "python3 not found"
  resources="$(swift -print-target-info | python3 -I -c 'import json,sys;print(json.load(sys.stdin)["paths"]["runtimeResourcePath"])')"
  header="$resources/../swift_static/_foundation_unicode/uvernum.h"
  [[ -f "$header" ]] || die "ICU's version header not found in the toolchain ($header): check that \
icu_version and icu_license_sha match the ICU in Swift's Foundation"
  toolchain_icu="$(sed -n 's/^#define U_ICU_VERSION "\(.*\)"/\1/p' "$header")"
  [[ "$toolchain_icu" == "$icu_version" ]] \
    || die "Swift's Foundation has ICU $toolchain_icu: update icu_version and icu_license_sha"
  icu_license="$SRC/icu-$icu_version-LICENSE"
  if [[ ! -f "$icu_license" ]]; then
    mkdir -p "$SRC"
    curl -fsSL --retry 3 -o "$icu_license.part" "$icu_license_url" || die "cannot download $icu_license_url"
    mv "$icu_license.part" "$icu_license"
  fi
  [[ "$(sha256sum "$icu_license" | cut -d' ' -f1)" == "$icu_license_sha" ]] \
    || { rm -f "$icu_license"; die "ICU's LICENSE does not match its SHA-256"; }
  printf '%s\n' "================================================================================"
  printf '%s %s\n%s\n\n' "ICU (in Swift's Foundation)" "$icu_version" "https://icu.unicode.org"
  cat "$icu_license"; printf '\n'
fi
printf '%s\n' "================================================================================"
printf '%s\n' "PKCS#11 header (pkcs11.h)" "This file is in the Public Domain."
