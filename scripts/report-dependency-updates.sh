#!/usr/bin/env bash
# Reports the updates printed by check-dependency-updates.sh in one GitHub issue, "Dependency updates"
# (dependencies.yml):
#  - opens it when at least one update waits, with a table of all of them;
#  - while it is open, rewrites the table each run and comments on newly released versions (an edit
#    alone notifies nobody);
#  - closes it when no update waits any more;
#  - closing it by hand skips the versions it lists: they are not reported again (a newer one is,
#    in a new issue). An issue the script closes itself first loses its list, so it skips nothing.
# The body is rewritten only when the list changes (ticked boxes and notes stay until then).
# The former issues, one per version ("Dependency update: NAME VERSION"), are closed in favour of it;
# the versions of the closed ones are not skipped (the script closed them all, superseded or pinned).
# Needs gh with GH_REPO and GH_TOKEN, and jq.
#
# Usage: scripts/report-dependency-updates.sh UPDATES-FILE
set -euo pipefail
updates="$1"
title="Dependency updates"
former="Dependency update: "

# Versions listed in an issue body, one "NAME VERSION" per line (from its hidden markers).
listed() { tr -d '\r' | sed -n 's/^<!-- update \([^ ]*\) \([^ ]*\) -->$/\1 \2/p'; }

issues="$(gh issue list --state all --limit 1000 --search "\"Dependency update\" in:title" \
  --json number,title,state,body)"
skipped="$(jq -r --arg title "$title" '.[] | select(.title == $title and .state == "CLOSED") | .body' \
  <<<"$issues" | listed | sort -u)"

pending=""
while read -r name pinned new url file; do
  [[ -n "$name" ]] || continue
  if grep -qxF "$name $new" <<<"$skipped"; then
    echo "Skipped (its issue was closed): $name $new"
    continue
  fi
  pending+="$name $pinned $new $url $file"$'\n'
done <"$updates"

body() {
  echo "Newer releases of what Distanto pins (checked every Monday by \`dependencies.yml\`, which rewrites this list)."
  echo
  echo "| Dependency | Pinned | New | Pinned in | Release |"
  echo "|---|---|---|---|---|"
  while read -r name pinned new url file; do
    [[ -n "$name" ]] || continue
    line=""
    if [[ "$(cut -d. -f1,2 <<<"$new")" == "$(cut -d. -f1,2 <<<"$pinned")" ]]; then
      line=" (fix of $(cut -d. -f1,2 <<<"$pinned"))"
    fi
    echo "| $name | $pinned | $new$line | \`$file\` | [notes]($url) |"
  done <<<"$pending"
  echo
  echo "- [ ] Read the release notes, above all security fixes."
  echo "- [ ] Update the pins: \`scripts/deps.lock\` with the SHA-256 (check the notes there), the Swift packages,"
  echo "  Swift with the cache key and swiftly with its SHA-256 in \`linux.yml\`, actions with the commit of the release."
  echo "- [ ] Rebuild (\`scripts/build-deps.sh\`, patches still apply) and run the tests on macOS and Linux."
  echo
  echo "Closes itself when everything is current. Closing it earlier skips the versions listed; a newer"
  echo "release opens a new issue."
  echo
  while read -r name _ new _; do
    if [[ -n "$name" ]]; then echo "<!-- update $name $new -->"; fi
  done <<<"$pending" | awk '!seen[$0]++'  # an action pinned at two versions is one update
}

# What the script writes and compares: the table rows and the markers.
generated() { tr -d '\r' | grep -E '^(\| |<!-- update )' || true; }

# close_issue NUMBER COMMENT: closes an issue of this script, without its list first (a closed list
# means versions skipped by hand).
close_issue() {
  echo "Closing #$1: $2"
  gh issue edit "$1" --body "Closed by \`dependencies.yml\`: $2" </dev/null
  gh issue close "$1" --comment "$2" </dev/null
}

opened="$(jq -r --arg title "$title" \
  '[.[] | select(.title == $title and .state == "OPEN") | .number] | sort | .[]' <<<"$issues")"
open="$(head -n 1 <<<"$opened")"
# Another one open (reopened by hand?): the oldest is kept.
for other in $(tail -n +2 <<<"$opened"); do
  close_issue "$other" "Replaced by #$open."
done
number=""
if [[ -z "$pending" ]]; then
  if [[ -n "$open" ]]; then
    close_issue "$open" "No update waits now."
  else
    echo "No update waits"
  fi
else
  text="$(body)"
  if [[ -z "$open" ]]; then
    created="$(gh issue create --title "$title" --body "$text" </dev/null)"
    echo "Opened: $created"
    # gh prints the new issue's URL, which ends with its number.
    number="${created##*/}"
  else
    number="$open"
    before="$(jq -r --argjson number "$open" '.[] | select(.number == $number) | .body' <<<"$issues" | tr -d '\r')"
    if [[ "$(generated <<<"$before")" == "$(generated <<<"$text")" ]]; then
      echo "Unchanged: #$open"
    else
      echo "Updating #$open"
      gh issue edit "$open" --body "$text" </dev/null
      new="$(comm -13 <(listed <<<"$before" | sort -u) <(listed <<<"$text" | sort -u) | paste -sd, - | sed 's/,/, /g')"
      [[ -z "$new" ]] || gh issue comment "$open" --body "Newly released: $new." </dev/null
    fi
  fi
fi

jq -r --arg start "$former" '.[] | select(.state == "OPEN" and (.title | startswith($start))) | .number' \
  <<<"$issues" | while read -r old; do
  comment="Replaced by one issue for all dependency updates${number:+: #$number}."
  echo "Closing #$old: $comment"
  gh issue close "$old" --comment "$comment" </dev/null
done
