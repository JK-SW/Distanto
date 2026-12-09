#!/usr/bin/env bash
# Smoke test of real connections – with the card, through the gateway – on this Mac and the Linux
# machines at once, to catch regressions after a change (a new FreeRDP, a patch):
#   scripts/smoke-test.sh [--os mac,ubuntu,fedora] [--matrix quick|full|NAME] [--variant KEY=VALUE,…]
#                         [--manual-pin [MACHINES]] [--no-build] [--parallel] [--settle SECONDS]
# The machines connect one after another (--parallel: at once – only when each has its own computer or
# account, else they take each other's session over); they build at once.
# Each machine builds the debug app from this working tree (Linux: copied over SSH; a machine without
# Swift, e.g. Fedora, with "buildOn": "ubuntu": built there with Swift linked in, as the .rpm, and copied
# over – it needs the libraries an installed Distanto brings, and its "repo" at the same path as the
# build machine's: a debug build finds its texts and icons in the sources it was built from), connects with the
# same connection changed as each variant says (security, full screen, scale…; any key of a
# connection, dotted: display.scale=150; "_expect": "refused" in a variant: the computer is to refuse
# that security; "_actions": ["toggleFullScreen"]: the window manager switches window/full screen, then
# another screenshot; "connectionBar": the connection bar with a virtual pointer – shows, hides, its
# buttons (scripts/smoke-headless.sh) – Linux only for now; "_monitors": ["1920x1080", "1280x1024"]: the displays of the
# test's desktop (Linux); "_display": 1: full screen on that display, as chosen in the settings;
# "_expect": "gatewayUnreachable": the gateway does not answer, and no PIN may be asked for), takes a
# screenshot of the remote desktop – with
# NLA once Windows signed in – disconnects. The
# report (results/<time>/report.html) puts the results and screenshots next to the last run's, with
# warnings that do not fail a variant (errors in the client log of a working session, no sound channel,
# a client killed after Disconnect, slower than the last time); the
# last 20 runs are kept ("keepRuns").
#
# Everything is on this Mac, in the folder distanto-smoke next to the repository (never in it: it
# names the user's machines and computers; DISTANTO_SMOKE_HOME moves it): the results, and
# smoke.json with the machines, the connection – one of this Mac's
# Distanto connections by name, or written out; each machine finds its own card module and uses its
# own test token's certificate – and the sets of variants. The script prints an example when it is
# missing. The test runs in an empty data directory with preferences of its own: the user's
# connections, remembered security and logs stay as they are. Nothing of a run stays on the machines
# (its directory, data and preferences are deleted; only the build in the repository copy stays).
#
# The PIN: by default the PIN dialog answers with the PIN stored for the machine's test token
# (`SmokePIN`: once per connection, only for that token's certificate, never when the card reports a
# wrong PIN since the last correct one); --manual-pin shows the dialog. Store a test token's PIN
# yourself (it is read, never asked for here). A run without a stored PIN reports the certificate's
# SHA-1 to store it for ("no PIN is stored for this certificate (certificate …)"):
#   macOS:  security add-generic-password -s distanto-smoke-pin -a <sha1, lowercase>
#           -w   (asks for the PIN; do not type it on the command line)
#   Linux:  secret-tool store --label="Distanto smoke test" service distanto-smoke-pin card <sha1>
#           or the file ~/.config/distanto-smoke/pin-<sha1> readable by you only (chmod 600)
# A card that refuses the stored PIN gets it deleted, and every machine stops.
set -euo pipefail
exec python3 -I "$(dirname "$0")/smoke-test.py" "$@"
