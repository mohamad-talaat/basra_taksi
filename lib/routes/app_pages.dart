import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/middleware/payment_lock_middleware.dart';
import 'package:basra_taksi/services/chat_service/chat_page_basic.dart';
import 'package:basra_taksi/views/rider/rider_home.dart';
import 'package:basra_taksi/views/rider/rider_notifications_view.dart';
import 'package:basra_taksi/views/rider/rider_settings_view.dart';
import 'package:basra_taksi/views/rider/rider_help_view.dart';
import 'package:basra_taksi/views/driver/driver_notifications_view.dart';
import 'package:basra_taksi/views/driver/driver_settings_view.dart';
import 'package:basra_taksi/views/driver/driver_documents_view.dart';
import 'package:basra_taksi/views/driver/driver_vehicle_view.dart';
import 'package:basra_taksi/views/driver/driver_help_view.dart';
import 'package:basra_taksi/views/driver/driver_about_view.dart';
import 'package:basra_taksi/views/common/account_banned_view.dart';
import 'package:basra_taksi/views/common/account_suspended_view.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/routes/app_routes.dart';

import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/services/image_service.dart';
import 'package:basra_taksi/views/driver/driver_payment_confirmation_view.dart';
import 'package:basra_taksi/views/rider/phone_auth_view.dart';
import 'package:basra_taksi/views/common/user_type_selection_view.dart';
import 'package:basra_taksi/views/rider/verify_otp_view.dart';

import 'package:basra_taksi/views/common/splash_view.dart';

import 'package:basra_taksi/views/rider/rider_searching_view.dart';
import 'package:basra_taksi/views/rider/rider_wallet_view.dart';
import 'package:basra_taksi/views/rider/rider_trip_history_view.dart';
import 'package:basra_taksi/views/rider/rider_ratings_screen.dart';
import 'package:basra_taksi/views/rider/rider_profile_view.dart';
import 'package:basra_taksi/views/rider/rider_widgets/rider_about_view.dart';
import 'package:basra_taksi/views/rider/trip_cancellation_reasons_view.dart';
import 'package:basra_taksi/views/rider/edit_trip_widgets/edit_trip_location_view.dart';
import 'package:basra_taksi/views/shared/trip_rating_view.dart';

import 'package:basra_taksi/views/driver/driver_sticker_view.dart';
import 'package:basra_taksi/views/driver/driver_home_view.dart';
import 'package:basra_taksi/views/driver/driver_trip_tracking_view.dart';
import 'package:basra_taksi/views/driver/driver_trip_history_view.dart';
import 'package:basra_taksi/views/screens/captain_ratings_screen.dart';
import 'package:basra_taksi/views/driver/driver_wallet_view.dart';
import 'package:basra_taksi/views/driver/driver_profile_view.dart';

import 'package:basra_taksi/views/rider/rider_trip_details_view.dart';

import 'package:basra_taksi/views/rider_type/rider_type_selection_view.dart';
import 'package:basra_taksi/views/common/trip_test_runner.dart';

import '../views/rider/rider_trip_tracking_view.dart';

class AppPages {
  static const INITIAL = AppRoutes.SPLASH;

  static final routes = [
    GetPage(
      name: AppRoutes.SPLASH,
      page: () {
        logger.w('🟣 [GetPage] building SPLASH page widget');
        return const SplashView();
      },
    ),
    GetPage(
      name: AppRoutes.USER_TYPE_SELECTION,
      page: () => UserTypeSelectionView(),
    ),
    GetPage(
      name: AppRoutes.PHONE_AUTH,
      page: () => PhoneAuthView(),
      binding: BindingsBuilder(() {
        Get.lazyPut(() => AuthController());
      }),
    ),
    GetPage(
      name: AppRoutes.VERIFY_OTP,
      page: () => const VerifyOtpView(),
    ),
    GetPage(
      name: AppRoutes.RIDER_HOME,
      page: () => const RiderHomeView(),
      binding: BindingsBuilder(() {
        Get.lazyPut(() => MyMapController());
        Get.lazyPut(() => TripController());
      }),
    ),
    GetPage(
      name: AppRoutes.RIDER_SEARCHING,
      page: () {
        final args = Get.arguments as Map<String, dynamic>?;
        final pickupArg = args?['pickup'];
        final destinationArg = args?['destination'];
        final estimatedFareArg = (args?['estimatedFare'] ?? 0.0) as num;
        final estimatedDurationArg = (args?['estimatedDuration'] ?? 0) as int;

        final trip = Get.isRegistered<TripController>()
            ? TripController.to.activeTrip.value
            : null;
        final pickup = pickupArg ?? trip?.pickupLocation;
        final destination = destinationArg ?? trip?.destinationLocation;
        final estimatedFare = pickupArg != null && destinationArg != null
            ? estimatedFareArg.toDouble()
            : (trip?.fare ?? 0.0);
        final estimatedDuration = pickupArg != null && destinationArg != null
            ? estimatedDurationArg
            : (trip?.estimatedDuration ?? 0);

        if (pickup == null || destination == null) {
          Future.microtask(() {
            Get.snackbar(
              'بيانات غير مكتملة',
              'يرجى اختيار نقطة الانطلاق والوجهة أولاً',
              snackPosition: SnackPosition.BOTTOM,
              backgroundColor: Colors.red,
              colorText: Colors.white,
            );
            if (Get.currentRoute == AppRoutes.RIDER_SEARCHING) {
              Get.offAllNamed(AppRoutes.RIDER_HOME);
            }
          });
          return const RiderHomeView();
        }

        return RiderSearchingView(
          pickup: pickup,
          destination: destination,
          estimatedFare: estimatedFare.toDouble(),
          estimatedDuration: estimatedDuration,
        );
      },
      binding: BindingsBuilder(() {
        Get.lazyPut(() => TripController());
      }),
    ),
    GetPage(
      name: AppRoutes.RIDER_WALLET,
      page: () => const RiderWalletView(),
    ),
    GetPage(
      name: AppRoutes.RIDER_TRIP_HISTORY,
      page: () => const RiderTripHistoryView(),
    ),
    GetPage(
      name: AppRoutes.RIDER_RATINGS,
      page: () => const RiderRatingsScreen(),
    ),
    GetPage(
      name: AppRoutes.RIDER_TRIP_TRACKING,
      page: () => const RiderTripTrackingView(),
      binding: BindingsBuilder(() {
        Get.lazyPut(() => TripController());
      }),
    ),
    GetPage(
      name: AppRoutes.RIDER_PROFILE,
      page: () => const RiderProfileView(),
    ),
    GetPage(
      name: AppRoutes.RIDER_SETTINGS,
      page: () => const RiderSettingsView(),
    ),
    GetPage(
      name: AppRoutes.RIDER_NOTIFICATIONS,
      page: () => const RiderNotificationsView(),
    ),
    GetPage(
      name: AppRoutes.RIDER_HELP,
      page: () => const RiderHelpView(),
    ),
    GetPage(
      name: AppRoutes.RIDER_ABOUT,
      page: () => const RiderAboutView(),
    ),
    GetPage(
      name: AppRoutes.RIDER_TRIP_DETAILS,
      page: () => const RiderTripDetailsView(),
    ),
    GetPage(
      name: AppRoutes.RIDER_TRIP_CANCELLATION_REASONS,
      page: () => const TripCancellationReasonsView(),
    ),
    GetPage(
      name: AppRoutes.DRIVER_PROFILE_COMPLETION,
      page: () => const DriverProfileCompletionView(),
      binding: BindingsBuilder(() {
        Get.lazyPut(() => ImageUploadService());
      }),
    ),
    GetPage(
      name: AppRoutes.DRIVER_HOME,
      page: () => const DriverHomeView(),
      middlewares: [PaymentLockMiddleware()],
      binding: BindingsBuilder(() {
        Get.lazyPut(() => DriverController());
        Get.lazyPut(() => MyMapController());
      }),
    ),
    GetPage(
      name: AppRoutes.DRIVER_PAYMENT_CONFIRMATION,
      page: () => const DriverPaymentConfirmationView(),
    ),
    GetPage(
      name: AppRoutes.DRIVER_TRIP_TRACKING,
      page: () => const DriverTripTrackingView(),
      middlewares: [PaymentLockMiddleware()],
      binding: BindingsBuilder(() {
        Get.lazyPut(() => MyMapController());
      }),
    ),
    GetPage(
      name: AppRoutes.DRIVER_TRIP_HISTORY,
      page: () => const DriverTripHistoryView(),
    ),
    GetPage(
      name: AppRoutes.DRIVER_RATINGS,
      page: () => const CaptainRatingsScreen(),
    ),
    GetPage(
      name: AppRoutes.DRIVER_WALLET,
      page: () => const DriverWalletView(),
    ),
    GetPage(
      name: AppRoutes.DRIVER_EARNINGS,
      page: () => const DriverWalletView(),
    ),
    GetPage(
      name: AppRoutes.DRIVER_PROFILE,
      page: () => const DriverProfileCompletionView(),
      binding: BindingsBuilder(() {
        Get.lazyPut(() => ImageUploadService());
      }),
    ),
    GetPage(
      name: AppRoutes.DRIVER_SETTINGS,
      page: () => const DriverSettingsView(),
    ),
    GetPage(
      name: AppRoutes.DRIVER_NOTIFICATIONS,
      page: () => const DriverNotificationsView(),
    ),
    GetPage(
      name: AppRoutes.DRIVER_DOCUMENTS,
      page: () => const DriverDocumentsView(),
    ),
    GetPage(
      name: AppRoutes.DRIVER_VEHICLE,
      page: () => const DriverVehicleView(),
    ),
    GetPage(
      name: AppRoutes.DRIVER_HELP,
      page: () => const DriverHelpView(),
    ),
    GetPage(
      name: AppRoutes.DRIVER_ABOUT,
      page: () => const DriverAboutView(),
    ),
    GetPage(
      name: AppRoutes.Rider_TYPE_SELECTION,
      page: () => const RiderTypeSelectionView(),
    ),
    GetPage(
      name: AppRoutes.CHAT,
      page: () => const ChatPage(),
      binding: BindingsBuilder(() {}),
    ),
    GetPage(
      name: AppRoutes.TRIP_RATING,
      page: () => const TripRatingView(),
      binding: BindingsBuilder(() {
        Get.lazyPut(() => TripController());
      }),
    ),
    GetPage(
      name: AppRoutes.EDIT_TRIP_LOCATION,
      page: () => const EditTripLocationView(),
    ),
    GetPage(
      name: '/account-banned',
      page: () => const AccountBannedView(),
    ),
    GetPage(
      name: '/account-suspended',
      page: () => const AccountSuspendedView(),
    ),
    GetPage(
      name: AppRoutes.TRIP_TEST_RUNNER,
      page: () => const TripTestRunner(),
    ),
    GetPage(
      name: AppRoutes.DRIVER_STICKER,
      page: () => const DriverStickerView(),
    ),
  ];
}

class DriverProfileView extends StatelessWidget {
  const DriverProfileView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الملف الشخصي'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
      ),
      body: const Center(
        child: Text('شاشة الملف الشخصي للسائق - قيد التطوير'),
      ),
    );
  }
}
