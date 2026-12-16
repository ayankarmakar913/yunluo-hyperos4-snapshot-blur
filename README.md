# HyperOS 4 QS Snapshot Blur (`yunluo`)

A Magisk / KernelSU / SukiSU / APatch module (**v2.0.0**) with a built-in **WebUI** and bundled **LSPosed module APK** that replaces continuous GPU live blur in Quick Settings / Control Center and Notification Shade on **Redmi Pad (`yunluo`, HyperOS 4 / Android 17)** with true **static snapshot blur**.

## Dependencies

- **Zygisk** (Magisk built-in Zygisk, ZygiskNext, or ReZygisk)
- **LSPosed** (enable **Yunluo Snapshot Blur** with **System UI** / `com.android.systemui` in scope)
- **NO KernelSU / APatch metamodule required**: this module sets `SKIPMOUNT=1` and installs **no** `/system` overlays (`YunluoSnapshotBlur.apk` is auto-installed cleanly via `pm install`).

## Why v1.0.0 Alone Wasn't Enough (and What v2.0.0 Fixes)

Reverse-engineering `MiuiSystemUI.apk` and `MIUISystemUIPlugin.apk` on HyperOS 4 (`OS4.0.0.6.XAKCNXM`) revealed three layers:

1. **`ShadeBlurController` + `ShadeWindowBlurControllerImpl` (`debug.sysui.screenshot_blur=-1`)**: Disables Android's legacy SurfaceFlinger `windowBlurRatio` / `ctrlBlurRatio` and enables `ShadeSolidBackgroundController`'s captured `ScreenshotDrawable` backdrop.
2. **`ShadeBlendBlurControllerImpl` (ignores `screenshotBlur`)**: Because `persist.sys.bionic_material_supported=true`, HyperOS 4 continuously renders live MIUI HW blur (`BlurProvider`) and RenderEngine blend shaders (`BlendBackground`) directly onto `NotificationShadeWindowView`, `ControlCenterContainer`, and `windowBackground`, covering the static snapshot.
3. **`MIUISystemUIPlugin` (`miui.systemui.plugin`, loaded inside `com.android.systemui`) + `BlurUtilsImpl`**: QS cards, toggle tiles, brightness/volume sliders, and modal containers keep rendering live `MiBackgroundStyle` glass blur, `MiBlurCompat` blend/blur layers, and `BackgroundBlurDrawable` passes unless gated.

**v2.0.0 pairs both layers:**
- Boot-time `resetprop` configures `debug.sysui.screenshot_blur*` (`-1`, `scale`, `ratio`, `capture_in_bg`, `engine`, `qs_live`).
- The bundled **`YunluoSnapshotBlur.apk`** (`io.github.yunluo.snapshotblur`) hooks `com.android.systemui` (plus `miui.systemui.plugin`'s dynamic `ClassLoader`):
  - Forces `ShadeBlendBlurControllerImpl` (`BlurProvider`, `BlendBackground`, `boostBlurEffect`) OFF whenever `ShadeBlurController.screenshotBlur == true`.
  - Selects the snapshot blur engine (`render_effect` default via HWUI `RenderEffect` for guaranteed blur on MediaTek `yunluo`, or `sf` for native SurfaceFlinger capture blur).
  - Switches `MIUISystemUIPlugin` (`MiBlurCompat`, `ControlCenterUtils`, `MiBackgroundStyle`, `BlurUtils`, `BlurUtilsExt`, `MiuiBlurUtils`) + `BlurUtilsImpl.applyModalContainerBlur` to MIUI's low-GPU classic/static non-blur path when `qs_live=0` (or keeps live card blur when `qs_live=1`).

> **Note:** Changing mode, engine, or tuning restarts `com.android.systemui` (1–2s status bar blink; apps remain open) because `ShadeBlurController` and `ScreenshotDrawableHelper` read startup properties in `<clinit>` / `<init>`.

## Installation

1. Ensure **Zygisk** + **LSPosed** are installed and active.
2. Flash `dist/yunluo_hyperos4_snapshot_blur-v2.0.3.zip` in **Magisk / KernelSU / SukiSU / APatch**.
   *(No metamodule is needed.)*
3. If flashing while booted, wait for flash completion (or reboot once so `service.sh` auto-installs `YunluoSnapshotBlur.apk`).
4. Open **LSPosed Manager -> Modules -> Yunluo Snapshot Blur**, turn it **ON**, make sure **System UI (`com.android.systemui`)** is checked, and **reboot** (or press **Action** / **Restart SystemUI** in WebUI).

## Default Policy: Follow HyperOS "Advanced Textures"

By default (`SNAPSHOT_BLUR=auto` / `debug.sysui.screenshot_blur.policy=auto`), the module mirrors **Settings -> Display -> Advanced textures** (`Settings.Secure.background_blur_enable`):

- **Advanced textures OFF (`0`)**: Quick Settings / Control Center & Notification Shade switch to **static snapshot blur** (suppressing `ShadeBlendBlurControllerImpl` and `MIUISystemUIPlugin` live blur).
- **Advanced textures ON (`1`)**: **No restriction** — full stock HyperOS 4 live blur and Advanced Textures remain active everywhere, including Quick Settings.

When you flip **Advanced textures** in Display Settings while `auto` is active, the SystemUI hook observes `background_blur_enable` and cleanly restarts SystemUI so the mode switches automatically without rebooting.

## Controls

- **WebUI** (`KernelSU` / `APatch` / `MMRL` / `KsuWebUIStandalone`):
  - **Policy Switch**: `Auto (Follow Advanced Textures)`, `Always Snapshot Blur`, or `Always Off (Live Blur)`
  - Shows **Advanced Textures** (`ON`/`OFF`) & **LSPosed Hook Status** (`Active in SystemUI` / `APK Installed` / missing warning + 1-tap **Install / Repair APK** & **Open LSPosed**)
  - **Snapshot Blur Engine**: `RenderEffect (Guaranteed)` vs `SF Capture (Ultra-Low GPU)`
  - **QS Cards & Sliders**: `Static Material (Lowest GPU)` vs `Keep Live Card Blur`
  - **Downscale Factor** (`1×`, `2×`, `4×`, `8×`), **Blur Radius** (`0–300`), and **Capture Threading**
  - **Save Diagnostics** (`snapshot_blur_diag_*.txt`) capturing props, `pm`/`dumpsys`, and `[YunluoSnapshotBlur]` hook telemetry
- **Manager Action Button** (`action.sh`): Toggles `Auto` <-> `Always Off` and restarts `com.android.systemui`.
- **CLI Wrapper** (`/data/adb/yunluo-snapshot-blur`):
  ```sh
  su -c '/data/adb/yunluo-snapshot-blur status'
  su -c '/data/adb/yunluo-snapshot-blur auto'
  su -c '/data/adb/yunluo-snapshot-blur on'
  su -c '/data/adb/yunluo-snapshot-blur off'
  su -c '/data/adb/yunluo-snapshot-blur toggle'
  su -c '/data/adb/yunluo-snapshot-blur set mode=auto engine=render_effect qs_live=0 scale=2 ratio=150 bg=0 apply'
  su -c '/data/adb/yunluo-snapshot-blur install-apk'
  su -c '/data/adb/yunluo-snapshot-blur open-lsposed'
  su -c '/data/adb/yunluo-snapshot-blur diag'
  su -c '/data/adb/yunluo-snapshot-blur reset'
  ```

## Persistence & Uninstall

- Settings are stored in `/data/adb/yunluo_snapshot_blur/config.env` and preserved across module updates.
- Uninstalling cleanly removes `io.github.yunluo.snapshotblur`, `/data/adb/yunluo_snapshot_blur`, and `/data/adb/yunluo-snapshot-blur`, and clears all `debug.sysui.screenshot_blur*` properties.
