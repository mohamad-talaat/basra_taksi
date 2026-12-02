import '../models/trip_model.dart';
import '../main.dart';
import '../services/unified_api_service.dart';

class TripRepository {
  final _api = UnifiedApiService.to;

  Future<String> createTrip(TripModel trip) async {
    try {
      final tripData = trip.toMap();
      final result = await _api.createTrip(tripData);

      if (result['success'] == true) {
        final tripId = result['tripId'] ?? result['trip']?['_id'];
        logger.i('✅ Trip created: $tripId');
        return tripId;
      }

      throw Exception('Failed to create trip');
    } catch (e) {
      logger.e('❌ Create trip error: $e');
      rethrow;
    }
  }

  Future<void> updateTrip(String tripId, Map<String, dynamic> data) async {
    try {
      await _api.updateTrip(tripId, data);
      logger.i('✅ Trip updated: $tripId');
    } catch (e) {
      logger.e('❌ Update trip error: $e');
      rethrow;
    }
  }

  Future<List<TripModel>> getUserTrips(String userId, {int limit = 20}) async {
    try {
      final trips = await _api.getUserTrips(userId, limit: limit);

      logger.i('✅ Fetched ${trips.length} trips');
      return trips.map((trip) => TripModel.fromMap(trip)).toList();
    } catch (e) {
      logger.e('❌ Get trips error: $e');
      return [];
    }
  }

  Future<TripModel?> getTrip(String tripId) async {
    try {
      final trip = await _api.getTrip(tripId);
      return trip != null ? TripModel.fromMap(trip) : null;
    } catch (e) {
      logger.e('❌ Get trip error: $e');
      return null;
    }
  }

  Future<List<TripModel>> loadDriverHistory(String driverId,
      {int limit = 50}) async {
    try {
      final trips = await _api.getUserTrips(driverId, limit: limit, days: 7);
      return trips.map((trip) => TripModel.fromMap(trip)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<TripModel>> loadRiderHistory(String riderId,
      {int limit = 50}) async {
    try {
      final trips = await _api.getUserTrips(riderId, limit: limit, days: 7);
      return trips.map((trip) => TripModel.fromMap(trip)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<Map<String, dynamic>> getDriverStats(String driverId) async {
    try {
      return await _api.getDriverEarnings(driverId) ?? {};
    } catch (_) {
      return {};
    }
  }

  Future<TripModel?> findTrip(String tripId) async {
    return await getTrip(tripId);
  }
}
