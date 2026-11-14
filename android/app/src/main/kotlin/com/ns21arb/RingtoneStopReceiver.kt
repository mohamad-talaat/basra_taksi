package com.ns21arb

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Stops the looping trip ringtone when the driver swipes the notification away. */
class RingtoneStopReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        MyFirebaseMessagingService.stopRingtone()
    }
}
