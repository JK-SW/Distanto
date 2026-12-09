#!/usr/bin/env bash
# One smoke test variant in a GNOME Shell of its own without a display (scripts/smoke-run.sh starts it
# in a D-Bus session of its own): the debug app connects, this script waits for the remote desktop
# window, takes the screenshot, does the variant's actions (actions.txt, one per line) with a
# screenshot after each, then lets the app disconnect. Environment: DIR (the variant), APP.
# Actions: toggleFullScreen – the window manager switches the client's window between full screen and a
# window (the client must follow: resize its desktop, draw on), checked by the window's state. Not the
# client's shortcut: GNOME Shell's virtual keyboard does not reach a client in a desktop without a
# keyboard (tried 2026-12-08).
# connectionBar – the Linux connection bar (patch 0030) with a virtual pointer (it reaches the client,
# unlike the keyboard): shows at the top edge, hides after the pointer left, is drawn (the screenshots
# differ where it is), and its buttons work – larger, smaller, the list of scales, pin, log, full
# screen and back, minimize (not Disconnect: the app disconnects at the end). The client logs when
# the bar shows and hides and where its buttons are (`SmokeTest.clientLogFilter`); one line per step
# ("connectionBar/<step>: ok"), then "connectionBar: ok" or which steps failed.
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

# The connection bar (action connectionBar). Window points are the screen's here (one virtual monitor
# at scale 1); the client's content starts below its frame's decorations, if any.
LOG="$DIR/logs/last-session.log"
log_count() { local n; n="$(grep -ac -- "$1" "$LOG" 2>/dev/null)"; echo "${n:-0}"; }
# The bar's last layout: "window WxH[ full screen]; bar x,y,w,h; pin x,y,w,h[ disabled]; …; choice N x,y,w,h…".
bar_layout() { grep -a "connection bar layout: " "$LOG" 2>/dev/null | tail -1 | sed 's/.*connection bar layout: //'; }
bar_rect() { # NAME [REQUEST] – "x y w h" in window points, empty when not there (or disabled)
  bar_layout | tr ';' '\n' | sed 's/^ //' | awk -v n="$1" -v r="${2:-}" '
    $1 == n && r == "" && $3 != "disabled" { split($2, a, ","); print a[1], a[2], a[3], a[4]; exit }
    $1 == n && r != "" && $2 == r { split($3, a, ","); print a[1], a[2], a[3], a[4]; exit }'
}
frame() { shell_eval "$(client_windows).map(w => { const r = w.get_frame_rect(); return [r.x, r.y, r.width, r.height].join(' '); }).join()" | sed -n "s/.*'\(.*\)')/\1/p" | tr -d '"'; }
pointer() { # JavaScript with p (the virtual pointer), C (Clutter), G (GLib)
  shell_eval "(() => { const C = imports.gi.Clutter; const G = imports.gi.GLib;
    const backend = C.get_default_backend ? C.get_default_backend() : global.stage.context.get_backend(); // GNOME 46 | 51
    if (!global._smokePointer) global._smokePointer = backend.get_default_seat().create_virtual_device(C.InputDeviceType.POINTER_DEVICE);
    const p = global._smokePointer; $1; return 'ok'; })()" >/dev/null
}
move_to() { pointer "p.notify_absolute_motion(G.get_monotonic_time(), $1, $2)"; }
# Where the window's content starts on the screen: below the decorations (frame minus the window size
# the bar logged, centred horizontally).
content_origin() {
  local fx fy fw fh size ww wh
  read -r fx fy fw fh <<<"$(frame)"
  size="$(bar_layout | sed -n 's/^window \([0-9]*\)x\([0-9]*\).*/\1 \2/p')"
  read -r ww wh <<<"${size:-$fw $fh}"
  echo "$((fx + (fw - ww) / 2)) $((fy + fh - wh))"
}
away() { local fx fy fw fh; read -r fx fy fw fh <<<"$(frame)"; move_to $((fx + fw / 2)) $((fy + fh / 2)); }
# Moves to the content's top edge (its height above the decorations is not known before the bar shows:
# goes down from the frame's top until the bar shows). Echoes the screen y, empty when it did not show.
show_bar() {
  local fx fy fw fh before dy
  before="$(log_count "connection bar shown")"
  if ((before > $(log_count "connection bar hidden"))); then  # still shown: first let it hide
    away
    waits_for "connection bar hidden" "$(($(log_count "connection bar hidden")))" || true
  fi
  read -r fx fy fw fh <<<"$(frame)"
  for dy in 1 $(seq 3 2 61); do
    move_to $((fx + fw / 2)) $((fy + dy))
    sleep 0.15
    if (($(log_count "connection bar shown") > before)); then
      sleep 0.5  # drawn
      echo $((fy + dy))
      return
    fi
  done
}
click() { # NAME [REQUEST] – clicks the middle of the bar's button (or a scale in the list)
  local x y w h ox oy
  read -r x y w h <<<"$(bar_rect "$@")"
  [[ -n ${h:-} ]] || return 1
  read -r ox oy <<<"$(content_origin)"
  move_to $((ox + x + w / 2)) $((oy + y + h / 2))
  sleep 0.3
  pointer "p.notify_button(G.get_monotonic_time(), C.BUTTON_PRIMARY, C.ButtonState.PRESSED);
    p.notify_button(G.get_monotonic_time(), C.BUTTON_PRIMARY, C.ButtonState.RELEASED)"
  sleep 0.5
}
waits_for() { # TEXT COUNT-BEFORE – whether the log gets another line with TEXT within 5 s
  for _ in $(seq 25); do (($(log_count "$1") > $2)) && return 0; sleep 0.2; done
  return 1
}
# The share of pixels that differ in the bar's rectangle (screen) between two screenshots, in percent.
pixels_differ() { # A B X Y W H
  python3 -I - "$@" <<'PY' 2>/dev/null || echo "?"
import sys
from PIL import Image, ImageChops
a, b = (Image.open(f).convert("RGB") for f in sys.argv[1:3])
x, y, w, h = (int(v) for v in sys.argv[3:7])
box = (x, y, x + w, y + h)
diff = ImageChops.difference(a.crop(box), b.crop(box)).convert("L").point(lambda v: 255 if v > 8 else 0)
print(round(100 * sum(1 for v in diff.getdata() if v) / max(1, w * h)))
PY
}
bar_step() { # STEP RESULT [DETAIL]
  echo "connectionBar/$1: $2${3:+ ($3)}" >>"$DIR/actions-result.txt"
  [[ $2 == ok ]] || bar_failed+=("$1")
}
test_connection_bar() { # NUMBER – of the action, for the screenshots' names
  local y n before x0 y0 x w h ox oy shown_png="$DIR/screenshot-$1-bar-shown.png" hidden_png="$DIR/screenshot-$1-bar-hidden.png"
  bar_failed=()
  bar_skipped=""
  raise_client
  away
  sleep 4  # a bar shown after going full screen hides
  y="$(show_bar)"
  if [[ -z $y ]]; then
    bar_step show failed "no 'connection bar shown' with the pointer at the top edge"
    echo "connectionBar: failed (the bar did not show)" >>"$DIR/actions-result.txt"
    return
  fi
  bar_step show ok "pointer at y $y"
  screenshot "$shown_png"
  read -r x0 y0 w h <<<"$(bar_rect bar)"
  read -r ox oy <<<"$(content_origin)"
  before="$(log_count "connection bar hidden")"
  away
  if waits_for "connection bar hidden" "$before"; then bar_step hide ok; else bar_step hide failed "still shown 5 s after the pointer left"; fi
  sleep 0.5
  screenshot "$hidden_png"
  n="$(pixels_differ "$shown_png" "$hidden_png" $((ox + x0)) $((oy + y0)) "$w" "$h")"
  if [[ $n == "?" ]]; then
    bar_step drawn ok "not compared: no Python Imaging Library"
  elif ((n >= 20)); then
    bar_step drawn ok "$n % of its pixels differ from the screenshot without it"
  else
    bar_step drawn failed "only $n % of its pixels differ from the screenshot without it"
  fi

  # The scale: larger, smaller, a scale from the list. Only with the display channel (once Windows
  # signed in, e.g. NLA); before, the bar shows the scale disabled.
  show_bar >/dev/null
  if [[ -z $(bar_rect scale) ]]; then
    echo "connectionBar/scale: skipped (disabled: no display channel yet, e.g. before signing in to Windows)" \
      >>"$DIR/actions-result.txt"
    bar_skipped="scale"
  fi
  for button in $([[ -z ${bar_skipped:-} ]] && echo larger smaller); do
    show_bar >/dev/null
    before="$(log_count "desktop scale changed by the user")"
    if ! click "$button"; then
      bar_step "$button" failed "no such button, or disabled: $(bar_layout)"
    elif waits_for "desktop scale changed by the user" "$before"; then
      bar_step "$button" ok
    else
      bar_step "$button" failed "no scale change in the log"
    fi
    sleep 2
  done
  show_bar >/dev/null
  before="$(log_count "desktop scale changed by the user")"
  if [[ -n ${bar_skipped:-} ]]; then
    :
  elif ! click scale; then
    bar_step list failed "no scale button, or disabled"
  else
    sleep 0.5
    local request
    request="$(bar_layout | tr ';' '\n' | awk '$1 == "choice" && $4 != "chosen" { print $2; exit }')"
    if [[ -z $request ]]; then
      bar_step list failed "the list did not open: $(bar_layout)"
    elif click choice "$request" && waits_for "desktop scale changed by the user" "$before"; then
      bar_step list ok "chose $request"
    else
      bar_step list failed "choosing $request changed nothing"
    fi
  fi
  sleep 2

  # Pinned, the bar stays after the pointer left; unpinned, it hides.
  show_bar >/dev/null
  before="$(log_count "connection bar hidden")"
  click pin
  away
  sleep 2
  if (($(log_count "connection bar hidden") == before)); then bar_step pin ok; else bar_step pin failed "hid though pinned"; fi
  click pin
  away
  if waits_for "connection bar hidden" "$before"; then bar_step unpin ok; else bar_step unpin failed "stayed after unpinning"; fi

  # The connection log (the app opens its window), full screen and back, minimize.
  show_bar >/dev/null
  before="$(log_count "the user asked to show the connection log")"
  if click log && waits_for "the user asked to show the connection log" "$before"; then bar_step log ok; else bar_step log failed; fi
  raise_client
  local state
  for _ in 1 2; do
    state="$(client_fullscreen)"
    show_bar >/dev/null
    click screen
    sleep 3
    if [[ -n $state && $(client_fullscreen) != "$state" ]]; then
      bar_step screen ok "full screen $state -> $(client_fullscreen)"
    else
      bar_step screen failed "full screen stayed $state"
    fi
    away
    sleep 4  # the bar shown after the switch hides
  done
  show_bar >/dev/null
  click minimize
  sleep 1
  if shell_eval "$(client_windows).map(w => w.minimized).join()" | grep -q "true"; then
    bar_step minimize ok
  else
    bar_step minimize failed "the window is not minimized"
  fi
  shell_eval "$(client_windows).forEach(w => { w.unminimize(); w.activate(global.get_current_time()); })" >/dev/null
  sleep 1
  away
  if ((${#bar_failed[@]})); then
    echo "connectionBar: failed (${bar_failed[*]})" >>"$DIR/actions-result.txt"
  else
    echo "connectionBar: ok${bar_skipped:+ (not tested: $bar_skipped, disabled)}" >>"$DIR/actions-result.txt"
  fi
}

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
      connectionBar) test_connection_bar "$number" ;;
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
