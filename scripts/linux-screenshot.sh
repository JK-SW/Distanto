#!/usr/bin/env bash
# Screenshot of the Linux app's window without a visible desktop: a headless GNOME Shell (Wayland)
# with its own D-Bus session and runtime directory, so nothing touches the user's desktop. Needs
# a debug build (`swift build --package-path app/DistantoLinux`) and gnome-shell.
#   scripts/linux-screenshot.sh <file.png> [data directory] [language, e.g. cs]
# The data directory holds the connections (`profiles.json`); empty or missing = the welcome.
# DISTANTO_SCREENSHOT_EDITOR=1 in the environment: with the connection editor open;
# DISTANTO_SCREENSHOT_SHORTCUTS=1: with the keyboard shortcuts open (_SETTINGS, _ABOUT: the settings, About);
# DISTANTO_SCREENSHOT_DELAY=<seconds>: taken later (e.g. once the card is read; at most 25).
set -euo pipefail

[[ $# -ge 1 ]] || { echo "usage: $0 <file.png> [data directory] [language]" >&2; exit 2; }
root="$(cd "$(dirname "$0")/.." && pwd)"
app="$root/app/DistantoLinux/.build/debug/distanto"
[[ -x $app ]] || { echo "build the app first: swift build --package-path app/DistantoLinux" >&2; exit 1; }
out="$(realpath -m "$1")"
language="${3:-en}"

runtime="$(mktemp -d)"
scratch="$(mktemp -d)"  # the data directory when none is given (no connections: the welcome)
if [[ -n ${2:-} ]]; then data="$(realpath -m "$2")"; else data="$scratch"; fi
# The desktop portal mounts its documents in the runtime directory.
trap 'fusermount -u "$runtime/doc" 2>/dev/null || true; rm -rf "$runtime" "$scratch"' EXIT
chmod 700 "$runtime"

# A GNOME desktop for the portal: it then reads the user's appearance (accent colour, fonts, window
# buttons) as on the real desktop; else the defaults of the fallback portal. The screenshots thus
# follow the appearance set in the VM (for checking the look, not yet for the guides). Ubuntu's
# desktop is "ubuntu:GNOME" (its accent colours need it), as its session names it.
desktop="GNOME"
[[ -f /usr/share/wayland-sessions/ubuntu.desktop ]] && desktop="ubuntu:GNOME"
XDG_CURRENT_DESKTOP="${XDG_CURRENT_DESKTOP:-$desktop}" XDG_RUNTIME_DIR="$runtime" GIO_USE_VFS=local GVFS_DISABLE_FUSE=1 APP="$app" OUT="$out" DATA="$data" LANG_CHOICE="$language" \
  dbus-run-session -- bash -c '
    gnome-shell --headless --wayland --no-x11 --virtual-monitor 1100x720 >/dev/null 2>&1 &
    shell=$!
    for _ in $(seq 100); do [[ -S $XDG_RUNTIME_DIR/wayland-0 ]] && break; sleep 0.1; done
    if [[ ! -S $XDG_RUNTIME_DIR/wayland-0 ]]; then
      echo "gnome-shell did not start a headless Wayland display" >&2
      kill "$shell" 2>/dev/null || true
      exit 1
    fi
    WAYLAND_DISPLAY=wayland-0 GDK_BACKEND=wayland LANGUAGE="$LANG_CHOICE" DISTANTO_SCREENSHOT="$OUT" \
      DISTANTO_DATA_DIR="$DATA" timeout 30 "$APP" || status=$?
    kill "$shell" 2>/dev/null || true
    exit "${status:-0}"'
