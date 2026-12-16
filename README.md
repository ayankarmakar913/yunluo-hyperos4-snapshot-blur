# HyperOS 4 QS Snapshot Blur (`yunluo`)

A Magisk / KernelSU / SukiSU / APatch module (**v2.0.3**) with a built-in **WebUI** and bundled **LSPosed module APK** that replaces continuous GPU live blur in Quick Settings / Control Center and Notification Shade on **Redmi Pad (`yunluo`, HyperOS 4 / Android 17)** with true **static snapshot blur**, tuned out of the box to visually match stock live blur while reducing GPU load.

## Dependencies

- **Zygisk** (Magisk built-in Zygisk, ZygiskNext, or ReZygisk)
- **LSPosed** (enable **Yunluo Snapshot Blur** with **System UI** / `com.android.systemui` in scope)
- **NO KernelSU / APatch metamodule required**: this module sets `SKIPMOUNT=1` and installs **no** `/system` overlays (`YunluoSnapshotBlur.apk` is auto-installed cleanly via `pm install`).

## How v2.0.3 Works

Reverse-engineering `MiuiSystemUI.apk` and `MIUISystemUIPlugin.apk` on HyperOS 4 (`OS4.0.0.6.XAKCNXM`) revealed three layers:

1. **`ShadeBlurController` + `ShadeWindowBlurControllerImpl` (`debug.sysui.screenshot_blur=-1`)**: Disables Android's legacy SurfaceFlinger `windowBlurRatio` / `ctrlBlurRatio` and enables `ShadeSolidBackgroundController`'s captured `ScreenshotDrawable` backdrop.
2. **`ShadeBlendBlurControllerImpl` (ignores `screenshotBlur`)**: Because `persist.sys.bionic_material_supported=true`, HyperOS 4 continuously renders live MIUI HW blur (`BlurProvider`) and RenderEngine blend shaders (`BlendBackground`) directly onto `NotificationShadeWindowView`, `ControlCenterContainer`, and `windowBackground`, covering the static snapshot.
3. **`MIUISystemUIPlugin` (`miui.systemui.plugin`, loaded inside `com.android.systemui`) + `BlurUtilsImpl`**: QS cards, toggle tiles, brightness/volume sliders, and modal containers keep rendering live `MiBackgroundStyle` glass blur, `MiBlurCompat` blend/blur layers, and `BackgroundBlurDrawable` passes unless gated.

**`v2.0.3` pairs both layers cleanly:**
- **Zero-Touch Dormant Mode (when disabled or Advanced Textures is ON):** The LSPosed hook (`io.github.yunluo.snapshotblur`) exits before installing any UI or blur hooks and clears `debug.sysui.screenshot_blur*` properties, leaving stock live blur and Advanced Textures 100% untouched.
- **Snapshot Mode (when enabled or `auto` with Advanced Textures OFF):**
  - Hooks `com.android.systemui` (plus `miui.systemui.plugin`'s dynamic `ClassLoader`) with live-matched defaults (`scale=1`, `ratio=60`, `dim=30%`, `sat=100%`, `bright=100%`, `contrast=100%`).
  - Forces `ShadeBlendBlurControllerImpl` (`BlurProvider`, `BlendBackground`, `boostBlurEffect`) OFF whenever `ShadeBlurController.screenshotBlur == true`.
  - Renders static snapshot blur via HWUI **`RenderEffect`** (default, with `ColorMatrix` color tuning + black dim tint) or native **`sf`** SurfaceFlinger capture.
  - Switches `MIUISystemUIPlugin` (`MiBlurCompat`, `ControlCenterUtils`, `MiBackgroundStyle`, `BlurUtils`, `BlurUtilsExt`, `MiuiBlurUtils`) + `BlurUtilsImpl.applyModalContainerBlur` to MIUI's low-GPU static classic path when `qs_live=0` (or keeps live card blur when `qs_live=1`).

> **Note:** Changing policy mode, engine, or tuning restarts `com.android.systemui` (1–2s status bar blink; apps remain open) because `ShadeBlurController` and `ScreenshotDrawableHelper` read startup properties in `<clinit>` / `<init>`.

## Installation & Updates

1. Ensure **Zygisk** + **LSPosed** are installed and active.
2. Flash `dist/yunluo_hyperos4_snapshot_blur-v2.0.3.zip` in **Magisk / KernelSU / SukiSU / APatch**. *(No metamodule is needed.)*
3. If flashing while booted, wait for flash completion (or reboot once so `service.sh` auto-installs `YunluoSnapshotBlur.apk`).
4. Open **LSPosed Manager -> Modules -> Yunluo Snapshot Blur**, turn it **ON**, check **System UI (`com.android.systemui`)**, and reboot once.
5. **Direct Updates:** The module includes `updateJson` in `module.prop`, so future updates can be checked and flashed directly inside Magisk / KernelSU / APatch without visiting GitHub.

## Default Policy: Follow HyperOS "Advanced Textures"

By default (`SNAPSHOT_BLUR=auto`), the module mirrors **Settings -> Display -> Advanced textures** (`Settings.Secure.background_blur_enable`):

- **Advanced textures OFF (`0`)**: Quick Settings / Control Center & Notification Shade switch to **static snapshot blur**.
- **Advanced textures ON (`1`)**: **Zero-touch dormant** — full stock HyperOS 4 live blur and Advanced Textures remain untouched everywhere, including Quick Settings.

When you flip **Advanced textures** in Display Settings while `auto` is active, the SystemUI hook observes `background_blur_enable` and cleanly restarts SystemUI so the mode switches automatically without rebooting.

## Controls

- **WebUI** (`KernelSU` / `APatch` / `MMRL` / `KsuWebUIStandalone`):
  - **Live Status Cards & Refresh:** Shows current QS blur mode, SystemUI sync state, Advanced Textures toggle, LSPosed hook status (with automatic alert-banner repair shortcuts if hook/scope is missing), live properties, and a **Refresh Status** button directly below the cards.
  - **Blur Policy Mode:** `Auto (Adv. Textures)`, `Always Snapshot`, or `Off (Stock Live)`.
  - **Snapshot Capture Tuning:**
    - **Snapshot Blur Engine:** `RenderEffect (Recommended)` vs `SF Capture (Ultra-Low GPU)`
    - **QS Cards & Sliders:** `Static Classic (Lowest GPU)` vs `Keep Live Card Blur`
    - **Downscale Factor:** `1× Crisp` (default), `2× Balanced`, `4× Light`, `8× Ultra`
    - **Static Blur Radius:** `0–300 px` (presets: **Light (40)**, **Medium (60)** default, **Heavy (120)**)
    - **Capture Threading:** `Stock Sync (false)` vs `Bg Coroutine (true)`
    - **RenderEffect Visual Tuning:**
      - **Dim Opacity:** `0–80%` (default `30%` — `None (0%)`, `Default (30%)`, `Dark (50%)`)
      - **Saturation:** `50–200%` (default `100%` — `Muted (75%)`, `Stock (100%)`, `Vivid (130%)`)
      - **Brightness:** `50–150%` (default `100%` — `Dim (85%)`, `Stock (100%)`, `Bright (115%)`)
      - **Contrast:** `50–150%` (default `100%` — `Soft (85%)`, `Stock (100%)`, `Punchy (120%)`)
  - **Activity Log & Save Diagnostics:** Shows concise operation summaries and saves full diagnostic reports (status, Vector logs, `dumpsys`, properties, and 3000 lines of `logcat`) directly to `/sdcard/Download/snapshot_blur_diag_*.txt`.
- **Manager Action Button** (`action.sh`): Toggles `Auto` <-> `Off (Live Blur)` and restarts `com.android.systemui`.
- **CLI Wrapper** (`/data/adb/yunluo-snapshot-blur`):
  ```sh
  su -c '/data/adb/yunluo-snapshot-blur status'
  su -c '/data/adb/yunluo-snapshot-blur auto'
  su -c '/data/adb/yunluo-snapshot-blur on'
  su -c '/data/adb/yunluo-snapshot-blur off'
  su -c '/data/adb/yunluo-snapshot-blur toggle'
  su -c '/data/adb/yunluo-snapshot-blur set mode=auto engine=render_effect qs_live=0 scale=1 ratio=60 bg=0 dim=30 sat=100 bright=100 contrast=100'
  su -c '/data/adb/yunluo-snapshot-blur install-apk'
  su -c '/data/adb/yunluo-snapshot-blur open-lsposed'
  su -c '/data/adb/yunluo-snapshot-blur diag'
  su -c '/data/adb/yunluo-snapshot-blur reset'
  su -c '/data/adb/yunluo-snapshot-blur help'
  ```

## Persistence & Uninstall

- Settings are stored in `/data/adb/yunluo_snapshot_blur/config.env` and preserved across module updates.
- Uninstalling cleanly removes `io.github.yunluo.snapshotblur`, `/data/adb/yunluo_snapshot_blur`, and `/data/adb/yunluo-snapshot-blur`, and clears all `debug.sysui.screenshot_blur*` properties.
