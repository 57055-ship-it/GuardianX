package com.mirza.guardianx

import android.accessibilityservice.AccessibilityService
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

/**
 * Official Android AccessibilityService providing two parental-control safeguards:
 * 1. Anti-Force-Stop & Anti-Uninstall Settings Guard:
 *    Inspects ONLY System Settings / Package Installer screens (never messages or passwords)
 *    to block unauthorized access to GuardianX's Force Stop, Uninstall, Clear Storage,
 *    Device Admin deactivation, or Accessibility/Usage permission revocation screens.
 * 2. Instant (0ms) event-driven app blocking alongside AppBlockerService.
 */
class GuardianProtectionAccessibilityService : AccessibilityService() {

    private var lastTamperActionTime: Long = 0
    private var lastBlockedPkg: String? = null
    private var lastBlockTime: Long = 0

    override fun onServiceConnected() {
        super.onServiceConnected()
        BlockerManager.initialize(applicationContext)
        if (BlockerManager.isChildProtectionActive(applicationContext) ||
            BlockerManager.getBlockedPackages(applicationContext).isNotEmpty()
        ) {
            AppBlockerService.startService(applicationContext)
        }
        Log.i(TAG, "GuardianProtectionAccessibilityService connected.")
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return
        val pkg = event.packageName?.toString() ?: return
        if (pkg == applicationContext.packageName) return

        val now = System.currentTimeMillis()
        BlockerManager.initialize(applicationContext)

        // 1. Instant app-blocking interception for parent-blocked apps
        if (event.eventType == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED &&
            BlockerManager.isBlocked(applicationContext, pkg)
        ) {
            if (pkg != lastBlockedPkg || (now - lastBlockTime) > 1000) {
                lastBlockedPkg = pkg
                lastBlockTime = now
                Log.w(TAG, "Instant-blocking restricted app via AccessibilityService: $pkg")
                performGlobalAction(GLOBAL_ACTION_HOME)
                BlockerManager.blockCurrentApp(applicationContext, pkg)
            }
            return
        }

        // 2. Anti-Force-Stop & Anti-Tamper Settings Guard (ONLY for child-protected devices)
        if (!BlockerManager.isChildProtectionActive(applicationContext)) return
        if (BlockerManager.isMaintenanceUnlocked(applicationContext)) return
        if (!SETTINGS_PACKAGES.contains(pkg)) return

        // Watchdog: ensure AppBlockerService stays alive
        AppBlockerService.startService(applicationContext)

        val rootNode = rootInActiveWindow ?: return
        try {
            val collectedText = StringBuilder()
            collectVisibleText(rootNode, collectedText, 0)
            val screenText = collectedText.toString().lowercase()

            if (screenText.isBlank()) return

            val referencesGuardianX = screenText.contains("guardianx") ||
                screenText.contains("com.mirza.guardianx")

            if (!referencesGuardianX) return

            val matchedRisk = TAMPER_KEYWORDS.firstOrNull { screenText.contains(it) }
            if (matchedRisk != null) {
                if (now - lastTamperActionTime > 1200) {
                    lastTamperActionTime = now
                    val reason = "Attempted to access '$matchedRisk' for GuardianX in System Settings"
                    Log.w(TAG, "ANTI-TAMPER TRIGGERED: $reason ($pkg)")

                    // Kick child immediately out of the Force Stop / Uninstall / Deactivate page
                    performGlobalAction(GLOBAL_ACTION_BACK)
                    performGlobalAction(GLOBAL_ACTION_HOME)

                    BlockerManager.recordTamperEvent(applicationContext, reason, pkg)
                    BlockerManager.blockTamperAttempt(applicationContext, reason)
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "Accessibility inspection error: ${e.message}")
        } finally {
            try {
                @Suppress("DEPRECATION")
                rootNode.recycle()
            } catch (_: Exception) {}
        }
    }

    override fun onInterrupt() {
        Log.w(TAG, "GuardianProtectionAccessibilityService interrupted.")
    }

    private fun collectVisibleText(node: AccessibilityNodeInfo?, out: StringBuilder, depth: Int) {
        if (node == null || depth > 12 || out.length > 4000) return
        val text = node.text
        if (!text.isNullOrBlank()) {
            out.append(text).append(' ')
        }
        val desc = node.contentDescription
        if (!desc.isNullOrBlank()) {
            out.append(desc).append(' ')
        }
        val count = node.childCount
        for (i in 0 until count) {
            val child = node.getChild(i) ?: continue
            try {
                collectVisibleText(child, out, depth + 1)
            } finally {
                try {
                    @Suppress("DEPRECATION")
                    child.recycle()
                } catch (_: Exception) {}
            }
        }
    }

    companion object {
        private const val TAG = "GuardianAccessGuard"

        // Strictly limited to OS Settings / Package Installer screens (never user apps/messages)
        private val SETTINGS_PACKAGES = setOf(
            "com.android.settings",
            "com.samsung.android.settings",
            "com.miui.securitycenter",
            "com.coloros.safecenter",
            "com.oplus.safecenter",
            "com.vivo.permissionmanager",
            "com.huawei.systemmanager",
            "com.google.android.packageinstaller",
            "com.android.packageinstaller",
            "com.google.android.permissioncontroller",
            "com.android.permissioncontroller"
        )

        // Sensitive controls inside GuardianX's Settings pages that disable protection
        private val TAMPER_KEYWORDS = listOf(
            "force stop",
            "uninstall",
            "clear storage",
            "clear data",
            "deactivate",
            "remove active admin",
            "disable this admin",
            "stop service",
            "turn off",
            "revoke"
        )
    }
}
