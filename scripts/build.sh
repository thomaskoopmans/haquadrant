#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

DIST_DIR="$ROOT_DIR/dist"
APPLET_DIST_DIR="$ROOT_DIR/server-plugin/HAQuadrant/AppletDist"
PLUGIN_SOURCE_DIR="$ROOT_DIR/server-plugin/HAQuadrant"
INSTALL_XML="$PLUGIN_SOURCE_DIR/install.xml"
ZIP_FILE="$DIST_DIR/HAQuadrant.zip"
VERSION="$(awk -F'[<>]' '/<version>/{print $3; exit}' "$INSTALL_XML")"

case "$VERSION" in
    ""|*[!0-9A-Za-z._+-]*)
        echo "ERROR: could not read a safe version from install.xml" >&2
        exit 1
        ;;
esac

PLUGIN_ZIP="$DIST_DIR/HAQuadrant-Plugin-$VERSION.zip"
APPLET_REPO_ZIP="$DIST_DIR/HAQuadrant-Applet-$VERSION.zip"
REPO_XML="$DIST_DIR/repo.xml"

mkdir -p "$DIST_DIR" "$APPLET_DIST_DIR"
rm -f "$ZIP_FILE" "$PLUGIN_ZIP" "$APPLET_REPO_ZIP" "$REPO_XML" \
    "$DIST_DIR/HAQuadrant.zip.sha1" "$PLUGIN_ZIP.sha1" \
    "$APPLET_REPO_ZIP.sha1"

# SqueezePlay AppletInstaller requires a FLAT zip: all files at archive root,
# zero directory entries. Directory entries hang the installer.
# -X strips extra fields (UT atime/mtime, Unix uid/gid): the Touch verifies the
# downloaded zip against the advertised SHA-1, and extra fields made the SHA
# change on every rebuild even when the payload was identical, which can
# diverge the advertised SHA from the served zip.
(
    cd "$ROOT_DIR/radio-applet/HAQuadrant"
    zip -rqX "$ZIP_FILE" \
        HAQuadrantApplet.lua \
        HAQuadrantMeta.lua \
        HAQuadrantUtil.lua \
        strings.txt \
        -x "*.DS_Store" "*~"
)

APPLET_ENTRIES="$(unzip -Z1 "$ZIP_FILE" | sort)"
EXPECTED_APPLET_ENTRIES="$(printf '%s\n' \
    HAQuadrantApplet.lua \
    HAQuadrantMeta.lua \
    HAQuadrantUtil.lua \
    strings.txt | sort)"
if [[ "$APPLET_ENTRIES" != "$EXPECTED_APPLET_ENTRIES" ]]; then
    echo "ERROR: applet zip must contain exactly four flat files" >&2
    exit 1
fi

sha1_file() {
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 1 "$1" | awk '{print $1}'
    elif command -v sha1sum >/dev/null 2>&1; then
        sha1sum "$1" | awk '{print $1}'
    else
        echo "ERROR: install shasum or sha1sum" >&2
        return 1
    fi
}

APPLET_SHA1="$(sha1_file "$ZIP_FILE")"
printf '%s\n' "$APPLET_SHA1" > "$DIST_DIR/HAQuadrant.zip.sha1"
cp -p "$ZIP_FILE" "$APPLET_DIST_DIR/HAQuadrant.zip"
printf '%s\n' "$APPLET_SHA1" > "$APPLET_DIST_DIR/HAQuadrant.zip.sha1"

# Keep a versioned applet artifact for the hosted Lyrion repository.  It is
# byte-identical to the legacy flat zip above.
cp -p "$ZIP_FILE" "$APPLET_REPO_ZIP"
printf '%s\n' "$APPLET_SHA1" > "$APPLET_REPO_ZIP.sha1"

# Lyrion plugin packages contain the contents of the plugin directory at
# archive root, unlike the flat applet package.  AppletDist is included so the
# legacy on-LMS repository endpoint keeps working after installation.
(
    cd "$PLUGIN_SOURCE_DIR"
    zip -rqX "$PLUGIN_ZIP" \
        Plugin.pm \
        Settings.pm \
        Util.pm \
        install.xml \
        strings.txt \
        HTML \
        AppletDist \
        -x "*.DS_Store" "*~" "*.pyc"
)
PLUGIN_SHA1="$(sha1_file "$PLUGIN_ZIP")"
printf '%s\n' "$PLUGIN_SHA1" > "$PLUGIN_ZIP.sha1"

if [[ -n "${HAQUADRANT_REPO_BASE_URL:-}" ]]; then
    REPO_BASE_URL="$HAQUADRANT_REPO_BASE_URL"
else
    REPO_BASE_URL="https://example.invalid/haquadrant"
    echo "WARNING: HAQUADRANT_REPO_BASE_URL is unset; dist/repo.xml uses the reserved example.invalid placeholder and is not publishable." >&2
fi

python3 "$ROOT_DIR/scripts/render_repository.py" \
    --version "$VERSION" \
    --plugin-zip "$PLUGIN_ZIP" \
    --applet-zip "$APPLET_REPO_ZIP" \
    --base-url "$REPO_BASE_URL" \
    --output "$REPO_XML"

unzip -l "$ZIP_FILE"
unzip -l "$PLUGIN_ZIP"
echo "==> Copied to server-plugin/HAQuadrant/AppletDist/HAQuadrant.zip"
echo "==> Official repository artifacts: $PLUGIN_ZIP, $APPLET_REPO_ZIP and $REPO_XML"
