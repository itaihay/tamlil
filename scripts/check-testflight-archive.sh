#!/bin/bash
#
# Stop if Apple is known to refuse what is in an archive of Tamlil.
#
# Usage: check-testflight-archive.sh <path of the archive>
#
# Apple checks an app only when it is uploaded, which takes its key and so happens after a merge.
# archive-for-testflight.sh runs this on every archive, also in the tests of a pull request. Add
# whatever Apple refuses next.

set -euo pipefail

readonly APP="$1/Products/Applications/Tamlil.app"

failed=false
refuse() {
  echo "error: $1" >&2
  failed=true
}

# Print the value of the key $2 in the property list $1, or nothing.
value() {
  plutil -extract "$2" raw -o - "$1" 2> /dev/null || true
}

# Print the lowest version of iOS that the binary $1 runs on.
minimum() {
  xcrun vtool -show-build "$1" | awk '$1 == "minos" { print $2; exit }'
}

# "The bundle does not support the minimum OS Version specified in the Info.plist."
for framework in "${APP}"/Frameworks/*.framework; do
  name="$(basename "${framework}" .framework)"
  stated="$(value "${framework}/Info.plist" MinimumOSVersion)"
  actual="$(minimum "${framework}/${name}")"
  if [[ -z "${actual}" || "${stated}" != "${actual}" ]]; then
    refuse "${name} says that it runs on iOS ${stated:-?}, but its binary is for iOS ${actual:-?}."
  fi
done

[[ -n "$(value "${APP}/Info.plist" CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName)" ]] ||
  refuse "The app has no icon."
[[ "$(value "${APP}/Info.plist" ITSAppUsesNonExemptEncryption)" == "false" ]] ||
  refuse "Info.plist doesn't say that the app uses no encryption of its own."
[[ -f "${APP}/PrivacyInfo.xcprivacy" ]] ||
  refuse "The app has no privacy manifest."

# Apple takes an app without this, which then runs out of memory in a Summary.
entitlements="$(codesign --display --entitlements - --xml "${APP}" 2> /dev/null)"
[[ "${entitlements}" == *com.apple.developer.kernel.increased-memory-limit* ]] ||
  refuse "The app lacks the Increased Memory Limit entitlement."

codesign --verify --deep --strict "${APP}" || refuse "The signature of the app is broken."

if [[ "${failed}" == "true" ]]; then
  exit 1
fi
echo "Nothing in the archive is known to be refused."
