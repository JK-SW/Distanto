#!/usr/bin/env bash
# Shared settings and helpers for the build scripts. Source, do not execute.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="${DISTANTO_BUILD_DIR:-$ROOT/build}"
SRC="$BUILD/src"          # downloaded archives and extracted sources
OBJ="$BUILD/obj"          # out-of-tree build directories
PREFIX="$BUILD/prefix"    # install prefix of all dependencies
HELPER="$BUILD/helper"    # self-contained FreeRDP helper (bin + lib)
# The client inside the helper and the app's Contents (FreeRDPCommand.bundledClientPath): a small
# agent app without a Dock icon, so the Dock and the app switcher show only Distanto.
SESSION_APP="Helpers/DistantoSession.app"
CLIENT="$SESSION_APP/Contents/MacOS/sdl-freerdp"

# macos: the app (arm64, macOS 15+); linux: the client for the Linux version (amd64, see README.en.md).
case "$(uname -s)" in
  Darwin) PLATFORM=macos ;;
  Linux) PLATFORM=linux ;;
  *) printf 'unsupported platform %s\n' "$(uname -s)" >&2; exit 1 ;;
esac

CMAKE_COMMON=(
  -G Ninja
  -DCMAKE_BUILD_TYPE=Release
  -DCMAKE_INSTALL_PREFIX="$PREFIX"
  -DCMAKE_PREFIX_PATH="$PREFIX"
  # Tolerant: scripts that build nothing (release signing, tests) also source this file.
  -DCMAKE_MAKE_PROGRAM="$(command -v ninja || true)"
  -DCMAKE_POLICY_VERSION_MINIMUM=3.5
)

if [[ $PLATFORM == macos ]]; then
  export CC="${CC:-/usr/bin/clang}" CXX="${CXX:-/usr/bin/clang++}"
  export SDKROOT="${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"
  export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-15.0}"
  ARCH=arm64
  JOBS="$(sysctl -n hw.ncpu)"

  # Keep Homebrew/MacPorts libraries out of the build: only our prefix is searched.
  export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
  unset PKG_CONFIG_PATH CPATH LIBRARY_PATH C_INCLUDE_PATH
  export CFLAGS="-arch $ARCH -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET -O2"
  export CXXFLAGS="$CFLAGS"
  export LDFLAGS="-arch $ARCH -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET"

  CMAKE_COMMON+=(
    -DCMAKE_IGNORE_PREFIX_PATH="/opt/homebrew;/usr/local;/opt/local"
    -DCMAKE_OSX_ARCHITECTURES="$ARCH"
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET"
    -DCMAKE_INSTALL_NAME_DIR="@rpath"
  )
else
  # clang as on macOS (the static analysis of the patched sources needs it).
  export CC="${CC:-clang}" CXX="${CXX:-clang++}"
  CLIENT="bin/sdl-freerdp"   # in the helper, installed as /usr/lib/distanto (assemble-helper-linux.sh)
  ARCH=x86_64
  JOBS="$(nproc)"

  # Our prefix first, then the system's development packages (X11, Wayland, PulseAudio, pcsc-lite,
  # ...): pkg-config's own search path without /usr/local (a library built there is not in the
  # helper and not part of the system).
  if command -v pkg-config >/dev/null; then
    system_pc="$(pkg-config --variable pc_path pkg-config | tr ':' '\n' | grep -v '^/usr/local/' | paste -sd: -)"
    export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig:$system_pc"
    unset system_pc
  fi
  unset PKG_CONFIG_PATH CPATH LIBRARY_PATH C_INCLUDE_PATH
  export CFLAGS="-O2" CXXFLAGS="-O2" LDFLAGS=""

  CMAKE_COMMON+=(
    -DCMAKE_IGNORE_PREFIX_PATH="/usr/local"
    # lib, not lib/x86_64-linux-gnu; the helper sets the library paths ($ORIGIN, assemble-helper.sh).
    -DCMAKE_INSTALL_LIBDIR=lib
  )
fi

log() { printf '\033[1;34m==> %s\033[0m\n' "$*"; }
die() { printf '\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

# dep_field NAME FIELD(version|sha|url)
dep_field() {
  local name="$1" field="$2" line v
  line="$(grep -E "^$name[[:space:]]" "$ROOT/scripts/deps.lock")" || die "unknown dependency $name"
  read -r _ v sha url <<<"$line"
  case "$field" in
    version) echo "$v" ;;
    sha) echo "$sha" ;;
    url) url="${url//\{v\}/$v}"; echo "${url//\{vmm\}/$(cut -d. -f1,2 <<<"$v")}" ;;
  esac
}

# fetch NAME -> prints path of the verified archive
fetch() {
  local name="$1" url sha file
  url="$(dep_field "$name" url)"; sha="$(dep_field "$name" sha)"
  file="$SRC/$name-$(dep_field "$name" version)-$(basename "${url%%\?*}")"
  mkdir -p "$SRC"
  if [[ ! -f "$file" ]]; then
    log "Downloading $name" >&2
    curl -fsSL --retry 3 -o "$file.part" "$url"
    mv "$file.part" "$file"
  fi
  local got; got="$(sha256 <"$file")"
  [[ "$got" == "$sha" ]] || { rm -f "$file"; die "checksum mismatch for $name: $got"; }
  echo "$file"
}

# unpack NAME -> prints source directory (fresh extraction)
unpack() {
  local name="$1" archive dir
  archive="$(fetch "$name")"
  dir="$SRC/$name-$(dep_field "$name" version)"
  rm -rf "$dir"; mkdir -p "$dir"
  tar -xf "$archive" -C "$dir" --strip-components 1
  local patch
  for patch in "$ROOT/patches/$name"/*.patch; do
    [[ -e "$patch" ]] || continue
    log "Applying $name/$(basename "$patch")" >&2
    patch -d "$dir" -p1 --forward --quiet <"$patch" >&2 || die "patch $(basename "$patch") does not apply"
  done
  echo "$dir"
}

# sha256 < FILE -> hex digest (shasum on macOS, sha256sum on Linux)
sha256() {
  if command -v sha256sum >/dev/null; then sha256sum | cut -d' ' -f1; else shasum -a 256 | cut -d' ' -f1; fi
}

# patches_hash NAME -> short hash of patches/NAME/*.patch (empty input hashes too)
patches_hash() {
  { cat "$ROOT/patches/$1"/*.patch 2>/dev/null || true; } | sha256 | cut -c1-16
}

# Stamp files make each step re-runnable: a step is skipped when its stamp matches.
stamp_key() { # steps that are not a pinned dependency (e.g. licenses) are keyed by their recipe only
  if grep -qE "^$1[[:space:]]" "$ROOT/scripts/deps.lock"; then
    echo "$(dep_field "$1" version)-$(dep_field "$1" sha)-${2:-}"
  else
    echo "step-${2:-}"
  fi
}
done_already() { [[ -f "$OBJ/.stamp-$1" && "$(cat "$OBJ/.stamp-$1")" == "$(stamp_key "$1" "${2:-}")" ]]; }
mark_done() { mkdir -p "$OBJ"; stamp_key "$1" "${2:-}" >"$OBJ/.stamp-$1"; }
