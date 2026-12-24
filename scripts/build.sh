#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

DIST_DIR="$ROOT_DIR/dist"
APPLET_DIST_DIR="$ROOT_DIR/server-plugin/HAQuadrant/AppletDist"
ZIP_FILE="$DIST_DIR/HAQuadrant.zip"

mkdir -p "$DIST_DIR" "$APPLET_DIST_DIR"
rm -f "$ZIP_FILE"

# SqueezePlay AppletInstaller requires a FLAT zip: all files at archive root,
# zero directory entries. Directory entries hang the installer.
(
    cd "$ROOT_DIR/radio-applet/HAQuadrant"
    zip -rq "$ZIP_FILE" \
        HAQuadrantApplet.lua \
        HAQuadrantMeta.lua \
        HAQuadrantUtil.lua \
        strings.txt \
        -x "*.DS_Store" "*~"
)

if unzip -Z1 "$ZIP_FILE" | grep -q '/'; then
    echo "ERROR: applet zip must be flat (zero subdirectories)" >&2
    exit 1
fi

if command -v shasum >/dev/null 2>&1; then
    SHA1="$(shasum -a 1 "$ZIP_FILE" | awk '{print $1}')"
elif command -v sha1sum >/dev/null 2>&1; then
    SHA1="$(sha1sum "$ZIP_FILE" | awk '{print $1}')"
else
    echo "ERROR: install shasum or sha1sum" >&2
    exit 1
fi
echo "$SHA1" > "$DIST_DIR/HAQuadrant.zip.sha1"
cp "$ZIP_FILE" "$APPLET_DIST_DIR/HAQuadrant.zip"
echo "$SHA1" > "$APPLET_DIST_DIR/HAQuadrant.zip.sha1"

unzip -l "$ZIP_FILE"
echo "==> Copied to server-plugin/HAQuadrant/AppletDist/HAQuadrant.zip"
