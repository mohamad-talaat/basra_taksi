import 'package:basra_taksi/services/backend_service.dart';
import 'package:basra_taksi/services/unified_api_service.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:flutter/material.dart';
import '../services/data_service.dart';
import 'package:latlong2/latlong.dart';
import '../models/trip_model.dart';
import '../controllers/auth_controller.dart';
import '../services/trip_services/trip_stream_manager.dart';
import '../services/location_service.dart';
import '../services/app_settings_service.dart';
import '../core/trip/trip_lifecycle_mixin.dart';
import '../core/trip/trip_cancellation_service.dart';
import '../core/trip/trip_rating_service.dart';
import '../core/trip/trip_request_handler.dart';
import '../controllers/my_map_controller.dart';
import '../services/socket_location_service.dart';
import '../repositories/trip_repository.dart';
import '../routes/app_routes.dart';
import '../utils/ui/unified_toast.dart';
import '../main.dart';
import 'package:basra_taksi/utils/safe_log.dart';

class TripController extends GetxController with TripLifecycleMixin {
  static TripController get to => Get.find();

  final auth = AuthController.to;
  final location = LocationService.to;
  final appSettingsService = AppSettingsService.to;
  final _repository = TripRepository();
  final _db = DataService();

  @override
  final streamManager = TripStreamManager();

  @override
  final currentTrip = Rx<TripModel?>(null);

  Rx<TripModel?> get activeTrip => currentTrip;

  final hasActiveTrip = RxBool(false);
  final isRequestingTrip = RxBool(false);
  final isUrgentMode = RxBool(false);

  final tripHistory = <TripModel>[].obs;
  final isLoadingHistory = RxBool(false);

  String? get riderId => auth.currentUser.value?.id;

  @override
  void onInit() {
    super.onInit();
    checkActiveTrip();

    ever(currentTrip, (trip) {
      hasActiveTrip.value = trip != null && trip.isActive;
    });
  }

  
  Stream<LatLng?> _pollDriverLocation({required String tripId, required String driverId}) async* {
    while (true) {
      await Future.delayed(const Duration(seconds: 5));
      try {
        final res = await UnifiedApiService.to.getTripById(tripId);
        if (res['success'] == true && res['trip'] != null) {
          final loc = res['trip']['driverLocation'];
          if (loc != null) {
            yield LatLng(
              (loc['lat'] as num).toDouble(),
              (loc['lng'] as num).toDouble(),
            );
          }
        }
      } catch (_) {
        yield null;
      }
    }
  }

  final backend = BackendService();

  Future<void> refreshActiveTrip() async {
    final tripId = activeTrip.value?.id;
    if (tripId == null) return;

    try {
      final tripData = await backend.getTrip(tripId);

      if (tripData != null) {
        final updatedTrip = TripModel.fromMap(tripData);

        if (updatedTrip.status != activeTrip.value?.status) {
          activeTrip.value = updatedTrip;
          logger.i('🔄 تم تحديث حالة الرحلة: ${updatedTrip.status}');
        }
      }
    } catch (e) {
      logger.e('❌ فشل تحديث الرحلة: $e');
    }
  }

  Future<void> requestTrip({
    required LocationPoint pickup,
    required LocationPoint destination,
    required Map<String, dynamic> details,
  }) async {
    try {
      if (riderId == null) {
        logger.e('❌ riderId is null');
        return;
      }

      final paymentMethod = details['paymentMethod'] ?? 'cash';
      final tripFare = details['totalFare'] ?? 0.0;

      if (paymentMethod == 'app') {
        final userData = await backend.getUser(riderId!);
        if (userData == null) {
          UnifiedToast.error('خطأ في جلب بيانات المستخدم');
          return;
        }

        final balance = (userData['balance'] ?? 0).toDouble();

        if (balance < tripFare) {
          UnifiedToast.error(
            'رصيدك غير كافٍ!\nالرصيد: ${balance.toInt()} د.ع\nالأجرة: ${tripFare.toInt()} د.ع',
            duration: const Duration(seconds: 4),
          );

          final shouldCharge = await Get.dialog<bool>(
                AlertDialog(
                  title: const Text('رصيد غير كافٍ'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('رصيدك الحالي: ${balance.toInt()} دينار'),
                      Text('أجرة الرحلة: ${tripFare.toInt()} دينار'),
                      const SizedBox(height: 10),
                      const Text('هل تريد شحن المحفظة؟'),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Get.back(result: false),
                      child: const Text('إلغاء'),
                    ),
                    ElevatedButton(
                      onPressed: () => Get.back(result: true),
                      child: const Text('شحن المحفظة'),
                    ),
                  ],
                ),
              ) ??
              false;

          if (shouldCharge) {
            Get.toNamed(AppRoutes.RIDER_WALLET);
          }

          return;
        }
      }

      final distanceKm = LocationService.to.calculateDistance(
        pickup.latLng,
        destination.latLng,
      );
      final durationMinutes = LocationService.to.estimateDuration(distanceKm);

      logger.i('🔍 [TRIP CONTROLLER] استلام details:');
      logger.i('  riderType: ${details['riderType']}');
      logger.i('  isPlusTrip: ${details['isPlusTrip']}');
      logger.i('  isRoundTrip: ${details['isRoundTrip']}');
      logger.i('  waitingTime: ${details['waitingTime']}');
      logger.i('  additionalStops: ${details['additionalStops']}');
      logger.i('  totalFare: ${details['totalFare']}');

      final trip = TripModel(
        id: 'trip_${DateTime.now().millisecondsSinceEpoch}_${riderId!.substring(0, 5)}',
        riderId: riderId!,
        riderName: auth.currentUser.value?.name ?? 'راكب',
        riderPhone: auth.currentUser.value?.phone ?? '',
        riderType: details['riderType'] ?? RiderType.delivery,
        pickupLocation: pickup,
        destinationLocation: destination,
        distance: distanceKm,
        estimatedDuration: durationMinutes,
        fare: tripFare,
        isPlusTrip: details['isPlusTrip'] ?? false,
        isRoundTrip: details['isRoundTrip'] ?? false,
        waitingTime: details['waitingTime'] ?? 0,
        additionalStops: details['additionalStops'] ?? [],
        isRush: details['isRush'] ?? false,
        paymentMethod: paymentMethod,
        discountCode: details['discountCode'],
        
        discountAmount: (details['discountAmount'] as num?)?.toDouble(),
        originalFare: (details['originalFare'] as num?)?.toDouble(),
        createdAt: DateTime.now(),
        routePolyline: [],
      );

      logger.i('🔍 [TRIP CONTROLLER] TripModel تم إنشاؤه:');
      logger.i('  id: ${trip.id}');
      logger.i('  riderType: ${trip.riderType}');
      logger.i('  isPlusTrip: ${trip.isPlusTrip}');
      logger.i('  isRoundTrip: ${trip.isRoundTrip}');
      logger.i('  waitingTime: ${trip.waitingTime}');
      logger.i('  additionalStops: ${trip.additionalStops.length}');

      logger.i('🚀 Creating trip: ${trip.id}');

      await TripRequestHandler.sendToDrivers(trip);

      currentTrip.value = trip;
      hasActiveTrip.value = true;

      _storage.write('lastActiveRiderTripId', trip.id);

      logger.i('✅ Trip requested successfully: ${trip.id}');
    } catch (e, stack) {
      logger.e('❌ Error in requestTrip: $e');
      logger.e('Stack: $stack');
      rethrow;
    }
  }

  final _storage = GetStorage();

  bool _isCheckingActiveTrip = false;

  Future<void> checkActiveTrip() async {
    if (riderId == null || _isCheckingActiveTrip) return;
    _isCheckingActiveTrip = true;
    try {
      final tripData = await UnifiedApiService.to.getActiveTrip(riderId!);

      if (tripData != null) {
        final tripId = (tripData['_id'] ?? tripData['id'] ?? '').toString();
        logger.i('✅ [Rider] رحلة نشطة: $tripId');

        if (tripId.isNotEmpty) _storage.write('lastActiveRiderTripId', tripId);

        final trip = TripModel.fromMap(tripData);
        currentTrip.value = trip;
        hasActiveTrip.value = true;
      } else {
        final cachedId = _storage.read<String>('lastActiveRiderTripId');
        if (cachedId != null && cachedId.isNotEmpty) {
          logger.i('🔄 [Rider] Hot restart: محاولة استعادة الرحلة: $cachedId');
          try {
            final res = await UnifiedApiService.to.getTripById(cachedId);
            if (res['success'] == true && res['trip'] != null) {
              final cachedTrip =
                  TripModel.fromMap(Map<String, dynamic>.from(res['trip']));
              if (cachedTrip.isActive) {
                logger.i('✅ [Rider] تم استعادة الرحلة من الـ cache');
                currentTrip.value = cachedTrip;
                hasActiveTrip.value = true;

                return;
              }
            }
          } catch (err) { logSwallowed('trip_controller.checkActiveTrip', err); }
          _storage.remove('lastActiveRiderTripId');
        }
      }
    } catch (e) {
      logger.e('❌ [Rider] Error in checkActiveTrip: $e');

      final cachedId = _storage.read<String>('lastActiveRiderTripId');
      if (cachedId != null && cachedId.isNotEmpty) {
        logger.w('⚡ [Rider] Fallback to cached trip on error: $cachedId');
      }
    } finally {
      _isCheckingActiveTrip = false;
    }
  }

  @override
  void onTripUpdated(TripModel trip) {
    hasActiveTrip.value = trip.isActive;
    if (trip.status == TripStatus.cancelled ||
        trip.status == TripStatus.completed) {
      _clear();
    }
  }

  @override
  void onTripDeleted() => _clear();

  void _clear() {
    currentTrip.value = null;
    hasActiveTrip.value = false;
    _storage.remove('lastActiveRiderTripId');
  }

  void _startTracking(String driverId) {
    final tripId = currentTrip.value?.id;
    if (tripId == null) return;

    if (Get.isRegistered<SocketLocationService>()) {
      final socket = SocketLocationService.to;

      if (socket.isConnected.value) {
        socket.joinTrip(
          tripId: tripId,
          userId: riderId!,
          userType: 'rider',
        );

        socket.onLocationChanged((data) {
          final lat = (data['lat'] as num?)?.toDouble();
          final lng = (data['lng'] as num?)?.toDouble();

          if (lat != null &&
              lng != null &&
              Get.isRegistered<MyMapController>()) {
            Get.find<MyMapController>().updateDriverLocation(
              LatLng(lat, lng),
              tripId: tripId,
              trip: currentTrip.value,
            );
          }
        });

        Get.printInfo(info: '✅ Socket Tracking نشط للرحلة: $tripId');
        return;
      }
    }

    final locationStream = _pollDriverLocation(tripId: tripId, driverId: driverId);

    streamManager.listenToStream(
      'driver_location',
      locationStream,
      (location) {
        if (location != null && Get.isRegistered<MyMapController>()) {
          Get.find<MyMapController>().updateDriverLocation(
            location,
            tripId: tripId,
            trip: currentTrip.value,
          );
        }
      },
    );
  }

  void _stopTracking() {
    streamManager.cancel('driver_location');
    if (Get.isRegistered<SocketLocationService>()) {
      SocketLocationService.to.removeAllListeners();
    }
  }

  Future<void> cancelTrip({
    required String tripId,
    String? reason,
    bool byDriver = false,
    String? knownStatus,
  }) async {
    await TripCancellationService.cancel(
      tripId: tripId,
      reason: reason,
      byDriver: byDriver,
      knownStatus: knownStatus,
    );
  }

  Future<void> rateDriver(int rating, String comment) async {
    if (currentTrip.value == null) return;
    await TripRatingService.submitRating(
      tripId: currentTrip.value!.id,
      rating: rating,
      comment: comment,
      isDriver: false,
      userId: currentTrip.value!.driverId!,
    );
  }

  Future<void> rateTrip(String tripId, double rating, String? comment) async {
    await TripRatingService.submitRating(
      tripId: tripId,
      rating: rating.toInt(),
      comment: comment ?? '',
      isDriver: false,
      userId: currentTrip.value?.driverId ?? '',
    );
  }

  Future<void> submitRating({
    required String tripId,
    required int rating,
    required String comment,
    required bool isDriver,
    required String userId,
    String? reason,
  }) async {
    await TripRatingService.submitRating(
      tripId: tripId,
      rating: rating,
      comment: comment,
      isDriver: isDriver,
      userId: userId,
      reason: reason,
    );
  }

  Future<void> loadTripHistory() async {
    if (riderId == null) return;
    isLoadingHistory.value = true;
    try {
      tripHistory.value = await _repository.loadRiderHistory(riderId!);
    } finally {
      isLoadingHistory.value = false;
    }
  }

  Future<bool> updateTripDestination({
    required String tripId,
    required LocationPoint newDestination,
    List<Map<String, dynamic>>? newAdditionalStops,
    int? newWaitingTime,
    double? estimatedFare,      
    double? estimatedDistance,  
    double? mainDistanceKm,
  }) async {
    try {
      final trip = currentTrip.value;
      if (trip == null) return false;

      double distanceKm;
      double fare;

      if (estimatedFare != null && estimatedDistance != null) {
        
        distanceKm = estimatedDistance;
        fare       = estimatedFare;
      } else {
        
        distanceKm = LocationService.to.calculateDistance(
          trip.pickupLocation.latLng,
          newDestination.latLng,
        );
        fare = appSettingsService.calculateTotalFare(
          distanceKm:           distanceKm,
          isPlusTrip:           trip.isPlusTrip,
          isRoundTrip:          trip.isRoundTrip,
          waitingTimeMinutes:   newWaitingTime ?? trip.waitingTime,
          additionalStopsCount: newAdditionalStops?.length ?? trip.additionalStops.length,
        );
      }

      
            // Fare may go down (stop / waiting removed): the server is the fare authority.

      final durationMinutes = LocationService.to.estimateDuration(distanceKm);

      final result = await backend.updateTripDestination(
        tripId:            tripId,
        newDestination:    newDestination.toMap(),
        additionalStops:   newAdditionalStops,
        estimatedFare:     fare,
        estimatedDistance: distanceKm,
        estimatedDuration: durationMinutes,
        newWaitingTime:    newWaitingTime,
        mainDistanceKm:    mainDistanceKm,
      );

      if (result != null && result['success'] == true) {
        logger.i('✅ Trip destination updated: ${fare.toStringAsFixed(0)} IQD, ${distanceKm.toStringAsFixed(2)} km');
        return true;
      }
      return false;
    } catch (e) {
      logger.e('❌ Error updating trip destination: $e');
      return false;
    }
  }



  Future<void> driverApproveDestinationChange(
      String tripId, bool approve) async {
    try {
      await UnifiedApiService.to.updateTrip(tripId, {
        'driverApproved': approve,
        'destinationChanged': false,
      });
    } catch (e) {
      logger.e('❌ driverApproveDestinationChange error: $e');
    }
  }

  /// Activates rush mode on the pending trip. The surcharge is decided by the server and
  /// mirrored into [currentTrip], so every Obx bound to it repaints at once.
  /// Returns the new fare, or null when activation failed.
  Future<double?> applyRushMode() async {
    final trip = currentTrip.value;
    if (trip == null) return null;

    try {
      final result = await backend.activateRushMode(trip.id);
      if (result == null || result['success'] != true) {
        throw Exception('rush activation rejected');
      }

      final tripView = result['trip'];
      final newFare = (result['newFare'] as num?)?.toDouble() ?? trip.fare;
      final originalFare =
          tripView is Map ? (tripView['originalFare'] as num?)?.toDouble() : null;

      currentTrip.value = trip.copyWith(
        isRush: true,
        fare: newFare,
        originalFare: originalFare ?? trip.originalFare,
      );
      isUrgentMode.value = true;
      return newFare;
    } catch (e) {
      logger.e('Error applying rush mode: $e');
      UnifiedToast.error('حدث خطأ أثناء تفعيل وضع الاستعجال');
      return null;
    }
  }

  Future<Map<String, dynamic>> checkUserBanStatus(String userId) async {
    try {
      final doc = await _db.collection('users').doc(userId).get();
      if (!doc.exists) return {'isBanned': false};

      final data = doc.data();
      final isBanned = data['isBanned'] ?? false;

      if (!isBanned) return {'isBanned': false};

      final bannedUntilStr = data['bannedUntil'];
      DateTime? bannedUntil;
      if (bannedUntilStr != null) {
        bannedUntil = DateTime.tryParse(bannedUntilStr);
      }

      if (bannedUntil != null && DateTime.now().isAfter(bannedUntil)) {
        await _db.collection('users').doc(userId).update({
          'isBanned': false,
          'bannedUntil': null,
        });
        return {'isBanned': false};
      }

      return {
        'isBanned': true,
        'bannedUntil': bannedUntil,
        'banReason': data['banReason'],
      };
    } catch (_) {
      return {'isBanned': false};
    }
  }

  @override
  void onClose() {
    _stopTracking();
    streamManager.cancelAll();
    super.onClose();
  }
}
