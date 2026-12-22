#!/bin/bash
#
# Fetch the speech model that the app bundles.
#
# The model files are too large to commit, so every checkout obtains them
# here: each file is downloaded from one pinned Hugging Face commit and is
# only moved into place once its SHA-256 matches the value recorded below.
# A file that is already in place and matches is left alone, so the script
# is cheap to run again.

set -euo pipefail

readonly REPOSITORY="ivrit-ai/zipformer2-66m-streaming-he"
readonly REVISION="ee769a2a13b887f91572eec349458bfb0fe79e7a"
readonly SOURCE="https://huggingface.co/${REPOSITORY}/resolve/${REVISION}/sherpa-onnx"

# Assigned apart from `readonly`, which would hide a failing `cd` from `set -e`.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
readonly ROOT
readonly DESTINATION="${ROOT}/Tamlil/Model"

# One "<sha256>  <name>" line per model file.
readonly FILES="\
6c6febcb74a09435315a1d872a6539f6e7fc2c333533f14c74edc0e85c49ffcd  encoder.int8.onnx
feb03e7c8aa761593a9284a6fa1e91259be3702de75f630062256c1a59c5a906  decoder.int8.onnx
1d2c6d8e6dabc5eb52de52e95718e9bdfbffbfe7ead3808fb5ffd74e83bd9cae  joiner.int8.onnx
e4ebb5e72a6aeef47437a55fa2308ebbedb7c51c557de7a89bf965c23ea9af4a  tokens.txt"

# Reduce a file to the one value that the list above is compared against.
sha256_of() {
  shasum -a 256 "$1" | cut -d ' ' -f 1
}

mkdir -p "${DESTINATION}"

# An interrupted or refused download must not linger beside the model files.
trap 'rm -f "${DESTINATION}"/*.partial' EXIT

while read -r expected name; do
  target="${DESTINATION}/${name}"
  if [[ -f "${target}" && "$(sha256_of "${target}")" == "${expected}" ]]; then
    echo "${name}: already present"
    continue
  fi

  partial="${target}.partial"
  echo "${name}: downloading"
  curl --fail --location --silent --show-error --retry 3 --output "${partial}" "${SOURCE}/${name}"

  actual="$(sha256_of "${partial}")"
  if [[ "${actual}" != "${expected}" ]]; then
    echo "error: checksum mismatch for ${name}" >&2
    echo "  expected ${expected}" >&2
    echo "  actual   ${actual}" >&2
    exit 1
  fi
  mv "${partial}" "${target}"
done <<< "${FILES}"

echo "The speech model is in ${DESTINATION}"
