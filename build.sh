#!/usr/bin/env sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
MOD_DIR="$ROOT_DIR/module"
DIST_DIR="$ROOT_DIR/dist"
STAGE_DIR="$ROOT_DIR/.stage_build"

VER=$(grep '^version=' "$MOD_DIR/module.prop" | head -n 1 | cut -d= -f2)
ZIP_NAME="yunluo_hyperos4_snapshot_blur-${VER}.zip"
OUT_ZIP="$DIST_DIR/$ZIP_NAME"

if ! command -v zip >/dev/null 2>&1; then
    echo "Error: 'zip' binary not found." >&2
    exit 1
fi

if [ -x "$ROOT_DIR/lsposed-app/build_apk.sh" ] || [ -f "$ROOT_DIR/lsposed-app/build_apk.sh" ]; then
    sh "$ROOT_DIR/lsposed-app/build_apk.sh" "$MOD_DIR/apk/YunluoSnapshotBlur.apk"
fi

rm -rf "$STAGE_DIR" "$DIST_DIR"
mkdir -p "$STAGE_DIR" "$DIST_DIR"

cp -R "$MOD_DIR"/. "$STAGE_DIR"/
[ -f "$ROOT_DIR/README.md" ] && cp "$ROOT_DIR/README.md" "$STAGE_DIR/README.md"
[ -f "$ROOT_DIR/LICENSE" ] && cp "$ROOT_DIR/LICENSE" "$STAGE_DIR/LICENSE"

find "$STAGE_DIR" -type d -exec chmod 0755 {} +
find "$STAGE_DIR" -type f -exec chmod 0644 {} +
for _f in action.sh common.sh customize.sh post-fs-data.sh service.sh uninstall.sh; do
    [ -f "$STAGE_DIR/$_f" ] && chmod 0755 "$STAGE_DIR/$_f"
done

(
    cd "$STAGE_DIR"
    zip -9qr "$OUT_ZIP" . -x '*.git*' '*.DS_Store'
)

rm -rf "$STAGE_DIR"

if command -v sha256sum >/dev/null 2>&1; then
    (cd "$DIST_DIR" && sha256sum "$ZIP_NAME" > SHA256SUMS.txt)
fi

echo "Built: $OUT_ZIP"
