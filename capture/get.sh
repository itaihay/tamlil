#!/bin/bash
# get.sh [run id]: print the CHECK lines of a finished run (the latest by default) and put its images in
# /home/user/shots (or $SHOTS), replacing those of the same names.
set -euo pipefail
repo=repos/itaihay/tamlil; to="${SHOTS:-/home/user/shots}"; mkdir -p "$to"
run="${1:-$(gh api "$repo/actions/runs?branch=claude/speakers-capture&per_page=1" --jq '.workflow_runs[0].id')}"
gh api "$repo/actions/runs/$run/jobs" --jq '.jobs[]|[.id,.name,.conclusion]|@tsv' | while IFS=$'\t' read -r id name ending; do
  echo "== $name: $ending"
  log="$(mktemp)"; gh api "$repo/actions/jobs/$id/logs" > "$log"
  sed -E 's/^[^ ]+ //' "$log" | tr -d '\r' | grep -aE "^(CHECK|NOTE|ISSUE)|error:" | awk '!seen[$0]++' || true
  part="$(sed -E 's/.*\((.*)\)/\1/' <<< "$name")"
  mkdir -p "$to/.raw/$part"
  sed -E 's/^[^ ]+ //' "$log" | tr -d '\r' | grep -a "^SHOT " | cut -c6- | base64 -d | tar xz --warning=no-unknown-keyword -C "$to/.raw/$part" || echo "no images"
  cp "$to/.raw/$part"/*.jpg "$to/" 2>/dev/null || true
  rm -f "$log"
done
