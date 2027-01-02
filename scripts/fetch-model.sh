#!/bin/bash
#
# Fetch the models that the app bundles: the speech model, and the two that tell Speakers
# apart.
#
# The model files are too large to commit, so every checkout obtains them
# here: each file is downloaded from a pinned Hugging Face commit and is
# only moved into place once its SHA-256 matches the value recorded below.
# A file that is already in place and matches is left alone, so the script
# is cheap to run again.
#
# The engine cannot read the speech model's vocabulary as it is published, so that is written out
# as text here, which takes nothing but the python3 of Xcode's command line tools.

set -euo pipefail

readonly REPOSITORY="ivrit-ai/zipformer2-66m-streaming-he"
readonly REVISION="ee769a2a13b887f91572eec349458bfb0fe79e7a"

# pyannote segmentation 3.0, which finds where somebody speaks and where the voice changes.
readonly SEGMENTATION_REPOSITORY="csukuangfj/sherpa-onnx-pyannote-segmentation-3-0"
readonly SEGMENTATION_REVISION="9403a6902bb58e3d5ae8c7e77c3422de279db2e0"

# A collection of voice models, of which the app has WeSpeaker ResNet34. It tells one voice
# from another.
readonly EMBEDDING_REPOSITORY="csukuangfj/speaker-embedding-models"
readonly EMBEDDING_REVISION="7829dca2f727a909e19d85983779c16db91a8f98"

# Assigned apart from `readonly`, which would hide a failing `cd` from `set -e`.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
readonly ROOT
readonly DESTINATION="${ROOT}/Tamlil/Model"

readonly HUB="https://huggingface.co"
readonly SPEECH="${HUB}/${REPOSITORY}/resolve/${REVISION}/sherpa-onnx"
readonly SEGMENTATION="${HUB}/${SEGMENTATION_REPOSITORY}/resolve/${SEGMENTATION_REVISION}"
readonly EMBEDDING="${HUB}/${EMBEDDING_REPOSITORY}/resolve/${EMBEDDING_REVISION}"

# One "<sha256>  <name>  <address>" line per file. The build puts all of them in one folder, so
# each has a name that says what it is. The licence of the segmentation model has to go along
# with it.
readonly FILES="\
6c6febcb74a09435315a1d872a6539f6e7fc2c333533f14c74edc0e85c49ffcd  encoder.int8.onnx  ${SPEECH}/encoder.int8.onnx
feb03e7c8aa761593a9284a6fa1e91259be3702de75f630062256c1a59c5a906  decoder.int8.onnx  ${SPEECH}/decoder.int8.onnx
1d2c6d8e6dabc5eb52de52e95718e9bdfbffbfe7ead3808fb5ffd74e83bd9cae  joiner.int8.onnx  ${SPEECH}/joiner.int8.onnx
e4ebb5e72a6aeef47437a55fa2308ebbedb7c51c557de7a89bf965c23ea9af4a  tokens.txt  ${SPEECH}/tokens.txt
d582f4b4c6b48205de7e0643c57df0df5615a3c176189be3fc461e9d18827b5d  speaker-segmentation.int8.onnx  ${SEGMENTATION}/model.int8.onnx
14d7016ad68e7394d6e6b78d96cc2ae431c905287b89674cfdf021e79e62b8ba  speaker-segmentation-LICENSE.txt  ${SEGMENTATION}/LICENSE
6928c40c3b5c695352998c261cb6f2250c4e52a991e324c0f63c2e10fe7c31f8  speaker-embedding.onnx  ${EMBEDDING}/wespeaker_en_voxceleb_resnet34.onnx"

# The vocabulary as it is published, and as the engine reads it.
readonly VOCABULARY="80e625d3648f13e67fdd804158feefaed432a89ed5107218a3af6ec7c4c129f0  bpe.model  ${HUB}/${REPOSITORY}/resolve/${REVISION}/bpe.model"
readonly VOCABULARY_TEXT_SHA="9e6534080d66310a383c77dde1fa26e04c1c53162a7de734b559181a1d4a422e"

# Reduce a file to the one value that the list above is compared against.
sha256_of() {
  shasum -a 256 "$1" | cut -d ' ' -f 1
}

mkdir -p "${DESTINATION}"

# An interrupted or refused download must not linger beside the model files.
trap 'rm -f "${DESTINATION}"/*.partial' EXIT

# Whether the file $1 is there with the SHA-256 $2.
is_present() {
  [[ -f "$1" && "$(sha256_of "$1")" == "$2" ]]
}

# Stop unless the file $1, which is to be called $2, has the SHA-256 $3.
check() {
  local actual
  actual="$(sha256_of "$1")"
  if [[ "${actual}" != "$3" ]]; then
    echo "error: checksum mismatch for $2" >&2
    echo "  expected $3" >&2
    echo "  actual   ${actual}" >&2
    exit 1
  fi
}

# Download the file called $1 from the address $2 to $3, and check that its SHA-256 is $4.
download() {
  echo "$1: downloading"
  curl --fail --location --silent --show-error --retry 3 --output "$3" "$2"
  check "$3" "$1" "$4"
}

while read -r expected name address; do
  target="${DESTINATION}/${name}"
  if is_present "${target}" "${expected}"; then
    echo "${name}: already present"
    continue
  fi
  download "${name}" "${address}" "${target}.partial" "${expected}"
  mv "${target}.partial" "${target}"
done <<< "${FILES}"

# Write each piece in the vocabulary $1 on a line of its own, with how likely it is.
#
# The file is a protocol buffer: field 1 is one piece, in which field 1 is its text and field 2
# its score.
write_vocabulary() {
  python3 - "$1" << 'PYTHON'
import struct
import sys


def fields(data):
    at = 0

    def number():
        nonlocal at
        value = shift = 0
        while True:
            byte = data[at]
            at += 1
            value |= (byte & 127) << shift
            shift += 7
            if byte < 128:
                return value

    while at < len(data):
        key = number()
        kind = key & 7
        if kind == 0:
            yield key >> 3, number()
            continue
        size = {1: 8, 5: 4}.get(kind) or number()
        yield key >> 3, data[at:at + size]
        at += size


with open(sys.argv[1], "rb") as file:
    for field, piece in fields(file.read()):
        if field == 1:
            parts = dict(fields(piece))
            (score,) = struct.unpack("<f", parts.get(2, bytes(4)))
            sys.stdout.buffer.write(parts[1] + f"\t{score}\n".encode())
PYTHON
}

vocabulary="${DESTINATION}/bpe.vocab"
if is_present "${vocabulary}" "${VOCABULARY_TEXT_SHA}"; then
  echo "bpe.vocab: already present"
else
  read -r expected name address <<< "${VOCABULARY}"
  download "${name}" "${address}" "${DESTINATION}/${name}.partial" "${expected}"
  write_vocabulary "${DESTINATION}/${name}.partial" > "${vocabulary}.partial"
  check "${vocabulary}.partial" "bpe.vocab" "${VOCABULARY_TEXT_SHA}"
  mv "${vocabulary}.partial" "${vocabulary}"
fi

# The engine's own list decides what the app needs, and a file that is not fetched here would stop
# every build.
if ! "${ROOT}/scripts/check-model-files.sh"; then
  echo "error: this script does not fetch every file that the engine requires" >&2
  exit 1
fi

echo "The models are in ${DESTINATION}"
