#!/bin/bash
#
# Stop unless Tamlil/Model has every file that the engine requires.
#
# The app target runs this first in every build, because the build otherwise bundles whatever is
# there. It only looks at the names, so it takes no time: fetch-model.sh is what checks the
# contents.
#
# Xcode runs it in a sandbox, where it can read no more of the checkout than the input files of
# its build phase: this script, the list of names, and the folder itself but not what is in it.

set -euo pipefail

readonly ROOT="$(dirname "$0")/.."
readonly LIST="${ROOT}/TamlilKit/Sources/TamlilEngine/ModelFile.swift"
readonly MODEL="${ROOT}/Tamlil/Model"

# Print the name in each case of the list. A case written in any other way is printed whole, and
# so is reported as missing and never passed over.
names="$(sed -n -E '/^ *case /{s/^ *case [A-Za-z]+ = "([^" ]+)"$/\1/;p;}' "${LIST}")"
if [[ -z "${names}" ]]; then
  echo "error: no model files are named in ${LIST}" >&2
  exit 1
fi

# The folder is not there at all in a fresh clone.
present=$'\n'"$(ls "${MODEL}" 2> /dev/null || true)"$'\n'

missing=""
while IFS= read -r name; do
  if [[ "${present}" != *$'\n'"${name}"$'\n'* ]]; then
    missing="${missing:+${missing}, }${name}"
  fi
done < <(echo "${names}")

if [[ -n "${missing}" ]]; then
  echo "error: Tamlil/Model is missing ${missing}. Run scripts/fetch-model.sh, then build again." >&2
  exit 1
fi
