#!/bin/bash
# Build a clean drag-to-Applications .dmg for KokoroVoice v2.0 Native Mac Edition.
# Output: .build/KokoroVoice-macOS.dmg (gitignored)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

APP_SRC="${1:-/Applications/KokoroVoice.app}"
if [[ ! -d "$APP_SRC" ]]; then
  APP_SRC="${SCRIPT_DIR}/.build/DerivedData/Build/Products/Release/KokoroVoice.app"
fi
if [[ ! -d "$APP_SRC" ]]; then
  echo "ERROR: KokoroVoice.app not found. Run ./install.sh first." >&2
  exit 1
fi

OUT_DIR="${SCRIPT_DIR}/.build"
STAGE_DIR="${OUT_DIR}/dmg-stage"
DMG_PATH="${OUT_DIR}/KokoroVoice-macOS.dmg"

rm -rf "$STAGE_DIR" "$DMG_PATH"
mkdir -p "$STAGE_DIR"

echo "==> Staging ${APP_SRC} into ${STAGE_DIR}..."
ditto "$APP_SRC" "${STAGE_DIR}/KokoroVoice.app"
ln -s /Applications "${STAGE_DIR}/Applications"

echo "==> Creating compressed UDZO disk image at ${DMG_PATH}..."
hdiutil create \
  -volname "KokoroVoice v2.2" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

rm -rf "$STAGE_DIR"

echo "==> Verifying disk image integrity..."
hdiutil verify "$DMG_PATH"
ls -lh "$DMG_PATH"
echo "Done: ${DMG_PATH}"
