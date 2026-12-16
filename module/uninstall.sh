#!/system/bin/sh
# Cleanup on module uninstall: restore properties, uninstall bundled LSPosed APK, and remove state files.

case "$0" in
    */*) MODDIR=${0%/*} ;;
    *) MODDIR=. ;;
esac
MODDIR=$(cd "$MODDIR" 2>/dev/null && pwd) || MODDIR=/data/adb/modules/yunluo_hyperos4_snapshot_blur
. "$MODDIR/common.sh"

clear_props || true
_timeout_run 10 "$ANDROID_PM" uninstall --user 0 "$APK_PKG" </dev/null >/dev/null 2>&1 || true
rm -rf "$STATE_DIR" 2>/dev/null || true
rm -f "$WRAPPER_BIN" 2>/dev/null || true
