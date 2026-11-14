package com.ns21arb

import android.app.KeyguardManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import androidx.core.app.NotificationCompat

/**
 * Builds the incoming-trip notification natively, without waiting for the Flutter engine.
 *
 * - Screen OFF or locked: full-screen intent (wakes the screen and opens the trip screen).
 * - Screen ON: heads-up banner (the looping ringtone is started by the caller).
 * - Both states carry "Accept" / "Decline" actions that bring MainActivity to the foreground.
 */
object TripNotificationBuilder {

    // Must match fcm_setup.dart / notification_service.dart / main.dart. Android locks a
    // channel's sound and importance on first creation, so never change the config below
    // without bumping the ID.
    const val CHANNEL_ID = "critical_v2"
    const val EXTRA_TRIP_ACTION = "trip_action"
    const val ACTION_ACCEPT = "accept"
    const val ACTION_DECLINE = "decline"

    private const val TIMEOUT_MS = 60_000L
    private const val SLOT_CONTENT = 0
    private const val SLOT_FULL_SCREEN = 1
    private const val SLOT_ACCEPT = 2
    private const val SLOT_DECLINE = 3
    private const val SLOT_DISMISS = 4
    private const val SLOTS_PER_NOTIFICATION = 5

    fun isScreenOffOrLocked(context: Context): Boolean {
        val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        val keyguard = context.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        return !power.isInteractive || keyguard.isKeyguardLocked
    }

    fun show(context: Context, title: String, body: String, extras: Map<String, String>) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val sound = soundUri(context)
        ensureChannel(manager, sound)

        val tripId = extras["tripId"] ?: extras["id"] ?: ""
        val id = if (tripId.isNotEmpty()) tripId.hashCode() else System.currentTimeMillis().toInt()

        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.mipmap.launcher_icon)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setSound(sound)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setTimeoutAfter(TIMEOUT_MS)
            .setContentIntent(activityIntent(context, id, SLOT_CONTENT, extras, null))
            .setDeleteIntent(stopRingtoneIntent(context, id))
            .addAction(0, "قبول", activityIntent(context, id, SLOT_ACCEPT, extras, ACTION_ACCEPT))
            .addAction(0, "رفض", activityIntent(context, id, SLOT_DECLINE, extras, ACTION_DECLINE))

        if (isScreenOffOrLocked(context)) {
            builder.setFullScreenIntent(activityIntent(context, id, SLOT_FULL_SCREEN, extras, null), true)
        }

        manager.notify(id, builder.build())
    }

    private fun soundUri(context: Context): Uri {
        val resId = context.resources.getIdentifier("notification", "raw", context.packageName)
        return if (resId != 0) {
            Uri.parse("android.resource://${context.packageName}/$resId")
        } else {
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        }
    }

    private fun ensureChannel(manager: NotificationManager, sound: Uri) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return

        val audio = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()

        val channel = NotificationChannel(
            CHANNEL_ID, "طلبات الرحلات", NotificationManager.IMPORTANCE_MAX
        ).apply {
            description = "إشعارات فورية لطلبات الرحلات"
            enableLights(true)
            lightColor = Color.YELLOW
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 400, 200, 400, 200, 400)
            setSound(sound, audio)
            setShowBadge(true)
            lockscreenVisibility = NotificationCompat.VISIBILITY_PUBLIC
        }
        manager.createNotificationChannel(channel)
    }

    // Each (notification, slot) pair needs its own request code, otherwise the actions
    // would overwrite each other's extras.
    private fun requestCode(id: Int, slot: Int) = id * SLOTS_PER_NOTIFICATION + slot

    private fun activityIntent(
        context: Context,
        id: Int,
        slot: Int,
        extras: Map<String, String>,
        tripAction: String?
    ): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            extras.forEach { (key, value) -> putExtra(key, value) }
            if (tripAction != null) putExtra(EXTRA_TRIP_ACTION, tripAction)
        }
        return PendingIntent.getActivity(
            context, requestCode(id, slot), intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun stopRingtoneIntent(context: Context, id: Int): PendingIntent {
        val intent = Intent(context, RingtoneStopReceiver::class.java)
        return PendingIntent.getBroadcast(
            context, requestCode(id, SLOT_DISMISS), intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}
