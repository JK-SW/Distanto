#!/usr/bin/env bash
# Linux: the app's own HTTPS requests with the libcurl of several releases (CI, VM). DistantoKit's
# tests built here (Ubuntu 24.04, as the released app) run in containers against a local HTTPS server
# whose certification authority only the container trusts.
#   scripts/test-linux-tls.sh [image…]   (default: ubuntu:24.04 ubuntu:26.04)
source "$(dirname "$0")/common.sh"

[[ $PLATFORM == linux ]] || die "Linux only"
images=("$@")
# libcurl 8.5 (the oldest supported) and a newer one, where `URLSession` crashed.
[[ ${#images[@]} -gt 0 ]] || images=(ubuntu:24.04 ubuntu:26.04)
engine="$(command -v docker || command -v podman)" || die "docker or podman needed"
swift="$(command -v swift || echo "$HOME/.local/share/swiftly/bin/swift")"

log "Building the tests"
# SwiftPM writes the compiler's errors to standard output: not thrown away.
"$swift" build --build-tests --package-path "$ROOT/app/DistantoKit"
binary="$("$swift" build --package-path "$ROOT/app/DistantoKit" --show-bin-path)/DistantoKitTests-test-runner"
[[ -x $binary ]] || die "the test binary is not at $binary"
# The Swift libraries the tests load: the toolchain's, at the same path in the container.
toolchain="$("$swift" -print-target-info | sed -n 's/.*"runtimeResourcePath": "\(.*\)\/usr\/lib\/swift".*/\1/p')"
[[ -d $toolchain ]] || die "the Swift toolchain was not found"

output="$(mktemp)"
trap 'rm -f "$output"' EXIT
for image in "${images[@]}"; do
  log "HTTPS requests in $image"
  "$engine" run --rm -v "$ROOT:$ROOT:ro" -v "$toolchain:$toolchain:ro" "docker.io/library/$image" \
    "$ROOT/scripts/tests/tls/run-in-container.sh" "$binary" 2>&1 | tee "$output" \
    || die "the tests failed in $image"
  # A skipped suite passes too.
  grep -Eq "Test run with [1-9][0-9]* tests? in 1 suite passed" "$output" || die "the tests did not run in $image"
done
log "HTTPS requests passed"
