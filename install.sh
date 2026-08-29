#!/bin/bash
#
# Build Better Keys, install it to /Applications, and relaunch it.
# Extra flags are passed straight to dist/build.sh (--clean, --debug, --native).
set -e

cd "$(dirname "$0")"

APP_NAME="BetterKeys"
BUNDLE_ID="com.interversehq.BetterFinder"
STAMP="build/.installed-identity"

PREVIOUS_IDENTITY=""
[[ -f "${STAMP}" ]] && PREVIOUS_IDENTITY=$(cat "${STAMP}")

./dist/build.sh --install --run "$@"

INSTALLED_APP="/Applications/${APP_NAME}.app"
[[ -d "${INSTALLED_APP}" ]] || INSTALLED_APP="${HOME}/Applications/${APP_NAME}.app"

# The app was called BetterFinder until it grew the Hyper key. The bundle identifier is
# deliberately unchanged -- it carries the Accessibility grant and the preferences -- but the
# old bundle would otherwise sit in /Applications being launched by Spotlight forever.
for OLD in /Applications/BetterFinder.app "${HOME}/Applications/BetterFinder.app"; do
  [[ -d "${OLD}" ]] && rm -rf "${OLD}" && echo "Removed the old ${OLD}"
done

# The bundle in build/ is only a staging copy, but Spotlight indexes it as a second
# Better Keys and happily launches the stale one. Once it is installed, drop it.
if [[ -d "${INSTALLED_APP}" ]]; then
  rm -rf "build/${APP_NAME}.app"
fi

# Accessibility is granted to a code signature, not to a path. When the signature changes,
# the old grant stays ticked in the list while authorising nothing, and the keys go dead
# with no visible cause — so say it out loud rather than let it be rediscovered.
CURRENT_IDENTITY=$(codesign -d -r- "${INSTALLED_APP}" 2>&1 | sed -n 's/^designated => //p')
echo "${CURRENT_IDENTITY}" > "${STAMP}"

if [[ -n "${PREVIOUS_IDENTITY}" && "${PREVIOUS_IDENTITY}" != "${CURRENT_IDENTITY}" ]]; then
  cat <<WARNING

The signing identity changed since the last install. macOS still lists the old one, so
clear it and relaunch, then approve the app once more:

  tccutil reset Accessibility ${BUNDLE_ID}
  open ${INSTALLED_APP}

WARNING
fi
