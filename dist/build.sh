#!/bin/bash
set -e

CLEAN=false
BUILD_CONFIG="release"
UNIVERSAL=true
INSTALL=false
RUN=false

for arg in "$@"; do
  case "$arg" in
    --clean) CLEAN=true ;;
    --debug) BUILD_CONFIG="debug" ;;
    --native) UNIVERSAL=false ;;
    --install) INSTALL=true ;;
    --run) RUN=true ;;
    --help)
      echo "Usage: $0 [--clean] [--debug] [--native] [--install] [--run] [--help]"
      echo ""
      echo "Options:"
      echo "  --clean    Delete build directory before building"
      echo "  --debug    Build in debug mode (default: release)"
      echo "  --native   Build for this Mac's architecture only (default: universal)"
      echo "  --install  Copy the app to /Applications (or ~/Applications)"
      echo "  --run      Relaunch the app when the build finishes"
      echo "  --help     Show this help message"
      exit 0
      ;;
  esac
done

cd "$(dirname "$0")/.."

PRODUCT_NAME="BetterKeys"
BUILD_DIR="build"
BUILD_PATH="${BUILD_DIR}/${BUILD_CONFIG}"
APP_BUNDLE="${BUILD_DIR}/${PRODUCT_NAME}.app"

if [[ "$CLEAN" == true ]]; then
  echo "Cleaning build directory..."
  rm -rf "${BUILD_DIR}"
fi

mkdir -p "${BUILD_PATH}"

if [[ "$UNIVERSAL" == true ]]; then
  echo "Building arm64 and x86_64..."
  swift build -c "${BUILD_CONFIG}" --arch arm64  --build-path "${BUILD_DIR}/arm64"
  swift build -c "${BUILD_CONFIG}" --arch x86_64 --build-path "${BUILD_DIR}/x86_64"

  echo "Creating universal binary..."
  lipo -create \
    "${BUILD_DIR}/arm64/${BUILD_CONFIG}/${PRODUCT_NAME}" \
    "${BUILD_DIR}/x86_64/${BUILD_CONFIG}/${PRODUCT_NAME}" \
    -output "${BUILD_PATH}/${PRODUCT_NAME}"
else
  echo "Building for the native architecture..."
  swift build -c "${BUILD_CONFIG}" --build-path "${BUILD_DIR}/native"
  cp "${BUILD_DIR}/native/${BUILD_CONFIG}/${PRODUCT_NAME}" "${BUILD_PATH}/${PRODUCT_NAME}"
fi

echo ""
echo "Bundling..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"
cp "${BUILD_PATH}/${PRODUCT_NAME}" "${APP_BUNDLE}/Contents/MacOS/"
cp Info.plist "${APP_BUNDLE}/Contents/"
cp dist/AppIcon.icns "${APP_BUNDLE}/Contents/Resources/"
printf 'APPL????' > "${APP_BUNDLE}/Contents/PkgInfo"

GIT_SHA=$(git rev-parse --short HEAD 2>/dev/null || echo "unknown")
/usr/libexec/PlistBuddy -c "Add :GitCommitHash string ${GIT_SHA}" "${APP_BUNDLE}/Contents/Info.plist" 2>/dev/null || \
/usr/libexec/PlistBuddy -c "Set :GitCommitHash ${GIT_SHA}" "${APP_BUNDLE}/Contents/Info.plist"

echo ""

# TCC pins an ad-hoc signature to its cdhash, so every rebuild looks like a different app
# and silently loses the Accessibility grant. A real certificate keeps one stable identity.
SIGN_IDENTITY="${CODESIGN_IDENTITY:-}"
if [[ -z "${SIGN_IDENTITY}" ]]; then
  SIGN_IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null \
    | awk -F'"' '/"(Developer ID Application|Apple Development|Mac Developer)/ { print $2; exit }')
fi

if [[ -n "${SIGN_IDENTITY}" ]]; then
  echo "Signing as ${SIGN_IDENTITY}..."
  codesign --force --deep --sign "${SIGN_IDENTITY}" "${APP_BUNDLE}"
else
  echo "Signing (ad-hoc — no codesigning certificate found)..."
  codesign --force --deep --sign - "${APP_BUNDLE}"
fi

if [[ "$INSTALL" == true || "$RUN" == true ]]; then
  killall "${PRODUCT_NAME}" 2>/dev/null || true
  # The app undoes its Caps Lock remap on the way out, so it does not exit instantly. Opening
  # the new copy while the old one is still listed gets us a reopen sent to a dying process
  # and nothing running at the end of it.
  for _ in $(seq 1 50); do
    pgrep -x "${PRODUCT_NAME}" >/dev/null 2>&1 || break
    sleep 0.1
  done
fi

TARGET_APP="$(pwd)/${APP_BUNDLE}"

if [[ "$INSTALL" == true ]]; then
  if [[ -w /Applications ]]; then
    DEST="/Applications"
  else
    DEST="${HOME}/Applications"
    mkdir -p "${DEST}"
  fi
  echo ""
  echo "Installing to ${DEST}..."
  rm -rf "${DEST}/${PRODUCT_NAME}.app"
  ditto "${APP_BUNDLE}" "${DEST}/${PRODUCT_NAME}.app"
  TARGET_APP="${DEST}/${PRODUCT_NAME}.app"
fi

if [[ "$RUN" == true ]]; then
  echo "Launching ${TARGET_APP}..."
  open "${TARGET_APP}"
fi

echo ""
echo "App bundled at ${TARGET_APP} (${BUILD_CONFIG})"

if [[ -z "${SIGN_IDENTITY}" ]]; then
  echo ""
  echo "Ad-hoc signing changes the app's identity on every rebuild. If key handling stops"
  echo "working after an update, untick and re-tick it in:"
  echo "  System Settings > Privacy & Security > Accessibility"
fi
