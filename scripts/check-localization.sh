#!/usr/bin/env bash
# Fails when the app has UI strings that are missing from the string catalog, not translated
# to every language, translated with other placeholders (%@, %lld…) than the original, or no
# longer used, and when the user guides of the languages differ in their sections.
# Needs a finished Debug build (scripts/test.sh does one).
source "$(dirname "$0")/common.sh"
CATALOG="$ROOT/app/Distanto/Resources/Localizable.xcstrings"
DERIVED="${DERIVED_DATA:-$BUILD/DerivedData}"
LANGS=(cs sk)

data=()
while IFS= read -r -d '' f; do data+=("$f"); done \
  < <(find "$DERIVED/Build/Intermediates.noindex/Distanto.build/Debug" -not -path "*/RenameBridge.build/*" -name '*.stringsdata' -print0)
[[ ${#data[@]} -gt 0 ]] || die "no .stringsdata found – build the app first"

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
cp "$CATALOG" "$tmp/Localizable.xcstrings"  # same name = same string table
xcrun xcstringstool sync "$tmp/Localizable.xcstrings" --stringsdata "${data[@]}" >/dev/null

# Texts of the shared code (app/DistantoKit, `LocalizedText`) are in the same catalog, marked "manual"
# (Xcode does not find them in the app). They are written only in `*+Texts.swift` files, so both ways
# can be checked: every literal there has a catalog key, every manual key has a literal there.
kit="$ROOT/app/DistantoKit/Sources/DistantoKit"
outside="$(grep -l 'LocalizedText' "$kit"/*.swift | grep -v -e '+Texts\.swift$' -e '/LocalizedText\.swift$' -e '/StringCatalog\.swift$' || true)"
[[ -z $outside ]] || die "shared texts belong in *+Texts.swift files, found LocalizedText in: ${outside//$kit\//}"

python3 -I - "$tmp/Localizable.xcstrings" "${LANGS[@]}" -- "$kit"/*+Texts.swift <<'PY'
import collections, json, re, sys
args = sys.argv[1:]; split = args.index("--")
catalog = json.load(open(args[0])); langs = args[1:split]; problems = []

def literals(source):
    """Swift string literals outside comments, as (pattern parts): text pieces between interpolations."""
    found, i, n = [], 0, len(source)
    while i < n:
        if source.startswith("//", i):
            i = source.find("\n", i); i = n if i < 0 else i
        elif source.startswith("/*", i):
            i = source.find("*/", i + 2); i = n if i < 0 else i + 2
        elif source[i] == '"':
            parts, text, i = [], "", i + 1
            while i < n and source[i] != '"':
                if source.startswith("\\(", i):  # interpolation: skip to its closing parenthesis
                    depth, i = 1, i + 2
                    while i < n and depth:
                        depth += {"(": 1, ")": -1}.get(source[i], 0); i += 1
                    parts.append(text); text = ""
                elif source[i] == "\\":
                    text += {"n": "\n", "t": "\t"}.get(source[i + 1], source[i + 1]); i += 2
                else:
                    text += source[i]; i += 1
            parts.append(text); found.append(parts); i += 1
        else:
            i += 1
    return found

def matches(parts, key):
    """The literal makes the key: its interpolations are %lld or %@ (a literal % next to them is %%)."""
    escape = (lambda t: t.replace("%", "%%")) if len(parts) > 1 else (lambda t: t)
    return re.fullmatch("(?:%lld|%@)".join(re.escape(escape(p)) for p in parts), key) is not None

keys = catalog["strings"]
shared = [parts for path in args[split + 1:] for parts in literals(open(path, encoding="utf-8").read())]
for parts in shared:
    found = [k for k in keys if matches(parts, k)]
    if not found:
        problems.append(f"shared text missing from the catalog: {'…'.join(parts)!r}")
    elif all(keys[k].get("extractionState") != "manual" for k in found):
        problems.append(f"shared text not marked manual in the catalog: {found[0]!r}")
for key, entry in keys.items():
    if entry.get("extractionState") == "manual" and not any(matches(parts, key) for parts in shared):
        problems.append(f"shared string not used in app/DistantoKit (*+Texts.swift): {key!r}")
# Placeholders by position: "%@ – %2$@" and "%2$@ – %1$@" use the same arguments.
FORMAT = re.compile(r"%(?:(\d+)\$)?(?:ll|l|h)?([@dDuUxXoOfeEgGcCsSaAp])")
def placeholders(text):
    found = collections.Counter(); position = 0
    for index, kind in FORMAT.findall(text.replace("%%", "")):
        position += 1
        found[(int(index) if index else position, kind.lower())] += 1
    return found
for key, entry in catalog["strings"].items():
    if entry.get("extractionState") == "stale":
        problems.append(f"unused string: {key!r}"); continue
    if entry.get("shouldTranslate") is False:
        continue
    for lang in langs:
        loc = entry.get("localizations", {}).get(lang, {})
        units = [loc["stringUnit"]] if "stringUnit" in loc else [
            v["stringUnit"] for v in loc.get("variations", {}).get("plural", {}).values() if "stringUnit" in v]
        if not units or any(u.get("state") != "translated" or not u.get("value") for u in units):
            problems.append(f"missing {lang} translation: {key!r}")
        elif "stringUnit" in loc and placeholders(loc["stringUnit"]["value"]) != placeholders(key):
            problems.append(f"{lang} translation has other placeholders: {key!r}")
for p in problems: print("FAIL:", p)
sys.exit(1 if problems else 0)
PY

# The transitional update for the former name (app/RenameBridge) has its own few strings.
python3 -I - "$ROOT/app/RenameBridge/Localizable.xcstrings" "${LANGS[@]}" <<'PY'
import json, sys
strings = json.load(open(sys.argv[1], encoding="utf-8"))["strings"]
missing = [f"{lang} {key!r}" for key, entry in strings.items() for lang in sys.argv[2:]
           if not entry.get("localizations", {}).get(lang, {}).get("stringUnit", {}).get("value")]
for item in missing: print("FAIL: RenameBridge missing translation:", item)
sys.exit(1 if missing else 0)
PY

# The guides are translations of each other: the same sections in the same order.
python3 -I - "$ROOT/docs/user-guide.en.md" "$ROOT/docs/navod.cs.md" "$ROOT/docs/navod.sk.md" <<'PY'
import re, sys
def outline(path):
    lines = open(path, encoding="utf-8").read().splitlines()
    return [len(m.group(1)) for line in lines if (m := re.match(r"(#{1,6}) ", line))]
reference = outline(sys.argv[1]); failed = False
for path in sys.argv[2:]:
    if outline(path) != reference:
        print(f"FAIL: {path.rsplit('/', 1)[-1]} has other sections ({len(outline(path))}) than "
              f"user-guide.en.md ({len(reference)})"); failed = True
sys.exit(1 if failed else 0)
PY
log "Localization complete (${LANGS[*]})"
