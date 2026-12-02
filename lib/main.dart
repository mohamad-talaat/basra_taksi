import 'package:basra_taksi/app.dart';
import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/controllers/app_controller.dart';
import 'package:basra_taksi/controllers/wallet_controller.dart';
import 'package:basra_taksi/services/backend_service.dart';
import 'package:basra_taksi/services/deep_link_service.dart';
import 'package:basra_taksi/services/driver_profile_service.dart';
import 'package:basra_taksi/services/map_services/map_singleton_service.dart';
import 'package:basra_taksi/services/network_service.dart';
import 'package:basra_taksi/services/notification/fcm_setup.dart';
import 'package:basra_taksi/services/notification/native_trip_intent_handler.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:basra_taksi/services/notification/websocket_notification_service.dart';
import 'package:basra_taksi/services/trip_socket_service.dart';
import 'package:basra_taksi/services/unified_location_tracker.dart';
import 'package:basra_taksi/services/vps_image_service.dart';
import 'package:basra_taksi/services/zien_cash/zaincash_service_cloud.dart';
import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map_tile_caching/flutter_map_tile_caching.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:logger/logger.dart';
import 'package:wakelock_plus/wakelock_plus.dart';


var logger = Logger(
  printer: kReleaseMode ? SimplePrinter() : PrettyPrinter(),
  level: kReleaseMode ? Level.warning : Level.debug,
);

bool _fcmListenersRegistered = false;

/// Startup guard: a non-critical init that never completes must not keep the
/// app on the native splash forever. Other errors still propagate as before.
Future<void> _safeInit(String name, Future<dynamic> task,
    {int seconds = 10}) async {
  try {
    await task.timeout(Duration(seconds: seconds));
  } on TimeoutException {
    logger.w('[Init] $name timed out after ${seconds}s - continuing');
  }
}
StreamSubscription<RemoteMessage>? _fcmOnMessageSub;
StreamSubscription<RemoteMessage>? _fcmOnOpenedAppSub;

void _cancelFcmListeners() {
  _fcmOnMessageSub?.cancel();
  _fcmOnMessageSub = null;
  _fcmOnOpenedAppSub?.cancel();
  _fcmOnOpenedAppSub = null;
  _fcmListenersRegistered = false;
}


@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();

  final data = message.data;
  final type = data['type'] ?? ''; 
  final action = data['action'] ?? '';
  final isNewTrip = action == 'new_trip_request';

  if (action == 'show_approval_dialog') return;

  // new_trip_request: the system-tray notification (with its full-screen intent)
  // is shown 100% natively by MyFirebaseMessagingService.kt::onMessageReceived,
  // without waiting for this Dart background isolate to spin up (OEM battery
  // managers can delay or kill it when the app is closed). Showing it again
  // here would reintroduce the duplicate-notification bug, so we skip it.
  if (isNewTrip) return;

  // Dedup guard: if the FCM payload contains a `notification` block,
  // Android/APNs already displayed it natively in the status bar. Showing
  // a second one via fcmLocalNotifications.show() would produce the
  // duplicate bell icon the user sees, so we skip our local show() here.
  if (message.notification != null) return;

  final isChatMsg = type == 'chat_message' ||
      type == 'chat' ||
      action == 'chat_message' ||
      action == 'new_message' ||
      action == 'open_chat';

  String title;
  String body;

  if (isChatMsg) {
    final senderName = data['senderName']?.toString().isNotEmpty == true
        ? data['senderName']!
        : 'مستخدم';
    title = data['notif_title']?.toString().isNotEmpty == true
        ? data['notif_title']!
        : 'رسالة من $senderName';
    body = data['notif_body']?.toString().isNotEmpty == true
        ? data['notif_body']!
        : (data['message']?.toString().isNotEmpty == true
            ? data['message']!
            : 'لديك رسالة جديدة');
  } else {
    title = data['notif_title']?.toString().isNotEmpty == true
        ? data['notif_title']!
        : (message.notification?.title ?? 'إشعار جديد');
    body = data['notif_body']?.toString().isNotEmpty == true
        ? data['notif_body']!
        : (message.notification?.body ?? '');
    if (title.isEmpty && body.isEmpty) return;
  }

  final tripId = data['tripId'] ?? data['chatId'] ?? '';
  final stableId = tripId.isNotEmpty
      ? tripId.hashCode.abs() % 100000
      : DateTime.now().millisecondsSinceEpoch.remainder(100000);

  final channelId   = isChatMsg ? 'taksi_notifications' : (isNewTrip ? 'critical_v2' : 'trip_updates');
  final channelName = isChatMsg ? 'إشعارات عامة'       : (isNewTrip ? 'رحلات جديدة' : 'تحديثات الرحلة');

  await initNotificationChannels();
  await fcmLocalNotifications.show(
    stableId,
    title,
    body,
    NotificationDetails(
      android: AndroidNotificationDetails(
        channelId, channelName,
        importance:      isNewTrip ? Importance.max  : Importance.high,
        priority:        isNewTrip ? Priority.max    : Priority.high,
        autoCancel:      true,
        visibility:      NotificationVisibility.public,
        playSound:       true,
        sound:           isNewTrip ? const RawResourceAndroidNotificationSound('notification') : null,
        fullScreenIntent: isNewTrip,
      ),
      iOS: const DarwinNotificationDetails(presentAlert: true, presentSound: true),
    ),
    payload: isChatMsg ? 'chat:${data['chatId'] ?? ''}' : 'trip:$tripId:$action',
  );
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Android 15+/targetSdk 36 enforces edge-to-edge: keep the system bars transparent
  // so no opaque scrim is drawn over the app (older APIs keep their current insets).
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarContrastEnforced: false,
  ));

  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  await Firebase.initializeApp();
  await GetStorage.init();
  await _safeInit('notification channels', initNotificationChannels());

  if (!_fcmListenersRegistered) {
    _fcmListenersRegistered = true;
    _fcmOnMessageSub =
        FirebaseMessaging.onMessage.listen(handleForegroundMessage);

    _fcmOnOpenedAppSub =
        FirebaseMessaging.onMessageOpenedApp.listen((message) {
      logger.i('🔔 [FCM] onMessageOpenedApp: ${message.data["action"]}');
      // FIX (2026-09-26): this used to only log. When the app is
      // backgrounded (not killed) and the driver taps the notification
      // to come back, this is the ONLY handler that fires -- the socket
      // may have dropped while backgrounded, and _firebaseMessagingBackgroundHandler
      // runs in a separate isolate with no access to DriverController's
      // state, so it can't apply data updates either. Without calling
      // handleForegroundMessage here too, actions like trip_rush_updated
      // never got applied until a full app restart re-fetched from the
      // backend. Reusing the same handler keeps every action (rush
      // updates, chat banners, status milestones, etc.) consistent
      // regardless of which path delivered the tap.
      handleForegroundMessage(message);
    });
  }

  // Clear status bar notifications whenever app comes to foreground
  WidgetsBinding.instance.addObserver(_ForegroundCleaner());
  fcmLocalNotifications.cancelAll(); // clear any stale notifs from killed state

  _handleKilledStateLaunch();
  NativeTripIntentHandler.register();
  _setupErrorHandlers();

  BackendConfig.enableVPS();
  BackendConfig.printStatus();

  // Health probe must never block startup (it only logs): run it in the background and it also warms the keep-alive connection.
  unawaited(BackendService().checkHealth().then((ok) {
    if (kDebugMode) logger.i(ok ? 'VPS reachable' : 'VPS unreachable');
  }));

  await Get.putAsync<WebSocketNotificationService>(
    () async => WebSocketNotificationService(),
    permanent: true,
  );

  await _safeInit('FMTC', FMTCObjectBoxBackend().initialise());
  await _safeInit('wakelock', WakelockPlus.enable());
  logger.i('✅ Wakelock مفعّل');

  _registerServices();
  // Get.find<NetworkService>().onInit();
  // ⚡ Removed duplicate AppLinks().getInitialLink() call — DeepLinkService
  // (put() above, in _registerServices) already reads+saves the cold-start
  // link in its own onInit(). A second native getInitialLink() call here,
  // racing the first on the same platform channel, was redundant and a
  // possible source of native-side flakiness on some OEMs.

  runApp(const MyApp());
}

void _handleKilledStateLaunch() async {
  final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
  if (initialMessage != null) {
    NativeTripIntentHandler.handle(initialMessage.data, coldStart: true);
    return;
  }
  await NativeTripIntentHandler.handleLaunchIntent();
}

void _setupErrorHandlers() {
  FlutterError.onError = (errorDetails) {
    final msg = errorDetails.exception.toString();
    if (msg.contains('setState() or markNeedsBuild() called during build') ||
        msg.contains('MapInteractiveViewer')) {
      logger.w('⚠️ Ignored flutter_map error: ${errorDetails.exception}');
      return;
    }
    // 🛡️ Previously this only forwarded to Crashlytics, so any build/layout
    // exception (e.g. Get.find() failing during a screen's construction)
    // was completely invisible in the console — impossible to debug from
    // logs alone. Always dump to console too, in addition to Crashlytics.
    FlutterError.presentError(errorDetails);
    FirebaseCrashlytics.instance.recordFlutterFatalError(errorDetails);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('🔥 [Uncaught] $error\n$stack');
    FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    return true;
  };
}

void _registerServices() {
  Get.put<NetworkService>(NetworkService(), permanent: true);
  Get.put(AppController());
  Get.lazyPut(() => MapService());
  Get.lazyPut(() => DriverProfileService());
  Get.lazyPut(() => GetStorage());
  Get.lazyPut(() => TripSocketService());
  Get.lazyPut(() => VpsImageService());
  Get.lazyPut(() => ZainCashService());
  Get.lazyPut(() => WalletController());
  Get.lazyPut(() => UnifiedLocationTracker());
  Get.put(DeepLinkService());
}

class _ForegroundCleaner extends WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      fcmLocalNotifications.cancelAll();
    } else if (state == AppLifecycleState.detached) {
      _cancelFcmListeners();
      WidgetsBinding.instance.removeObserver(this);
    }
  }
}
