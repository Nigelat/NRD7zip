#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCE_DIR="${ROOT_DIR}/Vendor/7zip"
BUILD_DIR="${ROOT_DIR}/build/engine"
UPSTREAM_URL="https://github.com/ip7z/7zip.git"
# Pin the source revision so a fresh checkout produces a repeatable starting point.
SOURCE_REV="d3296e39e1f1f92c7b41c0c3848e65640428d42d"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "This build script must be run on macOS." >&2
  exit 1
fi

for tool in git make clang clang++; do
  if ! command -v "${tool}" >/dev/null 2>&1; then
    echo "Required tool '${tool}' was not found. Install Xcode Command Line Tools with: xcode-select --install" >&2
    exit 1
  fi
done

mkdir -p "$(dirname "${SOURCE_DIR}")" "${BUILD_DIR}"
if [[ ! -d "${SOURCE_DIR}/.git" ]]; then
  if [[ -e "${SOURCE_DIR}" ]]; then
    echo "${SOURCE_DIR} exists but is not a Git checkout. Move it aside and rerun this script." >&2
    exit 1
  fi
  echo "Fetching the pinned 7-Zip source revision..."
  git clone --filter=blob:none --no-checkout "${UPSTREAM_URL}" "${SOURCE_DIR}"
fi

git -C "${SOURCE_DIR}" fetch --quiet --depth 1 origin "${SOURCE_REV}"
git -C "${SOURCE_DIR}" checkout --quiet --detach FETCH_HEAD

BUNDLE_DIR="${SOURCE_DIR}/CPP/7zip/Bundles/Alone2"
if [[ ! -f "${BUNDLE_DIR}/makefile.gcc" ]]; then
  echo "Expected upstream command-line build files were not found in ${BUNDLE_DIR}." >&2
  exit 1
fi

# Build the engine for both Mac CPU types, then join them into a universal one:
#   build/engine/arm64/7zz      Apple Silicon (M1, M2, M3, M4 and later)
#   build/engine/x86_64/7zz     Intel
#   build/engine/universal/7zz  both
#   build/engine/7zz            the universal engine, used by swift run / Xcode
# Set ENGINE_ARCHS="arm64" (or "x86_64") to build only one.
MIN_MACOS="13.0"
ENGINE_ARCHS="${ENGINE_ARCHS:-arm64 x86_64}"
JOBS="$(sysctl -n hw.ncpu)"
BUILT=()

for arch in ${ENGINE_ARCHS}; do
  echo "Building 7zz for ${arch} (macOS ${MIN_MACOS} or later)..."
  make -C "${BUNDLE_DIR}" -f makefile.gcc -j"${JOBS}" -B \
    CC=clang CXX=clang++ MACOS_MODE=1 \
    MY_ARCH="-arch ${arch} -mmacosx-version-min=${MIN_MACOS}"
  ENGINE="${BUNDLE_DIR}/_o/7zz"
  if [[ ! -x "${ENGINE}" ]]; then
    echo "Build finished but the expected executable was not created: ${ENGINE}" >&2
    exit 1
  fi
  mkdir -p "${BUILD_DIR}/${arch}"
  cp "${ENGINE}" "${BUILD_DIR}/${arch}/7zz"
  BUILT+=("${BUILD_DIR}/${arch}/7zz")
done

mkdir -p "${BUILD_DIR}/universal"
lipo -create -output "${BUILD_DIR}/universal/7zz" "${BUILT[@]}"
cp "${BUILD_DIR}/universal/7zz" "${BUILD_DIR}/7zz"

for engine in "${BUILT[@]}" "${BUILD_DIR}/universal/7zz"; do
  echo "Built: ${engine} ($(lipo -archs "${engine}"))"
done
echo "Run it with: ${BUILD_DIR}/7zz -h"
