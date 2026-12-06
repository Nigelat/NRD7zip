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
VERSION="0.6.0"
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

# --- Finder right-click items (macOS Services) -------------------------------
# Archive types the extract items appear for. public.archive covers zip, gzip,
# bzip2, tar and every type declared below; the others are listed because some
# apps declare them without saying they are archives.
ARCHIVE_TYPES=(public.archive public.zip-archive org.7-zip.7-zip-archive com.rarlab.rar-archive
  org.tukaani.xz-archive org.gnu.gnu-zip-archive org.gnu.gnu-zip-tar-archive public.bzip2-archive
  public.tar-archive public.iso-image com.microsoft.cab public.cpio-archive)
# Types macOS may not know, declared here so Finder recognises them:
# identifier|description|extensions (space separated)
IMPORTED=(
  "org.7-zip.7-zip-archive|7-Zip archive|7z"
  "com.rarlab.rar-archive|RAR archive|rar"
  "org.tukaani.xz-archive|XZ archive|xz txz"
  "net.nrd.NRD7zip.split-archive|Split archive part|001"
  "net.nrd.NRD7zip.zstd-archive|Zstandard archive|zst tzst"
  "net.nrd.NRD7zip.lzma-archive|LZMA archive|lzma tlz lz"
  "net.nrd.NRD7zip.wim-archive|WIM image|wim swm esd"
  "net.nrd.NRD7zip.arj-archive|ARJ archive|arj"
  "net.nrd.NRD7zip.lzh-archive|LZH archive|lzh lha"
  "net.nrd.NRD7zip.rpm-archive|RPM package|rpm"
  "net.nrd.NRD7zip.deb-archive|Debian package|deb"
  "net.nrd.NRD7zip.z-archive|Unix compress archive|z taz"
  "net.nrd.NRD7zip.tbz-archive|Compressed tar archive|tbz tbz2"
)
# message|title|archives-only (yes/no). Titles are what Finder shows.
SERVICE_LIST=(
  "openArchive|Open Archive with NRD7zip|yes"
  "extractFiles|Extract Files with NRD7zip…|yes"
  "extractHere|Extract Here with NRD7zip|yes"
  "extractToFolders|Extract to Own Folder with NRD7zip|yes"
  "testArchives|Test Archive with NRD7zip|yes"
  "addToArchive|Add to Archive with NRD7zip…|no"
  "addTo7z|Add to .7z with NRD7zip|no"
  "addToZip|Add to .zip with NRD7zip|no"
  "compressAndEmail|Compress to .zip and Email with NRD7zip|no"
  "calculateChecksums|Calculate Checksums with NRD7zip|no"
)

ARCHIVE_TYPES_XML=""
for type in "${ARCHIVE_TYPES[@]}"; do
  ARCHIVE_TYPES_XML+="<string>${type}</string>"
done

IMPORTED_TYPES=""
for entry in "${IMPORTED[@]}"; do
  IFS='|' read -r identifier description extensions <<< "${entry}"
  ext_xml=""
  for ext in ${extensions}; do ext_xml+="<string>${ext}</string>"; done
  IMPORTED_TYPES+="    <dict>
      <key>UTTypeIdentifier</key><string>${identifier}</string>
      <key>UTTypeDescription</key><string>${description}</string>
      <key>UTTypeConformsTo</key><array><string>public.data</string><string>public.archive</string></array>
      <key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array>${ext_xml}</array></dict>
    </dict>
"
done

SERVICES=""
for entry in "${SERVICE_LIST[@]}"; do
  IFS='|' read -r message title archives_only <<< "${entry}"
  if [[ "${archives_only}" == "yes" ]]; then types="${ARCHIVE_TYPES_XML}"; else types="<string>public.item</string>"; fi
  SERVICES+="    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>${title}</string></dict>
      <key>NSMessage</key><string>${message}</string>
      <key>NSPortName</key><string>NRD7zip</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendFileTypes</key><array>${types}</array>
    </dict>
"
done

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
${SERVICES}
  </array>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Archive</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key>
      <array>${ARCHIVE_TYPES_XML}</array>
    </dict>
  </array>
  <key>UTImportedTypeDeclarations</key>
  <array>
${IMPORTED_TYPES}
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
# Refresh the Services menu so Finder shows the NRD7zip right-click items.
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
