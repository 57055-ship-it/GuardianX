import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AppBlockerNativeService {
  static const MethodChannel _channel = MethodChannel('com.guardianx/app_blocker');

  /// Platform capability check for Android app blocking & anti-tamper
  static bool get isPlatformSupported => !kIsWeb && Platform.isAndroid;

  /// Sync list of blocked package names down to native Android BlockerManager and AppBlockerService
  Future<bool> setBlockedApps(List<String> packages) async {
    if (!isPlatformSupported) return false;
    try {
      final bool? success = await _channel.invokeMethod<bool>('setBlockedApps', {
        'packages': packages,
      });
      return success == true;
    } catch (e) {
      debugPrint('[AppBlockerNativeService] setBlockedApps error: $e');
      return false;
    }
  }

  /// Get list of blocked package names from native storage
  Future<List<String>> getBlockedApps() async {
    if (!isPlatformSupported) return [];
    try {
      final List? result = await _channel.invokeMethod<List>('getBlockedApps');
      if (result != null) {
        return result.cast<String>();
      }
    } catch (e) {
      debugPrint('[AppBlockerNativeService] getBlockedApps error: $e');
    }
    return [];
  }

  /// Check whether overlay permission (appear on top) is granted
  Future<bool> hasOverlayPermission() async {
    if (!isPlatformSupported) return false;
    try {
      final bool? hasPerm = await _channel.invokeMethod<bool>('hasOverlayPermission');
      return hasPerm == true;
    } catch (e) {
      debugPrint('[AppBlockerNativeService] hasOverlayPermission error: $e');
      return false;
    }
  }

  /// Open System Settings to grant appear on top permission
  Future<bool> requestOverlayPermission() async {
    if (!isPlatformSupported) return false;
    try {
      final bool? success = await _channel.invokeMethod<bool>('requestOverlayPermission');
      return success == true;
    } catch (e) {
      debugPrint('[AppBlockerNativeService] requestOverlayPermission error: $e');
      return false;
    }
  }

  /// Enable or disable child anti-tamper & watchdog protection on Android
  Future<bool> setChildProtectionActive(bool active) async {
    if (!isPlatformSupported) return false;
    try {
      final bool? ok = await _channel.invokeMethod<bool>('setChildProtectionActive', {
        'active': active,
      });
      return ok == true;
    } catch (e) {
      debugPrint('[AppBlockerNativeService] setChildProtectionActive error: $e');
      return false;
    }
  }

  /// Unlock a temporary parent maintenance window (e.g. 300s) so Settings changes are permitted
  Future<bool> setMaintenanceUnlock(int durationSeconds) async {
    if (!isPlatformSupported) return false;
    try {
      final bool? ok = await _channel.invokeMethod<bool>('setMaintenanceUnlock', {
        'durationSeconds': durationSeconds,
      });
      return ok == true;
    } catch (e) {
      debugPrint('[AppBlockerNativeService] setMaintenanceUnlock error: $e');
      return false;
    }
  }

  Future<bool> isMaintenanceUnlocked() async {
    if (!isPlatformSupported) return false;
    try {
      final bool? unlocked = await _channel.invokeMethod<bool>('isMaintenanceUnlocked');
      return unlocked == true;
    } catch (e) {
      return false;
    }
  }

  /// Check if GuardianX Device Administrator (uninstall guard) is active
  Future<bool> isDeviceAdminActive() async {
    if (!isPlatformSupported) return false;
    try {
      final bool? active = await _channel.invokeMethod<bool>('isDeviceAdminActive');
      return active == true;
    } catch (e) {
      debugPrint('[AppBlockerNativeService] isDeviceAdminActive error: $e');
      return false;
    }
  }

  /// Prompt user to activate GuardianX Device Administrator
  Future<bool> requestDeviceAdmin() async {
    if (!isPlatformSupported) return false;
    try {
      final bool? ok = await _channel.invokeMethod<bool>('requestDeviceAdmin');
      return ok == true;
    } catch (e) {
      debugPrint('[AppBlockerNativeService] requestDeviceAdmin error: $e');
      return false;
    }
  }

  /// Check if GuardianX Anti-Force-Stop Accessibility Guard is enabled
  Future<bool> isAccessibilityServiceEnabled() async {
    if (!isPlatformSupported) return false;
    try {
      final bool? enabled = await _channel.invokeMethod<bool>('isAccessibilityServiceEnabled');
      return enabled == true;
    } catch (e) {
      debugPrint('[AppBlockerNativeService] isAccessibilityServiceEnabled error: $e');
      return false;
    }
  }

  /// Open Android Accessibility Settings to enable GuardianX Anti-Force-Stop Guard
  Future<bool> openAccessibilitySettings() async {
    if (!isPlatformSupported) return false;
    try {
      final bool? ok = await _channel.invokeMethod<bool>('openAccessibilitySettings');
      return ok == true;
    } catch (e) {
      debugPrint('[AppBlockerNativeService] openAccessibilitySettings error: $e');
      return false;
    }
  }

  /// Check if battery optimization exemption is granted
  Future<bool> isBatteryOptimizationIgnored() async {
    if (!isPlatformSupported) return false;
    try {
      final bool? ignored = await _channel.invokeMethod<bool>('isBatteryOptimizationIgnored');
      return ignored == true;
    } catch (e) {
      return false;
    }
  }

  /// Request Android battery optimization exemption so background blocker survives Doze/OEM kills
  Future<bool> requestIgnoreBatteryOptimizations() async {
    if (!isPlatformSupported) return false;
    try {
      final bool? ok = await _channel.invokeMethod<bool>('requestIgnoreBatteryOptimizations');
      return ok == true;
    } catch (e) {
      debugPrint('[AppBlockerNativeService] requestIgnoreBatteryOptimizations error: $e');
      return false;
    }
  }

  /// Retrieve and clear queued native tamper events to upload to the backend
  Future<List<Map<String, dynamic>>> consumePendingTamperEvents() async {
    if (!isPlatformSupported) return [];
    try {
      final List<dynamic>? raw = await _channel.invokeMethod<List<dynamic>>('consumePendingTamperEvents');
      if (raw == null) return [];
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (e) {
      debugPrint('[AppBlockerNativeService] consumePendingTamperEvents error: $e');
      return [];
    }
  }

  /// Stop native protection & clear blocked apps (called ONLY after parent-authorized sign-out)
  Future<bool> stopBlockerService() async {
    if (!isPlatformSupported) return false;
    try {
      final bool? ok = await _channel.invokeMethod<bool>('stopBlockerService');
      return ok == true;
    } catch (e) {
      debugPrint('[AppBlockerNativeService] stopBlockerService error: $e');
      return false;
    }
  }
}
