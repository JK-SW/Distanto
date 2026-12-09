#!/usr/bin/env bash
# Tests of the release and maintenance scripts (part of scripts/test.sh):
#  - check-dependency-updates.sh with a fake `gh` and made-up upstream releases;
#  - report-dependency-updates.sh with a fake `gh` and made-up issues (one issue for all updates);
#  - smoke-test.py's variants and report checks (without any machine);
#  - make-appcast.sh with a throwaway signing key (never the real one) and made-up published feeds,
#    on a PATH with only the system tools, as in the release workflow's publish job.
source "$(dirname "$0")/common.sh"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/distanto-release-tests.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
FAILED=0
fail() { printf '\033[1;31mFAIL: %s\033[0m\n' "$*" >&2; FAILED=1; }

# --- check-dependency-updates.sh ---------------------------------------------------------------

mkdir -p "$TMP/bin" "$TMP/api" "$TMP/no-workflows" "$TMP/workflows"
: >"$TMP/no-package.swift"
# A `gh api [--paginate] PATH --jq EXPR` that answers from $TMP/api/<PATH with / as _>.json.
cat >"$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1" == api ]] || exit 64
shift
path="" expr="."
while (($#)); do
  case "$1" in
    --paginate) ;;
    --jq) expr="$2"; shift ;;
    *) path="$1" ;;
  esac
  shift
done
jq -r "$expr" "$FAKE_API/${path//\//_}.json"
EOF
chmod +x "$TMP/bin/gh"

release() { printf '{"tag_name":"%s","draft":%s,"prerelease":%s}' "$1" "${2:-false}" "${3:-false}"; }
releases() { # FILE TAG… (a TAG ending with ! is a prerelease)
  local file="$1" tag sep=""
  shift
  {
    printf '['
    for tag; do
      if [[ "$tag" == *! ]]; then printf '%s%s' "$sep" "$(release "${tag%!}" false true)"
      else printf '%s%s' "$sep" "$(release "$tag")"; fi
      sep=,
    done
    printf ']'
  } >"$TMP/api/$file.json"
}
{
  printf '['
  release openssl-4.1.0; printf ,; release openssl-4.1.1; printf ,; release openssl-4.2.0; printf ,
  release openssl-3.5.9; printf ,; release openssl-4.3.0 false true; printf ,; release openssl-9.9.9 true
  printf ']'
} >"$TMP/api/repos_openssl_openssl_releases.json"
releases repos_DaveGamble_cJSON_releases v1.7.19
printf '[{"ref":"refs/tags/VER-2-14-3"},{"ref":"refs/tags/VER-2-15-0"},{"ref":"refs/tags/VER-2-BETA4"}]' \
  >"$TMP/api/repos_freetype_freetype_git_matching-refs_tags_VER-.json"
printf '[{"ref":"refs/tags/krb5-1.22-final"},{"ref":"refs/tags/krb5-1.22.3-final"},{"ref":"refs/tags/krb5-1.22.4-final"},{"ref":"refs/tags/krb5-1.23-beta1"},{"ref":"refs/tags/krb5-1.23-final"},{"ref":"refs/tags/krb5-1.23.1-final"},{"ref":"refs/tags/krb5-1.24-final"}]' \
  >"$TMP/api/repos_krb5_krb5_git_matching-refs_tags_krb5-.json"
releases repos_libsdl-org_SDL_releases release-3.2.30 release-3.4.18 release-3.4.20
releases repos_FreeRDP_FreeRDP_releases 3.9.0 3.33.1 3.10.0
releases repos_apple_swift-crypto_releases 5.1.1 5.1.2 5.2.0 6.0.0!
releases repos_apple_swift-asn1_releases 1.7.4
releases repos_swiftlang_swift_releases swift-6.4.3-RELEASE swift-6.5-RELEASE swift-6.6-DEVELOPMENT-SNAPSHOT-2027-01-01-a! \
  swift-6.4.3-RELEASE-beta
releases repos_swiftlang_swiftly_releases 1.2.0
releases repos_actions_checkout_releases v7.0.1 v7.1.0 v8.0.0-beta
releases repos_actions_cache_releases v6.1.0
cat >"$TMP/deps.lock" <<'EOF'
# test
openssl   4.1.0   0  https://example.com/{v}
krb5      1.22.3  0  https://example.com/{v}
cjson     1.7.19  0  https://example.com/{v}
freetype  2.15.0  0  https://example.com/{v}
sdl3      3.4.18  0  https://example.com/{v}
freerdp   3.33.0  0  https://example.com/{v}
EOF
cat >"$TMP/Package.swift" <<'EOF'
let dependencies: [Package.Dependency] = [
    .package(url: "https://github.com/apple/swift-crypto.git", exact: "5.1.1"),
    .package(url: "https://github.com/apple/swift-asn1.git", exact: "1.7.4"),
    .package(path: "../DistantoKit"),
]
EOF
sha="0123456789abcdef0123456789abcdef01234567"
cat >"$TMP/workflows/a.yml" <<EOF
jobs:
  linux:
    uses: ./.github/workflows/b.yml
  test:
    steps:
      - uses: actions/checkout@$sha # v7.0.1
      - name: Cache
        uses: actions/cache/restore@$sha # v6.1.0
      - name: Install Swift
        env:
          SWIFT_VERSION: "6.4.3" # the one tested
          SWIFTLY_VERSION: 1.2.0
EOF
cat >"$TMP/workflows/b.yml" <<EOF
permissions:
  statuses: write
jobs:
  test:
    steps:
      - uses: actions/checkout@$sha # v7.0.1
EOF

check() { # DEPS-LOCK [PACKAGE-SWIFT WORKFLOWS] -> output of check-dependency-updates.sh
  PATH="$TMP/bin:$PATH" FAKE_API="$TMP/api" DEPS_LOCK="$1" PACKAGE_SWIFT="${2:-$TMP/no-package.swift}" \
    WORKFLOWS="${3:-$TMP/no-workflows}" "$ROOT/scripts/check-dependency-updates.sh"
}
expected="openssl 4.1.0 4.1.1 https://github.com/openssl/openssl/releases/tag/openssl-4.1.1 scripts/deps.lock
openssl 4.1.0 4.2.0 https://github.com/openssl/openssl/releases/tag/openssl-4.2.0 scripts/deps.lock
krb5 1.22.3 1.22.4 https://web.mit.edu/kerberos/krb5-1.22/ scripts/deps.lock
krb5 1.22.3 1.24 https://web.mit.edu/kerberos/krb5-1.24/ scripts/deps.lock
sdl3 3.4.18 3.4.20 https://github.com/libsdl-org/SDL/releases/tag/release-3.4.20 scripts/deps.lock
freerdp 3.33.0 3.33.1 https://github.com/FreeRDP/FreeRDP/releases/tag/3.33.1 scripts/deps.lock
swift-crypto 5.1.1 5.1.2 https://github.com/apple/swift-crypto/releases/tag/5.1.2 app/DistantoKit/Package.swift
swift-crypto 5.1.1 5.2.0 https://github.com/apple/swift-crypto/releases/tag/5.2.0 app/DistantoKit/Package.swift
swift 6.4.3 6.5 https://github.com/swiftlang/swift/releases/tag/swift-6.5-RELEASE .github/workflows/a.yml
actions/checkout 7.0.1 7.1.0 https://github.com/actions/checkout/releases/tag/v7.1.0 .github/workflows"
log "check-dependency-updates.sh"
got="$(check "$TMP/deps.lock" "$TMP/Package.swift" "$TMP/workflows")" || fail "check-dependency-updates.sh failed"
[[ "$got" == "$expected" ]] || fail "check-dependency-updates.sh printed:
$got
expected:
$expected"

# A line MIT Kerberos named X.Y: its fixes X.Y.Z are reported, not only the newest line.
printf '%s\n' "krb5      1.23  0  https://example.com/{v}" >"$TMP/krb5-line.lock"
got="$(check "$TMP/krb5-line.lock")" || fail "check-dependency-updates.sh failed for krb5 1.23"
expected="krb5 1.23 1.23.1 https://web.mit.edu/kerberos/krb5-1.23/ scripts/deps.lock
krb5 1.23 1.24 https://web.mit.edu/kerberos/krb5-1.24/ scripts/deps.lock"
[[ "$got" == "$expected" ]] || fail "check-dependency-updates.sh printed for krb5 1.23:
$got
expected:
$expected"

# Whatever cannot be checked stops the check (it would look current otherwise).
printf 'unknown 1.0.0 0 https://example.com/{v}\n' >"$TMP/unknown.lock"
check "$TMP/unknown.lock" >/dev/null 2>&1 && fail "check-dependency-updates.sh accepted an unknown dependency"
printf '    .package(url: "https://github.com/apple/swift-crypto.git", from: "5.1.1"),\n' >"$TMP/from.swift"
check /dev/null "$TMP/from.swift" >/dev/null 2>&1 &&
  fail "check-dependency-updates.sh accepted a Swift package without an exact version"
mkdir -p "$TMP/workflows-tag"
printf 'jobs:\n  a:\n    steps:\n      - uses: actions/checkout@v7\n' >"$TMP/workflows-tag/a.yml"
check /dev/null "" "$TMP/workflows-tag" >/dev/null 2>&1 &&
  fail "check-dependency-updates.sh accepted an action pinned to a tag"
mkdir -p "$TMP/workflows-swift"
printf 'env:\n  SWIFT_VERSION: latest\n' >"$TMP/workflows-swift/a.yml"
check /dev/null "" "$TMP/workflows-swift" >/dev/null 2>&1 &&
  fail "check-dependency-updates.sh accepted a Swift toolchain that is not a version"

# --- report-dependency-updates.sh --------------------------------------------------------------

mkdir -p "$TMP/bin-issues"
# A `gh issue list|create|edit|comment|close` on the issues in $FAKE_ISSUES; changes are logged to
# $FAKE_LOG with the versions an issue lists.
cat >"$TMP/bin-issues/gh" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1" == issue ]] || exit 64
listed() { sed -n 's/^<!-- update \(.*\) -->$/\1/p' <<<"$1" | paste -sd, -; }
set_issue() { # NUMBER JQ-UPDATE [ARG VALUE]
  jq --argjson number "$1" ${3:+--arg "$3" "$4"} "map(if .number == \$number then $2 else . end)" \
    "$FAKE_ISSUES" >"$FAKE_ISSUES.new" && mv "$FAKE_ISSUES.new" "$FAKE_ISSUES"
}
case "$2" in
  list) cat "$FAKE_ISSUES" ;;
  create)
    [[ "$3" == --title && "$5" == --body ]] || exit 64
    number="$(jq 'map(.number) | max + 1' "$FAKE_ISSUES")"
    jq --arg title "$4" --arg body "$6" --argjson number "$number" \
      '. + [{number: $number, title: $title, state: "OPEN", body: $body}]' \
      "$FAKE_ISSUES" >"$FAKE_ISSUES.new" && mv "$FAKE_ISSUES.new" "$FAKE_ISSUES"
    echo "created #$number $4: $(listed "$6")" >>"$FAKE_LOG"
    echo "https://github.com/example/repo/issues/$number" ;;
  edit)
    [[ "$4" == --body ]] || exit 64
    set_issue "$3" '.body = $body' body "$5"
    list="$(listed "$5")"
    echo "edited #$3${list:+: $list}" >>"$FAKE_LOG" ;;
  comment)
    [[ "$4" == --body ]] || exit 64
    echo "commented #$3: $5" >>"$FAKE_LOG" ;;
  close)
    [[ "$4" == --comment ]] || exit 64
    set_issue "$3" '.state = "CLOSED"'
    echo "closed #$3: $5" >>"$FAKE_LOG" ;;
  *) exit 64 ;;
esac
GH
chmod +x "$TMP/bin-issues/gh"
cat >"$TMP/issues.json" <<'JSON'
[
  {"number": 1, "title": "Dependency update: sdl3 3.4.20", "state": "OPEN", "body": ""},
  {"number": 2, "title": "Dependency update: openssl 4.2.0", "state": "CLOSED", "body": ""},
  {"number": 3, "title": "Dependency update: freerdp 3.33.1", "state": "OPEN", "body": ""}
]
JSON
report() { # UPDATES… (one per argument) -> what changed, in $TMP/issues.log
  printf '%s\n' "$@" | sed '/^$/d' >"$TMP/updates.txt"
  : >"$TMP/issues.log"
  PATH="$TMP/bin-issues:$PATH" FAKE_ISSUES="$TMP/issues.json" FAKE_LOG="$TMP/issues.log" \
    "$ROOT/scripts/report-dependency-updates.sh" "$TMP/updates.txt" >/dev/null \
    || fail "report-dependency-updates.sh failed"
}
expect_report() { # DESCRIPTION EXPECTED-LOG
  local got
  got="$(cat "$TMP/issues.log")"
  [[ "$got" == "$2" ]] || fail "report-dependency-updates.sh ($1) did:
$got
expected:
$2"
}
sdl="sdl3 3.4.18 3.4.22 https://example.com/sdl3 scripts/deps.lock"
openssl="openssl 4.1.0 4.1.2 https://example.com/openssl scripts/deps.lock"
freerdp="freerdp 3.33.0 3.34.2 https://example.com/freerdp scripts/deps.lock"
log "report-dependency-updates.sh"
# One issue for all updates replaces the former issues, one per version.
report "$sdl" "$openssl"
expect_report "first run" "created #4 Dependency updates: sdl3 3.4.22,openssl 4.1.2
closed #1: Replaced by one issue for all dependency updates: #4.
closed #3: Replaced by one issue for all dependency updates: #4."
grep -qF '| openssl | 4.1.0 | 4.1.2 (fix of 4.1) | `scripts/deps.lock` | [notes](https://example.com/openssl) |' \
  <<<"$(jq -r '.[] | select(.number == 4) | .body' "$TMP/issues.json")" || fail "the issue has no table row for openssl"
report "$sdl" "$openssl"
expect_report "the same updates" ""
# A newly released version is commented on (an edit notifies nobody); an update done is just left out.
report "$sdl" "$freerdp"
expect_report "a new version" "edited #4: sdl3 3.4.22,freerdp 3.34.2
commented #4: Newly released: freerdp 3.34.2."
report "$freerdp"
expect_report "an update done" "edited #4: freerdp 3.34.2"
# Closed by hand: the versions listed are skipped, a newer release opens a new issue.
jq 'map(if .number == 4 then .state = "CLOSED" else . end)' "$TMP/issues.json" >"$TMP/issues.new" &&
  mv "$TMP/issues.new" "$TMP/issues.json"
report "$freerdp"
expect_report "skipped versions" ""
report "${freerdp/3.34.2/3.34.3}" "$openssl"
expect_report "a newer release after closing" "created #5 Dependency updates: freerdp 3.34.3,openssl 4.1.2"
# Everything current: the issue closes itself, without its list, so it skips nothing (a pin put
# back reports the version again).
report
expect_report "nothing waits" "edited #5
closed #5: No update waits now."
report
expect_report "nothing waits again" ""
report "${freerdp/3.34.2/3.34.3}"
expect_report "a pin put back" "created #6 Dependency updates: freerdp 3.34.3"
# Ticked boxes and notes stay while the list is the same.
jq 'map(if .number == 6 then .body |= (sub("- \\[ \\]"; "- [x]") + "\nA note.") else . end)' "$TMP/issues.json" \
  >"$TMP/issues.new" && mv "$TMP/issues.new" "$TMP/issues.json"
report "${freerdp/3.34.2/3.34.3}"
expect_report "ticked boxes" ""
# An action pinned at two versions is one update.
report "actions/checkout 7.0.0 7.1.0 https://example.com/checkout .github/workflows" \
  "actions/checkout 7.0.1 7.1.0 https://example.com/checkout .github/workflows"
expect_report "an action at two versions" "edited #6: actions/checkout 7.1.0
commented #6: Newly released: actions/checkout 7.1.0."
# Another issue open (reopened by hand): the oldest stays, the other closes without its list.
jq 'map(if .number == 5 then .state = "OPEN" else . end)' "$TMP/issues.json" >"$TMP/issues.new" &&
  mv "$TMP/issues.new" "$TMP/issues.json"
report "$sdl"
expect_report "two issues open" "edited #6
closed #6: Replaced by #5.
edited #5: sdl3 3.4.22
commented #5: Newly released: sdl3 3.4.22."

# --- smoke-test.py -----------------------------------------------------------------------------

log "smoke-test.py"
# The variants from the command line, their directory names and the report's checks (no machine).
python3 -I -B - "$ROOT/scripts/smoke-test.py" "$TMP/smoke" <<'PY' || fail "smoke-test.py checks failed"
import importlib.util, json, pathlib, struct, sys
spec = importlib.util.spec_from_file_location("smoke", sys.argv[1])
smoke = importlib.util.module_from_spec(spec)
spec.loader.exec_module(smoke)
assert smoke.parse_variant("security=nla,display.scale=150,redirection.clipboard=false,display.windowSize=null") == {
    "security": "nla", "display.scale": 150, "redirection.clipboard": False, "display.windowSize": None}
assert smoke.variant_name(3, {"security": "nla", "display.mode": "fullScreen"}) == "03-security-nla_mode-fullScreen"
assert smoke.variant_name(1, {}) == "01-as-saved"
# The connection goes to every machine without what differs per machine.
connection = smoke.connection({"connection": {"name": "Office", "computer": "pc01.example.com", "id": "x",
                                              "certificateSHA1": "ab", "pkcs11Module": "/lib/m.so"}})
assert connection == {"name": "Office", "computer": "pc01.example.com"}, connection
connection = smoke.connection({"connection": {"name": "Office", "display": {
    "mode": "fullScreen", "fullScreenDisplay": {"key": "built-in", "name": "Built-in Retina Display"}}}})
assert connection == {"name": "Office", "display": {"mode": "fullScreen"}}, connection
smoke.RESULTS = pathlib.Path(sys.argv[2])
run = smoke.RESULTS / "2026-01-01-000000"
variants = [{"security": "rdp"}, {"security": "nla"}, {"security": "tls"}]
png = b"\x89PNG\r\n\x1a\n" + struct.pack(">I", 13) + b"IHDR" + struct.pack(">II", 1920, 1080)
results = [({"outcome": "connected", "negotiatedSecurity": "rdp"}, png + bytes(30000)),
           ({"outcome": "connected", "negotiatedSecurity": "rdp"}, png + bytes(30000)),
           ({"outcome": "connected", "negotiatedSecurity": "tls"}, png)]
for index, (variant, (result, shot)) in enumerate(zip(variants, results), 1):
    directory = run / "mac" / smoke.variant_name(index, variant)
    directory.mkdir(parents=True)
    (directory / "result.json").write_text(json.dumps(result))
    (directory / "variant.json").write_text(json.dumps(variant))
    (directory / "logs").mkdir()
    (directory / "logs/last-session.log").write_text(
        "[INFO] - [tls_verify_certificate]: first connection to pc trusting its certificate\n"
        "[INFO] - [rdpsnd_load_device_plugin]: [static] Loaded fake backend for rdpsnd\n"
        "[INFO] - [device_announce]: registered [smartcard] device #1\n"
        "[ERROR][com.freerdp.utils.signal] - [fsig_term_handler]: Caught signal 'Terminated' [15]\n"
        "[ERROR][com.freerdp.channels.rdpdr.client] - [rdpdr_send]: failed\n")
    (directory / "screenshot.png").write_bytes(shot)
# A variant expecting the computer to refuse: OK when it does, wrong when it connects.
refused = {"security": "nla", "_expect": "refused"}
assert smoke.settings(refused) == {"security": "nla"}
assert smoke.checks(refused, {"outcome": "failed", "problem": "failed(SessionFailure.securityRefused)"}, run) == []
assert smoke.checks(refused, {"outcome": "connected"}, run) == ["connected, but expected refused"]
assert smoke.checks(refused, {"outcome": "failed", "problem": "wrongPIN"}, run) == ["expected refused"]
# NLA must sign in to Windows; an action must have been done.
assert smoke.checks({"security": "nla"}, {"outcome": "connected", "negotiatedSecurity": "nla"}, run / "none")[0] \
    == "did not sign in to Windows (NLA)"
toggle = {"security": "rdp", "_actions": ["toggleFullScreen"]}
assert "toggleFullScreen: not done" in smoke.checks(toggle, {"outcome": "connected", "negotiatedSecurity": "rdp"},
                                                    run / "none")
# The machine's own overrides count (the spec has them): tls wanted there, rdp negotiated.
(run / "mac" / smoke.variant_name(1, variants[0]) / "spec.json").write_text(
    json.dumps({"connection": {"security": "automatic"}, "overrides": {"security": "tls"}}))
assert "negotiated rdp, not tls" in smoke.checks({}, {"outcome": "connected", "negotiatedSecurity": "rdp"},
                                                 run / "mac" / smoke.variant_name(1, variants[0]))
(run / "mac" / smoke.variant_name(1, variants[0]) / "spec.json").unlink()
summary = smoke.report(run, ["mac"], variants)
assert [s[2] for s in summary] == ["OK", "connected", "connected"], summary
assert "warning" not in summary[0][3], summary[0]  # errors after Disconnect do not count
first = run / "mac" / smoke.variant_name(1, variants[0])
connected = {"outcome": "connected", "negotiatedSecurity": "rdp", "secondsToDesktop": 90}
# Warnings: an error in the working session, a client killed after Disconnect, slower than before.
log = first / "logs/last-session.log"
log.write_text("[ERROR][x] - [y]: broken pipe\n" + log.read_text())
(first / "app.log").write_text("distanto[session] error: Client did not quit, killing it\n")
found = smoke.warnings(variants[0], connected, first, {"secondsToDesktop": 60})
assert any("1 error line" in w for w in found) and any("did not quit" in w for w in found), found
assert any("desktop after 90 s, last time 60 s" in w for w in found), found
assert smoke.warnings(variants[0], {"outcome": "failed"}, first, None) == []
# macOS: its signal line, Kerberos noise, actions not done there yet, no screenshot without permission.
log.write_text("[ERROR][k] - [GetProcAddress]: GetProcAddress: could not find procedure krb5_get_etype_info: x\n"
               "[ERROR][s] - [fsig_term_handler]: Caught signal 'Terminated: 15' [15]\n[ERROR][c] - [x]: closed\n")
(first / "app.log").write_text("could not create image from window\n")
(first / "actions-result.txt").write_text("toggleFullScreen: not done on macOS yet\n")
mac = {"security": "rdp", "_actions": ["toggleFullScreen"]}
found = smoke.warnings(mac, connected, first, None)
assert not any("error line" in w for w in found) and "toggleFullScreen: not done on macOS yet" in found, found
saved = (first / "screenshot.png").read_bytes()
(first / "screenshot.png").unlink()
notes = smoke.checks(mac, connected, first)
assert not any("toggleFullScreen" in n for n in notes) and any("screen was locked" in n for n in notes), notes
(first / "screenshot.png").write_bytes(saved)
(first / "actions-result.txt").unlink()
# Failures from the log: a certificate read wrongly, no card in the session.
log.write_text("REMOTE HOST IDENTIFICATION HAS CHANGED\n")
notes = smoke.checks(variants[0], connected, first)
assert "the client log says 'HAS CHANGED'" in notes and "the card was not redirected to the computer" in notes, notes
# The gateway does not answer: expected, but never with the PIN asked for.
unreachable = {"gateway": "unreachable.example.com", "_expect": "gatewayUnreachable"}
failed = {"outcome": "failed", "problem": "failed(SessionFailure.gatewayUnreachable)"}
assert smoke.checks(unreachable, failed, run / "none") == []
assert smoke.checks(unreachable, {**failed, "pinRequested": True}, run / "none") \
    == ["the PIN was asked for although the gateway is not reachable"]
(first / "pin.txt").write_text("answered once with the stored PIN\n")
assert smoke.checks(unreachable, failed, first) == ["the PIN was asked for although the gateway is not reachable"]
# The chosen display: the client says so and its window is there.
(first / "windows.txt").write_text("client window found: yes; before the screenshot: (true, 'Distanto | 1 | - | - | 920x620"
                                   " | monitor 0 ;; Smoke test – Distanto | 2 | fullscreen | - | 1280x1024 | monitor 1')")
assert "monitor 1" in smoke.client_window(first) and "920x620" not in smoke.client_window(first)
log.write_text("registered [smartcard] device\nfull screen on the chosen display 1\n")
assert not [n for n in smoke.checks({"_display": 1}, connected, first) if "display" in n]
assert "the desktop is not on display 0" in smoke.checks({"_display": 0}, connected, first)
(first / "windows.txt").write_text("before the screenshot: (true, 'S – Distanto | 2 | fullscreen | - | 1280x1024"
                                   " | monitor 10')")
assert "the desktop is not on display 1" in smoke.checks({"_display": 1}, connected, first)  # not monitor 10
(first / "windows.txt").unlink()  # the Mac lists no windows: the log line decides
assert not [n for n in smoke.checks({"_display": 1}, connected, first) if "display" in n]
(first / "windows.txt").write_text("before the screenshot: (true, 'S – Distanto | 2 | fullscreen | - | 1280x1024"
                                   " | monitor 1')")
# All displays: a window on each.
spanning = {"display.mode": "allDisplays", "_monitors": ["1920x1080", "1280x1024"]}
assert "the desktop is on 1 of 2 displays" in smoke.checks(spanning, connected, first)
(first / "windows.txt").write_text("before the screenshot: (true, 'S – Distanto | 2 | fullscreen | - | 1920x1080 | monitor 0"
                                   " ;; S – Distanto | 2 | fullscreen | - | 1280x1024 | monitor 1')")
assert not [n for n in smoke.checks(spanning, connected, first) if "displays" in n]
assert "negotiated rdp, not nla" in summary[1][3] and "almost empty" in summary[2][3], summary
assert (run / "report.html").exists()
# A damaged result (a run interrupted while writing it) does not end the report.
(first / "result.json").write_text("{")
assert smoke.earlier_result(smoke.RESULTS / "2027-01-01-000000", "mac", variants[0]) is None
assert smoke.report(run, ["mac"], variants)[0][2] != "OK"
# A screenshot cut short after its signature is no screenshot (and no crash).
(run / "short.png").write_bytes(b"\x89PNG\r\n\x1a\n")
assert smoke.png_size(run / "short.png") is None
assert smoke.same_variant(run / "mac" / smoke.variant_name(1, variants[0]), variants[0])
assert not smoke.same_variant(run / "mac" / smoke.variant_name(1, variants[0]), variants[1])
# Only the last runs stay.
for name in ("2025-01-01-000000", "2025-06-01-000000"):
    (smoke.RESULTS / name).mkdir()
smoke.keep_last(2)
assert sorted(p.name for p in smoke.RESULTS.iterdir()) == ["2025-06-01-000000", "2026-01-01-000000"]
PY

# --- make-appcast.sh ---------------------------------------------------------------------------

SIGN="$PREFIX/sparkle/bin/sign_update"
if [[ ! -x "$SIGN" || ! -x "$PREFIX/bin/openssl" ]]; then
  log "make-appcast.sh: skipped (run scripts/build-deps.sh for Sparkle and OpenSSL)"
else
  log "make-appcast.sh"
  public_key() { # base64 Ed25519 private key (Sparkle's key file) -> base64 public key
    { printf '302e020100300506032b657004220420' | xxd -r -p; base64 -d <"$1"; } \
      | "$PREFIX/bin/openssl" pkey -inform DER -pubout -outform DER | tail -c 32 | base64
  }
  head -c 32 /dev/urandom | base64 >"$TMP/test.key"
  head -c 32 /dev/urandom | base64 >"$TMP/other.key"
  app="$TMP/Distanto.app"
  mkdir -p "$app/Contents"
  plist="$app/Contents/Info.plist"
  plutil -create xml1 "$plist"
  plutil -insert CFBundleShortVersionString -string "$(tr -d '[:space:]' <"$ROOT/VERSION")" "$plist"
  plutil -insert CFBundleVersion -string 80 "$plist"
  plutil -insert LSMinimumSystemVersion -string 15.0 "$plist"
  plutil -insert SUPublicEDKey -string "$(public_key "$TMP/test.key")" "$plist"
  (cd "$TMP" && zip -qr Distanto-test.zip Distanto.app)
  feed() { printf '<rss><channel><item><sparkle:version>%s</sparkle:version></item></channel></rss>\n' "$1"; }
  feed 79 >"$TMP/older.xml"; feed 80 >"$TMP/same.xml"; printf '<rss/>\n' >"$TMP/empty.xml"

  # Only the system tools, as in the publish job (no Homebrew, so no ninja).
  # $FAKE_BIN (optional) goes first on that PATH, $FAKE_STATUS is passed to it.
  appcast() { # PUBLISHED KEY -> output of make-appcast.sh
    env -i HOME="$HOME" PATH="${FAKE_BIN:+$FAKE_BIN:}/usr/bin:/bin:/usr/sbin:/sbin" FAKE_STATUS="${FAKE_STATUS:-}" \
      PUBLISHED_APPCAST="$1" SPARKLE_KEY_FILE="$2" SPARKLE_SIGN_UPDATE="$SIGN" DISTANTO_BUILD_DIR="$BUILD" \
      "$ROOT/scripts/make-appcast.sh" "$TMP/Distanto-test.zip" "$app" 2>&1
  }
  expect() { # DESCRIPTION EXPECTED-STATUS EXPECTED-TEXT PUBLISHED KEY
    local out status=0
    out="$(appcast "$4" "$5")" || status=$?
    [[ "$status" == "$2" && "$out" == *"$3"* ]] || fail "$1: status $status, output: $out"
  }
  expect "higher build" 0 '<sparkle:version>80</sparkle:version>' "$TMP/older.xml" "$TMP/test.key"
  expect "higher build signs the archive" 0 "length=\"$(stat -f %z "$TMP/Distanto-test.zip")\"" \
    "$TMP/older.xml" "$TMP/test.key"
  expect "first release" 0 '<sparkle:version>80</sparkle:version>' none "$TMP/test.key"
  expect "same build" 1 'build 80 is not higher than build 80' "$TMP/same.xml" "$TMP/test.key"
  expect "feed without a build" 1 'the published feed has no build number' "$TMP/empty.xml" "$TMP/test.key"
  expect "other signing key" 1 'wrong signing key' none "$TMP/other.key"

  # Without $PUBLISHED_APPCAST the published feed is looked up on GitHub: the renamed feed, or the
  # former one (appcast.xml) while the renamed one does not exist yet (404); any other answer
  # stops the release. A fake `curl` answers the status check with $FAKE_STATUS and serves build 81
  # as the renamed feed and build 78 as the former one.
  mkdir -p "$TMP/bin-curl"
  cat >"$TMP/bin-curl/curl" <<'CURL'
#!/bin/bash
url="${*: -1}"
if [[ " $* " == *" -w "* ]]; then
  [[ "$FAKE_STATUS" == 000 ]] && exit 6
  printf '%s' "$FAKE_STATUS"
  exit 0
fi
case "$url" in
  https://github.com/JK-SW/Distanto/releases/latest/download/distanto-appcast.xml) build=81 ;;
  https://github.com/JK-SW/Distanto/releases/latest/download/appcast.xml) build=78 ;;
  *) exit 22 ;;
esac
printf '<rss><channel><item><sparkle:version>%s</sparkle:version></item></channel></rss>\n' "$build"
CURL
  chmod +x "$TMP/bin-curl/curl"
  FAKE_BIN="$TMP/bin-curl" FAKE_STATUS=200 \
    expect "renamed feed published" 1 'build 80 is not higher than build 81' "" "$TMP/test.key"
  FAKE_BIN="$TMP/bin-curl" FAKE_STATUS=404 \
    expect "only the former feed published" 0 '<sparkle:version>80</sparkle:version>' "" "$TMP/test.key"
  FAKE_BIN="$TMP/bin-curl" FAKE_STATUS=500 \
    expect "feed check fails" 1 'cannot check the published feed' "" "$TMP/test.key"
  FAKE_BIN="$TMP/bin-curl" FAKE_STATUS=000 \
    expect "feed check without network" 1 '(HTTP 000)' "" "$TMP/test.key"
fi

((FAILED == 0)) || die "release script tests failed"
log "Release script tests passed"
