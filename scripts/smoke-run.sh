#!/usr/bin/env bash
# Runs the prepared smoke test variants of one machine (started by scripts/smoke-test.sh, on macOS
# directly, on Linux over SSH): each subdirectory of RUN-DIR holds a spec.json (`SmokeTest`). For each
# one the debug app connects, this script takes a screenshot of the remote desktop when the app says
# it has settled (ready.json), and the app writes result.json and ends.
#   scripts/smoke-run.sh RUN-DIR [--manual-pin]
# --manual-pin: the PIN dialog shows and the user types the PIN (on Linux on the visible desktop);
# otherwise the dialog answers with the test token's stored PIN (`SmokePIN`).
# Stops after a variant whose PIN the card refused (status 3) or whose stored PIN the gateway did not
# accept for another reason (status 4: never sent again), or when RUN-DIR/stop appears (another
# machine stopped). Exit status: 0 all connected, 1 a variant failed, 3 or 4 stopped for the PIN.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
run="$(cd "${1:?usage: $0 RUN-DIR [--manual-pin]}" && pwd)"
manual=0
[[ ${2:-} == --manual-pin ]] && manual=1

# Linux: the card is reached through pcscd, which polkit opens only to the active desktop session.
# A process started over SSH belongs to the SSH session; one started by the user's service manager is
# counted to the user's desktop session (as the desktop's apps are). Hence once more through it.
if [[ $(uname) == Linux && -z ${DISTANTO_SMOKE_SCOPE:-} ]]; then
  exec systemd-run --user --wait --pipe --collect --quiet --same-dir \
    --setenv=DISTANTO_SMOKE_SCOPE=1 --setenv=PATH="$PATH" --setenv=HOME="$HOME" \
    ${DISPLAY:+--setenv=DISPLAY="$DISPLAY"} -- "$0" "$@"
fi

# The app writes ready.json when the desktop drew, or ends: its own timeouts decide (spec.json); this
# limit is only a guard.
READY_LIMIT=3600
wait_for() { # FILE SECONDS PID: the file appears (0), or the process ended / time ran out (1)
  local file="$1" limit=$(($2 * 5)) pid="$3"
  for ((i = 0; i < limit; i++)); do
    [[ -f $file ]] && return 0
    kill -0 "$pid" 2>/dev/null || return 1
    sleep 0.2
  done
  return 1
}

# Deletes the PIN stored for the certificate (SHA-1) – never reads it.
forget_pin() { # CERTIFICATE
  if [[ $(uname) == Darwin ]]; then
    security delete-generic-password -s distanto-smoke-pin -a "$1" >/dev/null 2>&1 || true
  else
    if command -v secret-tool >/dev/null; then
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus" \
        secret-tool clear service distanto-smoke-pin card "$1" >/dev/null 2>&1 || true
    fi
    rm -f "$HOME/.config/distanto-smoke/pin-$1"
  fi
}

# One variant on macOS: the debug app, the screenshot of the client's window.
run_mac() { # VARIANT-DIR
  local dir="$1" app="$root/build/DerivedData/Build/Products/Debug/Distanto.app/Contents/MacOS/Distanto"
  local pin=() status=0
  ((manual)) || pin=(DISTANTO_SMOKE_PIN=stored)
  env DISTANTO_SMOKE_TEST="$dir" DISTANTO_DATA_DIR="$dir/data" ${pin[@]+"${pin[@]}"} \
    "$app" -ApplePersistenceIgnoreState YES >"$dir/app.log" 2>&1 &
  local pid=$!
  if wait_for "$dir/ready.json" "$READY_LIMIT" "$pid"; then
    # A locked screen still runs the session, but a screenshot shows nothing of it: noted for the report.
    if ioreg -n Root -d1 | grep -q '"CGSSessionScreenIsLocked"=Yes'; then
      touch "$dir/screen-locked"
    fi
    local window
    window="$(sed -n 's/.*"windowID" *: *\([0-9]*\).*/\1/p' "$dir/ready.json")"
    if [[ -n $window ]]; then
      screencapture -x -o -l"$window" "$dir/screenshot.png" 2>>"$dir/app.log" || true
    else
      # Never the whole screen: it shows whatever else is open on this Mac.
      echo "no client window: no screenshot" >>"$dir/app.log"
    fi
    # Switching the window needs Accessibility for the app running the test (as the green button): not yet.
    while read -r action; do
      [[ -n $action ]] && echo "$action: not done on macOS yet" >>"$dir/actions-result.txt"
    done < <(cat "$dir/actions.txt" 2>/dev/null)
    touch "$dir/captured"
  fi
  wait "$pid" || status=$?
  # The app removed its test preferences, but cfprefsd may write them back after it quit.
  defaults delete io.github.jk-sw.distanto.smoke >/dev/null 2>&1 || true
  defaults delete io.github.jk-sw.distanto.test-data >/dev/null 2>&1 || true
  return "$status"
}

# One variant on Linux: in a headless GNOME Shell of its own (as scripts/linux-screenshot.sh), with
# its own D-Bus session (the PIN dialog's messages stay in it); the screenshot through GNOME Shell.
# With --manual-pin on the visible desktop instead (the PIN dialog must be seen).
run_linux() { # VARIANT-DIR
  local dir="$1" app="$root/app/DistantoLinux/.build/debug/distanto" status=0
  local common=(DISTANTO_SMOKE_TEST="$dir" DISTANTO_DATA_DIR="$dir/data" DISTANTO_HELPER="$root/build/helper")
  if ((manual)); then
    # The visible desktop's display (the user agreed to it with --manual-pin).
    local bus="unix:path=/run/user/$(id -u)/bus"
    env "${common[@]}" DBUS_SESSION_BUS_ADDRESS="$bus" WAYLAND_DISPLAY=wayland-0 XDG_RUNTIME_DIR="/run/user/$(id -u)" \
      "$app" >"$dir/app.log" 2>&1 &
    local pid=$!
    if wait_for "$dir/ready.json" "$READY_LIMIT" "$pid"; then
      DBUS_SESSION_BUS_ADDRESS="$bus" gdbus call --session --dest org.gnome.Shell.Screenshot \
        --object-path /org/gnome/Shell/Screenshot --method org.gnome.Shell.Screenshot.Screenshot \
        false false "$dir/screenshot.png" >/dev/null 2>>"$dir/app.log" || true
      touch "$dir/captured"
    fi
    wait "$pid" || status=$?
    return "$status"
  fi
  local runtime
  runtime="$(mktemp -d)"
  chmod 700 "$runtime"
  local desktop="GNOME"
  [[ -f /usr/share/wayland-sessions/ubuntu.desktop ]] && desktop="ubuntu:GNOME"
  # Never the user's desktop: the service manager passes on its X display (`DISPLAY`, `XAUTHORITY`),
  # and the client would open its window there instead of in this desktop of its own.
  env -u DISPLAY -u XAUTHORITY -u WAYLAND_DISPLAY \
    "${common[@]}" DISTANTO_SMOKE_PIN=stored DIR="$dir" APP="$app" XDG_RUNTIME_DIR="$runtime" \
    XDG_CURRENT_DESKTOP="$desktop" GIO_USE_VFS=local GVFS_DISABLE_FUSE=1 \
    dbus-run-session -- "$root/scripts/smoke-headless.sh" 2>>"$dir/shell.log" || status=$?
  fusermount -u "$runtime/doc" 2>/dev/null || true
  rm -rf "$runtime"
  return "$status"
}

# The user's own Distanto on the desktop would take the test over (the same app ID on that session bus).
if [[ $(uname) == Linux ]] && ((manual)) && pgrep -u "$(id -u)" -x distanto >/dev/null; then
  echo "Quit Distanto on this machine's desktop first (--manual-pin runs the test there)." >&2
  exit 2
fi

worst=0
for dir in "$run"/*/; do
  dir="${dir%/}"
  [[ -f $dir/spec.json ]] || continue
  if [[ -f $run/stop ]]; then
    echo "$(basename "$dir"): skipped (the run was stopped)"
    continue
  fi
  rm -rf "$dir/data" "$dir/ready.json" "$dir/captured" "$dir/result.json" "$dir/pin-asked" "$dir/pin.txt" "$dir/screen-locked" \
    "$dir/actions-result.txt" "$dir"/screenshot*.png
  mkdir -p "$dir/data"
  status=0
  if [[ $(uname) == Darwin ]]; then run_mac "$dir" || status=$?; else run_linux "$dir" || status=$?; fi
  echo "$status" >"$dir/exit-status"
  [[ -f $dir/result.json ]] || printf '{"outcome": "notRun", "problem": "the app ended with status %s without a result"}\n' \
    "$status" >"$dir/result.json"
  outcome="$(sed -n 's/.*"outcome" *: *"\([a-zA-Z]*\)".*/\1/p' "$dir/result.json")"
  echo "$(basename "$dir"): $outcome"
  # Not shipped back: the client's settings and the computer's certificate stored on first use.
  rm -rf "$dir/data"
  # A stored PIN sent but not accepted by the gateway may be wrong: deleted, never sent again.
  if grep -q "answered once with the stored PIN" "$dir/pin.txt" 2>/dev/null &&
    ! grep -q '"pinAccepted" *: *true' "$dir/result.json"; then
    certificate="$(sed -n 's/.*"certificate" *: *"\([0-9a-f]\{40\}\)".*/\1/p' "$dir/result.json")"
    if grep -q '"storedPINDeleted" *: *true' "$dir/result.json"; then
      deleted="deleted"
    elif [[ $outcome != pinRejected && -n $certificate ]] && grep -qx "$certificate" "$run/pin-accepted" 2>/dev/null; then
      # The gateway accepted this PIN earlier in the run: it is right, the attempt broke off.
      deleted="kept (the gateway accepted it earlier in this run: the attempt broke off)"
    else
      # The app ended before it could delete it (crashed, killed): the script does.
      if [[ -n $certificate ]]; then
        forget_pin "$certificate"
        deleted="deleted by the script"
      else
        deleted="NOT deleted (no certificate in the result): delete it by hand, see scripts/smoke-test.sh"
      fi
    fi
    echo "The stored PIN was sent but the gateway did not accept it ($outcome): $deleted. Stopping." >&2
    touch "$run/stop"
    [[ $outcome == pinRejected ]] && exit 3
    exit 4
  fi
  if [[ $outcome == pinRejected ]]; then
    echo "The card refused the PIN typed by hand. Stopping." >&2
    touch "$run/stop"
    exit 3
  fi
  [[ $outcome == connected ]] || worst=1
done
exit "$worst"
