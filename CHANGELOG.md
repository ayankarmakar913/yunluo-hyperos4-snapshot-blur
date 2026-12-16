# Changelog

## v2.0.3
- Zero-touch dormant mode when **Display -> Advanced textures** is enabled (`1`), avoiding any UI/blur side effects.
- Live-matched snapshot blur defaults (`scale=1`, `ratio=60`, `0x4d000000` dark dim tint) for close visual parity with stock live blur.
- Simplified WebUI:
  - Placed **Refresh Status** directly under the running status cards.
  - Renamed **Activity Panel** to **Activity Log**.
  - Renamed static blur radius presets to **Light (40)**, **Medium (60)**, and **Heavy (120)**.
  - Removed redundant buttons from the policy, tuning, and LSPosed cards.
- Upgraded **Save Diagnostics** to write full diagnostic logs (including `dumpsys` and `logcat`) directly to `/sdcard/Download/`.
- Added `updateJson` support for direct in-manager updates (Magisk / KernelSU / APatch).
