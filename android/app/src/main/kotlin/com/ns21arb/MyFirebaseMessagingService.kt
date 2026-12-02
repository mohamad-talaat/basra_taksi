package com.ns21arb

import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.SetOptions
import android.util.Log
import android.app.NotificationManager
import android.app.NotificationChannel
import android.content.Context
import android.os.Build
import androidx.core.app.NotificationCompat
import android.app.PendingIntent
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.os.PowerManager
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper

class MyFirebaseMessagingService : FirebaseMessagingService() {

    companion object {
        // ⚠️ RINGTONE (2026-08-12): plays natively via MediaPlayer instead of
        // relying solely on the NotificationChannel's own sound. Reasons:
        //   1. Guaranteed to start immediately, in pure Kotlin, with ZERO
        //      dependency on the Flutter engine being alive/initialized —
        //      the exact requirement here (ring even before Flutter is up).
        //   2. Loops like a real incoming call, and — critically — we get a
        //      handle to actually STOP it the moment the Captain opens the
        //      app, which a channel-level notification sound alone can't do
        //      (that only plays once, briefly, and can't be silenced on
        //      demand from MainActivity).
        // Static so MainActivity can reach in and stop it on resume.
        @Volatile private var ringtonePlayer: MediaPlayer? = null
        private val stopHandler = Handler(Looper.getMainLooper())
        private var stopRunnable: Runnable? = null
        // ⚠️ RACE-CONDITION FIX (2026-08-12): the direct-launch in
        // onMessageReceived() brings MainActivity to the foreground almost
        // INSTANTLY — often within the same handful of milliseconds it takes
        // MediaPlayer to even start playing. If onResume() called
        // stopRingtone() immediately and unconditionally, it could release
        // the player before a single frame of audio was ever heard (or
        // worse, race a not-yet-started player). MIN_RING_MS guarantees at
        // least a brief, genuinely audible ring no matter how fast the app
        // opens — matching a real incoming-call ringtone's behavior instead
        // of silently vanishing the instant the screen appears.
        private const val MIN_RING_MS = 1800L
        @Volatile private var ringStartedAt: Long = 0L

        // true only while MainActivity is resumed (app visible & interactive).
        // Used to skip the native heads-up/accept-decline notification: in the
        // foreground, Flutter shows a light in-app banner instead.
        @Volatile var isAppForeground: Boolean = false

        fun stopRingtone() {
            try {
                stopRunnable?.let { stopHandler.removeCallbacks(it) }
                stopRunnable = null
                ringtonePlayer?.let {
                    if (it.isPlaying) it.stop()
                    it.release()
                }
                ringtonePlayer = null
                ringStartedAt = 0L
            } catch (e: Exception) {
                Log.e("FCM_Service", "⚠️ stopRingtone failed: $e")
            }
        }

        /// Called from MainActivity.onResume(). Respects MIN_RING_MS instead
        /// of always cutting the ringtone off instantly.
        fun stopRingtoneWithGrace() {
            val elapsed = System.currentTimeMillis() - ringStartedAt
            if (ringStartedAt == 0L || elapsed >= MIN_RING_MS) {
                stopRingtone()
            } else {
                val remaining = MIN_RING_MS - elapsed
                stopHandler.postDelayed({ stopRingtone() }, remaining)
            }
        }
    }

    private val TAG = "FCM_Service"

    override fun onMessageReceived(remoteMessage: RemoteMessage) {
        super.onMessageReceived(remoteMessage)

        Log.d(TAG, "📨 Message received from: ${remoteMessage.from}")
        Log.d(TAG, "📦 Data: ${remoteMessage.data}")

        val data = remoteMessage.data
        val action = data["action"] ?: ""
        val type   = data["type"]   ?: ""
        val isTripRequest = action == "new_trip_request" || type == "new_trip"

        // ⚠️ RELIABILITY FIX (2026-08-09): new_trip_request notifications are
        // now shown HERE, natively, instead of waiting on the Flutter
        // background isolate (main.dart::_firebaseMessagingBackgroundHandler).
        //
        // WHY: when the app is fully killed (swiped from recents, not just
        // backgrounded), showing the notification via Flutter requires
        // spinning up an entire new Flutter engine/Dart VM in a background
        // isolate just to call fcmLocalNotifications.show() once — this is
        // measurably slower than doing it natively, and on aggressive OEMs
        // (Xiaomi/Huawei/Oppo/etc.) that isolate spin-up is exactly the kind
        // of background work that gets killed/delayed, even with battery
        // optimisation disabled. The old code only called wakeScreen() here
        // and left the ENTIRE notification (incl. the full-screen intent
        // that actually auto-launches the app) up to that isolate — if it
        // was ever killed/delayed, the screen would light up with nothing
        // on it and the app would never auto-open. That is precisely the
        // bug being fixed.
        //
        // DUPLICATE-AVOIDANCE: the Flutter background handler now SKIPS
        // showing its own local notification specifically for
        // new_trip_request (see main.dart) so we don't reintroduce the old
        // double-notification bug — everything else (chat, trip_updates,
        // trip_cancelled) still goes through Flutter exactly as before.
        if (isTripRequest && isAppForeground) {
            Log.d(TAG, "[Native] app in foreground -> skipping system notification, Flutter shows in-app banner")
            return
        }

        if (isTripRequest) {
            val offOrLocked = TripNotificationBuilder.isScreenOffOrLocked(this)
            if (offOrLocked) wakeScreen()
            playRingtone()

            val title = data["notif_title"]?.takeIf { it.isNotBlank() } ?: "🚖 طلب رحلة جديد"
            val body  = data["notif_body"]?.takeIf { it.isNotBlank() }
                ?: ("من: " + (data["pickupAddress"]?.takeIf { it.isNotBlank() } ?: "موقع الراكب"))
            val launched = TripActivityLauncher.tryLaunch(this, data)
            Log.d(TAG, "[Native] trip request: directLaunch=$launched, offOrLocked=$offOrLocked")

            TripNotificationBuilder.show(this, title, body, data)
            Log.d(TAG, "🚨 [Native] new_trip_request notification shown directly (no Flutter isolate wait)")

        } else {
            Log.d(TAG, "➡️ تم تمرير الرسالة لطبقة Flutter لعرض الإشعار (لا عرض مزدوج)")
        }
    }

    override fun onNewToken(token: String) {
        super.onNewToken(token)
        Log.d(TAG, "🔑 New FCM Token: ${token.take(20)}...")

        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        prefs.edit().putString("flutter.fcm_token", token).apply()
        saveTokenToFirestore(token)
    }

    // ════════════════════════════════════════
    // 🔆 إيقاظ الشاشة
    // ════════════════════════════════════════
    private fun wakeScreen() {
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            @Suppress("DEPRECATION")
            val wl = pm.newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or
                PowerManager.ACQUIRE_CAUSES_WAKEUP or
                PowerManager.ON_AFTER_RELEASE,
                "$packageName:TripWakeLock"
            )
            wl.acquire(10_000L) // 10 ثواني كافية
            Log.d(TAG, "🔆 Screen woken up")
        } catch (e: Exception) {
            Log.e(TAG, "⚠️ Wake screen failed: $e")
        }
    }

    // ════════════════════════════════════════
    // 🔊 تشغيل نغمة الرحلة (Native — لا يعتمد على Flutter)
    // ════════════════════════════════════════
    private fun playRingtone() {
        try {
            stopRingtone() // safety: never let two overlap

            val soundResId = resources.getIdentifier("notification", "raw", packageName)
            val soundUri: Uri = if (soundResId != 0)
                Uri.parse("android.resource://" + packageName + "/" + soundResId)
            else
                RingtoneManager.getActualDefaultRingtoneUri(this, RingtoneManager.TYPE_RINGTONE)
                    ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)

            // ⚠️ SYNCHRONOUS prepare() on purpose (not prepareAsync()): a
            // short local raw-resource file prepares in a handful of
            // milliseconds, and doing it synchronously here means
            // start() runs and audio is ACTUALLY PLAYING before this
            // function returns — completely eliminating the race where
            // MainActivity's near-instant onResume() could call
            // stopRingtone() (releasing the player) before an async
            // onPreparedListener callback ever fired.
            val player = MediaPlayer().apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                )
                setDataSource(this@MyFirebaseMessagingService, soundUri)
                isLooping = true // rings continuously like an incoming call
                setVolume(1.0f, 1.0f) // full volume on the ringer/notification stream
                setOnErrorListener { _, what, extra ->
                    Log.e(TAG, "⚠️ Ringtone MediaPlayer error: what=" + what + " extra=" + extra)
                    true
                }
                prepare()
                start()
            }
            ringtonePlayer = player
            ringStartedAt = System.currentTimeMillis()
            Log.d(TAG, "🔊 [Native] Ringtone started (loops until app resumes)")

            // Safety net: auto-stop after 45s even if the Captain never
            // opens the app, so we never ring forever / drain the battery.
            stopRunnable = Runnable { stopRingtone() }
            stopHandler.postDelayed(stopRunnable!!, 45_000L)
        } catch (e: Exception) {
            Log.e(TAG, "⚠️ playRingtone failed: $e")
        }
    }

    // ════════════════════════════════════════
    // TASK2: إشعار إلغاء الرحلة للسائق
    // ════════════════════════════════════════
    private fun showTripCancelledNotification(tripId: String) {
        val channelId = "trip_cancelled_channel"
        val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId, "إلغاء الرحلات", NotificationManager.IMPORTANCE_HIGH
            ).apply {
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 400, 200, 400)
                setShowBadge(true)
                lockscreenVisibility = NotificationCompat.VISIBILITY_PUBLIC
            }
            notificationManager.createNotificationChannel(channel)
        }

        val intent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("type", "trip_cancelled")
            putExtra("tripId", tripId)
        }
        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        else PendingIntent.FLAG_UPDATE_CURRENT
        val contentPi = PendingIntent.getActivity(this, tripId.hashCode(), intent, piFlags)

        val notification = NotificationCompat.Builder(this, channelId)
            .setSmallIcon(R.mipmap.launcher_icon)
            .setContentTitle("تم إلغاء الرحلة")
            .setContentText("قام الراكب بإلغاء هذه الرحلة")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentIntent(contentPi)
            .build()

        notificationManager.notify(tripId.hashCode(), notification)
        Log.d(TAG, "✅ [TASK2] trip_cancelled notification shown for trip: $tripId")
    }

    // ════════════════════════════════════════
    // 🔑 حفظ الـ Token في Firestore
    // ════════════════════════════════════════
    private fun saveTokenToFirestore(token: String, retryCount: Int = 3) {
        val prefs  = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val userId = prefs.getString("flutter.current_user_id", null)
        if (userId.isNullOrEmpty()) {
            Log.w(TAG, "⚠️ User ID غير موجود - Token محفوظ محلياً فقط")
            return
        }

        val db   = FirebaseFirestore.getInstance()
        val data = hashMapOf(
            "fcmToken"              to token,
            "additionalData.fcmToken" to token,
            "lastTokenUpdate"       to com.google.firebase.Timestamp.now()
        )

        db.collection("users").document(userId)
            .set(data, SetOptions.merge())
            .addOnSuccessListener { Log.i(TAG, "✅ Token حُفظ في Firestore") }
            .addOnFailureListener { e ->
                Log.e(TAG, "❌ فشل حفظ Token ($retryCount): $e")
                if (retryCount > 0) {
                    android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                        saveTokenToFirestore(token, retryCount - 1)
                    }, 2000)
                }
            }
    }

    override fun onDeletedMessages() {
        super.onDeletedMessages()
        Log.w(TAG, "⚠️ تم حذف رسائل FCM - قد يحتاج التطبيق لإعادة المزامنة")
    }
}
