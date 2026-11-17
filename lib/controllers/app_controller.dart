import 'dart:async';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/services/network_service.dart';
import 'package:basra_taksi/services/unified_api_service.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:basra_taksi/models/notification_model.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/services/location_service.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/services/notification/notification_service.dart';
import 'package:basra_taksi/utils/safe_log.dart';

class AppController extends GetxController {
  static AppController get to => Get.find();
  final Rx<RemoteMessage?> latestNotification = Rx<RemoteMessage?>(null);
  final Rx<NotificationType?> latestNotificationType =
      Rx<NotificationType?>(null);

  final RxBool isLoading = false.obs;
  final RxString loadingMessage = ''.obs;

  // isConnected is delegated to NetworkService — use Get.find<NetworkService>().hasInternet
  final RxBool isConnected = true.obs;
  StreamSubscription? _networkWatcher;

  final RxBool isDarkMode = false.obs;
  final Rx<Locale> currentLocale = const Locale('ar', 'EG').obs;
  final RxString currentLanguage = 'ar'.obs;

  final RxBool isInBackground = false.obs;
  final RxInt backgroundDuration = 0.obs;
  Timer? _backgroundTimer;

  final RxBool soundsEnabled = true.obs;
  final RxBool vibrationsEnabled = true.obs;
  final RxBool notificationsEnabled = true.obs;

  final RxString appVersion = '1.0.0'.obs;
  final RxString buildNumber = '1'.obs;

  final RxBool isUnderMaintenance = false.obs;
  final RxBool hasUpdate = false.obs;

  final RxBool isDeveloperMode = false.obs;
  final RxBool isUpdateRequired = false.obs;
  final RxString updateUrl = ''.obs;

  @override
  void onInit() {
    super.onInit();
    _bindNetworkService();
    _initializeApp();
  }

  /// Delegates internet status from NetworkService so the rest of the app
  /// (widgets that observe AppController.isConnected) keeps working, without
  /// running a second set of timers / DNS lookups.
  void _bindNetworkService() {
    final net = Get.find<NetworkService>();
    isConnected.value = net.hasInternet.value;
    _networkWatcher = net.hasInternet.listen((v) => isConnected.value = v);
  }

  Future<void> _initializeApp() async {
    try {
      showLoading('جاري تهيئة التطبيق...');
      _setupFCMListeners();

      await _loadAppSettings();
      await _checkAppStatus();

      await _checkActiveRiderTrip();

      hideLoading();
    } catch (e) {
      hideLoading();
    }
  }

  Future<void> _checkActiveRiderTrip() async {
    try {
      final storage = GetStorage();
      final riderInTrip = storage.read('riderInTrip');

      if (riderInTrip != null) {
        final tripId = riderInTrip['tripId'];
        final timestamp = riderInTrip['timestamp'];

        if (tripId != null && timestamp != null) {
          final savedTime = DateTime.tryParse(timestamp);
          if (savedTime != null &&
              DateTime.now().difference(savedTime).inHours < 24) {
            // 🛡️ Dependency safety: AppController is Get.put() in main()
            // BEFORE runApp() builds GetMaterialApp, which is what actually
            // triggers AppBindings (initialBinding) and registers
            // UnifiedApiService. That means this code can run before
            // UnifiedApiService exists yet (cold start race, especially
            // common when the app is also processing a deep link).
            // Poll briefly instead of calling Get.find() blind — and if it
            // never shows up, bail out safely without throwing/stalling.
            int attempts = 0;
            const maxAttempts = 10; // 10 × 300ms = 3s max wait
            while (!Get.isRegistered<UnifiedApiService>() &&
                attempts < maxAttempts) {
              await Future.delayed(const Duration(milliseconds: 300));
              attempts++;
            }

            if (!Get.isRegistered<UnifiedApiService>()) {
              logger.w(
                  '⚠️ فحص الرحلة النشطة مؤجل: UnifiedApiService غير جاهز بعد (تم التجاوز بأمان)');
              return;
            }

            final api = UnifiedApiService.to;
            final tripData = await api.getTrip(tripId);

            if (tripData != null && tripData['trip'] != null) {
              final trip = TripModel.fromMap(tripData['trip']);

              if (trip.status != TripStatus.completed &&
                  trip.status != TripStatus.cancelled) {
                if (Get.isRegistered<TripController>()) {
                  final tripController = Get.find<TripController>();
                  tripController.activeTrip.value = trip;
                }

                Future.delayed(const Duration(milliseconds: 500), () {
                  Get.offAllNamed(AppRoutes.RIDER_TRIP_TRACKING);
                });
              } else {
                storage.remove('riderInTrip');
              }
            } else {
              storage.remove('riderInTrip');
            }
          } else {
            storage.remove('riderInTrip');
          }
        }
      }
    } catch (e) {
      logger.w('❌ خطأ في فحص الرحلة النشطة: $e');
    }
  }

  void _setupFCMListeners() async {
    FirebaseMessaging messaging = FirebaseMessaging.instance;

    // NOTE: Foreground message display (sound + in-app banner) is owned
    // exclusively by `handleForegroundMessage` in fcm_setup.dart (wired up
    // once in main.dart). A second onMessage listener here used to fire in
    // parallel and could double the sound/snackbar for the same event, so
    // this controller only handles notification TAPS, not display.

    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      handleNotificationTap(message);
    });

    RemoteMessage? initialMessage = await messaging.getInitialMessage();
    if (initialMessage != null) {
      handleNotificationTap(initialMessage);
    }
  }

  void _handleIncomingNotification(RemoteMessage message) {
    // ⛔ REMOVED (legacy/dead code): this used to branch into
    // _showTripNotification()/_showChatNotification(), which independently
    // played message.mp3 and showed a green '🚗 طلب رحلة جديد!' snackbar —
    // duplicating what fcm_setup.dart's handleForegroundMessage +
    // DriverController + SoundService already do (looping new_trip.mp3 +
    // the request card). Nothing calls this method anymore (see
    // _setupFCMListeners above), kept only so latestNotification/
    // latestNotificationType observers elsewhere don't break; it no longer
    // shows any UI or plays any sound.
    final data = message.data;
    final type = data['type'] ?? 'unknown';

    latestNotification.value = message;
    latestNotificationType.value = type == 'trip'
        ? NotificationType.tripRequested
        : NotificationType.chatMessage;
  }

  void handleNotificationTap(RemoteMessage message) {
    NotificationService.to.handleNotificationTap(message);
  }

  Future<void> _loadAppSettings() async {
    try {
      final box = GetStorage();

      isDarkMode.value = box.read('dark_mode') ?? false;
      currentLanguage.value = box.read('language') ?? 'ar';
      soundsEnabled.value = box.read('sounds_enabled') ?? true;
      vibrationsEnabled.value = box.read('vibrations_enabled') ?? true;
      notificationsEnabled.value = box.read('notifications_enabled') ?? true;

      if (currentLanguage.value == 'ar') {
        currentLocale.value = const Locale('ar', 'EG');
        Get.updateLocale(const Locale('ar', 'EG'));
      } else {
        currentLocale.value = const Locale('en', 'US');
        Get.updateLocale(const Locale('en', 'US'));
      }

      _applyTheme();
    } catch (e) { logSwallowed('app.loadSettings', e); }
  }

  Future<void> _checkAppStatus() async {
    try {
      if (isUnderMaintenance.value) {
        _showMaintenanceDialog();
      }
    } catch (e) { logSwallowed('app.maintenanceCheck', e); }
  }

  void showLoading([String? message]) {
    isLoading.value = true;
    loadingMessage.value = message ?? 'جاري التحميل...';
  }

  void hideLoading() {
    isLoading.value = false;
    loadingMessage.value = '';
  }

  Future<void> toggleTheme() async {
    try {
      isDarkMode.value = !isDarkMode.value;
      _applyTheme();

      final box = GetStorage();
      box.write('dark_mode', isDarkMode.value);

      Get.snackbar(
        'تم تغيير المظهر',
        isDarkMode.value ? 'تم تفعيل المظهر الداكن' : 'تم تفعيل المظهر الفاتح',
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 2),
      );
    } catch (e) { logSwallowed('app.toggleA', e); }
  }

  void _applyTheme() {
    if (isDarkMode.value) {
      Get.changeTheme(ThemeData.dark().copyWith(
        primaryColor: Colors.blue,
      ));
    } else {
      Get.changeTheme(ThemeData.light().copyWith(
        primaryColor: Colors.blue,
      ));
    }
  }

  Future<void> changeLanguage(String languageCode) async {
    try {
      currentLanguage.value = languageCode;

      if (languageCode == 'ar') {
        currentLocale.value = const Locale('ar', 'EG');
        Get.updateLocale(const Locale('ar', 'EG'));
      } else {
        currentLocale.value = const Locale('en', 'US');
        Get.updateLocale(const Locale('en', 'US'));
      }

      final box = GetStorage();
      box.write('language', languageCode);

      Get.snackbar(
        languageCode == 'ar' ? 'تم تغيير اللغة' : 'Language Changed',
        languageCode == 'ar'
            ? 'تم تغيير اللغة إلى العربية'
            : 'Language changed to English',
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 2),
      );
    } catch (e) { logSwallowed('app.toggleB', e); }
  }

  Future<void> updateSoundSettings({
    bool? sounds,
    bool? vibrations,
    bool? notifications,
  }) async {
    try {
      final box = GetStorage();

      if (sounds != null) {
        soundsEnabled.value = sounds;
        box.write('sounds_enabled', sounds);
      }

      if (vibrations != null) {
        vibrationsEnabled.value = vibrations;
        box.write('vibrations_enabled', vibrations);
      }

      if (notifications != null) {
        notificationsEnabled.value = notifications;
        box.write('notifications_enabled', notifications);

        await NotificationService.to.updateSettings();
      }
    } catch (e) { logSwallowed('app.notificationSettings', e); }
  }

  Future<void> vibrate({int duration = 100}) async {
    if (vibrationsEnabled.value) {
      await HapticFeedback.lightImpact();
    }
  }

  void playSound(String soundType) {
    if (soundsEnabled.value) {
      switch (soundType) {
        case 'notification':
          HapticFeedback.selectionClick();
          break;
        case 'success':
          HapticFeedback.mediumImpact();
          break;
        case 'error':
          HapticFeedback.heavyImpact();
          break;
      }
    }
  }

  void onAppLifecycleStateChanged(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _onAppResumed();
        break;
      case AppLifecycleState.paused:
        _onAppPaused();
        break;
      case AppLifecycleState.inactive:
        break;
      case AppLifecycleState.detached:
        _onAppDetached();
        break;
      case AppLifecycleState.hidden:
    }
  }

  void _onAppResumed() {
    isInBackground.value = false;
    _backgroundTimer?.cancel();

    _checkAppStatus();

    if (Get.isRegistered<AuthController>()) {
      final authController = Get.find<AuthController>();
      if (authController.isLoggedIn.value) {
        LocationService.to.getCurrentLocation();
      }
    }
  }

  void _onAppPaused() {
    isInBackground.value = true;
    backgroundDuration.value = 0;

    _backgroundTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      backgroundDuration.value++;
    });
  }

  void _onAppDetached() {
    _backgroundTimer?.cancel();
  }

  Future<void> _refreshAppData() async {
    try {
      if (Get.isRegistered<AuthController>()) {
        final authController = Get.find<AuthController>();
        if (authController.isLoggedIn.value) {
          await authController
              .loadUserData(authController.currentUser.value!.id);

          await LocationService.to.getCurrentLocation();
        }
      }
    } catch (e) { logSwallowed('app.locationRefresh', e); }
  }

  void _showMaintenanceDialog() {
    Get.dialog(
      WillPopScope(
        onWillPop: () async => false,
        child: AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.build, color: Colors.orange),
              SizedBox(width: 8),
              Text('التطبيق تحت الصيانة'),
            ],
          ),
          content: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'نعتذر، التطبيق حالياً تحت الصيانة لتحسين الخدمة. سيعود قريباً.',
                style: TextStyle(fontSize: 16),
              ),
              SizedBox(height: 20),
              CircularProgressIndicator(),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => SystemNavigator.pop(),
              child: const Text('إغلاق التطبيق'),
            ),
          ],
        ),
      ),
      barrierDismissible: false,
    );
  }

  void showError(String message, {String? title}) {
    playSound('error');
    vibrate(duration: 200);

    Get.snackbar(
      title ?? 'خطأ',
      message,
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.red,
      colorText: Colors.white,
      icon: const Icon(Icons.error, color: Colors.white),
      duration: const Duration(seconds: 4),
    );
  }

  void showSuccess(String message, {String? title}) {
    playSound('success');
    vibrate(duration: 100);

    Get.snackbar(
      title ?? 'نجح',
      message,
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.green,
      colorText: Colors.white,
      icon: const Icon(Icons.check_circle, color: Colors.white),
      duration: const Duration(seconds: 3),
    );
  }

  void showInfo(String message, {String? title}) {
    Get.snackbar(
      title ?? 'معلومات',
      message,
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.blue,
      colorText: Colors.white,
      icon: const Icon(Icons.info, color: Colors.white),
      duration: const Duration(seconds: 3),
    );
  }

  void showWarning(String message, {String? title}) {
    Get.snackbar(
      title ?? 'تحذير',
      message,
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.orange,
      colorText: Colors.white,
      icon: const Icon(Icons.warning, color: Colors.white),
      duration: const Duration(seconds: 4),
    );
  }

  bool validateInput(String input, {InputType type = InputType.general}) {
    switch (type) {
      case InputType.phone:
        return RegExp(r'^(010|011|012|015)[0-9]{8}$').hasMatch(input);
      case InputType.email:
        return RegExp(r'^[^@]+@[^@]+\.[^@]+$').hasMatch(input);
      case InputType.name:
        return input.trim().length >= 2;
      case InputType.general:
        return input.trim().isNotEmpty;
    }
  }

  String formatPhoneNumber(String phone) {
    if (phone.length == 11 && phone.startsWith('0')) {
      return '+20${phone.substring(1)}';
    } else if (phone.length == 10) {
      return '+20$phone';
    }
    return phone;
  }

  String formatCurrency(double amount, {String currency = 'د.ع'}) {
    return '${amount.toStringAsFixed(2)} $currency';
  }

  String formatDistance(double distanceKm) {
    if (distanceKm < 1) {
      return '${(distanceKm * 1000).round()} متر';
    } else {
      return '${distanceKm.toStringAsFixed(1)} كم';
    }
  }

  String formatDuration(int minutes) {
    if (minutes < 60) {
      return '$minutes دقيقة';
    } else {
      final hours = minutes ~/ 60;
      final remainingMinutes = minutes % 60;
      return '$hours ساعة ${remainingMinutes > 0 ? '$remainingMinutes دقيقة' : ''}';
    }
  }

  String formatDateTime(DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    if (difference.inDays == 0) {
      final hour = dateTime.hour;
      final minute = dateTime.minute.toString().padLeft(2, '0');
      final amPm = hour >= 12 ? 'م' : 'ص';
      final displayHour = hour > 12
          ? hour - 12
          : hour == 0
              ? 12
              : hour;
      return 'اليوم $displayHour:$minute $amPm';
    } else if (difference.inDays == 1) {
      return 'أمس';
    } else if (difference.inDays < 7) {
      return '${difference.inDays} أيام';
    } else {
      return '${dateTime.day}/${dateTime.month}/${dateTime.year}';
    }
  }

  Future<void> resetApp() async {
    try {
      showLoading('جاري إعادة تعيين التطبيق...');

      if (Get.isRegistered<AuthController>()) {
        await Get.find<AuthController>().signOut();
      }

      final box = GetStorage();
      await box.erase();

      await _loadAppSettings();

      hideLoading();
      showSuccess('تم إعادة تعيين التطبيق بنجاح');

      Get.offAllNamed('/splash');
    } catch (e) {
      hideLoading();
      showError('خطأ في إعادة تعيين التطبيق: $e');
    }
  }

  @override
  void onClose() {
    _backgroundTimer?.cancel();
    _networkWatcher?.cancel();
    super.onClose();
  }
}

enum InputType {
  general,
  phone,
  email,
  name,
}
