#!/system/bin/sh
# Post-fs-data: apply saved QS snapshot blur properties before zygote & com.android.systemui start.

case "$0" in
    */*) MODDIR=${0%/*} ;;
    *) MODDIR=. ;;
esac
MODDIR=$(cd "$MODDIR" 2>/dev/null && pwd) || MODDIR=/data/adb/modules/yunluo_hyperos4_snapshot_blur
. "$MODDIR/common.sh"

ensure_default_config
if apply_props; then
    _boot=$(current_boot_id)
    _sig=$(live_signature)
    record_applied_state "BOOT:${_boot}" "$_sig" || true
fi
