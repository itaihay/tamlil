#!/bin/bash
#
# Archive Tamlil for TestFlight, without an Apple account.
#
# Usage: archive-for-testflight.sh <build number> <path of the archive to make>
#
# testflight.yml signs the archive when it exports it. Letting Xcode sign it here as well would
# need a registered iPhone, and would make one more development certificate on the account in every
# run, until Apple refuses the next.
#
# The export takes the entitlements from the signature that it finds, so the app gets one that
# names nobody. Without it the app would be uploaded without its Increased Memory Limit.

set -euo pipefail

readonly BUILD_NUMBER="$1"
readonly ARCHIVE="$2"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
readonly ROOT

xcodebuild archive \
  -project "${ROOT}/Tamlil.xcodeproj" \
  -scheme Tamlil \
  -destination 'generic/platform=iOS' \
  -archivePath "${ARCHIVE}" \
  CURRENT_PROJECT_VERSION="${BUILD_NUMBER}" \
  CODE_SIGNING_ALLOWED=NO

readonly APP="${ARCHIVE}/Products/Applications/Tamlil.app"

# What is inside an app has to be signed before the app is.
for framework in "${APP}"/Frameworks/*.framework; do
  [[ -d "${framework}" ]] || continue
  codesign --force --sign - "${framework}"
done

# Converted, because a comment in entitlements can make them invalid.
entitlements="$(mktemp)"
trap 'rm -f "${entitlements}"' EXIT
plutil -convert xml1 -o "${entitlements}" "${ROOT}/Tamlil.entitlements"
codesign --force --sign - --entitlements "${entitlements}" "${APP}"
