#!/usr/bin/env bash
# Builds Minimal X and writes a release zip plus its SHA-256 checksum to dist/.
#
# Usage: ./scripts/package.sh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Minimal X"
BUILT_APP="${ROOT_DIR}/dist/${APP_NAME}.app"

"${ROOT_DIR}/scripts/bundle.sh"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${BUILT_APP}/Contents/Info.plist")"
ARCH="$(lipo -archs "${BUILT_APP}/Contents/MacOS/MinimalX" | tr ' ' '-')"
ZIP_NAME="Minimal-X-${VERSION}-macOS-${ARCH}.zip"
ZIP_PATH="${ROOT_DIR}/dist/${ZIP_NAME}"

echo "==> Packaging ${ZIP_NAME}"
rm -f "${ZIP_PATH}" "${ZIP_PATH}.sha256"
# ditto keeps the bundle's code signature and symlinks intact (plain zip can break them).
ditto -c -k --sequesterRsrc --keepParent "${BUILT_APP}" "${ZIP_PATH}"
(cd "${ROOT_DIR}/dist" && shasum -a 256 "${ZIP_NAME}" > "${ZIP_NAME}.sha256")

echo "==> Release files:"
echo "    ${ZIP_PATH}"
echo "    ${ZIP_PATH}.sha256"
