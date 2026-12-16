#!/usr/bin/env sh
set -eu

APP_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_DIR=$(CDPATH= cd -- "$APP_DIR/.." && pwd)
OUT_APK="${1:-$REPO_DIR/module/apk/YunluoSnapshotBlur.apk}"
BUILD_DIR="$APP_DIR/.build"
KEYSTORE="$APP_DIR/keystore/yunluo_snapshot.p12"
KEY_ALIAS="yunluo_snapshot"
KEY_PASS="yunluo2026"

FRAMEWORK_RES="/system/framework/framework-res.apk"
[ -f "$FRAMEWORK_RES" ] || {
    echo "ERROR: missing $FRAMEWORK_RES" >&2
    exit 1
}

for _tool in aapt2 javac d8 apksigner keytool; do
    command -v "$_tool" >/dev/null 2>&1 || {
        echo "ERROR: required tool '$_tool' not found in PATH" >&2
        exit 1
    }
done

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/res_flat" "$BUILD_DIR/gen" "$BUILD_DIR/stubs" \
         "$BUILD_DIR/classes" "$BUILD_DIR/dex" "$BUILD_DIR/tools" \
         "$(dirname -- "$KEYSTORE")" "$(dirname -- "$OUT_APK")"

if [ ! -f "$KEYSTORE" ]; then
    keytool -genkeypair -v \
        -keystore "$KEYSTORE" \
        -storetype PKCS12 \
        -storepass "$KEY_PASS" \
        -alias "$KEY_ALIAS" \
        -keypass "$KEY_PASS" \
        -keyalg RSA \
        -keysize 2048 \
        -validity 10000 \
        -dname "CN=Yunluo Snapshot Blur, OU=HyperOS4, O=Yunluo, L=Device, S=Android, C=US" >/dev/null 2>&1
fi

echo "[1/6] Compiling resources with aapt2..."
aapt2 compile --dir "$APP_DIR/res" -o "$BUILD_DIR/res_flat/res.zip"
aapt2 link \
    -o "$BUILD_DIR/base.apk" \
    --manifest "$APP_DIR/AndroidManifest.xml" \
    -I "$FRAMEWORK_RES" \
    --java "$BUILD_DIR/gen" \
    "$BUILD_DIR/res_flat/res.zip"

echo "[2/6] Compiling compileOnly stubs..."
# shellcheck disable=SC2046
javac --release 17 -d "$BUILD_DIR/stubs" $(find "$APP_DIR/src_stubs" -type f -name '*.java')

echo "[3/6] Compiling module sources..."
# shellcheck disable=SC2046
javac --release 17 -cp "$BUILD_DIR/stubs" -d "$BUILD_DIR/classes" \
    $(find "$APP_DIR/src" "$BUILD_DIR/gen" -type f -name '*.java')

echo "[4/6] Translating classes to DEX (excluding stubs)..."
# shellcheck disable=SC2046
d8 --min-api 34 --release --output "$BUILD_DIR/dex" \
    $(find "$BUILD_DIR/classes" -type f -name '*.class')

[ -f "$BUILD_DIR/dex/classes.dex" ] || {
    echo "ERROR: d8 did not produce classes.dex" >&2
    exit 1
}

echo "[5/6] Repacking and 4-byte aligning APK..."
javac --release 17 -d "$BUILD_DIR/tools" "$APP_DIR/tools/ApkPacker.java"
java -cp "$BUILD_DIR/tools" ApkPacker \
    "$BUILD_DIR/base.apk" \
    "$BUILD_DIR/unaligned_signed_ready.apk" \
    "classes.dex" "$BUILD_DIR/dex/classes.dex" \
    "assets/xposed_init" "$APP_DIR/assets/xposed_init"

echo "[6/6] Signing APK..."
rm -f "$OUT_APK" "${OUT_APK}.idsig"
apksigner sign \
    --ks "$KEYSTORE" \
    --ks-type PKCS12 \
    --ks-pass "pass:$KEY_PASS" \
    --ks-key-alias "$KEY_ALIAS" \
    --key-pass "pass:$KEY_PASS" \
    --min-sdk-version 34 \
    --v2-signing-enabled true \
    --v3-signing-enabled true \
    --v4-signing-enabled false \
    --out "$OUT_APK" \
    "$BUILD_DIR/unaligned_signed_ready.apk"

apksigner verify --verbose "$OUT_APK" >/dev/null
rm -rf "$BUILD_DIR"

echo "Built APK: $OUT_APK"
