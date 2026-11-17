import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/models/user_model.dart';
import 'package:basra_taksi/services/auth/session_auth.dart';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/utils/safe_log.dart';
import 'package:http/http.dart' as http;
import '../../controllers/auth_controller.dart';

class NotificationService extends GetxService {
  static NotificationService get to => Get.find();

  late FirebaseMessaging _fcm;
  late FlutterLocalNotificationsPlugin _local;
  late AudioPlayer _audio;

  final notifEnabled = true.obs;
  final soundEnabled = true.obs;
  final vibEnabled = true.obs;

  String? _openChatId;
  RxInt unreadNotificationCount = 0.obs;
  RxInt unreadChatMessagesCount = 0.obs;

  final RxBool isAppInForeground = true.obs;

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;
  _AppLifecycleObserver? _lifecycleObserver;

  final RxMap<String, int> unreadChatPerTrip = <String, int>{}.obs;

  void clearChatCountForTrip(String tripId) {
    if (unreadChatPerTrip.containsKey(tripId)) {
      unreadChatPerTrip[tripId] = 0;
      unreadChatPerTrip.remove(tripId);
      unreadChatPerTrip.refresh();
    }
  }

  @override
  Future<void> onInit() async {
    super.onInit();
    await _init();
  }

  Future<void> _init() async {
    _fcm = FirebaseMessaging.instance;
    _local = FlutterLocalNotificationsPlugin();
    _audio = AudioPlayer();

    await _loadSettings();
    await _requestPerms();
    await _initLocal();
    await _createChannels();
    _setupHandlers();
    _setupAppLifecycleListener();
    await _getToken();
  }

  void _setupAppLifecycleListener() {
    final previousObserver = _lifecycleObserver;
    if (previousObserver != null) {
      WidgetsBinding.instance.removeObserver(previousObserver);
    }
    final observer = _AppLifecycleObserver(
      onResumed: () {
        isAppInForeground.value = true;

        clearAllNotifications();
      },
      onPaused: () {
        isAppInForeground.value = false;
      },
    );
    _lifecycleObserver = observer;
    WidgetsBinding.instance.addObserver(observer);

    clearAllNotifications();
  }

  Future<void> clearAllNotifications() async {
    try {
      await _local.cancelAll();
    } catch (e) { logSwallowed('notif.clearAll', e); }
  }

  Future<void> clearNotification(int id) async {
    try {
      await _local.cancel(id);
    } catch (e) { logSwallowed('notif.clearOne', e); }
  }

  void showInAppNotification({
    required String title,
    required String body,
    Duration duration = const Duration(seconds: 4),
    VoidCallback? onTap,
    Color? backgroundColor,
    IconData icon = Icons.notifications_active,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        if (soundEnabled.value) _playSound('message');
        Get.rawSnackbar(
          titleText: Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
          messageText: Text(
            body,
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
          icon: Icon(icon, color: Colors.white, size: 24),
          backgroundColor: backgroundColor ?? const Color(0xFF1E88E5),
          snackPosition: SnackPosition.TOP,
          borderRadius: 12,
          margin: const EdgeInsets.all(12),
          duration: duration,
          isDismissible: true,
          onTap: onTap != null ? (_) => onTap() : null,
        );
      } catch (e) {
        logger.e('❌ Error showing notification: $e');
      }
    });
  }

  void _syncTokenToVPS(String userId, String token) {
    Future(() async {
      try {
        final response = await http.patch(
          Uri.parse('${BackendConfig.backendUrl}/api/users/$userId'),
          headers: await SessionAuth.headers(),
          body: jsonEncode({'fcmToken': token}),
        );
        if (response.statusCode != 200) logger.w('⚠️ Token Sync Failed');
      } catch (e) {
        logger.e('❌ Token Sync Error: $e');
      }
    });
  }

  Future<void> _getToken() async {
    String? token = await _fcm.getToken();
    if (token != null) {
      final userId = AuthController.to.currentUser.value?.id;
      if (userId != null) _syncTokenToVPS(userId, token);
    }
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = _fcm.onTokenRefresh.listen((newToken) {
      final userId = AuthController.to.currentUser.value?.id;
      if (userId != null) _syncTokenToVPS(userId, newToken);
    });
  }

  void _setupHandlers() {
    // NOTE: The foreground FCM listener used to live here too
    // (`FirebaseMessaging.onMessage.listen(_handleForegroundNotification)`),
    // registered independently from the one in `main.dart`
    // (`FirebaseMessaging.onMessage.listen(handleForegroundMessage)` from
    // fcm_setup.dart). `onMessage` is a broadcast stream, so BOTH listeners
    // fired on every single foreground push — this is the real cause of the
    // double sound / double banner reports across trip updates and new trip
    // requests, not the Overlay context or SoundService instancing. Removed
    // here; fcm_setup.dart's handleForegroundMessage is now the single
    // source of truth for foreground messages (sound + banner + dedup).

    _openedAppSub?.cancel();
    _openedAppSub = FirebaseMessaging.onMessageOpenedApp.listen((msg) {
      Future.delayed(const Duration(milliseconds: 300), () {
        handleNotificationTap(msg);
      });
    });

    _fcm.getInitialMessage().then((msg) {
      if (msg != null) {
        Future.delayed(const Duration(seconds: 1), () {
          handleNotificationTap(msg);
        });
      }
    });
  }

  Future<void> _approveDestinationChange(String tripId, bool approved) async {
    if (tripId.isEmpty) return;

    try {
      final url =
          '${BackendConfig.backendUrl}/api/trips/driver-approve-changes';

      logger.d('📡 Sending approval request...');
      logger.d('TripID: $tripId, Approved: $approved');

      final response = await http.post(
        Uri.parse(url),
        headers: await SessionAuth.headers(),
        body: jsonEncode({
          'tripId': tripId,
          'approved': approved,
        }),
      );

      logger.d('📡 Response status: ${response.statusCode}');
      logger.d('📡 Response body: ${response.body}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true) {
          if (Get.isRegistered<DriverController>()) {
            Get.find<DriverController>();
            final TripController tripController = Get.find();

            await tripController.refreshActiveTrip();
          }

          Get.snackbar(
            approved ? '✅ تمت الموافقة' : '❌ تم الرفض',
            approved
                ? 'تم تطبيق التعديلات على الرحلة'
                : 'تم الرجوع للوجهة الأصلية',
            backgroundColor: approved ? Colors.green : Colors.orange,
            colorText: Colors.white,
            snackPosition: SnackPosition.TOP,
            duration: const Duration(seconds: 3),
          );
        } else {
          throw Exception(data['error'] ?? 'فشل في المعالجة');
        }
      } else {
        throw Exception('Server returned ${response.statusCode}');
      }
    } catch (e) {
      logger.e('❌ خطأ في موافقة التعديل: $e');
      Get.snackbar(
        'خطأ',
        'فشل في معالجة الطلب: ${e.toString()}',
        backgroundColor: Colors.red,
        colorText: Colors.white,
        snackPosition: SnackPosition.TOP,
      );
    }
  }

  Future<void> _handleForegroundNotification(RemoteMessage msg) async {
    final data = msg.data;
    final type = data['type'];
    final action = data['action'];
    final tripId = data['tripId'] ?? '';
    final body = msg.notification?.body ?? '';

    if (soundEnabled.value) {
      final soundName = (type == 'new_trip' || action == 'new_trip_request')
          ? 'notification'
          : 'message';
      _playSound(soundName);
    }

    if (action == 'new_trip_request') {
      showInAppNotification(
        title: '🚖 رحلة جديدة!',
        body: body.isNotEmpty ? body : 'عميل يطلب رحلتك الآن',
        backgroundColor: Colors.green.shade700,
        icon: Icons.local_taxi,
        duration: const Duration(seconds: 6),
        onTap: () {
          if (Get.currentRoute != AppRoutes.DRIVER_HOME) {
            Get.offAllNamed(AppRoutes.DRIVER_HOME);
          }
        },
      );

      if (Get.currentRoute != AppRoutes.DRIVER_HOME) {
        Get.offAllNamed(AppRoutes.DRIVER_HOME);
      }
      return;
    }

    if (action == 'rush_mode_activated' || type == 'trip_rush_update') {
      if (Get.isRegistered<DriverController>()) {
        final driverCtrl = Get.find<DriverController>();
        if (tripId.isNotEmpty) {
          final trip =
              driverCtrl.tripRequests.firstWhereOrNull((t) => t.id == tripId);
          if (trip != null) {
            final newFare =
                double.tryParse(data['newFare'].toString()) ?? trip.fare * 2;
            final updatedTrip = trip.copyWith(isRush: true, fare: newFare);
            final index =
                driverCtrl.tripRequests.indexWhere((t) => t.id == tripId);
            if (index != -1) {
              driverCtrl.tripRequests[index] = updatedTrip;
              driverCtrl.tripRequests.refresh();
            }
          }
        }
      }
      return;
    }

    if (action == 'show_approval_dialog' &&
        type == 'trip_destination_changed') {
      Future.delayed(const Duration(milliseconds: 300), () {});
      return;
    }

    if (action == 'open_tracking' || type == 'trip_update') {
      final status = data['status'] ?? '';

      if (status == 'accepted') {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (Get.currentRoute == AppRoutes.RIDER_SEARCHING) {
            Get.offNamed(AppRoutes.RIDER_TRIP_TRACKING);
          }
        });
      }

      String notifTitle;
      Color bgColor;
      IconData notifIcon;

      switch (status) {
        case 'accepted':
          notifTitle = '✅ تم قبول الرحلة';
          bgColor = Colors.green.shade700;
          notifIcon = Icons.check_circle;
          break;
        case 'driver_arrived':
          notifTitle = '📍 السائق وصل';
          bgColor = Colors.orange.shade700;
          notifIcon = Icons.location_on;
          break;
        case 'in_progress':
          notifTitle = '🚀 بدأت الرحلة';
          bgColor = Colors.teal.shade700;
          notifIcon = Icons.navigation;
          break;
        case 'completed':
          notifTitle = '🎉 وصلت وجهتك';
          bgColor = Colors.purple.shade700;
          notifIcon = Icons.celebration;
          break;
        case 'cancelled':
          notifTitle = '🚫 تم إلغاء الرحلة';
          bgColor = Colors.red.shade700;
          notifIcon = Icons.cancel;
          break;
        default:
          return;
      }

      showInAppNotification(
        title: notifTitle,
        body: body,
        backgroundColor: bgColor,
        icon: notifIcon,
        duration: const Duration(seconds: 4),
      );
      return;
    }
  }

  Icon _getIconForType(String? type) {
    if (type == 'chat') {
      return const Icon(Icons.chat_bubble, color: Colors.blueAccent);
    }
    if (type == 'trip_update') {
      return const Icon(Icons.navigation, color: Colors.orangeAccent);
    }
    if (type == 'account_status') {
      return const Icon(Icons.info, color: Colors.tealAccent);
    }
    return const Icon(Icons.notifications, color: Colors.white);
  }

  void handleNewChatMessage({required String tripId}) {
    if (tripId.isEmpty) return;
    if (unreadChatPerTrip.containsKey(tripId)) {
      unreadChatPerTrip[tripId] = unreadChatPerTrip[tripId]! + 1;
    } else {
      unreadChatPerTrip[tripId] = 1;
    }
    unreadChatPerTrip.refresh();
  }

  int getUnreadChatCountForTrip(String tripId) =>
      unreadChatPerTrip[tripId] ?? 0;

  Future<void> showHighPriorityNotification({
    required String title,
    required String body,
    Map<String, dynamic>? data,
  }) async {
    if (!notifEnabled.value) return;

    await _playSound('notification');

    final tripId = data?['tripId'] ?? '';
    final notificationId = tripId.isNotEmpty
        ? tripId.hashCode.abs()
        : DateTime.now().millisecondsSinceEpoch.remainder(100000);

    final android = AndroidNotificationDetails(
      'critical_v2',
      'إشعارات هامة',
      importance: Importance.max,
      priority: Priority.max,
      playSound: false,
      enableVibration: vibEnabled.value,
      sound: const RawResourceAndroidNotificationSound('notification'),
      vibrationPattern: Int64List.fromList([0, 1000, 500, 1000]),
      channelShowBadge: true,
      visibility: NotificationVisibility.public,
      category: AndroidNotificationCategory.call,
      autoCancel: true,
      timeoutAfter: 25000,
      fullScreenIntent: true,
      tag: tripId.isNotEmpty ? 'trip_$tripId' : null,
    );

    try {
      await _local.show(
        notificationId,
        title,
        body,
        NotificationDetails(
          android: android,
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: false,
            interruptionLevel: InterruptionLevel.critical,
          ),
        ),
        payload: data != null ? jsonEncode(data) : null,
      );
    } catch (e) { logSwallowed('notif.showLocal', e); }
  }

  Future<void> _requestPerms() async {
  

    final android = _local.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

    if (android != null) {
      await android.requestNotificationsPermission();
    }
  }

  void handleNotificationTap(RemoteMessage message) {
    final data = message.data;

    final action = data["action"] ?? "";
    final tripId = data["tripId"] ?? "";
    final currentUserType = data["currentUserType"] ?? "rider";

    if (!Get.isRegistered<NotificationService>()) {
      Future.delayed(
          const Duration(seconds: 1), () => handleNotificationTap(message));
      return;
    }

    try {
      if (action == "open_chat") {
        final isDriver =
            currentUserType == "driver" || currentUserType == UserType.driver;
        final route = isDriver
            ? AppRoutes.DRIVER_TRIP_TRACKING
            : AppRoutes.RIDER_TRIP_TRACKING;

        Get.toNamed(route, arguments: {"tripId": tripId});

        return;
      }

      if (action == "new_trip_request") {
        Get.offAllNamed(AppRoutes.DRIVER_HOME);

        Future.delayed(const Duration(milliseconds: 800), () {
          if (Get.isRegistered<DriverController>()) {
            Get.find<DriverController>().fetchPendingRequests();
          }
        });
        return;
      }

      if (action == "open_tracking") {
        final isDriver =
            currentUserType == "driver" || currentUserType == UserType.driver;
        final route = isDriver
            ? AppRoutes.DRIVER_TRIP_TRACKING
            : AppRoutes.RIDER_TRIP_TRACKING;

        Get.toNamed(route, arguments: {"tripId": tripId});
        return;
      }

      if (action == "open_notification") {
        final isDriver =
            currentUserType == "driver" || currentUserType == UserType.driver;
        final route = isDriver
            ? AppRoutes.DRIVER_NOTIFICATIONS
            : AppRoutes.RIDER_NOTIFICATIONS;

        Get.toNamed(route);
        return;
      }

      if (action == "account_approved") {
        final isDriver =
            currentUserType == "driver" || currentUserType == UserType.driver;
        final route = isDriver ? AppRoutes.DRIVER_HOME : AppRoutes.RIDER_HOME;

        Get.toNamed(route);
        return;
      }
    } catch (e) {
      Get.snackbar('خطأ', 'فشل فتح الصفحة',
          snackPosition: SnackPosition.BOTTOM);
    }
  }

  Future<void> _initLocal() async {
    const android = AndroidInitializationSettings('@mipmap/launcher_icon');
    const ios = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    await _local.initialize(
      const InitializationSettings(android: android, iOS: ios),
      onDidReceiveNotificationResponse: (res) {
        if (res.payload != null) {
          try {
            final data = jsonDecode(res.payload!) as Map<String, dynamic>;
            handleNotificationTap(RemoteMessage(data: data));
          } catch (e) { logSwallowed('notif.tapPayload', e); }
        }
      },
    );
  }

  Future<void> _createChannels() async {
    final android = _local.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;

    await android.createNotificationChannel(
      const AndroidNotificationChannel(
        'taksi_notifications',
        'إشعارات تكسي البصرة',
        description: 'إشعارات الرحلات والتحديثات',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        sound: RawResourceAndroidNotificationSound('notification'),
        enableLights: true,
        showBadge: true,
      ),
    );

    await android.createNotificationChannel(
      const AndroidNotificationChannel(
        'critical_v2',
        'إشعارات هامة',
        description: 'للرحلات الجديدة وتحديثات الطوارئ',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        sound: RawResourceAndroidNotificationSound('notification'),
        enableLights: true,
        showBadge: true,
      ),
    );

    await android.createNotificationChannel(
      const AndroidNotificationChannel(
        'chat',
        'الرسائل',
        description: 'رسائل المحادثات',
        importance: Importance.high,
        playSound: true,
        sound: RawResourceAndroidNotificationSound('message'),
        enableLights: true,
        showBadge: true,
      ),
    );
  }

 
  Future<void> _show(RemoteMessage msg) async {
    final notif = msg.notification;
    if (notif == null) return;

    final type = msg.data['type'] ?? 'general';
    final isCrit = type == 'new_trip' || type == 'driver_arrived';

    final android = AndroidNotificationDetails(
      isCrit ? 'critical_v2' : 'chat',
      isCrit ? 'حرجة' : 'رسائل',
      importance: isCrit ? Importance.max : Importance.high,
      priority: isCrit ? Priority.max : Priority.high,
      playSound: soundEnabled.value,
      enableVibration: vibEnabled.value,
      sound: isCrit
          ? const RawResourceAndroidNotificationSound('notification')
          : const RawResourceAndroidNotificationSound('message'),
    );

    await _local.show(
      msg.hashCode,
      notif.title,
      notif.body,
      NotificationDetails(
          android: android, iOS: const DarwinNotificationDetails()),
      payload: jsonEncode(msg.data),
    );
  }

  void playSound(String name) => _playSound(name);

  Future<void> _playSound(String name) async {
    if (!soundEnabled.value) return;
    try {
      await _audio.stop();
      await _audio.play(AssetSource('sounds/$name.mp3'), volume: 1.0);
    } catch (e) { logSwallowed('notif.playSound', e); }
  }

  Future<void> _checkAndRefreshToken() async {
    try {
      final box = GetStorage();
      final lastUpdate = box.read('token_last_update');
      final tokenConfirmed = box.read('token_confirmed') ?? false;
      final now = DateTime.now().millisecondsSinceEpoch;
      final shouldRefresh = !tokenConfirmed ||
          lastUpdate == null ||
          (now - lastUpdate) > 604800000;
      if (shouldRefresh) {
        await _fcm.deleteToken();
        await Future.delayed(const Duration(seconds: 2));
        final newToken = await _fcm.getToken(vapidKey: null);
        if (newToken != null) {
          await _saveTokenWithRetry(newToken);
          box.write('token_last_update', now);
        }
      } else {
        final userId = AuthController.to.currentUser.value?.id;
        final localToken = box.read('fcm_token');
        if (userId != null && localToken != null) {
          _syncTokenToVPS(userId, localToken);
        }
      }
    } catch (e) { logSwallowed('notif.syncToken', e); }
  }

  Future<void> _saveTokenWithRetry(String token) async {
    GetStorage().write('fcm_token', token);
    GetStorage().write('token_saved_at', DateTime.now().millisecondsSinceEpoch);
    final userId = AuthController.to.currentUser.value?.id;
    if (userId == null) {
      _schedulePendingTokenSave(token);
      return;
    }
    _syncTokenToVPS(userId, token);
    GetStorage().write('token_confirmed', true);
  }

  String? _pendingToken;

  void _schedulePendingTokenSave(String token) {
    _pendingToken = token;
  }

  Future<void> syncPendingToken() async {
    if (_pendingToken != null) {
      await _saveTokenWithRetry(_pendingToken!);
      _pendingToken = null;
    }
  }

  void setOpenChatId(String? id) {
    _openChatId = id;
  }

  Future<bool> areNotificationsEnabled() async {
    final android = _local.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

    if (android != null) {
      final enabled = await android.areNotificationsEnabled();

      return enabled ?? false;
    }
    return true;
  }

  Future<Map<String, dynamic>> debugNotificationStatus() async {
    final result = <String, dynamic>{};
    try {
      final token = await _fcm.getToken();
      result['fcmToken'] =
          token != null ? '${token.substring(0, 30)}...' : 'NULL';
      result['hasToken'] = token != null;
      result['notificationsEnabled'] = await areNotificationsEnabled();
      final settings = await _fcm.getNotificationSettings();
      result['authorizationStatus'] = settings.authorizationStatus.name;
      final savedToken = GetStorage().read('fcm_token');
      result['savedToken'] = savedToken != null
          ? '${savedToken.toString().substring(0, 30)}...'
          : 'NULL';
      result['tokenMatch'] = token == savedToken;
      result['userId'] = AuthController.to.currentUser.value?.id ?? 'NULL';
    } catch (e) {
      result['error'] = e.toString();
    }
    return result;
  }

  Future<bool> forceRefreshToken() async {
    try {
      await _fcm.deleteToken();
      await Future.delayed(const Duration(seconds: 3));

      final newToken = await _fcm.getToken();

      if (newToken != null) {
        await _saveTokenWithRetry(newToken);
        GetStorage()
            .write('token_last_update', DateTime.now().millisecondsSinceEpoch);

        return true;
      } else {
        return false;
      }
    } catch (e) {
      return false;
    }
  }

  Future<void> retryPermissions() async {
    await _requestPerms();
  }

  void listenToUnreadNotifications(String userId) {}

  int _userNotificationCount = 0;
  int _allNotificationCount = 0;
  int _targetNotificationCount = 0;

  void _updateTotalNotificationCount() {
    unreadNotificationCount.value = _userNotificationCount +
        _allNotificationCount +
        _targetNotificationCount;
  }

  void listenToUnreadChatMessages(String userId) {}

  Future<bool> requestDisableBatteryOptimization() async {
    try {
      final box = GetStorage();
      final alreadyAsked = box.read('battery_opt_asked') ?? false;

      if (alreadyAsked) {
        return true;
      }

      final result = await Get.dialog<bool>(
        AlertDialog(
          title: const Text('🔋 تحسين الإشعارات'),
          content: const Text(
            'لضمان وصول الإشعارات بشكل فوري، يُفضّل تعطيل Battery Optimization لهذا التطبيق.\n\nهل تريد فتح الإعدادات؟',
            textAlign: TextAlign.right,
          ),
          actions: [
            TextButton(
              onPressed: () => Get.back(result: false),
              child: const Text('لاحقاً'),
            ),
            ElevatedButton(
              onPressed: () => Get.back(result: true),
              child: const Text('نعم'),
            ),
          ],
        ),
        barrierDismissible: false,
      );

      if (result == true) {}

      box.write('battery_opt_asked', true);
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<void> checkNotificationHealth() async {
    try {
      final enabled = await areNotificationsEnabled();

      if (!enabled) {
        Get.snackbar(
          '⚠️ الإشعارات معطّلة',
          'يرجى تفعيل الإشعارات للحصول على تحديثات فورية',
          snackPosition: SnackPosition.TOP,
          backgroundColor: Colors.orange,
          colorText: Colors.white,
          duration: const Duration(seconds: 5),
          mainButton: TextButton(
            onPressed: () => retryPermissions(),
            child: const Text('تفعيل',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        );
      }
    } catch (e) { logSwallowed('notif.showCustom', e); }
  }

  Future<void> _loadSettings() async {
    final s = GetStorage();
    notifEnabled.value = s.read('notif_enabled') ?? true;
    soundEnabled.value = s.read('sound_enabled') ?? true;
    vibEnabled.value = s.read('vib_enabled') ?? true;
  }

  Future<void> updateSettings({bool? notif, bool? sound, bool? vib}) async {
    final s = GetStorage();
    if (notif != null) {
      notifEnabled.value = notif;
      await s.write('notif_enabled', notif);
    }
    if (sound != null) {
      soundEnabled.value = sound;
      await s.write('sound_enabled', sound);
    }
    if (vib != null) {
      vibEnabled.value = vib;
      await s.write('vib_enabled', vib);
    }
  }

  void _cancelAllListeners() {
    _userNotificationCount = 0;
    _allNotificationCount = 0;
    _targetNotificationCount = 0;
  }

  @override
  void onClose() {
    _cancelAllListeners();
    unawaited(_tokenRefreshSub?.cancel());
    _tokenRefreshSub = null;
    unawaited(_openedAppSub?.cancel());
    _openedAppSub = null;
    final observer = _lifecycleObserver;
    if (observer != null) {
      WidgetsBinding.instance.removeObserver(observer);
      _lifecycleObserver = null;
    }
    _audio.dispose();
    super.onClose();
  }
}

class _AppLifecycleObserver extends WidgetsBindingObserver {
  final VoidCallback? onResumed;
  final VoidCallback? onPaused;

  _AppLifecycleObserver({
    this.onResumed,
    this.onPaused,
  });

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        onResumed?.call();
        break;
      case AppLifecycleState.paused:
        onPaused?.call();
        break;

      default:
        break;
    }
  }
}
