#!/usr/bin/env bash
# One smoke test variant in a GNOME Shell of its own without a display (scripts/smoke-run.sh starts it
# in a D-Bus session of its own): the debug app connects, this script waits for the remote desktop
# window, takes the screenshot, does the variant's actions (actions.txt, one per line) with a
# screenshot after each, then lets the app disconnect. Environment: DIR (the variant), APP.
# Actions: toggleFullScreen – the window manager switches the client's window between full screen and a
# window (the client must follow: resize its desktop, draw on), checked by the window's state. Not the
# client's shortcut: GNOME Shell's virtual keyboard does not reach a client in a desktop without a
# keyboard (tried 2026-12-08).
set -uo pipefail

# Without XWayland: in a desktop of its own GNOME Shell cannot start it (it needs the service manager),
# and the client would wait for a display that never answers. SDL uses Wayland here.
# Its displays: monitors.txt (sizes, one per line; the first is the main one), by default one.
monitors=()
while read -r size; do [[ -n $size ]] && monitors+=(--virtual-monitor "$size"); done < <(cat "$DIR/monitors.txt" 2>/dev/null)
((${#monitors[@]})) || monitors=(--virtual-monitor 1920x1080)
gnome-shell --headless --wayland --no-x11 --unsafe-mode "${monitors[@]}" >"$DIR/shell.log" 2>&1 &
shell=$!
for _ in $(seq 100); do [[ -S $XDG_RUNTIME_DIR/wayland-0 ]] && break; sleep 0.1; done
if [[ ! -S $XDG_RUNTIME_DIR/wayland-0 ]]; then
  echo "gnome-shell did not start" >"$DIR/app.log"
  kill "$shell" 2>/dev/null
  exit 2
fi

# GNOME Shell's JavaScript; it answers "(true, '<result>')" – the first is whether it ran.
shell_eval() {
  gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell \
    --method org.gnome.Shell.Eval "$1" 2>/dev/null || true
}
screenshot() { # FILE
  gdbus call --session --dest org.gnome.Shell.Screenshot --object-path /org/gnome/Shell/Screenshot \
    --method org.gnome.Shell.Screenshot.Screenshot false false "$1" >/dev/null 2>&1 || true
}
# The windows, for the report: title | process | full screen | minimized | size | display.
windows() {
  shell_eval 'global.get_window_actors().map(a => { const w = a.meta_window; const r = w.get_frame_rect();
    return [w.get_title(), w.get_pid(), w.is_fullscreen() ? "fullscreen" : "-", w.minimized ? "minimized" : "-",
      r.width + "x" + r.height, "monitor " + w.get_monitor()].join(" | "); }).join(" ;; ")'
}
client_windows() { echo "global.get_window_actors().map(a => a.meta_window).filter(w => w.get_pid() == ${pid:-0})"; }
raise_client() {
  shell_eval "$(client_windows).forEach(w => w.activate(global.get_current_time()))" >/dev/null
  sleep 1
}
client_fullscreen() { shell_eval "$(client_windows).map(w => w.is_fullscreen()).join()" | tr -d '"' | sed -n "s/.*'\(.*\)')/\1/p"; }

WAYLAND_DISPLAY=wayland-0 GDK_BACKEND=wayland "$APP" >"$DIR/app.log" 2>&1 &
app=$!
# The app writes ready.json or ends (its own timeouts decide); an hour is only a guard.
for _ in $(seq 18000); do
  [[ -f $DIR/ready.json ]] && break
  kill -0 "$app" 2>/dev/null || break
  sleep 0.2
done
if [[ -f $DIR/ready.json ]]; then
  pid="$(sed -n 's/.*"clientPID" *: *\([0-9]*\).*/\1/p' "$DIR/ready.json")"
  echo "when connected: $(windows)" >"$DIR/windows.txt"
  # The desktop window shows a few seconds after the connection: wait for it (at most a minute), then
  # let it draw.
  found=no
  [[ -n $pid ]] || found="no (no client PID: the client ended?)"
  for _ in $( [[ -n $pid ]] && seq 120); do
    if shell_eval "$(client_windows).length > 0" | grep -q "'true'"; then
      found=yes
      break
    fi
    sleep 0.5
  done
  sleep 3
  raise_client  # a window that did not get the focus may open below
  echo "client window found: $found; before the screenshot: $(windows)" >>"$DIR/windows.txt"
  screenshot "$DIR/screenshot.png"
  number=1
  while read -r action; do
    [[ -n $action ]] || continue
    number=$((number + 1))
    case "$action" in
      toggleFullScreen)
        before="$(client_fullscreen)"
        raise_client
        shell_eval "$(client_windows).forEach(w => w.is_fullscreen() ? w.unmake_fullscreen() : w.make_fullscreen())" >/dev/null
        sleep 5
        after="$(client_fullscreen)"
        result="failed"
        [[ -n $before && -n $after && $before != "$after" ]] && result="ok"
        echo "toggleFullScreen: $result (full screen $before -> $after)" >>"$DIR/actions-result.txt"
        ;;
      *) echo "$action: unknown action" >>"$DIR/actions-result.txt"; continue ;;
    esac
    screenshot "$DIR/screenshot-$number.png"
  done < <(cat "$DIR/actions.txt" 2>/dev/null)
  touch "$DIR/captured"
fi
wait "$app"
status=$?
kill "$shell" 2>/dev/null || true
exit "$status"
