import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../controllers/driver_controller.dart';
import '../../controllers/trip_controller.dart';
import '../../controllers/my_map_controller.dart';
import '../../models/trip_model.dart';
import '../../routes/app_routes.dart';
import '../../services/unified_api_service.dart';
import '../../services/socket_location_service.dart';
import '../../services/backend_adapter.dart';
import '../../utils/ui/unified_toast.dart';
import '../../main.dart';

class TripCancellationService {
  static final _api = UnifiedApiService.to;

  static final Set<String> _processingTrips = {};

  static Future<void> cancel({
    required String tripId,
    String? reason,
    required bool byDriver,
    String? knownStatus,
  }) async {
    if (_processingTrips.contains(tripId)) {
      logger.w('⚠️ [Cancel] تم تجاهل طلب مزدوج للرحلة: $tripId');
      return;
    }
    _processingTrips.add(tripId);

    try {
      _cleanupTripResources(tripId);

      final tripResponse = await _api.getTrip(tripId);
      if (tripResponse == null) {
        UnifiedToast.info('الرحلة غير موجودة');
        _navigateToHome(byDriver);
        return;
      }

      final trip =
          (tripResponse['trip'] as Map<String, dynamic>?) ?? tripResponse;

      final apiStatus = trip['status'] as String?;
      final currentStatus = knownStatus ?? apiStatus;
      logger.i(
          '📋 [Cancel] knownStatus=$knownStatus | apiStatus=$apiStatus | using=$currentStatus');
      double cancellationFee = 0.0;

      if (!byDriver) {
        if (currentStatus == 'driver_arrived') {
          cancellationFee = 0.0;
        } else if (currentStatus == 'accepted' && trip['acceptedAt'] != null) {
          final acceptedAt = DateTime.parse(trip['acceptedAt']);
          final minutesSinceAccept =
              DateTime.now().difference(acceptedAt).inMinutes;

          if (minutesSinceAccept > 2) {
            cancellationFee = 0.0;
          }
        }

        if (cancellationFee > 0) {
          await _chargeCancellationFee(
            riderId: trip['riderId'],
            driverId: trip['driverId'],
            tripId: tripId,
            amount: cancellationFee,
          );
        }
      }

      final success = await _api.updateTrip(tripId, {
        'status': TripStatus.cancelled.name,
        'completedAt': DateTime.now().toIso8601String(),
        'notes': reason ?? (byDriver ? "السائق ألغى" : "الراكب ألغى"),
        'cancelledBy': byDriver ? 'driver' : 'rider',
        'cancellationFee': cancellationFee,
      });

      if (!success) {
        UnifiedToast.error('فشل الإلغاء');
        return;
      }

      if (byDriver) {
        final driverController = Get.find<DriverController>();
        driverController.currentTrip.value = null;
        driverController.isOnTrip.value = false;
      } else {
        final tripController = Get.find<TripController>();
        tripController.currentTrip.value = null;
        tripController.hasActiveTrip.value = false;
      }

      UnifiedToast.success('تم إلغاء الرحلة');

      _cleanupTripResources(tripId);

      if (currentStatus == TripStatus.accepted.name ||
          currentStatus == TripStatus.driverArrived.name ||
          currentStatus == TripStatus.inProgress.name) {
        final userId = byDriver ? trip['driverId'] : trip['riderId'];
        if (userId != null) {
          final penaltyResult = await _applyPenalty(userId);
          await _handlePenaltyResult(penaltyResult, byDriver);
          return;
        }
      }

      _navigateToHome(byDriver);
    } catch (e) {
      logger.e('❌ خطأ في الإلغاء: $e');
      UnifiedToast.error('فشل الإلغاء');
      _cleanupTripResources(tripId);
      _navigateToHome(byDriver);
    } finally {
      Future.delayed(const Duration(seconds: 10), () {
        _processingTrips.remove(tripId);
      });
    }
  }

  static Future<void> _chargeCancellationFee({
    required String riderId,
    required String driverId,
    required String tripId,
    required double amount,
  }) async {
    try {
      await BackendAdapter.instance.collection('users').doc(riderId).update({
        'balance': FieldValue.increment(-amount),
      });

      await BackendAdapter.instance.collection('users').doc(driverId).update({
        'balance': FieldValue.increment(amount),
      });

      await BackendAdapter.instance.collection('balance_transactions').add({
        'userId': riderId,
        'type': 'cancellation_fee',
        'amount': -amount,
        'tripId': tripId,
        'description': 'رسوم إلغاء الرحلة',
        'timestamp': FieldValue.serverTimestamp(),
      });

      await BackendAdapter.instance.collection('balance_transactions').add({
        'userId': driverId,
        'type': 'cancellation_compensation',
        'amount': amount,
        'tripId': tripId,
        'description': 'تعويض عن إلغاء الرحلة',
        'timestamp': FieldValue.serverTimestamp(),
      });

      logger.i('✅ Cancellation fee charged: $amount دينار');
    } catch (e) {
      logger.e('❌ Error charging cancellation fee: $e');
    }
  }

  static void _cleanupTripResources(String tripId) {
    try {
      if (Get.isRegistered<DriverController>()) {
        final driverController = Get.find<DriverController>();
        driverController.locationTracker.stopTracking();
        logger.i('✅ Stopped location tracking');
      }

      if (Get.isRegistered<MyMapController>()) {
        final mapController = Get.find<MyMapController>();
        mapController.clearTripMarkers(tripId: tripId);
        logger.i('✅ Cleared trip markers');
      }

      if (Get.isRegistered<SocketLocationService>()) {
        final socket = SocketLocationService.to;
        socket.leaveTrip(tripId);
        logger.i('✅ Left socket trip room');
      }

      logger.i('✅ Trip resources cleaned up successfully');
    } catch (e) {
      logger.e('❌ Error cleaning up trip resources: $e');
    }
  }

  static void _navigateToHome(bool byDriver) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (byDriver) {
        final driverController = Get.find<DriverController>();
        driverController.isSelfCancelling = false;
        driverController.currentTrip.value = null;
        driverController.isOnTrip.value = false;
        Get.offAllNamed(AppRoutes.DRIVER_HOME);
        logger.i('✅ [Driver] Navigated to home after cancellation');
      } else {
        final tripController = Get.find<TripController>();
        tripController.activeTrip.value = null;
        tripController.hasActiveTrip.value = false;
        Get.offAllNamed(AppRoutes.RIDER_HOME);
        logger.i('✅ [Rider] Navigated to home after cancellation');
      }
    });
  }

  static Future<void> _handlePenaltyResult(
      Map<String, dynamic> result, bool byDriver) async {
    if (result['banned'] == true) {
      final hours = result['banDurationHours'] ?? 5;
      final max = result['maxCancellations'] ?? 3;
      UnifiedToast.error(
        '⛔ لقد تجاوزت الحد اليومي وهو $max إلغاءات.\nتم حظر حسابك مؤقتاً لمدة $hours ساعة.',
        duration: const Duration(seconds: 6),
      );
      await Future.delayed(const Duration(seconds: 5));
      Get.offAllNamed(AppRoutes.ACCOUNT_BANNED);
    } else {
      final remaining = result['remaining'] as int?;
      final max = result['maxCancellations'] as int? ?? 3;

      if (remaining != null) {
        final msg = remaining == 1
            ? '⚠️ تبقى لديك محاولة إلغاء واحدة فقط اليوم.\nالإلغاء التالي سيتم حظر حسابك مؤقتاً!'
            : '⚠️ تبقى لديك $remaining محاولات إلغاء من أصل $max.\nمن بعدها سيتم حظرك مؤقتاً.';
        UnifiedToast.warning(msg, duration: const Duration(seconds: 5));
        await Future.delayed(const Duration(seconds: 4));
      }
      _navigateToHome(byDriver);
    }
  }

  static Future<Map<String, dynamic>> _applyPenalty(String userId) async {
    try {
      logger.i('🛡️ [_applyPenalty] جاري تطبيق العقوبة للمستخدم: $userId');
      final settings = await _api.getAppSettings();
      logger.i(
          '⚙️ [_applyPenalty] settings maxCancellations=${settings?['maxCancellationsBeforeBan']} banHours=${settings?['banDurationHours']}');

      final rawMax = settings?['maxCancellationsBeforeBan'];
      final rawBan = settings?['banDurationHours'];
      final maxCancellations = (rawMax is int
          ? rawMax
          : int.tryParse(rawMax?.toString() ?? '') ?? 3);
      final banDurationHours = (rawBan is int
          ? rawBan
          : int.tryParse(rawBan?.toString() ?? '') ?? 5);

      final user = await _api.getUser(userId);
      logger.i(
          '👤 [_applyPenalty] user=${user != null ? 'found' : 'NULL'} | dailyCancellations=${user?['dailyCancellationsCount']} | lastDate=${user?['lastCancellationDate']}');
      if (user == null) {
        logger
            .e('❌ [_applyPenalty] المستخدم غير موجود - لن يتم تطبيق العقوبة!');
        return {'banned': false};
      }

      final today = DateTime.now();
      final todayStr =
          '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';

      final lastDateStr = user['lastCancellationDate'] as String?;
      final isNewDay = lastDateStr == null || lastDateStr != todayStr;

      final prevDailyCount =
          isNewDay ? 0 : (user['dailyCancellationsCount'] ?? 0) as int;
      final newDailyCount = prevDailyCount + 1;

      logger.i(
          '🗓️ [Penalty] التاريخ: $todayStr | سابق: $prevDailyCount | جديد: $newDailyCount / $maxCancellations');

      await _api.updateUser(userId, {
        'dailyCancellationsCount': newDailyCount,
        'lastCancellationDate': todayStr,
        'lastCancellationTime': today.toIso8601String(),
      });

      if (newDailyCount >= maxCancellations) {
        final banUntil = today.add(Duration(hours: banDurationHours));
        await _api.updateUser(userId, {
          'isBanned': true,
          'bannedUntil': banUntil.toIso8601String(),
          'banReason': 'تجاوز عدد الإلغاءات اليومية المسموح بها',
          'bannedAt': today.toIso8601String(),
        });
        return {
          'banned': true,
          'banDurationHours': banDurationHours,
          'dailyCount': newDailyCount,
          'maxCancellations': maxCancellations,
        };
      }

      final remaining = maxCancellations - newDailyCount;
      return {
        'banned': false,
        'newCount': newDailyCount,
        'remaining': remaining,
        'maxCancellations': maxCancellations,
      };
    } catch (e) {
      logger.e('❌ خطأ في تطبيق العقوبة: $e');
      return {'banned': false};
    }
  }
}
