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

echo "Building 7zz for the Mac running this script ($(uname -m))..."
make -C "${BUNDLE_DIR}" -f makefile.gcc -j"$(sysctl -n hw.ncpu)" -B \
  CC=clang CXX=clang++ MACOS_MODE=1

ENGINE="${BUNDLE_DIR}/_o/7zz"
if [[ ! -x "${ENGINE}" ]]; then
  echo "Build finished but the expected executable was not created: ${ENGINE}" >&2
  exit 1
fi

cp "${ENGINE}" "${BUILD_DIR}/7zz"
echo "Built successfully: ${BUILD_DIR}/7zz"
echo "Run it with: ${BUILD_DIR}/7zz -h"
