import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/services/notification/websocket_notification_service.dart';
import 'package:basra_taksi/services/chat_service/sound_service.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/utils/safe_log.dart';

final fcmLocalNotifications = FlutterLocalNotificationsPlugin();

bool _notifChannelsInitialized = false;

Future<void> initNotificationChannels() async {
  if (_notifChannelsInitialized) return;
  _notifChannelsInitialized = true;

  const androidSettings =
      AndroidInitializationSettings('@mipmap/launcher_icon');
  const iosSettings = DarwinInitializationSettings();
  const initSettings =
      InitializationSettings(android: androidSettings, iOS: iosSettings);

  await fcmLocalNotifications.initialize(initSettings);

  final androidPlugin = fcmLocalNotifications
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  await androidPlugin?.createNotificationChannel(
    const AndroidNotificationChannel(
      'critical_v2',
      'رحلات جديدة',
      description: 'إشعارات الرحلات الجديدة للسائقين',
      importance: Importance.max,
      playSound: true,
      sound: RawResourceAndroidNotificationSound('notification'),
      enableVibration: true,
      enableLights: true,
    ),
  );

  await androidPlugin?.createNotificationChannel(
    const AndroidNotificationChannel(
      'new_trip_channel',
      'طلبات رحلة جديدة',
      description: 'إشعارات طلبات الرحلة الجديدة للسائقين',
      importance: Importance.max,
      playSound: true,
      sound: RawResourceAndroidNotificationSound('notification'),
      enableVibration: true,
      enableLights: true,
    ),
  );

  await androidPlugin?.createNotificationChannel(
    const AndroidNotificationChannel(
      'trip_updates',
      'تحديثات الرحلة',
      description: 'تحديثات حالة الرحلة والتعديلات',
      importance: Importance.high,
      playSound: true,
      enableVibration: true,
    ),
  );

  await androidPlugin?.createNotificationChannel(
    const AndroidNotificationChannel(
      'taksi_notifications',
      'إشعارات عامة',
      description: 'تحديثات الرحلة والشات',
      importance: Importance.high,
      playSound: true,
    ),
  );

  logger.i('✅ [FCM] تم تهيئة قنوات الإشعار');
}

/// Context-free in-app banner. Uses Get.rawSnackbar instead of a custom
/// Overlay-based toast: GetX's snackbar is rendered through the overlay
/// mounted at the GetMaterialApp root, so it never depends on whatever
/// BuildContext/Overlay happens to be live in the tree at the moment the
/// FCM foreground message arrives (which can be null right after a screen
/// transition or app resume, silently dropping the banner).
void _showForegroundBanner({
  required String title,
  required String body,
  required Color backgroundColor,
  required IconData icon,
}) {
  // One banner at a time: replace any visible one instead of stacking.
  if (Get.isSnackbarOpen) Get.closeCurrentSnackbar();
  Get.rawSnackbar(
    titleText: Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 14,
        fontWeight: FontWeight.bold,
      ),
    ),
    messageText: Text(
      body,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: Colors.white, fontSize: 12.5),
    ),
    icon: Icon(icon, color: Colors.white, size: 20),
    backgroundColor: backgroundColor,
    snackPosition: SnackPosition.TOP,
    borderRadius: 12,
    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    duration: const Duration(milliseconds: 2500),
    isDismissible: true,
    dismissDirection: DismissDirection.horizontal,
  );
}

// Shared dedup tracker: prevents socket + FCM double-firing the same notification.
// Both fcm_setup.dart AND websocket_notification_service.dart call claimNotificationKey()
// before showing any UI, so whichever channel (socket or FCM) arrives FIRST wins and the
// other is suppressed — regardless of arrival order.
final _recentNotifIds = <String>{};

/// Returns true if [key] was already claimed recently (=> caller must NOT show UI).
/// Returns false if this is the first claim (=> caller MAY show UI).
bool claimNotificationKey(String key) {
  if (key.isEmpty) return false; // nothing to dedup against, allow
  if (_recentNotifIds.contains(key)) return true;
  _recentNotifIds.add(key);
  // Keep set bounded
  if (_recentNotifIds.length > 50) _recentNotifIds.clear();
  return false;
}

bool _isDuplicate(String key) => claimNotificationKey(key);

Future<void> handleForegroundMessage(RemoteMessage message) async {
  final data = message.data;
  final action = data['action'] ?? '';
  final type = data['type'] ?? '';
  final currentRoute = Get.currentRoute;

  // ── Chat messages ──────────────────────────────────────────────────────────
  if (type == 'chat' || action == 'open_chat') {
    if (currentRoute == AppRoutes.CHAT) {
      // User is already looking at the chat screen →
      // CommunicationService socket handles the UI update; stay silent.
      return;
    }
    // On a different screen → they'd miss it; show an in-app banner + sound.
    if (Get.isRegistered<SoundService>()) SoundService.to.playChatSound();
    _showForegroundBanner(
      title: data['notif_title']?.toString().isNotEmpty == true
          ? data['notif_title']!
          : 'رسالة جديدة',
      body: data['notif_body']?.toString().isNotEmpty == true
          ? data['notif_body']!
          : '',
      backgroundColor: const Color(0xFF1E88E5),
      icon: Icons.chat_bubble,
    );
    return;
  }

  if (action == 'show_approval_dialog') return;

  // ⚠️ RELIABILITY FIX (2026-08-16): rush-mode updates used to rely SOLELY
  // on a Socket.IO event (trip_rush_updated) -- but that socket
  // (SocketLocationService) has been repeatedly observed failing to
  // upgrade to websocket in the field ("WebSocketException: ... was not
  // upgraded to websocket"), meaning the driver could simply never receive
  // it while the connection was in that state, and the request card would
  // never show the rush styling/new fare. FCM is proven far more reliable
  // in this app (it's how new_trip_request itself is delivered), so the
  // backend now ALSO sends this as an FCM push (see tripRoutes.js
  // /activate-rush) as a backup -- this handles that backup path directly,
  // independent of whether the socket event ever arrived.
  if (action == 'trip_rush_updated') {
    if (Get.isRegistered<DriverController>()) {
      Get.find<DriverController>().applyRushUpdate(Map<String, dynamic>.from(data));
    }
    return;
  }

  // ── Major milestone detection (moved up) ─────────────────────────────────
  // Critical trip statuses must ALWAYS produce a visible banner. Computing
  // this before the dedup gate lets us bypass dedup/screen-suppression for
  // these specific statuses only — regular chatty updates still go through
  // normal dedup so we don't reintroduce the old double-banner problem.
  final tripStatus = data['status'] ?? '';
  const majorMilestoneStatuses = {
    'accepted',
    'driver_arrived',
    'driverArrived',
    'arrived',
    'in_progress',
    'inProgress',
    'picked_up',
    'pickedUp',
    'started',
    'completed',
    'finished',
    'ended',
    'cancelled',
  };
  final isTrackingAction = action == 'open_tracking' ||
      type == 'trip_update' ||
      type == 'trip_status_changed';
  final isMajorMilestone =
      isTrackingAction && majorMilestoneStatuses.contains(tripStatus);

  // ── Dedup: socket already handled this event? ───────────────────────────────
  // Skipped entirely for major milestones: previously, whichever channel
  // (socket or FCM) claimed the shared dedup key first could still end up
  // suppressing its OWN banner further down (tracking-screen rule), while
  // the other channel exits here thinking it's a duplicate — net result:
  // audio plays (unaffected by this gate) but NO banner renders at all.
  // A major milestone is rare and important enough that an occasional extra
  // banner from the losing channel is a fully acceptable trade-off for
  // guaranteeing the passenger/driver always sees it.
  final dedupKey    = data['tripId'] ?? data['chatId'] ?? data['_id'] ?? '';
  final dedupAction = '$action:$dedupKey';
  if (!isMajorMilestone) {
    if (Get.isRegistered<WebSocketNotificationService>() &&
        WebSocketNotificationService.to.wasRecentlyHandled(dedupAction)) {
      logger.w('⚠️ [FCM] Dup suppressed (WS): $dedupAction');
      return;
    }
    if (dedupKey.isNotEmpty && _isDuplicate(dedupAction)) {
      logger.w('⚠️ [FCM] Dup suppressed (local set): $dedupAction');
      return;
    }
  } else {
    // Still claim the key (for stats/consistency) but ignore the result.
    claimNotificationKey(dedupAction);
  }

  if (data['type'] == 'trip_cancelled') {
    try {
      if (Get.isRegistered<DriverController>()) {
        final driver = Get.find<DriverController>();
        driver.clearActiveTrip();
      }
    } catch (err) { logSwallowed('fcm_setup.handleForegroundMessage', err); }

    // Foreground rule: never push a system-tray card while the app is active.
    // Play the alert sound + show a clean in-app banner instead (WhatsApp model).
    if (Get.isRegistered<SoundService>()) {
      SoundService.to.playNewTripSound();
    }

    _showForegroundBanner(
      title: 'تم إلغاء الرحلة',
      body: 'قام الراكب بإلغاء هذه الرحلة',
      backgroundColor: Colors.red.shade600,
      icon: Icons.cancel,
    );
    return;
  }

  final title = message.notification?.title?.isNotEmpty == true
      ? message.notification!.title!
      : (data['notif_title']?.toString().isNotEmpty == true
          ? data['notif_title']
          : 'إشعار جديد');

  final body = message.notification?.body?.isNotEmpty == true
      ? message.notification!.body!
      : (data['notif_body']?.toString().isNotEmpty == true
          ? data['notif_body']
          : '');

  final isNewTrip = action == 'new_trip_request';

  logger.i('🔔 [FCM Foreground] action=$action type=$type route=$currentRoute');

  if (isNewTrip && Get.isRegistered<SoundService>()) {
    // One-shot alert (not looping) — matches the rest of the trip sounds.
    SoundService.to.playNewTripSound();
  } else if (Get.isRegistered<SoundService>()) {
    SoundService.to.playTripUpdateSound();
  }

  if (isNewTrip && Get.isRegistered<DriverController>()) {
    final driver = Get.find<DriverController>();
    logger.i('🔍 [FCM Diagnostic] isOnline: ${driver.isOnline.value}, isOnTrip: ${driver.isOnTrip.value}, isDriverEligible: ${driver.isDriverEligible}');

    if (driver.isOnline.value && !driver.isOnTrip.value && driver.isDriverEligible) {
      final tripId = data['tripId'] ?? data['id'] ?? data['_id'];
      logger.i('🔔 [FCM Foreground] new_trip_request tripId=$tripId — pushing to controller');

      driver.fetchPendingRequests();
    }
  }

  // ── Foreground rule ──────────────────────────────────────────────────────
  // Scenario B: trip update and user is already on the tracking screen →
  // the screen is live-updating via socket; a banner is redundant noise.
  // EXCEPTION: major milestones (driver accepted / trip completed) still
  // need a visible+audible banner even on the tracking screen — the socket
  // update redraws the map silently, the passenger would otherwise get nothing.
  final onTrackingScreen = currentRoute == AppRoutes.RIDER_TRIP_TRACKING ||
      currentRoute == AppRoutes.DRIVER_TRIP_TRACKING;
  if (isTrackingAction && onTrackingScreen && !isMajorMilestone) return;

  // Scenario C (default): user is on another screen → show in-app banner.
  // Never push a system-tray card while the app is active.
  _showForegroundBanner(
    title: title,
    body: body,
    backgroundColor: isNewTrip ? Colors.green.shade600 : const Color(0xFF1E88E5),
    icon: isNewTrip ? Icons.directions_car : Icons.notifications_active,
  );
}
