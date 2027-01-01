#!/usr/bin/env bash
# Builds FreeRDP (with our patches) and all its runtime dependencies from pinned sources
# into $BUILD/prefix. Re-running only rebuilds steps whose inputs changed.
#
# Usage: scripts/build-deps.sh [step...]   steps: licenses openssl krb5 cjson freetype sdl3 sdl3_ttf freerdp sparkle
#                                          (on Linux without sparkle)
# Build tools needed: macOS – Xcode command line tools, cmake, ninja, pkg-config;
# Linux – clang, cmake, ninja, pkg-config and the development packages in README.en.md.
source "$(dirname "$0")/common.sh"

for tool in cmake ninja pkg-config "${CC%% *}" "${CXX%% *}"; do
  command -v "$tool" >/dev/null || die "$tool not found (see README.en.md, Building)"
done

# A step is rebuilt when its own recipe (function body), common settings, pinned version or patches change.
COMMON_HASH="$(sha256 <"$ROOT/scripts/common.sh" | cut -c1-16)"
recipe_hash() { { declare -f "build_$1"; declare -f build_cmake_dep; echo "$COMMON_HASH"; } | sha256 | cut -c1-16; }

build_openssl() {
  local s; s="$(unpack openssl)"
  log "Building OpenSSL"
  # no-module: providers (incl. "legacy" with RC4/MD4, required by RDP standard security)
  # are built into libcrypto, so no ossl-modules directory has to be shipped or located.
  # The system's configuration and CA certificates (the gateway is verified against them).
  local target
  if [[ $PLATFORM == macos ]]; then
    target=(darwin64-arm64-cc --openssldir=/private/etc/ssl -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET")
  else
    target=(linux-x86_64 --openssldir=/etc/ssl)
  fi
  (cd "$s" && ./Configure "${target[@]}" shared no-module no-tests no-docs \
      --prefix="$PREFIX" --libdir=lib \
    && make -j"$JOBS" >/dev/null && make install_sw >/dev/null)
}

# MIT Kerberos with PKINIT: network level authentication (NLA) to the computer with the card
# (Kerberos via the gateway's KDC proxy). Only the client side is built: the libraries FreeRDP links
# (krb5, k5crypto, com_err, krb5support), the plugins it loads at runtime (pkinit: the card, k5tls:
# HTTPS to the KDC proxy), the headers and krb5-config. No KDC, admin tools or RPC library.
#
# libkrb5 compiles its prefix in: a configuration file and plugin directories it reads whatever its
# configuration says. They point to a directory only root can create (/var/empty is root's), not to
# the build directory (on the release build machine a path any user could create); the client gets
# its own configuration and plugin directory (KRB5_CONFIG, FreeRDPCommand). The files are installed
# into a staging directory and moved to $PREFIX, install names rewritten to @rpath (macOS; on Linux
# libraries are found by name, the helper sets their paths).
build_krb5() {
  local KRB5_COMPILED_PREFIX=/var/empty/distanto-krb5
  local parts=(util include lib/crypto lib/krb5 plugins/preauth/pkinit plugins/tls/k5tls build-tools)
  local s part stage="$OBJ/krb5-stage" f ref; s="$(unpack krb5)"
  log "Building MIT Kerberos (client)"
  rm -rf "$stage"
  # Linux: configure runs test programs linked to our OpenSSL, and the build its own tools; they find
  # the libraries by this path (macOS: by install name). Only for these commands: the prefix has a
  # libkrb5.so.3 of the same name as the system's, which other programs must not load.
  (
    [[ $PLATFORM == linux ]] && export LD_LIBRARY_PATH="$PREFIX/lib"
    (cd "$s/src" && ./configure --prefix="$KRB5_COMPILED_PREFIX" \
        --with-crypto-impl=openssl --with-tls-impl=openssl --enable-pkinit \
        --without-system-verto --without-ldap --without-libedit --without-readline \
        --disable-nls --disable-rpath \
        CPPFLAGS="-I$PREFIX/include" LDFLAGS="$LDFLAGS -L$PREFIX/lib" >"$OBJ/krb5-configure.log" 2>&1) \
      || { tail -30 "$OBJ/krb5-configure.log"; die "MIT Kerberos configure failed"; }
    (cd "$s/src" && make install-mkdirs DESTDIR="$stage") >"$OBJ/krb5-build.log" 2>&1 \
      || die "MIT Kerberos install-mkdirs failed"
    for part in "${parts[@]}"; do
      (cd "$s/src/$part" && make -j"$JOBS" WARN_CFLAGS="-Wall -Wno-deprecated-declarations" \
          && make install DESTDIR="$stage") >>"$OBJ/krb5-build.log" 2>&1 \
        || { tail -30 "$OBJ/krb5-build.log"; die "MIT Kerberos build failed in $part"; }
    done
  )
  # Into the prefix: libraries by @rpath (as every other one), krb5-config with the real paths.
  # Without its pkg-config files: they name the compiled-in prefix (FreeRDP asks krb5-config).
  rsync -a --exclude lib/pkgconfig "$stage$KRB5_COMPILED_PREFIX/" "$PREFIX/"
  [[ $PLATFORM == macos ]] && while IFS= read -r -d '' f; do
    [[ "$f" == *.dylib ]] && install_name_tool -id "@rpath/$(basename "$f")" "$f"
    while read -r ref; do
      [[ "$ref" == "$KRB5_COMPILED_PREFIX"/* ]] && install_name_tool -change "$ref" "@rpath/$(basename "$ref")" "$f"
    done < <(otool -L "$f" | tail -n +2 | awk '{print $1}')
  done < <(find "$PREFIX/lib" \( -name 'lib*.dylib' -o -name '*.so' \) -type f -newer "$OBJ/krb5-configure.log" -print0)
  sed -i.orig "s#$KRB5_COMPILED_PREFIX#$PREFIX#g" "$PREFIX/bin/krb5-config" && rm "$PREFIX/bin/krb5-config.orig"
}

build_cmake_dep() { # name source-subdir extra-cmake-args...
  local name="$1" sub="$2"; shift 2
  local s; s="$(unpack "$name")"
  log "Building $name"
  rm -rf "$OBJ/$name"
  cmake -S "$s/$sub" -B "$OBJ/$name" "${CMAKE_COMMON[@]}" "$@" >/dev/null
  cmake --build "$OBJ/$name" >/dev/null
  cmake --install "$OBJ/$name" >/dev/null
}

build_cjson() {
  build_cmake_dep cjson . -DBUILD_SHARED_LIBS=ON -DENABLE_CJSON_TEST=OFF -DENABLE_CJSON_UTILS=OFF \
    -DENABLE_CUSTOM_COMPILER_FLAGS=OFF
}

build_freetype() {
  # Static, linked into SDL3_ttf only; no optional codecs.
  build_cmake_dep freetype . -DBUILD_SHARED_LIBS=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
    -DFT_DISABLE_ZLIB=ON -DFT_DISABLE_BZIP2=ON -DFT_DISABLE_PNG=ON \
    -DFT_DISABLE_HARFBUZZ=ON -DFT_DISABLE_BROTLI=ON -DFT_DISABLE_HVF=ON
}

build_sdl3() {
  # Linux: both Wayland and X11 (fails without their development packages instead of leaving one out).
  local linux=()
  [[ $PLATFORM == linux ]] && linux=(-DSDL_WAYLAND=ON -DSDL_X11=ON -DSDL_PULSEAUDIO=ON)
  build_cmake_dep sdl3 . -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF \
    -DSDL_INSTALL_DOCS=OFF ${linux[@]+"${linux[@]}"}
}

build_sdl3_ttf() {
  build_cmake_dep sdl3_ttf . -DBUILD_SHARED_LIBS=ON -DSDLTTF_VENDORED=OFF -DSDLTTF_HARFBUZZ=OFF \
    -DSDLTTF_PLUTOSVG=OFF -DSDLTTF_SAMPLES=OFF
}

build_freerdp() {
  local s; s="$(unpack freerdp)"
  # Linux: WinPR's own Unicode conversion (no ICU to ship), sound through PulseAudio (also PipeWire's).
  local linux=()
  [[ $PLATFORM == linux ]] && linux=(-DWITH_UNICODE_BUILTIN=ON -DWITH_TIMEZONE_ICU=OFF -DWITH_PULSE=ON
    -DWITH_ALSA=OFF -DWITH_OSS=OFF)
  log "Building FreeRDP"
  rm -rf "$OBJ/freerdp"
  cmake -S "$s" -B "$OBJ/freerdp" "${CMAKE_COMMON[@]}" \
    -DWITH_CLIENT_SDL3=ON -DWITH_CLIENT_SDL2=OFF -DWITH_CLIENT_MAC=OFF -DWITH_X11=OFF -DWITH_WAYLAND=OFF \
    -DWITH_SERVER=OFF -DWITH_SAMPLE=OFF -DWITH_PROXY=OFF -DWITH_SHADOW=OFF -DWITH_PLATFORM_SERVER=OFF \
    -DWITH_KRB5=ON -DKRB5_ROOT_FLAVOUR=MIT -DKRB5_ROOT_CONFIG="$PREFIX/bin/krb5-config" \
    -DWITH_PKCS11=ON -DWITH_SMARTCARD_PCSC=ON -DWITH_SMARTCARD_EMULATE=OFF \
    -DWITH_OPENSSL=ON -DOPENSSL_ROOT_DIR="$PREFIX" \
    -DWITH_CJSON_REQUIRED=ON -DWITH_JANSSON_REQUIRED=OFF -DWITH_JSONC_REQUIRED=OFF \
    -DWITH_URIPARSER=OFF -DCHANNEL_URBDRC=OFF \
    -DCHANNEL_RDACCESS=OFF -DCHANNEL_RDPECI=OFF -DCHANNEL_RDPEMSC=OFF -DWITH_LIBSMB2=OFF \
    -DWITH_FFMPEG=OFF -DWITH_SWSCALE=OFF -DWITH_DSP_FFMPEG=OFF -DWITH_FUSE=OFF -DWITH_CUPS=OFF \
    -DWITH_OPUS=OFF -DWITH_FAAD2=OFF -DWITH_FAAC=OFF -DWITH_SOXR=OFF -DWITH_LAME=OFF \
    -DWITH_WEBVIEW=OFF -DWITH_AAD=OFF -DWITH_MANPAGES=OFF -DBUILD_TESTING=OFF \
    -DWITH_WINPR_TOOLS=OFF -DWITH_CCACHE=OFF -DWITH_ABSOLUTE_PLUGIN_LOAD_PATHS=OFF \
    -DUSE_VERSION_FROM_GIT_TAG=OFF -DWITH_VERBOSE_WINPR_ASSERT=OFF -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
    ${linux[@]+"${linux[@]}"} >"$OBJ/freerdp-cmake.log" 2>&1 || { tail -30 "$OBJ/freerdp-cmake.log"; die "FreeRDP cmake failed"; }
  cmake --build "$OBJ/freerdp" >"$OBJ/freerdp-build.log" 2>&1 || { tail -30 "$OBJ/freerdp-build.log"; die "FreeRDP build failed"; }
  cmake --install "$OBJ/freerdp" >/dev/null
  analyze_patched_sources "$s"
  test_pin_guard "$s"
  if [[ $PLATFORM == macos ]]; then test_pcsc_guard "$s"; fi
}

# macOS crashes when a card context is released during another call (patch 0042): a fake framework
# and the system's one, without a card.
test_pcsc_guard() {
  local s="$1" program="$OBJ/pcsc-guard"
  log "Testing that card contexts are released only between other calls"
  "$CC" -std=gnu2x -O1 -Wall -Werror -Wno-unused-function -I"$s/winpr" -I"$s/winpr/include" \
    -I"$OBJ/freerdp/winpr/include" -o "$program" "$ROOT/scripts/tests/pcsc-guard/pcsc-guard.c" \
    -L"$PREFIX/lib" -lwinpr3 -Wl,-rpath,"$PREFIX/lib" || die "cannot build the PC/SC test"
  "$program" || die "the PC/SC test failed"
  rm -f "$program"
}

# Which PIN goes to which card (patches 0039 and 0040): tested here, where the sources are; the
# functions are internal to libfreerdp. No card: a fake PKCS#11 module and FreeRDP's emulated card.
test_pin_guard() {
  local s="$1" dir="$OBJ/pin-guard" include name
  log "Testing that the PIN goes only to its card and a changed one is offered once"
  rm -rf "$dir"; mkdir -p "$dir"
  local flags=()
  for include in "$s/libfreerdp/core" "$s/libfreerdp/core/gateway" "$s/include" "$s/winpr/include" \
    "$OBJ/freerdp" "$OBJ/freerdp/include" "$OBJ/freerdp/winpr/include" "$PREFIX/include"; do
    flags+=("-I$include")
  done
  for name in pin-guard chosen-certificate; do
    "$CC" -std=gnu2x -O1 -Wall -Werror -Wno-unused-function -Wno-deprecated-declarations "${flags[@]}" -o "$dir/$name" \
      "$ROOT/scripts/tests/pin-guard/$name.c" -L"$PREFIX/lib" -lfreerdp3 -lwinpr3 -lssl -lcrypto -lpthread \
      -Wl,-rpath,"$PREFIX/lib" || die "cannot build the test $name"
  done
  FREERDP_PIN_GUARD="$dir/guard" WLOG_LEVEL=OFF "$dir/pin-guard" || die "the PIN guard test failed"
  printf '%s\n' '[req]' 'distinguished_name=dn' 'prompt=no' '[dn]' 'CN=Example User' >"$dir/openssl.cnf"
  LD_LIBRARY_PATH="$PREFIX/lib" "$PREFIX/bin/openssl" req -x509 -newkey rsa:2048 -nodes -days 2 -config "$dir/openssl.cnf" \
    -keyout "$dir/key.pem" -out "$dir/certificate.pem" 2>/dev/null </dev/null || die "cannot make a test certificate"
  WLOG_LEVEL=OFF "$dir/chosen-certificate" "$dir/certificate.pem" "$dir/key.pem" \
    || die "the test of the chosen certificate failed"
  rm -rf "$dir"
}

# Analyzer findings in FreeRDP's own code of a file Distanto patches (message as printed, without
# position), one line each: each is ignored once; any other finding, or the same one again, fails.
known_upstream_findings() {
  case "$1" in
    # user-to-user ticket encoding (KRB_TGT_REP), which Distanto does not use; patch 0015 is elsewhere
    winpr/libwinpr/sspi/Kerberos/kerberos.c)
      echo "Access to field 'cbBuffer' results in a dereference of a null pointer (loaded from variable 'buf') [core.NullDereference]" ;;
    # the terminal's stream on the error path of reading from a terminal (FreeRDP marks both NOLINT);
    # patch 0026 adds only a call at the top of that function
    libfreerdp/utils/passphrase.c)
      echo "Opened stream never closed. Potential resource leak [unix.Stream]"
      echo "Opened stream never closed. Potential resource leak [unix.Stream]" ;;
    # the list of handles and the card cache own what was added to them
    winpr/libwinpr/smartcard/smartcard_pcsc.c)
      echo "Potential leak of memory pointed to by 'pCard' [unix.Malloc]"
      echo "Potential leak of memory pointed to by 'data' [unix.Malloc]"
      echo "Potential leak of memory pointed to by 'data' [unix.Malloc]" ;;
    *) ;;
  esac
}

# Static analysis of the C sources Distanto adds to FreeRDP (fails the build on any finding).
# libfreerdp/utils/smartcard_call.c (patch 0006) is left out: the analyzer reports two false memory
# leaks in FreeRDP's own code there (HashTable_Insert takes ownership).
analyze_patched_sources() {
  local s="$1" file cmd
  for file in libfreerdp/core/gateway/rdg_sc.c libfreerdp/core/gateway/rdg.c libfreerdp/core/smartcardlogon.c \
    winpr/libwinpr/sspi/Kerberos/kerberos.c libfreerdp/crypto/tls.c libfreerdp/crypto/certificate_store.c libfreerdp/core/nla.c libfreerdp/core/info.c \
    libfreerdp/core/freerdp.c client/common/client.c client/SDL/SDL3/sdl_monitor.cpp client/SDL/SDL3/sdl_context.cpp client/SDL/SDL3/sdl_channels.cpp client/SDL/SDL3/sdl_connection_bar.cpp client/SDL/SDL3/sdl_desktops.cpp \
    client/SDL/SDL3/sdl_freerdp.cpp client/SDL/SDL3/sdl_utils.cpp client/SDL/SDL3/sdl_input.cpp \
    client/SDL/SDL3/sdl_window.cpp client/SDL/SDL3/sdl_disp.cpp client/SDL/SDL3/sdl_titlebar.cpp \
    client/SDL/SDL3/sdl_titlebar_macos.mm winpr/libwinpr/ncrypt/ncrypt_pkcs11.c winpr/libwinpr/smartcard/smartcard_pcsc.c libfreerdp/utils/passphrase.c channels/smartcard/client/smartcard_main.c; do
    [[ $PLATFORM == linux && "$file" == *_macos.mm ]] && continue   # built on macOS only
    cmd="$(python3 -I -c '
import json, shlex, sys
for entry in json.load(open(sys.argv[1])):
    if entry["file"].endswith(sys.argv[2]):
        args = shlex.split(entry["command"]) if "command" in entry else entry["arguments"]
        args = [a for a in args[1:] if a not in ("-c",)]
        if "-o" in args:
            i = args.index("-o"); del args[i:i + 2]
        print(shlex.join(args)); break
' "$OBJ/freerdp/compile_commands.json" "$file")"
    [[ -n "$cmd" ]] || die "no compile command for $file"
    log "Static analysis: $file"
    # Compiler warnings fail the analysis (-Werror); the analyzer's own findings are warnings named by
    # checker (e.g. [core.NullDereference], [unix.Malloc]) that -Werror does not turn into errors.
    local findings
    findings="$(cd "$OBJ/freerdp" \
      && eval "$CC --analyze -Xanalyzer -analyzer-output=text -Werror $cmd -o /dev/null" 2>&1)" \
      || die "static analysis failed for $file: $findings"
    # Analyzer findings without file position, minus the known ones in FreeRDP's own code (through
    # the environment: the macOS awk rejects a -v value with a line break).
    local reported
    reported="$(grep -E 'warning: .*\[[a-z]+(\.[A-Za-z0-9]+)+\]$' <<<"$findings" \
      | sed -E 's/^.*:[0-9]+:[0-9]+: warning: //' \
      | KNOWN="$(known_upstream_findings "$file")" awk \
          'BEGIN { n = split(ENVIRON["KNOWN"], k, "\n"); for (i = 1; i <= n; i++) if (k[i] != "") left[k[i]]++ }
           left[$0]-- > 0 { next } { print }' || true)"
    if [[ -n "$reported" ]]; then
      printf '%s\n' "$findings" >&2
      die "static analyzer reported issues in $file"
    fi
  done
}

# License texts of everything shipped in the app, from the verified source archives.
build_sparkle() {
  # Prebuilt by the Sparkle project (checksum pinned): the update framework embedded in the app and
  # the tool that signs release archives for the update feed.
  local s; s="$(unpack sparkle)"
  log "Installing Sparkle"
  rm -rf "$PREFIX/sparkle"; mkdir -p "$PREFIX/sparkle/bin"
  ditto "$s/Sparkle.framework" "$PREFIX/sparkle/Sparkle.framework"
  cp "$s/bin/sign_update" "$s/bin/generate_keys" "$PREFIX/sparkle/bin/"
}

build_licenses() {
  local dir="$PREFIX/share/licenses"
  rm -rf "$dir"; mkdir -p "$dir"
  local entry name files f archive top
  local entries=("openssl:LICENSE.txt" "krb5:NOTICE" "cjson:LICENSE" "freetype:LICENSE.TXT docs/FTL.TXT"
    "sdl3:LICENSE.txt" "sdl3_ttf:LICENSE.txt" "freerdp:LICENSE")
  [[ $PLATFORM == macos ]] && entries+=("sparkle:LICENSE")
  for entry in "${entries[@]}"; do
    name="${entry%%:*}"; files="${entry#*:}"
    archive="$(fetch "$name")"
    top="$(tar -tf "$archive" | awk -F/ 'NR == 1 {print $1}')"   # reads it all: no SIGPIPE for GNU tar
    mkdir -p "$dir/$name"
    for f in $files; do
      tar -xOf "$archive" "$top/$f" >"$dir/$name/$(basename "$f")" || die "$f missing in $name"
    done
  done
  log "License texts collected"
}

ALL=(licenses openssl krb5 cjson freetype sdl3 sdl3_ttf freerdp)
[[ $PLATFORM == macos ]] && ALL+=(sparkle)   # the update framework of the macOS app
STEPS=("${@:-${ALL[@]}}")
mkdir -p "$OBJ" "$PREFIX"
rebuilt=0  # once a step is rebuilt, everything after it is rebuilt too
for step in "${STEPS[@]}"; do
  extra="$(recipe_hash "$step")-$(patches_hash "$step")"
  if [[ $# -eq 0 && $rebuilt -eq 0 ]] && done_already "$step" "$extra"; then
    log "$step is up to date"; continue
  fi
  "build_$step"
  rebuilt=1
  mark_done "$step" "$extra"
done
log "Dependencies installed in $PREFIX"
