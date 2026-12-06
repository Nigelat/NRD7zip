#!/usr/bin/env bash
# Builds three copies of NRD7zip.app, each with the matching 7-Zip engine inside:
#
#   build/apps/AppleSilicon/NRD7zip.app   Apple Silicon Macs (M1, M2, M3, M4 and later)
#   build/apps/Intel/NRD7zip.app          Intel Macs
#   build/apps/Universal/NRD7zip.app      any Mac (contains both)
#
# All three need macOS 13 or later. Launch one with, for example:
#   open build/apps/Universal/NRD7zip.app
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APPS_DIR="${ROOT_DIR}/build/apps"
ENGINE_DIR="${ROOT_DIR}/build/engine"
VERSION="0.5.0"
MIN_MACOS="13.0"
BUILD_ID="$(git -C "${ROOT_DIR}" rev-parse --short HEAD 2>/dev/null || echo dev)"
# CFBundleVersion must be numbers separated by dots; use the commit count.
# Build time for the About window, stored in UTC; the app shows it in Bogota time.
BUILD_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
LOGO="${ROOT_DIR}/Resources/NRDLogo.png"
MARK="${ROOT_DIR}/Resources/NRDMark.svg"
BUNDLE_NUMBER="$(git -C "${ROOT_DIR}" rev-list --count HEAD 2>/dev/null || echo 1)"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "This script must be run on macOS." >&2
  exit 1
fi

cd "${ROOT_DIR}"

if [[ ! -x "${ENGINE_DIR}/arm64/7zz" || ! -x "${ENGINE_DIR}/x86_64/7zz" || ! -x "${ENGINE_DIR}/universal/7zz" ]]; then
  echo "Building the 7-Zip engine for Apple Silicon and Intel first..."
  ./scripts/build-7zip-macos.sh
fi

# Compile the app once per CPU type.
for arch in arm64 x86_64; do
  echo "Building NRD7zip for ${arch} (release)..."
  swift build -c release --arch "${arch}"
done
ARM_BIN="$(swift build -c release --arch arm64 --show-bin-path)/NRD7zip"
INTEL_BIN="$(swift build -c release --arch x86_64 --show-bin-path)/NRD7zip"
UNIVERSAL_BIN="${ROOT_DIR}/build/universal-bin/NRD7zip"
mkdir -p "$(dirname "${UNIVERSAL_BIN}")"
lipo -create -output "${UNIVERSAL_BIN}" "${ARM_BIN}" "${INTEL_BIN}"

# make_app <folder name> <app binary> <7zz engine>
make_app() {
  local name="$1" binary="$2" engine="$3"
  local app="${APPS_DIR}/${name}/NRD7zip.app"
  rm -rf "${app}"
  mkdir -p "${app}/Contents/MacOS" "${app}/Contents/Resources"
  cp "${binary}" "${app}/Contents/MacOS/NRD7zip"
  cp "${engine}" "${app}/Contents/Resources/7zz"
  chmod 755 "${app}/Contents/MacOS/NRD7zip" "${app}/Contents/Resources/7zz"
  # Logo for the About window (the app falls back to its icon without it).
  if [[ -f "${LOGO}" ]]; then
    cp "${LOGO}" "${app}/Contents/Resources/NRDLogo.png"
  fi
  if [[ -f "${MARK}" ]]; then
    cp "${MARK}" "${app}/Contents/Resources/NRDMark.svg"
  fi

  local archs
  archs="$(lipo -archs "${app}/Contents/MacOS/NRD7zip")"

  cat > "${app}/Contents/Info.plist" <<PLIST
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
  <key>CFBundleVersion</key><string>${BUNDLE_NUMBER}</string>
  <key>NRDBuildID</key><string>${BUILD_ID} ${name}</string>
  <key>NRDBuildFlavor</key><string>${name}</string>
  <key>NRDBuildDate</key><string>${BUILD_DATE}</string>
  <key>NSHumanReadableCopyright</key><string>© $(TZ=America/Bogota date +%Y) Nigel R. Durrant. All rights reserved.</string>
  <key>LSMinimumSystemVersion</key><string>${MIN_MACOS}</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSServices</key>
  <array>
    <dict>
      <key>NSMenuItem</key>
      <dict><key>default</key><string>Add to Archive with NRD7zip…</string></dict>
      <key>NSMessage</key><string>addToArchive</string>
      <key>NSPortName</key><string>NRD7zip</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendFileTypes</key>
      <array><string>public.item</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST

  # Remove extended attributes (such as quarantine) that would break the signature.
  xattr -cr "${app}"
  # Ad-hoc signature so macOS accepts the bundle as one app (no developer ID needed).
  codesign --force --sign - "${app}/Contents/Resources/7zz"
  codesign --force --sign - "${app}"
  echo "Built ${app}  (CPU: ${archs}; engine: $(lipo -archs "${app}/Contents/Resources/7zz"))"
}

echo "Assembling apps in ${APPS_DIR}..."
make_app AppleSilicon "${ARM_BIN}" "${ENGINE_DIR}/arm64/7zz"
make_app Intel "${INTEL_BIN}" "${ENGINE_DIR}/x86_64/7zz"
make_app Universal "${UNIVERSAL_BIN}" "${ENGINE_DIR}/universal/7zz"

# Tell Launch Services about the fresh bundles (it can cache an older copy).
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ -x "${LSREGISTER}" ]]; then
  for name in AppleSilicon Intel Universal; do
    "${LSREGISTER}" -f "${APPS_DIR}/${name}/NRD7zip.app" || true
  done
fi
# Refresh the Services menu so Finder shows "Add to Archive with NRD7zip…".
/System/Library/CoreServices/pbs -update >/dev/null 2>&1 || true

ROSETTA=""
if [[ "$(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0)" == "1" ]]; then
  ROSETTA=" (Terminal is running under Rosetta)"
fi
case "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" in
  1) MAC_KIND="Apple Silicon"; NATIVE="AppleSilicon" ;;
  *) MAC_KIND="Intel"; NATIVE="Intel" ;;
esac

echo
echo "NRD7zip ${VERSION}, build ${BUILD_ID}"
echo "--- This Mac (send this if an app will not open) ---"
echo "macOS: $(sw_vers -productVersion) ($(sw_vers -buildVersion)); CPU: ${MAC_KIND}, $(uname -m)${ROSETTA}"
echo "----------------------------------------------------"
echo
echo "Start the universal app (works on any Mac with macOS ${MIN_MACOS}+):"
echo "  open \"${APPS_DIR}/Universal/NRD7zip.app\""
echo "or the one built only for this Mac:"
echo "  open \"${APPS_DIR}/${NATIVE}/NRD7zip.app\""
