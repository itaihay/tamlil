#!/bin/bash
#
# Print the title of each pull request that is in one commit of main and not in an earlier one,
# a line each, newest first.
#
# Those with the label "internal-facing" are not named. If there are any, one last line stands for
# all of them.
#
# Usage: list-merged-pull-requests.sh <earlier commit> <commit>
#
# It asks GitHub through gh, for the repository in GITHUB_REPOSITORY.

set -euo pipefail

readonly REPOSITORY="repos/${GITHUB_REPOSITORY}"

commits="$(gh api --paginate "${REPOSITORY}/compare/$1...$2?per_page=100" --jq '.commits[].sha')"

# A pull request of several commits is found once for each of them.
pulls="$(
  while read -r commit; do
    [[ -n "${commit}" ]] || continue
    gh api "${REPOSITORY}/commits/${commit}/pulls" --jq '.[] | select(.merged_at != null)
      | (if any(.labels[]; .name == "internal-facing") then "internal" else "named" end) as $kind
      | "\(.merged_at)\t\(.number)\t\($kind)\t- \(.title)"'
  done <<< "${commits}" | sort -ru
)"

awk -F '\t' '$3 == "named"' <<< "${pulls}" | cut -f 4-
if [[ -n "$(awk -F '\t' '$3 == "internal"' <<< "${pulls}")" ]]; then
  echo "- General bug and fixes"
fi
