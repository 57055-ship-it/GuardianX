package com.mirza.guardianx

import android.app.admin.DeviceAdminReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

class GuardianDeviceAdminReceiver : DeviceAdminReceiver() {

    override fun onEnabled(context: Context, intent: Intent) {
        super.onEnabled(context, intent)
        Log.i(TAG, "GuardianX Device Administrator enabled.")
    }

    override fun onDisableRequested(context: Context, intent: Intent): CharSequence {
        Log.w(TAG, "Attempt to disable GuardianX Device Administrator detected.")
        if (BlockerManager.isChildProtectionActive(context) && !BlockerManager.isMaintenanceUnlocked(context)) {
            BlockerManager.recordTamperEvent(
                context,
                "Attempted to deactivate GuardianX Device Administrator (uninstall protection)",
                context.packageName
            )
            return "GuardianX Parental Protection is active. Disabling Device Administrator requires parent authorization and notifies your parent immediately."
        }
        return "Deactivating GuardianX Device Administrator."
    }

    override fun onDisabled(context: Context, intent: Intent) {
        super.onDisabled(context, intent)
        Log.w(TAG, "GuardianX Device Administrator disabled.")
        if (BlockerManager.isChildProtectionActive(context) && !BlockerManager.isMaintenanceUnlocked(context)) {
            BlockerManager.recordTamperEvent(
                context,
                "GuardianX Device Administrator was disabled without parent authorization",
                context.packageName
            )
        }
    }

    companion object {
        private const val TAG = "GuardianDeviceAdmin"
    }
}
