import 'dart:async';

import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

/// Bridges the native incoming-trip notification (MyFirebaseMessagingService.kt) to Dart.
///
/// Native side: heads-up / full-screen notification with "Accept" / "Decline" actions that
/// launch MainActivity. MainActivity forwards the Intent extras here:
///  - warm start  -> `onTripIntentReceived` method call
///  - cold start  -> `getInitialTripIntent` (read once from main())
class NativeTripIntentHandler {
  NativeTripIntentHandler._();

  static const _channel = MethodChannel('com.ns21arb/permissions');
  static const _newTripAction = 'new_trip_request';
  static const _acceptAction = 'accept';
  static const _declineAction = 'decline';

  // Cold start must wait for the splash flow; a warm resume only needs a frame.
  static const _coldStartDelay = Duration(seconds: 3);
  static const _warmDelay = Duration(milliseconds: 300);
  static const _hydrationDelay = Duration(milliseconds: 800);

  /// Warm case: the app is already running when the Captain taps the notification.
  static void register() {
    _channel.setMethodCallHandler((call) async {
      final args = call.arguments;
      if (call.method == 'onTripIntentReceived' && args is Map) {
        handle(args, coldStart: false);
      }
      return null;
    });
  }

  /// Cold case: the notification (not FCM's own flow) launched the process.
  static Future<void> handleLaunchIntent() async {
    try {
      final raw = await _channel.invokeMethod('getInitialTripIntent');
      if (raw is Map) handle(raw, coldStart: true);
    } catch (e) {
      debugPrint('getInitialTripIntent failed: $e');
    }
  }

  static void handle(Map<dynamic, dynamic> extras, {required bool coldStart}) {
    if (extras['action']?.toString() != _newTripAction) return;

    final tripId = (extras['tripId'] ?? extras['id'])?.toString();
    final tripAction = extras['trip_action']?.toString();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final delay = coldStart ? _coldStartDelay : _warmDelay;
      Future.delayed(delay, () => _openRequestsScreen(tripId, tripAction));
    });
  }

  static Future<void> _openRequestsScreen(String? tripId, String? tripAction) async {
    Get.offAllNamed(AppRoutes.DRIVER_HOME);
    await Future.delayed(_hydrationDelay);

    if (!Get.isRegistered<DriverController>()) return;
    final driver = Get.find<DriverController>();
    await driver.fetchPendingRequests();

    if (tripId == null) return;
    if (tripAction == _acceptAction) {
      await driver.acceptTrip(tripId);
    } else if (tripAction == _declineAction) {
      driver.declineTrip(tripId);
    }
  }
}
