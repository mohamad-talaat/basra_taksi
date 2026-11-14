import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import '../models/trip_model.dart';
import '../main.dart';
import 'unified_api_service.dart';
import 'socket_location_service.dart';

class CoreTripService extends GetxService {
  static CoreTripService get to => Get.find();

  final _api = UnifiedApiService.to;
  SocketLocationService? _socket;

  final isHealthy = true.obs;

  final _tripCache = <String, TripModel>{};
  final _cacheTimestamps = <String, DateTime>{};
  static const _cacheDuration = Duration(seconds: 5);

  @override
  void onInit() {
    super.onInit();
    _initSocket();
  }

  void _initSocket() {
    if (Get.isRegistered<SocketLocationService>()) {
      _socket = SocketLocationService.to;
    }
  }

  Future<Map<String, dynamic>> createTrip(TripModel trip) async {
    try {
      final result = await _api.createTrip(trip.toMap());

      if (result['success'] == true) {
        _updateCache(trip);
        logger.i('✅ رحلة جديدة: ${trip.id}');
        return {'success': true, 'tripId': trip.id};
      }

      return {'success': false, 'error': 'فشل إنشاء الرحلة'};
    } catch (e) {
      logger.e('❌ خطأ في createTrip: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<void> updateDriverLocation({
    required String tripId,
    required String driverId,
    required double lat,
    required double lng,
    double? speed,
    double? heading,
  }) async {
    if (_socket?.isConnected.value == true) {
      _socket!.updateLocation(tripId: tripId, lat: lat, lng: lng);
    }

    await _api.updateDriverLocation(driverId, lat, lng);
  }

  Future<TripModel?> getActiveTrip(String userId,
      {bool isDriver = false}) async {
    try {
      final cached = _getCachedTrip(userId);
      if (cached != null) return cached;

      final tripData = await _api.getActiveTrip(userId);

      if (tripData != null) {
        final trip = TripModel.fromMap(tripData);
        _updateCache(trip);
        return trip;
      }

      return null;
    } catch (e) {
      logger.w('⚠️ getActiveTrip error: $e');
      return null;
    }
  }

  Future<bool> updateTripStatus(
    String tripId,
    String status, {
    Map<String, dynamic>? additionalData,
  }) async {
    try {
      final updateData = {
        'status': status,
        ...?additionalData,
      };

      final success = await _api.updateTrip(tripId, updateData);

      if (success) {
        logger.i('✅ تحديث حالة: $tripId → $status');
      }

      return success;
    } catch (e) {
      logger.e('❌ updateTripStatus error: $e');
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> findNearbyDrivers({
    required double lat,
    required double lng,
    double radius = 10,
    bool isPlusTrip = false,
  }) async {
    try {
      final drivers = await _api.findNearbyDrivers(
        lat: lat,
        lng: lng,
        radius: radius,
        isPlusTrip: isPlusTrip,
      );

      logger.i('✅ وجدنا ${drivers.length} سائق');
      return drivers;
    } catch (e) {
      logger.e('❌ findNearbyDrivers error: $e');
      return [];
    }
  }

  Stream<TripModel?> watchTrip(String tripId) async* {
    while (true) {
      await Future.delayed(const Duration(seconds: 3));

      try {
        final trip = await _api.getTrip(tripId);
        yield trip != null ? TripModel.fromMap(trip) : null;
      } catch (_) {
        yield null;
      }
    }
  }

  void joinTripTracking({
    required String tripId,
    required String userId,
    required String userType,
  }) {
    if (_socket?.isConnected.value == true) {
      _socket!.joinTrip(tripId: tripId, userId: userId, userType: userType);
      logger.i('🔌 Socket: انضم للرحلة $tripId');
    }
  }

  void leaveTripTracking(String tripId) {
    if (_socket?.isConnected.value == true) {
      _socket!.endTrip(tripId);
      logger.i('🔌 Socket: غادر الرحلة $tripId');
    }
  }

  void _updateCache(TripModel trip) {
    _tripCache[trip.id] = trip;
    _cacheTimestamps[trip.id] = DateTime.now();
  }

  TripModel? _getCachedTrip(String userId) {
    final keys = _tripCache.keys.toList();

    for (var key in keys) {
      final timestamp = _cacheTimestamps[key];
      if (timestamp == null) continue;

      final age = DateTime.now().difference(timestamp);
      if (age > _cacheDuration) {
        _tripCache.remove(key);
        _cacheTimestamps.remove(key);
        continue;
      }

      final trip = _tripCache[key];
      if (trip != null && (trip.riderId == userId || trip.driverId == userId)) {
        return trip;
      }
    }
    return null;
  }

  void clearCache() {
    _tripCache.clear();
    _cacheTimestamps.clear();
  }

  void printSystemStatus() {
    if (!kDebugMode) return;

    logger.i('═══════════════════════════════════════');
    logger.i('🎯 CoreTripService Status');
    logger.i('═══════════════════════════════════════');
    logger.i('API Healthy: ${_api.isHealthy.value ? "✅" : "❌"}');
    logger.i(
        'Socket Connected: ${_socket?.isConnected.value == true ? "✅" : "❌"}');
    logger.i('Cache Size: ${_tripCache.length} trips');
    logger.i('═══════════════════════════════════════');
  }

  @override
  void onClose() {
    clearCache();
    super.onClose();
  }
}
