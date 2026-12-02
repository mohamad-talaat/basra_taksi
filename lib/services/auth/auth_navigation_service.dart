import 'dart:async';

import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/main.dart' show logger;
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/models/user_model.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/services/driver_profile_service.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

class InitialRoute {
  final String name;
  final Object? arguments;

  const InitialRoute(this.name, {this.arguments});
}

/// Routing decisions after sign-in / on app start.
///
/// Rule: the home screen is shown as soon as the session itself is valid. Anything that needs
/// the network (active trip, approval gate) is verified AFTERWARDS and only corrects the route
/// if the cached hint turned out to be stale.
class AuthNavigationService {
  AuthNavigationService._();

  static const _hydrationTimeout = Duration(seconds: 10);
  static const _bannedRoute = '/account-banned';
  static const _suspendedRoute = '/account-suspended';

  // -- after login ----------------------------------------------------------
  static void navigateHome(UserModel user) {
    if (user.isBanned ?? false) {
      Get.offAllNamed(_bannedRoute);
    } else if (user.isSuspended ?? false) {
      Get.offAllNamed(_suspendedRoute);
    } else if (user.userType == UserType.rider) {
      _navigateRider(user);
    } else {
      unawaited(_navigateDriver(user));
    }
  }

  static void _navigateRider(UserModel user) {
    final profileIncomplete = user.name.trim().isEmpty || user.phone.trim().isEmpty;
    if (profileIncomplete) {
      Get.offAllNamed(AppRoutes.RIDER_PROFILE, arguments: {'isFirstTime': true});
      return;
    }
    final hasType = GetStorage().read('selected_rider_type') != null;
    Get.offAllNamed(hasType ? AppRoutes.RIDER_HOME : AppRoutes.Rider_TYPE_SELECTION);
  }

  static Future<void> _navigateDriver(UserModel user) async {
    // Approval is only granted by an admin after reviewing a complete profile, so an approved
    // driver is complete by definition (a stale isProfileComplete=false must not bounce them).
    if (user.isApproved) {
      Get.offAllNamed(AppRoutes.DRIVER_HOME);
      return;
    }
    Get.offAllNamed(await _driverGateRoute(user.id));
  }

  /// Both checks are independent, so they run in parallel.
  static Future<String> _driverGateRoute(String userId) async {
    try {
      final service = Get.find<DriverProfileService>();
      final results = await Future.wait([
        service.isProfileComplete(userId),
        service.isDriverApproved(userId),
      ]);
      return results.every((ok) => ok)
          ? AppRoutes.DRIVER_HOME
          : AppRoutes.DRIVER_PROFILE_COMPLETION;
    } catch (_) {
      return AppRoutes.DRIVER_PROFILE_COMPLETION;
    }
  }

  // -- app start (splash) -------------------------------------------------
  /// Local-only decision: cached trip ids and pending locks, never the network.
  static InitialRoute initialRoute(UserModel user) {
    final box = GetStorage();

    // Draft accounts (never pressed "Save") resume the profile step instead of landing on a home screen.
    if (user.userType == UserType.driver && !user.isApproved && !user.isProfileComplete) {
      return const InitialRoute(AppRoutes.DRIVER_PROFILE_COMPLETION);
    }
    if (user.userType == UserType.rider &&
        (user.name.trim().isEmpty || user.phone.trim().isEmpty)) {
      return const InitialRoute(AppRoutes.RIDER_PROFILE, arguments: {'isFirstTime': true});
    }

    if (user.userType == UserType.driver) {
      final lock = box.read('paymentLock');
      if (lock != null && lock['status'] == 'pending') {
        return const InitialRoute(AppRoutes.DRIVER_PAYMENT_CONFIRMATION);
      }
      final hasTrip = (box.read<String>('lastActiveTripId') ?? '').isNotEmpty;
      return InitialRoute(hasTrip ? AppRoutes.DRIVER_TRIP_TRACKING : AppRoutes.DRIVER_HOME);
    }

    final hasTrip = (box.read<String>('lastActiveRiderTripId') ?? '').isNotEmpty;
    return hasTrip ? const InitialRoute(AppRoutes.RIDER_TRIP_TRACKING) : _riderHome();
  }

  static InitialRoute _riderHome() {
    final pending = GetStorage().read('pending_destination');
    final timestamp = pending is Map ? pending['timestamp'] as int? : null;
    final ageMs = timestamp == null
        ? double.infinity
        : DateTime.now().millisecondsSinceEpoch - timestamp;

    if (ageMs < 300000) {
      return const InitialRoute(AppRoutes.RIDER_HOME, arguments: {'fromDeepLink': true});
    }
    return const InitialRoute(AppRoutes.Rider_TYPE_SELECTION);
  }

  /// Background step: confirm the active trip with the server and fix the route only when
  /// the user is still on the screen splash chose and the cached hint was wrong.
  static Future<void> reconcileActiveTrip(UserModel user, String shownRoute) async {
    try {
      final target = user.userType == UserType.driver
          ? await _driverTarget(shownRoute)
          : await _riderTarget(shownRoute);

      if (target != null && target.name != shownRoute && Get.currentRoute == shownRoute) {
        Get.offAllNamed(target.name, arguments: target.arguments);
      }
    } catch (e) {
      logger.w('Active-trip reconciliation skipped: $e');
    }
  }

  static bool _isLive(TripModel? trip) =>
      trip != null && trip.status != TripStatus.cancelled && trip.status != TripStatus.completed;

  static Future<InitialRoute?> _riderTarget(String shownRoute) async {
    final controller = Get.find<TripController>();
    await controller.checkActiveTrip().timeout(_hydrationTimeout);

    final trip = controller.activeTrip.value;
    if (_isLive(trip)) {
      return InitialRoute(
        trip!.status == TripStatus.pending
            ? AppRoutes.RIDER_SEARCHING
            : AppRoutes.RIDER_TRIP_TRACKING,
      );
    }
    final cameFromCache = shownRoute == AppRoutes.RIDER_TRIP_TRACKING;
    return cameFromCache ? _riderHome() : null;
  }

  static Future<InitialRoute?> _driverTarget(String shownRoute) async {
    final controller = Get.find<DriverController>();
    await controller.checkActiveTrip().timeout(_hydrationTimeout);

    if (_isLive(controller.currentTrip.value)) {
      return const InitialRoute(AppRoutes.DRIVER_TRIP_TRACKING);
    }
    final cameFromCache = shownRoute == AppRoutes.DRIVER_TRIP_TRACKING;
    return cameFromCache ? const InitialRoute(AppRoutes.DRIVER_HOME) : null;
  }
}
