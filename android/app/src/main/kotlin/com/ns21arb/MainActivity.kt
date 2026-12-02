package com.ns21arb

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private val CHANNEL = "com.ns21arb/permissions"

    // Kept so onNewIntent (below) can push data to Dart directly, for the
    // case where the app is already running (foreground/background, NOT
    // killed) and the Captain taps/auto-opens via a new trip-request
    // notification — that's a plain Activity resume via a new Intent, which
    // never goes through main()/getInitialMessage() again, so without this
    // the app would come to the foreground on WHATEVER screen it already
    // had open instead of the ride-accept screen.
    private var methodChannel: MethodChannel? = null

    // Keeps intent (used by getInitialTripIntent below) current when this
    // singleTask Activity is RE-launched (e.g. tapping a second trip-request
    // notification while the app is already running/backgrounded) instead
    // of created fresh — without this override, intent would still point
    // at the ORIGINAL launch intent, not the new trip's data.
    // ⚠️ RINGTONE STOP (2026-08-12): onResume() fires in EVERY case that
    // brings this Activity to an interactive foreground state — cold start,
    // warm resume via onNewIntent, or a normal app-switch back — so this one
    // override reliably covers "stop the ride ringtone the moment the
    // Captain is actually looking at the app", regardless of which path got
    // them here (native direct-launch, full-screen intent, or a manual
    // notification tap).
    override fun onResume() {
        super.onResume()
        MyFirebaseMessagingService.isAppForeground = true
        // stopRingtoneWithGrace (not stopRingtone) — guarantees the ringtone
        // was actually audible for a moment even when the app opens almost
        // instantly (see MyFirebaseMessagingService.MIN_RING_MS).
        MyFirebaseMessagingService.stopRingtoneWithGrace()
    }

    override fun onPause() {
        MyFirebaseMessagingService.isAppForeground = false
        super.onPause()
    }

    // Maps "Share" -> ACTION_SEND text/plain; re-shape into ACTION_VIEW so app_links picks it up.
    private fun Intent.asSharedLinkOrSelf(): Intent {
        if (action != Intent.ACTION_SEND || type != "text/plain") return this
        val url = Regex("https?://\\S+").find(getStringExtra(Intent.EXTRA_TEXT) ?: return this)?.value ?: return this
        return Intent(this).apply {
            action = Intent.ACTION_VIEW
            data = Uri.parse(url)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        intent = intent.asSharedLinkOrSelf()
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(newIntent: Intent) {
        val intent = newIntent.asSharedLinkOrSelf()
        super.onNewIntent(intent)
        setIntent(intent)

        val extras = intent.extras
        if (extras != null && extras.getString("action") == "new_trip_request") {
            val map = HashMap<String, String>()
            for (key in extras.keySet()) {
                val value = extras.get(key)
                if (value is String) map[key] = value
            }
            methodChannel?.invokeMethod("onTripIntentReceived", map)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel = channel
        channel
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // ✅ Fallback cold-start navigation source: the native
                    // new_trip_request notification (MyFirebaseMessagingService)
                    // launches the app via a plain custom Intent, NOT through
                    // the firebase_messaging plugin's own tracked notification
                    // flow — so FirebaseMessaging.instance.getInitialMessage()
                    // on the Dart side returns null for it. main.dart calls
                    // this as a fallback in that case, reading the trip data
                    // directly from the launch Intent's extras instead.
                    "getInitialTripIntent" -> {
                        val extras = intent?.extras
                        if (extras != null && extras.getString("action") == "new_trip_request") {
                            val map = HashMap<String, String>()
                            for (key in extras.keySet()) {
                                val value = extras.get(key)
                                if (value is String) map[key] = value
                            }
                            result.success(map)
                        } else {
                            result.success(null)
                        }
                    }

                    // ✅ Pure check (no Settings side-effect) for whether
                    // full-screen-intent is currently usable — used by
                    // notification_fix_dialog.dart to decide whether the
                    // "fix now" flow needs to touch this at all.
                    "canUseFullScreenIntent" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            val notificationManager =
                                getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                            result.success(notificationManager.canUseFullScreenIntent())
                        } else {
                            result.success(true)
                        }
                    }

                    // ✅ Full Screen Intent Permission (Android 14+)
                    "requestFullScreenIntent" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            val notificationManager =
                                getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                            if (!notificationManager.canUseFullScreenIntent()) {
                                val intent = Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT)
                                intent.data = Uri.parse("package:$packageName")
                                startActivity(intent)
                                result.success(false)
                            } else {
                                result.success(true)
                            }
                        } else {
                            result.success(true)
                        }
                    }

                    // ✅ Check if Battery Optimization is Disabled
                    "isBatteryOptimizationDisabled" -> {
                        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
                        val isIgnoring = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            powerManager.isIgnoringBatteryOptimizations(packageName)
                        } else {
                            true
                        }
                        result.success(isIgnoring)
                    }

                    // ✅ Same as above (for compatibility with notification_fix_dialog.dart)
                    "isIgnoringBatteryOptimizations" -> {
                        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
                        val isIgnoring = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            powerManager.isIgnoringBatteryOptimizations(packageName)
                        } else {
                            true
                        }
                        result.success(isIgnoring)
                    }

                    // ✅ Open Battery Optimization Settings
                    "openBatteryOptimizationSettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                                intent.data = Uri.parse("package:$packageName")
                                startActivity(intent)
                                result.success(true)
                            } else {
                                result.success(true)
                            }
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    // ✅ Same as above (for compatibility)
                    // ⚠️ UX FIX (2026-08-09): previously used
                    // ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, which shows
                    // a modal system dialog whose positive button is the raw
                    // AOSP string for this permission ("IGNORE battery
                    // optimizations") — in Arabic that renders as "تجاهل"
                    // ("Ignore/Dismiss"), which Captains read as "skip this"
                    // rather than "yes, allow". We can't edit that OS string
                    // (it's not ours to translate), so instead we open the
                    // full battery Settings LIST page, where the same
                    // permission is a clearer "غير مقيد / مقيد" (Unrestricted
                    // / Restricted) toggle instead of an Allow/Ignore prompt.
                    "openBatterySettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                val intent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                                startActivity(intent)
                                result.success(true)
                            } else {
                                result.success(true)
                            }
                        } catch (e: Exception) {
                            // Fallback: some OEMs (rare) don't ship the settings-list
                            // action — fall back to the direct prompt rather than
                            // failing silently.
                            try {
                                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                                intent.data = Uri.parse("package:$packageName")
                                startActivity(intent)
                                result.success(true)
                            } catch (e2: Exception) {
                                result.success(false)
                            }
                        }
                    }

                    // ✅ Check if Overlay Permission is Granted
                    "canDrawOverlays" -> {
                        val canDraw = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            Settings.canDrawOverlays(this)
                        } else {
                            true
                        }
                        result.success(canDraw)
                    }

                    // ✅ Open Overlay Permission Settings
                    "openOverlaySettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                    Uri.parse("package:$packageName")
                                )
                                startActivity(intent)
                                result.success(true)
                            } else {
                                result.success(true)
                            }
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    // Only OEMs with a real, direct autostart screen (see AutostartIntentResolver).
                    "canOpenAutostartScreen" -> {
                        result.success(AutostartIntentResolver.resolve(this) != null)
                    }

                    "openAutostartSettings" -> {
                        val intent = AutostartIntentResolver.resolve(this)
                        if (intent == null) {
                            result.success(false)
                        } else {
                            try {
                                startActivity(intent)
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                    }

                    // ✅ Check if Notifications are Enabled
                    "areNotificationsEnabled" -> {
                        val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                        val enabled = notificationManager.areNotificationsEnabled()
                        result.success(enabled)
                    }

                    // ✅ Open Notification Settings
                    "openNotificationSettings" -> {
                        try {
                            val intent = Intent().apply {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    action = Settings.ACTION_APP_NOTIFICATION_SETTINGS
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                } else {
                                    action = Settings.ACTION_APPLICATION_DETAILS_SETTINGS
                                    data = Uri.parse("package:$packageName")
                                }
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    // ✅ Get Device Manufacturer
                    "getDeviceManufacturer" -> {
                        result.success(Build.MANUFACTURER)
                    }

                    else -> result.notImplemented()
                }
            }
    }

}
