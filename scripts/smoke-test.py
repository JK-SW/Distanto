#!/usr/bin/env python3
"""Smoke test of real connections on the Mac and the Linux machines (see scripts/smoke-test.sh)."""

import argparse
import concurrent.futures
import datetime
import html
import json
import os
import pathlib
import re
import shlex
import struct
import subprocess
import sys
import threading

ROOT = pathlib.Path(__file__).resolve().parent.parent
# Everything of the smoke test on this Mac, next to the repository (never in it: it names the user's
# machines and computers): smoke.json and results/<time>/. DISTANTO_SMOKE_HOME moves it.
HOME = pathlib.Path(os.environ.get("DISTANTO_SMOKE_HOME", ROOT.parent / "distanto-smoke")).expanduser()
CONFIG = HOME / "smoke.json"
RESULTS = HOME / "results"
KEEP_RUNS = 20
SIGN_IN_SECONDS = 90
MAC_PROFILES = pathlib.Path.home() / "Library/Application Support/Distanto/profiles.json"
# Differ per machine: each test token has its own certificate, each system finds its card module.
PER_MACHINE = ("id", "certificateSHA1", "pkcs11Module")
PER_MACHINE_DISPLAY = ("fullScreenDisplay",)
EXAMPLE = """{
  "connection": {"fromProfile": "Office"},
  "machines": {
    "mac": {},
    "ubuntu": {"ssh": "my-ubuntu-vm", "repo": "~/distanto-repo"},
    "fedora": {"ssh": "my-fedora-vm", "repo": "~/distanto-repo", "buildOn": "ubuntu", "overrides": {}}
  },
  "keepRuns": 20,
  "matrices": {
    "quick": [{"security": "rdp"}],
    "full": [
      {"security": "rdp"}, {"security": "tls"}, {"security": "nla"}, {"security": "automatic"},
      {"security": "nla", "display.mode": "fullScreen"},
      {"security": "nla", "display.scale": 150},
      {"security": "nla", "display.mode": "fullScreen", "display.scale": 200}
    ]
  }
}"""
lock = threading.Lock()
# One build at a time on a machine: a machine without Swift is built on another one ("buildOn"), maybe
# while that one builds for itself.
build_locks = {}
# Syncs write one manifest file here: one at a time.
sync_lock = threading.Lock()
# A card refused its stored PIN: no machine starts any more (`stop_others`).
stopped = threading.Event()


def say(machine, text):
    with lock:
        print(f"[{machine}] {text}", flush=True)


def parse_variant(text):
    """'security=nla,display.scale=150' -> {"security": "nla", "display.scale": 150}"""
    variant = {}
    for part in filter(None, text.split(",")):
        key, _, value = part.partition("=")
        if not key or not _:
            sys.exit(f"not KEY=VALUE: {part}")
        if re.fullmatch(r"-?\d+", value):
            variant[key] = int(value)
        elif value in ("true", "false"):
            variant[key] = value == "true"
        elif value == "null":
            variant[key] = None
        else:
            variant[key] = value
    return variant


# What a variant expects instead of connecting ("_expect", keys with "_" are not connection settings):
# "refused" – the computer refuses that security (e.g. one that offers RDP security only); the failure
# texts are SessionFailure's.
EXPECTATIONS = {"refused": ("securityRefused", "computerOffersOnlyWeakerSecurity"),
                "gatewayUnreachable": ("gatewayUnreachable",)}
# In the client's log: never fine (a stored computer certificate read wrongly, a crash).
BAD_LOG_TEXTS = ("HAS CHANGED", "BIO_new failed", "Segmentation fault", "SIGSEGV")
# ERROR lines the client writes in a working session (before Disconnect): not worth a warning.
USUAL_ERRORS = ("kerberos_QueryContextAttributesCommon]: TODO",
                # WinPR looks for an optional Kerberos function the macOS build of krb5 does not have.
                "could not find procedure krb5_get_etype_info")
# What smoke-run.sh writes for an action it cannot do on macOS yet.
MAC_ACTION_MISSING = "not done on macOS yet"
# The window as it opened (patch 0033), in pixels; a window connection asks for it with /size.
WINDOW_SIZE = re.compile(r"window size: (\d+)x(\d+) pixels \(asked for (\d+)x(\d+)\), "
                         r"usable area of its display: (\d+)x(\d+) pixels")
ASKED_SIZE = re.compile(r"^Distanto: .* /size:(\d+)x(\d+)", re.M)
# screencapture behind a locked screen, or without the screen recording permission of the app running it.
CAPTURE_DENIED = "could not create image from window"
# From here on the client is being disconnected: its errors (closed channels) are not the session's.
DISCONNECT_MARK = "Caught signal 'Terminated"  # Linux 'Terminated', macOS 'Terminated: 15'


def read(path):
    try:
        return path.read_text(errors="replace")
    except OSError:
        return ""


def settings(variant):
    """The connection changes of a variant (without its expectations)."""
    return {k: v for k, v in variant.items() if not k.startswith("_")}


def variant_name(index, variant):
    words = [f"{k.lstrip('_').split('.')[-1]}-{v}" for k, v in variant.items()] or ["as-saved"]
    return f"{index:02d}-" + re.sub(r"[^A-Za-z0-9.-]+", "_", "_".join(words))


def run(command, machine, check=True, **kwargs):
    binary = isinstance(kwargs.get("input"), bytes)
    result = subprocess.run(command, capture_output=True, text=not binary, **kwargs)
    if check and result.returncode != 0:
        output = result.stdout + result.stderr
        if binary:
            output = output.decode(errors="replace")
        say(machine, f"failed: {' '.join(map(str, command))}\n{output[-4000:]}")
        raise RuntimeError(f"{machine}: {command[0]} failed")
    return result


def source_files():
    """The working tree as it is: tracked and new files (not the ignored ones), without deleted ones."""
    listed = subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=ROOT,
                            capture_output=True, check=True).stdout.split(b"\0")
    return sorted({f for f in listed if f and (ROOT / f.decode()).is_file()})


def sync(machine, config):
    """The working tree as it is (also uncommitted changes) to the machine's copy of the repository."""
    with sync_lock:
        sync_locked(machine, config)


def sync_locked(machine, config):
    ssh, repo = config["ssh"], config.get("repo", "~/distanto-repo")
    # Without macOS metadata files, with the list of its files: a source file deleted here goes there
    # too (else it would still be built). The ignored directories (the builds) stay.
    files = source_files()
    manifest = ROOT / "build/smoke-manifest.txt"
    manifest.parent.mkdir(parents=True, exist_ok=True)
    manifest.write_bytes(b"\n".join(files) + b"\n")
    names = b"\0".join([*files, b"build/smoke-manifest.txt"])
    tar = run(["tar", "--no-xattrs", "--null", "-T", "-", "-cf", "-"], machine, cwd=ROOT, input=names,
              env={**os.environ, "COPYFILE_DISABLE": "1"}).stdout
    run(["ssh", ssh, f"mkdir -p {repo} && cd {repo} && tar xf - && find . -name '._*' -delete"], machine, input=tar)
    # Files there that are not here – unless git ignores them (builds, generated files): deleted.
    listing = ("comm -23 <(find app scripts patches docs .github -type f -not -path '*/.build/*' | sort) "
               "<(sort build/smoke-manifest.txt)")
    extra = [f for f in run(["ssh", ssh, f"cd {repo} && bash -c {shlex.quote(listing)}"], machine).stdout.split("\n") if f]
    if extra:
        ignored = subprocess.run(["git", "check-ignore", "--no-index", "--stdin"], cwd=ROOT, capture_output=True,
                                 text=True, input="\n".join(extra) + "\n").stdout.split("\n")
        stale = [f for f in extra if f not in set(ignored)]
        if stale:
            say(machine, f"deleting {len(stale)} file(s) deleted here: {', '.join(stale[:5])}")
            run(["ssh", ssh, f"cd {repo} && xargs -0 rm -f --"], machine, input=b"\0".join(f.encode() for f in stale))


def check_same_place(machine, config, built):
    """A build copied from another machine runs there only on the same processor, and finds its texts and
    icons only at the same path (a debug build looks in the sources it was built from)."""
    def where(cfg):
        repo = cfg.get("repo", "~/distanto-repo")
        return run(["ssh", cfg["ssh"], f"uname -m && mkdir -p {repo} && cd {repo} && pwd -P"], machine).stdout.split()
    here, there = where(config), where(built)
    if here != there:
        raise RuntimeError(f"{machine}: cannot use the build of {config['buildOn']}: processor and repository "
                           f"{' '.join(here)} there, {' '.join(there)} on the build machine")


# Built elsewhere ("buildOn"): Swift linked in (as the packages), in a build directory of its own.
STATIC_BUILD = "app/DistantoLinux/.build/static"


def build(machine, config, machines):
    say(machine, "building")
    if machine == "mac":
        steps = (
            "scripts/build-deps.sh && scripts/assemble-helper.sh && scripts/generate-project.sh >/dev/null && "
            "xcodebuild -project app/Distanto.xcodeproj -scheme Distanto -configuration Debug "
            '-destination "platform=macOS,arch=arm64" -derivedDataPath build/DerivedData -quiet build'
        )
        run(["bash", "-c", steps], machine, cwd=ROOT)
        return
    host = config.get("buildOn")
    if host:
        # No Swift there (Fedora): the debug app with Swift linked in and the client are built on
        # another Linux machine, as the .rpm is; the machine needs the libraries the packages require
        # (an installed Distanto brings them).
        if host not in machines or "ssh" not in machines[host]:
            raise RuntimeError(f"{machine}: buildOn {host!r} is not a Linux machine of the configuration")
        built = machines[host]
        check_same_place(machine, config, built)
        with build_locks.setdefault(host, threading.Lock()):
            sync(machine, built)
            hrepo = built.get("repo", "~/distanto-repo")
            run(["ssh", built["ssh"], f"cd {hrepo} && source ~/.profile >/dev/null 2>&1; scripts/build-deps.sh && "
                 "scripts/assemble-helper.sh && swift build --package-path app/DistantoLinux --static-swift-stdlib "
                 f"--scratch-path {STATIC_BUILD}"], machine)
            # The app where smoke-run.sh looks for it, the client as built there.
            pack = (f"cd {hrepo} && d=$(mktemp -d) && mkdir -p $d/app/DistantoLinux/.build/debug && "
                    f"cp {STATIC_BUILD}/debug/distanto $d/app/DistantoLinux/.build/debug/ && "
                    "tar -cf - build/helper -C $d app; s=$?; rm -rf $d; exit $s")
            tar = run(["ssh", built["ssh"], pack], machine, input=b"").stdout
        sync(machine, config)
        repo = config.get("repo", "~/distanto-repo")
        run(["ssh", config["ssh"], f"cd {repo} && rm -rf build/helper app/DistantoLinux/.build/debug && tar xf -"],
            machine, input=tar)
        return
    with build_locks.setdefault(machine, threading.Lock()):
        sync(machine, config)
        repo = config.get("repo", "~/distanto-repo")
        run(["ssh", config["ssh"], f"cd {repo} && source ~/.profile >/dev/null 2>&1; scripts/build-deps.sh && "
             "scripts/assemble-helper.sh && swift build --package-path app/DistantoLinux"], machine)


def connection(config):
    """The connection every machine tests: one of this Mac's connections by name, or written out in the
    configuration (keys as in profiles.json: name, computer, gateway, security, display…)."""
    wanted = config.get("connection")
    if not isinstance(wanted, dict):
        sys.exit('The configuration needs "connection": {"fromProfile": "<name>"} or the connection itself.')
    if "fromProfile" in wanted:
        try:
            profiles = json.loads(MAC_PROFILES.read_text()).get("profiles", [])
        except (OSError, ValueError) as error:
            sys.exit(f"Cannot read this Mac's connections ({MAC_PROFILES}): {error}")
        found = [p for p in profiles if p.get("name") == wanted["fromProfile"]]
        if not found:
            sys.exit(f"No connection named {wanted['fromProfile']!r} in Distanto on this Mac.")
        wanted = found[0]
    kept = {key: value for key, value in wanted.items() if key not in PER_MACHINE}
    if isinstance(kept.get("display"), dict):
        # This Mac's display (built-in / vendor-model-serial) means nothing on another machine.
        kept["display"] = {k: v for k, v in kept["display"].items() if k not in PER_MACHINE_DISPLAY}
    return kept


def prepare(machine, config, base, variants, run_dir, settle):
    machine_dir = run_dir / machine
    for index, variant in enumerate(variants, 1):
        directory = machine_dir / variant_name(index, variant)
        directory.mkdir(parents=True)
        # The machine's own changes (if any), then the variant's.
        overrides = {**config.get("overrides", {}), **settings(variant)}
        spec = {"connection": base, "storedPIN": not config.get("manualPIN", False),
                "settleSeconds": settle, "overrides": overrides}
        if "_display" in variant:
            spec["fullScreenDisplayIndex"] = variant["_display"]
        # NLA signs in to Windows with the card: the screenshot waits for the desktop.
        if overrides.get("security", base.get("security", "automatic")) in ("nla", "automatic"):
            spec["waitForSignInSeconds"] = SIGN_IN_SECONDS
        (directory / "spec.json").write_text(json.dumps(spec, indent=2, ensure_ascii=False))
        # What the script does once the desktop shows ("_actions", e.g. toggleFullScreen).
        (directory / "actions.txt").write_text("".join(f"{a}\n" for a in variant.get("_actions", [])))
        # The displays of the test's desktop (Linux; sizes, the first is the main one).
        (directory / "monitors.txt").write_text("".join(f"{m}\n" for m in variant.get("_monitors", [])))
        (directory / "variant.json").write_text(json.dumps(variant, ensure_ascii=False))
    return machine_dir


def run_machine(machine, config, machine_dir, stamp):
    manual = ["--manual-pin"] if config.get("manualPIN") else []
    if machine == "mac":
        result = subprocess.run(["scripts/smoke-run.sh", str(machine_dir), *manual], cwd=ROOT,
                                capture_output=True, text=True)
        for line in (result.stdout + result.stderr).splitlines():
            say(machine, line)
        return result.returncode
    ssh, repo = config["ssh"], config.get("repo", "~/distanto-repo")
    remote = f".cache/distanto-smoke/{stamp}"
    tar = subprocess.run(["tar", "-cf", "-", "-C", str(machine_dir), "."], capture_output=True, check=True,
                         env={**os.environ, "COPYFILE_DISABLE": "1"}).stdout
    # What an interrupted run may have left there goes first: nothing stays on the machine.
    run(["ssh", ssh, f"rm -rf .cache/distanto-smoke && mkdir -p {remote} && tar xf - -C {remote}"],
        machine, input=tar)
    if stopped.is_set():  # stopped while uploading: the mark in the tar may have come too late
        run(["ssh", ssh, f"touch {remote}/stop"], machine, check=False)
    result = subprocess.run(
        ["ssh", ssh, f"cd {repo} && source ~/.profile >/dev/null 2>&1; scripts/smoke-run.sh ~/{remote} "
         + " ".join(manual)], capture_output=True, text=True)
    for line in (result.stdout + result.stderr).splitlines():
        say(machine, line)
    back = subprocess.run(["ssh", ssh, f"tar -cf - -C {remote} ."], capture_output=True)
    subprocess.run(["ssh", ssh, "rm -rf .cache/distanto-smoke"], capture_output=True)
    if back.returncode == 0:
        subprocess.run(["tar", "xf", "-", "-C", str(machine_dir)], input=back.stdout, check=True)
    return result.returncode


def keep_last(count):
    """The results of the last `count` runs stay; older ones are deleted."""
    runs = sorted(p for p in RESULTS.glob("20*") if p.is_dir())
    for old in runs[:-count] if count > 0 else []:
        subprocess.run(["rm", "-rf", str(old)], check=False)


def stop_others(machines, config, stamp, run_dir):
    """Another machine's card refused the PIN: the others stop after their current connection. The
    mark goes in each machine's local directory too, which is uploaded when it starts, and `stopped`
    keeps a machine that has not started from starting."""
    stopped.set()
    for machine in machines:
        (run_dir / machine / "stop").touch()
        if machine != "mac":
            subprocess.run(["ssh", config[machine]["ssh"], f"touch .cache/distanto-smoke/{stamp}/stop"],
                           capture_output=True)


def png_size(path):
    try:
        with open(path, "rb") as file:
            header = file.read(24)
    except OSError:
        return None
    if len(header) == 24 and header[:8] == b"\x89PNG\r\n\x1a\n":
        return struct.unpack(">II", header[16:24])
    return None


def wanted_security(variant, directory):
    """The security the variant connects with on that machine: the spec has the machine's overrides too."""
    try:
        spec = json.loads((directory / "spec.json").read_text())
        return spec.get("overrides", {}).get("security", spec.get("connection", {}).get("security"))
    except (OSError, ValueError, AttributeError):
        return variant.get("security")


def checks(variant, result, directory):
    """What is wrong with the result: not what the variant expects, the negotiated security, a screenshot
    that is missing or empty."""
    notes = []
    expected = variant.get("_expect")
    if expected:
        texts = EXPECTATIONS.get(expected)
        if texts is None:
            return [f"unknown expectation {expected!r}"]
        if result.get("outcome") == "connected":
            return [f"connected, but expected {expected}"]
        if not any(text in (result.get("problem") or "") for text in texts):
            return [f"expected {expected}"]
        # Any PIN dialog (stored, or the user's with --manual-pin).
        if expected == "gatewayUnreachable" and (result.get("pinRequested") or (directory / "pin.txt").exists()):
            return ["the PIN was asked for although the gateway is not reachable"]
        return []
    wanted = wanted_security(variant, directory)
    got = result.get("negotiatedSecurity")
    if result.get("outcome") == "connected":
        if wanted in ("rdp", "tls", "nla") and got != wanted:
            notes.append(f"negotiated {got}, not {wanted}")
        security = result.get("negotiatedSecurity")
        if security == "nla" and result.get("signedIn") is not True:
            notes.append("did not sign in to Windows (NLA)")
        actions = directory / "actions-result.txt"
        done = actions.read_text().splitlines() if actions.exists() else []
        for action in variant.get("_actions", []):
            line = next((d for d in done if d.startswith(action + ":")), f"{action}: not done")
            if ": ok" not in line and MAC_ACTION_MISSING not in line:  # not on macOS yet: a warning
                notes.append(line)
        log, app = read(directory / "logs/last-session.log"), read(directory / "app.log")
        status = read(directory / "exit-status").strip()
        # After the client had to be killed the test's desktop may crash too: a warning (`warnings`).
        if status not in ("", "0") and "Client did not quit" not in app:
            notes.append(f"the app ended with status {status} after connecting (see app.log)")
        notes += [f"the client log says {text!r}" for text in BAD_LOG_TEXTS if text in log]
        if re.search(r"Client exited with signal (11|6|4|7|8)\b", app):
            notes.append("the client crashed")
        if "registered [smartcard] device" not in log:
            notes.append("the card was not redirected to the computer")
        notes += window_size_notes(log) + window_share_notes(variant, log, directory.parent.name)
        if "_display" in variant:
            if "opening on the chosen display" not in log:
                notes.append("the client did not take the chosen display")
            # Only the Linux test's own desktop lists the windows (windows.txt); on the Mac the log line decides.
            if (directory / "windows.txt").exists() and not re.search(
                    rf"monitor {variant['_display']}\b", client_window(directory)):
                notes.append(f"the desktop is not on display {variant['_display']}")
        if variant.get("display.mode") == "allDisplays" and (directory / "windows.txt").exists():
            # A full screen window on each display (with RDP security the server offers one display only).
            on = {m for w in client_windows(directory) for m in re.findall(r"monitor (\d+)", w)}
            if len(on) < len(variant.get("_monitors", [])):
                notes.append(f"the desktop is on {len(on)} of {len(variant['_monitors'])} displays")
        windows = directory / "windows.txt"
        if windows.exists() and "client window found: no" in windows.read_text():
            notes.append("the desktop window did not show in the test's own desktop")
        screenshot = directory / "screenshot.png"
        size = png_size(screenshot)
        # A locked Mac runs the session behind its lock screen: no picture of it (a warning instead).
        if (directory / "screen-locked").exists():
            pass
        elif not size and CAPTURE_DENIED in app:
            notes.append("no screenshot: the Mac's screen was locked (not always detected), or the app that runs the"
                         " test may not record the screen (System Settings → Privacy & Security)")
        elif not size:
            notes.append("no screenshot")
        elif screenshot.stat().st_size < 20_000:
            notes.append("screenshot almost empty")
    return notes


def window_size_notes(log):
    """A window connection: the window opened at the size Distanto asked for (FreeRDP 3.34 made it twice
    as large on a Retina display)."""
    if not ASKED_SIZE.search(log):
        return []
    found = WINDOW_SIZE.search(log)
    if not found:
        return ["the client did not log the size of its window"]
    w, h, asked_w, asked_h = (int(v) for v in found.groups()[:4])
    if abs(w - asked_w) > 2 or abs(h - asked_h) > 2:
        return [f"the window opened at {w}x{h} pixels, not at the {asked_w}x{asked_h} asked for"]
    return []


def window_share_notes(variant, log, machine):
    """On the Mac, a window of the size Distanto chose itself takes 80 % of the usable area of the display
    it opened on (Distanto measures the display with its own window and opens the window there). Linux
    takes 80 % of the smallest monitor instead."""
    found = WINDOW_SIZE.search(log)
    if machine != "mac" or not found or any(key.startswith("display.windowSize") for key in variant):
        return []
    w, h, _, _, usable_w, usable_h = (int(v) for v in found.groups())
    if not usable_w or not usable_h:
        return []
    share_w, share_h = 100 * w / usable_w, 100 * h / usable_h
    if abs(share_w - 80) > 2 or abs(share_h - 80) > 2:
        return [f"the window takes {share_w:.0f} % x {share_h:.0f} % of its display's usable area, not 80 %"]
    return []


def client_windows(directory):
    """The client's windows in the window list taken before the screenshot (one per display with all
    displays)."""
    text = read(directory / "windows.txt")
    last = text.split("before the screenshot:")[-1]
    # The client's title is "<connection> – Distanto"; the app's window is "Distanto".
    return [w for w in re.split(r" ;; |\n", last) if w.split(" | ")[0].strip().endswith("– Distanto")]


def client_window(directory):
    """The client's (first) window ("" if none)."""
    return next(iter(client_windows(directory)), "")


def warnings(variant, result, directory, before):
    """What does not fail the variant but is worth a look: errors in a working session, no first
    connection line, no sound channel, a client that did not quit by itself, slower than last time."""
    if result.get("outcome") != "connected":
        return []
    found = []
    log, app = read(directory / "logs/last-session.log"), read(directory / "app.log")
    mark = log.find(DISCONNECT_MARK)
    session = log if mark < 0 else log[:log.rfind("\n", 0, mark) + 1]  # up to the line with the mark
    errors = [line.split("] - ", 1)[-1] for line in session.splitlines() if "[ERROR]" in line]
    errors = [e for e in errors if not any(usual in e for usual in USUAL_ERRORS)]
    if errors:
        found.append(f"{len(errors)} error line(s) in the session, e.g. {errors[0][:120]}")
    # RDP security has no TLS certificate to trust on first use.
    if result.get("negotiatedSecurity") in ("tls", "nla") and "first connection to" not in log:
        found.append("no 'first connection' line (the computer's certificate on first use)")
    if not re.search(r"Loaded \S+ backend for rdpsnd", log):
        found.append("no sound channel")
    actions = read(directory / "actions-result.txt").splitlines()
    found += [line for line in actions if MAC_ACTION_MISSING in line]
    if (directory / "screen-locked").exists():
        found.append("the screen was locked: the screenshot does not show the session")
    if "Client did not quit" in app:
        quit_after = result.get("secondsToQuit")
        found.append("the client did not quit by itself after Disconnect (killed"
                     + (f"; {quit_after} s)" if quit_after is not None else ")"))
    status = read(directory / "exit-status").strip()
    if status not in ("", "0") and "Client did not quit" in app:
        found.append(f"then the app ended with status {status} (the test's desktop crashed?)")
    for key, label in (("secondsToDesktop", "desktop"), ("secondsToSignIn", "sign-in")):
        now, then = result.get(key), (before or {}).get(key)
        if now and then and now > then * 1.3 and now - then > 10:
            found.append(f"{label} after {now} s, last time {then} s")
    return found


def same_variant(directory, variant):
    try:
        return json.loads((directory / "variant.json").read_text()) == variant
    except (OSError, ValueError):
        return False


def earlier_result(current, machine, variant):
    """The last earlier result of the same variant on the machine that connected (for the times)."""
    for run in sorted((p for p in RESULTS.glob("20*") if p.is_dir() and p.name < current.name), reverse=True):
        for directory in (run / machine).glob("*"):
            if same_variant(directory, variant):
                try:
                    result = json.loads(read(directory / "result.json") or "{}")
                except ValueError:
                    continue  # a run interrupted while writing it
                if result.get("outcome") == "connected":
                    return result
    return None


def previous_run(current):
    runs = sorted(p for p in RESULTS.glob("20*") if p.is_dir() and p != current and (p / "report.html").exists())
    return runs[-1] if runs else None


def report(run_dir, machines, variants):
    previous = previous_run(run_dir)
    rows, summary = [], []
    for index, variant in enumerate(variants, 1):
        name = variant_name(index, variant)
        cells = []
        for machine in machines:
            directory = run_dir / machine / name
            result = {}
            if (directory / "result.json").exists():
                try:
                    result = json.loads((directory / "result.json").read_text())
                except ValueError:
                    result = {"problem": "result.json cannot be read"}
            notes = checks(variant, result, directory)
            if "sessionTakenOver" in (result.get("problem") or ""):
                notes.append("another connection took the session over (another machine of the test as the same user?)")
            cautions = warnings(variant, result, directory, earlier_result(run_dir, machine, variant))
            outcome = result.get("outcome", "notRun")
            ok = (outcome == "connected" or variant.get("_expect")) and not notes
            summary.append((machine, name, "OK" if ok else outcome, "; ".join(
                filter(None, [result.get("problem"), *notes, *(f"warning: {c}" for c in cautions)]))))
            details = [f"<b class={'ok' if ok else 'bad'}>{html.escape(outcome)}</b>"]
            if result.get("secondsToDesktop") is not None:
                details.append(f"{result['secondsToDesktop']} s, {html.escape(str(result.get('negotiatedSecurity')))}")
            if result.get("signedIn"):
                details.append(f"signed in to Windows at {result.get('secondsToSignIn')} s")
            actions = directory / "actions-result.txt"
            if actions.exists():
                details += [html.escape(line) for line in actions.read_text().splitlines()]
            details += [html.escape(n) for n in filter(None, [result.get("problem"), *notes])]
            details += [f"<span class=warn>{html.escape(c)}</span>" for c in cautions]
            if result.get("chosenDisplay"):
                details.append(f"display: {html.escape(result['chosenDisplay'])}")
            images = ""
            for label, base in (("now", run_dir), ("before", previous)):
                shot = base / machine / name / "screenshot.png" if base else None
                # Only the same variant: the names number the variants of each run.
                if label == "before" and shot and not same_variant(base / machine / name, variant):
                    continue
                if shot and shot.exists():
                    size = png_size(shot)
                    dimensions = f"{size[0]}×{size[1]}" if size else ""
                    images += (f"<figure><a href='{shot.as_uri()}'><img src='{shot.as_uri()}'></a>"
                               f"<figcaption>{label} {dimensions}</figcaption></figure>")
            for extra in sorted(directory.glob("screenshot-*.png")):
                images += (f"<figure><a href='{extra.as_uri()}'><img src='{extra.as_uri()}'></a>"
                           f"<figcaption>after action {extra.stem.split('-')[-1]}</figcaption></figure>")
            log = directory / "logs/last-session.log"
            if log.exists():
                details.append(f"<a href='{log.as_uri()}'>log</a>")
            cells.append(f"<td>{'<br>'.join(details)}<div class=shots>{images}</div></td>")
        rows.append(f"<tr><th>{html.escape(json.dumps(variant, ensure_ascii=False))}</th>{''.join(cells)}</tr>")
    page = f"""<!doctype html><meta charset=utf-8><title>Distanto smoke test {run_dir.name}</title>
<style>body{{font:14px system-ui;margin:16px}}table{{border-collapse:collapse}}td,th{{border:1px solid #8884;
padding:8px;vertical-align:top;text-align:left}}.ok{{color:#2a7d2a}}.bad{{color:#c0392b}}.shots{{display:flex;gap:8px}}
.warn{{color:#b8860b}}img{{width:260px;border:1px solid #8886}}figure{{margin:4px 0}}figcaption{{font-size:12px;color:#888}}</style>
<h1>Smoke test {html.escape(run_dir.name)}</h1>
<p>Compared with {html.escape(previous.name) if previous else "no earlier run"}.</p>
<table><tr><th>Variant</th>{''.join(f'<th>{m}</th>' for m in machines)}</tr>{''.join(rows)}</table>"""
    (run_dir / "report.html").write_text(page)
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--os", help="machines to test, e.g. mac,ubuntu (default: all in the configuration)")
    parser.add_argument("--matrix", default="quick", help="set of variants from the configuration (default quick)")
    parser.add_argument("--variant", action="append", help="one variant instead, e.g. security=nla,display.scale=150")
    parser.add_argument("--manual-pin", nargs="?", const="all", default="",
                        help="type the PIN in the dialog (all machines, or e.g. mac,ubuntu)")
    parser.add_argument("--no-build", action="store_true", help="use the debug builds as they are")
    parser.add_argument("--parallel", action="store_true",
                        help="connect from all machines at once (only when each has its own computer or account: the "
                             "same user on the same computer takes the session over)")
    parser.add_argument("--config", type=pathlib.Path, default=CONFIG)
    parser.add_argument("--settle", type=float, default=None, help="seconds the desktop draws before the screenshot")
    args = parser.parse_args()

    if not args.config.exists():
        sys.exit(f"No configuration: create {args.config}, for example:\n{EXAMPLE}")
    config = json.loads(args.config.read_text())
    machines = args.os.split(",") if args.os else list(config["machines"])
    unknown = [m for m in machines if m not in config["machines"]]
    if unknown:
        sys.exit(f"not in the configuration: {', '.join(unknown)}")
    matrices = config.get("matrices", {})
    if not args.variant and args.matrix not in matrices:
        sys.exit(f"No set of variants named {args.matrix!r}; the configuration has: {', '.join(matrices) or 'none'}.")
    variants = [parse_variant(v) for v in args.variant] if args.variant else matrices[args.matrix]
    manual = set(machines if args.manual_pin == "all" else filter(None, args.manual_pin.split(",")))
    for machine in machines:
        config["machines"][machine]["manualPIN"] = machine in manual
    if "mac" in machines and subprocess.run(["pgrep", "-x", "Distanto"], capture_output=True).returncode == 0:
        sys.exit("Quit Distanto on this Mac first (the test runs a copy with the same identity).")
    linux_manual = [m for m in manual if m != "mac"]
    if linux_manual:
        print(f"--manual-pin on {', '.join(linux_manual)}: the test runs on the visible desktop there.")
    settle = args.settle if args.settle is not None else config.get("settleSeconds", 3)
    base = connection(config)

    stamp = datetime.datetime.now().strftime("%Y-%m-%d-%H%M%S")
    run_dir = RESULTS / stamp
    dirs = {m: prepare(m, config["machines"][m], base, variants, run_dir, settle) for m in machines}
    statuses = {}

    def build_only(machine):
        try:
            build(machine, config["machines"][machine], config["machines"])
            return True
        except Exception as error:  # one machine's failure must not lose the others' results
            say(machine, f"build failed: {error}")
            return False

    def one(machine):
        try:
            if stopped.is_set():
                say(machine, "not started: another machine's card refused its PIN")
                status = 2
            else:
                say(machine, f"running {len(variants)} variant(s)")
                status = run_machine(machine, config["machines"][machine], dirs[machine], stamp)
        except Exception as error:  # one machine's failure must not lose the others' results
            say(machine, f"stopped: {error}")
            status = 2
        statuses[machine] = status
        if status in (3, 4):
            stop_others([m for m in machines if m != machine], config["machines"], stamp, run_dir)
        return status

    # All builds first, at once (they connect nowhere): a machine built on another one ("buildOn")
    # rebuilds that one's client, which must not happen while it connects.
    if not args.no_build:
        with concurrent.futures.ThreadPoolExecutor(len(machines)) as pool:
            built = dict(zip(machines, pool.map(build_only, machines)))
    else:
        built = dict.fromkeys(machines, True)
    for machine in machines:
        if not built[machine]:
            statuses[machine] = 2
    ready = [m for m in machines if built[m]]
    if args.parallel and ready:
        with concurrent.futures.ThreadPoolExecutor(len(ready)) as pool:
            list(pool.map(one, ready))
    else:
        # One machine after another: connections of the same user to the same computer at once would take
        # each other's session over.
        for machine in ready:
            one(machine)

    summary = report(run_dir, machines, variants)
    keep_last(int(config.get("keepRuns", KEEP_RUNS)))
    print()
    for machine, name, outcome, problem in summary:
        print(f"{machine:8} {name:40} {outcome:12} {problem}")
    print(f"\nReport: {run_dir / 'report.html'}")
    if 3 in statuses.values():
        print("A card refused a PIN (stored: deleted – check it and store it again; typed by hand: see the result).")
        sys.exit(3)
    if 4 in statuses.values():
        print("A stored PIN was sent but the gateway did not accept it: the run stopped. Deleted (store it again)"
              " unless the gateway accepted it earlier in the run (see the result: storedPINDeleted / storedPINKept).")
        sys.exit(4)
    sys.exit(0 if all(o == "OK" for _, _, o, _ in summary) else 1)


if __name__ == "__main__":
    main()
