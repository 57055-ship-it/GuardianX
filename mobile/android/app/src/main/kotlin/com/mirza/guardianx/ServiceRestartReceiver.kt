package com.mirza.guardianx

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

class ServiceRestartReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null) return
        BlockerManager.initialize(context)
        if (BlockerManager.isChildProtectionActive(context) ||
            BlockerManager.getBlockedPackages(context).isNotEmpty()
        ) {
            Log.i("ServiceRestartReceiver", "Restarting AppBlockerService to maintain child protection.")
            AppBlockerService.startService(context)
        }
    }
}
