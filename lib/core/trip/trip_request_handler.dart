import 'package:flutter/material.dart';
import '../../models/trip_model.dart';
import '../../services/unified_api_service.dart';
import '../../main.dart';
import 'package:get/get.dart';

class TripRequestHandler {
  static final _api = UnifiedApiService.to;

  static Future<void> sendToDrivers(TripModel trip) async {
    try {
      logger.i('🔍 نظام البحث الذكي بدأ لرحلة: ${trip.id}');

      final drivers = await _api.findNearbyDrivers(
        lat: trip.pickupLocation.lat,
        lng: trip.pickupLocation.lng,
        radius: 10.0,
        isPlusTrip: trip.isPlusTrip,
      );

      final nearbyDriverIds = drivers
          .map((d) => d['id'] as String?)
          .where((id) => id != null)
          .cast<String>()
          .toList();

      final tripData = {
        ...trip.toMap(),
        '_id': trip.id,
        'nearbyDriverIds': nearbyDriverIds,
        'status': 'pending',
      };

      logger.i(
          '📤 جاري تسجيل الرحلة في السيرفر (سائقين قريبين: ${nearbyDriverIds.length})');

      final response = await _api.createTrip(tripData);

      if (response['success'] == true) {
        if (nearbyDriverIds.isNotEmpty) {
          Get.snackbar('✅ تم طلب الرحلة',
              'جاري التوصيل بـ ${nearbyDriverIds.length} سائق قريب');
        } else {
          Get.snackbar('⏳ جاري البحث', 'نبحث عن أقرب سائق متاح لك الآن...',
              backgroundColor: Colors.orange, colorText: Colors.white);
        }

        Get.offNamed('/rider-searching', arguments: {'tripId': trip.id});
      } else {
        throw Exception(response['error'] ?? 'فشل في إنشاء الطلب');
      }
    } catch (e) {
      logger.e('❌ خطأ في معالج الرحلات: $e');
      Get.snackbar('❌ خطأ', 'حدثت مشكلة أثناء طلب الرحلة');
    }
  }
}
