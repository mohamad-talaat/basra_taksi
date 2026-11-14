import 'dart:async';
import 'package:basra_taksi/main.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'unified_api_service.dart';

class CoreLocationService {
  static final CoreLocationService _instance = CoreLocationService._internal();
  factory CoreLocationService() => _instance;
  CoreLocationService._internal();

  final _api = UnifiedApiService.to;

  Timer? _locationTimer;
  String? _currentDriverId;
  bool _isTracking = false;

  Future<bool> updateDriverLocation({
    required String driverId,
    required double lat,
    required double lng,
    double? speed,
    double? heading,
    String? tripId,
  }) async {
    try {
      await _api.updateDriverLocation(driverId, lat, lng);
      if (kDebugMode) logger.w('✅ Location updated');
      return true;
    } catch (e) {
      if (kDebugMode) logger.w('❌ Location update error: $e');
      return false;
    }
  }

  Future<void> startLocationTracking({
    required String driverId,
    Duration interval = const Duration(seconds: 10),
  }) async {
    if (_isTracking) {
      if (kDebugMode) logger.w('⚠️ Already tracking location');
      return;
    }

    _currentDriverId = driverId;
    _isTracking = true;

    if (kDebugMode) logger.w('🎯 Starting location tracking for: $driverId');

    _locationTimer = Timer.periodic(interval, (timer) async {
      if (!_isTracking || _currentDriverId == null) {
        timer.cancel();
        return;
      }

      try {
        final position = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
        );

        await updateDriverLocation(
          driverId: _currentDriverId!,
          lat: position.latitude,
          lng: position.longitude,
          speed: position.speed,
          heading: position.heading,
        );
      } catch (e) {
        if (kDebugMode) logger.w('⚠️ Location tracking error: $e');
      }
    });
  }

  void stopLocationTracking() {
    _locationTimer?.cancel();
    _locationTimer = null;
    _isTracking = false;
    _currentDriverId = null;
    if (kDebugMode) logger.w('⏸️ Location tracking stopped');
  }

  Future<Map<String, double>?> getDriverLocation(String driverId) async {
    try {
      final user = await _api.getUser(driverId);
      if (user == null) return null;

      final additionalData = user['additionalData'] as Map<String, dynamic>?;
      final lat = additionalData?['currentLat']?.toDouble();
      final lng = additionalData?['currentLng']?.toDouble();

      if (lat == null || lng == null) return null;

      return {'lat': lat, 'lng': lng};
    } catch (e) {
      if (kDebugMode) logger.w('❌ Get location error: $e');
      return null;
    }
  }

  void dispose() {
    stopLocationTracking();
  }
}
