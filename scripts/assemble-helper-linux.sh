#!/usr/bin/env bash
# Linux: assembles the self-contained FreeRDP client from $BUILD/prefix into $BUILD/helper, in the
# layout it has when installed (/usr/lib/distanto):
#   bin/sdl-freerdp         the RDP client
#   lib/*.so.*              every library it needs that is not part of the system
#   lib/freerdp3/           FreeRDP's channel/codec plugins, if any are built as plugins
#   lib/krb5/plugins/       Kerberos plugins: preauth/pkinit.so (the card), tls/k5tls.so (HTTPS to the
#                           KDC proxy), for network level authentication (NLA)
#   ThirdPartyNotices.txt
# Library paths are relative to each file ($ORIGIN), so the directory works wherever it is installed.
# Run through scripts/assemble-helper.sh.
source "$(dirname "$0")/common.sh"

[[ $PLATFORM == linux ]] || die "Linux only; on macOS run scripts/assemble-helper.sh"
command -v patchelf >/dev/null || die "patchelf not found (apt install patchelf)"
[[ -x "$PREFIX/bin/sdl-freerdp" ]] || die "run scripts/build-deps.sh first"

rm -rf "$HELPER"
mkdir -p "$HELPER/bin" "$HELPER/lib"

# copy_closure FILE: copy every library FILE needs from the prefix (recursively) into lib. Any other
# library comes from the system (check-helper-linux.sh verifies that it is there).
copy_closure() {
  local name
  while read -r name; do
    [[ -e "$HELPER/lib/$name" || ! -e "$PREFIX/lib/$name" ]] && continue
    cp -L "$PREFIX/lib/$name" "$HELPER/lib/$name"; chmod u+w "$HELPER/lib/$name"
    copy_closure "$HELPER/lib/$name"
  done < <(patchelf --print-needed "$1")
}

log "Collecting files"
cp "$PREFIX/bin/sdl-freerdp" "$HELPER/$CLIENT"
# Kerberos loads these from its plugin directory, which is built into libkrb5 as a path only root can
# create (build-deps.sh): the connection points it to the helper (plugin_base_dir in krb5.conf).
for plugin in preauth/pkinit.so tls/k5tls.so; do
  [[ -f "$PREFIX/lib/krb5/plugins/$plugin" ]] || die "Kerberos plugin $plugin not found – run scripts/build-deps.sh krb5"
  mkdir -p "$HELPER/lib/krb5/plugins/$(dirname "$plugin")"
  cp "$PREFIX/lib/krb5/plugins/$plugin" "$HELPER/lib/krb5/plugins/$plugin"
done
if compgen -G "$PREFIX/lib/freerdp3/*.so" >/dev/null; then
  mkdir -p "$HELPER/lib/freerdp3"; cp -L "$PREFIX"/lib/freerdp3/*.so "$HELPER/lib/freerdp3/"
fi
chmod -R u+w "$HELPER"

# So far lib holds only plugins: the client and the plugins are the roots of the closure.
while IFS= read -r -d '' f; do copy_closure "$f"; done < <(find "$HELPER/bin" "$HELPER/lib" -type f -print0)

log "Writing third-party notices"
"$ROOT/scripts/third-party-notices.sh" >"$HELPER/ThirdPartyNotices.txt"

log "Setting library paths"
while IFS= read -r -d '' f; do
  rel="$(python3 -I -c 'import os,sys;print(os.path.relpath(sys.argv[1],os.path.dirname(sys.argv[2])))' \
    "$HELPER/lib" "$f")"
  if [[ "$rel" == . ]]; then patchelf --set-rpath '$ORIGIN' "$f"; else patchelf --set-rpath "\$ORIGIN/$rel" "$f"; fi
done < <(find "$HELPER/bin" "$HELPER/lib" -type f ! -name '*.txt' -print0)

"$ROOT/scripts/check-helper.sh"
log "Helper ready in $HELPER ($(du -sh "$HELPER" | cut -f1))"
