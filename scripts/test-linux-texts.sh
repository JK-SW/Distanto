#!/usr/bin/env bash
# Tests of scripts/check-linux-texts.py (run by test.sh): it reports exactly the lines marked FAIL in
# scripts/tests/linux-texts/flagged.swift.txt and nothing in allowed.swift.txt.
source "$(dirname "$0")/common.sh"
dir="$ROOT/scripts/tests/linux-texts"
check="$ROOT/scripts/check-linux-texts.py"

log "Linux text check"
python3 -I "$check" "$dir/allowed.swift.txt" || die "the check reported allowed code (above)"
expected="$(grep -n 'FAIL' "$dir/flagged.swift.txt" | grep -v '^1:' | cut -d: -f1)"
reported="$({ python3 -I "$check" "$dir/flagged.swift.txt" || true; } | sed -n 's/^FAIL: flagged\.swift\.txt:\([0-9]*\):.*/\1/p' | sort -nu)"
[[ "$reported" == "$expected" ]] \
  || die "reported lines $(tr '\n' ' ' <<<"$reported")but expected $(tr '\n' ' ' <<<"$expected")"
log "Linux text check tests passed"
