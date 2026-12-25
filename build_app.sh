#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="2DtoStereo"
MODULE_NAME="TwoDToStereo"
CONFIG="${1:-release}"
APP_BUNDLE="${SCRIPT_DIR}/${APP_NAME}.app"
RES_SRC="${SCRIPT_DIR}/Sources/${MODULE_NAME}/Resources"

mkdir -p /tmp/t2s-modcache
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/t2s-modcache}"
export SWIFT_MODULECACHE_PATH="${SWIFT_MODULECACHE_PATH:-/tmp/t2s-modcache}"

echo "[1/5] Building ${APP_NAME} (${CONFIG}) via SwiftPM..."
swift build --disable-sandbox --package-path "${SCRIPT_DIR}" -c "${CONFIG}" --product "${APP_NAME}"

BIN_DIR="$(swift build --disable-sandbox --package-path "${SCRIPT_DIR}" -c "${CONFIG}" --show-bin-path)"
BIN_PATH="${BIN_DIR}/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
  echo "Error: Built executable not found at ${BIN_PATH}" >&2
  exit 1
fi

echo "[2/5] Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${SCRIPT_DIR}/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
printf "APPL????" > "${APP_BUNDLE}/Contents/PkgInfo"

echo "[3/5] Copying resources and Core ML models (NAFNet bundled; DDColor/LaMa/Depth shared on-demand)..."
if [[ -d "${RES_SRC}/NAFNetDeblur.mlmodelc" ]]; then
  cp -R "${RES_SRC}/NAFNetDeblur.mlmodelc" "${APP_BUNDLE}/Contents/Resources/"
fi
cp "${RES_SRC}/WelcomeIcon.png" "${APP_BUNDLE}/Contents/Resources/"
cp "${RES_SRC}/help_ja.html" "${APP_BUNDLE}/Contents/Resources/"
cp "${RES_SRC}/help_en.html" "${APP_BUNDLE}/Contents/Resources/"
cp -R "${RES_SRC}/ja.lproj" "${APP_BUNDLE}/Contents/Resources/"
cp -R "${RES_SRC}/en.lproj" "${APP_BUNDLE}/Contents/Resources/"

# SwiftPM resource bundles (strip duplicate models & resources already placed in Contents/Resources)
for bundle in "${BIN_DIR}"/*.bundle; do
  if [[ -d "${bundle}" ]]; then
    BUNDLE_DEST="${APP_BUNDLE}/Contents/Resources/$(basename "${bundle}")"
    cp -R "${bundle}" "${BUNDLE_DEST}"
    rm -rf \
      "${BUNDLE_DEST}/NAFNetDeblur.mlmodelc" \
      "${BUNDLE_DEST}/StereoColorizer.mlmodelc" \
      "${BUNDLE_DEST}/Contents/Resources/WelcomeIcon.png" \
      "${BUNDLE_DEST}/Contents/Resources/help_ja.html" \
      "${BUNDLE_DEST}/Contents/Resources/help_en.html" \
      "${BUNDLE_DEST}/Contents/Resources/ja.lproj" \
      "${BUNDLE_DEST}/Contents/Resources/en.lproj"
  fi
done

echo "[4/5] Compiling AppIcon.icns..."
ICONSET_ROOT="/tmp/t2s-iconset-$$"
ICONSET_TMP="${ICONSET_ROOT}/AppIcon.iconset"
rm -rf "${ICONSET_ROOT}"
mkdir -p "${ICONSET_TMP}"
cp "${RES_SRC}/Assets.xcassets/AppIcon.appiconset/"*.png "${ICONSET_TMP}/"
if ! iconutil -c icns "${ICONSET_TMP}" -o "${APP_BUNDLE}/Contents/Resources/AppIcon.icns" 2>/dev/null; then
  python3 - "${RES_SRC}/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns" <<'PY'
import sys
from PIL import Image
img = Image.open(sys.argv[1]).convert("RGBA")
img.save(sys.argv[2], format="ICNS", sizes=[(16,16),(32,32),(64,64),(128,128),(256,256),(512,512),(1024,1024)])
PY
fi
rm -rf "${ICONSET_ROOT}"

echo "[5/5] Applying ad-hoc code signature..."
codesign --force --deep --sign - "${APP_BUNDLE}"
echo "Done: ${APP_BUNDLE}"
