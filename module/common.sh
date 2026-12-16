#!/system/bin/sh
# Shared helpers for HyperOS 4 QS Snapshot Blur (Redmi Pad yunluo, Android 17).

SELF=$0
if command -v readlink >/dev/null 2>&1; then
    _resolved=$(readlink -f "$SELF" 2>/dev/null) && [ -n "$_resolved" ] && SELF=$_resolved
fi
MODDIR=${MODDIR:-$(dirname "$SELF")}
case "$MODDIR" in
    /*) ;;
    *) MODDIR=$(cd "$MODDIR" 2>/dev/null && pwd) || MODDIR=/data/adb/modules/yunluo_hyperos4_snapshot_blur ;;
esac

MOD_ID="yunluo_hyperos4_snapshot_blur"
STATE_DIR="/data/adb/yunluo_snapshot_blur"
CONFIG_FILE="$STATE_DIR/config.env"
APPLIED_FILE="$STATE_DIR/applied.state"
LOG_FILE="$STATE_DIR/module.log"
WRAPPER_BIN="/data/adb/yunluo-snapshot-blur"

APK_PKG="io.github.yunluo.snapshotblur"
APK_VERSION_CODE=203
APK_FILE="$MODDIR/apk/YunluoSnapshotBlur.apk"

PROP_POLICY="debug.sysui.screenshot_blur.policy"
PROP_BLUR="debug.sysui.screenshot_blur"
PROP_SCALE="debug.sysui.screenshot_blur.scale"
PROP_RATIO="debug.sysui.screenshot_blur.ratio"
PROP_BG="debug.sysui.screenshot_blur.capture_in_bg"
PROP_ENGINE="debug.sysui.screenshot_blur.engine"
PROP_QS_LIVE="debug.sysui.screenshot_blur.qs_live"

PROP_Y_POLICY="debug.yunluo.snapshot_blur.policy"
PROP_Y_SCALE="debug.yunluo.snapshot_blur.scale"
PROP_Y_RATIO="debug.yunluo.snapshot_blur.ratio"
PROP_Y_BG="debug.yunluo.snapshot_blur.capture_in_bg"
PROP_Y_ENGINE="debug.yunluo.snapshot_blur.engine"
PROP_Y_QS_LIVE="debug.yunluo.snapshot_blur.qs_live"
PROP_Y_DIM="debug.yunluo.snapshot_blur.dim"
PROP_Y_SAT="debug.yunluo.snapshot_blur.sat"
PROP_Y_BRIGHT="debug.yunluo.snapshot_blur.bright"
PROP_Y_CONTRAST="debug.yunluo.snapshot_blur.contrast"

DEFAULT_SNAPSHOT_BLUR="auto"
DEFAULT_BLUR_SCALE=1
DEFAULT_BLUR_RATIO=60
DEFAULT_CAPTURE_IN_BG=0
DEFAULT_BLUR_ENGINE="render_effect"
DEFAULT_QS_LIVE=0
DEFAULT_BLUR_DIM=30
DEFAULT_BLUR_SAT=100
DEFAULT_BLUR_BRIGHT=100
DEFAULT_BLUR_CONTRAST=100

PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/data/adb/magisk:/debug_ramdisk:/system/bin:$PATH"

ANDROID_GETPROP="/system/bin/getprop"
ANDROID_DUMPSYS="/system/bin/dumpsys"
ANDROID_PM="/system/bin/pm"
ANDROID_AM="/system/bin/am"

_trim_log() {
    [ -f "$LOG_FILE" ] || return 0
    _sz=$(wc -c < "$LOG_FILE" 2>/dev/null || echo 0)
    if [ "${_sz:-0}" -gt 131072 ] 2>/dev/null; then
        tail -n 150 "$LOG_FILE" > "${LOG_FILE}.tmp" 2>/dev/null \
            && mv -f "${LOG_FILE}.tmp" "$LOG_FILE" 2>/dev/null \
            || : > "$LOG_FILE"
    fi
}

log() {
    mkdir -p "$STATE_DIR" 2>/dev/null || true
    _trim_log
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_FILE" 2>/dev/null || true
}

_timeout_run() {
    _t="$1"; shift
    if [ -x /system/bin/timeout ]; then
        /system/bin/timeout "$_t" "$@"
    else
        "$@"
    fi
}

resetprop_bin() {
    command -v resetprop >/dev/null 2>&1 && { command -v resetprop; return 0; }
    for _p in /data/adb/ksu/bin/resetprop /data/adb/ap/bin/resetprop /data/adb/magisk/resetprop /debug_ramdisk/resetprop; do
        [ -x "$_p" ] && { echo "$_p"; return 0; }
    done
    return 1
}

set_prop() {
    "$_rp" "$1" "$2" 2>/dev/null || "$_rp" -n "$1" "$2" 2>/dev/null || true
}

delete_prop() {
    "$_rp" --delete "$1" 2>/dev/null || true
}

_is_uint() {
    case "$1" in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
    esac
}

sanitize_config() {
    case "${SNAPSHOT_BLUR:-}" in
        0|false|off|live) SNAPSHOT_BLUR="0" ;;
        1|true|on|always|snapshot) SNAPSHOT_BLUR="1" ;;
        *) SNAPSHOT_BLUR="auto" ;;
    esac

    if ! _is_uint "${BLUR_SCALE:-}" || [ "$BLUR_SCALE" -lt 1 ] || [ "$BLUR_SCALE" -gt 8 ]; then
        BLUR_SCALE=$DEFAULT_BLUR_SCALE
    fi

    if ! _is_uint "${BLUR_RATIO:-}" || [ "$BLUR_RATIO" -lt 0 ] || [ "$BLUR_RATIO" -gt 300 ]; then
        BLUR_RATIO=$DEFAULT_BLUR_RATIO
    fi

    case "${CAPTURE_IN_BG:-}" in
        1|true|on) CAPTURE_IN_BG=1 ;;
        *) CAPTURE_IN_BG=0 ;;
    esac

    case "${BLUR_ENGINE:-}" in
        sf|SF|surfaceflinger) BLUR_ENGINE="sf" ;;
        *) BLUR_ENGINE="render_effect" ;;
    esac

    case "${QS_LIVE:-}" in
        1|true|on) QS_LIVE=1 ;;
        *) QS_LIVE=0 ;;
    esac

    if ! _is_uint "${BLUR_DIM:-}" || [ "$BLUR_DIM" -lt 0 ] || [ "$BLUR_DIM" -gt 80 ]; then
        BLUR_DIM=$DEFAULT_BLUR_DIM
    fi
    if ! _is_uint "${BLUR_SAT:-}" || [ "$BLUR_SAT" -lt 50 ] || [ "$BLUR_SAT" -gt 200 ]; then
        BLUR_SAT=$DEFAULT_BLUR_SAT
    fi
    if ! _is_uint "${BLUR_BRIGHT:-}" || [ "$BLUR_BRIGHT" -lt 50 ] || [ "$BLUR_BRIGHT" -gt 150 ]; then
        BLUR_BRIGHT=$DEFAULT_BLUR_BRIGHT
    fi
    if ! _is_uint "${BLUR_CONTRAST:-}" || [ "$BLUR_CONTRAST" -lt 50 ] || [ "$BLUR_CONTRAST" -gt 150 ]; then
        BLUR_CONTRAST=$DEFAULT_BLUR_CONTRAST
    fi
}

load_config() {
    SNAPSHOT_BLUR=$DEFAULT_SNAPSHOT_BLUR
    BLUR_SCALE=$DEFAULT_BLUR_SCALE
    BLUR_RATIO=$DEFAULT_BLUR_RATIO
    CAPTURE_IN_BG=$DEFAULT_CAPTURE_IN_BG
    BLUR_ENGINE=$DEFAULT_BLUR_ENGINE
    QS_LIVE=$DEFAULT_QS_LIVE
    BLUR_DIM=$DEFAULT_BLUR_DIM
    BLUR_SAT=$DEFAULT_BLUR_SAT
    BLUR_BRIGHT=$DEFAULT_BLUR_BRIGHT
    BLUR_CONTRAST=$DEFAULT_BLUR_CONTRAST

    if [ -f "$CONFIG_FILE" ]; then
        while IFS='=' read -r _k _v; do
            case "$_k" in
                ''|'#'*) continue ;;
                SNAPSHOT_BLUR) SNAPSHOT_BLUR=$_v ;;
                BLUR_SCALE) BLUR_SCALE=$_v ;;
                BLUR_RATIO) BLUR_RATIO=$_v ;;
                CAPTURE_IN_BG) CAPTURE_IN_BG=$_v ;;
                BLUR_ENGINE) BLUR_ENGINE=$_v ;;
                QS_LIVE) QS_LIVE=$_v ;;
                BLUR_DIM) BLUR_DIM=$_v ;;
                BLUR_SAT) BLUR_SAT=$_v ;;
                BLUR_BRIGHT) BLUR_BRIGHT=$_v ;;
                BLUR_CONTRAST) BLUR_CONTRAST=$_v ;;
            esac
        done < "$CONFIG_FILE"
    fi
    sanitize_config
}

save_config() {
    sanitize_config
    mkdir -p "$STATE_DIR" 2>/dev/null || return 1
    cat <<EOF > "${CONFIG_FILE}.tmp"
# yunluo HyperOS 4 Snapshot Blur config
SNAPSHOT_BLUR=$SNAPSHOT_BLUR
BLUR_SCALE=$BLUR_SCALE
BLUR_RATIO=$BLUR_RATIO
CAPTURE_IN_BG=$CAPTURE_IN_BG
BLUR_ENGINE=$BLUR_ENGINE
QS_LIVE=$QS_LIVE
BLUR_DIM=$BLUR_DIM
BLUR_SAT=$BLUR_SAT
BLUR_BRIGHT=$BLUR_BRIGHT
BLUR_CONTRAST=$BLUR_CONTRAST
EOF
    chmod 0644 "${CONFIG_FILE}.tmp" 2>/dev/null || true
    mv -f "${CONFIG_FILE}.tmp" "$CONFIG_FILE"
}

ensure_default_config() {
    if [ ! -f "$CONFIG_FILE" ]; then
        SNAPSHOT_BLUR=$DEFAULT_SNAPSHOT_BLUR
        BLUR_SCALE=$DEFAULT_BLUR_SCALE
        BLUR_RATIO=$DEFAULT_BLUR_RATIO
        CAPTURE_IN_BG=$DEFAULT_CAPTURE_IN_BG
        BLUR_ENGINE=$DEFAULT_BLUR_ENGINE
        QS_LIVE=$DEFAULT_QS_LIVE
        BLUR_DIM=$DEFAULT_BLUR_DIM
        BLUR_SAT=$DEFAULT_BLUR_SAT
        BLUR_BRIGHT=$DEFAULT_BLUR_BRIGHT
        BLUR_CONTRAST=$DEFAULT_BLUR_CONTRAST
        save_config
    fi
}

install_wrapper() {
    mkdir -p /data/adb 2>/dev/null || return 1
    cat <<'EOF' > "$WRAPPER_BIN"
#!/system/bin/sh
if [ -f /data/adb/modules/yunluo_hyperos4_snapshot_blur/update ] && [ -f /data/adb/modules_update/yunluo_hyperos4_snapshot_blur/action.sh ]; then
    exec /system/bin/sh /data/adb/modules_update/yunluo_hyperos4_snapshot_blur/action.sh "$@"
elif [ -f /data/adb/modules/yunluo_hyperos4_snapshot_blur/action.sh ]; then
    exec /system/bin/sh /data/adb/modules/yunluo_hyperos4_snapshot_blur/action.sh "$@"
elif [ -f /data/adb/modules_update/yunluo_hyperos4_snapshot_blur/action.sh ]; then
    exec /system/bin/sh /data/adb/modules_update/yunluo_hyperos4_snapshot_blur/action.sh "$@"
fi
echo "yunluo_hyperos4_snapshot_blur module not found." >&2
exit 1
EOF
    chmod 0755 "$WRAPPER_BIN" 2>/dev/null || true
}

adv_textures_state() {
    _adv=$(_timeout_run 3 /system/bin/settings get secure background_blur_enable </dev/null 2>/dev/null | tr -d '\r\n ')
    case "$_adv" in
        1) echo "1" ;;
        0) echo "0" ;;
        *) echo "unknown" ;;
    esac
}

effective_snapshot_enabled() {
    case "${1:-$SNAPSHOT_BLUR}" in
        1) echo "1" ;;
        0) echo "0" ;;
        *)
            if [ "$(adv_textures_state)" = "1" ]; then
                echo "0"
            else
                echo "1"
            fi
            ;;
    esac
}

desired_signature() {
    load_config
    _eff=$(effective_snapshot_enabled)
    _exp_blur="unset"
    [ "$SNAPSHOT_BLUR" = "1" ] && _exp_blur="-1"
    if [ "$_eff" = "1" ]; then
        printf '%s|%s|%s|%s|%s|%s|%s\n' "$SNAPSHOT_BLUR" "$_exp_blur" "$BLUR_SCALE" "$BLUR_RATIO" "$CAPTURE_IN_BG" "$BLUR_ENGINE" "$QS_LIVE"
    else
        printf '%s|%s|%s|%s|%s|%s|%s\n' "$SNAPSHOT_BLUR" "$_exp_blur" "$BLUR_SCALE" "$BLUR_RATIO" "$CAPTURE_IN_BG" "$BLUR_ENGINE" "$QS_LIVE"
    fi
}

live_signature() {
    _p=$($ANDROID_GETPROP "$PROP_Y_POLICY" 2>/dev/null)
    [ -z "$_p" ] && _p=$($ANDROID_GETPROP "$PROP_POLICY" 2>/dev/null)
    [ -z "$_p" ] && _p="$DEFAULT_SNAPSHOT_BLUR"

    _b=$($ANDROID_GETPROP "$PROP_BLUR" 2>/dev/null)
    [ -z "$_b" ] && _b="unset"

    _s=$($ANDROID_GETPROP "$PROP_Y_SCALE" 2>/dev/null)
    [ -z "$_s" ] && _s="$DEFAULT_BLUR_SCALE"

    _r=$($ANDROID_GETPROP "$PROP_Y_RATIO" 2>/dev/null)
    [ -z "$_r" ] && _r="$DEFAULT_BLUR_RATIO"

    _g=$($ANDROID_GETPROP "$PROP_Y_BG" 2>/dev/null)
    [ -z "$_g" ] && _g="$DEFAULT_CAPTURE_IN_BG"

    _e=$($ANDROID_GETPROP "$PROP_Y_ENGINE" 2>/dev/null)
    [ -z "$_e" ] && _e="$DEFAULT_BLUR_ENGINE"

    _q=$($ANDROID_GETPROP "$PROP_Y_QS_LIVE" 2>/dev/null)
    [ -z "$_q" ] && _q="$DEFAULT_QS_LIVE"

    printf '%s|%s|%s|%s|%s|%s|%s\n' "$_p" "$_b" "$_s" "$_r" "$_g" "$_e" "$_q"
}

_clear_sysui_props() {
    delete_prop "$PROP_POLICY"
    delete_prop "$PROP_BLUR"
    delete_prop "$PROP_SCALE"
    delete_prop "$PROP_RATIO"
    delete_prop "$PROP_BG"
    delete_prop "$PROP_ENGINE"
    delete_prop "$PROP_QS_LIVE"
}

_sync_yunluo_pref_props() {
    if [ "$SNAPSHOT_BLUR" = "$DEFAULT_SNAPSHOT_BLUR" ]; then
        delete_prop "$PROP_Y_POLICY"
    else
        set_prop "$PROP_Y_POLICY" "$SNAPSHOT_BLUR"
    fi
    if [ "$BLUR_SCALE" = "$DEFAULT_BLUR_SCALE" ]; then
        delete_prop "$PROP_Y_SCALE"
    else
        set_prop "$PROP_Y_SCALE" "$BLUR_SCALE"
    fi
    if [ "$BLUR_RATIO" = "$DEFAULT_BLUR_RATIO" ]; then
        delete_prop "$PROP_Y_RATIO"
    else
        set_prop "$PROP_Y_RATIO" "$BLUR_RATIO"
    fi
    if [ "$CAPTURE_IN_BG" = "$DEFAULT_CAPTURE_IN_BG" ]; then
        delete_prop "$PROP_Y_BG"
    else
        set_prop "$PROP_Y_BG" "$CAPTURE_IN_BG"
    fi
    if [ "$BLUR_ENGINE" = "$DEFAULT_BLUR_ENGINE" ]; then
        delete_prop "$PROP_Y_ENGINE"
    else
        set_prop "$PROP_Y_ENGINE" "$BLUR_ENGINE"
    fi
    if [ "$QS_LIVE" = "$DEFAULT_QS_LIVE" ]; then
        delete_prop "$PROP_Y_QS_LIVE"
    else
        set_prop "$PROP_Y_QS_LIVE" "$QS_LIVE"
    fi
    if [ "$BLUR_DIM" = "$DEFAULT_BLUR_DIM" ]; then
        delete_prop "$PROP_Y_DIM"
    else
        set_prop "$PROP_Y_DIM" "$BLUR_DIM"
    fi
    if [ "$BLUR_SAT" = "$DEFAULT_BLUR_SAT" ]; then
        delete_prop "$PROP_Y_SAT"
    else
        set_prop "$PROP_Y_SAT" "$BLUR_SAT"
    fi
    if [ "$BLUR_BRIGHT" = "$DEFAULT_BLUR_BRIGHT" ]; then
        delete_prop "$PROP_Y_BRIGHT"
    else
        set_prop "$PROP_Y_BRIGHT" "$BLUR_BRIGHT"
    fi
    if [ "$BLUR_CONTRAST" = "$DEFAULT_BLUR_CONTRAST" ]; then
        delete_prop "$PROP_Y_CONTRAST"
    else
        set_prop "$PROP_Y_CONTRAST" "$BLUR_CONTRAST"
    fi
}

apply_props() {
    load_config
    _rp=$(resetprop_bin) || {
        log "ERROR: resetprop binary not found"
        return 1
    }

    _sync_yunluo_pref_props
    _eff=$(effective_snapshot_enabled)

    if [ "$SNAPSHOT_BLUR" = "1" ]; then
        # Explicit Always-Snapshot policy sets SystemUI's native debug prop too.
        set_prop "$PROP_POLICY" "1"
        set_prop "$PROP_BLUR" "-1"
        set_prop "$PROP_SCALE" "$BLUR_SCALE"
        set_prop "$PROP_RATIO" "$BLUR_RATIO"
        if [ "$CAPTURE_IN_BG" = "1" ]; then
            set_prop "$PROP_BG" "true"
        else
            set_prop "$PROP_BG" "false"
        fi
        set_prop "$PROP_ENGINE" "$BLUR_ENGINE"
        set_prop "$PROP_QS_LIVE" "$QS_LIVE"
        log "Applied props: policy=1 eff=snapshot ($PROP_BLUR=-1 scale=$BLUR_SCALE ratio=$BLUR_RATIO bg=$CAPTURE_IN_BG engine=$BLUR_ENGINE qs_live=$QS_LIVE)"
    else
        # Auto & Live (0) never leave debug.sysui.screenshot_blur* set in global properties,
        # so toggling Advanced Textures ON restarts SystemUI into pure untouched stock state.
        _clear_sysui_props
        log "Applied props: policy=$SNAPSHOT_BLUR eff=$_eff (debug.sysui.screenshot_blur* cleared)"
    fi
    return 0
}

clear_props() {
    _rp=$(resetprop_bin) || return 1
    _clear_sysui_props
    delete_prop "$PROP_Y_POLICY"
    delete_prop "$PROP_Y_SCALE"
    delete_prop "$PROP_Y_RATIO"
    delete_prop "$PROP_Y_BG"
    delete_prop "$PROP_Y_ENGINE"
    delete_prop "$PROP_Y_QS_LIVE"
    log "Cleared all screenshot/snapshot blur properties"
}

lsposed_present() {
    [ -d /data/adb/lspd ] && return 0
    for _m in /data/adb/modules/*lsposed*; do
        if [ -d "$_m" ] && [ ! -f "$_m/disable" ] && [ ! -f "$_m/remove" ]; then
            return 0
        fi
    done
    return 1
}

apk_installed_path() {
    _timeout_run 4 "$ANDROID_PM" path "$APK_PKG" </dev/null 2>/dev/null \
        | sed -n 's/^package://p' | head -n 1
}

apk_installed_version_code() {
    _timeout_run 4 "$ANDROID_DUMPSYS" package "$APK_PKG" </dev/null 2>/dev/null \
        | sed -n 's/.*versionCode=\([0-9][0-9]*\).*/\1/p' | head -n 1
}

ensure_vector_scope() {
    [ -x /data/adb/lspd/cli ] || return 0
    _timeout_run 6 /system/bin/sh /data/adb/lspd/cli modules enable "$APK_PKG" </dev/null >/dev/null 2>&1 || true
    _timeout_run 6 /system/bin/sh /data/adb/lspd/cli scope set "$APK_PKG" "com.android.systemui/0" </dev/null >/dev/null 2>&1 || true
    log "Configured Vector/LSPosed module & scope for $APK_PKG"
}

ensure_apk_installed() {
    _force=${1:-0}
    if [ ! -f "$APK_FILE" ]; then
        log "WARNING: bundled LSPosed APK missing at $APK_FILE"
        return 1
    fi

    _cur_path=$(apk_installed_path)
    _cur_vc=$(apk_installed_version_code)
    if [ "$_force" != "1" ] && [ -n "$_cur_path" ] && _is_uint "$_cur_vc" && [ "$_cur_vc" -ge "$APK_VERSION_CODE" ]; then
        ensure_vector_scope
        return 0
    fi

    _tmp_apk="/data/local/tmp/YunluoSnapshotBlur.apk"
    _res=""
    if cp -f "$APK_FILE" "$_tmp_apk" 2>/dev/null; then
        chmod 0644 "$_tmp_apk" 2>/dev/null || true
        command -v chcon >/dev/null 2>&1 && chcon u:object_r:shell_data_file:s0 "$_tmp_apk" 2>/dev/null || true
        _res=$(_timeout_run 25 "$ANDROID_PM" install -r --user 0 "$_tmp_apk" </dev/null 2>&1 || true)
        rm -f "$_tmp_apk" 2>/dev/null || true
    fi

    case "$_res" in
        *Success*)
            log "Installed/updated $APK_PKG (vc=$APK_VERSION_CODE) via tmp apk"
            ensure_vector_scope
            return 0
            ;;
    esac

    _sz=$(wc -c < "$APK_FILE" 2>/dev/null | tr -d ' ')
    if _is_uint "$_sz" && [ "$_sz" -gt 0 ]; then
        _res=$(_timeout_run 25 "$ANDROID_PM" install -r --user 0 -S "$_sz" < "$APK_FILE" 2>&1 || true)
        case "$_res" in
            *Success*)
                log "Installed/updated $APK_PKG (vc=$APK_VERSION_CODE) via stream"
                ensure_vector_scope
                return 0
                ;;
        esac
    fi

    log "WARNING: failed installing $APK_PKG: ${_res:-unknown}"
    return 1
}

open_lsposed_manager() {
    _out=""
    _out=$(_timeout_run 5 "$ANDROID_AM" start -n org.lsposed.manager/.ui.activity.MainActivity </dev/null 2>&1 || true)
    case "$_out" in
        *Error*|*Exception*|*"does not exist"*)
            _out=$(_timeout_run 5 "$ANDROID_AM" start -a android.intent.action.MAIN -c org.lsposed.manager.LAUNCH_MANAGER </dev/null 2>&1 || true)
            ;;
        *)
            return 0
            ;;
    esac
    case "$_out" in
        *Error*|*Exception*|*"not found"*|*"does not exist"*)
            _out=$(_timeout_run 5 "$ANDROID_AM" broadcast -a android.telephony.action.SECRET_CODE -d android_secret_code://5776733 </dev/null 2>&1 || true)
            ;;
        *)
            return 0
            ;;
    esac
    echo "$_out"
}

sysui_pid() {
    pidof com.android.systemui 2>/dev/null | awk '{print $1}'
}

current_boot_id() {
    cat /proc/sys/kernel/random/boot_id 2>/dev/null | tr -d '\n\r '
}

record_applied_state() {
    _tag="$1"
    _sig="$2"
    mkdir -p "$STATE_DIR" 2>/dev/null || return 1
    printf '%s|%s\n' "$_tag" "$_sig" > "$APPLIED_FILE"
}

bind_boot_applied_state() {
    [ -f "$APPLIED_FILE" ] || return 0
    _line=$(cat "$APPLIED_FILE" 2>/dev/null)
    _boot=$(current_boot_id)
    case "$_line" in
        "BOOT:${_boot}|"*)
            _spid=$(sysui_pid)
            if [ -n "$_spid" ]; then
                _rest=$(printf '%s\n' "$_line" | cut -d'|' -f2-)
                record_applied_state "PID:$_spid" "$_rest"
            fi
            ;;
    esac
}

restart_systemui() {
    _old_pid=$(sysui_pid)
    if [ -z "$_old_pid" ]; then
        log "restart_systemui: com.android.systemui not running; waiting for launch"
    else
        log "Restarting com.android.systemui (old pid=$_old_pid)"
        kill "$_old_pid" 2>/dev/null || true
        _i=0
        while [ "$_i" -lt 3 ]; do
            _cur=$(sysui_pid)
            if [ -z "$_cur" ] || [ "$_cur" != "$_old_pid" ]; then
                break
            fi
            sleep 1
            _i=$((_i + 1))
        done
        _cur=$(sysui_pid)
        if [ -n "$_cur" ] && [ "$_cur" = "$_old_pid" ]; then
            kill -9 "$_old_pid" 2>/dev/null || killall -9 com.android.systemui 2>/dev/null || true
        fi
    fi

    _new_pid=""
    _i=0
    while [ "$_i" -lt 10 ]; do
        _cand=$(sysui_pid)
        if [ -n "$_cand" ] && [ "$_cand" != "$_old_pid" ]; then
            _new_pid=$_cand
            break
        fi
        sleep 1
        _i=$((_i + 1))
    done

    if [ -n "$_new_pid" ]; then
        _i=0
        while [ "$_i" -lt 5 ]; do
            sleep 1
            _chk=$(_timeout_run 2 "$ANDROID_DUMPSYS" activity service com.android.systemui/.SystemUIService </dev/null 2>/dev/null \
                | grep -m 1 'ShadeBlurController state:' || true)
            [ -n "$_chk" ] && break
            _i=$((_i + 1))
        done
        _live=$(live_signature)
        record_applied_state "PID:$_new_pid" "$_live"
        log "com.android.systemui restarted cleanly (new pid=$_new_pid sig=$_live)"
        return 0
    fi

    log "WARNING: timed out waiting for com.android.systemui respawn"
    return 1
}

vector_module_enabled() {
    [ -x /data/adb/lspd/cli ] || return 1
    _timeout_run 6 /system/bin/sh /data/adb/lspd/cli modules ls </dev/null 2>/dev/null \
        | grep -E "^${APK_PKG}[[:space:]].*enabled" >/dev/null 2>&1
}

vector_scope_has_sysui() {
    [ -x /data/adb/lspd/cli ] || return 1
    _timeout_run 6 /system/bin/sh /data/adb/lspd/cli scope ls "$APK_PKG" </dev/null 2>/dev/null \
        | grep -E '^com\.android\.systemui([[:space:]]|$)' >/dev/null 2>&1
}

compute_sync_state() {
    _spid=$(sysui_pid)
    _live=$(live_signature)
    _des=$(desired_signature)

    [ -z "$_spid" ] && { echo "sysui_stopped"; return 0; }

    if [ "$_live" != "$_des" ]; then
        echo "unsaved_or_prop_mismatch"
        return 0
    fi

    _hook_line_arg=${1:-}
    _eff=$(effective_snapshot_enabled)

    if [ "$_eff" = "1" ]; then
        if [ -n "$_hook_line_arg" ]; then
            _hk_pol=$(_extract_kv "$_hook_line_arg" "policy")
            _hk_sb=$(_extract_kv "$_hook_line_arg" "screenshotBlur")
            _hk_eng=$(_extract_kv "$_hook_line_arg" "engine")
            _hk_ql=$(_extract_kv "$_hook_line_arg" "qs_live")
            if [ "$_hk_pol" = "$SNAPSHOT_BLUR" ] && [ "$_hk_sb" = "true" ] && [ "$_hk_eng" = "$BLUR_ENGINE" ] && [ "$_hk_ql" = "$QS_LIVE" ]; then
                record_applied_state "PID:$_spid" "$_des"
                echo "synced"
                return 0
            fi
            echo "pending_restart"
            return 0
        fi
    else
        if [ -n "$_hook_line_arg" ]; then
            # Snapshot hooks are still active in SystemUI even though Live / zero-touch is expected.
            echo "pending_restart"
            return 0
        fi
        record_applied_state "PID:$_spid" "$_des"
        echo "synced"
        return 0
    fi

    [ -f "$APPLIED_FILE" ] || { echo "unknown"; return 0; }

    _rec=$(cat "$APPLIED_FILE" 2>/dev/null)
    _rec_tag=$(printf '%s\n' "$_rec" | cut -d'|' -f1)
    _rec_sig=$(printf '%s\n' "$_rec" | cut -d'|' -f2-)
    _boot=$(current_boot_id)

    if [ "$_rec_tag" = "PID:$_spid" ] && [ "$_rec_sig" = "$_live" ]; then
        echo "synced"
    elif [ "$_rec_tag" = "BOOT:$_boot" ] && [ "$_rec_sig" = "$_live" ]; then
        record_applied_state "PID:$_spid" "$_rec_sig"
        echo "synced"
    else
        echo "pending_restart"
    fi
}

_extract_kv() {
    printf '%s\n' "$1" | sed -n "s/.*[[:space:]]${2}=\([^[:space:]]*\).*/\1/p" | head -n 1
}

show_status() {
    load_config
    bind_boot_applied_state

    _p_pol=$($ANDROID_GETPROP "$PROP_POLICY" 2>/dev/null)
    [ -z "$_p_pol" ] && _p_pol=$($ANDROID_GETPROP "$PROP_Y_POLICY" 2>/dev/null)
    _p_blur=$($ANDROID_GETPROP "$PROP_BLUR" 2>/dev/null)
    _p_scale=$($ANDROID_GETPROP "$PROP_SCALE" 2>/dev/null)
    [ -z "$_p_scale" ] && _p_scale=$($ANDROID_GETPROP "$PROP_Y_SCALE" 2>/dev/null)
    _p_ratio=$($ANDROID_GETPROP "$PROP_RATIO" 2>/dev/null)
    [ -z "$_p_ratio" ] && _p_ratio=$($ANDROID_GETPROP "$PROP_Y_RATIO" 2>/dev/null)
    _p_bg=$($ANDROID_GETPROP "$PROP_BG" 2>/dev/null)
    [ -z "$_p_bg" ] && _p_bg=$($ANDROID_GETPROP "$PROP_Y_BG" 2>/dev/null)
    _p_eng=$($ANDROID_GETPROP "$PROP_ENGINE" 2>/dev/null)
    [ -z "$_p_eng" ] && _p_eng=$($ANDROID_GETPROP "$PROP_Y_ENGINE" 2>/dev/null)
    _p_qs=$($ANDROID_GETPROP "$PROP_QS_LIVE" 2>/dev/null)
    [ -z "$_p_qs" ] && _p_qs=$($ANDROID_GETPROP "$PROP_Y_QS_LIVE" 2>/dev/null)

    _spid=$(sysui_pid)
    _adv=$(adv_textures_state)
    _eff=$(effective_snapshot_enabled)
    _dev=$($ANDROID_GETPROP ro.product.vendor.device 2>/dev/null)
    [ -z "$_dev" ] && _dev=$($ANDROID_GETPROP ro.product.device 2>/dev/null)
    _mios=$($ANDROID_GETPROP ro.mi.os.version.name 2>/dev/null)
    _sf_blur=$($ANDROID_GETPROP ro.surface_flinger.supports_background_blur 2>/dev/null)

    _lsp=0
    lsposed_present && _lsp=1
    _vec_en=0
    vector_module_enabled && _vec_en=1
    _vec_sc=0
    vector_scope_has_sysui && _vec_sc=1
    _apk_path=$(apk_installed_path)
    _apk_inst=0
    [ -n "$_apk_path" ] && _apk_inst=1
    _apk_vc=$(apk_installed_version_code)

    _hook_line=""
    if [ -n "$_spid" ]; then
        _hook_line=$(_timeout_run 3 "$ANDROID_DUMPSYS" activity service com.android.systemui/.SystemUIService </dev/null 2>/dev/null \
            | grep -m 1 '\[YunluoSnapshotBlur\]' || true)
    fi
    _hook_active=0
    _hook_sb=""
    _hook_plugin=""
    _hook_policy=""
    _hook_adv=""
    if [ -n "$_hook_line" ]; then
        _hook_active=1
        _hook_sb=$(_extract_kv "$_hook_line" "screenshotBlur")
        _hook_plugin=$(_extract_kv "$_hook_line" "pluginLoaded")
        _hook_policy=$(_extract_kv "$_hook_line" "policy")
        _hook_adv=$(_extract_kv "$_hook_line" "advTextures")
    fi

    _hook_mode="pending"
    if [ "$_eff" = "0" ]; then
        if [ "$_hook_active" = "1" ]; then
            _hook_mode="mismatch"
        elif [ "$_apk_inst" = "1" ] && [ "$_lsp" = "1" ] && { [ "$_vec_en" = "1" ] || [ ! -x /data/adb/lspd/cli ]; }; then
            _hook_mode="dormant"
        fi
    else
        if [ "$_hook_active" = "1" ] && [ "$_hook_sb" = "true" ]; then
            _hook_mode="active"
        elif [ "$_hook_active" = "1" ]; then
            _hook_mode="mismatch"
        fi
    fi

    _sync=$(compute_sync_state "$_hook_line")

    if [ "$_eff" = "1" ]; then
        echo "mode: SNAPSHOT"
    else
        echo "mode: LIVE"
    fi
    echo "policy: $SNAPSHOT_BLUR"
    echo "adv_textures: $_adv"
    echo "enabled: $_eff"
    echo "scale: $BLUR_SCALE"
    echo "ratio: $BLUR_RATIO"
    echo "capture_in_bg: $CAPTURE_IN_BG"
    echo "engine: $BLUR_ENGINE"
    echo "qs_live: $QS_LIVE"
    echo "dim: $BLUR_DIM"
    echo "sat: $BLUR_SAT"
    echo "bright: $BLUR_BRIGHT"
    echo "contrast: $BLUR_CONTRAST"
    echo "prop_policy: ${_p_pol:-unset}"
    echo "prop_blur: ${_p_blur:-unset}"
    echo "prop_scale: ${_p_scale:-unset}"
    echo "prop_ratio: ${_p_ratio:-unset}"
    echo "prop_capture_in_bg: ${_p_bg:-unset}"
    echo "prop_engine: ${_p_eng:-unset}"
    echo "prop_qs_live: ${_p_qs:-unset}"
    echo "lsposed_present: $_lsp"
    echo "vector_enabled: $_vec_en"
    echo "vector_scoped: $_vec_sc"
    echo "apk_installed: $_apk_inst"
    echo "apk_version_code: ${_apk_vc:-none}"
    echo "hook_active: $_hook_active"
    echo "hook_mode: $_hook_mode"
    echo "hook_policy: ${_hook_policy:-unknown}"
    echo "hook_adv_textures: ${_hook_adv:-unknown}"
    echo "hook_screenshot_blur: ${_hook_sb:-unknown}"
    echo "hook_plugin_loaded: ${_hook_plugin:-unknown}"
    echo "sysui_pid: ${_spid:-none}"
    echo "sync_state: $_sync"
    echo "device: ${_dev:-unknown}"
    echo "hyperos: ${_mios:-unknown}"
    echo "sf_blur_support: ${_sf_blur:-unknown}"
}
