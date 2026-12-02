#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

CONFIG="${1:-release}"
APP_NAME="Display+"
BUNDLE="build/${APP_NAME}.app"
BINARY_NAME="DisplayPlus"

echo "==> Compilando Display+ (${CONFIG})…"
swift build -c "$CONFIG"

echo "==> Creando el bundle ${BUNDLE}…"
rm -rf "$BUNDLE"
mkdir -p "${BUNDLE}/Contents/MacOS" "${BUNDLE}/Contents/Resources"

cp ".build/${CONFIG}/${BINARY_NAME}" "${BUNDLE}/Contents/MacOS/${BINARY_NAME}"
cp "Resources/Info.plist" "${BUNDLE}/Contents/Info.plist"
cp Resources/*.icns "${BUNDLE}/Contents/Resources/" 2>/dev/null || true
printf 'APPL????' > "${BUNDLE}/Contents/PkgInfo"

echo "==> Firmando (ad-hoc)…"
codesign --force --sign - --timestamp=none "$BUNDLE"

echo "==> Listo: ${BUNDLE}"
echo "    Abre con: open \"${BUNDLE}\""

if [[ "${2:-}" == "--run" ]]; then
    open "$BUNDLE"
fi
