#!/usr/bin/env bash
# Builds build/NRD7zip.app: a real macOS app bundle with the 7-Zip engine inside.
# Launch it with:  open build/NRD7zip.app
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="${ROOT_DIR}/build/NRD7zip.app"
ENGINE="${ROOT_DIR}/build/engine/7zz"
VERSION="0.2.0"
BUILD_ID="$(git -C "${ROOT_DIR}" rev-parse --short HEAD 2>/dev/null || echo dev)"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "This script must be run on macOS." >&2
  exit 1
fi

cd "${ROOT_DIR}"

if [[ ! -x "${ENGINE}" ]]; then
  echo "The 7-Zip engine is missing; building it first..."
  ./scripts/build-7zip-macos.sh
fi

echo "Building NRD7zip (release)..."
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

echo "Assembling ${APP_DIR}..."
rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"
cp "${BIN_DIR}/NRD7zip" "${APP_DIR}/Contents/MacOS/NRD7zip"
cp "${ENGINE}" "${APP_DIR}/Contents/Resources/7zz"

EXECUTABLE="${APP_DIR}/Contents/MacOS/NRD7zip"
chmod 755 "${EXECUTABLE}" "${APP_DIR}/Contents/Resources/7zz"

# Describe the app exactly as it was built on this Mac, so macOS never rejects
# it as "not supported on this Mac": same CPU architectures as the binary, and
# a minimum macOS version no higher than the binary itself requires.
ARCHS="$(lipo -archs "${EXECUTABLE}" 2>/dev/null || uname -m)"
MIN_OS="$(otool -l "${EXECUTABLE}" | awk '/LC_BUILD_VERSION/{f=1} f&&$1=="minos"{print $2; exit}')"
if [[ -z "${MIN_OS}" ]]; then
  MIN_OS="$(otool -l "${EXECUTABLE}" | awk '/LC_VERSION_MIN_MACOSX/{f=1} f&&$1=="version"{print $2; exit}')"
fi
MIN_OS="${MIN_OS:-13.0}"
ARCH_ITEMS=""
for arch in ${ARCHS}; do
  ARCH_ITEMS+="<string>${arch}</string>"
done

cat > "${APP_DIR}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>NRD7zip</string>
  <key>CFBundleIdentifier</key><string>net.nrd.NRD7zip</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>NRD7zip</string>
  <key>CFBundleDisplayName</key><string>NRD7zip</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_ID}</string>
  <key>LSMinimumSystemVersion</key><string>${MIN_OS}</string>
  <key>LSArchitecturePriority</key><array>${ARCH_ITEMS}</array>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Ad-hoc signature so macOS accepts the bundle as one app (no developer ID needed).
codesign --force --sign - "${APP_DIR}/Contents/Resources/7zz"
codesign --force --sign - "${APP_DIR}"

# Tell Launch Services about the fresh bundle (it can cache an older copy).
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
[[ -x "${LSREGISTER}" ]] && "${LSREGISTER}" -f "${APP_DIR}" || true

echo
echo "Built ${APP_DIR} (version ${VERSION}, build ${BUILD_ID})"
echo
echo "--- Details to send if the app will not open ---"
echo "macOS:          $(sw_vers -productVersion) ($(sw_vers -buildVersion))"
echo "This Mac's CPU: $(uname -m)$( [[ "$(sysctl -n sysctl.proc_translated 2>/dev/null)" == "1" ]] && echo ' (Terminal is running under Rosetta)')"
echo "App binary:     $(file -b "${EXECUTABLE}")"
echo "App needs:      macOS ${MIN_OS} or later, CPU ${ARCHS}"
echo "7zz engine:     $(file -b "${APP_DIR}/Contents/Resources/7zz")"
echo "------------------------------------------------"
echo
echo "Start it with:  open \"${APP_DIR}\""
echo "If macOS refuses, run it directly instead:  \"${EXECUTABLE}\""
