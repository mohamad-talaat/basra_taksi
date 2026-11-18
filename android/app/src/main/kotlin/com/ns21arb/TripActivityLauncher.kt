package com.ns21arb

import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.util.Log

/** Jumps straight to the trip screen while the Captain is using another app. */
object TripActivityLauncher {
    private const val TAG = "TripActivityLauncher"

    fun tryLaunch(context: Context, extras: Map<String, String>): Boolean {
        if (TripNotificationBuilder.isScreenOffOrLocked(context)) return false
        if (!Settings.canDrawOverlays(context)) return false

        return try {
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
                extras.forEach { (key, value) -> putExtra(key, value) }
            }
            context.startActivity(intent)
            true
        } catch (e: Exception) {
            Log.e(TAG, "Direct launch failed, notification fallback stays active: $e")
            false
        }
    }
}