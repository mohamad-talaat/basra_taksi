import 'dart:async';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/core/location/unified_location_service.dart';
import 'package:basra_taksi/core/trip/trip_lifecycle_mixin.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/repositories/trip_repository.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/services/backend_service.dart';
import 'package:basra_taksi/services/data_service.dart';
import 'package:basra_taksi/services/location_service.dart';
import 'package:basra_taksi/services/socket_location_service.dart';
import 'package:basra_taksi/services/trip_services/trip_stream_manager.dart';
import 'package:basra_taksi/services/unified_api_service.dart';
import 'package:basra_taksi/services/app_settings_service.dart';
import 'package:basra_taksi/services/unified_location_tracker.dart';
import 'package:basra_taksi/services/chat_service/sound_service.dart';
import 'package:basra_taksi/views/driver/driver_trip_tracking_view.dart';
import 'package:basra_taksi/views/common/background_location_disclosure_screen.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:get_storage/get_storage.dart';
import 'package:basra_taksi/utils/safe_log.dart';

class DriverController extends GetxController with TripLifecycleMixin {
  static DriverController get to => Get.find();
  final PageController tripRequestsController = PageController();

  bool isSelfCancelling = false;
  bool _isAccepting = false;
  bool _isCheckingActiveTrip = false;
  bool _isFetchingRequests = false;

  AuthController get auth => Get.find<AuthController>();
  UnifiedLocationService get tracker => Get.find<UnifiedLocationService>();
  UnifiedLocationTracker get locationTracker =>
      Get.find<UnifiedLocationTracker>();
  LocationService get locationService => Get.find<LocationService>();
  GetStorage get storage => GetStorage();
  UnifiedApiService get _api => Get.find<UnifiedApiService>();
  SocketLocationService get _socket => Get.find<SocketLocationService>();

  final _repository = TripRepository();
  final _db = DataService();

  @override
  void onInit() {
    super.onInit();
    _linkToUnifiedTracker();
    _loadSavedStatus();
    // Stop the long ride-request ringtone as soon as the last pending
    // request disappears (declined, expired, taken by another driver, or
    // accepted — acceptTrip() also clears tripRequests immediately).
    ever(tripRequests, (list) {
      if (list.isEmpty && Get.isRegistered<SoundService>()) {
        SoundService.to.stopRingtone();
      }
    });
  }

  Future<void> acceptTrip(String tripId) async {
    if (_isAccepting) return;
    _isAccepting = true;
    try {
      if (driverId == null) return;

      final trip = tripRequests.firstWhereOrNull((t) => t.id == tripId);
      if (trip == null) {
        Get.snackbar('خطأ', 'الرحلة غير متاحة',
            backgroundColor: Colors.red, colorText: Colors.white);
        return;
      }

      stopListeningForRequests();
      if (Get.isRegistered<SoundService>()) SoundService.to.stopRingtone();

      final driver = auth.currentUser.value;
      final result = await _api.acceptTrip(
        tripId,
        driverId!,
        driverName: driver?.name,
        driverPhone: driver?.phone,
        driverPhoto: driver?.profileImage,
      );

      if (result['success'] == true) {
        final acceptedTrip = result['trip'] != null
            ? TripModel.fromMap(Map<String, dynamic>.from(result['trip']))
            : trip.copyWith(driverId: driverId, status: TripStatus.accepted);

        storage.write('lastActiveTripId', acceptedTrip.id);
        currentTrip.value = acceptedTrip;
        isOnTrip.value = true;
        isAvailable.value = false;
        tripRequests.clear();
        _localReceivedAt.clear();
        declinedTrips.clear();

        locationTracker.startTracking(intervalSeconds: 2, minDistance: 3.0);
        await Future.delayed(const Duration(milliseconds: 100));
        Get.off(
          () => const DriverTripTrackingView(),
          arguments: {'trip': acceptedTrip},
          preventDuplicates: true,
          transition: Transition.fadeIn,
          duration: const Duration(milliseconds: 300),
        );
      } else {
        if (isOnline.value) startListeningForRequests();

        final code = result['code']?.toString() ?? '';
        final error = result['error']?.toString() ?? 'خطأ غير معروف';
        String msg = 'فشل قبول الرحلة';
        if (code == 'TRIP_LOCKED') {
          msg = '⏳ الرحلة قيد المعالجة من سائق آخر';
        } else if (code == 'TRIP_NOT_AVAILABLE' || code == 'TRIP_NOT_FOUND')
          msg = '❌ الرحلة تم قبولها أو إلغاؤها';
        else if (error.contains('Status: 409'))
          msg = '⏳ الرحلة قيد المعالجة';
        else if (error.contains('Status: 404'))
          msg = '❌ الرحلة غير موجودة';
        else if (error.contains('Status: 401'))
          msg = '🔐 خطأ في التوثيق - أعد تسجيل الدخول';
        else if (error.contains('Status: 500'))
          msg = '⚠️ خطأ في الخادم - حاول مرة أخرى';

        Get.snackbar('فشل قبول الرحلة', msg,
            backgroundColor: Colors.orange[700],
            colorText: Colors.white,
            duration: const Duration(seconds: 5),
            snackPosition: SnackPosition.TOP);
      }
    } catch (e) {
      if (isOnline.value) startListeningForRequests();
      Get.snackbar('خطأ', 'حدث خطأ: ${e.toString()}',
          backgroundColor: Colors.red, colorText: Colors.white);
    } finally {
      _isAccepting = false;
    }
  }

  Future<void> acceptTripRequest(TripModel trip) async {
    await acceptTrip(trip.id);
  }

  @override
  final currentTrip = Rx<TripModel?>(null);
  final isOnTrip = RxBool(false);
  final isOnline = RxBool(false);
  final isAvailable = RxBool(true);

  final tripRequests = <TripModel>[].obs;
  final declinedTrips = <String>[].obs;

  final _localReceivedAt = <String, DateTime>{};

  final currentBalance = RxDouble(0.0);
  final todayEarnings = RxDouble(0.0);
  final weekEarnings = RxDouble(0.0);
  final monthEarnings = RxDouble(0.0);
  final completedTripsToday = RxInt(0);
  final totalCompletedTrips = RxInt(0);
  final monthTrips = RxInt(0);
  final monthCommission = RxDouble(0.0);
  final bestDayDate = RxnString();
  final bestDayEarnings = RxDouble(0.0);
  // Last-90-days block shown in the detailed-stats sheet.
  final quarterTrips = RxInt(0);
  final quarterEarnings = RxDouble(0.0);
  final quarterCommission = RxDouble(0.0);
  final quarterBestDayDate = RxnString();
  final quarterBestDayEarnings = RxDouble(0.0);

  final tripHistory = <TripModel>[].obs;
  final isLoadingHistory = RxBool(false);

  final currentLocation = Rx<LatLng?>(null);
  int currentTripIndex = 0;

  Timer? _requestsPollTimer;

  String? get driverId => auth.currentUser.value?.id;

  bool get isDriverEligible {
    final user = auth.currentUser.value;
    if (user == null) return false;

    if (user.isBanned == true) return false;
    if (user.isSuspended == true) return false;
    if (user.isBlocked == true) return false;
    if (user.isApproved == false) return false;

    final balance = auth.currentBalance.value;
    final limit = AppSettingsService.to.driverDebtLimitIqD.toDouble();
    if (balance <= -limit) return false;
    return true;
  }

  bool get isAtDebtLimit {
    final balance = auth.currentBalance.value;
    final limit = AppSettingsService.to.driverDebtLimitIqD.toDouble();
    return balance <= -limit;
  }

  void forceOfflineDueToDebt() {
    logger.w('🚫 [DEBT] تجاوز حد الدين - إجبار الأوفلاين');
    stopListeningForRequests();
    tripRequests.clear();
    isOnline.value = false;
    storage.write('driver_online', false);
    locationTracker.stopTracking();

    if (driverId != null) {
      _api.updateDriverStatus(driverId!, false).catchError((_) {
        return false;
      });
    }
  }

  void _updateTripRequestsList(List<TripModel> newRequests) {
    final activeRequests = newRequests
        .where((trip) =>
            !declinedTrips.contains(trip.id) &&
            trip.status == TripStatus.pending)
        .toList();

    if (activeRequests.length == tripRequests.length) {
      bool isSame = true;
      for (int i = 0; i < activeRequests.length; i++) {
        if (activeRequests[i].id != tripRequests[i].id) {
          isSame = false;
          break;
        }
      }
      if (isSame) return;
    }

    tripRequests.assignAll(activeRequests);

    if (currentTripIndex >= tripRequests.length) {
      currentTripIndex = tripRequests.isEmpty ? 0 : tripRequests.length - 1;
      if (tripRequestsController.hasClients) {
        tripRequestsController.jumpToPage(currentTripIndex);
      }
    }
  }

  LatLng? _previousDriverLocation;
  double _currentBearing = 0.0;

  void _linkToUnifiedTracker() {
    ever(locationTracker.currentLocation, (LatLng? location) {
      if (location != null) {
        if (_previousDriverLocation != null) {
          _currentBearing = _calculateBearing(
            _previousDriverLocation!,
            location,
          );
        }
        _previousDriverLocation = location;
        currentLocation.value = location;

        if (Get.isRegistered<MyMapController>()) {
          final map = Get.find<MyMapController>();
          map.updateDriverMarker(
            location: location,
            bearing: _currentBearing,
            tripId: currentTrip.value?.id,
          );
        }

        if (isOnTrip.value &&
            _socket.isConnected.value &&
            currentTrip.value != null) {
          _socket.updateLocation(
            tripId: currentTrip.value!.id,
            lat: location.latitude,
            lng: location.longitude,
          );
        }
      }
    });
  }

  double _calculateBearing(LatLng start, LatLng end) {
    const Distance distance = Distance();
    final bearing = distance.bearing(start, end);
    return bearing;
  }

  BackendService back = BackendService();

  /// ✅ Google Play "Prominent Disclosure" requirement for
  /// ACCESS_BACKGROUND_LOCATION: shown ONLY in the driver/captain flow,
  /// and ONLY before the native background-location permission request —
  /// never in the passenger flow, which stays limited to foreground
  /// (ACCESS_FINE_LOCATION) permission.
  /// Returns true if the driver may proceed to go online (background
  /// location either already granted, or just granted after consent).
  Future<bool> _ensureBackgroundLocationConsent() async {
    if (await locationService.hasBackgroundLocationPermission()) {
      return true;
    }

    final agreed = await BackgroundLocationDisclosureScreen.show();
    if (!agreed) {
      Get.snackbar(
        'تنبيه',
        'لازم توافق على صلاحية الموقع بالخلفية عشان تستقبل طلبات الرحلات وانت أونلاين',
        backgroundColor: Colors.orange,
        colorText: Colors.white,
        duration: const Duration(seconds: 4),
      );
      return false;
    }

    final granted = await locationService.requestBackgroundLocationPermission();
    if (!granted) {
      Get.snackbar(
        'تنبيه',
        'تم رفض صلاحية الموقع بالخلفية من إعدادات النظام. يمكنك تفعيلها من إعدادات الجهاز',
        backgroundColor: Colors.orange,
        colorText: Colors.white,
        duration: const Duration(seconds: 4),
      );
    }
    return granted;
  }

  Future<void> toggleOnlineStatus() async {
    if (driverId == null) return;

    final newStatus = isOnline.value;

    // ✅ Background-location prominent disclosure + consent, ONLY when the
    // driver is going online (i.e. right before we would start background
    // location tracking to receive nearby trip requests).
    if (newStatus) {
      final consented = await _ensureBackgroundLocationConsent();
      if (!consented) {
        isOnline.value = false;
        storage.write('driver_online', false);
        return;
      }
    }

    storage.write('driver_online', newStatus);
    // Local intent is authoritative: flip tracking/listeners immediately so they never
    // depend on (or race with) the server round-trip below.
    isOnline.value = newStatus;
    if (newStatus) {
      locationTracker.startTracking(intervalSeconds: 3, minDistance: 5.0);
      startListeningForRequests();
    } else {
      locationTracker.stopTracking();
      stopListeningForRequests();
    }

    final synced = await _syncOnlineToServer(newStatus);
    if (!synced) {
      logger.w('⚠️ toggleOnlineStatus — فشل تحديث السيرفر، storage محفوظ');
      Get.snackbar('تحذير', 'تعذّر الاتصال بالسيرفر، سيتم المحاولة عند الاتصال',
          backgroundColor: Colors.orange,
          colorText: Colors.white,
          duration: const Duration(seconds: 3));
    }
  }

  /// Pushes the online/offline state (with last known location) to the server.
  /// UnifiedApiService.updateDriverStatus returns false (does not throw) on failure,
  /// so the result is checked and retried once.
  Future<bool> _syncOnlineToServer(bool online) async {
    if (driverId == null) return false;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final loc = currentLocation.value;
        final ok = await _api.updateDriverStatus(
          driverId!,
          online,
          lat: loc?.latitude,
          lng: loc?.longitude,
        );
        if (ok) return true;
      } catch (e) {
        logger.w('⚠️ _syncOnlineToServer attempt ${attempt + 1} failed: $e');
      }
      await Future.delayed(const Duration(seconds: 2));
    }
    return false;
  }

  void _loadSavedStatus() {
    _applyStoredOnlineStatus();
  }

  Future<void> _restoreOnlineStatusFromServer() async {
    try {
      final userData = await back.getUser(driverId!);
      if (userData == null) {
        _applyStoredOnlineStatus();
        return;
      }

      final serverOnline = userData['isOnline'] == true;
      logger.w(
          '🔄 استعادة Online من السيرفر: ${serverOnline ? "متصل" : "غير متصل"}');
      isOnline.value = serverOnline;
      storage.write('driver_online', serverOnline);
      if (serverOnline) {
        locationTracker.startTracking(intervalSeconds: 3, minDistance: 5.0);
        startListeningForRequests();
      }
    } catch (e) {
      logger.w('⚠️ فشل جلب حالة السائق من السيرفر — fallback للـ storage: $e');
      _applyStoredOnlineStatus();
    }
  }

  void _applyStoredOnlineStatus() {
    final saved = storage.read<bool>('driver_online') ?? false;
    logger.w('🔄 استعادة حالة (storage): ${saved ? "متصل" : "غير متصل"}');
    isOnline.value = saved;
    if (saved) {
      locationTracker.startTracking(intervalSeconds: 3, minDistance: 5.0);
      startListeningForRequests();
      // Re-assert Online on the server: a socket drop/restart may have zeroed it in MongoDB.
      _syncOnlineToServer(true).ignore();
    }
  }

  Future<void> checkActiveTrip() async {
    if (driverId == null || _isCheckingActiveTrip) return;
    _isCheckingActiveTrip = true;
    try {
      final trip = await _api.getActiveTrip(driverId!);
      if (trip != null) {
        final tripId = (trip['_id'] ?? trip['id'] ?? '').toString();
        logger.w('✅ توجد رحلة نشطة: $tripId');

        if (tripId.isNotEmpty) storage.write('lastActiveTripId', tripId);
        currentTrip.value = TripModel.fromMap(trip);
        isOnTrip.value = true;

        if (Get.currentRoute != AppRoutes.DRIVER_TRIP_TRACKING) {
          logger.w('🔄 الانتقال لصفحة التتبع للرحلة النشطة');
          await Future.delayed(const Duration(milliseconds: 300));
          Get.off(
            () => const DriverTripTrackingView(),
            arguments: {'trip': currentTrip.value},
            preventDuplicates: true,
          );
        }
      } else {
        final cachedId = storage.read<String>('lastActiveTripId');
        if (cachedId != null && cachedId.isNotEmpty) {
          logger.w('🔄 Hot restart: محاولة استعادة الرحلة المخزنة: $cachedId');
          try {
            final res = await _api.getTripById(cachedId);
            if (res['success'] == true && res['trip'] != null) {
              final cachedTrip =
                  TripModel.fromMap(Map<String, dynamic>.from(res['trip']));
              if (cachedTrip.isActive) {
                logger.w('✅ تم استعادة الرحلة من الـ cache');
                currentTrip.value = cachedTrip;
                isOnTrip.value = true;
                if (Get.currentRoute != AppRoutes.DRIVER_TRIP_TRACKING) {
                  await Future.delayed(const Duration(milliseconds: 300));
                  Get.off(
                    () => const DriverTripTrackingView(),
                    arguments: {'trip': cachedTrip},
                    preventDuplicates: true,
                  );
                }
                return;
              }
            }
          } catch (err) { logSwallowed('driver_controller.checkActiveTrip', err); }
          storage.remove('lastActiveTripId');
        }
        logger.w('ℹ️ لا توجد رحلة نشطة - استعادة الحالة');

        isOnTrip.value = false;
        currentTrip.value = null;
        _loadSavedStatus();
      }
    } catch (e) {
      logger.w('❌ Error checking active trip: $e');

      final cachedId = storage.read<String>('lastActiveTripId');
      if (cachedId != null && cachedId.isNotEmpty) {
        logger.w('⚡ Fallback to cached trip on error');
        if (Get.currentRoute != AppRoutes.DRIVER_TRIP_TRACKING) {
          await Future.delayed(const Duration(milliseconds: 300));
          Get.off(() => const DriverTripTrackingView(),
              preventDuplicates: true);
        }
        return;
      }
      _loadSavedStatus();
    } finally {
      _isCheckingActiveTrip = false;
    }
  }

  void _setupSocketListeners() {
    if (!_socket.isSocketEnabled) {
      logger.w('⚠️ Socket.io disabled');
      return;
    }

    final socket = _socket.socket;
    if (socket == null) {
      logger.w('❌ Socket is null');
      return;
    }

    logger.w('🔧 Setting up Socket listeners...');

    socket.off('new_trip_request');
    socket.on('new_trip_request', (data) {
      logger.w('📡 NEW_TRIP_REQUEST received');

      if (!isDriverEligible) {
        logger.w('🚫 [ELIGIBILITY] Socket: سائق غير مؤهل - تجاهل الطلب');
        return;
      }

      if (!isOnline.value || isOnTrip.value) {
        logger.w('⚠️ Driver not available - ignoring');
        return;
      }

      try {
        final tripData = Map<String, dynamic>.from(data);
        final tripId = tripData['tripId'] ?? tripData['id'];

        if (tripId == null || declinedTrips.contains(tripId)) {
          logger.w('⚠️ Invalid or declined trip: $tripId');
          return;
        }

        logger.w('✅ Adding trip request: $tripId');
        _addTripRequest(tripData);
      } catch (e) {
        logger.w('❌ Error processing trip: $e');
      }
    });

    socket.off('trip_accepted_by_other');
    socket.on('trip_accepted_by_other', (data) {
      final tripId = data['tripId'] as String?;
      if (tripId != null) {
        logger.w('🚫 Trip $tripId accepted by other driver');
        tripRequests.removeWhere((t) => t.id == tripId);
      }
    });

    socket.off('trip_cancelled');
    socket.on('trip_cancelled', (data) {
      final tripId = data['tripId'] as String?;
      final reason = data['reason'] as String?;
      if (tripId != null) {
        logger.w('⏰ Trip $tripId cancelled (reason: $reason)');
        tripRequests.removeWhere((t) => t.id == tripId);
        if (reason == 'expired') {
          Get.snackbar('⏰ انتهى الوقت', 'انتهى وقت طلب الرحلة',
              backgroundColor: Colors.orange, colorText: Colors.white);
        }
      }
    });

    socket.off('reconnect');
    socket.on('reconnect', (_) {
      logger.w('🔄 Socket reconnected - re-registering driver');
      if (driverId != null && isOnline.value) {
        socket.emit('register_driver', {'driverId': driverId});
        socket.emit('driver_online', {'driverId': driverId});
        _fetchPendingRequests();
      }
    });

    socket.off('trip_rush_updated');
    socket.on('trip_rush_updated', (data) {
      if (data is Map) applyRushUpdate(Map<String, dynamic>.from(data));
    });
    logger.w('✅ Socket listeners configured');
  }

  bool _socketListenersSetup = false;

  void startLocationUpdates() {
    logger.w('👍 تفعيل التتبع الموحد للسائق');

    locationTracker.startTracking(intervalSeconds: 3, minDistance: 5.0);
  }

  void stopLocationUpdates() {
    logger.w('⛔ إيقاف التتبع الموحد');
    locationTracker.stopTracking();
  }

  void startListeningForRequests() {
    if (driverId == null) {
      logger.w('⚠️ No driverId - skipping listener setup');
      return;
    }

    if (!isDriverEligible) {
      logger.w(
          '🚫 [ELIGIBILITY] السائق غير مؤهل - تجاهل الطلبات بدون تغيير حالة Online');
      return;
    }

    if (!isOnline.value) {
      logger.d('[OFFLINE] السائق أوفلاين - تم تجاهل إعداد الـ listeners');
      return;
    }

    logger.w('📡 ========== STARTING TRIP LISTENERS ==========');
    logger.w('👤 Driver: $driverId');
    logger.w('🟢 Online: ${isOnline.value} | On Trip: ${isOnTrip.value}');

    if (!_socketListenersSetup) {
      _setupSocketListeners();
      _socketListenersSetup = true;
    }

    Future.delayed(const Duration(milliseconds: 500), () {
      if (_socket.socket != null && driverId != null) {
        _socket.socket!.emit('register_driver', {'driverId': driverId});
        _socket.socket!.emit('driver_online', {'driverId': driverId});

        _socket.socket!.emit('join', 'driver:$driverId');

        logger.w('✅ Socket registration + room join sent for: $driverId');
      } else {
        logger.w('❌ Socket NULL or no driverId');
      }
    });

    _requestsPollTimer?.cancel();
    _requestsPollTimer = Timer.periodic(const Duration(seconds: 8), (_) async {
      if (!isDriverEligible) {
        return;
      }
      if (!isOnline.value || isOnTrip.value) return;
      await _fetchPendingRequests();
    });

    _fetchPendingRequests();

    logger.w('✅ ========== LISTENERS READY ==========');
  }

  @override
  void onTripUpdated(TripModel trip) {
    isOnTrip.value = trip.isActive;

    switch (trip.status) {
      case TripStatus.cancelled:
        _handleCancelled();
        break;
      case TripStatus.completed:
        _handleCompleted();
        break;
      default:
        break;
    }
  }

  @override
  void onTripDeleted() {
    currentTrip.value = null;
    isOnTrip.value = false;
    isAvailable.value = true;
  }

  void _handleCancelled() {
    currentTrip.value = null;
    isOnTrip.value = false;
    isAvailable.value = true;
    storage.remove('lastActiveTripId');

    if (Get.isRegistered<MyMapController>()) {
      final map = Get.find<MyMapController>();
      map.clearTripMarkers();
    }

    Get.offAllNamed(AppRoutes.DRIVER_HOME);
  }

  void _handleCompleted() {
    currentTrip.value = null;
    isOnTrip.value = false;
    isAvailable.value = true;
    storage.remove('lastActiveTripId');

    if (Get.isRegistered<MyMapController>()) {
      final map = Get.find<MyMapController>();
      map.clearTripMarkers();
    }
  }

  void stopListeningForRequests() {
    _requestsPollTimer?.cancel();
    _localReceivedAt.clear();
    _socketListenersSetup = false;
    tripRequests.clear();
    if (_socket.isSocketEnabled && _socket.socket != null) {
      _socket.socket!.off('new_trip_request');
      _socket.socket!.off('trip_accepted_by_other');
      _socket.socket!.off('trip_cancelled');
      _socket.socket!.off('trip_rush_updated');
      _socket.socket!.off('reconnect');
      _socket.socket!.emit('driver_offline', {'driverId': driverId});
    }
  }

  /// Applies a rush-mode update (socket event or FCM backup) everywhere the trip lives.
  /// Assigning to the Rx values is what makes every bound Obx repaint immediately.
  void applyRushUpdate(Map<String, dynamic> data) {
    final tripView = data['trip'];
    final tripId = (data['tripId'] ?? (tripView is Map ? tripView['id'] : null))
        ?.toString();
    if (tripId == null) return;

    final isRush =
        data['isRush'] != false && data['isRush']?.toString() != 'false';
    final fare = _toDouble(data['newFare'] ?? data['fare']);
    final originalFare = _toDouble(data['originalFare']);

    TripModel rushed(TripModel trip) => trip.copyWith(
          isRush: isRush,
          fare: fare ?? trip.fare,
          originalFare: originalFare ?? trip.originalFare,
        );

    final active = currentTrip.value;
    if (active != null && active.id == tripId)
      currentTrip.value = rushed(active);

    final index = tripRequests.indexWhere((t) => t.id == tripId);
    if (index != -1) tripRequests[index] = rushed(tripRequests[index]);
  }

  double? _toDouble(dynamic value) =>
      value == null ? null : double.tryParse(value.toString());

  /// Used by the native "Decline" notification action.
  void declineTrip(String tripId) {
    if (!declinedTrips.contains(tripId)) declinedTrips.add(tripId);
    tripRequests.removeWhere((t) => t.id == tripId);
    _localReceivedAt.remove(tripId);
  }

  Future<void> fetchPendingRequests() => _fetchPendingRequests();

  Future<void> _fetchPendingRequests() async {
    if (driverId == null || !isOnline.value || _isFetchingRequests) return;
    if (!isDriverEligible) return;
    _isFetchingRequests = true;
    try {
      final requests = await _api.getDriverPendingRequests(driverId!);

      final List<TripModel> parsed = requests
          .map((data) => TripModel.fromMap(Map<String, dynamic>.from(data)))
          .where((trip) => !declinedTrips.contains(trip.id))
          .toList();

      final serverIds = parsed.map((e) => e.id).toSet();

      // ⚠️ FLICKER FIX (2026-08-13): this used to end with an unconditional
      // tripRequests.refresh() regardless of whether anything actually
      // changed. .add()/.removeWhere() on a GetX RxList already notify
      // listeners on their own whenever they truly mutate the list -- the
      // extra unconditional refresh() forced a rebuild (replaying the
      // request card's entrance animation from scratch) even when a
      // redundant call to this function found ZERO actual changes, which is
      // exactly what a Captain reported as "the card shows, then a second
      // later slides away and pops back up again" (two independent
      // resume-triggered fetches landing close together, the second one
      // finding nothing new but still forcing a rebuild). Now we only
      // refresh() when something was genuinely added or removed.
      bool changed = false;

      tripRequests.removeWhere((local) {
        if (!serverIds.contains(local.id)) {
          _localReceivedAt.remove(local.id);
          changed = true;
          return true;
        }
        return false;
      });

      for (var serverTrip in parsed) {
        if (!tripRequests.any((t) => t.id == serverTrip.id)) {
          _localReceivedAt[serverTrip.id] = DateTime.now();
          tripRequests.add(serverTrip);
          changed = true;
        }
      }

      if (changed) tripRequests.refresh();
    } catch (e) {
      logger.w('❌ Error fetching requests: $e');
    } finally {
      _isFetchingRequests = false;
    }
  }

  void _addTripRequest(Map<String, dynamic> data) async {
    if (!isDriverEligible) {
      logger.w('🚫 [ELIGIBILITY] تجاهل الطلب - السائق غير مؤهل');
      return;
    }
    try {
      String tripId =
          (data['tripId'] ?? data['_id'] ?? data['id'] ?? '').toString();
      if (tripId.isEmpty) return;

      logger.w('📡 وصل إشعار لرحلة: $tripId، جاري التحقق من جودة البيانات...');

      Map<String, dynamic> finalData = data;

      bool isDataIncomplete = data['pickupLocation'] == null ||
          (data['pickupLocation'] is Map &&
              data['pickupLocation']['lat'] == null);

      if (isDataIncomplete) {
        logger.w(
            '⚠️ بيانات السوكت لرحلة $tripId ناقصة، جاري جلب النسخة الأصلية من السيرفر...');

        final response = await _api.getTripById(tripId);
        if (response['success'] == true && response['trip'] != null) {
          finalData = response['trip'];
          logger.w('✅ تم جلب البيانات كاملة من السيرفر لرحلة $tripId');
        } else {
          logger.w('❌ فشل جلب بيانات الرحلة من السيرفر، قد لا تظهر بشكل صحيح');
        }
      }

      final trip = TripModel.fromMap(finalData);

      if (trip.id.isNotEmpty && !tripRequests.any((t) => t.id == trip.id)) {
        _localReceivedAt[trip.id] = DateTime.now();
        tripRequests.add(trip);
        tripRequests.refresh();
        logger.w(
            '🚀 تمت إضافة الرحلة للكارد بنجاح: ${trip.riderName} | الأجرة: ${trip.fare}');
      }
    } catch (e) {
      logger.w('❌ خطأ كارثي في معالجة طلب الرحلة: $e');
    }
  }

  Future<void> endTrip(String tripId) => _updateStatus(TripStatus.completed);

  Future<void> loadEarningsData() => fetchEarningsOverview();

  Future<void> fetchEarningsOverview() async {
    if (driverId == null) return;
    final stats = await _repository.getDriverStats(driverId!);
    if (stats.isEmpty) return; // keep the last known numbers on a failed call
    Map<String, dynamic> bucket(String k) =>
        stats[k] is Map ? Map<String, dynamic>.from(stats[k] as Map) : const {};
    double money(Object? v) => (v is num) ? v.toDouble() : 0.0;
    int count(Object? v) => (v is num) ? v.toInt() : 0;

    final today = bucket('today'), week = bucket('week'), month = bucket('month');
    todayEarnings.value = money(today['earnings']);
    weekEarnings.value = money(week['earnings']);
    monthEarnings.value = money(month['earnings']);
    completedTripsToday.value = count(today['trips']);
    monthTrips.value = count(month['trips']);
    monthCommission.value = money(stats['monthCommission']);
    totalCompletedTrips.value = count(stats['totalTrips']);
    final best = bucket('bestDay');
    bestDayDate.value = best['date']?.toString();
    bestDayEarnings.value = money(best['earnings']);

    final q = bucket('quarter');
    quarterTrips.value = count(q['trips']);
    quarterEarnings.value = money(q['earnings']);
    quarterCommission.value = money(q['commission']);
    final qBest = q['bestDay'] is Map
        ? Map<String, dynamic>.from(q['bestDay'] as Map)
        : const <String, dynamic>{};
    quarterBestDayDate.value = qBest['date']?.toString();
    quarterBestDayEarnings.value = money(qBest['earnings']);
  }

  Future<void> loadTripHistory() async {
    if (driverId == null) return;
    isLoadingHistory.value = true;
    try {
      tripHistory.value = await _repository.loadDriverHistory(driverId!);
    } finally {
      isLoadingHistory.value = false;
    }
  }

  Future<void> surePayment() async {
    final paymentLock = storage.read('paymentLock');
    if (paymentLock == null || paymentLock['status'] != 'pending') return;

    final tripId = paymentLock['tripId'];
    final tripDoc = await _db.collection('trips').doc(tripId).get();

    if (tripDoc.exists) {
      final trip = TripModel.fromMap(tripDoc.data());
      Get.offAllNamed(AppRoutes.DRIVER_PAYMENT_CONFIRMATION,
          arguments: {'trip': trip});
    }
  }

  Future<void> completeTrip() async {
    if (currentTrip.value == null) return;
    await _updateStatus(TripStatus.completed);
  }

  Future<void> markAsArrived() async {
    if (currentTrip.value == null) return;

    await _updateStatus(TripStatus.driverArrived);
  }

  Future<void> startTrip() async {
    if (currentTrip.value == null) return;
    await _updateStatus(TripStatus.inProgress);
  }

  bool _isUpdatingStatus = false;

  Future<void> _updateStatus(TripStatus status) async {
    final trip = currentTrip.value;
    if (trip == null || _isUpdatingStatus) return;
    _isUpdatingStatus = true;
    try {
      final success = (await _api.updateTrip(trip.id, {
        'status': _mapStatusToBackend(status),
        'updatedAt': DateTime.now().toIso8601String(),
      }) as dynamic);
      final isSuccess =
          success == true || (success is Map && success['success'] == true);
      if (isSuccess) {
        currentTrip.value = trip.copyWith(status: status);
        currentTrip.refresh();
        _notifyRiderOfStatusChange(status);
      }
    } catch (e) {
      logger.w('❌ Error updating status: $e');
    } finally {
      _isUpdatingStatus = false;
    }
  }

  String _mapStatusToBackend(TripStatus status) {
    switch (status) {
      case TripStatus.pending:
        return 'pending';
      case TripStatus.accepted:
        return 'accepted';
      case TripStatus.driverArrived:
        return 'driver_arrived';
      case TripStatus.inProgress:
        return 'in_progress';
      case TripStatus.completed:
        return 'completed';
      case TripStatus.cancelled:
        return 'cancelled';
    }
  }

  Future<void> _notifyRiderOfStatusChange(TripStatus status) async {
    try {
      final trip = currentTrip.value;
      if (trip == null || trip.riderId == null) return;

      String title = '';
      String body = '';
      String notifType = '';

      switch (status) {
        case TripStatus.driverArrived:
          title = 'السائق وصل! 🚕';
          body = 'السائق في انتظارك الآن';
          notifType = 'driver_arrived';
          break;
        case TripStatus.inProgress:
          title = 'بدأت الرحلة! 🚗';
          body = 'استعد لرحلة ممتعة ✨';
          notifType = 'trip_started';
          break;
        default:
          return;
      }

      await _api.sendNotification({
        "userId": trip.riderId!,
        "title": title,
        "body": body,
        "data": {
          'type': notifType,
          'tripId': trip.id,
          'status': status.name,
        },
      });
      logger.w('✅ تم إرسال إشعار للراكب: $title');
    } catch (e) {
      logger.w('⚠️ فشل إرسال الإشعار: $e');
    }
  }

  void clearActiveTrip() {
    currentTrip.value = null;
    tripRequests.clear();
    isOnTrip.value = false;
    isSelfCancelling = false;
    Get.offAllNamed(AppRoutes.DRIVER_HOME);
  }

  Future<Map<String, dynamic>> checkAccountStatus() async {
    if (driverId == null) return {};

    try {
      final status = await _api.getUserAccountStatus(driverId!);
      return status ?? {};
    } catch (e) {
      logger.w('❌ Error checking account status: $e');
      return {};
    }
  }

  @override
  void onClose() {
    _requestsPollTimer?.cancel();
    tripRequestsController.dispose();
    _localReceivedAt.clear();
    super.onClose();
  }

  @override
  TripStreamManager get streamManager => _streamManager;
  final _streamManager = TripStreamManager();
}
