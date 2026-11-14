import 'package:get/get.dart';
import '../../models/trip_model.dart';
import '../../main.dart';
import '../unified_api_service.dart';

class VpsTripHandler extends GetxService {
  static VpsTripHandler get to => Get.find();

  final _api = UnifiedApiService.to;

  Future<Map<String, dynamic>> createTripAndNotifyDrivers({
    required TripModel trip,
    required List<String> nearbyDriverIds,
  }) async {
    try {
      logger.i(
          '🚀 Creating trip: ${trip.id} with ${nearbyDriverIds.length} drivers');

      final tripData = trip.toMap();
      tripData['nearbyDriverIds'] = nearbyDriverIds;
      tripData['notificationsSent'] = false;

      final result = await _api.createTrip(tripData);

      if (result['success'] == true) {
        logger.i('✅ Trip created successfully: ${trip.id}');
        logger.i('📤 Notifications sent to ${nearbyDriverIds.length} drivers');

        return {
          'success': true,
          'tripId': trip.id,
          'notificationsSent': nearbyDriverIds.length,
        };
      }

      throw Exception(result['error'] ?? 'Unknown error');
    } catch (e) {
      logger.e('❌ createTripAndNotifyDrivers failed: $e');
      return {
        'success': false,
        'error': e.toString(),
      };
    }
  }

  Future<List<String>> getNearbyAvailableDrivers({
    required double lat,
    required double lng,
    double radius = 10.0,
    bool isPlusTrip = false,
  }) async {
    try {
      final drivers = await _api.findNearbyDrivers(
        lat: lat,
        lng: lng,
        radius: radius,
        isPlusTrip: isPlusTrip,
      );

      final driverIds = drivers
          .map((d) => d['id'] as String?)
          .where((id) => id != null)
          .cast<String>()
          .toList();

      logger.i('✅ Found ${driverIds.length} nearby drivers');
      return driverIds;
    } catch (e) {
      logger.e('❌ getNearbyAvailableDrivers error: $e');
      return [];
    }
  }

  Future<void> updateDriverLocation({
    required String driverId,
    required double lat,
    required double lng,
  }) async {
    try {
      await _api.updateDriverLocation(driverId, lat, lng);
    } catch (e) {
      logger.w('⚠️ updateDriverLocation error: $e');
    }
  }

  Future<Map<String, dynamic>> acceptTrip({
    required String tripId,
    required String driverId,
    required String driverName,
    String? driverPhone,
    String? driverPhoto,
  }) async {
    try {
      final result = await _api.acceptTrip(
        tripId,
        driverId,
      );

      if (result['success'] == true) {
        logger.i('✅ Trip accepted: $tripId by $driverId');
        return {'success': true};
      }

      throw Exception(result['error'] ?? 'Accept failed');
    } catch (e) {
      logger.e('❌ acceptTrip error: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<bool> updateTripStatus({
    required String tripId,
    required String status,
    Map<String, dynamic>? additionalData,
  }) async {
    try {
      final updateData = {
        'status': status,
        ...?additionalData,
      };

      return await _api.updateTrip(tripId, updateData);
    } catch (e) {
      logger.e('❌ updateTripStatus error: $e');
      return false;
    }
  }

  Future<TripModel?> getActiveTrip(String userId) async {
    try {
      final tripData = await _api.getActiveTrip(userId);

      if (tripData != null) {
        return TripModel.fromMap(tripData);
      }

      return null;
    } catch (e) {
      logger.e('❌ getActiveTrip error: $e');
      return null;
    }
  }

  Future<bool> cancelTrip(String tripId, String reason) async {
    try {
      return await _api.updateTrip(tripId, {
        'status': 'cancelled',
        'cancellationReason': reason,
        'cancelledAt': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      logger.e('❌ cancelTrip error: $e');
      return false;
    }
  }
}
