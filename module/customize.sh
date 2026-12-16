#!/system/bin/sh
# Installer script for Magisk / KernelSU / SukiSU / APatch.

SKIPMOUNT=1
PROPFILE=0
POSTFSDATA=1
LATESTARTSERVICE=1

STATE_DIR=/data/adb/yunluo_snapshot_blur
CONFIG_FILE="$STATE_DIR/config.env"
WRAPPER_BIN=/data/adb/yunluo-snapshot-blur

DEV=$(getprop ro.product.vendor.device 2>/dev/null)
[ -z "$DEV" ] && DEV=$(getprop ro.product.device 2>/dev/null)
SDK=$(getprop ro.build.version.sdk 2>/dev/null)
MIOS=$(getprop ro.mi.os.version.name 2>/dev/null)
SF_BLUR=$(getprop ro.surface_flinger.supports_background_blur 2>/dev/null)
BOOTED=$(getprop sys.boot_completed 2>/dev/null)

ui_print "********************************************************"
ui_print "  HyperOS 4 QS Snapshot Blur v2.0.3 (Redmi Pad yunluo)"
ui_print "  Follows Advanced Textures + LSPosed Blend Guard"
ui_print "********************************************************"
ui_print "- Device: ${DEV:-unknown} | SDK: ${SDK:-unknown} | OS: ${MIOS:-unknown}"

case "$DEV" in
    yunluo) ;;
    *) ui_print "! Warning: built for Redmi Pad (yunluo), detected '${DEV:-unknown}'." ;;
esac

if [ -f /system_ext/priv-app/MiuiSystemUI/MiuiSystemUI.apk ]; then
    ui_print "- MiuiSystemUI detected: native ShadeBlurController hook target ready"
else
    ui_print "! Warning: /system_ext/priv-app/MiuiSystemUI/MiuiSystemUI.apk not found"
fi

if [ "$SF_BLUR" = "1" ]; then
    ui_print "- SurfaceFlinger background blur supported: yes"
fi

# Check Zygisk / LSPosed dependency (NO KernelSU metamodule required)
_lsp_found=0
[ -d /data/adb/lspd ] && _lsp_found=1
for _m in /data/adb/modules/*lsposed*; do
    [ -d "$_m" ] && [ ! -f "$_m/disable" ] && [ ! -f "$_m/remove" ] && _lsp_found=1
done
if [ "$_lsp_found" = "1" ]; then
    ui_print "- Dependency check: LSPosed detected (NO metamodule needed)"
else
    ui_print "! Dependency notice: Zygisk + LSPosed is REQUIRED for v2.0.0!"
    ui_print "  Install Zygisk (built-in Magisk / ZygiskNext / ReZygisk) + LSPosed."
    ui_print "  No KernelSU metamodule (meta-overlayfs/mountify) is needed."
fi

mkdir -p "$STATE_DIR" 2>/dev/null || true
if [ ! -f "$CONFIG_FILE" ]; then
    cat <<'EOF' > "$CONFIG_FILE"
# yunluo HyperOS 4 Snapshot Blur config
SNAPSHOT_BLUR=auto
BLUR_SCALE=1
BLUR_RATIO=60
CAPTURE_IN_BG=0
BLUR_ENGINE=render_effect
QS_LIVE=0
EOF
    chmod 0644 "$CONFIG_FILE" 2>/dev/null || true
    ui_print "- Fresh install: Auto policy ON (Snapshot when Advanced Textures OFF, unrestricted when ON)."
else
    ui_print "- Upgrade detected: preserving existing config in $CONFIG_FILE."
fi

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

set_perm_recursive "$MODPATH" 0 0 0755 0644
for _f in action.sh common.sh post-fs-data.sh service.sh uninstall.sh; do
    [ -f "$MODPATH/$_f" ] && set_perm "$MODPATH/$_f" 0 0 0755
done

# Pre-install bundled LSPosed APK immediately if flashed from booted Android
_apk_src="$MODPATH/apk/YunluoSnapshotBlur.apk"
if [ "$BOOTED" = "1" ] && [ -f "$_apk_src" ]; then
    _tmp_apk="/data/local/tmp/YunluoSnapshotBlur.apk"
    cp -f "$_apk_src" "$_tmp_apk" 2>/dev/null || true
    chmod 0644 "$_tmp_apk" 2>/dev/null || true
    command -v chcon >/dev/null 2>&1 && chcon u:object_r:shell_data_file:s0 "$_tmp_apk" 2>/dev/null || true
    _ins=$(/system/bin/pm install -r --user 0 "$_tmp_apk" </dev/null 2>&1 || true)
    rm -f "$_tmp_apk" 2>/dev/null || true
    case "$_ins" in
        *Success*)
            ui_print "- Bundled LSPosed module APK installed (io.github.yunluo.snapshotblur)."
            if [ -x /data/adb/lspd/cli ]; then
                /system/bin/sh /data/adb/lspd/cli modules enable io.github.yunluo.snapshotblur >/dev/null 2>&1 || true
                /system/bin/sh /data/adb/lspd/cli scope set io.github.yunluo.snapshotblur com.android.systemui/0 >/dev/null 2>&1 || true
                ui_print "- Auto-enabled module & System UI scope in Vector/LSPosed CLI."
            fi
            ;;
        *) ui_print "- Bundled LSPosed APK will be auto-installed on boot by service.sh." ;;
    esac
fi

ui_print "--------------------------------------------------------"
ui_print "IMPORTANT NEXT STEP:"
ui_print "1. Open LSPosed Manager -> Modules -> 'Yunluo Snapshot Blur'"
ui_print "2. Enable the toggle and ensure 'System UI' (com.android.systemui) is checked."
ui_print "3. Reboot device (or restart SystemUI from WebUI / Action)."
ui_print "Control: WebUI | Action button | su -c '/data/adb/yunluo-snapshot-blur status'"
ui_print "--------------------------------------------------------"
