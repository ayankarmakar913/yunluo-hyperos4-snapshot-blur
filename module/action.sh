#!/system/bin/sh
# Control & toggle HyperOS 4 QS Snapshot Blur (WebUI, Action button, or CLI).

case "$0" in
    */*) MODDIR=${0%/*} ;;
    *) MODDIR=. ;;
esac
MODDIR=$(cd "$MODDIR" 2>/dev/null && pwd) || MODDIR=/data/adb/modules/yunluo_hyperos4_snapshot_blur
. "$MODDIR/common.sh"

ACTION=${1:-toggle}

_diag_dir() {
    for _d in /sdcard/Download /storage/emulated/0/Download /data/media/0/Download "$STATE_DIR" /data/adb; do
        [ -d "$_d" ] && { echo "$_d"; return 0; }
    done
    echo /data/adb
}

_capture_diag() {
    _lines=${1:-3000}
    _dir=$(_diag_dir)
    _ts=$(date '+%Y%m%d_%H%M%S')
    _out="$_dir/snapshot_blur_diag_${_ts}.txt"

    _tmp="$STATE_DIR/.diag_tmp_$$"
    mkdir -p "$_tmp" 2>/dev/null || _tmp="/data/local/tmp/.diag_tmp_$$"
    mkdir -p "$_tmp" 2>/dev/null || true

    # Capture Binder dumpsys and large logcat via files/pipes to avoid mksh ARG_MAX and SELinux Binder FD rules.
    _timeout_run 8 "$ANDROID_DUMPSYS" activity service com.android.systemui/.SystemUIService </dev/null 2>&1 \
        | grep -A 12 -iE 'YunluoSnapshotBlur|ShadeBlurController|ShadeBlendBlurControllerImpl|ShadeSolidBackgroundController|ShadeWindowBlurControllerImpl|ScreenshotDrawable|ControlCenterExpandDelegate|BlurUtils|NotificationShadeWindow' > "$_tmp/sysui.txt" || true
    _timeout_run 6 "$ANDROID_DUMPSYS" SurfaceFlinger </dev/null 2>&1 \
        | grep -A 3 -iE 'blur|screenshot|Kawase|RenderEngine|NotificationShade|ControlCenter' > "$_tmp/sf.txt" || true
    /system/bin/logcat -d -b main,system,crash -v threadtime -t "$_lines" </dev/null > "$_tmp/logcat.txt" 2>/dev/null || true
    _timeout_run 5 "$ANDROID_DUMPSYS" package "$APK_PKG" </dev/null 2>&1 \
        | grep -iE 'Package \[|versionCode|versionName|codePath|userId|installed=' > "$_tmp/apk.txt" || true
    if [ -x /data/adb/lspd/cli ]; then
        _timeout_run 6 /system/bin/sh /data/adb/lspd/cli modules ls </dev/null > "$_tmp/lsp_modules.txt" 2>&1 || true
        _timeout_run 6 /system/bin/sh /data/adb/lspd/cli scope ls "$APK_PKG" </dev/null > "$_tmp/lsp_scope.txt" 2>&1 || true
    fi

    {
        echo "========================================================================"
        echo "HyperOS 4 QS Snapshot Blur Full Diagnostic Report (yunluo)"
        echo "========================================================================"
        echo "date: $(date)"
        echo "uptime: $(uptime 2>/dev/null || cat /proc/uptime 2>/dev/null)"
        echo "module: $(grep '^version=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2) ($(grep '^versionCode=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2))"
        echo "rom: $($ANDROID_GETPROP ro.build.display.id) / $($ANDROID_GETPROP ro.mi.os.version.name)"
        echo "sdk: $($ANDROID_GETPROP ro.build.version.sdk)"
        echo "diag_file: $_out"
        echo
        echo "=== Status Summary ==="
        show_status
        echo
        echo "=== Saved Config ($CONFIG_FILE) ==="
        cat "$CONFIG_FILE" 2>/dev/null || echo "(missing)"
        echo
        echo "=== Applied State ($APPLIED_FILE) ==="
        cat "$APPLIED_FILE" 2>/dev/null || echo "(missing)"
        echo
        echo "=== Module Files ($MODDIR) ==="
        ls -la "$MODDIR" 2>/dev/null || true
        ls -la "$MODDIR/apk" 2>/dev/null || true
        echo
        echo "=== LSPosed / Vector & Hook APK Details ==="
        echo "bundled_apk: $APK_FILE ($([ -f "$APK_FILE" ] && echo present || echo MISSING))"
        echo "pm_path: $(apk_installed_path)"
        [ -s "$_tmp/apk.txt" ] && cat "$_tmp/apk.txt"
        echo "--- vector modules ---"
        if [ -s "$_tmp/lsp_modules.txt" ]; then cat "$_tmp/lsp_modules.txt"; else echo "(unavailable)"; fi
        echo "--- vector scope ($APK_PKG) ---"
        if [ -s "$_tmp/lsp_scope.txt" ]; then cat "$_tmp/lsp_scope.txt"; else echo "(unavailable)"; fi
        ls -ld /data/adb/lspd /data/adb/modules/*lsposed* /data/adb/modules/*zygisk* 2>/dev/null || true
        echo
        echo "=== Vector / LSPosed Recent Module Logs (last 600 lines) ==="
        tail -n 600 /data/adb/lspd/log/modules*.log 2>/dev/null || echo "(none)"
        echo
        echo "=== Vector / LSPosed Recent Verbose Logs (last 300 lines) ==="
        tail -n 300 /data/adb/lspd/log/verbose*.log 2>/dev/null || echo "(none)"
        echo
        echo "=== Blur, Material, Computility Properties & Settings ==="
        echo "settings_secure_background_blur_enable: $(adv_textures_state)"
        /system/bin/settings list secure 2>/dev/null | grep -iE 'blur|material' || true
        /system/bin/settings list system 2>/dev/null | grep -iE 'blur|recents' || true
        $ANDROID_GETPROP 2>/dev/null | grep -iE 'screenshot_blur|yunluo\.snapshot|background_blur|bionic_material|computility|disable_blurs|supports_background_blur|zygisk|vector' | sort || true
        echo
        echo "=== Active Processes ==="
        ps -A 2>/dev/null | grep -E 'systemui|zygote|lspd|vector|miui\.home' || true
        echo
        echo "=== SystemUI Service Blur & Control Center Dumpsys ==="
        if [ -s "$_tmp/sysui.txt" ]; then
            cat "$_tmp/sysui.txt"
        else
            echo "(no matching lines in SystemUIService dump)"
        fi
        echo
        echo "=== SurfaceFlinger Blur & Layer Dumpsys ==="
        if [ -s "$_tmp/sf.txt" ]; then
            cat "$_tmp/sf.txt"
        else
            echo "(no matching lines in SurfaceFlinger dump)"
        fi
        echo
        echo "=== Module Log ($LOG_FILE) ==="
        cat "$LOG_FILE" 2>/dev/null || echo "(no module log yet)"
        echo
        echo "=== Full Recent Logcat (main, system, crash · last $_lines lines) ==="
        if [ -s "$_tmp/logcat.txt" ]; then
            cat "$_tmp/logcat.txt"
        else
            echo "(empty)"
        fi
    } > "$_out" 2>&1
    rm -rf "$_tmp" 2>/dev/null || true
    chmod 0664 "$_out" 2>/dev/null || true
    chown media_rw:media_rw "$_out" 2>/dev/null || true

    echo "Saved diagnostics log to:"
    echo "$_out"
    echo
    show_status
}

_apply_mode() {
    _target=$1
    _do_restart=${2:-1}
    load_config
    SNAPSHOT_BLUR=$_target
    save_config || { echo "Failed to write config."; exit 1; }
    apply_props || { echo "Failed to set properties (resetprop missing?)."; exit 1; }

    if [ "$_do_restart" = "1" ]; then
        restart_systemui || true
    fi
    echo
    show_status
    echo
    if [ "$_target" = "auto" ]; then
        if [ "$_do_restart" = "1" ]; then
            echo "Auto policy enabled (follows Display -> Advanced textures; SystemUI restarted)."
        else
            echo "Auto policy saved in config & properties (reboot or restart SystemUI to apply)."
        fi
    elif [ "$_target" = "1" ]; then
        if [ "$_do_restart" = "1" ]; then
            echo "Forced Snapshot Blur enabled and applied (SystemUI restarted)."
        else
            echo "Forced Snapshot Blur saved in config & properties (reboot or restart SystemUI to apply)."
        fi
    else
        if [ "$_do_restart" = "1" ]; then
            echo "Snapshot Blur disabled — unrestricted live blur active (SystemUI restarted)."
        else
            echo "Live Blur policy saved in config & properties (reboot or restart SystemUI to apply)."
        fi
    fi
}

_cmd_set() {
    load_config
    _do_restart=1
    for _arg in "$@"; do
        case "$_arg" in
            mode=auto|policy=auto) SNAPSHOT_BLUR="auto" ;;
            mode=on|mode=snapshot|mode=always|mode=1|policy=1|policy=on|policy=always) SNAPSHOT_BLUR="1" ;;
            mode=off|mode=live|mode=0|policy=0|policy=off|policy=live) SNAPSHOT_BLUR="0" ;;
            scale=*) BLUR_SCALE=${_arg#scale=} ;;
            ratio=*) BLUR_RATIO=${_arg#ratio=} ;;
            bg=*) CAPTURE_IN_BG=${_arg#bg=} ;;
            engine=*) BLUR_ENGINE=${_arg#engine=} ;;
            qs_live=*) QS_LIVE=${_arg#qs_live=} ;;
            dim=*) BLUR_DIM=${_arg#dim=} ;;
            sat=*) BLUR_SAT=${_arg#sat=} ;;
            bright=*) BLUR_BRIGHT=${_arg#bright=} ;;
            contrast=*) BLUR_CONTRAST=${_arg#contrast=} ;;
            --no-restart|save|no-restart) _do_restart=0 ;;
            --restart|apply|restart) _do_restart=1 ;;
            *)
                echo "Unknown parameter: $_arg" >&2
                exit 1
                ;;
        esac
    done

    save_config || { echo "Failed to save config."; exit 1; }
    apply_props || { echo "Failed to apply properties."; exit 1; }
    if [ "$_do_restart" = "1" ]; then
        restart_systemui || true
    fi
    echo
    show_status
    echo
    if [ "$_do_restart" = "1" ]; then
        echo "Settings saved and SystemUI restarted."
    else
        echo "Settings saved (pending SystemUI restart or reboot)."
    fi
}

case "$ACTION" in
    status|state)
        show_status
        ;;
    auto)
        _nr=1
        [ "${2:-}" = "--no-restart" ] && _nr=0
        _apply_mode auto "$_nr"
        ;;
    on|enable|snapshot|always)
        _nr=1
        [ "${2:-}" = "--no-restart" ] && _nr=0
        _apply_mode 1 "$_nr"
        ;;
    off|disable|live)
        _nr=1
        [ "${2:-}" = "--no-restart" ] && _nr=0
        _apply_mode 0 "$_nr"
        ;;
    toggle|"")
        load_config
        if [ "$SNAPSHOT_BLUR" = "0" ]; then
            _apply_mode auto 1
        else
            _apply_mode 0 1
        fi
        ;;
    set)
        shift
        _cmd_set "$@"
        ;;
    apply|restart)
        apply_props || { echo "Failed to set properties."; exit 1; }
        restart_systemui || true
        echo
        show_status
        echo
        echo "Applied current settings and restarted SystemUI."
        ;;
    reset)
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
        save_config || { echo "Failed to reset config."; exit 1; }
        apply_props || { echo "Failed to apply properties."; exit 1; }
        restart_systemui || true
        echo
        show_status
        echo
        echo "Reset to recommended defaults (Auto follow Advanced Textures, engine=render_effect, qs_live=0, scale=1, ratio=60, dim=30, sat=100, bright=100, contrast=100) and restarted SystemUI."
        ;;
    install-apk|repair-apk)
        if ensure_apk_installed 1; then
            echo "Installed LSPosed hook APK ($APK_PKG v$APK_VERSION_CODE). Enable it in LSPosed with scope 'com.android.systemui' and restart SystemUI."
        else
            echo "Failed to install bundled APK ($APK_FILE)."
            exit 1
        fi
        echo
        show_status
        ;;
    open-lsposed)
        open_lsposed_manager
        echo "Attempted to open LSPosed Manager."
        ;;
    diag|debug|logs)
        _capture_diag "${2:-3000}"
        ;;
    help|-h|--help)
        echo "Usage: ${0##*/} <command> [options]"
        echo "Commands:"
        echo "  status                                  Show current blur policy, tuning, and SystemUI hook status"
        echo "  auto | on | off [--no-restart]          Set policy (auto=follow Advanced Textures, on=always snapshot, off=live)"
        echo "  toggle                                  Toggle between Auto and Off (Live Blur)"
        echo "  set <key=val ...> [--no-restart]        Set options and restart SystemUI (unless --no-restart):"
        echo "      mode=auto|on|off                    Blur policy mode"
        echo "      engine=render_effect|sf             Snapshot engine (render_effect or sf)"
        echo "      qs_live=0|1                         QS cards/sliders (0=static classic, 1=live blur)"
        echo "      scale=1..8                          Downscale factor (default: 1)"
        echo "      ratio=0..300                        Static blur radius in px (default: 60)"
        echo "      bg=0|1                              Capture threading (0=stock sync, 1=bg coroutine)"
        echo "      dim=0..80                           RenderEffect black dim opacity % (default: 30)"
        echo "      sat=50..200                         RenderEffect saturation % (default: 100)"
        echo "      bright=50..150                      RenderEffect brightness % (default: 100)"
        echo "      contrast=50..150                    RenderEffect contrast % (default: 100)"
        echo "  apply                                   Re-apply current config props and restart SystemUI"
        echo "  reset                                   Reset all options to recommended defaults and restart SystemUI"
        echo "  install-apk | open-lsposed              Install/repair bundled hook APK or open LSPosed Manager"
        echo "  diag [lines]                            Save full diagnostic log to /sdcard/Download (default: 3000 logcat lines)"
        ;;
    *)
        echo "Usage: ${0##*/} [toggle|auto [--no-restart]|on [--no-restart]|off [--no-restart]|set mode=auto|on|off engine=render_effect|sf qs_live=0|1 scale=1..8 ratio=0..300 bg=0|1 dim=0..80 sat=50..200 bright=50..150 contrast=50..150 [--no-restart]|apply|reset|install-apk|open-lsposed|status|diag [lines]|help]"
        exit 1
        ;;
esac
