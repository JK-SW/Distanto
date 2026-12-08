#!/usr/bin/env bash
# Lists newer upstream releases of everything Distanto pins (uses gh, needs no repository access):
#  - the sources in scripts/deps.lock;
#  - the Swift packages in app/DistantoKit/Package.swift (`exact:` versions);
#  - the Swift toolchain and swiftly of the Linux build (SWIFT_VERSION, SWIFTLY_VERSION in the workflows);
#  - the GitHub Actions the workflows use (pinned to a commit, with the version in a `# vX.Y.Z` comment).
# For each dependency it prints the newest release, and also the newest one of the pinned minor
# version when that differs (a security fix of the current line).
#
# Output: one line per update – NAME PINNED NEW RELEASE-URL FILE; nothing when everything is current.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Other files only for the tests.
DEPS_LOCK="${DEPS_LOCK:-$ROOT/scripts/deps.lock}"
PACKAGE_SWIFT="${PACKAGE_SWIFT:-$ROOT/app/DistantoKit/Package.swift}"
WORKFLOWS="${WORKFLOWS:-$ROOT/.github/workflows}"

fail() { echo "$*" >&2; exit 1; }

# deps.lock NAME → GitHub repository and the tag prefix before the version (- for none).
upstream() {
  case "$1" in
    openssl)  echo "openssl/openssl openssl-" ;;
    krb5)     echo "krb5/krb5 krb5-" ;;          # tags krb5-1.22.3-final, no GitHub releases
    cjson)    echo "DaveGamble/cJSON v" ;;
    freetype) echo "freetype/freetype VER-" ;;   # tags VER-2-15-0, no GitHub releases
    sdl3)     echo "libsdl-org/SDL release-" ;;
    sdl3_ttf) echo "libsdl-org/SDL_ttf release-" ;;
    freerdp)  echo "FreeRDP/FreeRDP -" ;;
    sparkle)  echo "sparkle-project/Sparkle -" ;;
    *) fail "unknown dependency $1 in deps.lock" ;;
  esac
}

# What is pinned, one per line: NAME PINNED REPOSITORY TAG-PREFIX FILE.
pinned_dependencies() {
  local name pinned rest repo prefix line version file entry
  while read -r name pinned rest; do
    [[ -z "$name" || "$name" == \#* ]] && continue
    entry="$(upstream "$name")" || exit 1
    read -r repo prefix <<<"$entry"
    echo "$name $pinned $repo $prefix scripts/deps.lock"
  done <"$DEPS_LOCK"

  while read -r line; do
    [[ "$line" =~ url:\ \"https://github\.com/([^/\"]+/[^/\"]+)\.git\",\ exact:\ \"([^\"]+)\" ]] ||
      fail "a Swift package not pinned with exact: $line"
    repo="${BASH_REMATCH[1]}"
    echo "${repo#*/} ${BASH_REMATCH[2]} $repo - app/DistantoKit/Package.swift"
  done < <(grep -E '\.package\(url:' "$PACKAGE_SWIFT" || true)

  for file in "$WORKFLOWS"/*.yml; do
    [[ -e "$file" ]] || continue
    while read -r line; do
      version="${line#*: }"
      version="${version%%#*}"
      version="$(tr -d "\"' " <<<"$version")"
      [[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || fail "not a version in ${file##*/}: $line"
      case "$line" in
        *SWIFT_VERSION:*) echo "swift $version swiftlang/swift swift- .github/workflows/${file##*/}" ;;
        *SWIFTLY_VERSION:*) echo "swiftly $version swiftlang/swiftly - .github/workflows/${file##*/}" ;;
      esac
    done < <(grep -E '^ *SWIFT(LY)?_VERSION: ' "$file" || true)
    while read -r line; do
      [[ "$line" =~ uses:\ ([^/@\ ]+/[^/@\ ]+)[^@\ ]*@[0-9a-f]{40}\ \#\ v([0-9.]+)$ ]] ||
        fail "an action not pinned to a commit with its version (# vX.Y.Z) in ${file##*/}: $line"
      echo "${BASH_REMATCH[1]} ${BASH_REMATCH[2]} ${BASH_REMATCH[1]} v .github/workflows"
    done < <(grep -E '^ *(- )?uses: [^.]' "$file" || true)
  done
}

# Released versions X.Y.Z of a repository, one per line (MIT Kerberos and Swift name a new line X.Y,
# as their archives and the pins do: kept so).
versions() {
  local repo="$1" prefix="$2" pattern='^[0-9]+\.[0-9]+\.[0-9]+$'
  [[ "$prefix" == krb5- || "$prefix" == swift- ]] && pattern='^[0-9]+\.[0-9]+(\.[0-9]+)?$'
  [[ "$prefix" == - ]] && prefix=""
  if [[ "$prefix" == VER- ]]; then
    gh api --paginate "repos/$repo/git/matching-refs/tags/VER-" --jq '.[].ref | ltrimstr("refs/tags/VER-")' | tr - .
  elif [[ "$prefix" == krb5- ]]; then
    gh api --paginate "repos/$repo/git/matching-refs/tags/krb5-" \
      --jq '.[].ref | ltrimstr("refs/tags/krb5-") | select(endswith("-final")) | rtrimstr("-final")'
  elif [[ "$prefix" == swift- ]]; then
    # Tags swift-6.4.3-RELEASE (and swift-6.5-DEVELOPMENT-SNAPSHOT-…, which are prereleases).
    gh api --paginate "repos/$repo/releases" --jq '.[] | select(.draft | not) | select(.prerelease | not)
      | .tag_name | select(endswith("-RELEASE")) | ltrimstr("swift-") | rtrimstr("-RELEASE")'
  else
    gh api --paginate "repos/$repo/releases" \
      --jq ".[] | select(.draft | not) | select(.prerelease | not) | .tag_name | ltrimstr(\"$prefix\")"
  fi | grep -E "$pattern" || true
}

newest() { sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1; }

release_url() {
  local repo="$1" prefix="$2" version="$3"
  if [[ "$prefix" == VER- ]]; then
    echo "https://freetype.org/index.html#news"
  elif [[ "$prefix" == krb5- ]]; then
    echo "https://web.mit.edu/kerberos/krb5-$(cut -d. -f1,2 <<<"$version")/"
  elif [[ "$prefix" == swift- ]]; then
    echo "https://github.com/$repo/releases/tag/swift-$version-RELEASE"
  else
    echo "https://github.com/$repo/releases/tag/${prefix#-}$version"
  fi
}

# Collected first: a failure in reading the pins stops the script (it would not in a pipe).
pins="$(pinned_dependencies | awk '!seen[$0]++')"  # once each, in this order
while read -r name pinned repo prefix file; do
  [[ -n "$name" ]] || continue
  all="$(versions "$repo" "$prefix")"
  [[ -n "$all" ]] || fail "no releases found for $name ($repo)"
  candidates=("$(newest <<<"$all")")
  candidates+=("$(awk -F. -v line="$(cut -d. -f1,2 <<<"$pinned")" '$1 "." $2 == line' <<<"$all" | newest)")
  for new in $(printf '%s\n' "${candidates[@]}" | sort -u); do
    [[ -n "$new" && "$new" != "$pinned" ]] || continue
    # Only versions above the pinned one.
    [[ "$(printf '%s\n%s\n' "$pinned" "$new" | newest)" == "$new" ]] || continue
    echo "$name $pinned $new $(release_url "$repo" "$prefix" "$new") $file"
  done
done <<<"$pins"
