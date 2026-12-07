package com.mirza.guardianx

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject

object BlockerManager {
    private const val TAG = "BlockerManager"
    private const val PREFS_NAME = "guardianx_blocker_prefs"
    private const val KEY_BLOCKED_PACKAGES = "blocked_packages"
    private const val KEY_CHILD_PROTECTION_ACTIVE = "child_protection_active"
    private const val KEY_MAINTENANCE_UNLOCK_UNTIL = "maintenance_unlock_until"
    private const val KEY_PENDING_TAMPER_EVENTS = "pending_tamper_events"

    private val blockedPackages = mutableSetOf<String>()
    private var isInitialized = false

    // System packages and critical apps that must never be blocked
    private val SYSTEM_WHITELIST = setOf(
        "com.mirza.guardianx",
        "com.guardianx.app",
        "com.example.guardianx",
        "com.android.systemui",
        "com.android.launcher",
        "com.sec.android.app.launcher",
        "com.google.android.apps.nexuslauncher",
        "com.android.dialer",
        "com.google.android.dialer",
        "com.samsung.android.dialer",
        "com.android.server.telecom"
    )

    fun initialize(context: Context) {
        if (isInitialized) return
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val saved = prefs.getStringSet(KEY_BLOCKED_PACKAGES, emptySet()) ?: emptySet()
        synchronized(blockedPackages) {
            blockedPackages.clear()
            blockedPackages.addAll(saved)
        }
        isInitialized = true
        Log.d(TAG, "Initialized with ${blockedPackages.size} blocked packages: $blockedPackages")
    }

    fun setChildProtectionActive(context: Context, active: Boolean) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putBoolean(KEY_CHILD_PROTECTION_ACTIVE, active).apply()
        Log.i(TAG, "Child protection active set to: $active")
        if (active) {
            AppBlockerService.startService(context)
        } else if (getBlockedPackages(context).isEmpty()) {
            AppBlockerService.stopService(context)
        }
    }

    fun isChildProtectionActive(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_CHILD_PROTECTION_ACTIVE, false)
    }

    fun setMaintenanceUnlock(context: Context, durationSeconds: Int) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val untilMs = if (durationSeconds <= 0) 0L else System.currentTimeMillis() + (durationSeconds * 1000L)
        prefs.edit().putLong(KEY_MAINTENANCE_UNLOCK_UNTIL, untilMs).apply()
        Log.i(TAG, "Maintenance unlock window updated: ${durationSeconds}s")
    }

    fun isMaintenanceUnlocked(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val untilMs = prefs.getLong(KEY_MAINTENANCE_UNLOCK_UNTIL, 0L)
        return untilMs > System.currentTimeMillis()
    }

    fun recordTamperEvent(context: Context, reason: String, targetPackage: String? = null) {
        try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_PENDING_TAMPER_EVENTS, "[]") ?: "[]"
            val arr = try { JSONArray(raw) } catch (_: Exception) { JSONArray() }
            val obj = JSONObject().apply {
                put("reason", reason)
                put("targetPackage", targetPackage ?: "")
                put("timestamp", System.currentTimeMillis())
            }
            arr.put(obj)
            // Keep at most 20 queued events
            val trimmed = JSONArray()
            val start = if (arr.length() > 20) arr.length() - 20 else 0
            for (i in start until arr.length()) {
                trimmed.put(arr.get(i))
            }
            prefs.edit().putString(KEY_PENDING_TAMPER_EVENTS, trimmed.toString()).apply()
        } catch (e: Exception) {
            Log.e(TAG, "Failed to record tamper event: ${e.message}")
        }
    }

    fun consumePendingTamperEvents(context: Context): List<Map<String, Any>> {
        val result = mutableListOf<Map<String, Any>>()
        try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_PENDING_TAMPER_EVENTS, "[]") ?: "[]"
            val arr = try { JSONArray(raw) } catch (_: Exception) { JSONArray() }
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                result.add(
                    mapOf(
                        "reason" to obj.optString("reason", "Protection tamper attempt"),
                        "targetPackage" to obj.optString("targetPackage", ""),
                        "timestamp" to obj.optLong("timestamp", System.currentTimeMillis())
                    )
                )
            }
            if (result.isNotEmpty()) {
                prefs.edit().putString(KEY_PENDING_TAMPER_EVENTS, "[]").apply()
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to consume tamper events: ${e.message}")
        }
        return result
    }

    fun setBlockedPackages(context: Context, packages: Collection<String>) {
        synchronized(blockedPackages) {
            blockedPackages.clear()
            blockedPackages.addAll(packages.map { it.trim() }.filter { it.isNotEmpty() && !SYSTEM_WHITELIST.contains(it) })
        }
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putStringSet(KEY_BLOCKED_PACKAGES, HashSet(blockedPackages)).apply()
        Log.d(TAG, "Updated blocked packages: $blockedPackages")

        // Keep AppBlockerService running if any app is blocked OR child protection is active
        if (blockedPackages.isNotEmpty() || isChildProtectionActive(context)) {
            AppBlockerService.startService(context)
        }
    }

    fun getBlockedPackages(context: Context): Set<String> {
        initialize(context)
        synchronized(blockedPackages) {
            return HashSet(blockedPackages)
        }
    }

    fun isBlocked(context: Context, packageName: String?): Boolean {
        if (packageName.isNullOrBlank()) return false
        if (SYSTEM_WHITELIST.contains(packageName)) return false
        initialize(context)
        synchronized(blockedPackages) {
            return blockedPackages.contains(packageName)
        }
    }

    fun getAppLabel(context: Context, packageName: String): String {
        return try {
            val pm = context.packageManager
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getApplicationInfo(packageName, PackageManager.ApplicationInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getApplicationInfo(packageName, 0)
            }
            pm.getApplicationLabel(info).toString()
        } catch (e: Exception) {
            packageName.substringAfterLast('.')
        }
    }

    fun blockCurrentApp(context: Context, packageName: String) {
        val appName = getAppLabel(context, packageName)
        Log.w(TAG, "INTERCEPTING BLOCKED APP: $packageName ($appName)")

        // 1. Kick out of blocked application to Home screen immediately
        try {
            val homeIntent = Intent(Intent.ACTION_MAIN).apply {
                addCategory(Intent.CATEGORY_HOME)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            context.startActivity(homeIntent)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to launch home intent: ${e.message}")
        }

        // 2. Launch BlockedAppActivity over the screen
        try {
            val blockIntent = Intent(context, BlockedAppActivity::class.java).apply {
                putExtra("package_name", packageName)
                putExtra("app_name", appName)
                putExtra("is_tamper_lock", false)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            context.startActivity(blockIntent)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to launch BlockedAppActivity: ${e.message}")
        }
    }

    fun blockTamperAttempt(context: Context, reason: String) {
        Log.w(TAG, "BLOCKING TAMPER ATTEMPT: $reason")
        try {
            val blockIntent = Intent(context, BlockedAppActivity::class.java).apply {
                putExtra("package_name", context.packageName)
                putExtra("app_name", "GuardianX Protection")
                putExtra("is_tamper_lock", true)
                putExtra("tamper_reason", reason)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            context.startActivity(blockIntent)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to launch Tamper Lock BlockedAppActivity: ${e.message}")
        }
    }
}
