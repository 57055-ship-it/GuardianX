package com.mirza.guardianx

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) return
        if (intent.action == Intent.ACTION_BOOT_COMPLETED ||
            intent.action == "android.intent.action.QUICKBOOT_POWERON"
        ) {
            Log.d("BootReceiver", "Device boot completed, checking protection & blocked packages...")
            BlockerManager.initialize(context)
            val blocked = BlockerManager.getBlockedPackages(context)
            if (BlockerManager.isChildProtectionActive(context) || blocked.isNotEmpty()) {
                Log.d("BootReceiver", "Starting AppBlockerService (protected=${BlockerManager.isChildProtectionActive(context)}, blocked=${blocked.size})")
                AppBlockerService.startService(context)
            }
        }
    }
}

