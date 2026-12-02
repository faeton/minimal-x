#!/usr/bin/env bash
# Builds Minimal X from source and installs it.
#
# Usage: ./scripts/install.sh [--dest DIR] [--open]
#   --dest DIR  Install into DIR (default: /Applications, or ~/Applications
#               when /Applications is not writable).
#   --open      Launch the app after installing.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Minimal X"
BUILT_APP="${ROOT_DIR}/dist/${APP_NAME}.app"

DEST_DIR=""
OPEN_AFTER=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dest)
      [[ $# -ge 2 && -n "$2" ]] || { echo "error: --dest needs a directory" >&2; exit 2; }
      DEST_DIR="$2"
      shift 2
      ;;
    --open)
      OPEN_AFTER=1
      shift
      ;;
    -h|--help)
      sed -n '2,7p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "error: unknown option '$1' (try --help)" >&2
      exit 2
      ;;
  esac
done

if [[ -z "${DEST_DIR}" ]]; then
  if [[ -w "/Applications" ]]; then
    DEST_DIR="/Applications"
  else
    DEST_DIR="${HOME}/Applications"
  fi
fi

"${ROOT_DIR}/scripts/bundle.sh"

mkdir -p "${DEST_DIR}"
[[ -w "${DEST_DIR}" ]] || { echo "error: cannot write to ${DEST_DIR}; pass --dest with a writable folder" >&2; exit 1; }
DEST_APP="${DEST_DIR}/${APP_NAME}.app"

if pgrep -xq "MinimalX"; then
  echo "note: Minimal X is running. Quit it (Cmd-Q) and reopen it to use the new version."
fi

echo "==> Installing to ${DEST_APP}"
# Copy beside the target first, then swap, so a failed copy never leaves a half-installed app.
TMP_APP="${DEST_DIR}/.${APP_NAME}.app.installing"
rm -rf "${TMP_APP}"
ditto "${BUILT_APP}" "${TMP_APP}"
rm -rf "${DEST_APP}"
mv "${TMP_APP}" "${DEST_APP}"
codesign --verify --strict "${DEST_APP}"

echo "==> Installed ${DEST_APP}"
echo "    Your X sign-in and settings are kept between installs."

if [[ "${OPEN_AFTER}" -eq 1 ]]; then
  open "${DEST_APP}"
else
  echo "    Launch it with: open \"${DEST_APP}\""
fi
