#!/usr/bin/env bash
# Linux: verifies that the assembled helper is self-contained (run through scripts/check-helper.sh):
#  - every library from the prefix is in the helper, every other one is a library of the system
#  - library paths only relative ($ORIGIN), no references to the build directory
#  - amd64, the client starts and loads our libraries from the helper only
# Prints the system libraries the helper links to. Not all it needs: SDL loads X11, Wayland,
# libdecor, PulseAudio, libudev and D-Bus at runtime, WinPR pcsc-lite (the package names them too).
source "$(dirname "$0")/common.sh"

[[ $PLATFORM == linux ]] || die "Linux only; on macOS run scripts/check-helper.sh"
fail=0
err() { printf 'FAIL: %s\n' "$*" >&2; fail=1; }
is_elf() { [[ "$(head -c 4 "$1" | od -An -c | tr -d ' ')" == '177ELF' ]]; }

system_libs=()
# Read once (grep -q on a pipe would end ldconfig early: SIGPIPE, a failure with pipefail).
known="$(ldconfig -p)"
while IFS= read -r -d '' f; do
  is_elf "$f" || continue
  name="${f#"$HELPER"/}"
  readelf -h "$f" | grep -q 'Advanced Micro Devices X86-64' || err "$name: not amd64"
  while read -r lib; do
    if [[ -e "$PREFIX/lib/$lib" ]]; then
      [[ -e "$HELPER/lib/$lib" ]] || err "$name: $lib missing in lib"
    else
      grep -qF "$(printf '\t%s (libc6,x86-64' "$lib")" <<<"$known" \
        || err "$name: $lib is neither in the helper nor an amd64 library of the system"
      system_libs+=("$lib")
    fi
  done < <(patchelf --print-needed "$f")
  rpath="$(patchelf --print-rpath "$f")"
  [[ -z "$rpath" || "$rpath" == '$ORIGIN'* ]] || err "$name: library path not relative: $rpath"
  [[ "$rpath" != *"$BUILD"* ]] || err "$name: library path into the build directory"
done < <(find "$HELPER" -type f -print0)

# The client must start and take our libraries from the helper only.
out="$(env -i HOME="$HOME" "$HELPER/$CLIENT" /version 2>&1)" || err "sdl-freerdp /version failed"
grep -q 'This is FreeRDP version' <<<"$out" || err "unexpected /version output"
loaded="$(env -u LD_LIBRARY_PATH -u LD_PRELOAD ldd "$HELPER/$CLIENT")"
while read -r lib path; do
  path="$(realpath -m "$path")"
  [[ -e "$PREFIX/lib/$lib" && "$path" != "$HELPER/lib/"* ]] && err "$lib loaded from $path, not from the helper"
done < <(awk '$2 == "=>" {print $1, $3}' <<<"$loaded")
[[ "$loaded" != *"not found"* ]] || err "a library of the client is not found"

# RC4/MD4 come from the OpenSSL legacy provider; without them RDP standard security fails.
syms="$(nm "$HELPER"/lib/libcrypto.so.* 2>/dev/null)"
grep -q ' ossl_legacy_provider_init$' <<<"$syms" || err "OpenSSL legacy provider (RC4/MD4) is not built into libcrypto"

# Network level authentication with the card: Kerberos in WinPR and its PKINIT plugin.
grep -q '^libkrb5\.so\.' <<<"$(patchelf --print-needed "$HELPER"/lib/libwinpr3.so.*)" \
  || err "WinPR is not built with Kerberos (libkrb5)"
for plugin in preauth/pkinit.so tls/k5tls.so; do
  [[ -f "$HELPER/lib/krb5/plugins/$plugin" ]] || err "Kerberos plugin $plugin missing"
done
# libkrb5 reads files and loads plugins from its compiled-in prefix: never the build directory.
krb5_files=()
for f in "$HELPER"/lib/{libkrb5,libk5crypto,libcom_err,libkrb5support}.so.* "$HELPER"/lib/krb5/plugins/*/*.so; do
  [[ -f "$f" ]] && krb5_files+=("$f")
done
[[ ${#krb5_files[@]} -ge 6 ]] || err "Kerberos libraries or plugins missing (found ${#krb5_files[@]} of 6)"
for f in ${krb5_files[@]+"${krb5_files[@]}"}; do
  text="$(strings "$f")"   # not piped into grep -q: with pipefail, its early exit would hide a match
  [[ "$text" != *"$BUILD"* ]] || err "$(basename "$f") refers to the build directory"
done

[[ $fail -eq 0 ]] || die "helper check failed"
log "Linked system libraries: $(printf '%s\n' ${system_libs[@]+"${system_libs[@]}"} | sort -u | tr '\n' ' ')"
log "Helper check passed: $(grep -m1 'This is FreeRDP version' <<<"$out")"
