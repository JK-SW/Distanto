#!/usr/bin/env bash
# Linux checks of the assembled client, after scripts/assemble-helper.sh (CI job "Linux client"):
#  - patch 0025: a PKCS#11 module that WinPR opens calls the SCard* functions of the PC/SC library it
#    is linked to, not WinPR's functions of the same names (stub module and stub PC/SC library,
#    no reader needed)
#  - patch 0026: reading a PIN through FREERDP_ASKPASS excludes the process from core dumps, not before
source "$(dirname "$0")/common.sh"

[[ $PLATFORM == linux ]] || die "Linux only"
[[ -x "$HELPER/$CLIENT" ]] || die "run scripts/assemble-helper.sh first"

dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
src="$ROOT/scripts/tests/pkcs11-binding"
flags=(-O2 -Wall -Wextra -Werror)

log "PKCS#11 module binds its own PC/SC library (patch 0025)"
"$CC" "${flags[@]}" -shared -fPIC -Wl,-soname,libdistanto-test-pcsc.so -o "$dir/libdistanto-test-pcsc.so" \
  "$src/stub-pcsc.c"
"$CC" "${flags[@]}" -shared -fPIC -o "$dir/stub-module.so" "$src/stub-module.c" \
  -L"$dir" -ldistanto-test-pcsc -Wl,-rpath,'$ORIGIN'
# Linked to the helper's WinPR, which is loaded first and exports SCardEstablishContext too.
"$CC" "${flags[@]}" -o "$dir/open-module" "$src/open-module.c" -I"$PREFIX/include/winpr3" \
  -L"$HELPER/lib" -l:libwinpr3.so.3 -Wl,-rpath,"$HELPER/lib"
"$dir/open-module" "$dir/stub-module.so" \
  || die "the module called WinPR's SCardEstablishContext instead of its own library's"

log "Reading the PIN excludes the client from core dumps (patch 0026)"
"$CC" "${flags[@]}" -o "$dir/read-pin" "$ROOT/scripts/tests/passphrase/read-pin.c" -I"$PREFIX/include/freerdp3" \
  -I"$PREFIX/include/winpr3" -L"$HELPER/lib" -l:libfreerdp3.so.3 -l:libwinpr3.so.3 -Wl,-rpath,"$HELPER/lib"
printf '#!/bin/sh\necho 1234\n' >"$dir/askpass"
chmod +x "$dir/askpass"
FREERDP_ASKPASS="$dir/askpass" "$dir/read-pin" || die "the PIN was read without excluding the process from core dumps"

# Where the Linux app looks for them (DistantoKit `FreeRDPCommand.LinuxHelper`).
log "client and Kerberos plugins where the app looks for them"
for file in bin/sdl-freerdp lib/krb5/plugins/preauth/pkinit.so lib/krb5/plugins/tls/k5tls.so; do
  [[ -f "$HELPER/$file" ]] || die "$file is missing from the helper (FreeRDPCommand.LinuxHelper)"
done

log "Linux checks passed"
