package com.mirza.guardianx

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.app.AppOpsManager
import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.os.Process
import android.provider.Settings
import android.text.TextUtils
import java.io.ByteArrayOutputStream

class MainActivity : FlutterFragmentActivity() {
    private val USAGE_CHANNEL = "com.guardianx/usage_stats"
    private val BLOCKER_CHANNEL = "com.guardianx/app_blocker"

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        BlockerManager.initialize(applicationContext)
        val blocked = BlockerManager.getBlockedPackages(applicationContext)
        if (BlockerManager.isChildProtectionActive(applicationContext) || blocked.isNotEmpty()) {
            AppBlockerService.startService(applicationContext)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, USAGE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasUsagePermission" -> {
                    result.success(checkUsageStatsPermission())
                }
                "openUsageSettings" -> {
                    result.success(openUsageAccessSettings())
                }
                "openAppDetails" -> {
                    result.success(openAppDetailsSettings())
                }
                "getAppLabel" -> {
                    val pkg = call.argument<String>("packageName")
                    if (pkg != null) {
                        result.success(getAppLabel(pkg))
                    } else {
                        result.error("INVALID_ARGUMENT", "packageName is required", null)
                    }
                }
                "getAppIcon" -> {
                    val pkg = call.argument<String>("packageName")
                    if (pkg != null) {
                        result.success(getAppIcon(pkg))
                    } else {
                        result.error("INVALID_ARGUMENT", "packageName is required", null)
                    }
                }
                else -> {
                    result.notImplemented()
                }
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BLOCKER_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestPermissions" -> {
                    result.success(openUsageAccessSettings())
                }
                "isAppBlockingEnabled" -> {
                    result.success(checkUsageStatsPermission())
                }
                "setBlockedApps" -> {
                    val rawPkgs = call.argument<List<String>>("packages")
                        ?: if (call.arguments is List<*>) {
                            @Suppress("UNCHECKED_CAST")
                            call.arguments as List<String>
                        } else null

                    if (rawPkgs != null) {
                        BlockerManager.setBlockedPackages(applicationContext, rawPkgs)
                        result.success(true)
                    } else {
                        result.error("INVALID_ARGUMENT", "packages list required", null)
                    }
                }
                "getBlockedApps" -> {
                    val blocked = BlockerManager.getBlockedPackages(applicationContext)
                    result.success(ArrayList(blocked))
                }
                "hasOverlayPermission" -> {
                    val hasOverlay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        Settings.canDrawOverlays(this)
                    } else {
                        true
                    }
                    result.success(hasOverlay)
                }
                "requestOverlayPermission" -> {
                    if (!hasOverlayPermission()) {
                        BlockerManager.setMaintenanceUnlock(applicationContext, 60)
                    }
                    result.success(openOverlaySettings())
                }
                "setChildProtectionActive" -> {
                    val active = call.argument<Boolean>("active") ?: false
                    BlockerManager.setChildProtectionActive(applicationContext, active)
                    result.success(true)
                }
                "isChildProtectionActive" -> {
                    result.success(BlockerManager.isChildProtectionActive(applicationContext))
                }
                "setMaintenanceUnlock" -> {
                    val durationSeconds = call.argument<Int>("durationSeconds") ?: 300
                    BlockerManager.setMaintenanceUnlock(applicationContext, durationSeconds)
                    result.success(true)
                }
                "isMaintenanceUnlocked" -> {
                    result.success(BlockerManager.isMaintenanceUnlocked(applicationContext))
                }
                "isDeviceAdminActive" -> {
                    result.success(isDeviceAdminActive())
                }
                "requestDeviceAdmin" -> {
                    if (!isDeviceAdminActive()) {
                        BlockerManager.setMaintenanceUnlock(applicationContext, 60)
                    }
                    result.success(requestDeviceAdminActivation())
                }
                "isAccessibilityServiceEnabled" -> {
                    result.success(isAccessibilityServiceEnabled())
                }
                "openAccessibilitySettings" -> {
                    if (!isAccessibilityServiceEnabled()) {
                        BlockerManager.setMaintenanceUnlock(applicationContext, 60)
                    }
                    result.success(openAccessibilitySettings())
                }
                "isBatteryOptimizationIgnored" -> {
                    result.success(isBatteryOptimizationIgnored())
                }
                "requestIgnoreBatteryOptimizations" -> {
                    if (!isBatteryOptimizationIgnored()) {
                        BlockerManager.setMaintenanceUnlock(applicationContext, 60)
                    }
                    result.success(requestIgnoreBatteryOptimizations())
                }
                "consumePendingTamperEvents" -> {
                    result.success(BlockerManager.consumePendingTamperEvents(applicationContext))
                }
                "stopBlockerService" -> {
                    BlockerManager.setChildProtectionActive(applicationContext, false)
                    BlockerManager.setBlockedPackages(applicationContext, emptyList())
                    AppBlockerService.stopService(applicationContext)
                    result.success(true)
                }
                "enablePrayerLock" -> {
                    result.success(true)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    private fun checkUsageStatsPermission(): Boolean {
        return try {
            val appOps = getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                appOps.unsafeCheckOpNoThrow(
                    AppOpsManager.OPSTR_GET_USAGE_STATS,
                    Process.myUid(),
                    packageName
                )
            } else {
                @Suppress("DEPRECATION")
                appOps.checkOpNoThrow(
                    AppOpsManager.OPSTR_GET_USAGE_STATS,
                    Process.myUid(),
                    packageName
                )
            }
            mode == AppOpsManager.MODE_ALLOWED
        } catch (e: Exception) {
            false
        }
    }

    private fun openUsageAccessSettings(): Boolean {
        return try {
            if (!checkUsageStatsPermission()) {
                BlockerManager.setMaintenanceUnlock(applicationContext, 60)
            }
            // ACTION_USAGE_ACCESS_SETTINGS opens the system screen titled 'Usage Access' / 'Apps with usage access'
            val intent = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (e: Exception) {
            try {
                val fallback = Intent(Settings.ACTION_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(fallback)
                true
            } catch (e2: Exception) {
                false
            }
        }
    }

    private fun openAppDetailsSettings(): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:$packageName")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun openOverlaySettings(): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val intent = Intent(
                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                    Uri.parse("package:$packageName")
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(intent)
                true
            } else {
                true
            }
        } catch (e: Exception) {
            try {
                val fallback = Intent(Settings.ACTION_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(fallback)
                true
            } catch (e2: Exception) {
                false
            }
        }
    }

    private fun getAppLabel(pkgName: String): String? {
        return try {
            val pm = packageManager
            val appInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getApplicationInfo(pkgName, PackageManager.ApplicationInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getApplicationInfo(pkgName, 0)
            }
            pm.getApplicationLabel(appInfo).toString()
        } catch (e: Exception) {
            null
        }
    }

    private fun getAppIcon(pkgName: String): ByteArray? {
        return try {
            val pm = packageManager
            val drawable = pm.getApplicationIcon(pkgName)
            val bitmap = when (drawable) {
                is BitmapDrawable -> drawable.bitmap
                else -> {
                    val width = if (drawable.intrinsicWidth > 0) drawable.intrinsicWidth else 96
                    val height = if (drawable.intrinsicHeight > 0) drawable.intrinsicHeight else 96
                    val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                    val canvas = Canvas(bmp)
                    drawable.setBounds(0, 0, canvas.width, canvas.height)
                    drawable.draw(canvas)
                    bmp
                }
            }
            val stream = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)
            stream.toByteArray()
        } catch (e: Exception) {
            null
        }
    }

    private fun hasOverlayPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(this)
        } else {
            true
        }
    }

    private fun isDeviceAdminActive(): Boolean {
        return try {
            val dpm = getSystemService(Context.DEVICE_POLICY_SERVICE) as? DevicePolicyManager
            val adminComponent = ComponentName(this, GuardianDeviceAdminReceiver::class.java)
            dpm?.isAdminActive(adminComponent) == true
        } catch (e: Exception) {
            false
        }
    }

    private fun requestDeviceAdminActivation(): Boolean {
        return try {
            val adminComponent = ComponentName(this, GuardianDeviceAdminReceiver::class.java)
            val intent = Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN).apply {
                putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, adminComponent)
                putExtra(
                    DevicePolicyManager.EXTRA_ADD_EXPLANATION,
                    "Enable GuardianX Device Administrator to prevent unauthorized uninstallation of child protection."
                )
            }
            startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun isAccessibilityServiceEnabled(): Boolean {
        return try {
            val enabledServices = Settings.Secure.getString(
                contentResolver,
                Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
            ) ?: return false
            val expectedName = ComponentName(
                this,
                GuardianProtectionAccessibilityService::class.java
            ).flattenToString()
            val expectedShort = ComponentName(
                this,
                GuardianProtectionAccessibilityService::class.java
            ).flattenToShortString()
            val splitter = TextUtils.SimpleStringSplitter(':')
            splitter.setString(enabledServices)
            while (splitter.hasNext()) {
                val component = splitter.next()
                if (component.equals(expectedName, ignoreCase = true) ||
                    component.equals(expectedShort, ignoreCase = true)
                ) {
                    return true
                }
            }
            false
        } catch (e: Exception) {
            false
        }
    }

    private fun openAccessibilitySettings(): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun isBatteryOptimizationIgnored(): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                pm?.isIgnoringBatteryOptimizations(packageName) == true
            } else {
                true
            }
        } catch (e: Exception) {
            false
        }
    }

    private fun requestIgnoreBatteryOptimizations(): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                    data = Uri.parse("package:$packageName")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(intent)
                true
            } else {
                true
            }
        } catch (e: Exception) {
            try {
                val fallback = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(fallback)
                true
            } catch (_: Exception) {
                false
            }
        }
    }
}
