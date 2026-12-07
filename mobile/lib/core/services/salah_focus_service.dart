import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/app_blocker_model.dart';

/// Manages Salah Focus schedules, mindful Dhikr/Quran pause tracking,
/// and local app-focus preferences without overwriting parent-enforced
/// native app blocks managed by [AppBlockerNativeService].
class SalahFocusService {
  static const MethodChannel _channel = MethodChannel('com.guardianx/app_blocker');
  static const String _storageKeyApps = 'guardianx_salah_focus_apps';
  static const String _storageKeyPauseCount = 'guardianx_pauses_count';

  /// Default list of popular apps for Salah Focus / mindful pause selection
  static final List<BlockedAppInfo> defaultApps = [
    BlockedAppInfo(appName: 'Instagram', packageName: 'com.instagram.android', category: 'Social', isBlocked: true),
    BlockedAppInfo(appName: 'TikTok', packageName: 'com.zhiliaoapp.musically', category: 'Social', isBlocked: true),
    BlockedAppInfo(appName: 'YouTube', packageName: 'com.google.android.youtube', category: 'Entertainment', isBlocked: true),
    BlockedAppInfo(appName: 'Snapchat', packageName: 'com.snapchat.android', category: 'Social', isBlocked: true),
    BlockedAppInfo(appName: 'PUBG Mobile', packageName: 'com.tencent.ig', category: 'Games', isBlocked: true),
    BlockedAppInfo(appName: 'Facebook', packageName: 'com.facebook.katana', category: 'Social', isBlocked: false),
    BlockedAppInfo(appName: 'X (Twitter)', packageName: 'com.twitter.android', category: 'Social', isBlocked: false),
    BlockedAppInfo(appName: 'Reddit', packageName: 'com.reddit.frontpage', category: 'Social', isBlocked: false),
    BlockedAppInfo(appName: 'Roblox', packageName: 'com.roblox.client', category: 'Games', isBlocked: true),
  ];

  /// Request native usage / overlay permissions for app shielding
  Future<bool> requestPlatformPermissions() async {
    try {
      final bool? granted = await _channel.invokeMethod<bool>('requestPermissions');
      return granted ?? false;
    } on PlatformException catch (e) {
      debugPrint('[SalahFocusService] Permission request exception: ${e.message}');
      return false;
    } catch (e) {
      debugPrint('[SalahFocusService] Unexpected permission error: $e');
      return false;
    }
  }

  /// Check if native app blocking permissions are active
  Future<bool> isAppBlockingEnabled() async {
    try {
      final bool? enabled = await _channel.invokeMethod<bool>('isAppBlockingEnabled');
      return enabled ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Save Salah Focus app list to local storage
  Future<void> saveBlockedApps(List<BlockedAppInfo> apps) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonList = apps.map((a) => a.toJson()).toList();
    await prefs.setString(_storageKeyApps, jsonEncode(jsonList));
  }

  /// Load Salah Focus app list from local storage
  Future<List<BlockedAppInfo>> loadBlockedApps() async {
    final prefs = await SharedPreferences.getInstance();
    final String? data = prefs.getString(_storageKeyApps);
    if (data != null && data.isNotEmpty) {
      try {
        final List<dynamic> decoded = jsonDecode(data);
        return decoded.map((e) => BlockedAppInfo.fromJson(e)).toList();
      } catch (e) {
        debugPrint('[SalahFocusService] Error loading focus apps: $e');
      }
    }
    return List.from(defaultApps);
  }

  /// Get total pauses completed today
  Future<int> getTodayPausesCount() async {
    final prefs = await SharedPreferences.getInstance();
    final String todayKey = '${_storageKeyPauseCount}_${DateTime.now().toIso8601String().substring(0, 10)}';
    return prefs.getInt(todayKey) ?? 0;
  }

  /// Increment today's pause count
  Future<int> incrementTodayPauses() async {
    final prefs = await SharedPreferences.getInstance();
    final String todayKey = '${_storageKeyPauseCount}_${DateTime.now().toIso8601String().substring(0, 10)}';
    final current = prefs.getInt(todayKey) ?? 0;
    final next = current + 1;
    await prefs.setInt(todayKey, next);
    return next;
  }

  /// Compute current Salah Focus active state
  Map<String, dynamic> getCurrentPrayerLockInfo() {
    final now = DateTime.now();
    final fajr = DateTime(now.year, now.month, now.day, 5, 15);
    final dhuhr = DateTime(now.year, now.month, now.day, 12, 30);
    final asr = DateTime(now.year, now.month, now.day, 15, 45);
    final maghrib = DateTime(now.year, now.month, now.day, 18, 15);
    final isha = DateTime(now.year, now.month, now.day, 19, 45);

    const int lockWindowMinutes = 25;

    final prayers = [
      {'name': 'Fajr', 'time': fajr},
      {'name': 'Dhuhr', 'time': dhuhr},
      {'name': 'Asr', 'time': asr},
      {'name': 'Maghrib', 'time': maghrib},
      {'name': 'Isha', 'time': isha},
    ];

    for (var prayer in prayers) {
      final pTime = prayer['time'] as DateTime;
      final pEnd = pTime.add(const Duration(minutes: lockWindowMinutes));
      if (now.isAfter(pTime) && now.isBefore(pEnd)) {
        final remaining = pEnd.difference(now).inMinutes;
        return {
          'isLocked': true,
          'prayerName': prayer['name'],
          'remainingMinutes': remaining,
          'message': 'Salah Focus Active for ${prayer['name']}. Apps can wait.',
        };
      }
    }

    for (var prayer in prayers) {
      final pTime = prayer['time'] as DateTime;
      if (now.isBefore(pTime)) {
        final untilNext = pTime.difference(now).inMinutes;
        return {
          'isLocked': false,
          'nextPrayer': prayer['name'],
          'minutesUntilNext': untilNext,
          'message': 'Next: ${prayer['name']} in ${untilNext ~/ 60}h ${untilNext % 60}m',
        };
      }
    }

    return {
      'isLocked': false,
      'nextPrayer': 'Fajr',
      'minutesUntilNext': 360,
      'message': 'All daily prayers completed today. Alhamdulillah.',
    };
  }
}
