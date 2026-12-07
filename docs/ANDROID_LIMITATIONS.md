# Android Platform Limitations & Protection Architecture

## 1. Ethical Boundaries & Non-Spyware Guarantee
GuardianX strictly operates within official Android permission models.
- **NO Keylogging**: Keystroke logging is not supported or implemented.
- **NO Password Capture**: Security credentials are never read or stored.
- **NO Private Message Capture**: SMS and chat application contents are never inspected.
- **NO Covert Audio/Screen Recording**: Background camera, microphone, or screen recording APIs are strictly prohibited.

## 2. Android UsageStats Limitations
- Android requires explicit user granting of `PACKAGE_USAGE_STATS` permission via System Settings.
- UsageStats provides **metadata only**: Package Name, App Label, Usage Duration, and Launch Frequency.
- It does **NOT** provide granular internal app activity (e.g. Chrome search terms, specific YouTube video titles, or private messages).

## 3. Background Location & Geofencing Delays
- **Android 10+ (API 29+) Background Location**: Requires explicit user consent (`ACCESS_BACKGROUND_LOCATION`).
- **Doze Mode & Battery Optimization**: OS battery optimizations may defer background location reporting by 5–15 minutes when the device is stationary unless battery optimization exemption is enabled.
- **Geofence Transition Delays**: Hardware geofence triggers rely on cell tower and Wi-Fi scanning; boundary exit events may take up to 2–5 minutes to register when GPS is in low-power mode.

## 4. App Blocking & Anti-Force-Stop Defense Architecture
On standard (non-rooted) Android devices, GuardianX implements a **4-layer official Android anti-tamper architecture** so children cannot bypass parent-blocked apps:
1. **Anti-Force-Stop Settings Guard (`GuardianProtectionAccessibilityService`)**: Inspects *only* System Settings / Package Installer windows (never user apps, messages, or passwords). If a child opens GuardianX's App Info, Force Stop, Clear Storage, Uninstall, or Device Admin deactivation screen without an active **Parent Maintenance Window**, GuardianX immediately navigates away (`BACK` + `HOME`), displays the fullscreen `BlockedAppActivity` Protection Lock, and queues a critical tamper alert to the parent.
2. **Uninstall Protection (`GuardianDeviceAdminReceiver`)**: Uses Android's official Device Administrator API to prevent direct app uninstallation and report deactivation attempts to parents.
3. **Foreground Watchdog & Reboot Persistence (`AppBlockerService` + `ServiceRestartReceiver` + `BootReceiver` + Battery Exemption)**: Runs with `START_STICKY`, reschedules itself if swiped from Recents (`onTaskRemoved`), auto-starts on device reboot, and requests `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`.
4. **Parent-Gated Sign-Out**: Child accounts cannot sign out without server-verified parent password authentication or a single-use 6-digit parent approval code (with real-time parent notifications on unauthorized attempts).

> **Enterprise / OS-Level Note**: On consumer devices without MDM enrollment, Android's kernel still allows force-stopping via ADB or safe-mode boot. Full OS-level `DISALLOW_APPS_CONTROL` enforcement (graying out the system Force Stop button itself) requires provisioning the device as an **Android Enterprise Device Owner** (`dpm set-device-owner`).

## 5. Google Play Parental Monitoring Policies
GuardianX is designed for Google Play compliance:
- Monitoring and anti-tamper safeguards are fully disclosed to the child (active protection badge and transparent disclosure in Settings).
- Persistent foreground notification clearly indicates when GuardianX protection is active.
- Parent Maintenance Mode allows authorized parents to adjust system settings or unlink the device cleanly at any time.
