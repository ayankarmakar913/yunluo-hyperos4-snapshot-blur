#!/system/bin/sh
# Late-start service: install CLI wrapper & LSPosed APK, bind boot state to SystemUI PID, and verify props.

case "$0" in
    */*) MODDIR=${0%/*} ;;
    *) MODDIR=. ;;
esac
MODDIR=$(cd "$MODDIR" 2>/dev/null && pwd) || MODDIR=/data/adb/modules/yunluo_hyperos4_snapshot_blur
. "$MODDIR/common.sh"

install_wrapper
ensure_default_config

# Wait for Android boot_completed (up to 60s).
_i=0
while [ "$_i" -lt 30 ]; do
    [ "$($ANDROID_GETPROP sys.boot_completed 2>/dev/null)" = "1" ] && break
    sleep 2
    _i=$((_i + 1))
done

# Ensure bundled LSPosed module APK is installed/updated (user only needs to enable it once in LSPosed).
ensure_apk_installed 0 || true

# Wait briefly for com.android.systemui to spawn (up to 20s).
_i=0
while [ "$_i" -lt 10 ]; do
    [ -n "$(sysui_pid)" ] && break
    sleep 2
    _i=$((_i + 1))
done

bind_boot_applied_state

# Sync props to current policy + Advanced Textures state; restart SystemUI only if hook state doesn't match.
_des=$(desired_signature)
_live=$(live_signature)
if [ "$_des" != "$_live" ]; then
    log "Syncing props after boot (desired=$_des live=$_live)"
    apply_props || true
fi

_spid=$(sysui_pid)
_eff=$(effective_snapshot_enabled)

_hook_line=""
if [ -n "$_spid" ]; then
    _hook_line=$(_timeout_run 3 "$ANDROID_DUMPSYS" activity service com.android.systemui/.SystemUIService </dev/null 2>/dev/null \
        | grep -m 1 '\[YunluoSnapshotBlur\]' || true)
fi

if [ "$_eff" = "1" ]; then
    if [ "$_des" = "$_live" ] && [ -n "$_hook_line" ] \
        && [ "$(_extract_kv "$_hook_line" "screenshotBlur")" = "true" ] \
        && [ "$(_extract_kv "$_hook_line" "policy")" = "$SNAPSHOT_BLUR" ]; then
        record_applied_state "PID:$_spid" "$_des" || true
    else
        log "Restarting SystemUI to arm snapshot blur (policy=$SNAPSHOT_BLUR eff=$_eff)"
        restart_systemui || true
    fi
else
    if [ "$_des" = "$_live" ] && [ -z "$_hook_line" ]; then
        record_applied_state "PID:$_spid" "$_des" || true
    else
        log "Restarting SystemUI to ensure zero-touch live mode (policy=$SNAPSHOT_BLUR eff=$_eff)"
        restart_systemui || true
    fi
fi
