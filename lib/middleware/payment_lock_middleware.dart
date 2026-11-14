import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:basra_taksi/routes/app_routes.dart';

class PaymentLockMiddleware extends GetMiddleware {
  @override
  int? get priority => 10;

  @override
  RouteSettings? redirect(String? route) {
    if (route == AppRoutes.DRIVER_PAYMENT_CONFIRMATION ||
        route == AppRoutes.TRIP_RATING) {
      return null;
    }

    final storage = GetStorage();
    final lock = storage.read('paymentLock');

    if (lock == null || lock['status'] != 'pending') return null;

    if (lock['expiresAt'] != null) {
      final expiry = DateTime.tryParse(lock['expiresAt'] as String);
      if (expiry != null && DateTime.now().isAfter(expiry)) {
        storage.remove('paymentLock');
        return null;
      }
    }

    return const RouteSettings(name: AppRoutes.DRIVER_PAYMENT_CONFIRMATION);
  }
}
